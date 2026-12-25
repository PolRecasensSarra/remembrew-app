import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/tasting_words.dart';
import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import '../common/filter_menu.dart';
import '../common/form_scaffold.dart';
import '../common/widgets.dart';
import '../edit/form_widgets.dart';

/// Opens "My tasting" for a coffee as a full-screen form.
Future<void> showTastingEditor(BuildContext context, Coffee coffee) =>
    pushFormPage<void>(context, (_) => TastingEditor(coffee: coffee));

/// The personal side of a coffee: rating, sensory profile, aromas, flavours
/// notes and whether you'd buy it again. Kept apart from the coffee's own data,
/// which describes the bag.
class TastingEditor extends ConsumerStatefulWidget {
  const TastingEditor({super.key, required this.coffee});
  final Coffee coffee;

  @override
  ConsumerState<TastingEditor> createState() => _TastingEditorState();
}

class _TastingEditorState extends ConsumerState<TastingEditor> {
  late final Coffee c = widget.coffee.copy();
  late final String _initial = _snapshot();
  bool _saving = false;

  /// The notes offered: the roaster's, the ones of the user and the ones added
  /// now. One that is unmarked stays until the form closes.
  late final List<String> _flavours = _show([], [...c.roasterNotes, ...c.flavorTags]);
  late final List<String> _aromas = _show([], c.aromaTags);

  /// Adds to [shown] the [notes] it does not have yet, however they are written.
  static List<String> _show(List<String> shown, List<String> notes) {
    for (final n in notes) {
      if (!_has(shown, n)) shown.add(n);
    }
    return shown;
  }

  /// Well under what the account takes for a whole coffee.
  static const _notesMax = 2000;

  String _snapshot() => jsonEncode([
        c.rating, c.acidity, c.body, c.sweetness, c.bitterness, c.aftertaste,
        c.aromaTags, c.flavorTags, c.wouldBuyAgain, c.personalNotes,
      ]);

  @override
  void initState() {
    super.initState();
    _initial; // capture the starting state
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await ref.read(repositoryProvider).saveCoffee(c);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return FormScaffold(
      title: l10n.myTasting,
      onSave: _save,
      saving: _saving,
      isDirty: () => _snapshot() != _initial,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
        children: [
          Text(c.name, style: Theme.of(context).textTheme.titleLarge),
          Text(c.displayRoaster, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 16),
          FormSection(title: l10n.overall, icon: Icons.star_outline_rounded, children: [
            _Rating(value: c.rating, onChanged: (v) => setState(() => c.rating = v)),
            Labeled(
              label: l10n.wouldBuyAgainAsk,
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final (label, answer) in [(l10n.yes, true), (l10n.no, false)])
                  FilterPill(
                    label: label,
                    selected: c.wouldBuyAgain == answer,
                    // Again on the marked one: no answer.
                    onTap: () => setState(
                        () => c.wouldBuyAgain = c.wouldBuyAgain == answer ? null : answer),
                  ),
              ]),
            ),
          ]),
          FormSection(
              title: l10n.flavourAndAroma,
              icon: Icons.local_florist_outlined,
              children: [
                Labeled(
                  label: l10n.whatTaste,
                  child: _NotePills(
                    shown: _flavours,
                    tags: c.flavorTags,
                    addLabel: c.roasterNotes.isEmpty ? l10n.addFlavours : l10n.otherFlavours,
                    title: l10n.flavours,
                    onChanged: (v) => setState(() {
                      c.flavorTags = v;
                      _show(_flavours, v);
                    }),
                  ),
                ),
                Labeled(
                  label: l10n.whatSmell,
                  child: _NotePills(
                    shown: _aromas,
                    tags: c.aromaTags,
                    addLabel: l10n.addAromas,
                    title: l10n.aromas,
                    onChanged: (v) => setState(() {
                      c.aromaTags = v;
                      _show(_aromas, v);
                    }),
                  ),
                ),
              ]),
          FormSection(title: l10n.profile, icon: Icons.tune, children: [
            _Steps(l10n.acidity, c.acidity, l10n.scaleLowF, l10n.scaleHighF, (v) => setState(() => c.acidity = v)),
            _Steps(l10n.body, c.body, l10n.scaleLightM, l10n.scaleHeavyM, (v) => setState(() => c.body = v)),
            _Steps(l10n.sweetness, c.sweetness, l10n.scaleLowSweet, l10n.scaleHighSweet, (v) => setState(() => c.sweetness = v)),
            _Steps(
                l10n.bitterness, c.bitterness, l10n.scaleLowBitter, l10n.scaleHighBitter, (v) => setState(() => c.bitterness = v)),
            _Steps(
                l10n.aftertaste, c.aftertaste, l10n.scaleShort, l10n.scaleLong, (v) => setState(() => c.aftertaste = v)),
            const SizedBox(height: 6),
          ]),
          FormSection(title: l10n.notes, icon: Icons.notes, children: [
            TextFormField(
              key: const ValueKey('personal-notes'),
              initialValue: c.personalNotes,
              minLines: 3,
              maxLines: null,
              textCapitalization: TextCapitalization.sentences,
              keyboardType: TextInputType.multiline,
              inputFormatters: [LengthLimitingTextInputFormatter(_notesMax)],
              onChanged: (v) => c.personalNotes = v.trim().isEmpty ? null : v.trim(),
            ),
            const SizedBox(height: 14),
          ]),
        ],
      ),
    );
  }
}

