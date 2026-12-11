import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/catalog/catalog_schema.g.dart' show CatalogLimits;
import '../../domain/enums.dart';
import '../../domain/models.dart';
import 'form_widgets.dart';

/// Weight in grams from a text field: only when it is a whole number.
int? weightFrom(TextEditingController c) => int.tryParse(c.text.trim());

/// Form (segments), weight and barcode of one format.
class FormatFields extends StatelessWidget {
  const FormatFields({
    super.key,
    required this.form,
    required this.onFormChanged,
    required this.weight,
    required this.barcode,
  });
  final CoffeeForm form;
  final ValueChanged<CoffeeForm> onFormChanged;
  final TextEditingController weight;
  final TextEditingController barcode;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Labeled(
        label: 'Form',
        child: SegmentedButton<CoffeeForm>(
          segments: [
            for (final f in CoffeeForm.values)
              ButtonSegment(
                  value: f,
                  label: Text(f.label),
                  icon: Icon(f == CoffeeForm.ground ? Icons.grain : Icons.coffee)),
          ],
          selected: {form},
          onSelectionChanged: (s) => onFormChanged(s.first),
        ),
      ),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          flex: 1,
          child: Labeled(
            label: 'Weight',
            child: TextFormField(
              controller: weight,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: const InputDecoration(hintText: '250', suffixText: 'g'),
              validator: (v) {
                final n = int.tryParse(v?.trim() ?? '');
                if (n == null) return null;
                return (n < 1 || n > CatalogLimits.weightGMax)
                    ? 'Between 1 and ${CatalogLimits.weightGMax}'
                    : null;
              },
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: Labeled(
            label: 'Barcode',
            child: TextField(
              controller: barcode,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.qr_code_2)),
            ),
          ),
        ),
      ]),
    ]);
  }
}

/// One format of a coffee with several, as a compact row. Tapping it opens
/// the "Format" sheet.
class FormatRow extends StatelessWidget {
  const FormatRow({super.key, required this.package, required this.onTap});
  final CoffeePackage package;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final code = (package.barcode ?? '').trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            child: Row(children: [
              Icon(package.form == CoffeeForm.ground ? Icons.grain : Icons.coffee,
                  size: 20, color: scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(package.label,
                      style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                  if (code.isNotEmpty)
                    Text('▦ $code',
                        style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ]),
              ),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ]),
          ),
        ),
      ),
    );
  }
}

/// What the format sheet asks the form to do once closed.
enum FormatSheetResult { done, remove }

/// Edits one format in a bottom sheet. Changes are written to [package] when
/// "Done" is pressed with valid values. "Remove format" shows only when
/// [canRemove] (a coffee always keeps one format).
Future<FormatSheetResult?> showFormatSheet(
  BuildContext context, {
  required CoffeePackage package,
  required bool canRemove,
}) {
  return showModalBottomSheet<FormatSheetResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _FormatSheet(package: package, canRemove: canRemove),
  );
}

class _FormatSheet extends StatefulWidget {
  const _FormatSheet({required this.package, required this.canRemove});
  final CoffeePackage package;
  final bool canRemove;

  @override
  State<_FormatSheet> createState() => _FormatSheetState();
}

class _FormatSheetState extends State<_FormatSheet> {
  final _formKey = GlobalKey<FormState>();
  late CoffeeForm _form = widget.package.form;
  late final _weight = TextEditingController(text: widget.package.weightG?.toString() ?? '');
  late final _barcode = TextEditingController(text: widget.package.barcode ?? '');

  @override
  void dispose() {
    _weight.dispose();
    _barcode.dispose();
    super.dispose();
  }

  void _done() {
    if (!_formKey.currentState!.validate()) return;
    final code = _barcode.text.trim();
    widget.package
      ..form = _form
      ..weightG = weightFrom(_weight)
      ..barcode = code.isEmpty ? null : code;
    Navigator.pop(context, FormatSheetResult.done);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
          child: Row(children: [
            Expanded(child: Text('Format', style: t.titleMedium)),
            FilledButton(onPressed: _done, child: const Text('Done')),
          ]),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Form(
              key: _formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FormatFields(
                  form: _form,
                  onFormChanged: (f) => setState(() => _form = f),
                  weight: _weight,
                  barcode: _barcode,
                ),
                if (widget.canRemove)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => Navigator.pop(context, FormatSheetResult.remove),
                      icon: Icon(Icons.delete_outline, color: scheme.error),
                      label: Text('Remove format', style: TextStyle(color: scheme.error)),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
