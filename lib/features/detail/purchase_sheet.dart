import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/remembrew_icons.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/enums.dart';
import '../../domain/freshness.dart';
import '../../domain/models.dart';
import '../common/form_scaffold.dart';
import '../common/widgets.dart';
import '../edit/form_widgets.dart';
import 'freshness_bar.dart';
import 'reminder_sheet.dart';

/// Add / edit a purchase of a coffee (full-screen form).
/// Opens the bag form. Completes with true when a bag was saved.
///
/// It is for a library coffee ([coffeeId]) or for one of the Coffee DB
/// ([catalogEntry]), which is added to the library only when the bag is saved;
/// [onAdded] then gets its library id.
Future<bool> showPurchaseSheet(BuildContext context,
        {int? coffeeId,
        CatalogEntry? catalogEntry,
        Purchase? existing,
        ValueChanged<int>? onAdded}) async {
  Purchase? bag;
  final saved = await pushFormPage<bool>(
          context,
          (_) => PurchaseForm(
              coffeeId: coffeeId,
              catalogEntry: catalogEntry,
              existing: existing,
              onAdded: onAdded,
              onSaved: (p) => bag = p)) ??
      false;
  if (bag case final bag? when context.mounted) await offerReminders(context, bag);
  return saved;
}

/// Usual bag sizes, in grams.
const _bagSizes = [100, 250, 340, 500, 1000];

class PurchaseForm extends ConsumerStatefulWidget {
  const PurchaseForm(
      {super.key,
      this.coffeeId,
      this.catalogEntry,
      this.existing,
      this.onAdded,
      this.onSaved})
      : assert((coffeeId == null) != (catalogEntry == null));
  final int? coffeeId;
  final CatalogEntry? catalogEntry;
  final Purchase? existing;
  final ValueChanged<int>? onAdded;

  /// Gets the bag that was saved, unless a message with an Undo is showing:
  /// nothing should open over it.
  final ValueChanged<Purchase>? onSaved;

  @override
  ConsumerState<PurchaseForm> createState() => _PurchaseFormState();
}

class _PurchaseFormState extends ConsumerState<PurchaseForm> {
  // Work on a copy so cancelling never changes the original.
  late final Purchase p = widget.existing == null
      // Without a library coffee yet, saving sets its id.
      ? Purchase(coffeeId: widget.coffeeId ?? 0, currency: ref.read(settingsProvider).currency)
      : Purchase.fromRow(widget.existing!.toRow());
  late final _price = TextEditingController(text: _priceText(p.price));
  late final _weight = TextEditingController(text: p.weightG?.toString() ?? '');
  late final _shop = TextEditingController(text: p.shop ?? '');
  late final _notes = TextEditingController(text: p.notes ?? '');
  late final String _initial;

  late final _catalogCoffee = widget.catalogEntry?.toCoffee();

  /// Some values were copied from this coffee's previous bag.
  bool _prefilled = false;

  /// "Other" was touched, or its weight is being typed. See [_isOther].
  bool _otherWeight = false;

  /// The sizes the roaster sells, or the usual ones when it does not say.
  static List<int> _sizesOf(Coffee? coffee) {
    final sizes = {for (final p in coffee?.packages ?? const <CoffeePackage>[]) ?p.weightG}.toList()
      ..sort();
    return sizes.isEmpty ? _bagSizes : sizes;
  }

  /// Whether the weight is typed rather than picked from [sizes].
  bool _isOther(List<int> sizes) =>
      _otherWeight ||
      (_weight.text.isNotEmpty && !sizes.contains(int.tryParse(_weight.text.trim())));

  /// A new shop is being typed rather than picked from the known ones.
  bool _newShop = false;

  late bool _moreOpen =
      widget.existing != null ||
      p.openedDate != null ||
      p.finishedDate != null ||
      (p.notes?.isNotEmpty ?? false);

  static String _priceText(double? v) {
    if (v == null) return '';
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
  }

  /// The form shown as chosen: the coffee's own until the bag says otherwise.
  CoffeeForm _formOf(Coffee? coffee) => p.form ?? coffee?.form ?? CoffeeForm.wholeBean;

  String _snapshot() => jsonEncode([
    p.form?.name,
    p.date.millisecondsSinceEpoch,
    p.roastDate?.millisecondsSinceEpoch,
    p.openedDate?.millisecondsSinceEpoch,
    p.finishedDate?.millisecondsSinceEpoch,
    _price.text,
    _weight.text,
    _shop.text,
    _notes.text,
  ]);

