import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../common/coffee_bean_icon.dart';
import '../common/widgets.dart';
import 'coffee_card.dart';
import 'filter_sheet.dart';
import 'search_suggestions.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  /// Non-null while picking two coffees to compare.
  List<int>? _compare;

  // Search is a mode of the library, like iOS Mail or WhatsApp: the app bar
  // becomes the field and everything else steps aside (filters, shelf, the
  // add button), leaving only the field and what it finds. It looks through
  // every coffee and leaves the library's own filters untouched, so closing
  // it brings the library back exactly as it was.
  bool _searching = false;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onSearchChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _query = v.trim());
    });
    setState(() {}); // shows or hides the clear button
  }

  /// Puts [v] in the field and searches it.
  void _fillSearch(String v) {
    _debounce?.cancel();
    _search.value = TextEditingValue(
      text: v,
      selection: TextSelection.collapsed(offset: v.length),
    );
    setState(() => _query = v.trim());
  }

  /// Empties the field and stays in it, ready for a new search.
  void _clearSearch() {
    _fillSearch('');
    _searchFocus.requestFocus();
  }

  void _openSearch() => setState(() => _searching = true);

  void _closeSearch() {
    _debounce?.cancel();
    _search.clear();
    _searchFocus.unfocus();
    setState(() {
      _query = '';
      _searching = false;
    });
  }

  void _rememberSearch() => ref.read(recentSearchesProvider.notifier).add(_search.text);

  Widget _buildSearch(BuildContext context) {
    return PopScope(
      // Back closes the search first, then leaves the library.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeSearch();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Close search',
            icon: const Icon(Icons.arrow_back),
            onPressed: _closeSearch,
          ),
          titleSpacing: 0,
          title: TextField(
            controller: _search,
            focusNode: _searchFocus,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: _onSearchChanged,
            // Enter only puts the keyboard away: the results are already
            // showing. It also keeps the search among the recent ones.
            onSubmitted: (v) {
              _fillSearch(v);
              _rememberSearch();
            },
            decoration: const InputDecoration(
              hintText: 'Name, roaster, origin, notes…',
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
            ),
          ),
          actions: [
            if (_search.text.isNotEmpty)
              IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close),
                onPressed: _clearSearch,
              ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant),
          ),
        ),
        body: _query.isEmpty
            ? CustomScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: SearchSuggestions(
                      onPick: _fillSearch,
                      onRecent: (r) {
                        _fillSearch(r);
                        _rememberSearch();
                        _searchFocus.unfocus();
                      },
                    ),
                  ),
                ],
              )
            : _SearchResults(
                query: _query,
                onOpen: (id) {
                  // A search that led somewhere is worth offering again.
                  _rememberSearch();
                  context.push('/coffee/$id');
                },
              ),
      ),
    );
  }

  /// Wishlist coffees swiped away, hidden until the data no longer has them.
  final _swiped = <int>{};

  Future<void> _removeFromWishlist(int id) async {
    setState(() => _swiped.add(id));
    final repo = ref.read(repositoryProvider);
    final addedAt = await repo.wishlistAddedAt(id);
    await repo.removeFromWishlist(id);
    if (!mounted) return;
    showAppMessage(context, 'Removed from Wishlist',
        icon: Icons.bookmark_remove_outlined,
        actionLabel: 'Undo', onAction: () {
      if (mounted) setState(() => _swiped.remove(id));
      repo.addToWishlist(id, addedAt: addedAt);
    });
  }

  void _toggleCompare(int id) {
    final picked = _compare ?? [];
    setState(() {
      if (picked.contains(id)) {
        picked.remove(id);
      } else if (picked.length < 2) {
        picked.add(id);
      } else {
        showAppMessage(context, 'You can compare two coffees at a time', icon: Icons.info_outline);
      }
      _compare = picked;
    });
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(filterProvider);
    final list = ref.watch(coffeeListProvider);
    final notifier = ref.read(filterProvider.notifier);
    final scheme = Theme.of(context).colorScheme;

    final compare = _compare;
    if (_searching && compare == null) return _buildSearch(context);
    return Scaffold(
      floatingActionButton: compare != null
          ? FloatingActionButton.extended(
              onPressed: compare.length == 2
                  ? () {
                      final ids = [...compare];
                      setState(() => _compare = null);
                      context.push('/compare?a=${ids[0]}&b=${ids[1]}');
                    }
                  : null,
              backgroundColor: compare.length == 2 ? null : scheme.surfaceContainerHighest,
              icon: const Icon(Icons.compare_arrows),
              label: Text(compare.length == 2 ? 'Compare' : 'Pick ${2 - compare.length} more'),
            )
          // Nothing is created on the Wishlist: coffees get there with the
          // bookmark on their sheet (and later from Discover), so "Add
          // coffee" would read as adding to it. Hidden rather than null, so
          // it goes in the same frame as the list instead of shrinking away.
          : Visibility(
              // Follows the shelf of the list on screen, so it changes with it.
              visible: (list.value?.filter.shelf ?? filter.shelf) != ShelfView.wishlist,
              child: FloatingActionButton.extended(
                onPressed: () => showAddCoffeeSheet(context),
                icon: const Icon(Icons.add),
                label: const Text('Add coffee'),
              ),
            ),
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            floating: true,
            snap: true,
            leading: compare == null
                ? null
                : IconButton(
                    tooltip: 'Stop comparing',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _compare = null),
                  ),
            title: compare != null
                ? Text('Compare · ${compare.length}/2 selected')
                : const _Wordmark(),
            actions: compare != null
                ? null
                : [
                    IconButton(
                      tooltip: 'Search',
                      icon: const Icon(Icons.search),
                      onPressed: _openSearch,
                    ),
                    const SizedBox(width: 4),
                  ],
            // Compare is on standby: the screen and route exist, but there is
            // no entry point in the UI for now (see ROADMAP.md).
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(48),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(
                  children: [
                    SizedBox(
                      height: 40,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          _FiltersChip(
                            count: filter.activeCount,
                            onPressed: () => showFilterSheet(context),
                          ),
                          _QuickChip(
                            label: 'Specialty',
                            selected: filter.specialty == true,
                            onTap: (v) => notifier.update(
                                filter.copyWith(specialty: v ? true : null)),
                          ),
                          _QuickChip(
                            label: 'Favourites',
                            selected: filter.favoritesOnly,
                            onTap: (v) => notifier
                                .update(filter.copyWith(favoritesOnly: v)),
                          ),
                          for (final f in CoffeeForm.values)
                            _QuickChip(
                              label: f.label,
                              selected: filter.forms.contains(f),
                              onTap: (v) => notifier.update(filter.copyWith(
                                forms: v
                                    ? {...filter.forms, f}
                                    : ({...filter.forms}..remove(f)),
                              )),
                            ),
                          for (final t in [BrewTarget.espresso, BrewTarget.filter])
                            _QuickChip(
                              label: 'For ${t.label.toLowerCase()}',
                              selected: filter.bestFor.contains(t),
                              onTap: (v) => notifier.update(filter.copyWith(
                                bestFor: v
                                    ? {...filter.bestFor, t}
                                    : ({...filter.bestFor}..remove(t)),
                              )),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            sliver: SliverToBoxAdapter(
              child: SegmentedButton<ShelfView>(
                showSelectedIcon: false,
                // Three shelves fit on a small phone.
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
                ),
                // Icons only where the three labels have room for them.
                segments: [
                  for (final (view, icon) in [
                    (ShelfView.atHome, Icons.kitchen_outlined),
                    (ShelfView.library, Icons.local_library_outlined),
                    (ShelfView.wishlist, Icons.bookmark_border),
                  ])
                    ButtonSegment(
                        value: view,
                        icon: MediaQuery.sizeOf(context).width >= 380 ? Icon(icon) : null,
                        label: Text(view.label)),
                ],
                selected: {filter.shelf},
                onSelectionChanged: (v) => notifier.update(filter.copyWith(shelf: v.first)),
              ),
            ),
          ),
          ...list.when(
      skipLoadingOnReload: true,
            data: (shown) {
              // Draw the list as the shelf it was loaded for: while the next
              // one loads, the previous list is still shown.
              final filter = shown.filter;
              final data = shown.items;
              // Wishlist coffees swiped away stay hidden until the data no
              // longer has them.
              _swiped.removeWhere((id) => !data.any((i) => i.coffee.id == id));
              final items = [for (final i in data) if (!_swiped.contains(i.coffee.id)) i];
              if (items.isEmpty) {
                final narrowed =
                    filter.query.isNotEmpty || filter.activeCount > 0;
                final atHome = filter.shelf == ShelfView.atHome;
                final wishlist = filter.shelf == ShelfView.wishlist;
                return [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: (!narrowed && wishlist)
                        ? const EmptyState(
                            icon: Icons.bookmark_border,
                            title: 'Nothing on your Wishlist yet',
                            message: 'Tap the bookmark on any coffee to save it for later.',
                          )
                        : (!narrowed && atHome && (ref.watch(statsProvider).value?.coffeeCount ?? 0) > 0)
                        ? EmptyState(
                            icon: Icons.kitchen_outlined,
                            title: 'Nothing at home',
                            message: 'No bag is open or waiting to be opened. Add a new one, '
                                'or look through every coffee you have had.',
                            action: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                              FilledButton.icon(
                                onPressed: () => showAddCoffeeSheet(context),
                                icon: const Icon(Icons.add),
                                label: const Text('Add coffee'),
                              ),
                              OutlinedButton(
                                onPressed: () =>
                                    notifier.update(
                                        ref.read(filterProvider).copyWith(shelf: ShelfView.library)),
                                child: const Text('Open library'),
                              ),
                            ]),
                          )
                        : narrowed
                        ? EmptyState(
                            icon: Icons.filter_alt_off_outlined,
                            title: 'No coffees match',
                            message: 'No coffee here has everything the filters ask for.',
                            // The one place outside the filter sheet that
                            // offers to clear: here it is the way out.
                            action: FilledButton.tonal(
                              onPressed: () => notifier
                                  .update(ref.read(filterProvider).clearFilters().copyWith(query: '')),
                              child: const Text('Clear filters'),
                            ),
                          )
                        : EmptyState(
                            icon: Icons.coffee_maker_outlined,
                            title: 'Your coffee shelf is empty',
                            message:
                                'Scan the barcode of your next bag or add it by name.',
                            action: FilledButton.icon(
                              onPressed: () => showAddCoffeeSheet(context),
                              icon: const Icon(Icons.add),
                              label: const Text('Add your first coffee'),
                            ),
                          ),
                  ),
                ];
              }
              final wishlist = filter.shelf == ShelfView.wishlist;
              Widget card(CoffeeListItem item, {bool showState = true, bool hero = true}) {
                final id = item.coffee.id!;
                final tile = CoffeeCard(
                  item: item,
                  showState: showState,
                  hero: hero,
                  personal: !wishlist,
                  selected: compare?.contains(id),
                  onTap: compare != null
                      ? () => _toggleCompare(id)
                      // Wishlist coffees open their read-only sheet.
                      : wishlist
                          ? () => context.push('/wishlist/coffee/$id')
                          : null,
                  onLongPress: compare == null ? null : () => _toggleCompare(id),
                );
                if (!wishlist || compare != null) return tile;
                // Swipe a Wishlist coffee away, as in a shopping list.
                return Dismissible(
                  key: ValueKey('wishlist-$id'),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 24),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(Icons.bookmark_remove_outlined, color: scheme.onErrorContainer),
                  ),
                  onDismissed: (_) => _removeFromWishlist(id),
                  child: tile,
                );
              }

              Widget list(List<Widget> cards, {double bottom = 0}) => SliverPadding(
                    padding: EdgeInsets.fromLTRB(16, 4, 16, bottom),
                    sliver: SliverList.separated(
                      itemCount: cards.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, i) => cards[i],
                    ),
                  );

              final atHome = filter.shelf == ShelfView.atHome;
              final List<Widget> body;
              if (atHome) {
                // The fridge first, then the pantry, each in the chosen order.
                final open = [for (final i in items) if (i.state == BagState.open) i];
                final sealed = [for (final i in items) if (i.state == BagState.unopened) i];
                final openIds = {for (final i in open) i.coffee.id};
                Widget section(String title, List<CoffeeListItem> its, {required bool last}) =>
                    SliverMainAxisGroup(slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                        sliver: SliverToBoxAdapter(
                          child: SectionLabel(
                              '$title · ${its.fold<int>(0, (n, i) => n + i.bagCount)}'),
                        ),
                      ),
                      list([
                        for (final i in its)
                          card(i,
                              showState: false,
                              hero: i.state == BagState.open || !openIds.contains(i.coffee.id)),
                      ], bottom: last ? 96 : 0),
                    ]);
                body = [
                  if (open.isNotEmpty) section('Open', open, last: sealed.isEmpty),
                  if (sealed.isNotEmpty) section('Unopened', sealed, last: true),
                ];
              } else if (wishlist) {
                body = [
                  list([for (final i in items) card(i, showState: false, hero: false)],
                      bottom: 96),
                ];
              } else {
                body = [list([for (final i in items) card(i)], bottom: 96)];
              }
              final bags = items.fold<int>(0, (n, i) => n + i.bagCount);
              return [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Text(
                          atHome ? plural(bags, 'bag') : plural(items.length, 'coffee'),
                          style: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(color: scheme.outline),
                        ),
                        const SizedBox(width: 12),
                        if (wishlist)
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: _WishlistSortButton(filter: filter),
                            ),
                          )
                        else
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: () => showSortSheet(context),
                              icon: const Icon(Icons.swap_vert, size: 20),
                              label: Text(
                                filter.sort.describe(filter.sortReversed),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                ...body,
              ];
            },
            loading: () => [
              const SliverFillRemaining(
                  child: Center(child: CircularProgressIndicator())),
            ],
            error: (e, _) => [
              SliverFillRemaining(
                child: EmptyState(
                    icon: Icons.error_outline,
                    title: 'Something went wrong',
                    message: '$e'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Search results: every coffee, whatever the library's filters and shelf,
/// in the library's sort order.
final _searchResultsProvider =
    FutureProvider.autoDispose.family<List<CoffeeListItem>, String>((ref, query) {
  ref.watch(dataRevisionProvider);
  final (sort, reversed) =
      ref.watch(filterProvider.select((f) => (f.sort, f.sortReversed)));
  return ref
      .watch(repositoryProvider)
      .search(CoffeeFilter(query: query, sort: sort, sortReversed: reversed));
});

class _SearchResults extends ConsumerStatefulWidget {
  const _SearchResults({required this.query, required this.onOpen});
  final String query;
  final ValueChanged<int> onOpen;

  @override
  ConsumerState<_SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends ConsumerState<_SearchResults> {
  /// The last results, kept on screen while the next ones load so the list
  /// does not flash at every key.
  List<CoffeeListItem>? _shown;

  @override
  Widget build(BuildContext context) {
    final results = ref.watch(_searchResultsProvider(widget.query));
    if (results.hasValue) _shown = results.value;
    final items = _shown;
    if (results.hasError && !results.hasValue) {
      return EmptyState(
          icon: Icons.error_outline, title: 'Something went wrong', message: '${results.error}');
    }
    if (items == null) return const SizedBox.shrink();
    if (items.isEmpty) {
      return const EmptyState(
        icon: Icons.search_off,
        title: 'No coffees match',
        message: 'Try other words.',
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return ListView.separated(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: items.length + 1,
      separatorBuilder: (_, i) => SizedBox(height: i == 0 ? 6 : 10),
      itemBuilder: (_, i) {
        if (i == 0) {
          return Text(plural(items.length, 'coffee'),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(color: scheme.outline));
        }
        final item = items[i - 1];
        return CoffeeCard(item: item, onTap: () => widget.onOpen(item.coffee.id!));
      },
    );
  }
}

/// App name as the library header: "Remem" + "brew" in the accent colour.
class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.6,
          color: scheme.onSurface,
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CoffeeBeanIcon(color: scheme.primary, size: 26),
        const SizedBox(width: 8),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Remem'),
            TextSpan(text: 'brew', style: TextStyle(color: scheme.primary)),
          ]),
          style: style,
        ),
      ],
    );
  }
}

