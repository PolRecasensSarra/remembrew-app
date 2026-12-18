import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/account_screen.dart';
import '../features/catalog/catalog_coffee_screen.dart';
import '../features/compare/compare_screen.dart';
import '../features/detail/coffee_detail_screen.dart';
import '../features/discover/all_origins_screen.dart';
import '../features/discover/all_roasters_screen.dart';
import '../features/discover/discover_list_screen.dart';
import '../features/discover/discover_screen.dart';
import '../domain/equipment.dart';
import '../features/edit/coffee_edit_screen.dart';
import '../features/equipment/equipment_edit_screen.dart';
import '../features/equipment/equipment_list_screen.dart';
import '../features/library/library_screen.dart';
import '../features/lookup/lookup_screen.dart';
import '../features/recipes/recipe_screen.dart';
import '../features/recipes/recipes_screen.dart';
import '../features/scanner/scanner_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/stats/stats_lists_screen.dart';
import '../features/stats/stats_screen.dart';
import '../features/wishlist/wishlist_coffee_screen.dart';
import '../features/wishlist/wishlist_screen.dart';
import '../features/you/you_screen.dart';
import 'app_tabs.dart';
import '../domain/models.dart';

final appRouter = GoRouter(
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => _HomeShell(shell: shell),
      branches: [
        // In the order of AppTab.
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/', builder: (_, _) => const LibraryScreen()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/discover',
              builder: (_, _) => const DiscoverScreen(),
              routes: [
                GoRoute(
                  path: 'roasters',
                  builder: (_, _) => const AllRoastersScreen(),
                ),
                GoRoute(
                  path: 'origins',
                  builder: (_, _) => const AllOriginsScreen(),
                ),
                GoRoute(
                  path: 'roaster/:id',
                  builder: (_, state) =>
                      DiscoverListScreen.roaster(state.pathParameters['id']!),
                ),
                GoRoute(
                  path: 'origin/:code',
                  builder: (_, state) =>
                      DiscoverListScreen.origin(state.pathParameters['code']!),
                ),
                GoRoute(
                  path: 'method/:name',
                  builder: (_, state) =>
                      DiscoverListScreen.method(state.pathParameters['name']!),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/wishlist',
              builder: (_, _) => const WishlistScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/recipes', builder: (_, _) => const RecipesScreen()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/you',
              builder: (_, _) => const YouScreen(),
              routes: [
                GoRoute(
                  path: 'stats',
                  builder: (_, _) => const StatsScreen(),
                  routes: [
                    GoRoute(
                      path: 'origins',
                      builder: (_, _) => const StatsOriginsScreen(),
                    ),
                    GoRoute(
                      path: 'roasters',
                      builder: (_, _) => const StatsRoastersScreen(),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    // Opened from You, over the bottom bar.
    GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
    GoRoute(path: '/settings/account', builder: (_, _) => const AccountScreen()),
    GoRoute(
      path: '/coffee/:id',
      builder: (_, state) =>
          CoffeeDetailScreen(
        coffeeId: int.parse(state.pathParameters['id']!),
        openPurchase: state.uri.queryParameters['purchase'] == '1',
        justCreated: state.uri.queryParameters['created'] == '1',
      ),
    ),
    GoRoute(
      path: '/catalog/:id',
      builder: (_, state) => CatalogCoffeeScreen(catalogId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/wishlist/coffee/:id',
      builder: (_, state) =>
          WishlistCoffeeScreen(coffeeId: int.parse(state.pathParameters['id']!)),
    ),
    GoRoute(
      path: '/wishlist/catalog/:id',
      builder: (_, state) =>
          CatalogCoffeeScreen(catalogId: state.pathParameters['id']!, fromWishlist: true),
    ),
    GoRoute(
      path: '/coffee/:id/edit',
      builder: (_, state) =>
          CoffeeEditScreen(coffeeId: int.parse(state.pathParameters['id']!)),
    ),
    GoRoute(
      path: '/add',
      builder: (_, state) =>
          CoffeeEditScreen(prefill: state.extra as Coffee?),
    ),
    GoRoute(path: '/scan', builder: (_, _) => const ScannerScreen()),
    GoRoute(
      path: '/compare',
      builder: (_, state) => CompareScreen(
        a: int.parse(state.uri.queryParameters['a']!),
        b: int.parse(state.uri.queryParameters['b']!),
      ),
    ),
    GoRoute(
      path: '/recipe/:id',
      builder: (_, state) => RecipeScreen(recipeId: int.parse(state.pathParameters['id']!)),
    ),
    GoRoute(path: '/equipment', builder: (_, _) => const EquipmentListScreen()),
    GoRoute(
      path: '/equipment/new',
      builder: (_, state) => EquipmentEditScreen(newType: state.extra as EquipmentType?),
    ),
    GoRoute(
      path: '/equipment/:id',
      builder: (_, state) =>
          EquipmentEditScreen(equipmentId: int.parse(state.pathParameters['id']!)),
    ),
    GoRoute(
      path: '/lookup',
      builder: (_, state) =>
          LookupScreen(initialQuery: state.uri.queryParameters['q']),
    ),
  ],
);

class _HomeShell extends ConsumerWidget {
  const _HomeShell({required this.shell});
  final StatefulNavigationShell shell;

  void _select(WidgetRef ref, int i) {
    if (i == shell.currentIndex) {
      // The tab on screen: back to its root, and its list back to the top.
      ref.read(tabReselectProvider.notifier).reselect(AppTab.values[i]);
    }
    shell.goBranch(i, initialLocation: i == shell.currentIndex);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopScope(
      // Back from another tab goes to Coffees; from Coffees it leaves the app.
      canPop: shell.currentIndex == AppTab.coffees.index,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) shell.goBranch(AppTab.coffees.index);
      },
      child: Scaffold(
        body: shell,
        bottomNavigationBar: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: (i) => _select(ref, i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.coffee_outlined),
              selectedIcon: Icon(Icons.coffee),
              // Not "Library": that is the view of every coffee inside it.
              label: 'Coffees',
            ),
            NavigationDestination(
              icon: Icon(Icons.explore_outlined),
              selectedIcon: Icon(Icons.explore),
              label: 'Discover',
            ),
            NavigationDestination(
              // The same bookmark that puts a coffee on it.
              icon: Icon(Icons.bookmark_border),
              selectedIcon: Icon(Icons.bookmark),
              label: 'Wishlist',
            ),
            NavigationDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book),
              label: 'Recipes',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'You',
            ),
          ],
        ),
      ),
    );
  }
}
