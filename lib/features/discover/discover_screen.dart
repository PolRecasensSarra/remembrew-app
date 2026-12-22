import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_tabs.dart';
import '../../core/providers.dart';
import '../../data/catalog/catalog_sync.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/coffee_filter.dart';
import '../common/widgets.dart';
import '../lookup/lookup_screen.dart';
import 'active_filters.dart';
import 'discover_cards.dart';
import 'discover_filter_sheet.dart';
import '../../data/db/catalog_database.dart';

/// Looking at the Coffee DB without adding a coffee: rows of coffees, roasters,
/// origins and brew methods, and a search.
class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key});

  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  String _typed = '';
  Timer? _pause;

  /// Grows with each search, so that the answer of an old one is dropped.
  int _search = 0;

  /// Null until the Coffee DB has answered.
  CatalogSearchResult? _result;

  /// Its own filters; neither these nor the text are kept.
  CoffeeFilter _filter = const CoffeeFilter();

  /// Names of the roasters of [CoffeeFilter.roasterIds], for their pills.
  final Map<String, String> _roasterNames = {};

  /// The unverified coffees are shown too.
  bool _unverified = false;

  /// Where the rows of the home were scrolled to when the results came.
  double _homeOffset = 0;

  /// What is searched for: one letter is not enough.
  String get _text {
    final text = _query.text.trim();
    return text.length >= 2 ? text : '';
  }

  bool get _searching => _text.isNotEmpty || _filter.activeCount > 0;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
    unawaited(ref.read(catalogSyncProvider)?.syncIfStale());
  }

  @override
  void dispose() {
    _pause?.cancel();
    _query.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Changes what is searched for. From the rows of the home to the results
  /// the scroll goes to the top (and is remembered); back, it returns.
  /// [toTop]: also go to the top when the results stay.
  void _change(VoidCallback change, {bool toTop = false}) {
    final was = _searching;
    setState(change);
    final now = _searching;
    if (!_scroll.hasClients) return;
    if (!was && now) {
      _homeOffset = _scroll.offset;
      _scroll.jumpTo(0);
    } else if (was && !now) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        _scroll.jumpTo(min(_homeOffset, _scroll.position.maxScrollExtent));
      });
    } else if (toTop) {
      _scroll.jumpTo(0);
    }
  }

  /// The text also "changes" when only the cursor moves.
  void _changed(String text) {
    if (text == _typed) return;
    _typed = text;
    _pause?.cancel();
    _change(() {
      if (!_searching) _forget();
    });
    if (_searching) _pause = Timer(LookupScreen.typingPause, _run);
  }

  void _filtered(CoffeeFilter filter, {bool toTop = false}) {
    if (!mounted) return;
    _pause?.cancel();
    _change(() {
      _filter = filter;
      if (!_searching) _forget();
    }, toTop: toTop);
    _run();
  }

  /// A row or a "See all" put this one filter: it replaces the text too.
  void _quick(CoffeeFilter filter, {DiscoverRoaster? roaster}) {
    _query.clear();
    _typed = '';
    _focus.unfocus();
    if (roaster != null) _roasterNames[roaster.id] = roaster.name;
    _filtered(filter);
  }

  void _openFilters() {
    // Closing the sheet would bring the keyboard back otherwise.
    _focus.unfocus();
    showDiscoverFilterSheet(
      context,
      initial: _filter,
      text: _text,
      unverified: _unverified,
      onApply: (f) => _filtered(f, toTop: true),
    );
  }

  void _clearSearch() {
    _pause?.cancel();
    _query.clear();
    _typed = '';
    _focus.unfocus();
    _change(() {
      _filter = const CoffeeFilter();
      _unverified = false;
      _forget();
    });
  }

  void _forget() {
    _search++;
    _result = null;
  }

  Future<void> _run() async {
    if (!_searching) return;
    final search = ++_search;
    final q = _text;
    final filter = _filter;
    final database = ref.read(catalogDatabaseProvider);
    if (database == null) return;
    final result = await database.search(q, filter: filter, limit: 1000);
    if (!mounted || search != _search) return;
    setState(() => _result = result);
  }

  Widget? _filtersButton(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = _filter.activeCount > 0;
    return SizedBox(
      width: 40,
      height: 40,
      child: Material(
        key: const ValueKey('discover-filters'),
        color: on ? scheme.primary : Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: IconButton(
          tooltip: 'Filters',
          padding: EdgeInsets.zero,
          iconSize: 24,
          icon: Icon(Icons.tune, color: on ? scheme.onPrimary : scheme.onSurface),
          onPressed: _openFilters,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(catalogSyncProvider);
    final state = ref.watch(catalogStateProvider);
    scrollToTopOnReselect(ref, AppTab.discover, _scroll);
    // What was found can change under the screen.
    ref.listen(catalogStateProvider.select((s) => (s.revision, s.hasCopy)), (_, _) => _run());
    // Kept while the rows give way to the results, so that no card blinks.
    ref.listen(libraryCatalogBagsProvider, (_, _) {});
    // Always watched, so that it is not closed while the results show.
    final home = sync == null ? null : ref.watch(discoverHomeProvider).value;

    final offline = sync != null && state.failure == CatalogSyncFailure.offline;
    final showFilters = sync != null && state.hasCopy;
    final list = ListView(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      // At its end, room for the offline pill. Each block has its own sides, so
      // that the rows reach the edge of the screen.
      padding: EdgeInsets.only(
        bottom: 32 + OfflineBanner.room + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextField(
            controller: _query,
            focusNode: _focus,
            textInputAction: TextInputAction.search,
            onChanged: _changed,
            decoration: InputDecoration(
              hintText: 'Coffees, roasters, origins',
              prefixIcon: _searching
                  ? IconButton(
                      tooltip: 'Back',
                      icon: const Icon(Icons.arrow_back),
                      onPressed: _clearSearch,
                    )
                  : const Icon(Icons.search),
              suffixIconConstraints: const BoxConstraints(minHeight: 40),
              suffixIcon: _query.text.isEmpty && !showFilters
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_query.text.isNotEmpty)
                            IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(Icons.close),
                              onPressed: () {
                                _query.clear();
                                _changed('');
                              },
                            ),
                          if (showFilters) _filtersButton(context)!,
                        ],
                      ),
                    ),
            ),
          ),
        ),
        if (sync != null) ..._body(context, sync, state, home),
      ],
    );

    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _clearSearch();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Discover')),
        body: Stack(
          fit: StackFit.expand,
          children: [
            sync == null ? list : RefreshIndicator(onRefresh: sync.sync, child: list),
            if (sync != null)
              Align(
                alignment: Alignment.bottomCenter,
                child: OfflineBanner(offline: offline),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(
    BuildContext context,
    CatalogSync sync,
    CatalogSyncState state,
    DiscoverHome? home,
  ) {
    if (!state.hasCopy) {
      if (state.phase == CatalogSyncPhase.failed) {
        return [
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: EmptyState(
              icon: Icons.cloud_off,
              title: 'No connection',
              action: FilledButton.tonal(
                onPressed: () => sync.sync(),
                child: const Text('Try again'),
              ),
            ),
          ),
        ];
      }
      return const [
        Padding(
          padding: EdgeInsets.only(top: 64),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    final active = activeFilters(_filter, _roasterNames);
    return [
      if (active.isNotEmpty)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            children: [
              for (final (i, a) in active.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                _ActivePill(a, onRemove: () => _filtered(a.without, toTop: true)),
              ],
            ],
          ),
        ),
      if (_searching) ..._results(context) else ..._rows(context, home),
    ];
  }

  List<Widget> _results(BuildContext context) {
    final found = _result;
    if (found == null) return const [];
    if (found.verifiedCount == 0 && found.unverifiedCount == 0) {
      return const [
        Padding(
          padding: EdgeInsets.only(top: 48),
          child: EmptyState(icon: Icons.search_off, title: 'No coffees match'),
        ),
      ];
    }
    final scheme = Theme.of(context).colorScheme;
    final onlyUnverified = found.verifiedCount == 0;
    final both = !onlyUnverified && found.unverifiedCount > 0;
    final entries = onlyUnverified
        ? found.unverified
        : [...found.verified, if (_unverified) ...found.unverified];
    final n = onlyUnverified
        ? found.unverifiedCount
        : found.verifiedCount + (_unverified ? found.unverifiedCount : 0);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
        child: Text(
          plural(n, 'coffee'),
          style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
        ),
      ),
      if (both)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FilterChip(
              label: Text('Include unverified · ${found.unverifiedCount}'),
              selected: _unverified,
              onSelected: (on) => setState(() => _unverified = on),
            ),
          ),
        ),
      for (var i = 0; i < entries.length; i += 2)
        LayoutBuilder(
          builder: (context, box) {
            // Two cards, 12 apart and 16 from the sides.
            final width = (box.maxWidth - 44) / 2;
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DiscoverCard(entries[i], width: width, result: true),
                  const SizedBox(width: 12),
                  if (i + 1 < entries.length)
                    DiscoverCard(entries[i + 1], width: width, result: true)
                  else
                    SizedBox(width: width),
                ],
              ),
            );
          },
        ),
    ];
  }

  List<Widget> _rows(BuildContext context, DiscoverHome? home) {
    if (home == null) return const [];
    return [
      if (home.forYou.isNotEmpty) ...[
        const DiscoverTitle('For you'),
        _Row(
          height: ForYouCard.heightOf(context),
          children: [for (final e in home.forYou) ForYouCard(e)],
        ),
      ],
      if (home.recent.isNotEmpty) ...[
        const DiscoverTitle('Recently viewed'),
        _CoffeeRow(home.recent, width: 128),
      ],
      if (home.popular.isNotEmpty) ...[const DiscoverTitle('Popular'), _CoffeeRow(home.popular)],
      if (home.newest.isNotEmpty) ...[const DiscoverTitle('New'), _CoffeeRow(home.newest)],
      if (home.roasters.isNotEmpty) ...[
        DiscoverTitle(
          'Roasters',
          onSeeAll: () async {
            final picked = await context.push<DiscoverRoaster>('/discover/roasters');
            if (picked != null && mounted) {
              _quick(CoffeeFilter(roasterIds: {picked.id}), roaster: picked);
            }
          },
        ),
        _Row(
          height: RoasterCard.heightOf(context),
          children: [
            for (final r in home.roasters)
              RoasterCard(
                r,
                onTap: () => _quick(CoffeeFilter(roasterIds: {r.id}), roaster: r),
              ),
          ],
        ),
      ],
      if (home.origins.isNotEmpty) ...[
        DiscoverTitle(
          'Origins',
          onSeeAll: () async {
            final picked = await context.push<String>('/discover/origins');
            if (picked != null && mounted) {
              _quick(CoffeeFilter(countries: {picked}));
            }
          },
        ),
        _Row(
          height: OriginCard.heightOf(context),
          children: [
            for (final (i, (code, count)) in home.origins.indexed)
              OriginCard(
                code,
                count: count,
                color: originColors[i % originColors.length],
                onTap: () => _quick(CoffeeFilter(countries: {code})),
              ),
          ],
        ),
      ],
      if (home.methods.isNotEmpty) ...[
        const DiscoverTitle('Brew method'),
        _Row(
          height: MethodCard.heightOf(context),
          children: [
            for (final t in home.methods)
              MethodCard(t, onTap: () => _quick(CoffeeFilter(bestFor: {t}))),
          ],
        ),
      ],
    ];
  }
}

