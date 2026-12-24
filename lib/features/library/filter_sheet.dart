import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/catalog/catalog_schema.g.dart' show catalogVarieties;
import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/flavor_wheel.dart';
import '../../domain/varieties.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../edit/form_widgets.dart';

/// The filters of "Search by name", over the Coffee DB.
void showFilterSheet(
  BuildContext context, {
  required CoffeeFilter initial,
  required ValueChanged<CoffeeFilter> onApply,
}) {
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => FilterSheet(initial: initial, onApply: onApply),
  );
}

class FilterSheet extends ConsumerStatefulWidget {
  const FilterSheet({super.key, required this.initial, required this.onApply});
  final CoffeeFilter initial;
  final ValueChanged<CoffeeFilter> onApply;

  /// The countries shown while the copy of the Coffee DB has no coffees.
  static const defaultCountries = [
    'CO', 'ET', 'KE', 'BR', 'GT', 'HN', 'PE', 'CR', 'RW', 'ID', //
  ];

  @override
  ConsumerState<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<FilterSheet> {
  late CoffeeFilter f = widget.initial;

  /// The most common ones in the Coffee DB, and all its varieties.
  List<String> _topCountries = const [];
  List<String> _topVarieties = const [];
  List<String> _catalogVarieties = const [];

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  Future<void> _loadCatalog() async {
    final database = ref.read(catalogDatabaseProvider);
    if (database == null) return;
    final countries = await database.topCountries(10);
    final top = await database.topVarieties(10);
    final all = await database.varieties();
    if (!mounted) return;
    setState(() {
      _topCountries = countries.isEmpty ? FilterSheet.defaultCountries : countries;
      _topVarieties = top;
      _catalogVarieties = all;
    });
  }

  Set<T> _toggle<T>(Set<T> set, T v, bool on) =>
      on ? {...set, v} : ({...set}..remove(v));

  Widget _chips<T>(Iterable<T> values, Set<T> selected, String Function(T) label,
      void Function(Set<T>) onChange) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final v in values)
          FilterChip(
            label: Text(label(v)),
            selected: selected.contains(v),
            onSelected: (on) => onChange(_toggle(selected, v, on)),
          ),
      ],
    );
  }

  Widget _triState(String title, bool? value, ValueChanged<bool?> onChanged,
      {String? yes, String? no}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(child: Text(title)),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: 0, label: Text(l10n.anyShort)),
              ButtonSegment(value: 1, label: Text(yes ?? l10n.yes)),
              ButtonSegment(value: 2, label: Text(no ?? l10n.no)),
            ],
            selected: {value == null ? 0 : (value ? 1 : 2)},
            onSelectionChanged: (s) =>
                onChanged(s.first == 0 ? null : s.first == 1),
          ),
        ],
      ),
    );
  }

  Widget _minSlider({
    required String title,
    required double? value,
    required double min,
    required double max,
    required int divisions,
    required String Function(double) format,
    required ValueChanged<double?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title)),
            Text(value == null ? l10n.any : '≥ ${format(value)}',
                style: Theme.of(context).textTheme.labelLarge),
          ],
        ),
        Slider(
          value: value ?? min,
          min: min,
          max: max,
          divisions: divisions,
          label: value == null ? l10n.any : format(value),
          onChanged: (v) => onChanged(v <= min ? null : v),
        ),
      ],
    );
  }

  List<Widget> _typeSection() => [
        SectionLabel(l10n.type),
        _triState(l10n.specialtyCoffee, f.specialty,
            (v) => setState(() => f = f.copyWith(specialty: v))),
        _triState(l10n.decaf, f.decaf,
            (v) => setState(() => f = f.copyWith(decaf: v))),
        Row(
          children: [
            Expanded(child: Text(l10n.composition)),
            SegmentedButton<Composition?>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: null, label: Text(l10n.anyShort)),
                ButtonSegment(value: Composition.singleOrigin, label: Text(l10n.single)),
                ButtonSegment(value: Composition.blend, label: Text(l10n.blend)),
              ],
              selected: {f.composition},
              onSelectionChanged: (s) =>
                  setState(() => f = f.copyWith(composition: s.first)),
            ),
          ],
        ),
      ];

  static String _countryLabel(String code) =>
      '${countryByCode(code)?.flag ?? ''} ${countryName(code)}';

  List<Widget> _flavourAndProcess() => [
        SectionLabel(l10n.flavourFamily),
        _chips(FlavorCategory.values, f.flavorCategories, (e) => e.label,
            (s) => setState(() => f = f.copyWith(flavorCategories: s))),
        SectionLabel(l10n.process),
        _chips(ProcessMethod.values, f.processes, (e) => e.label,
            (s) => setState(() => f = f.copyWith(processes: s))),
      ];

  List<Widget> _bestForSection() => [
        SectionLabel(l10n.bestFor),
        _chips(BrewTarget.values, f.bestFor, (e) => e.label,
            (s) => setState(() => f = f.copyWith(bestFor: s))),
      ];

  Widget _scaSlider() => _minSlider(
        title: l10n.scaScore,
        value: f.minSca,
        min: 79,
        max: 92,
        divisions: 13,
        format: (v) => v.toStringAsFixed(0),
        onChanged: (v) => setState(() => f = f.copyWith(minSca: v)),
      );

  Widget _altitudeSlider() => _minSlider(
        title: l10n.altitude,
        value: f.minAltitude?.toDouble(),
        min: 0,
        max: 2400,
        divisions: 24,
        format: (v) => '${thousands(v.round())} m',
        onChanged: (v) => setState(() => f = f.copyWith(minAltitude: v?.round())),
      );

  Future<void> _allCountries() async {
    final code = await pickCountry(context);
    if (code == null || !mounted) return;
    setState(() => f = f.copyWith(countries: {...f.countries, code}));
  }

  Future<void> _allVarieties() async {
    final names = <String, String>{};
    for (final v in [..._catalogVarieties.map(canonicalVariety), ...catalogVarieties]) {
      names.putIfAbsent(v.toLowerCase(), () => v);
    }
    final all = [for (final key in names.keys.toList()..sort()) names[key]!];
    final picked = await pickFromList(
      context,
      hint: l10n.searchVariety,
      items: all,
      label: (v) => v,
    );
    if (picked == null || !mounted) return;
    final key = picked.toLowerCase();
    if (f.varieties.any((v) => v.toLowerCase() == key)) return;
    // As its chip writes it, when it already has one.
    final chip = _topVarieties.where((v) => v.toLowerCase() == key).firstOrNull;
    setState(() => f = f.copyWith(varieties: {...f.varieties, chip ?? picked}));
  }

  /// Chips for the [common] values and the chosen ones that are not among
  /// them, then the one that opens the whole list.
  Widget _chipsWithAll({
    required List<String> common,
    required Set<String> selected,
    required String Function(String) label,
    required void Function(Set<String>) onChange,
    required String all,
    required VoidCallback onAll,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final v in [...common, ...selected.where((v) => !common.contains(v))])
          FilterChip(
            label: Text(label(v)),
            selected: selected.contains(v),
            onSelected: (on) => onChange(_toggle(selected, v, on)),
          ),
        ActionChip(label: Text(all), onPressed: onAll),
      ],
    );
  }

  List<Widget> _catalogSections() => [
        ..._typeSection(),
        SectionLabel(l10n.originCountry),
        _chipsWithAll(
          common: _topCountries,
          selected: f.countries,
          label: _countryLabel,
          onChange: (s) => setState(() => f = f.copyWith(countries: s)),
          all: l10n.allCountries,
          onAll: _allCountries,
        ),
        ..._flavourAndProcess(),
        SectionLabel(l10n.variety),
        _chipsWithAll(
          common: _topVarieties,
          selected: f.varieties,
          label: (v) => v,
          onChange: (s) => setState(() => f = f.copyWith(varieties: s)),
          all: l10n.allVarieties,
          onAll: _allVarieties,
        ),
        ..._bestForSection(),
        SectionLabel(l10n.altitudeAndScore),
        _altitudeSlider(),
        _scaSlider(),
      ];

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Text(l10n.filters, style: Theme.of(context).textTheme.titleLarge),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => f = f.clearFilters()),
                  child: Text(l10n.resetFilters),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              children: _catalogSections(),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    widget.onApply(f);
                    Navigator.pop(context);
                  },
                  child: Text(f.activeCount == 0
                      ? l10n.showAll
                      : l10n.applyFilters(f.activeCount)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
