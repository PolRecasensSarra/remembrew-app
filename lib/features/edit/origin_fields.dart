import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/catalog/catalog_schema.g.dart' show CatalogLimits;
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../domain/varieties.dart';
import '../../l10n/l10n.dart';
import 'form_widgets.dart';
import 'tile_pickers.dart';
import 'variety_field.dart';

/// Fields of one origin component (or of a coffee without origins).
class OriginControllers {
  OriginControllers() : hasWashingStation = false;

  OriginControllers.fromOrigin(Origin o)
      : hasWashingStation = (o.washingStation ?? '').isNotEmpty {
    region.text = o.region ?? '';
    washingStation.text = o.washingStation ?? '';
    _fill(o.producer, o.altitudeMin, o.altitudeMax, o.varieties, o.harvest,
        o.process);
    percent.text = o.percent?.toString() ?? '';
  }

  /// Whether the origin came with a washing station. Few do, so only those
  /// show the field; it stays while editing even if it is emptied.
  final bool hasWashingStation;

  final region = TextEditingController();
  final producer = TextEditingController();
  final washingStation = TextEditingController();
  final altMin = TextEditingController();
  final altMax = TextEditingController();
  final varieties = ValueNotifier<List<String>>(const []);

  /// A variety still being typed, not a chip yet. Saved like the others.
  final varietyInput = TextEditingController();
  final harvest = TextEditingController();
  final percent = TextEditingController();
  final process = ValueNotifier<ProcessMethod?>(null);

  List<TextEditingController> get texts =>
      [region, producer, washingStation, altMin, altMax, varietyInput, harvest, percent];

  /// True when anything but the share is filled in.
  bool get hasContent =>
      [region, producer, washingStation, altMin, altMax, varietyInput, harvest]
          .any((c) => c.text.trim().isNotEmpty) ||
      varieties.value.isNotEmpty ||
      process.value != null;

  /// Everything the user can change here, to detect unsaved edits.
  List<String?> get snapshot => [
        for (final t in texts) t.text,
        varieties.value.join(', '),
        process.value?.name,
      ];

  /// The chips plus whatever is still being typed.
  List<String> get allVarieties =>
      mergeVarieties(varieties.value, splitVarieties(varietyInput.text));

  void _fill(String? p, int? min, int? max, List<String> v, String? h, ProcessMethod? pr) {
    producer.text = p ?? '';
    altMin.text = min?.toString() ?? '';
    altMax.text = max?.toString() ?? '';
    varieties.value = [...v];
    harvest.text = h ?? '';
    process.value = pr;
  }

  static String? _text(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();
  static int? _int(TextEditingController c) => int.tryParse(c.text.trim());

  /// Altitude range; a single value fills both ends.
  (int?, int?) get _altitude {
    final min = _int(altMin), max = _int(altMax);
    return (min ?? max, max ?? min);
  }

  /// Share of the blend, only when it is 1..100.
  int? get percentValue {
    final n = _int(percent);
    return (n == null || n < 1 || n > 100) ? null : n;
  }

  void writeTo(Origin o) {
    final (min, max) = _altitude;
    o
      ..region = _text(region)
      ..producer = _text(producer)
      ..washingStation = _text(washingStation)
      ..altitudeMin = min
      ..altitudeMax = max
      ..varieties = allVarieties
      ..harvest = _text(harvest)
      ..process = process.value
      ..percent = percentValue;
  }

  void dispose() {
    for (final c in texts) {
      c.dispose();
    }
    varieties.dispose();
    process.dispose();
  }
}

String countryLabel(String? code) =>
    '${countryByCode(code)?.flag ?? ''} ${countryName(code)}'.trim();

/// "From" / "To" stay visible inside the box (unlike prefixText, which
/// only shows while typing), next to a lighter example value.
InputDecoration rangeDecoration(BuildContext context, String prefix, String example) =>
    InputDecoration(
      hintText: example,
      prefixIcon: Padding(
        padding: const EdgeInsets.only(left: 14, right: 6),
        child: Text(prefix,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ),
      prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
    );

/// Region, farm, altitude, variety, process, harvest and (for blends) share
/// of one component.
class OriginDetailFields extends StatelessWidget {
  const OriginDetailFields({
    super.key,
    required this.controllers,
    this.showRegion = true,
    this.showPercent = false,
  });
  final OriginControllers controllers;
  final bool showRegion;
  final bool showPercent;

  @override
  Widget build(BuildContext context) {
    final f = controllers;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (showPercent)
        Labeled(
          label: l10n.shareOfBlend,
          child: TextFormField(
            controller: f.percent,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(3),
            ],
            decoration: const InputDecoration(hintText: '50', suffixText: '%'),
            validator: (v) {
              final n = int.tryParse(v?.trim() ?? '');
              if (n == null) return null;
              return (n < 1 || n > 100) ? l10n.between1and100 : null;
            },
          ),
        ),
      if (showRegion)
        Labeled(
          label: l10n.region,
          child: TextField(
            controller: f.region,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(hintText: 'Huila'),
          ),
        ),
      Labeled(
        label: l10n.producerFarm,
        child: TextField(
          controller: f.producer,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Finca El Paraíso'),
        ),
      ),
      if (f.hasWashingStation)
        Labeled(
          label: l10n.washingStation,
          child: TextField(
            key: const ValueKey('washing-station'),
            controller: f.washingStation,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [LengthLimitingTextInputFormatter(CatalogLimits.washingStation)],
          ),
        ),
      Labeled(
        label: l10n.process,
        child: ValueListenableBuilder(
          valueListenable: f.process,
          builder: (context, value, _) => ProcessTiles(
            selected: value,
            onChanged: (p) => f.process.value = p,
          ),
        ),
      ),
      Labeled(
        label: l10n.variety,
        child: VarietyField(chosen: f.varieties, input: f.varietyInput),
      ),
      Labeled(
        label: l10n.altitudeMetres,
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: f.altMin,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: rangeDecoration(context, l10n.rangeFrom, '1700'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: f.altMax,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: rangeDecoration(context, l10n.rangeTo, '1900'),
            ),
          ),
        ]),
      ),
      Labeled(
        label: l10n.harvest,
        child: TextField(
          controller: f.harvest,
          decoration: const InputDecoration(hintText: '2024/25'),
        ),
      ),
    ]);
  }
}