/// The pill of a filter that is on; touching it anywhere turns it off.
class _ActivePill extends StatelessWidget {
  const _ActivePill(this.filter, {required this.onRemove});
  final ActiveFilter filter;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Remove ${filter.label}',
      excludeSemantics: true,
      onTap: onRemove,
      child: Material(
        key: ValueKey('active-${filter.group}-${filter.value}'),
        color: scheme.primary,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onRemove,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Padding(
              padding: const EdgeInsets.only(left: 14, right: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (filter.flag != null) ...[
                    Text(filter.flag!, style: const TextStyle(fontSize: 16)),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    filter.label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: scheme.onPrimary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.close, size: 18, color: scheme.onPrimary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A horizontal row that reaches the edges of the screen.
class _Row extends StatelessWidget {
  const _Row({required this.height, required this.children});
  final double height;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: children.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, i) => children[i],
      ),
    );
  }
}

/// A row of [DiscoverCard]s, as high as its cards need.
class _CoffeeRow extends ConsumerWidget {
  const _CoffeeRow(this.entries, {this.width = 148});
  final List<CatalogEntry> entries;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final withStatus = ref.watch(
      libraryCatalogBagsProvider.select(
        (b) => entries.any((e) => b.value?.containsKey(e.id) ?? false),
      ),
    );
    return _Row(
      height: DiscoverCard.heightOf(context, width, withStatus: withStatus),
      children: [for (final e in entries) DiscoverCard(e, width: width)],
    );
  }
}
