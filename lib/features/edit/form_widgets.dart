import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../data/catalog/catalog_schema.g.dart' show CatalogLimits, catalogVarieties;
import '../../domain/countries.dart';
import '../../domain/flavor_wheel.dart';
import '../common/widgets.dart';

/// Editable list of flavour tags with a flavour-wheel picker.
class TagEditor extends StatelessWidget {
  const TagEditor({
    super.key,
    required this.tags,
    required this.onChanged,
    this.addLabel = 'Add notes',
    this.title = 'Tasting notes',
  });
  final List<String> tags;
  final ValueChanged<List<String>> onChanged;
  final String addLabel;

  /// Heading of the picker sheet, e.g. "Aromas" or "Flavours".
  final String title;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final t in tags)
          FlavorTagChip(tag: t, onDeleted: () => onChanged([...tags]..remove(t))),
        ActionChip(
          avatar: const Icon(Icons.add, size: 18),
          label: Text(addLabel),
          onPressed: () async {
            final result = await showModalBottomSheet<List<String>>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              useSafeArea: true,
              builder: (_) => _TagPickerSheet(initial: tags, title: title),
            );
            if (result != null) onChanged(result);
          },
        ),
      ],
    );
  }
}

class _TagPickerSheet extends StatefulWidget {
  const _TagPickerSheet({required this.initial, required this.title});
  final List<String> initial;
  final String title;

  @override
  State<_TagPickerSheet> createState() => _TagPickerSheetState();
}

class _TagPickerSheetState extends State<_TagPickerSheet> {
  late final List<String> selected = [...widget.initial];
  final _search = TextEditingController();

  bool _has(String t) => selected.any((s) => s.toLowerCase() == t.toLowerCase());

  void _toggle(String t) => setState(() {
        if (_has(t)) {
          selected.removeWhere((s) => s.toLowerCase() == t.toLowerCase());
        } else {
          selected.add(t);
        }
      });

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final custom = _search.text.trim();
    final exists = FlavorCategory.values
        .expand((c) => c.descriptors)
        .any((d) => d.toLowerCase() == q);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      // The sheet shrinks above the keyboard, so the list scrolls and the
      // header with "Done" stays in view while typing.
      builder: (context, scroll) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
              child: Row(children: [
                Expanded(
                  child: Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, selected),
                  child: Text(selected.isEmpty ? 'Done' : 'Done (${selected.length})'),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _search,
                autofocus: false,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search or type a custom note',
                ),
                onChanged: (_) => setState(() {}),
                // Keep the keyboard open after Enter, so the next note can be
                // typed straight away.
                onEditingComplete: () {},
                onSubmitted: (v) {
                  if (v.trim().isNotEmpty && !_has(v.trim())) _toggle(v.trim());
                  _search.clear();
                  setState(() {});
                },
              ),
            ),
            if (custom.isNotEmpty && !exists && !_has(custom))
              ListTile(
                leading: const Icon(Icons.add),
                title: Text('Add "$custom"'),
                onTap: () {
                  _toggle(custom);
                  _search.clear();
                },
              ),
            Expanded(
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                children: [
                  if (selected.isNotEmpty) ...[
                    const SectionLabel('Selected'),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final t in selected)
                        FlavorTagChip(tag: t, onDeleted: () => _toggle(t)),
                    ]),
                  ],
                  for (final cat in FlavorCategory.values)
                    if (cat.descriptors.any((d) => q.isEmpty || d.toLowerCase().contains(q))) ...[
                      SectionLabel(cat.label),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final d in cat.descriptors)
                          if (q.isEmpty || d.toLowerCase().contains(q))
                            FilterChip(
                              label: Text(d),
                              selected: _has(d),
                              selectedColor: cat.color.withValues(alpha: 0.3),
                              onSelected: (_) => _toggle(d),
                            ),
                      ]),
                    ],
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

/// Searchable country picker dialog.
Future<String?> pickCountry(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const _CountryPicker(),
  );
}

class _CountryPicker extends StatefulWidget {
  const _CountryPicker();
  @override
  State<_CountryPicker> createState() => _CountryPickerState();
}

