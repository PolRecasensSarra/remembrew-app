import 'package:flutter/material.dart';

import '../../domain/equipment.dart';
import '../../l10n/l10n.dart';

/// Inputs for the values of an equipment's settings (levels, grind, numbers,
/// text, options). Writes straight into [values]; used by recipes and by the
/// per-drink defaults of an equipment.
///
/// Give it a new [Key] when [values] is replaced from outside (e.g. defaults
/// applied for another drink) so the text fields are rebuilt.
class ParamValuesEditor extends StatefulWidget {
  const ParamValuesEditor({
    super.key,
    required this.params,
    required this.values,
    required this.onChanged,
  });

  final List<EquipmentParam> params;
  final Map<String, Object?> values;

  /// Called after every user change. [valid] is false while a number field
  /// holds text that is not a number.
  final void Function(bool valid) onChanged;

  @override
  State<ParamValuesEditor> createState() => _ParamValuesEditorState();
}

class _ParamValuesEditorState extends State<ParamValuesEditor> {
  final Map<String, TextEditingController> _fields = {};
  final Set<String> _invalid = {};

  static String _text(Object? v) => switch (v) {
        null => '',
        num n => decimalText(n),
        _ => '$v',
      };

  TextEditingController _field(EquipmentParam p) =>
      _fields.putIfAbsent(p.key, () => TextEditingController(text: _text(widget.values[p.key])));

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed(VoidCallback update) {
    setState(update);
    widget.onChanged(_invalid.isEmpty);
  }

  void _onText(EquipmentParam p, String raw) {
    final text = raw.trim();
    _changed(() {
      _invalid.remove(p.key);
      if (text.isEmpty) {
        widget.values.remove(p.key);
      } else if (p.kind == ParamKind.number) {
        final n = num.tryParse(text.replaceAll(',', '.'));
        if (n == null) {
          _invalid.add(p.key);
          widget.values.remove(p.key);
        } else {
          widget.values[p.key] = n;
        }
      } else {
        widget.values[p.key] = text;
      }
    });
  }

  Widget _input(EquipmentParam p) {
    final t = Theme.of(context).textTheme;
    final values = widget.values;
    final value = values[p.key];
    Widget labelled(Widget child, {bool clearable = true}) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(p.title, style: t.titleSmall)),
              if (clearable && value != null)
                TextButton(
                  onPressed: () => _changed(() => values.remove(p.key)),
                  child: Text(l10n.clear),
                ),
            ]),
            const SizedBox(height: 6),
            child,
          ]),
        );

    switch (p.kind) {
      case ParamKind.level:
        final max = p.effectiveMax.round().clamp(1, 20);
        if (max <= 6) {
          return labelled(
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                emptySelectionAllowed: true,
                segments: [
                  for (var i = 1; i <= max; i++) ButtonSegment(value: i, label: Text('$i')),
                ],
                selected: {if (value is num) value.round()},
                onSelectionChanged: (s) =>
                    _changed(() => s.isEmpty ? values.remove(p.key) : values[p.key] = s.first),
              ),
            ),
          );
        }
        return _slider(p, labelled);
      case ParamKind.grind:
        return _slider(p, labelled);
      case ParamKind.number:
        return labelled(
          TextField(
            controller: _field(p),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (v) => _onText(p, v),
            decoration: InputDecoration(
              suffixText: p.unit,
              errorText: _invalid.contains(p.key) ? l10n.notANumber : null,
            ),
          ),
          clearable: false,
        );
      case ParamKind.text:
        return labelled(
          TextField(
            controller: _field(p),
            onChanged: (v) => _onText(p, v),
          ),
          clearable: false,
        );
      case ParamKind.choice:
        return labelled(
          DropdownButtonFormField<String>(
            initialValue: p.options.contains(value) ? value as String : null,
            items: [for (final o in p.options) DropdownMenuItem(value: o, child: Text(o))],
            onChanged: (o) => _changed(() => o == null ? values.remove(p.key) : values[p.key] = o),
          ),
          clearable: false,
        );
    }
  }

  Widget _slider(EquipmentParam p, Widget Function(Widget) labelled) {
    final t = Theme.of(context).textTheme;
    final values = widget.values;
    final value = values[p.key];
    final min = p.effectiveMin.toDouble();
    final max = p.effectiveMax.toDouble();
    // Grind dials can have half or tenth steps (max one decimal).
    final step = p.kind == ParamKind.grind ? (p.step ?? 1).toDouble() : 1.0;
    num snap(double x) {
      final s = ((x - min) / step).round() * step + min;
      final rounded = double.parse(s.clamp(min, max).toStringAsFixed(1));
      return rounded == rounded.roundToDouble() ? rounded.round() : rounded;
    }

    final v = value is num ? value.toDouble().clamp(min, max) : null;
    void set(double x) => _changed(() => values[p.key] = snap(x));
    return labelled(
      Row(children: [
        IconButton(
          tooltip: l10n.lowerThing(p.title.toLowerCase()),
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: () => set((v ?? min) - step),
        ),
        Expanded(
          child: Slider(
            value: v ?? min,
            min: min,
            max: max,
            divisions: ((max - min) / step).round().clamp(1, 400),
            label: v == null ? l10n.notSet : p.format(v),
            onChanged: set,
          ),
        ),
        IconButton(
          tooltip: l10n.raiseThing(p.title.toLowerCase()),
          icon: const Icon(Icons.add_circle_outline),
          onPressed: () => set((v ?? min) + step),
        ),
        SizedBox(
          width: 52,
          child: Text(v == null ? '–' : p.format(v),
              textAlign: TextAlign.right, style: t.titleMedium),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final p in widget.params) _input(p)],
    );
  }
}
