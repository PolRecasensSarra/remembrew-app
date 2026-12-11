import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/catalog/catalog_schema.g.dart' show CatalogLimits;
import '../../domain/enums.dart';
import '../../domain/models.dart';

/// The formats a coffee is sold in, in the Basics section of the form: one
/// row per format (tap to edit it) and "Add format", up to the catalog limit.
class FormatsField extends StatelessWidget {
  const FormatsField({super.key, required this.packages, required this.onChanged});

  /// Never empty: a coffee always has at least one format.
  final List<CoffeePackage> packages;
  final ValueChanged<List<CoffeePackage>> onChanged;

  Future<void> _edit(BuildContext context, int index) async {
    final result = await showFormatSheet(
      context,
      packages[index],
      canRemove: packages.length > 1,
    );
    if (result == null) return;
    final next = [...packages];
    if (result.removed) {
      next.removeAt(index);
    } else {
      next[index] = result.package!;
    }
    onChanged(next);
  }

  Future<void> _add(BuildContext context) async {
    final result = await showFormatSheet(context, CoffeePackage(), canRemove: false);
    if (result?.package == null) return;
    onChanged([...packages, result!.package!]);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < packages.length; i++) ...[
          if (i > 0) const SizedBox(height: 6),
          FormatRow(
            key: ValueKey('format-row-$i'),
            package: packages[i],
            onTap: () => _edit(context, i),
          ),
        ],
        if (packages.length < CatalogLimits.packages)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('add-format'),
              onPressed: () => _add(context),
              icon: const Icon(Icons.add),
              label: const Text('Add format'),
            ),
          ),
      ],
    );
  }
}

/// One format in the form: form and weight, with the barcode underneath.
class FormatRow extends StatelessWidget {
  const FormatRow({super.key, required this.package, required this.onTap});
  final CoffeePackage package;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = package;
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final hasCode = (p.barcode ?? '').isNotEmpty;
    final subtitle = hasCode
        ? p.barcode!
        : p.weightG == null
            ? 'Tap to add weight and barcode'
            : 'No barcode';
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(children: [
              Icon(p.form == CoffeeForm.ground ? Icons.grain : Icons.coffee,
                  size: 20, color: scheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.label, style: t.bodyLarge),
                  Text(subtitle,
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

/// What the format sheet gives back: the edited format, or that it was removed.
class FormatSheetResult {
  const FormatSheetResult.saved(CoffeePackage this.package) : removed = false;
  const FormatSheetResult.removed()
      : package = null,
        removed = true;
  final CoffeePackage? package;
  final bool removed;
}

/// Edits a copy of [package]: form, weight and barcode. Null when dismissed.
Future<FormatSheetResult?> showFormatSheet(
  BuildContext context,
  CoffeePackage package, {
  required bool canRemove,
}) {
  return showModalBottomSheet<FormatSheetResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _FormatSheet(package: package.copy(), canRemove: canRemove),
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
  late final _weight = TextEditingController(text: widget.package.weightG?.toString() ?? '');
  late final _barcode = TextEditingController(text: widget.package.barcode ?? '');
  late CoffeeForm _form = widget.package.form;

  @override
  void dispose() {
    _weight.dispose();
    _barcode.dispose();
    super.dispose();
  }

  void _done() {
    if (!_formKey.currentState!.validate()) return;
    final code = _barcode.text.trim();
    Navigator.of(context).pop(FormatSheetResult.saved(CoffeePackage(
      form: _form,
      weightG: int.tryParse(_weight.text.trim()),
      barcode: code.isEmpty ? null : code,
    )));
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          24, 0, 24, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Format', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            _label('Form'),
            SegmentedButton<CoffeeForm>(
              segments: [
                for (final f in CoffeeForm.values)
                  ButtonSegment(
                      value: f,
                      label: Text(f.label),
                      icon: Icon(f == CoffeeForm.ground ? Icons.grain : Icons.coffee)),
              ],
              selected: {_form},
              onSelectionChanged: (s) => setState(() => _form = s.first),
            ),
            const SizedBox(height: 14),
            _label('Weight'),
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: 140,
                child: TextFormField(
                  key: const ValueKey('format-weight'),
                  controller: _weight,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: const InputDecoration(suffixText: 'g'),
                  validator: (v) {
                    final text = v?.trim() ?? '';
                    if (text.isEmpty) return null;
                    final g = int.tryParse(text);
                    if (g == null || g < 1 || g > CatalogLimits.weightGMax) {
                      return '1 to ${CatalogLimits.weightGMax} g';
                    }
                    return null;
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),
            _label('Barcode'),
            TextFormField(
              key: const ValueKey('format-barcode'),
              controller: _barcode,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.qr_code_2)),
            ),
            const SizedBox(height: 18),
            Row(children: [
              if (widget.canRemove)
                TextButton(
                  key: const ValueKey('remove-format'),
                  style: TextButton.styleFrom(foregroundColor: scheme.error),
                  onPressed: () =>
                      Navigator.of(context).pop(const FormatSheetResult.removed()),
                  child: const Text('Remove format'),
                ),
              const Spacer(),
              FilledButton(
                key: const ValueKey('format-done'),
                onPressed: _done,
                child: const Text('Done'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
