import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/catalog/catalog_schema.g.dart' show CatalogLimits;
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import 'form_widgets.dart';
import 'tile_pickers.dart';

/// Fields of one origin component (or of a coffee without origins).
class OriginControllers {
  OriginControllers();

  OriginControllers.fromOrigin(Origin o) {
    region.text = o.region ?? '';
    _fill(o.producer, o.altitudeMin, o.altitudeMax, o.varieties, o.harvest, o.process);
    washingStation.text = o.washingStation ?? '';
    processDetail.text = o.processDetail ?? '';
    percent.text = o.percent?.toString() ?? '';
  }

  final region = TextEditingController();
  final producer = TextEditingController();
  final altMin = TextEditingController();
  final altMax = TextEditingController();
  final washingStation = TextEditingController();
  final processDetail = TextEditingController();
  final varieties = ValueNotifier<List<String>>([]);
  final harvest = TextEditingController();
  final percent = TextEditingController();
  final process = ValueNotifier<ProcessMethod?>(null);

  List<TextEditingController> get texts => [
        region, producer, washingStation, processDetail, altMin, altMax, harvest, percent,
      ];

  /// True when anything but the share is filled in.
  bool get hasContent =>
      [region, producer, washingStation, processDetail, altMin, altMax, harvest]
          .any((c) => c.text.trim().isNotEmpty) ||
      varieties.value.isNotEmpty ||
      process.value != null;

  /// Everything the user can change here, to detect unsaved edits.
  List<String?> get snapshot =>
      [for (final t in texts) t.text, process.value?.name, varieties.value.join('\n')];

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
      ..altitudeMin = min
      ..altitudeMax = max
      ..washingStation = _text(washingStation)
      ..processDetail = _text(processDetail)
      ..varieties = [...varieties.value]
      ..harvest = _text(harvest)
      ..process = process.value
      ..percent = percentValue;
  }

  void dispose() {
    for (final c in texts) {
      c.dispose();
    }
    process.dispose();
    varieties.dispose();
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
          label: 'Share of the blend',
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
              return (n < 1 || n > 100) ? 'Between 1 and 100' : null;
            },
          ),
        ),
      if (showRegion)
        Labeled(
          label: 'Region',
          child: TextField(
            controller: f.region,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [LengthLimitingTextInputFormatter(CatalogLimits.region)],
            decoration: const InputDecoration(hintText: 'Huila'),
          ),
        ),
      Labeled(
        label: 'Producer / farm',
        child: TextField(
          controller: f.producer,
          textCapitalization: TextCapitalization.words,
          inputFormatters: [LengthLimitingTextInputFormatter(CatalogLimits.producer)],
          decoration: const InputDecoration(hintText: 'Finca El Paraíso'),
        ),
      ),
      Labeled(
        label: 'Washing station',
        child: TextField(
          controller: f.washingStation,
          textCapitalization: TextCapitalization.words,
          inputFormatters: [LengthLimitingTextInputFormatter(CatalogLimits.washingStation)],
          decoration: const InputDecoration(hintText: 'Kebado'),
        ),
      ),
      Labeled(
        label: 'Process',
        child: ValueListenableBuilder(
          valueListenable: f.process,
          builder: (context, value, _) => ProcessTiles(
            selected: value,
            onChanged: (p) => f.process.value = p,
          ),
        ),
      ),
      Labeled(
        label: 'Process detail',
        child: TextField(
          controller: f.processDetail,
          inputFormatters: [LengthLimitingTextInputFormatter(CatalogLimits.processDetail)],
          decoration: const InputDecoration(hintText: '72 h anaerobic fermentation'),
        ),
      ),
      Labeled(
        label: 'Variety',
        child: ValueListenableBuilder(
          valueListenable: f.varieties,
          builder: (context, value, _) => VarietyEditor(
            varieties: value,
            onChanged: (v) => f.varieties.value = v,
          ),
        ),
      ),
      Labeled(
        label: 'Altitude (m)',
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: f.altMin,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: rangeDecoration(context, 'From', '1700'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: f.altMax,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: rangeDecoration(context, 'To', '1900'),
            ),
          ),
        ]),
      ),
      Labeled(
        label: 'Harvest',
        child: TextField(
          controller: f.harvest,
          inputFormatters: [LengthLimitingTextInputFormatter(CatalogLimits.harvest)],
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
    final varieties = f.varieties.value.join(', ');
    final details = [
      ?f.process.value?.label,
      if (varieties.isNotEmpty) varieties,
      ?text(f.producer),
      ?text(f.washingStation),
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
              Expanded(child: Text('Blend component', style: t.titleMedium)),
              FilledButton(
                onPressed: () => Navigator.pop(sheet, ComponentSheetResult.done),
                child: const Text('Done'),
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
                        label: 'Country',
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
                          label: Text('Remove component',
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
