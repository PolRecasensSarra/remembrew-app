import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/catalog_facets.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/flavor_wheel.dart';
import '../../l10n/l10n.dart';
import '../common/filter_menu.dart';
import '../edit/tile_pickers.dart';

/// The filters of Discover: a sheet that takes up almost all the screen. What
/// is marked is kept in a draft; only the button applies it.
void showDiscoverFilterSheet(
  BuildContext context, {
  required CoffeeFilter initial,
  required String text,
  required bool unverified,
  required ValueChanged<CoffeeFilter> onApply,
}) {
  showFilterMenu(
    context,
    _DiscoverFilterSheet(
      initial: initial,
      text: text,
      unverified: unverified,
      onApply: onApply,
    ),
  );
}

enum _Page { menu, origin, variety }

class _DiscoverFilterSheet extends ConsumerStatefulWidget {
  const _DiscoverFilterSheet({
    required this.initial,
    required this.text,
    required this.unverified,
    required this.onApply,
  });
  final CoffeeFilter initial;
  final String text;
  final bool unverified;
  final ValueChanged<CoffeeFilter> onApply;

  @override
  ConsumerState<_DiscoverFilterSheet> createState() => _DiscoverFilterSheetState();
}

class _DiscoverFilterSheetState extends ConsumerState<_DiscoverFilterSheet> {
  late CoffeeFilter f = widget.initial;
  _Page _page = _Page.menu;

  CatalogFacets? _facets;
  List<(String, int)> _countries = const [];
  List<String> _topVarieties = const [];
  List<String> _varieties = const [];

  /// The countries and varieties of the open "See all", in order.
  List<SeeAllRow> _rows = const [];