class _CountryPickerState extends State<_CountryPicker> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final list = coffeeCountries
        .where((c) => c.name.toLowerCase().contains(q.toLowerCase()))
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      builder: (context, scroll) => Padding(
        // Keep the results above the keyboard while searching.
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search), hintText: 'Search country'),
                onChanged: (v) => setState(() => q = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: scroll,
                itemCount: list.length,
                itemBuilder: (_, i) => ListTile(
                  leading: Text(list[i].flag, style: const TextStyle(fontSize: 24)),
                  title: Text(list[i].name),
                  subtitle: Text(list[i].continent),
                  onTap: () => Navigator.pop(context, list[i].code),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 0..5 slider where 0 means "not rated".
class ScaleSlider extends StatelessWidget {
  const ScaleSlider({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.low = 'Low',
    this.high = 'High',
  });
  final String label;
  final int? value;
  final ValueChanged<int?> onChanged;
  final String low;
  final String high;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(
      children: [
        SizedBox(width: 96, child: Text(label)),
        Text(low, style: t.labelSmall),
        Expanded(
          child: Slider(
            value: (value ?? 0).toDouble(),
            min: 0,
            max: 5,
            divisions: 5,
            label: value == null ? 'Not set' : '$value',
            onChanged: (v) => onChanged(v == 0 ? null : v.round()),
          ),
        ),
        Text(high, style: t.labelSmall),
        SizedBox(
            width: 24,
            child: Text(value == null ? '–' : '$value',
                textAlign: TextAlign.right, style: t.labelLarge)),
      ],
    );
  }
}

/// Text field with suggestions from previously used values.
class SuggestField extends StatefulWidget {
  const SuggestField({
    super.key,
    required this.controller,
    required this.suggestions,
    required this.label,
  });
  final TextEditingController controller;
  final List<String> suggestions;
  final String label;

  @override
  State<SuggestField> createState() => _SuggestFieldState();
}

class _SuggestFieldState extends State<SuggestField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<String>(
      textEditingController: widget.controller,
      focusNode: _focus,
      optionsBuilder: (v) {
        final q = v.text.trim().toLowerCase();
        if (q.isEmpty) return const Iterable<String>.empty();
        return widget.suggestions
            .where((s) => s.toLowerCase().contains(q) && s.toLowerCase() != q);
      },
      fieldViewBuilder: (context, controller, focus, _) => TextField(
        controller: controller,
        focusNode: focus,
        textCapitalization: TextCapitalization.words,
      ),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240, maxWidth: 360),
            child: ListView(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              children: [
                for (final o in options)
                  ListTile(title: Text(o), onTap: () => onSelected(o)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Looks like a text field but opens a picker when tapped, so it is clear
/// the value can be chosen and changed.
class PickerField extends StatelessWidget {
  const PickerField({
    super.key,
    required this.onTap,
    this.value,
    this.placeholder,
  });
  final String? value;
  final String? placeholder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final hasValue = value != null && value!.trim().isNotEmpty;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          suffixIcon: const Icon(Icons.arrow_drop_down),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: scheme.outlineVariant),
          ),
        ),
        child: Text(
          hasValue ? value! : (placeholder ?? 'Choose'),
          style: hasValue
              ? t.bodyLarge
              : t.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- form layout

/// A clearly separated block of a form: card with an icon + title header.
class FormSection extends StatelessWidget {
  const FormSection({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
  });
  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        // A visible edge so each section clearly starts and ends.
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Icon(icon, size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                Text(title,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700, color: scheme.primary)),
              ]),
              Divider(height: 24, color: scheme.outlineVariant),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// Small field title placed right above an input in simple forms.
class FieldTitle extends StatelessWidget {
  const FieldTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, top: 2),
      child: Text(text,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600)),
    );
  }
}

/// Field name shown above its input (never inside the box).
class Labeled extends StatelessWidget {
  const Labeled({super.key, required this.label, required this.child, this.trailing});
  final String label;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text(label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
            ),
            ?trailing,
          ]),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

/// A field that shows the chosen option and opens a bottom sheet with all
/// the options (single choice). The sheet offers "Not set" to clear it.
class SelectField<T> extends StatelessWidget {
  const SelectField({
    super.key,
    required this.title,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
  });
  final String title;
  final List<T> values;
  final T? selected;
  final String Function(T) labelOf;
  final ValueChanged<T?> onChanged;

