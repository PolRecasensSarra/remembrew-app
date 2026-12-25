import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../domain/equipment.dart';
import '../../l10n/l10n.dart';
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
        title: Text(l10n.deleteNamedAsk(_e!.name)),
        content: Text(n == 0
            ? l10n.noRecipesUseIt
            : l10n.recipesLost(n)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(l10n.delete)),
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
    return ml == null ? l10n.noVolume : '${formatMl(ml)} ml';
  }

  Future<void> _addDrink() async {
    final name = await _askText(context, title: l10n.addDrink, hint: l10n.addDrinkHint);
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
        content: Text(l10n.valuesLost(count, label)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(l10n.continueAction)),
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
        !await _confirmLosingValues(title: l10n.removeSettingAsk(p.title), label: p.title, count: n)) {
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
              title: l10n.changeTypeAsk(existing.title),
              label: existing.title,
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
      title: _isNew ? l10n.newEquipment : l10n.editEquipment,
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
            FieldTitle(l10n.nameRequired),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              validator: (v) => (v == null || v.trim().isEmpty) ? l10n.required : null,
            ),
            if (e.type.usesExternalGrinder) ...[
              const SizedBox(height: 12),
              FieldTitle(l10n.grinderUsed),
              TextField(
                controller: _grinder,
                textCapitalization: TextCapitalization.words,
              ),
            ],

            SectionLabel(l10n.drinks,
                trailing: TextButton.icon(
                  onPressed: _addDrink,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(l10n.add),
                )),
            if (e.drinks.isEmpty)
              Text(l10n.addDrinksInfo, style: t.bodyMedium)
            else ...[
              Text(
                l10n.drinksInfo,
                style: t.bodySmall,
              ),
              const SizedBox(height: 8),
              for (final d in e.drinks)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.only(left: 16, right: 4),
                      title: Text(equipmentTerm(d)),
                      subtitle: Text(_volumeSummary(e, d)),
                      onTap: () => _editVolume(d),
                      trailing: IconButton(
                        tooltip: l10n.removeDrink,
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

            SectionLabel(l10n.equipmentParams,
                trailing: TextButton.icon(
                  onPressed: () => _editParam(),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(l10n.add),
                )),
            Text(
              l10n.equipmentParamsInfo,
              style: t.bodySmall,
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < e.params.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.only(left: 16, right: 4),
                    title: Text(e.params[i].title),
                    subtitle: Text(describeParam(e.params[i])),
                    onTap: () => _editParam(i),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        tooltip: l10n.moveUp,
                        icon: const Icon(Icons.arrow_upward, size: 20),
                        onPressed: i == 0 ? null : () => _moveParam(i, -1),
                      ),
                      IconButton(
                        tooltip: l10n.remove,
                        icon: const Icon(Icons.remove_circle_outline, size: 20),
                        onPressed: () => _removeParam(i),
                      ),
                    ]),
                  ),
                ),
              ),
            SectionLabel(l10n.notes),
            TextField(
              controller: _notes,
              maxLines: 3,
            ),
            if (!_isNew) DeleteButton(label: l10n.deleteEquipment, onPressed: _delete),
          ],
        ),
      ),
    );
  }
}

String describeParam(EquipmentParam p) => switch (p.kind) {
      ParamKind.level => l10n.describeLevel(p.effectiveMax),
      ParamKind.grind => l10n.describeGrind(p.effectiveMin, p.effectiveMax),
      ParamKind.number => (p.unit ?? '').isEmpty ? l10n.describeNumber : l10n.describeNumberIn(p.unit!),
      ParamKind.text => l10n.describeText,
      ParamKind.choice =>
        p.options.isEmpty ? l10n.describeNoOptions : l10n.describeOptions(p.options.join(', ')),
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
        TextButton(onPressed: () => Navigator.pop(d), child: Text(l10n.cancel)),
        FilledButton(onPressed: () => Navigator.pop(d, ctrl.text.trim()), child: Text(l10n.add)),
      ],
    ),
  );
}

/// "40" or "37.5": a volume without needless decimals.
String formatMl(num ml) => decimalText(ml);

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
            setLocal(() => error = l10n.enterMl);
            return;
          }
          Navigator.pop(d, n);
        }

        return AlertDialog(
          title: Text(l10n.drinkVolume(equipmentTerm(drink))),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              suffixText: 'ml',
              hintText: l10n.mlHint,
              helperText: l10n.emptyNoVolume,
              errorText: error,
            ),
            onSubmitted: (_) => done(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: Text(l10n.cancel)),
            FilledButton(onPressed: done, child: Text(l10n.done)),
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
  late final _label = TextEditingController(text: p.title);
  late final _min = TextEditingController(text: p.min == null ? '' : decimalText(p.min!));
  late final _max = TextEditingController(text: p.max == null ? '' : decimalText(p.max!));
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
      setState(() => _error = l10n.settingNeedsName);
      return;
    }
    final min = num.tryParse(_min.text.trim().replaceAll(',', '.'));
    final max = num.tryParse(_max.text.trim().replaceAll(',', '.'));
    if ((p.kind == ParamKind.level || p.kind == ParamKind.grind) && max == null) {
      setState(() => _error = l10n.setHighest);
      return;
    }
    if (p.kind == ParamKind.grind && min != null && max != null && min >= max) {
      setState(() => _error = l10n.lowestSmaller);
      return;
    }
    p
      // The name of a template stays as it was saved unless it is changed.
      ..label = label == p.title ? p.label : label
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
      title: widget.param == null ? l10n.newSetting : l10n.editSetting,
      saveLabel: l10n.done,
      onSave: _done,
      isDirty: () =>
          p.kind != _initialKind || _texts() != _initialText || _step != _initialStep,
      body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
          children: [
            FieldTitle(l10n.name),
            TextField(
              controller: _label,
              autofocus: widget.param == null,
              textCapitalization: TextCapitalization.sentences,
            ),
            gap,
            FieldTitle(l10n.typeOfValue),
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
                  label: l10n.numberOfLevels,
                  child: TextField(controller: _max, keyboardType: TextInputType.number),
                ),
              ParamKind.grind => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  FieldTitle(l10n.grindRange),
                  Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _min,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(prefixText: '${l10n.finest}  '),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _max,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(prefixText: '${l10n.coarsest}  '),
                    ),
                  ),
                ]),
                  const SizedBox(height: 16),
                  Text(l10n.dialSteps),
                  const SizedBox(height: 6),
                  SegmentedButton<num>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: 1, label: Text(l10n.stepWhole)),
                      ButtonSegment(value: 0.5, label: Text(l10n.stepHalves)),
                      ButtonSegment(value: 0.1, label: Text(l10n.stepTenths)),
                    ],
                    selected: {_step},
                    onSelectionChanged: (v) => setState(() => _step = v.first),
                  ),
                ]),
              ParamKind.number => Labeled(
                  label: l10n.unitHint,
                  child: TextField(controller: _unit),
                ),
              ParamKind.choice => Labeled(
                  label: l10n.optionsHint,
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
              l10n.definesOnly,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
      ),
    );
  }
}
