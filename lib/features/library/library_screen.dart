import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_tabs.dart';
import '../../core/providers.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../common/coffee_bean_icon.dart';
import '../common/filter_menu.dart';
import '../common/widgets.dart';
import '../discover/active_filters.dart';
import 'coffee_card.dart';
import 'library_filter_sheet.dart';
import 'open_coffee_cards.dart';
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
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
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
    scrollToTopOnReselect(ref, AppTab.coffees, _scroll);
    final filter = ref.watch(filterProvider);
    final list = ref.watch(coffeeListProvider);
    final notifier = ref.read(filterProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final equipment = ref.watch(equipmentListProvider).value ?? const [];
    final active = activeFilters(
      filter,
      const {},
      equipmentNames: {for (final e in equipment) e.id!: e.name},
    );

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
          : FloatingActionButton.extended(
              onPressed: () => showAddCoffeeSheet(context),
              icon: const Icon(Icons.add),
              label: const Text('Add coffee'),
            ),
      body: CustomScrollView(
        controller: _scroll,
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
                // Only shrinks on a narrow screen with large text.
                : const FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: _Wordmark(),
                  ),
            actions: compare != null
                ? null
                : [
                    IconButton(
                      tooltip: 'Search',
                      icon: const Icon(Icons.search),
                      onPressed: _openSearch,
                    ),
                    _FiltersButton(
                      on: filter.activeCount > 0,
                      onPressed: () => showLibraryFilterSheet(
                        context,
                        initial: filter,
                        onApply: notifier.update,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
            // Compare is on standby: the screen and route exist, but there is
            // no entry point in the UI for now (see ROADMAP.md).
            bottom: compare != null || active.isEmpty
                ? null
                : _ActivePills(
                    active,
                    height: _ActivePills.heightOf(context),
                    onChange: notifier.update,
                  ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            sliver: SliverToBoxAdapter(
              child: SegmentedButton<ShelfView>(
                showSelectedIcon: false,
                segments: [
                  for (final (view, icon) in [
                    (ShelfView.atHome, Icons.kitchen_outlined),
                    (ShelfView.library, Icons.local_library_outlined),
                  ])
                    ButtonSegment(value: view, icon: Icon(icon), label: Text(view.label)),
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
              final items = shown.items;
              if (items.isEmpty) {
                final narrowed =
                    filter.query.isNotEmpty || filter.activeCount > 0;
                final atHome = filter.shelf == ShelfView.atHome;
                return [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: (!narrowed && atHome && (ref.watch(statsProvider).value?.coffeeCount ?? 0) > 0)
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
              Widget card(CoffeeListItem item,
                  {bool showState = true, bool hero = true, bool brief = false}) {
                final id = item.coffee.id!;
                return CoffeeCard(
                  item: item,
                  showState: showState,
                  hero: hero,
                  brief: brief,
                  selected: compare?.contains(id),
                  onTap: compare != null ? () => _toggleCompare(id) : null,
                  onLongPress: compare == null ? null : () => _toggleCompare(id),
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
                Widget section(String title, List<CoffeeListItem> its,
                        {required bool last, bool big = false}) =>
                    SliverMainAxisGroup(slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                        sliver: SliverToBoxAdapter(
                          child: SectionLabel(
                              '$title · ${its.fold<int>(0, (n, i) => n + i.bagCount)}'),
                        ),
                      ),
                      if (big)
                        SliverPadding(
                          padding: EdgeInsets.only(top: 4, bottom: last ? 96 : 0),
                          sliver: SliverToBoxAdapter(child: OpenCoffeeCards(its)),
                        )
                      else
                        list([
                          for (final i in its)
                            card(i,
                                showState: false,
                                hero: i.state == BagState.open || !openIds.contains(i.coffee.id),
                                brief: i.state == BagState.unopened),
                        ], bottom: last ? 96 : 0),
                    ]);
                body = [
                  if (open.isNotEmpty)
                    // Comparing picks from the usual cards.
                    section('Open', open, last: sealed.isEmpty, big: compare == null),
                  if (sealed.isNotEmpty) section('Unopened', sealed, last: true),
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

/// Opens the filters; filled while there are some on.
class _FiltersButton extends StatelessWidget {
  const _FiltersButton({required this.on, required this.onPressed});
  final bool on;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 40,
      height: 40,
      child: Material(
        key: const ValueKey('library-filters'),
        color: on ? scheme.primary : Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: IconButton(
          tooltip: 'Filters',
          padding: EdgeInsets.zero,
          icon: Icon(Icons.tune, color: on ? scheme.onPrimary : null),
          onPressed: onPressed,
        ),
      ),
    );
  }
}

/// The filters that are on, under the bar; touching one turns it off.
class _ActivePills extends StatelessWidget implements PreferredSizeWidget {
  const _ActivePills(this.active, {required this.height, required this.onChange});
  final List<ActiveFilter> active;
  final double height;
  final ValueChanged<CoffeeFilter> onChange;

  /// 36, or what the flag takes (16, its tallest text) when the text is large.
  static double heightOf(BuildContext context) {
    final line = DefaultTextStyle.of(context).style.height ?? 1.43;
    return max(36, (MediaQuery.textScalerOf(context).scale(16) * line).ceilToDouble());
  }

  @override
  Size get preferredSize => Size.fromHeight(height + 12);

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Row(
        children: [
          for (final (i, a) in active.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            ActivePill(a, onRemove: () => onChange(a.without)),
          ],
        ],
      ),
    ),
  );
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
            title: const Text('Scan barcode or bag'),
            subtitle: const Text('Look it up in the catalog'),
            onTap: () {
              Navigator.pop(sheet);
              context.push('/scan');
            },
          ),
          ListTile(
            leading: const Icon(Icons.travel_explore),
            title: const Text('Search by name'),
            subtitle: const Text('Your library and the catalog'),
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