  Future<void> _open(BuildContext context) async {
    final picked = await showModalBottomSheet<_Picked<T>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(sheet).size.height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(title, style: Theme.of(sheet).textTheme.titleLarge),
              ),
              for (final v in values)
                ListTile(
                  title: Text(labelOf(v)),
                  trailing: v == selected
                      ? Icon(Icons.check, color: Theme.of(sheet).colorScheme.primary)
                      : null,
                  selected: v == selected,
                  onTap: () => Navigator.pop(sheet, _Picked(v)),
                ),
              ListTile(
                title: const Text('Not set'),
                trailing: selected == null
                    ? Icon(Icons.check, color: Theme.of(sheet).colorScheme.primary)
                    : null,
                onTap: () => Navigator.pop(sheet, _Picked<T>(null)),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) onChanged(picked.value);
  }

  @override
  Widget build(BuildContext context) => PickerField(
        value: selected == null ? null : labelOf(selected as T),
        placeholder: 'Not set',
        onTap: () => _open(context),
      );
}

class _Picked<T> {
  const _Picked(this.value);
  final T? value;
}

/// Like [SelectField] but several options can be ticked.
class MultiSelectField<T> extends StatelessWidget {
  const MultiSelectField({
    super.key,
    required this.title,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
  });
  final String title;
  final List<T> values;
  final Set<T> selected;
  final String Function(T) labelOf;
  final ValueChanged<Set<T>> onChanged;

  Future<void> _open(BuildContext context) async {
    final result = await showModalBottomSheet<Set<T>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) {
        final picked = {...selected};
        return StatefulBuilder(
          builder: (sheet, setState) => SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(sheet).size.height * 0.75),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(title, style: Theme.of(sheet).textTheme.titleLarge),
                  ),
                ),
                Flexible(
                  child: ListView(shrinkWrap: true, children: [
                    for (final v in values)
                      CheckboxListTile(
                        title: Text(labelOf(v)),
                        value: picked.contains(v),
                        onChanged: (on) =>
                            setState(() => on == true ? picked.add(v) : picked.remove(v)),
                      ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(sheet, picked),
                      child: const Text('Done'),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    );
    if (result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) => PickerField(
        value: selected.isEmpty
            ? null
            : [for (final v in values) if (selected.contains(v)) labelOf(v)].join(', '),
        placeholder: 'Not set',
        onTap: () => _open(context),
      );
}

// ------------------------------------------------------------- quick chips

/// A row of single-choice chips. Tapping the selected chip unselects it.
class ChipChoices<T> extends StatelessWidget {
  const ChipChoices({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.trailing = const [],
  });
  final List<T> values;
  final T? selected;
  final String Function(T) labelOf;
  final ValueChanged<T?> onChanged;

  /// Extra chips after the choices, such as "Other".
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final v in values)
          ChoiceChip(
            label: Text(labelOf(v)),
            selected: v == selected,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (on) => onChanged(on ? v : null),
          ),
        ...trailing,
      ],
    );
  }
}

/// Quick date choices: "Today", "Yesterday", "3 days ago"… plus a chip that
/// opens the calendar and shows any other picked date.
class DateChips extends StatelessWidget {
  const DateChips({
    super.key,
    required this.value,
    required this.onChanged,
    this.daysAgo = const [0, 1],
    this.clearLabel,
    this.firstDate,
  });
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  /// Quick choices, in days before today.
  final List<int> daysAgo;

  /// When set, a chip with this label stands for "no date" (value null).
  final String? clearLabel;

  /// Earliest date that makes sense (e.g. a bag can't be opened before it
  /// was bought). Earlier quick choices are left out.
  final DateTime? firstDate;

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static String labelFor(int days) => switch (days) {
        0 => 'Today',
        1 => 'Yesterday',
        7 => '1 week ago',
        14 => '2 weeks ago',
        _ => '$days days ago',
      };