  @override
  void initState() {
    super.initState();
    if (widget.existing == null) _prefillFromLastBag();
    _initial = _snapshot();
    // Price per kilo follows what is typed.
    for (final c in [_price, _weight]) {
      c.addListener(_refresh);
    }
  }

  /// A new bag of a coffee is usually the same as the last one.
  void _prefillFromLastBag() {
    final id = widget.coffeeId;
    if (id == null) return;
    final detail = ref.read(coffeeDetailProvider(id)).value;
    final last = detail?.purchases.firstOrNull;
    if (last == null) return;
    p.form = last.form;
    p.currency = last.currency;
    if (last.price != null) _price.text = _priceText(last.price);
    if (last.weightG != null) _weight.text = '${last.weightG}';
    if (last.shop != null) _shop.text = last.shop!;
    _prefilled = last.price != null ||
        last.weightG != null ||
        last.shop != null ||
        _formOf(detail?.coffee) != detail?.coffee.form;
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    for (final c in [_price, _weight, _shop, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  double? get _priceValue => double.tryParse(_price.text.replaceAll(',', '.').trim());

  Coffee? get _coffee {
    final id = widget.coffeeId;
    return id == null ? _catalogCoffee : ref.read(coffeeDetailProvider(id)).value?.coffee;
  }

  Future<void> _save() async {
    p.form = _formOf(_coffee);
    p.price = _priceValue;
    p.weightG = int.tryParse(_weight.text.trim());
    p.shop = _shop.text.trim().isEmpty ? null : _shop.text.trim();
    p.notes = _notes.text.trim().isEmpty ? null : _notes.text.trim();
    final repo = ref.read(repositoryProvider);
    // A new bag means the coffee was bought: it leaves the wishlist.
    final entry = widget.catalogEntry;
    final DateTime? wishlistedAt;
    if (entry != null) {
      wishlistedAt = await repo.catalogWishlistAddedAt(entry.id);
      final added = await repo.buyFromCatalog(entry, p);
      widget.onAdded?.call(added);
    } else {
      wishlistedAt = p.id == null ? await repo.wishlistAddedAt(p.coffeeId) : null;
      await repo.savePurchase(p);
    }
    if (!mounted) return;
    if (wishlistedAt != null) {
      final coffeeId = p.coffeeId;
      showAppMessage(context, 'Removed from Wishlist',
          icon: Icons.bookmark_remove_outlined,
          actionLabel: 'Undo',
          onAction: () => repo.addToWishlist(coffeeId, addedAt: wishlistedAt));
    } else {
      widget.onSaved?.call(p);
    }
    Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete this bag?'),
        content: const Text('This purchase will be permanently deleted. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(repositoryProvider).deletePurchase(p.id!);
    if (mounted) Navigator.pop(context);
  }

  static String? _perKg(double? price, int? weightG, String currency) {
    if (price == null || weightG == null || weightG <= 0) return null;
    return '${NumberFormat.simpleCurrency(name: currency).format(price / weightG * 1000)} / kg';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final id = widget.coffeeId;
    final coffee =
        id == null ? _catalogCoffee : ref.watch(coffeeDetailProvider(id)).value?.coffee;
    final shops = ref.watch(shopsProvider).value ?? const <String>[];
    final weight = int.tryParse(_weight.text.trim());
    final sizes = _sizesOf(coffee);
    final otherWeight = _isOther(sizes);
    final freshness = coffee == null
        ? null
        : Freshness.of(
            coffee,
            form: p.form,
            roastDate: p.roastDate,
            openedDate: p.openedDate,
            finishedDate: p.finishedDate,
          );

    // The current shop first, then the others; a handful at most.
    final shop = _shop.text.trim();
    final shopChoices = [
      if (shop.isNotEmpty) shop,
      ...shops.where((s) => s.toLowerCase() != shop.toLowerCase()),
    ].take(6).toList();
    final typingShop = _newShop || shops.isEmpty;

    return FormScaffold(
      title: widget.existing == null ? 'New bag' : 'Edit bag',
      saveLabel: widget.existing == null ? 'Save bag' : 'Save changes',
      bottomSave: true,
      onSave: _save,
      isDirty: () => _snapshot() != _initial,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          _Ticket(
            coffee: coffee,
            priceField: _PriceField(controller: _price, currency: p.currency),
            perKg: _perKg(_priceValue, weight, p.currency),
            prefilled: _prefilled,
          ),
          _Section(
            icon: Icons.inventory_2_outlined,
            title: 'Format',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<CoffeeForm>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: CoffeeForm.wholeBean,
                        icon: Icon(RemembrewIcons.wholeBean),
                        label: Text('Whole bean'),
                      ),
                      ButtonSegment(
                        value: CoffeeForm.ground,
                        icon: Icon(RemembrewIcons.ground),
                        label: Text('Ground'),
                      ),
                    ],
                    selected: {_formOf(coffee)},
                    onSelectionChanged: (s) => setState(() => p.form = s.first),
                  ),
                ),
                const SizedBox(height: 12),
                ChipChoices<int>(
                  values: sizes,
                  selected: otherWeight ? null : weight,
                  labelOf: (g) => g % 1000 == 0 ? '${g ~/ 1000} kg' : '$g g',
                  onChanged: (g) => setState(() {
                    _otherWeight = false;
                    _weight.text = g?.toString() ?? '';
                  }),
                  trailing: [
                    ChoiceChip(
                      label: const Text('Other'),
                      selected: otherWeight,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (on) => setState(() {
                        _otherWeight = on;
                        if (on || !sizes.contains(weight)) _weight.clear();
                      }),
                    ),
                  ],
                ),
                if (otherWeight) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: 160,
                    child: TextField(
                      controller: _weight,
                      autofocus: _weight.text.isEmpty,
                      // The field stays while it is emptied or says a size.
                      onChanged: (_) => _otherWeight = true,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(hintText: '750', suffixText: 'g'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          _Section(
            icon: Icons.local_fire_department_outlined,
            title: 'Roast date',
            subtitle: 'Printed on the bag',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DateChips(
                  value: p.roastDate,
                  daysAgo: const [1, 3, 7],
                  clearLabel: 'Unknown',
                  onChanged: (d) => setState(() => p.roastDate = d),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  alignment: Alignment.topCenter,
                  child: freshness == null
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: FreshnessTimeline(freshness: freshness),
                        ),
                ),
              ],
            ),
          ),
          _Section(
            icon: Icons.storefront_outlined,
            title: 'Where from',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (shops.isNotEmpty)
                  ChipChoices<String>(
                    values: _newShop ? const [] : shopChoices,
                    selected: _newShop || shop.isEmpty ? null : shop,
                    labelOf: (s) => s,
                    onChanged: (s) => setState(() => _shop.text = s ?? ''),
                    trailing: [
                      ActionChip(
                        avatar: Icon(_newShop ? Icons.list : Icons.add, size: 16),
                        label: Text(_newShop ? 'Pick a known shop' : 'New shop'),
                        onPressed: () => setState(() {
                          _newShop = !_newShop;
                          if (_newShop) _shop.clear();
                        }),
                      ),
                    ],
                  ),
                if (typingShop) ...[
                  if (shops.isNotEmpty) const SizedBox(height: 12),
                  SuggestField(controller: _shop, suggestions: shops, label: ''),
                ],
              ],
            ),
          ),
          _Section(
            icon: Icons.shopping_bag_outlined,
            title: 'Bought',
            child: DateChips(
              value: p.date,
              onChanged: (d) => setState(() {
                p.date = d ?? p.date;
                // Keep opened / finished on or after the day it was bought.
                if (p.openedDate != null && p.openedDate!.isBefore(p.date)) p.openedDate = p.date;
                if (p.finishedDate != null && p.finishedDate!.isBefore(p.openedDate ?? p.date)) {
                  p.finishedDate = p.openedDate ?? p.date;
                }
              }),
            ),
          ),
          _MoreDetails(
            open: _moreOpen,
            onToggle: () => setState(() => _moreOpen = !_moreOpen),
            children: [
              // A bag is bought, then opened, then finished: each step only
              // offers dates from the one before, and "finished" only once
              // it has been opened.
              const FieldTitle('Opened on'),
              DateChips(
                value: p.openedDate,
                clearLabel: 'Not yet',
                firstDate: p.date,
                onChanged: (d) => setState(() {
                  p.openedDate = d;
                  if (d == null) {
                    p.finishedDate = null;
                  } else if (p.finishedDate != null && p.finishedDate!.isBefore(d)) {
                    p.finishedDate = d;
                  }
                }),
              ),
              const SizedBox(height: 16),
              if (p.openedDate != null || p.finishedDate != null) ...[
                const FieldTitle('Finished on'),
                DateChips(
                  value: p.finishedDate,
                  clearLabel: 'Not yet',
                  firstDate: p.openedDate ?? p.date,
                  onChanged: (d) => setState(() => p.finishedDate = d),
                ),
              ] else
                Text(
                  'Once it is opened, you can say when it ran out.',
                  style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              const SizedBox(height: 16),
              const FieldTitle('Notes'),
              TextField(
                controller: _notes,
                minLines: 2,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(hintText: 'Grind setting, how it was stored…'),
              ),
            ],
          ),
          if (widget.existing != null) DeleteButton(label: 'Delete bag', onPressed: _delete),
          if (widget.existing == null && p.finishedDate == null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                'It shows under At home until you mark it as finished.',
                textAlign: TextAlign.center,
                style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ pieces

/// The top card: which coffee, and a big price like a receipt total.
class _Ticket extends StatelessWidget {
  const _Ticket({
    required this.coffee,
    required this.priceField,
    required this.perKg,
    required this.prefilled,
  });
  final Coffee? coffee;
  final Widget priceField;
  final String? perKg;
  final bool prefilled;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Card(
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Row(
              children: [
                if (coffee case final coffee?)
                  CoffeeThumb(coffee: coffee, size: 52, radius: 14)
                else
                  const SizedBox.square(dimension: 52),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        coffee?.name ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        coffee?.displayRoaster ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          CustomPaint(
            size: const Size(double.infinity, 1),
            painter: _DashedLine(scheme.outlineVariant),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
            child: Column(
              children: [
                Text('PRICE', style: t.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                priceField,
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 150),
                  child: Text(
                    perKg ?? 'Add price and size to see the price per kilo',
                    key: ValueKey(perKg),
                    textAlign: TextAlign.center,
                    style: (perKg == null ? t.bodySmall : t.titleSmall)?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (prefilled) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.history, size: 14, color: scheme.onSecondaryContainer),
                        const SizedBox(width: 6),
                        Text(
                          'Filled in from your last bag',
                          style: t.labelMedium?.copyWith(color: scheme.onSecondaryContainer),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A large, borderless amount input centred in the ticket.
class _PriceField extends StatelessWidget {
  const _PriceField({required this.controller, required this.currency});
  final TextEditingController controller;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final symbol = NumberFormat.simpleCurrency(name: currency).currencySymbol;
    final style = t.displaySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -1);
    final currencyText =
        Text(symbol, style: t.headlineSmall?.copyWith(color: scheme.onSurfaceVariant));
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        // An invisible twin of the symbol keeps the amount itself centred
        // under "PRICE", with the symbol hanging off to its right.
        Visibility.maintain(visible: false, child: currencyText),
        const SizedBox(width: 6),
        Flexible(
          child: IntrinsicWidth(
            child: TextField(
              controller: controller,
              textAlign: TextAlign.center,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: style,
              decoration: InputDecoration(
                hintText: '0.00',
                hintStyle: style?.copyWith(color: scheme.outlineVariant),
                filled: false,
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 6),
                constraints: const BoxConstraints(minWidth: 60),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        currencyText,
      ],
    );
  }
}

/// A titled block of the form, with an icon.
class _Section extends StatelessWidget {
  const _Section({required this.icon, required this.title, required this.child, this.subtitle});
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Text(title, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              if (subtitle != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    subtitle!,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Opened / finished / notes, folded away while logging a new bag.
class _MoreDetails extends StatelessWidget {
  const _MoreDetails({required this.open, required this.onToggle, required this.children});
  final bool open;
  final VoidCallback onToggle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'More details',
                            style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            'Opened, finished, notes',
                            style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(Icons.expand_more),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: open
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: children,
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}

/// The perforation of a ticket.
class _DashedLine extends CustomPainter {
  _DashedLine(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    const dash = 6.0, gap = 5.0;
    for (var x = 16.0; x < size.width - 16; x += dash + gap) {
      canvas.drawLine(Offset(x, 0), Offset(x + dash, 0), paint);
    }
  }

  @override
  bool shouldRepaint(_DashedLine old) => old.color != color;
}