/// One component of a blend as a compact row: country and region, then
/// process, variety, farm and altitude, with its share on the right.
/// Tapping it opens the component's details.
class OriginComponentRow extends StatelessWidget {
  const OriginComponentRow({
    super.key,
    required this.origin,
    required this.controllers,
    required this.onTap,
  });
  final Origin origin;
  final OriginControllers controllers;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final f = controllers;
    String? text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final min = int.tryParse(f.altMin.text), max = int.tryParse(f.altMax.text);
    final title = [countryLabel(origin.countryCode), ?text(f.region)].join(' · ');
    final details = [
      ?f.process.value?.label,
      if (f.allVarieties.isNotEmpty) f.allVarieties.join(', '),
      ?text(f.producer),
      ?formatAltitude(min ?? max, max ?? min),
    ].join(' · ');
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
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                  if (details.isNotEmpty)
                    Text(details,
                        style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ]),
              ),
              if (f.percentValue != null)
                Text('${f.percentValue}%',
                    style: t.titleSmall?.copyWith(color: scheme.primary)),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ]),
          ),
        ),
      ),
    );
  }
}

/// What the component sheet asks the form to do once closed.
enum ComponentSheetResult { done, remove }

/// Edits one blend component in a bottom sheet: country, share and every
/// detail. The fields write straight into [controllers]; [onChangeCountry]
/// picks a new country and returns it.
Future<ComponentSheetResult?> showOriginComponentSheet(
  BuildContext context, {
  required Origin origin,
  required OriginControllers controllers,
  required Future<String?> Function() onChangeCountry,
}) {
  return showModalBottomSheet<ComponentSheetResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheet) {
      final t = Theme.of(sheet).textTheme;
      final scheme = Theme.of(sheet).colorScheme;
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
            child: Row(children: [
              Expanded(child: Text(l10n.blendComponent, style: t.titleMedium)),
              FilledButton(
                onPressed: () => Navigator.pop(sheet, ComponentSheetResult.done),
                child: Text(l10n.done),
              ),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Form(
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: StatefulBuilder(
                  builder: (context, setSheet) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Labeled(
                        label: l10n.country,
                        child: PickerField(
                          value: countryLabel(origin.countryCode),
                          onTap: () async {
                            final code = await onChangeCountry();
                            if (code != null) setSheet(() => origin.countryCode = code);
                          },
                        ),
                      ),
                      OriginDetailFields(controllers: controllers, showPercent: true),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => Navigator.pop(sheet, ComponentSheetResult.remove),
                          icon: Icon(Icons.delete_outline, color: scheme.error),
                          label: Text(l10n.removeComponent,
                              style: TextStyle(color: scheme.error)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ]),
      );
    },
  );
}
