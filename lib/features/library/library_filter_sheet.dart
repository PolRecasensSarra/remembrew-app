import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/equipment.dart';
import '../../domain/flavor_wheel.dart';
import '../../domain/library_facets.dart';
import '../common/filter_menu.dart';
import '../common/widgets.dart';
import '../discover/active_filters.dart';
import '../edit/tile_pickers.dart';

/// The filters of the library, in the same menu as those of Discover. What is
/// marked is kept in a draft; only the button applies it.
void showLibraryFilterSheet(
  BuildContext context, {
  required CoffeeFilter initial,
  required ValueChanged<CoffeeFilter> onApply,
}) => showFilterMenu(context, _LibraryFilterSheet(initial: initial, onApply: onApply));

enum _Page { menu, origin, roaster }

/// How many countries and roasters the menu shows before "See all".
const _shown = 10;

class _LibraryFilterSheet extends ConsumerStatefulWidget {
  const _LibraryFilterSheet({required this.initial, required this.onApply});
  final CoffeeFilter initial;
  final ValueChanged<CoffeeFilter> onApply;

  @override
  ConsumerState<_LibraryFilterSheet> createState() => _LibraryFilterSheetState();
}

class _LibraryFilterSheetState extends ConsumerState<_LibraryFilterSheet> {
  late CoffeeFilter f = widget.initial;
  _Page _page = _Page.menu;

  LibraryFacets? _facets;
  List<String> _countries = const [];
  List<String> _roasters = const [];
  List<Equipment> _equipment = const [];

  /// The rows of the open "See all", in order.
  List<SeeAllRow> _rows = const [];

