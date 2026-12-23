import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../domain/equipment.dart';
import '../common/form_scaffold.dart';
import '../common/equipment_glyph.dart';
import '../common/widgets.dart';
import '../edit/form_widgets.dart';

/// Create or edit a machine/brewer: name, grinder, drinks and settings.
class EquipmentEditScreen extends ConsumerStatefulWidget {
  const EquipmentEditScreen({super.key, this.equipmentId, this.newType});
  final int? equipmentId;
  final EquipmentType? newType;

  @override
  ConsumerState<EquipmentEditScreen> createState() => _EquipmentEditScreenState();
}

class _EquipmentEditScreenState extends ConsumerState<EquipmentEditScreen> {
  Equipment? _e;
  final _name = TextEditingController();
  final _grinder = TextEditingController();
  final _notes = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  bool get _isNew => widget.equipmentId == null;

  @override
  void initState() {
    super.initState();
    if (_isNew) {
      _load(Equipment.fromTemplate(widget.newType ?? EquipmentType.other));
    } else {
      ref.read(repositoryProvider).getEquipment(widget.equipmentId!).then((e) {
        if (mounted && e != null) setState(() => _load(e.copy()));
      });
    }
  }

  void _load(Equipment e) {
    _e = e;
    _name.text = e.name;
    _grinder.text = e.grinder ?? '';
    _notes.text = e.notes ?? '';
    _initial = _snapshot();
  }

  String? _initial;

  String _snapshot() => _e == null
      ? ''
      : jsonEncode([_e!.toRow(), _name.text, _grinder.text, _notes.text]);

  @override
  void dispose() {
    _name.dispose();
    _grinder.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final e = _e!
      ..name = _name.text.trim()
      ..grinder = _grinder.text.trim().isEmpty ? null : _grinder.text.trim()
      ..notes = _notes.text.trim().isEmpty ? null : _notes.text.trim();
    e.drinkVolumes.removeWhere((d, _) => !e.drinks.contains(d));
    await ref.read(repositoryProvider).saveEquipment(e);
    if (mounted) context.pop(e.id);
  }

