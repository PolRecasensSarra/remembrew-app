import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/catalog_facets.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart';
import '../../domain/duplicate_keys.dart';
import '../../domain/enums.dart';
import '../../domain/flavor_wheel.dart';
import '../common/widgets.dart';
import '../edit/tile_pickers.dart';
import 'active_filters.dart';

/// The filters of Discover: a sheet that takes up almost all the screen. What
/// is marked is kept in a draft; only the button applies it.
void showDiscoverFilterSheet(
  BuildContext context, {
  required CoffeeFilter initial,
  required String text,
  required bool unverified,
  required ValueChanged<CoffeeFilter> onApply,
}) {
  final view = MediaQueryData.fromView(View.of(context));
  final height = view.size.height - view.viewPadding.top - 32;
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: false,
    showDragHandle: false,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (_) => SizedBox(
      height: height,
      child: _DiscoverFilterSheet(
        initial: initial,
        text: text,
        unverified: unverified,
        onApply: onApply,
      ),
    ),
  );
}

enum _Page { menu, origin, variety }

/// How many pills / circles / rows say a value of Altitude: 0 to 2,500 m.
const _altitudeMax = 2500;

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
  List<_SeeAllRow> _rows = const [];

  final _originRow = GlobalKey<_CircleRowState>();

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
    List<_SeeAllRow> rows;
    if (page == _Page.origin) {
      rows = [
        for (final (code, _) in _countries)
          _SeeAllRow(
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
          _SeeAllRow(
            id: v,
            name: v,
            count: facets.count(f.copyWith(varieties: {v})),
          ),
      ];
    }
    rows.sort((a, b) {
      final more = b.count.compareTo(a.count);
      if (more != 0) return more;
      final byName = normalizeText(a.name).compareTo(normalizeText(b.name));
      return byName != 0 ? byName : a.name.compareTo(b.name);
    });
    setState(() {
      _rows = rows;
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
    final scheme = Theme.of(context).colorScheme;
    final loading = _facets == null;
    final onMenu = _page == _Page.menu;
    final view = MediaQuery.viewPaddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    String label = 'Show all';
    VoidCallback? press = _apply;
    if (loading) {
      press = null;
    } else if (onMenu) {
      if (f.activeCount > 0 || widget.text.isNotEmpty) {
        final n = _total;
        label = n > 0 ? 'Show ${plural(n, 'coffee')}' : 'No coffees';
        if (n == 0) press = null;
      }
    } else {
      label = 'Done';
      press = _back;
    }

    return PopScope(
      canPop: onMenu,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 32,
            height: 4,
            decoration: BoxDecoration(
              color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 4),
          if (onMenu)
            SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.only(left: 20, right: 12),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Filters',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.only(left: 12, right: 8),
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => _set(f.clearFilters()),
                      child: Text(
                        'Reset',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            _SeeAllHeader(title: _page == _Page.origin ? 'Origin' : 'Variety', onBack: _back),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : Stack(
                    children: [
                      Offstage(offstage: !onMenu, child: _menu(context)),
                      if (!onMenu)
                        _SeeAllPage(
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
                    ],
                  ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                keyboard > 0 ? keyboard + 12 : max(24, view.bottom + 12),
              ),
              child: FilledButton(
                onPressed: press,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                  textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    height: null,
                  ),
                ),
                child: Text(label),
              ),
            ),
          ),
        ],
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
          _SectionTitle('Origin', first: true, onSeeAll: () => _open(_Page.origin)),
          _CircleRow(
            key: _originRow,
            extra: true,
            children: [
              for (final c in shownCountries)
                _Circle(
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
          const _SectionTitle('Process'),
          _Pills([
            for (final p in ProcessMethod.values)
              FilterPill(
                key: ValueKey('process-${p.name}'),
                label: p.label,
                selected: f.processes.contains(p),
                off: _off(f.copyWith(processes: {p}), marked: f.processes.contains(p)),
                onTap: () => _set(f.copyWith(processes: _toggle(f.processes, p))),
              ),
          ]),
          const _SectionTitle('Flavour'),
          _Pills([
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
          const _SectionTitle('Brew method'),
          _CircleRow(
            children: [
              for (final t in discoverMethods)
                _Circle(
                  key: ValueKey('filter-method-${t.name}'),
                  label: t.label,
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
          const _SectionTitle('Type'),
          _Pills([
            FilterPill(
              key: const ValueKey('type-single'),
              label: 'Single origin',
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
              label: 'Blend',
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
              label: 'Specialty',
              selected: f.specialty == true,
              off: _off(f.copyWith(specialty: true), marked: f.specialty == true),
              onTap: () => _set(f.copyWith(specialty: f.specialty == true ? null : true)),
            ),
            FilterPill(
              key: const ValueKey('type-decaf'),
              label: 'Decaf',
              selected: f.decaf == true,
              off: _off(f.copyWith(decaf: true), marked: f.decaf == true),
              onTap: () => _set(f.copyWith(decaf: f.decaf == true ? null : true)),
            ),
            FilterPill(
              key: const ValueKey('type-no-decaf'),
              label: 'No decaf',
              selected: f.decaf == false,
              off: _off(f.copyWith(decaf: false), marked: f.decaf == false),
              onTap: () => _set(f.copyWith(decaf: f.decaf == false ? null : false)),
            ),
          ]),
          _SectionTitle('Variety', onSeeAll: () => _open(_Page.variety)),
          _Pills([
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
          _AltitudeSection(
            f: f,
            facets: facets,
            onChange: (min, max) => _set(f.copyWith(minAltitude: min, maxAltitude: max)),
          ),
          const _SectionTitle('SCA score', top: 18),
          _Pills([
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

// ------------------------------------------------------------------- pieces

/// The title of a section, with "See all" if it has one.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.first = false, this.top, this.onSeeAll});
  final String title;
  final bool first;
  final double? top;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final body = Stack(
      children: [
        if (onSeeAll != null)
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: 96,
            child: InkWell(
              key: ValueKey('open-see-all-${title.toLowerCase()}'),
              onTap: onSeeAll,
              child: const SizedBox.expand(),
            ),
          ),
        IgnorePointer(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, top ?? (first ? 8 : 24), 20, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      height: 19 / 16,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                if (onSeeAll != null)
                  Text(
                    'See all',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: scheme.primary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    // The touch area of «See all» is 48 high even where the title is not.
    return onSeeAll == null ? body : _TallerHit(above: 0, below: 8, child: body);
  }
}

/// Lets the touches in [above] pixels over the child and [below] pixels under
/// it reach it (what is there is empty).
class _TallerHit extends SingleChildRenderObjectWidget {
  const _TallerHit({required this.above, required this.below, super.child});
  final double above;
  final double below;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTallerHit(above, below);

  @override
  void updateRenderObject(BuildContext context, _RenderTallerHit renderObject) {
    renderObject
      ..above = above
      ..below = below;
  }
}

class _RenderTallerHit extends RenderProxyBox {
  _RenderTallerHit(this.above, this.below);
  double above;
  double below;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (position.dx < 0 ||
        position.dx >= size.width ||
        position.dy < -above ||
        position.dy >= size.height + below) {
      return false;
    }
    final y = position.dy.clamp(0.0, size.height - 1);
    return child?.hitTest(result, position: Offset(position.dx, y)) ?? false;
  }
}

/// Pills that wrap.
class _Pills extends StatelessWidget {
  const _Pills(this.pills);
  final List<Widget> pills;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Wrap(spacing: 8, runSpacing: 8, children: pills),
  );
}

/// An option of the menu as a pill: no border and no check.
class FilterPill extends StatelessWidget {
  const FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.off = false,
    this.dot,
  });
  final String label;
  final bool selected;
  final bool off;
  final Color? dot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pill = Semantics(
      button: true,
      selected: selected,
      enabled: !off,
      label: label,
      excludeSemantics: true,
      onTap: off ? null : onTap,
      child: Material(
        color: selected ? scheme.primary : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: off ? null : onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: EdgeInsets.only(left: dot == null ? 14 : 12, right: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (dot != null) ...[
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: selected ? scheme.onPrimary : scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return off ? Opacity(opacity: 0.38, child: pill) : pill;
  }
}

/// A row of circles that scrolls sideways. [extra]: room for the ring of the
/// marked ones (the first row).
class _CircleRow extends StatefulWidget {
  const _CircleRow({super.key, required this.children, this.extra = false});
  final List<Widget> children;
  final bool extra;

  @override
  State<_CircleRow> createState() => _CircleRowState();
}

class _CircleRowState extends State<_CircleRow> {
  final _first = GlobalKey();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => reveal());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Moves the row sideways, and only that, just enough to see the first marked
  /// one with 16 to spare on each side. Only the row of Origin does it.
  void reveal() {
    if (!widget.extra || !mounted || !_scroll.hasClients) return;
    final item = _first.currentContext?.findRenderObject();
    final row = context.findRenderObject();
    if (item is! RenderBox || row is! RenderBox) return;
    final left = item.localToGlobal(Offset.zero, ancestor: row).dx;
    final right = left + item.size.width;
    var delta = 0.0;
    if (left < 16) {
      delta = left - 16;
    } else if (right > row.size.width - 16) {
      delta = right - (row.size.width - 16);
    }
    if (delta == 0) return;
    final position = _scroll.position;
    final target = (position.pixels + delta).clamp(0.0, position.maxScrollExtent);
    _scroll.animateTo(target, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    var marked = false;
    final items = <Widget>[];
    for (final (i, child) in widget.children.indexed) {
      if (i > 0) items.add(const SizedBox(width: 10));
      if (!marked && child is _Circle && child.selected) {
        marked = true;
        items.add(KeyedSubtree(key: _first, child: child));
      } else {
        items.add(child);
      }
    }
    return Padding(
      padding: EdgeInsets.only(top: widget.extra ? 5 : 0),
      child: _SkipTopHit(
        skip: widget.extra ? 3 : 0,
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: EdgeInsets.fromLTRB(16, 0, 16, widget.extra ? 2 : 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: items),
        ),
      ),
    );
  }
}

/// Ignores the touches in the first [skip] pixels of the child (they belong to
/// the title over it, which has a touch area of 48).
class _SkipTopHit extends SingleChildRenderObjectWidget {
  const _SkipTopHit({required this.skip, super.child});
  final double skip;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSkipTopHit(skip);

  @override
  void updateRenderObject(BuildContext context, _RenderSkipTopHit renderObject) =>
      renderObject.skip = skip;
}

class _RenderSkipTopHit extends RenderProxyBox {
  _RenderSkipTopHit(this.skip);
  double skip;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      position.dy >= skip && super.hitTest(result, position: position);
}

/// A round option (country or brew method) with its name underneath.
class _Circle extends StatelessWidget {
  const _Circle({
    super.key,
    required this.label,
    required this.child,
    required this.selected,
    required this.off,
    required this.onTap,
  });
  final String label;
  final Widget child;
  final bool selected;
  final bool off;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final column = Semantics(
      button: true,
      selected: selected,
      enabled: !off,
      label: label,
      excludeSemantics: true,
      onTap: off ? null : onTap,
      child: InkWell(
        onTap: off ? null : onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 68,
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      shape: BoxShape.circle,
                      boxShadow: selected
                          ? [
                              BoxShadow(color: scheme.primary, spreadRadius: 4.5),
                              BoxShadow(color: scheme.surface, spreadRadius: 2),
                            ]
                          : null,
                    ),
                    child: child,
                  ),
                  if (selected)
                    Positioned(
                      right: -5,
                      bottom: -3,
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: scheme.surface, width: 2),
                        ),
                        child: Icon(Icons.check, size: 14, color: scheme.onPrimary),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 14 / 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? scheme.primary : scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return off ? Opacity(opacity: 0.38, child: column) : column;
  }
}

// ----------------------------------------------------------------- altitude

class _AltitudeSection extends StatelessWidget {
  const _AltitudeSection({required this.f, required this.facets, required this.onChange});
  final CoffeeFilter f;
  final CatalogFacets facets;
  final void Function(int? min, int? max) onChange;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bars = facets.altitudes(f);
    final most = bars.reduce(max);
    final set = f.minAltitude != null || f.maxAltitude != null;
    final none = most == 0 && !set;
    final low = f.minAltitude ?? 0;
    final high = f.maxAltitude ?? _altitudeMax;

    final chart = SizedBox(
      height: 78,
      child: Stack(
        children: [
          // The bars go below, so the stops of the line are drawn over them.
          Positioned(
            left: 22,
            right: 22,
            bottom: 26,
            height: 52,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var k = 0; k < bars.length; k++) ...[
                  if (k > 0) const SizedBox(width: 2),
                  Expanded(
                    child: Container(
                      key: ValueKey('altitude-bar-$k'),
                      height: most == 0 ? 0 : 49 * bars[k] / most,
                      decoration: BoxDecoration(
                        color: !set || (k * 100 >= low && (k + 1) * 100 <= high)
                            ? scheme.primary
                            : scheme.outlineVariant,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 4,
                  activeTrackColor: scheme.primary,
                  inactiveTrackColor: scheme.outlineVariant,
                  disabledActiveTrackColor: scheme.primary,
                  disabledInactiveTrackColor: scheme.outlineVariant,
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                  rangeThumbShape: _AltitudeThumb(fill: scheme.surface, border: scheme.primary),
                  rangeTrackShape: const _FlatRangeTrack(),
                  rangeTickMarkShape: const RoundRangeSliderTickMarkShape(tickMarkRadius: 0),
                  showValueIndicator: ShowValueIndicator.never,
                ),
                child: RangeSlider(
                  values: RangeValues(low.toDouble(), high.toDouble()),
                  min: 0,
                  max: _altitudeMax.toDouble(),
                  divisions: 25,
                  semanticFormatterCallback: (v) => '${v.round()} m',
                  onChanged: (v) {
                    if (v.end - v.start < 100) return;
                    onChange(
                      v.start <= 0 ? null : v.start.round(),
                      v.end >= _altitudeMax ? null : v.end.round(),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  'Altitude',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    height: 19 / 16,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              Text(
                altitudeText(f.minAltitude, f.maxAltitude) ?? 'Any',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (none) Opacity(opacity: 0.38, child: IgnorePointer(child: chart)) else chart,
      ],
    );
  }
}

/// The line of the altitude: 4 high all along (the stock one makes the active
/// part 2 thicker).
class _FlatRangeTrack extends RoundedRectRangeSliderTrackShape {
  const _FlatRangeTrack();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset startThumbCenter,
    required Offset endThumbCenter,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
    double additionalActiveTrackHeight = 2,
  }) => super.paint(
    context,
    offset,
    parentBox: parentBox,
    sliderTheme: sliderTheme,
    enableAnimation: enableAnimation,
    startThumbCenter: startThumbCenter,
    endThumbCenter: endThumbCenter,
    isEnabled: isEnabled,
    isDiscrete: isDiscrete,
    textDirection: textDirection,
    additionalActiveTrackHeight: 0,
  );

  // Rounded, but the stops go where the maths says: 20 + 320 × value / 2500,
  // not pushed in by the height of the line.
  @override
  bool get isRounded => false;
}

/// The stop of the altitude line: a white circle with a ring.
class _AltitudeThumb extends RangeSliderThumbShape {
  const _AltitudeThumb({required this.fill, required this.border});
  final Color fill;
  final Color border;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(24, 24);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    bool isDiscrete = false,
    bool isEnabled = false,
    bool? isOnTop,
    required SliderThemeData sliderTheme,
    TextDirection? textDirection,
    Thumb? thumb,
    bool? isPressed,
  }) {
    final canvas = context.canvas;
    canvas.drawShadow(
      Path()..addOval(Rect.fromCircle(center: center, radius: 12)),
      Colors.black,
      1,
      true,
    );
    canvas.drawCircle(center, 12, Paint()..color = fill);
    canvas.drawCircle(
      center,
      11,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }
}

// ------------------------------------------------------------------ see all

class _SeeAllRow {
  const _SeeAllRow({
    required this.id,
    required this.name,
    required this.count,
    this.flag,
    this.group,
  });
  final String id;
  final String name;
  final int count;
  final String? flag;

  /// The continent, for countries.
  final String? group;
}

class _SeeAllHeader extends StatelessWidget {
  const _SeeAllHeader({required this.title, required this.onBack});
  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    child: Row(
      children: [
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'Back',
          icon: Icon(Icons.arrow_back, color: Theme.of(context).colorScheme.onSurface),
          onPressed: onBack,
        ),
        // The button is 48 wide with the icon in the middle: 10 from the icon.
        Transform.translate(
          offset: const Offset(-2, 0),
          child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500)),
        ),
      ],
    ),
  );
}

class _SeeAllPage extends StatefulWidget {
  const _SeeAllPage({
    super.key,
    required this.rows,
    required this.selected,
    required this.isCountry,
    required this.onToggle,
  });
  final List<_SeeAllRow> rows;
  final Set<String> selected;
  final bool isCountry;
  final ValueChanged<String> onToggle;

  @override
  State<_SeeAllPage> createState() => _SeeAllPageState();
}

class _SeeAllPageState extends State<_SeeAllPage> {
  String _search = '';

  static const _firstContinents = ['South America', 'Africa', 'Central America', 'Asia'];

  bool _isSelected(String id) => widget.selected.any((s) => s.toLowerCase() == id.toLowerCase());

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final query = normalizeText(_search);
    final rows = [
      for (final r in widget.rows)
        if (query.isEmpty || normalizeText(r.name).contains(query)) r,
    ];
    final children = <Widget>[];
    if (widget.isCountry) {
      final groups = <String, List<_SeeAllRow>>{};
      for (final r in rows) {
        groups.putIfAbsent(r.group!, () => []).add(r);
      }
      final continents = [
        ..._firstContinents.where(groups.containsKey),
        ...(groups.keys.where((c) => !_firstContinents.contains(c)).toList()..sort()),
      ];
      for (final continent in continents) {
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
            child: Text(
              continent,
              style: TextStyle(
                fontSize: 14,
                height: 16 / 14,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        );
        children.addAll(groups[continent]!.map(_row));
      }
    } else {
      children
        ..add(const SizedBox(height: 8))
        ..addAll(rows.map(_row));
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: TextField(
              onChanged: (v) => setState(() => _search = v),
              textAlignVertical: TextAlignVertical.center,
              decoration: const InputDecoration(
                hintText: 'Search',
                prefixIcon: Icon(Icons.search),
                contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
            ),
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.only(bottom: 8), children: children),
        ),
      ],
    );
  }

  Widget _row(_SeeAllRow r) {
    final scheme = Theme.of(context).colorScheme;
    final marked = _isSelected(r.id);
    final off = r.count == 0 && !marked;
    final row = InkWell(
      key: ValueKey('see-all-${r.id}'),
      onTap: () => widget.onToggle(r.id),
      child: SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              if (r.flag != null) ...[
                Text(r.flag!, style: const TextStyle(fontSize: 22, height: 1.2)),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Text(
                  r.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, color: scheme.onSurface),
                ),
              ),
              Text('${r.count}', style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant)),
              const SizedBox(width: 14),
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: marked ? scheme.primary : null,
                  border: marked ? null : Border.all(color: scheme.outline, width: 2),
                ),
                child: marked ? Icon(Icons.check, size: 16, color: scheme.onPrimary) : null,
              ),
            ],
          ),
        ),
      ),
    );
    final semantic = Semantics(
      button: true,
      selected: marked,
      label: r.name,
      excludeSemantics: true,
      onTap: off ? null : () => widget.onToggle(r.id),
      child: off ? AbsorbPointer(child: row) : row,
    );
    return off ? Opacity(opacity: 0.38, child: semantic) : semantic;
  }
}
