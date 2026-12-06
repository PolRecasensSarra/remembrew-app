import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../domain/models.dart';
import '../common/widgets.dart';
import '../detail/coffee_sheet_sections.dart';

/// A coffee on the wishlist, read-only: only what is on the bag (no tasting,
/// bags, recipes, favourite or edit). The same sheet will show coffees from
/// the Coffee DB that are not in the library.
class WishlistCoffeeScreen extends ConsumerWidget {
  const WishlistCoffeeScreen({super.key, required this.coffeeId});
  final int coffeeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(coffeeDetailProvider(coffeeId));
    return detail.when(
      skipLoadingOnReload: true,
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(appBar: AppBar(), body: Center(child: Text('$e'))),
      data: (d) => d == null
          ? Scaffold(
              appBar: AppBar(),
              body: const EmptyState(icon: Icons.coffee, title: 'Coffee not found'))
          : _WishlistSheet(coffee: d.coffee),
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
    showAppMessage(context, 'Removed from Wishlist',
        icon: Icons.bookmark_remove_outlined,
        actionLabel: 'Undo',
        onAction: () => repo.addToWishlist(id, addedAt: addedAt));
    if (context.canPop()) context.pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = coffee;
    final onList = ref.watch(isWishlistedProvider(c.id!)).value ?? true;
    return Scaffold(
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
                    tooltip: 'Remove from Wishlist',
                    icon: const Icon(Icons.bookmark),
                    onPressed: () => _remove(context, ref),
                  ),
              ],
              flexibleSpace: FlexibleSpaceBar(background: CoffeeHeroImage(coffee: c)),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
            sliver: SliverList.list(
              children: [
                CoffeeSheetHeader(coffee: c),
                CoffeeSheetBody(coffee: c, emptyOriginMessage: 'No origin details.'),
                CoffeeDetailsSection(coffee: c),
                const SizedBox(height: 24),
                // Editing, bags and tastings live in the library sheet.
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => context.push('/coffee/${c.id}'),
                    icon: const Icon(Icons.local_library_outlined),
                    label: const Text('Open in my library'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
