import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/catalog/catalog_schema.g.dart' show catalogVarieties;
import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/flavor_wheel.dart';
import '../../domain/varieties.dart';
import '../common/widgets.dart';
import '../edit/form_widgets.dart';

/// Which coffees the sheet filters, and so which sections it has: the
/// Coffee DB has nothing personal, and has varieties.
enum FilterSheetKind { library, catalog }

void showFilterSheet(
  BuildContext context, {
  required CoffeeFilter initial,
  required ValueChanged<CoffeeFilter> onApply,
  FilterSheetKind kind = FilterSheetKind.library,
}) {
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => FilterSheet(initial: initial, onApply: onApply, kind: kind),
  );
}

class FilterSheet extends ConsumerStatefulWidget {
  const FilterSheet({
    super.key,
    required this.initial,
    required this.onApply,
    this.kind = FilterSheetKind.library,
  });
  final CoffeeFilter initial;
  final ValueChanged<CoffeeFilter> onApply;
  final FilterSheetKind kind;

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
    if (widget.kind == FilterSheetKind.catalog) _loadCatalog();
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
      {String yes = 'Yes', String no = 'No'}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(child: Text(title)),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              const ButtonSegment(value: 0, label: Text('Any')),
              ButtonSegment(value: 1, label: Text(yes)),
              ButtonSegment(value: 2, label: Text(no)),
            ],
            selected: {value == null ? 0 : (value ? 1 : 2)},
            onSelectionChanged: (s) =>
                onChanged(s.first == 0 ? null : s.first == 1),
          ),
        ],
      ),
    );
  }

  /// Levels shown for a 1–5 tasting scale: Low = 1–2, Medium = 3, High = 4–5.
  static const _bands = [NumRange<int>(1, 2), NumRange<int>(3, 3), NumRange<int>(4, 5)];

  Widget _level(String title, NumRange<int> r, ValueChanged<NumRange<int>> onChanged,
      {List<String> names = const ['Low', 'Medium', 'High']}) {
    final selected = _bands.indexOf(r); // -1 = Any (or a legacy custom range)
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(value: -1, label: Text('Any')),
                for (var i = 0; i < 3; i++)
                  ButtonSegment(value: i, label: Text(names[i])),
              ],
              selected: {selected},
              onSelectionChanged: (v) => onChanged(
                  v.first == -1 ? const NumRange<int>() : _bands[v.first]),
            ),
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
            Text(value == null ? 'Any' : '≥ ${format(value)}',
                style: Theme.of(context).textTheme.labelLarge),
          ],
        ),
        Slider(
          value: value ?? min,
          min: min,
          max: max,
          divisions: divisions,
          label: value == null ? 'Any' : format(value),
          onChanged: (v) => onChanged(v <= min ? null : v),
        ),
      ],
    );
  }

  List<Widget> _typeSection() => [
        const SectionLabel('Type'),
        _triState('Specialty coffee', f.specialty,
            (v) => setState(() => f = f.copyWith(specialty: v))),
        _triState('Decaf', f.decaf,
            (v) => setState(() => f = f.copyWith(decaf: v))),
        Row(
          children: [
            const Expanded(child: Text('Composition')),
            SegmentedButton<Composition?>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: null, label: Text('Any')),
                ButtonSegment(value: Composition.singleOrigin, label: Text('Single')),
                ButtonSegment(value: Composition.blend, label: Text('Blend')),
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
        const SectionLabel('Flavour family'),
        _chips(FlavorCategory.values, f.flavorCategories, (e) => e.label,
            (s) => setState(() => f = f.copyWith(flavorCategories: s))),
        const SectionLabel('Process'),
        _chips(ProcessMethod.values, f.processes, (e) => e.label,
            (s) => setState(() => f = f.copyWith(processes: s))),
      ];

  List<Widget> _bestForSection() => [
        const SectionLabel('Best for'),
        _chips(BrewTarget.values, f.bestFor, (e) => e.label,
            (s) => setState(() => f = f.copyWith(bestFor: s))),
      ];

  Widget _scaSlider() => _minSlider(
        title: 'SCA score',
        value: f.minSca,
        min: 79,
        max: 92,
        divisions: 13,
        format: (v) => v.toStringAsFixed(0),
        onChanged: (v) => setState(() => f = f.copyWith(minSca: v)),
      );

  Widget _altitudeSlider() => _minSlider(
        title: 'Altitude',
        value: f.minAltitude?.toDouble(),
        min: 0,
        max: 2400,
        divisions: 24,
        format: (v) => '${v.round()} m',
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
      hint: 'Search variety',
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
        const SectionLabel('Origin country'),
        _chipsWithAll(
          common: _topCountries,
          selected: f.countries,
          label: _countryLabel,
          onChange: (s) => setState(() => f = f.copyWith(countries: s)),
          all: 'All countries…',
          onAll: _allCountries,
        ),
        ..._flavourAndProcess(),
        const SectionLabel('Variety'),
        _chipsWithAll(
          common: _topVarieties,
          selected: f.varieties,
          label: (v) => v,
          onChange: (s) => setState(() => f = f.copyWith(varieties: s)),
          all: 'All varieties…',
          onAll: _allVarieties,
        ),
        ..._bestForSection(),
        const SectionLabel('Altitude & score'),
        _altitudeSlider(),
        _scaSlider(),
      ];

  List<Widget> _librarySections() {
    final countries = ref.watch(usedCountriesProvider).value ?? const [];
    final roasters = ref.watch(roastersProvider).value ?? const [];
    final equipment = ref.watch(equipmentListProvider).value ?? const [];
    return [
      ..._typeSection(),
      const SizedBox(height: 8),
      _chips(CoffeeForm.values, f.forms, (e) => e.label,
          (s) => setState(() => f = f.copyWith(forms: s))),
      const SectionLabel('Origin country'),
      if (countries.isEmpty)
        const Text('Countries appear here once your coffees have an origin.')
      else
        _chips(countries, f.countries, _countryLabel,
            (s) => setState(() => f = f.copyWith(countries: s))),
      const SectionLabel('Roast level'),
      _chips(RoastLevel.values, f.roastLevels, (e) => e.label,
          (s) => setState(() => f = f.copyWith(roastLevels: s))),
      const SectionLabel('My tasting profile'),
      _level('Acidity', f.acidity, (r) => setState(() => f = f.copyWith(acidity: r))),
      _level('Body', f.body, (r) => setState(() => f = f.copyWith(body: r)),
          names: const ['Light', 'Medium', 'Full']),
      Text(
        'Uses the 1–5 scores from your own tasting: Low/Light = 1–2, '
        'Medium = 3, High/Full = 4–5. Coffees you have not scored are hidden '
        'while a level is selected.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      ..._flavourAndProcess(),
      ..._bestForSection(),
      const SectionLabel('Scores'),
      _scaSlider(),
      _minSlider(
        title: 'My rating',
        value: f.minRating,
        min: 0,
        max: 5,
        divisions: 10,
        format: (v) => v.toStringAsFixed(1),
        onChanged: (v) => setState(() => f = f.copyWith(minRating: v)),
      ),
      _altitudeSlider(),
      if (equipment.isNotEmpty) ...[
        const SectionLabel('Brewed with'),
        _chips(equipment.map((e) => e.id!), f.equipmentIds,
            (id) => equipment.firstWhere((e) => e.id == id).name,
            (s) => setState(() => f = f.copyWith(equipmentIds: s))),
      ],
      if (roasters.isNotEmpty) ...[
        const SectionLabel('Roaster / brand'),
        _chips(roasters, f.roasters, (e) => e,
            (s) => setState(() => f = f.copyWith(roasters: s))),
      ],
      const SectionLabel('Personal'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Favourites only'),
        value: f.favoritesOnly,
        onChanged: (v) => setState(() => f = f.copyWith(favoritesOnly: v)),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Would buy again'),
        value: f.wouldBuyAgainOnly,
        onChanged: (v) => setState(() => f = f.copyWith(wouldBuyAgainOnly: v)),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final sections = switch (widget.kind) {
      FilterSheetKind.library => _librarySections(),
      FilterSheetKind.catalog => _catalogSections(),
    };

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
                Text('Filters', style: Theme.of(context).textTheme.titleLarge),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => f = f.clearFilters()),
                  child: const Text('Reset'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              children: sections,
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
                      ? 'Show all'
                      : 'Apply ${plural(f.activeCount, 'filter')}'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
