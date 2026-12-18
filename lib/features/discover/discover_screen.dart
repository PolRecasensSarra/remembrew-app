import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_tabs.dart';
import '../../core/providers.dart';
import '../../data/catalog/catalog_sync.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../common/catalog_photo.dart';
import '../common/catalog_results.dart';
import '../common/moka_pot_icon.dart';
import '../common/widgets.dart';
import '../library/filter_sheet.dart';
import '../lookup/lookup_screen.dart';
import '../../data/db/catalog_database.dart';

/// The origin cards, in turn. White text reads at 6.9:1 on each.
const originColors = [
  Color(0xFF74523B), // brown (seed)
  Color(0xFF376435), // green
  Color(0xFF8A4541), // red
  Color(0xFF1D6365), // teal
  Color(0xFF785209), // ochre
  Color(0xFF7B4873), // plum
  Color(0xFF4C5B69), // slate
  Color(0xFF6E4C81), // violet
];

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
  Set<String> _inLibrary = const {};

  /// Its own filters; neither these nor the text are kept.
  CoffeeFilter _filter = const CoffeeFilter();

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

  /// The text also "changes" when only the cursor moves.
  void _changed(String text) {
    if (text == _typed) return;
    _typed = text;
    _pause?.cancel();
    setState(() {
      if (!_searching) _forget();
    });
    if (_searching) _pause = Timer(LookupScreen.typingPause, _run);
  }

  void _filtered(CoffeeFilter filter) {
    if (!mounted) return;
    _pause?.cancel();
    setState(() {
      _filter = filter;
      if (!_searching) _forget();
    });
    _run();
  }

  void _openFilters() {
    // Closing the sheet would bring the keyboard back otherwise.
    _focus.unfocus();
    showFilterSheet(
      context,
      kind: FilterSheetKind.catalog,
      initial: _filter,
      onApply: _filtered,
    );
  }

  void _clearSearch() {
    _pause?.cancel();
    _query.clear();
    _typed = '';
    _focus.unfocus();
    setState(() {
      _filter = const CoffeeFilter();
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
    final result = await database.search(q, filter: filter);
    final owned = await ref.read(repositoryProvider).libraryCatalogIds();
    if (!mounted || search != _search) return;
    setState(() {
      _result = result;
      _inLibrary = owned;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(catalogSyncProvider);
    final state = ref.watch(catalogStateProvider);
    scrollToTopOnReselect(ref, AppTab.discover, _scroll);
    // What was found can change under the screen.
    ref.listen(catalogStateProvider.select((s) => (s.revision, s.hasCopy)), (_, _) => _run());
    ref.listen(dataRevisionProvider, (_, _) => _run());

    final offline = sync != null && state.failure == CatalogSyncFailure.offline;
    final list = ListView(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      // At its end, room for the offline pill. Each block has its own sides, so
      // that the rows reach the edge of the screen.
      padding: EdgeInsets.only(bottom: 32 + OfflineBanner.room + MediaQuery.paddingOf(context).bottom),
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
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _query.clear();
                        _changed('');
                      },
                    ),
            ),
          ),
        ),
        if (sync != null) ..._body(context, sync, state),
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

  List<Widget> _body(BuildContext context, CatalogSync sync, CatalogSyncState state) {
    if (!state.hasCopy) {
      if (state.phase == CatalogSyncPhase.failed) {
        return [
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: EmptyState(
              icon: Icons.cloud_off,
              title: 'No connection',
              action: FilledButton.tonal(onPressed: () => sync.sync(), child: const Text('Try again')),
            ),
          ),
        ];
      }
      return const [
        Padding(padding: EdgeInsets.only(top: 64), child: Center(child: CircularProgressIndicator())),
      ];
    }
    final searching = _searching;
    return [
      if (searching || _focus.hasFocus)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FiltersChip(count: _filter.activeCount, onPressed: _openFilters),
          ),
        ),
      if (searching) ..._results(context) else ..._rows(context),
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
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: CatalogResults(
          result: found,
          inLibrary: _inLibrary,
          onOpen: (entry) => context.push('/catalog/${entry.id}'),
        ),
      ),
    ];
  }

  List<Widget> _rows(BuildContext context) {
    final home = ref.watch(discoverHomeProvider).value;
    if (home == null) return const [];
    return [
      if (home.forYou.isNotEmpty) ...[
        const _SectionHeader('For you'),
        _CoffeeRow(home.forYou, large: true),
      ],
      if (home.recent.isNotEmpty) ...[
        const _SectionHeader('Recently viewed'),
        _CoffeeRow(home.recent),
      ],
      if (home.popular.isNotEmpty) ...[
        const _SectionHeader('Popular'),
        _CoffeeRow(home.popular),
      ],
      if (home.newest.isNotEmpty) ...[
        const _SectionHeader('New'),
        _CoffeeRow(home.newest),
      ],
      if (home.roasters.isNotEmpty) ...[
        _SectionHeader('Roasters', onSeeAll: () => context.push('/discover/roasters')),
        _Row(
          height: 164,
          children: [for (final r in home.roasters) RoasterCard(r)],
        ),
      ],
      if (home.origins.isNotEmpty) ...[
        _SectionHeader('Origins', onSeeAll: () => context.push('/discover/origins')),
        _Row(
          height: 168,
          children: [
            for (final (i, (code, _, cover)) in home.origins.indexed) _OriginCard(code, cover, i),
          ],
        ),
      ],
      if (home.methods.isNotEmpty) ...[
        const _SectionHeader('Brew method'),
        SizedBox(
          height: 104,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            itemCount: home.methods.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, i) => _MethodItem(home.methods[i]),
          ),
        ),
      ],
    ];
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title, {this.onSeeAll});
  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 8, 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: [
            Expanded(child: Text(title.toUpperCase(), style: SectionLabel.styleOf(context))),
            if (onSeeAll != null) TextButton(onPressed: onSeeAll, child: const Text('See all')),
          ],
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