  final _originRow = GlobalKey<CircleRowState>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final database = ref.read(catalogDatabaseProvider);
    if (database == null) return;
    final facets = await database.facets(widget.text);
    final countries = await database.countries();
    final top = await database.topVarieties(5);
    final all = await database.varieties();
    if (!mounted) return;
    setState(() {
      _facets = facets;
      _countries = countries;
      _topVarieties = top;
      _varieties = all;
    });
  }

  // ------------------------------------------------------------- the rules

  /// An option is off when, chosen alone in its group and with what the other
  /// groups have, no coffee is left. What is marked is never off.
  bool _off(CoffeeFilter alone, {required bool marked}) => !marked && _facets!.count(alone) == 0;

  Set<T> _toggle<T>(Set<T> set, T v) => set.contains(v) ? ({...set}..remove(v)) : {...set, v};

  void _set(CoffeeFilter next) => setState(() => f = next);

  int get _total => _facets!.count(f, unverified: widget.unverified);

  void _apply() {
    widget.onApply(f);
    Navigator.of(context).pop();
  }

  void _open(_Page page) {
    final facets = _facets!;
    List<SeeAllRow> rows;
    if (page == _Page.origin) {
      rows = [
        for (final (code, _) in _countries)
          SeeAllRow(
            id: code,
            name: countryName(code),
            flag: countryByCode(code)!.flag,
            group: countryByCode(code)!.continent,
            count: facets.count(f.copyWith(countries: {code})),
          ),
      ];
    } else {
      rows = [
        for (final v in _varieties)
          SeeAllRow(
            id: v,
            name: v,
            count: facets.count(f.copyWith(varieties: {v})),
          ),
      ];
    }
    setState(() {
      _rows = SeeAllRow.sorted(rows);
      _page = page;
    });
  }

  void _back() {
    setState(() => _page = _Page.menu);
    WidgetsBinding.instance.addPostFrameCallback((_) => _originRow.currentState?.reveal());
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final loading = _facets == null;
    final onMenu = _page == _Page.menu;

    String label = l10n.showAll;
    VoidCallback? press = _apply;
    if (loading) {
      press = null;
    } else if (onMenu) {
      if (f.activeCount > 0 || widget.text.isNotEmpty) {
        final n = _total;
        label = n > 0 ? l10n.showCoffees(n) : l10n.noCoffees;
        if (n == 0) press = null;
      }
    } else {
      label = l10n.done;
      press = _back;
    }

    return FilterMenuFrame(
      onReset: () => _set(f.clearFilters()),
      seeAllTitle: switch (_page) {
        _Page.menu => null,
        _Page.origin => l10n.origin,
        _Page.variety => l10n.variety,
      },
      onBack: _back,
      buttonLabel: label,
      onButton: press,
      menu: loading ? null : _menu(context),
      seeAll: onMenu
          ? null
          : SeeAllPage(
              key: ValueKey(_page),
              rows: _rows,
              selected: _page == _Page.origin ? f.countries : f.varieties,
              isCountry: _page == _Page.origin,
              onToggle: (id) => _set(
                _page == _Page.origin
                    ? f.copyWith(countries: _toggle(f.countries, id))
                    : f.copyWith(varieties: _toggle(f.varieties, id)),
              ),
            ),
    );
  }

  // ------------------------------------------------------------------ menu

  Widget _menu(BuildContext context) {
    final facets = _facets!;
    final countries = [for (final (code, _) in _countries) code];
    final shownCountries = [
      ...countries.take(10),
      for (final c in countries.skip(10))
        if (f.countries.contains(c)) c,
    ];
    final shownVarieties = [
      ..._topVarieties,
      for (final v in _varieties)
        if (f.varieties.any((x) => x.toLowerCase() == v.toLowerCase()) &&
            !_topVarieties.any((t) => t.toLowerCase() == v.toLowerCase()))
          v,
    ];
    bool hasVariety(String v) => f.varieties.any((x) => x.toLowerCase() == v.toLowerCase());
    final sca = f.minSca;

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(l10n.origin, first: true, onSeeAll: () => _open(_Page.origin)),
          CircleRow(
            key: _originRow,
            extra: true,
            children: [
              for (final c in shownCountries)
                Circle(
                  key: ValueKey('filter-origin-$c'),
                  label: countryName(c),
                  selected: f.countries.contains(c),
                  off: _off(f.copyWith(countries: {c}), marked: f.countries.contains(c)),
                  onTap: () => _set(f.copyWith(countries: _toggle(f.countries, c))),
                  child: Text(
                    countryByCode(c)!.flag,
                    style: const TextStyle(fontSize: 28, height: 1.2),
                  ),
                ),
            ],
          ),
          SectionTitle(l10n.process),
          Pills([
            for (final p in ProcessMethod.values)
              FilterPill(
                key: ValueKey('process-${p.name}'),
                label: p.label,
                selected: f.processes.contains(p),
                off: _off(f.copyWith(processes: {p}), marked: f.processes.contains(p)),
                onTap: () => _set(f.copyWith(processes: _toggle(f.processes, p))),
              ),
          ]),
          SectionTitle(l10n.flavour),
          Pills([
            for (final c in FlavorCategory.values)
              FilterPill(
                key: ValueKey('flavour-${c.name}'),
                label: c.label,
                dot: c.color,
                selected: f.flavorCategories.contains(c),
                off: _off(
                  f.copyWith(flavorCategories: {c}),
                  marked: f.flavorCategories.contains(c),
                ),
                onTap: () => _set(f.copyWith(flavorCategories: _toggle(f.flavorCategories, c))),
              ),
          ]),
          SectionTitle(l10n.brewMethod),
          CircleRow(
            children: [
              for (final t in discoverMethods)
                Circle(
                  key: ValueKey('filter-method-${t.name}'),
                  label: brewTargetShort(t),
                  selected: f.bestFor.contains(t),
                  off: _off(f.copyWith(bestFor: {t}), marked: f.bestFor.contains(t)),
                  onTap: () => _set(f.copyWith(bestFor: _toggle(f.bestFor, t))),
                  child: Icon(
                    brewTargetIcon(t),
                    size: 28,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
            ],
          ),
          SectionTitle(l10n.type),
          Pills([
            FilterPill(
              key: const ValueKey('type-single'),
              label: l10n.singleOrigin,
              selected: f.composition == Composition.singleOrigin,
              off: _off(
                f.copyWith(composition: Composition.singleOrigin),
                marked: f.composition == Composition.singleOrigin,
              ),
              onTap: () => _set(
                f.copyWith(
                  composition: f.composition == Composition.singleOrigin
                      ? null
                      : Composition.singleOrigin,
                ),
              ),
            ),
            FilterPill(
              key: const ValueKey('type-blend'),
              label: l10n.blend,
              selected: f.composition == Composition.blend,
              off: _off(
                f.copyWith(composition: Composition.blend),
                marked: f.composition == Composition.blend,
              ),
              onTap: () => _set(
                f.copyWith(
                  composition: f.composition == Composition.blend ? null : Composition.blend,
                ),
              ),
            ),
            FilterPill(
              key: const ValueKey('type-specialty'),
              label: l10n.specialty,
              selected: f.specialty == true,
              off: _off(f.copyWith(specialty: true), marked: f.specialty == true),
              onTap: () => _set(f.copyWith(specialty: f.specialty == true ? null : true)),
            ),
            FilterPill(
              key: const ValueKey('type-decaf'),
              label: l10n.decaf,
              selected: f.decaf == true,
              off: _off(f.copyWith(decaf: true), marked: f.decaf == true),
              onTap: () => _set(f.copyWith(decaf: f.decaf == true ? null : true)),
            ),
            FilterPill(
              key: const ValueKey('type-no-decaf'),
              label: l10n.noDecaf,
              selected: f.decaf == false,
              off: _off(f.copyWith(decaf: false), marked: f.decaf == false),
              onTap: () => _set(f.copyWith(decaf: f.decaf == false ? null : false)),
            ),
          ]),
          SectionTitle(l10n.variety, onSeeAll: () => _open(_Page.variety)),
          Pills([
            for (final v in shownVarieties)
              FilterPill(
                key: ValueKey('variety-$v'),
                label: v,
                selected: hasVariety(v),
                off: _off(f.copyWith(varieties: {v}), marked: hasVariety(v)),
                onTap: () => _set(
                  f.copyWith(
                    varieties: hasVariety(v)
                        ? {
                            for (final x in f.varieties)
                              if (x.toLowerCase() != v.toLowerCase()) x,
                          }
                        : {...f.varieties, v},
                  ),
                ),
              ),
          ]),
          AltitudeSection(
            f: f,
            bars: facets.altitudes(f),
            onChange: (min, max) => _set(f.copyWith(minAltitude: min, maxAltitude: max)),
          ),
          SectionTitle(l10n.scaScore, top: 18),
          Pills([
            for (final v in const [80, 83, 85, 88])
              FilterPill(
                key: ValueKey('sca-$v'),
                label: '$v+',
                selected: sca == v.toDouble(),
                off: _off(f.copyWith(minSca: v.toDouble()), marked: sca == v.toDouble()),
                onTap: () => _set(f.copyWith(minSca: sca == v.toDouble() ? null : v.toDouble())),
              ),
          ]),
        ],
      ),
    );
  }
}

