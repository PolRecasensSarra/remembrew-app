import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../detail/coffee_sheet_sections.dart';
import '../detail/purchase_sheet.dart';

/// A coffee on the Wishlist, read-only: its catalog sheet only (no tasting,
/// bags, recipes, favourite or edit). It reads from the coffee catalog, the
/// library today and the Coffee DB later.
class WishlistCoffeeScreen extends ConsumerWidget {
  const WishlistCoffeeScreen({super.key, required this.coffeeId});
  final int coffeeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = ref.watch(catalogEntryProvider(coffeeId));
    return entry.when(
      skipLoadingOnReload: true,
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(appBar: AppBar(), body: Center(child: Text('$e'))),
      data: (c) => c == null
          ? Scaffold(
              appBar: AppBar(),
              body: EmptyState(icon: Icons.coffee, title: l10n.coffeeNotFound))
          : _WishlistSheet(coffee: c),
    );
  }
}

class _WishlistSheet extends ConsumerWidget {
  const _WishlistSheet({required this.coffee});
  final Coffee coffee;

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(repositoryProvider);
    final id = coffee.id!;
    final addedAt = await repo.wishlistAddedAt(id);
    await repo.removeFromWishlist(id);
    if (!context.mounted) return;
    showAppMessage(context, l10n.removedFromWishlist,
        icon: Icons.bookmark_remove_outlined,
        actionLabel: l10n.undo,
        onAction: () => repo.addToWishlist(id, addedAt: addedAt));
    if (context.canPop()) context.pop();
  }

  /// Logs the bag; saving it takes the coffee off the Wishlist, so the
  /// library sheet with the new bag takes this one's place.
  Future<void> _bought(BuildContext context) async {
    final id = coffee.id!;
    final saved = await showPurchaseSheet(context, coffeeId: id);
    if (saved && context.mounted) context.pushReplacement('/coffee/$id');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = coffee;
    final onList = ref.watch(isWishlistedProvider(c.id!)).value ?? true;
    return Scaffold(
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: () => _bought(context),
          icon: const Icon(Icons.shopping_bag_outlined),
          label: Text(l10n.iBoughtIt),
        ),
      ),
      body: CustomScrollView(
        slivers: [
          // Same readable buttons on any photo as the library sheet.
          IconButtonTheme(
            data: IconButtonThemeData(style: heroActionStyle(Theme.of(context).colorScheme)),
            child: SliverAppBar(
              pinned: true,
              expandedHeight: 300,
              actionsPadding: const EdgeInsets.only(right: 8),
              actions: [
                if (onList)
                  IconButton(
                    tooltip: l10n.removeFromWishlist,
                    icon: const Icon(Icons.bookmark),
                    onPressed: () => _remove(context, ref),
                  ),
              ],
              flexibleSpace: FlexibleSpaceBar(background: CoffeeHeroImage(coffee: c)),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            sliver: SliverList.list(
              children: [
                CoffeeSheetHeader(coffee: c, compareKey: '${c.id}'),
                CoffeeSheetBody(coffee: c, emptyOriginMessage: l10n.noOriginDetails),
                CoffeeDetailsSection(coffee: c),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