/// The Wishlist's own order: date added, roaster or name.
class _WishlistSortButton extends ConsumerWidget {
  const _WishlistSortButton({required this.filter});
  final CoffeeFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<WishlistSort>(
      tooltip: 'Sort Wishlist',
      initialValue: filter.wishlistSort,
      onSelected: (s) =>
          ref.read(filterProvider.notifier).update(ref.read(filterProvider).copyWith(wishlistSort: s)),
      itemBuilder: (_) => [
        for (final s in WishlistSort.values)
          CheckedPopupMenuItem(value: s, checked: s == filter.wishlistSort, child: Text(s.label)),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.swap_vert, size: 20, color: scheme.primary),
          const SizedBox(width: 8),
          Text(filter.wishlistSort.label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(color: scheme.primary)),
        ]),
      ),
    );
  }
}

/// Sort field + direction picker.
void showSortSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _SortSheet(),
  );
}

class _SortSheet extends ConsumerWidget {
  const _SortSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(filterProvider);
    final notifier = ref.read(filterProvider.notifier);
    final t = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Sort by', style: t.titleLarge),
            const SizedBox(height: 8),
            RadioGroup<SortOption>(
              groupValue: filter.sort,
              onChanged: (s) {
                if (s != null) notifier.setSort(s);
              },
              child: Column(
                children: [
                  for (final s in SortOption.values)
                    RadioListTile<SortOption>(
                      contentPadding: EdgeInsets.zero,
                      value: s,
                      title: Text(s.label),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text('Order', style: t.titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  icon: const Icon(Icons.arrow_downward),
                  label: Text(filter.sort.naturalOrder),
                ),
                ButtonSegment(
                  value: true,
                  icon: const Icon(Icons.arrow_upward),
                  label: Text(filter.sort.reversedOrder),
                ),
              ],
              selected: {filter.sortReversed},
              onSelectionChanged: (v) =>
                  notifier.setSort(filter.sort, reversed: v.first),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the filter sheet. Tinted, with the count, while filters are on.
class _FiltersChip extends StatelessWidget {
  const _FiltersChip({required this.count, required this.onPressed});
  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = count > 0;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        tooltip: 'Filters',
        avatar: Icon(Icons.tune, size: 18,
            color: active ? scheme.onSecondaryContainer : scheme.onSurfaceVariant),
        label: Text(active ? 'Filters · $count' : 'Filters'),
        backgroundColor: active ? scheme.secondaryContainer : null,
        side: active ? BorderSide.none : null,
        onPressed: onPressed,
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final ValueChanged<bool> onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(label: Text(label), selected: selected, onSelected: onTap),
    );
  }
}

/// Bottom sheet with the three ways of adding a coffee.
void showAddCoffeeSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.qr_code_scanner),
            title: const Text('Scan barcode'),
            subtitle: const Text('Look it up in Open Food Facts'),
            onTap: () {
              Navigator.pop(sheet);
              context.push('/scan');
            },
          ),
          ListTile(
            leading: const Icon(Icons.travel_explore),
            title: const Text('Search by name'),
            subtitle: const Text('Your library and Open Food Facts'),
            onTap: () {
              Navigator.pop(sheet);
              context.push('/lookup');
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_note),
            title: const Text('Enter manually'),
            subtitle: const Text('Fill in the coffee sheet yourself'),
            onTap: () {
              Navigator.pop(sheet);
              context.push('/add');
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}