class _CoffeeRow extends StatelessWidget {
  const _CoffeeRow(this.entries, {this.large = false});
  final List<CatalogEntry> entries;
  final bool large;

  @override
  Widget build(BuildContext context) => _Row(
    height: large ? 254 : 214,
    children: [
      for (final e in entries)
        _BagCard(e, width: large ? 160 : 128, photoHeight: large ? 200 : 160),
    ],
  );
}

class _BagCard extends StatelessWidget {
  const _BagCard(this.entry, {required this.width, required this.photoHeight});
  final CatalogEntry entry;
  final double width;
  final double photoHeight;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final c = entry.toCoffee();
    final photo = entry.coffee.photo;
    final drawing = CoffeeThumbDrawing(coffee: c);
    return SizedBox(
      width: width,
      child: InkWell(
        key: ValueKey('bag-${entry.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push('/catalog/${entry.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                width: width,
                height: photoHeight,
                child: ColoredBox(
                  color: scheme.surfaceContainerLow,
                  child: photo == null
                      ? drawing
                      : CatalogPhotoImage(
                          path: photo.front,
                          cacheWidth: (width * 3).round(),
                          fallback: drawing,
                        ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              c.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.titleSmall?.copyWith(fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 2),
            Text(
              c.displayRoaster,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// A roaster: four of its bags in a tile, and its name.
class RoasterCard extends StatelessWidget {
  const RoasterCard(this.roaster, {super.key});
  final DiscoverRoaster roaster;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SizedBox(
      width: 128,
      child: InkWell(
        key: ValueKey('roaster-${roaster.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push('/discover/roaster/${roaster.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                width: 128,
                height: 128,
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.surface,
                  child: GridView.count(
                    crossAxisCount: 2,
                    mainAxisSpacing: 2,
                    crossAxisSpacing: 2,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    children: [
                      for (var i = 0; i < 4; i++)
                        i < roaster.covers.length
                            ? CoffeeThumb(coffee: roaster.covers[i].toCoffee(), size: 63, radius: 0)
                            : const CoffeeThumbDrawing(),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              roaster.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.titleSmall?.copyWith(fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}

class _OriginCard extends StatelessWidget {
  const _OriginCard(this.code, this.cover, this.index);
  final String code;
  final CatalogEntry? cover;
  final int index;

  static const _nameStyle = TextStyle(
    color: Colors.white,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    height: 1.15,
  );

  @override
  Widget build(BuildContext context) {
    final flag = countryByCode(code)?.flag ?? '';
    final name = countryName(code);
    final photo = cover?.coffee.photo;
    const turn = 0.314; // 18°
    final painter = TextPainter(
      text: TextSpan(text: name, style: _nameStyle),
      maxLines: 2,
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: 108);
    final twoLines = painter.computeLineMetrics().length > 1;
    painter.dispose();
    return SizedBox(
      width: 132,
      height: 168,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Material(
          color: originColors[index % originColors.length],
          child: InkWell(
            key: ValueKey('origin-$code'),
            onTap: () => context.push('/discover/origin/$code'),
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                if (photo != null)
                  Positioned(
                    right: -18,
                    bottom: twoLines ? -32 : -14,
                    child: Transform.rotate(
                      angle: turn,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: const [
                            BoxShadow(color: Color(0x4D000000), blurRadius: 12, offset: Offset(0, 4)),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 92,
                            height: 118,
                            child: CatalogPhotoImage(
                              path: photo.thumb,
                              cacheWidth: 276,
                              fallback: const SizedBox(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  Positioned(
                    right: -10,
                    bottom: -14,
                    child: Transform.rotate(
                      angle: turn,
                      child: Text(flag, style: const TextStyle(fontSize: 72)),
                    ),
                  ),
                Positioned(
                  left: 12,
                  top: 10,
                  child: SizedBox(
                    height: 22,
                    child: Text(flag, style: const TextStyle(fontSize: 18, height: 1.2)),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  top: 34,
                  child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: _nameStyle),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MethodItem extends StatelessWidget {
  const _MethodItem(this.target);
  final BrewTarget target;

  Widget _icon(Color color) => switch (target) {
    BrewTarget.espresso => Icon(Icons.coffee, size: 28, color: color),
    BrewTarget.filter => Icon(Icons.filter_alt_outlined, size: 28, color: color),
    BrewTarget.milk => Icon(Icons.local_cafe_outlined, size: 28, color: color),
    BrewTarget.moka => MokaPotIcon(size: 28, color: color),
    BrewTarget.frenchPress => Icon(Icons.local_drink_outlined, size: 28, color: color),
    BrewTarget.aeroPress => Icon(Icons.coffee_maker_outlined, size: 28, color: color),
    BrewTarget.coldBrew => Icon(Icons.ac_unit, size: 28, color: color),
    BrewTarget.omni => Icon(Icons.coffee, size: 28, color: color),
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 76,
      child: InkWell(
        key: ValueKey('method-${target.name}'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push('/discover/method/${target.name}'),
        child: Column(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(color: scheme.surfaceContainerHigh, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: _icon(scheme.primary),
            ),
            const SizedBox(height: 8),
            Text(
              target.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w500,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