  @override
  Widget build(BuildContext context) {
    final today = _day(DateTime.now());
    final picked = value == null ? null : _day(value!);
    final first = firstDate == null ? null : _day(firstDate!);
    final days = [
      for (final d in daysAgo)
        if (first == null || !today.subtract(Duration(days: d)).isBefore(first)) d,
    ];
    final quick = [for (final d in days) today.subtract(Duration(days: d))];
    final isOther = picked != null && !quick.contains(picked);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < days.length; i++)
          ChoiceChip(
            label: Text(labelFor(days[i])),
            selected: picked == quick[i],
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => onChanged(quick[i]),
          ),
        ChoiceChip(
          avatar: Icon(Icons.calendar_today_outlined,
              size: 16,
              color: isOther ? Theme.of(context).colorScheme.onSecondaryContainer : null),
          label: Text(isOther
              ? DateFormat(picked.year == today.year ? 'MMM d' : 'MMM d, y').format(picked)
              : 'Pick date'),
          selected: isOther,
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          onSelected: (_) async {
            final d = await showDatePicker(
              context: context,
              initialDate: picked ?? (first != null && first.isAfter(today) ? first : today),
              firstDate: first ?? DateTime(2000),
              lastDate: today.add(const Duration(days: 365)),
            );
            if (d != null) onChanged(d);
          },
        ),
        if (clearLabel != null)
          ChoiceChip(
            label: Text(clearLabel!),
            selected: picked == null,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => onChanged(null),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- varieties

/// The varieties of a component as chips with ×, and a chip that opens the
/// list of known varieties (or lets one be typed). At most
/// [CatalogLimits.varieties], each of at most [CatalogLimits.listItem]
/// characters.
class VarietyEditor extends StatelessWidget {
  const VarietyEditor({super.key, required this.varieties, required this.onChanged});
  final List<String> varieties;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final v in varieties)
          InputChip(
            label: Text(v),
            visualDensity: VisualDensity.compact,
            onDeleted: () => onChanged([...varieties]..remove(v)),
          ),
        if (varieties.length < CatalogLimits.varieties)
          ActionChip(
            avatar: const Icon(Icons.add, size: 18),
            label: const Text('Add variety'),
            onPressed: () async {
              final result = await showModalBottomSheet<List<String>>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                useSafeArea: true,
                builder: (_) => _VarietySheet(initial: varieties),
              );
              if (result != null) onChanged(result);
            },
          ),
      ],
    );
  }
}

class _VarietySheet extends StatefulWidget {
  const _VarietySheet({required this.initial});
  final List<String> initial;

  @override
  State<_VarietySheet> createState() => _VarietySheetState();
}

class _VarietySheetState extends State<_VarietySheet> {
  late final List<String> selected = [...widget.initial];
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _has(String v) => selected.any((s) => s.toLowerCase() == v.toLowerCase());
  bool get _full => selected.length >= CatalogLimits.varieties;

  void _toggle(String v) => setState(() {
        if (_has(v)) {
          selected.removeWhere((s) => s.toLowerCase() == v.toLowerCase());
        } else if (!_full) {
          selected.add(v);
        }
      });

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim();
    final lower = q.toLowerCase();
    final shown = [
      for (final v in catalogVarieties)
        if (lower.isEmpty || v.toLowerCase().contains(lower)) v,
    ];
    final known = catalogVarieties.any((v) => v.toLowerCase() == lower);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
            child: Row(children: [
              Expanded(
                child: Text('Varieties', style: Theme.of(context).textTheme.titleLarge),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, selected),
                child: Text(selected.isEmpty ? 'Done' : 'Done (${selected.length})'),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.done,
              inputFormatters: [LengthLimitingTextInputFormatter(CatalogLimits.listItem)],
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search or type a variety',
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (v) {
                if (v.trim().isNotEmpty && !_has(v.trim())) _toggle(v.trim());
                _search.clear();
                setState(() {});
              },
            ),
          ),
          if (_full)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text('At most ${CatalogLimits.varieties} varieties.',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                if (q.isNotEmpty && !known && !_has(q) && !_full)
                  ListTile(
                    leading: const Icon(Icons.add),
                    title: Text('Add "$q"'),
                    onTap: () {
                      _toggle(q);
                      _search.clear();
                    },
                  ),
                for (final v in selected.where((s) => !catalogVarieties.contains(s)))
                  CheckboxListTile(
                    value: true,
                    title: Text(v),
                    onChanged: (_) => _toggle(v),
                  ),
                for (final v in shown)
                  CheckboxListTile(
                    value: _has(v),
                    title: Text(v),
                    onChanged: (!_has(v) && _full) ? null : (_) => _toggle(v),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