  final _originRow = GlobalKey<CircleRowState>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final (facets, equipment) = await (
      ref.read(repositoryProvider).libraryFacets(),
      ref.read(equipmentListProvider.future),
    ).wait;
    if (!mounted) return;
    setState(() {
      _facets = facets;
      _countries = facets.countries;
      _roasters = facets.roasters;
      _equipment = equipment;
    });
  }

  // ------------------------------------------------------------- the rules

  /// An option is off when, chosen alone in its group and with what the other
  /// groups have, nothing is left. What is marked is never off.
  bool _off(CoffeeFilter alone, {required bool marked}) => !marked && _facets!.count(alone) == 0;

  Set<T> _toggle<T>(Set<T> set, T v) => set.contains(v) ? ({...set}..remove(v)) : {...set, v};

  void _set(CoffeeFilter next) => setState(() => f = next);

  void _apply() {
    widget.onApply(f);
    Navigator.of(context).pop();
  }

  void _open(_Page page) {
    final facets = _facets!;
    setState(() {
      _page = page;
      _rows = SeeAllRow.sorted([
        if (page == _Page.origin)
          for (final c in _countries)
            SeeAllRow(
              id: c,
              name: countryName(c),
              flag: countryByCode(c)?.flag,
              group: countryByCode(c)?.continent ?? '',
              count: facets.count(f.copyWith(countries: {c})),
            )
        else
          for (final r in _roasters)
            SeeAllRow(id: r, name: r, count: facets.count(f.copyWith(roasters: {r}))),
      ]);
    });
  }

  void _back() {
    setState(() => _page = _Page.menu);
    WidgetsBinding.instance.addPostFrameCallback((_) => _originRow.currentState?.reveal());
  }

  /// The first ten of [all] and the marked ones among the rest.
  List<String> _short(List<String> all, Set<String> marked) => [
    ...all.take(_shown),
    ...all.skip(_shown).where(marked.contains),
  ];

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final onMenu = _page == _Page.menu;
    final bags = f.shelf == ShelfView.atHome;

    String label = 'Show all';
    VoidCallback? press = _apply;
    if (_facets == null) {
      press = null;
    } else if (!onMenu) {
      label = 'Done';
      press = _back;
    } else if (f.activeCount > 0) {
      final n = _facets!.count(f);
      final noun = bags ? 'bag' : 'coffee';
      label = n > 0 ? 'Show ${plural(n, noun)}' : 'No ${noun}s';
      if (n == 0) press = null;
    }

    return FilterMenuFrame(
      onReset: () => _set(f.clearFilters()),
      seeAllTitle: switch (_page) {
        _Page.menu => null,
        _Page.origin => 'Origin',
        _Page.roaster => 'Roaster',
      },
      onBack: _back,
      buttonLabel: label,
      onButton: press,
      menu: _facets == null ? null : _menu(context),
      seeAll: onMenu
          ? null
          : SeeAllPage(
              key: ValueKey(_page),
              rows: _rows,
              selected: _page == _Page.origin ? f.countries : f.roasters,
              isCountry: _page == _Page.origin,
              ignoreCase: false,
              onToggle: (id) => _set(
                _page == _Page.origin
                    ? f.copyWith(countries: _toggle(f.countries, id))
                    : f.copyWith(roasters: _toggle(f.roasters, id)),
              ),
            ),
    );
  }

  // ------------------------------------------------------------------ menu

  /// An option: [alone] is the filter with only it in its group, and [next]
  /// the one that touching it gives.
  Widget _pill(
    String id,
    String label, {
    required bool marked,
    required CoffeeFilter alone,
    required CoffeeFilter next,
    Color? dot,
    bool star = false,
  }) => FilterPill(
    key: ValueKey('library-filter-$id'),
    label: label,
    dot: dot,
    star: star,
    selected: marked,
    off: _off(alone, marked: marked),
    onTap: () => _set(next),
  );

  /// An option of a group where only one can be marked: [on] is the filter
  /// with it and [without] the one with none.
  Widget _single(
    String id,
    String label, {
    required bool marked,
    required CoffeeFilter on,
    required CoffeeFilter without,
    bool star = false,
  }) => _pill(id, label, marked: marked, alone: on, next: marked ? without : on, star: star);

  Widget _circle(
    String id,
    String label, {
    required bool marked,
    required CoffeeFilter alone,
    required CoffeeFilter next,
    required Widget child,
  }) => Circle(
    key: ValueKey('library-filter-$id'),
    label: label,
    selected: marked,
    off: _off(alone, marked: marked),
    onTap: () => _set(next),
    child: child,
  );

  Widget _menu(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('My opinion', first: true),
          Pills([
            _single(
              'opinion-favourites',
              'Favourites',
              marked: f.favoritesOnly,
              on: f.copyWith(favoritesOnly: true),
              without: f.copyWith(favoritesOnly: false),
            ),
            _single(
              'opinion-buy-again',
              'Would buy again',
              marked: f.wouldBuyAgainOnly,
              on: f.copyWith(wouldBuyAgainOnly: true),
              without: f.copyWith(wouldBuyAgainOnly: false),
            ),
            for (final v in const [3.0, 4.0, 4.5, 5.0])
              _single(
                'rating-${shortNumber(v)}',
                ratingText(v),
                star: true,
                marked: f.minRating == v,
                on: f.copyWith(minRating: v),
                without: f.copyWith(minRating: null),
              ),
          ]),
          const SectionTitle('SCA score'),
          Pills([
            for (final v in const [80.0, 83.0, 85.0, 88.0])
              _single(
                'sca-${v.round()}',
                '${v.round()}+',
                marked: f.minSca == v,
                on: f.copyWith(minSca: v),
                without: f.copyWith(minSca: null),
              ),
          ]),
          if (_countries.isNotEmpty) ...[
            SectionTitle(
              'Origin',
              onSeeAll: _countries.length > _shown ? () => _open(_Page.origin) : null,
            ),
            CircleRow(
              key: _originRow,
              extra: true,
              children: [
                for (final c in _short(_countries, f.countries))
                  _circle(
                    'origin-$c',
                    countryName(c),
                    marked: f.countries.contains(c),
                    alone: f.copyWith(countries: {c}),
                    next: f.copyWith(countries: _toggle(f.countries, c)),
                    child: Text(
                      countryByCode(c)?.flag ?? '',
                      style: const TextStyle(fontSize: 28, height: 1.2),
                    ),
                  ),
              ],
            ),
          ],
          if (_roasters.isNotEmpty) ...[
            SectionTitle(
              'Roaster',
              onSeeAll: _roasters.length > _shown ? () => _open(_Page.roaster) : null,
            ),
            Pills([
              for (final r in _short(_roasters, f.roasters))
                _pill(
                  'roaster-$r',
                  r,
                  marked: f.roasters.contains(r),
                  alone: f.copyWith(roasters: {r}),
                  next: f.copyWith(roasters: _toggle(f.roasters, r)),
                ),
            ]),
          ],
          const SectionTitle('Flavour'),
          Pills([
            for (final c in FlavorCategory.values)
              _pill(
                'flavour-${c.name}',
                c.label,
                dot: c.color,
                marked: f.flavorCategories.contains(c),
                alone: f.copyWith(flavorCategories: {c}),
                next: f.copyWith(flavorCategories: _toggle(f.flavorCategories, c)),
              ),
          ]),
          const SectionTitle('Process'),
          Pills([
            for (final p in ProcessMethod.values)
              _pill(
                'process-${p.name}',
                p.label,
                marked: f.processes.contains(p),
                alone: f.copyWith(processes: {p}),
                next: f.copyWith(processes: _toggle(f.processes, p)),
              ),
          ]),
          const SectionTitle('Brew method'),
          CircleRow(
            children: [
              for (final t in const [...discoverMethods, BrewTarget.omni])
                _circle(
                  'method-${t.name}',
                  t.label,
                  marked: f.bestFor.contains(t),
                  alone: f.copyWith(bestFor: {t}),
                  next: f.copyWith(bestFor: _toggle(f.bestFor, t)),
                  child: Icon(
                    brewTargetIcon(t),
                    size: 28,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
            ],
          ),
          const SectionTitle('Format'),
          Pills([
            for (final x in CoffeeForm.values)
              _pill(
                'form-${x.name}',
                x.label,
                marked: f.forms.contains(x),
                alone: f.copyWith(forms: {x}),
                next: f.copyWith(forms: _toggle(f.forms, x)),
              ),
          ]),
          const SectionTitle('Type'),
          Pills([
            for (final (id, label, value) in const [
              ('single', 'Single origin', Composition.singleOrigin),
              ('blend', 'Blend', Composition.blend),
            ])
              _single(
                'type-$id',
                label,
                marked: f.composition == value,
                on: f.copyWith(composition: value),
                without: f.copyWith(composition: null),
              ),
            for (final (id, label, value) in const [
              ('specialty', 'Specialty', true),
              ('not-specialty', 'Not specialty', false),
            ])
              _single(
                'type-$id',
                label,
                marked: f.specialty == value,
                on: f.copyWith(specialty: value),
                without: f.copyWith(specialty: null),
              ),
            for (final (id, label, value) in const [
              ('decaf', 'Decaf', true),
              ('no-decaf', 'No decaf', false),
            ])
              _single(
                'type-$id',
                label,
                marked: f.decaf == value,
                on: f.copyWith(decaf: value),
                without: f.copyWith(decaf: null),
              ),
          ]),
          const SectionTitle('Acidity in my tasting'),
          Pills([
            for (final (name, range) in acidityLevels)
              _single(
                'acidity-${name.toLowerCase()}',
                name,
                marked: f.acidity == range,
                on: f.copyWith(acidity: range),
                without: f.copyWith(acidity: const NumRange<int>()),
              ),
          ]),
          const SectionTitle('Body in my tasting'),
          Pills([
            for (final (name, range) in bodyLevels)
              _single(
                'body-${name.toLowerCase()}',
                name,
                marked: f.body == range,
                on: f.copyWith(body: range),
                without: f.copyWith(body: const NumRange<int>()),
              ),
          ]),
          AltitudeSection(
            f: f,
            bars: _facets!.altitudes(f),
            onChange: (min, max) => _set(f.copyWith(minAltitude: min, maxAltitude: max)),
          ),
          const SectionTitle('Roast level', top: 18),
          Pills([
            for (final r in RoastLevel.values)
              _pill(
                'roast-${r.name}',
                r.label,
                marked: f.roastLevels.contains(r),
                alone: f.copyWith(roastLevels: {r}),
                next: f.copyWith(roastLevels: _toggle(f.roastLevels, r)),
              ),
          ]),
          if (_equipment.isNotEmpty) ...[
            const SectionTitle('Brewed with'),
            Pills([
              for (final e in _equipment)
                _pill(
                  'equipment-${e.id}',
                  e.name,
                  marked: f.equipmentIds.contains(e.id),
                  alone: f.copyWith(equipmentIds: {e.id!}),
                  next: f.copyWith(equipmentIds: _toggle(f.equipmentIds, e.id!)),
                ),
            ]),
          ],
        ],
      ),
    );
  }
}
