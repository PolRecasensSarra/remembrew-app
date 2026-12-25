import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_tabs.dart';
import '../../core/providers.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../library/coffee_card.dart';

/// Wishlist tab: the shopping list. Coffees get here with the bookmark on
/// their sheet; logging a bag of one takes it off. No filters: only an order.
class WishlistScreen extends ConsumerStatefulWidget {
  const WishlistScreen({super.key});

  @override
  ConsumerState<WishlistScreen> createState() => _WishlistScreenState();
}

class _WishlistScreenState extends ConsumerState<WishlistScreen> {
  final _scroll = ScrollController();

  /// Coffees swiped away, hidden until the data no longer has them.
  final _swiped = <Object>{};

  /// The library id, or the catalog id of a coffee not in the library.
  static Object _keyOf(CoffeeListItem item) => item.coffee.id ?? item.coffee.catalogId!;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _remove(CoffeeListItem item) async {
    final key = _keyOf(item);
    setState(() => _swiped.add(key));
    final repo = ref.read(repositoryProvider);
    final id = item.coffee.id;
    final DateTime? addedAt;
    final Future<void> Function() restore;
    if (id != null) {
      addedAt = await repo.wishlistAddedAt(id);
      await repo.removeFromWishlist(id);
      restore = () => repo.addToWishlist(id, addedAt: addedAt);
    } else {
      final entry = CatalogEntry.fromSnapshot(item.coffee.catalogSnapshot)!;
      addedAt = await repo.catalogWishlistAddedAt(entry.id);
      await repo.removeCatalogFromWishlist(entry.id);
      restore = () => repo.addCatalogToWishlist(entry, addedAt: addedAt);
    }
    if (!mounted) return;
    showAppMessage(context, l10n.removedFromWishlist,
        icon: Icons.bookmark_remove_outlined, actionLabel: l10n.undo, onAction: () {
      if (mounted) setState(() => _swiped.remove(key));
      restore();
    });
  }

  @override
  Widget build(BuildContext context) {
    scrollToTopOnReselect(ref, AppTab.wishlist, _scroll);
    final list = ref.watch(wishlistProvider);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.wishlist)),
      body: list.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(
            icon: Icons.error_outline, title: l10n.somethingWentWrong, message: '$e'),
        data: (shown) {
          final data = shown.items;
          _swiped.removeWhere((key) => !data.any((i) => _keyOf(i) == key));
          final items = [for (final i in data) if (!_swiped.contains(_keyOf(i))) i];
          if (items.isEmpty) {
            return EmptyState(
              icon: Icons.bookmark_border,
              title: l10n.nothingOnWishlist,
              message: l10n.nothingOnWishlistInfo,
              action: OutlinedButton(
                onPressed: () {
                  final filter = ref.read(filterProvider.notifier);
                  filter.update(ref.read(filterProvider).copyWith(shelf: ShelfView.library));
                  context.go('/');
                },
                child: Text(l10n.openLibrary),
              ),
            );
          }
          return ListView.separated(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            itemCount: items.length + 1,
            separatorBuilder: (_, i) => SizedBox(height: i == 0 ? 4 : 10),
            itemBuilder: (_, i) {
              if (i == 0) {
                return Row(children: [
                  Text(l10n.coffees(items.length),
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(color: scheme.outline)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: _SortButton(sort: shown.sort),
                    ),
                  ),
                ]);
              }
              final item = items[i - 1];
              final id = item.coffee.id;
              // Swipe a coffee away, as in a shopping list.
              return Dismissible(
                key: ValueKey('wishlist-${_keyOf(item)}'),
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
                onDismissed: (_) => _remove(item),
                child: Consumer(
                  builder: (_, ref, _) {
                    final gone = id == null &&
                        (ref.watch(catalogGoneProvider(item.coffee.catalogId!)).value ?? false);
                    return CoffeeCard(
                      item: item,
                      showState: false,
                      hero: false,
                      personal: false,
                      note: gone ? l10n.goneFromCatalog : null,
                      // Wishlist coffees open their read-only sheet.
                      onTap: () => context.push(id != null
                          ? '/wishlist/coffee/$id'
                          : '/wishlist/catalog/${item.coffee.catalogId}'),
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// The Wishlist's order: date added, roaster or name.
class _SortButton extends ConsumerWidget {
  const _SortButton({required this.sort});
  final WishlistSort sort;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<WishlistSort>(
      tooltip: l10n.sortWishlist,
      initialValue: sort,
      onSelected: ref.read(wishlistSortProvider.notifier).set,
      itemBuilder: (_) => [
        for (final s in WishlistSort.values)
          CheckedPopupMenuItem(value: s, checked: s == sort, child: Text(s.label)),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.swap_vert, size: 20, color: scheme.primary),
          const SizedBox(width: 8),
          Flexible(
            child: Text(sort.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(color: scheme.primary)),
          ),
        ]),
      ),
    );
  }
}
