import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/models.dart';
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
      title: 'My tasting',
      onSave: _save,
      saving: _saving,
      isDirty: () => _snapshot() != _initial,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
        children: [
          Text(c.name, style: Theme.of(context).textTheme.titleLarge),
          Text(c.displayRoaster, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 16),
          FormSection(title: 'Overall', icon: Icons.star_outline_rounded, children: [
            Labeled(
              label: 'Rating',
              child: RatingInput(value: c.rating, onChanged: (v) => setState(() => c.rating = v)),
            ),
            Labeled(
              label: 'Would buy again?',
              child: Align(
                alignment: Alignment.centerLeft,
                child: SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 0, label: Text('–')),
                    ButtonSegment(value: 1, icon: Icon(Icons.thumb_up_outlined)),
                    ButtonSegment(value: 2, icon: Icon(Icons.thumb_down_outlined)),
                  ],
                  selected: {c.wouldBuyAgain == null ? 0 : (c.wouldBuyAgain! ? 1 : 2)},
                  onSelectionChanged: (s) =>
                      setState(() => c.wouldBuyAgain = s.first == 0 ? null : s.first == 1),
                ),
              ),
            ),
          ]),
          FormSection(title: 'Profile', icon: Icons.tune, children: [
            ScaleSlider(
                label: 'Acidity', value: c.acidity, onChanged: (v) => setState(() => c.acidity = v)),
            ScaleSlider(
                label: 'Body',
                value: c.body,
                low: 'Light',
                high: 'Heavy',
                onChanged: (v) => setState(() => c.body = v)),
            ScaleSlider(
                label: 'Sweetness',
                value: c.sweetness,
                onChanged: (v) => setState(() => c.sweetness = v)),
            ScaleSlider(
                label: 'Bitterness',
                value: c.bitterness,
                onChanged: (v) => setState(() => c.bitterness = v)),
            ScaleSlider(
                label: 'Aftertaste',
                value: c.aftertaste,
                low: 'Short',
                high: 'Long',
                onChanged: (v) => setState(() => c.aftertaste = v)),
            const SizedBox(height: 10),
          ]),
          FormSection(title: 'Aroma and flavour', icon: Icons.local_florist_outlined, children: [
            Labeled(
              label: 'What does it smell like?',
              child: TagEditor(
                tags: c.aromaTags,
                addLabel: 'Add aromas',
                title: 'Aromas',
                onChanged: (v) => setState(() => c.aromaTags = v),
              ),
            ),
            Labeled(
              label: 'What does it taste like?',
              child: TagEditor(
                tags: c.flavorTags,
                addLabel: 'Add flavours',
                title: 'Flavours',
                onChanged: (v) => setState(() => c.flavorTags = v),
              ),
            ),
          ]),
          FormSection(title: 'Notes', icon: Icons.notes, children: [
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