  Future<void> _delete() async {
    final repo = ref.read(repositoryProvider);
    final n = await repo.recipeCountFor(_e!.id!);
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Delete ${_e!.name}?'),
        content: Text(n == 0
            ? 'No recipes use it. This cannot be undone.'
            : 'Its $n ${n == 1 ? 'recipe' : 'recipes'} will be permanently deleted from your coffees. '
                'This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await repo.deleteEquipment(_e!.id!);
    if (mounted) context.pop();
  }

  Future<void> _editVolume(String drink) async {
    final e = _e!;
    final ml = await _askVolume(context, drink: drink, current: e.drinkVolumes[drink]);
    if (ml == null) return;
    setState(() {
      if (ml <= 0) {
        e.drinkVolumes.remove(drink);
      } else {
        e.drinkVolumes[drink] = ml;
      }
    });
  }

  String _volumeSummary(Equipment e, String drink) {
    final ml = e.drinkVolumes[drink];
    return ml == null ? 'No volume · tap to set' : '${formatMl(ml)} ml';
  }

  Future<void> _addDrink() async {
    final name = await _askText(context, title: 'Add drink', hint: 'e.g. Cortado, Iced latte');
    if (name != null && name.isNotEmpty && !_e!.drinks.contains(name)) {
      setState(() => _e!.drinks.add(name));
    }
  }

  /// Recipes with a saved value for [p] (0 for equipment not saved yet).
  Future<int> _usage(EquipmentParam p) async => _e!.id == null
      ? 0
      : ref.read(repositoryProvider).recipesUsingParam(_e!.id!, p.key);

  Future<bool> _confirmLosingValues(
      {required String title, required String label, required int count}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text('$count ${count == 1 ? 'recipe has' : 'recipes have'} a value for '
            '"$label". Those values will be cleared when you save this equipment.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Continue')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _removeParam(int i) async {
    final p = _e!.params[i];
    final n = await _usage(p);
    if (!mounted) return;
    if (n > 0 &&
        !await _confirmLosingValues(title: 'Remove "${p.label}"?', label: p.label, count: n)) {
      return;
    }
    setState(() => _e!.params.removeAt(i));
  }

  Future<void> _editParam([int? index]) async {
    final existing = index == null ? null : _e!.params[index];
    var result = await pushFormPage<EquipmentParam>(
        context, (_) => ParamEditorSheet(param: existing?.copy()));
    if (result == null || !mounted) return;
    if (existing != null && result.kind != existing.kind) {
      // Old values do not mean anything with another type of value.
      final n = await _usage(existing);
      if (!mounted) return;
      if (n > 0 &&
          !await _confirmLosingValues(
              title: 'Change the type of "${existing.label}"?',
              label: existing.label,
              count: n)) {
        return;
      }
      result = EquipmentParam(
        key: newParamKey(),
        label: result.label,
        kind: result.kind,
        min: result.min,
        max: result.max,
        step: result.step,
        unit: result.unit,
        options: result.options,
      );
    }
    final updated = result;
    setState(() {
      if (index == null) {
        _e!.params.add(updated);
      } else {
        _e!.params[index] = updated;
      }
    });
  }

  void _moveParam(int i, int delta) {
    final j = i + delta;
    if (j < 0 || j >= _e!.params.length) return;
    setState(() {
      final p = _e!.params.removeAt(i);
      _e!.params.insert(j, p);
    });
  }

  @override
  Widget build(BuildContext context) {
    final e = _e;
    if (e == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    }
    final t = Theme.of(context).textTheme;

    return FormScaffold(
      title: _isNew ? 'New equipment' : 'Edit equipment',
      onSave: _save,
      isDirty: () => _snapshot() != _initial,
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
          children: [
            Row(children: [
              CircleAvatar(child: equipmentGlyph(e.type)),
              const SizedBox(width: 12),
              Expanded(child: Text(e.type.label, style: t.titleMedium)),
            ]),
            const SizedBox(height: 16),
            const FieldTitle('Name *'),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            if (e.type.usesExternalGrinder) ...[
              const SizedBox(height: 12),
              const FieldTitle('Grinder used'),
              TextField(
                controller: _grinder,
                textCapitalization: TextCapitalization.words,
              ),
            ],

            SectionLabel('Drinks',
                trailing: TextButton.icon(
                  onPressed: _addDrink,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add'),
                )),
            if (e.drinks.isEmpty)
              Text('Add the drinks you make with it.', style: t.bodyMedium)
            else ...[
              Text(
                'Tap a drink to set how much it pours. Everything else '
                '(temperature, grind…) is set in each recipe.',
                style: t.bodySmall,
              ),
              const SizedBox(height: 8),
              for (final d in e.drinks)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.only(left: 16, right: 4),
                      title: Text(d),
                      subtitle: Text(_volumeSummary(e, d)),
                      onTap: () => _editVolume(d),
                      trailing: IconButton(
                        tooltip: 'Remove drink',
                        icon: const Icon(Icons.remove_circle_outline, size: 20),
                        onPressed: () => setState(() {
                          e.drinks.remove(d);
                          e.drinkVolumes.remove(d);
                        }),
                      ),
                    ),
                  ),
                ),
            ],

            SectionLabel('Settings',
                trailing: TextButton.icon(
                  onPressed: () => _editParam(),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add'),
                )),
            Text(
              'What you adjust on this equipment. Every recipe made with it will ask for these values.',
              style: t.bodySmall,
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < e.params.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.only(left: 16, right: 4),
                    title: Text(e.params[i].label),
                    subtitle: Text(describeParam(e.params[i])),
                    onTap: () => _editParam(i),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        tooltip: 'Move up',
                        icon: const Icon(Icons.arrow_upward, size: 20),
                        onPressed: i == 0 ? null : () => _moveParam(i, -1),
                      ),
                      IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.remove_circle_outline, size: 20),
                        onPressed: () => _removeParam(i),
                      ),
                    ]),
                  ),
                ),
              ),
            const SectionLabel('Notes'),
            TextField(
              controller: _notes,
              maxLines: 3,
            ),
            if (!_isNew) DeleteButton(label: 'Delete equipment', onPressed: _delete),
          ],
        ),
      ),
    );
  }
}

String describeParam(EquipmentParam p) => switch (p.kind) {
      ParamKind.level => 'Level 1–${p.effectiveMax}',
      ParamKind.grind => 'Grind ${p.effectiveMin}–${p.effectiveMax}',
      ParamKind.number => 'Number${(p.unit ?? '').isEmpty ? '' : ' in ${p.unit}'}',
      ParamKind.text => 'Text',
      ParamKind.choice =>
        p.options.isEmpty ? 'Options (none yet)' : 'Options: ${p.options.join(', ')}',
    };

Future<String?> _askText(BuildContext context, {required String title, String? hint}) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(d, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(d, ctrl.text.trim()), child: const Text('Add')),
      ],
    ),
  );
}

/// "40" or "37.5": a volume without needless decimals.
String formatMl(num ml) =>
    ml == ml.roundToDouble() ? ml.round().toString() : ml.toString();

/// Asks for the ml a drink pours. Returns 0 when the field is cleared,
/// null when cancelled.
Future<num?> _askVolume(BuildContext context, {required String drink, num? current}) {
  final ctrl = TextEditingController(text: current == null ? '' : formatMl(current));
  String? error;
  return showDialog<num>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setLocal) {
        void done() {
          final text = ctrl.text.trim().replaceAll(',', '.');
          if (text.isEmpty) return Navigator.pop(d, 0);
          final n = num.tryParse(text);
          if (n == null || n <= 0) {
            setLocal(() => error = 'Enter a number of ml');
            return;
          }
          Navigator.pop(d, n);
        }

        return AlertDialog(
          title: Text('$drink volume'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              suffixText: 'ml',
              hintText: 'e.g. 40',
              helperText: 'Leave empty for no volume',
              errorText: error,
            ),
            onSubmitted: (_) => done(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
            FilledButton(onPressed: done, child: const Text('Done')),
          ],
        );
      },
    ),
  );
}

