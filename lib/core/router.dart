import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../data/remote/lookup_result.dart';
import '../features/compare/compare_screen.dart';
import '../features/detail/coffee_detail_screen.dart';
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
import '../features/stats/stats_screen.dart';
import '../features/wishlist/wishlist_coffee_screen.dart';

final appRouter = GoRouter(
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => _HomeShell(shell: shell),
      branches: [
        StatefulShellBranch(routes: [
          GoRoute(path: '/', builder: (_, _) => const LibraryScreen()),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(path: '/recipes', builder: (_, _) => const RecipesScreen()),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(path: '/stats', builder: (_, _) => const StatsScreen()),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
        ]),
      ],
    ),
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
      path: '/wishlist/coffee/:id',
      builder: (_, state) =>
          WishlistCoffeeScreen(coffeeId: int.parse(state.pathParameters['id']!)),
    ),
    GoRoute(
      path: '/coffee/:id/edit',
      builder: (_, state) =>
          CoffeeEditScreen(coffeeId: int.parse(state.pathParameters['id']!)),
    ),
    GoRoute(
      path: '/add',
      builder: (_, state) =>
          CoffeeEditScreen(prefill: state.extra as LookupResult?),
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

class _HomeShell extends StatelessWidget {
  const _HomeShell({required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) =>
            shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.coffee_outlined),
            selectedIcon: Icon(Icons.coffee),
            // Not "Library": that is the view of every coffee inside it.
            label: 'Coffees',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: 'Recipes',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'Stats',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