bool _has(List<String> notes, String note) =>
    notes.any((n) => noteKey(n) == noteKey(note));

/// The stars, with "Clear" beside the title once there is a rating.
class _Rating extends StatelessWidget {
  const _Rating({required this.value, required this.onChanged});
  final double? value;
  final ValueChanged<double?> onChanged;

  @override
  Widget build(BuildContext context) {
    // "Clear" is touched in the title and in the empty space around it: 26
    // here and 22 over it make 48, without moving anything.
    return TallerHit(
      above: 22,
      below: 0,
      child: Stack(children: [
        Labeled(
          label: l10n.rating,
          trailing: value == null
              ? null
              : ExcludeSemantics(
                  child: Text(l10n.clear,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w500)),
                ),
          child: RatingInput(value: value, showValue: false, onChanged: onChanged),
        ),
        if (value != null)
          Positioned(
            top: 0,
            right: 0,
            width: 72,
            height: 26,
            child: Semantics(
              button: true,
              label: l10n.clear,
              child: GestureDetector(
                key: const ValueKey('clear-rating'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(null),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Notes to touch, and the button that opens all the others.
class _NotePills extends StatelessWidget {
  const _NotePills({
    required this.shown,
    required this.tags,
    required this.addLabel,
    required this.title,
    required this.onChanged,
  });
  final List<String> shown;

  /// The marked ones.
  final List<String> tags;
  final String addLabel;

  /// Heading of the sheet with all the notes.
  final String title;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final n in shown)
        FilterPill(
          label: noteLabel(n),
          dot: categoryOfTag(n)?.color ?? scheme.outline,
          selectedDot: scheme.onPrimary,
          selected: _has(tags, n),
          onTap: () => onChanged(_has(tags, n)
              ? [
                  for (final t in tags)
                    if (noteKey(t) != noteKey(n)) t
                ]
              : [...tags, savedNote(n)]),
        ),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.only(left: 10, right: 14),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          side: BorderSide(color: scheme.outlineVariant),
        ),
        onPressed: () async {
          final picked = await pickTags(context, initial: tags, title: title);
          if (picked != null && context.mounted) onChanged(picked);
        },
        icon: const Icon(Icons.add, size: 18),
        label: Text(addLabel),
      ),
    ]);
  }
}

/// A 1–5 score as a bar of five steps: touching one fills up to it, and
/// touching the last filled one again leaves it empty.
class _Steps extends StatelessWidget {
  const _Steps(this.label, this.value, this.low, this.high, this.onChanged);
  final String label;
  final int? value;
  final String low;
  final String high;
  final ValueChanged<int?> onChanged;

  static String _describe(int? v) => v == null ? l10n.notSet : l10n.valueOf5(v);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final small = t.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final filled = value ?? 0;
    final more = filled < 5 ? filled + 1 : 5;
    final less = filled > 1 ? filled - 1 : null;

    final bar = Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(children: [
        Row(children: [
          for (var i = 1; i <= 5; i++)
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(i == 1 ? 0 : 2, 10, i == 5 ? 0 : 2, 6),
                child: Container(
                  height: 12,
                  decoration: BoxDecoration(
                    color: filled >= i
                        ? scheme.primary
                        : scheme.outlineVariant.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
        ]),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [Text(low, style: small), Text(high, style: small)],
        ),
      ]),
    );
    // Each step is touched in all the height of the row, not only in its bar.
    final steps = Stack(children: [
      bar,
      Positioned.fill(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 1; i <= 5; i++)
            Expanded(
              child: GestureDetector(
                key: ValueKey('${label.toLowerCase()}-$i'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(value == i ? null : i),
              ),
            ),
        ]),
      ),
    ]);
    final name = Text(label, style: t.bodyMedium);
    // Beside the bar, or over it when the text is large.
    final large = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.2;

    return Semantics(
      container: true,
      label: label,
      value: _describe(value),
      increasedValue: _describe(more),
      decreasedValue: _describe(less),
      onIncrease: () => onChanged(more),
      onDecrease: () => onChanged(less),
      child: ExcludeSemantics(
        child: large
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, steps])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 92,
                  child: Padding(padding: const EdgeInsets.only(top: 6), child: name),
                ),
                Expanded(child: steps),
              ]),
      ),
    );
  }
}