/// Defines one setting: its name, kind and range/unit/options.
class ParamEditorSheet extends StatefulWidget {
  const ParamEditorSheet({super.key, this.param});
  final EquipmentParam? param;

  @override
  State<ParamEditorSheet> createState() => _ParamEditorSheetState();
}

class _ParamEditorSheetState extends State<ParamEditorSheet> {
  late final EquipmentParam p = widget.param ??
      EquipmentParam(key: newParamKey(), label: '', kind: ParamKind.number);
  late final _label = TextEditingController(text: p.label);
  late final _min = TextEditingController(text: p.min?.toString() ?? '');
  late final _max = TextEditingController(text: p.max?.toString() ?? '');
  late final _unit = TextEditingController(text: p.unit ?? '');
  late final _options = TextEditingController(text: p.options.join(', '));
  String? _error;
  late final ParamKind _initialKind = p.kind;
  late num _step = p.step ?? 1;
  late final num _initialStep = _step;
  late final String _initialText = _texts();

  String _texts() => [_label, _min, _max, _unit, _options].map((c) => c.text).join('\u0000');

  @override
  void initState() {
    super.initState();
    _initialText; // capture the starting state
    _initialKind;
    _initialStep;
  }

  @override
  void dispose() {
    for (final c in [_label, _min, _max, _unit, _options]) {
      c.dispose();
    }
    super.dispose();
  }

  void _done() {
    final label = _label.text.trim();
    if (label.isEmpty) {
      setState(() => _error = 'Give the setting a name');
      return;
    }
    final min = num.tryParse(_min.text.trim().replaceAll(',', '.'));
    final max = num.tryParse(_max.text.trim().replaceAll(',', '.'));
    if ((p.kind == ParamKind.level || p.kind == ParamKind.grind) && max == null) {
      setState(() => _error = 'Set the highest value');
      return;
    }
    if (p.kind == ParamKind.grind && min != null && max != null && min >= max) {
      setState(() => _error = 'The lowest value must be smaller than the highest');
      return;
    }
    p
      ..label = label
      ..min = p.kind == ParamKind.level ? 1 : (p.kind == ParamKind.grind ? (min ?? 1) : null)
      ..max = (p.kind == ParamKind.level || p.kind == ParamKind.grind) ? max : null
      ..step = p.kind == ParamKind.grind ? _step : p.step
      ..unit = p.kind == ParamKind.number && _unit.text.trim().isNotEmpty ? _unit.text.trim() : null
      ..options = p.kind == ParamKind.choice
          ? _options.text.split(',').map((o) => o.trim()).where((o) => o.isNotEmpty).toList()
          : [];
    Navigator.pop(context, p);
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    return FormScaffold(
      title: widget.param == null ? 'New setting' : 'Edit setting',
      saveLabel: 'Done',
      onSave: _done,
      isDirty: () =>
          p.kind != _initialKind || _texts() != _initialText || _step != _initialStep,
      body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
          children: [
            const FieldTitle('Name'),
            TextField(
              controller: _label,
              autofocus: widget.param == null,
              textCapitalization: TextCapitalization.sentences,
            ),
            gap,
            const FieldTitle('Type of value'),
            DropdownButtonFormField<ParamKind>(
              initialValue: p.kind,
              items: [
                for (final k in ParamKind.values) DropdownMenuItem(value: k, child: Text(k.label)),
              ],
              onChanged: (k) => setState(() => p.kind = k ?? p.kind),
            ),
            gap,
            switch (p.kind) {
              ParamKind.level => Labeled(
                  label: 'Number of levels',
                  child: TextField(controller: _max, keyboardType: TextInputType.number),
                ),
              ParamKind.grind => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  const FieldTitle('Grind range'),
                  Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _min,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(prefixText: 'Finest  '),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _max,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(prefixText: 'Coarsest  '),
                    ),
                  ),
                ]),
                  const SizedBox(height: 16),
                  const Text('Steps on the dial'),
                  const SizedBox(height: 6),
                  SegmentedButton<num>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 1, label: Text('Whole (4)')),
                      ButtonSegment(value: 0.5, label: Text('Halves (4.5)')),
                      ButtonSegment(value: 0.1, label: Text('Tenths (4.3)')),
                    ],
                    selected: {_step},
                    onSelectionChanged: (v) => setState(() => _step = v.first),
                  ),
                ]),
              ParamKind.number => Labeled(
                  label: 'Unit (g, ml, °C, s…)',
                  child: TextField(controller: _unit),
                ),
              ParamKind.choice => Labeled(
                  label: 'Options, separated by commas',
                  child: TextField(controller: _options),
                ),
              ParamKind.text => const SizedBox.shrink(),
            },
            if (_error != null) ...[
              gap,
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            gap,
            Text(
              'This defines the setting only. The actual value is saved in each recipe.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
      ),
    );
  }
}
