import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/backup_service.dart';
import '../data/coffee_catalog.dart';
import '../data/coffee_repository.dart';
import '../data/remote/open_food_facts_client.dart';
import '../domain/account.dart';
import '../domain/coffee_filter.dart';
import '../domain/enums.dart';
import '../domain/equipment.dart';
import '../domain/models.dart';

/// Overridden in main() once the database is open.
final repositoryProvider = Provider<CoffeeRepository>(
  (ref) => throw UnimplementedError('repositoryProvider not overridden'),
);

/// Overridden in main() with the loaded SharedPreferences.
final sharedPrefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('sharedPrefsProvider not overridden'),
);

/// Increases on every write, so read providers refresh automatically.
final dataRevisionProvider = StreamProvider<int>(
  (ref) => ref.watch(repositoryProvider).changes,
);

// ----------------------------------------------------------------- settings

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.currency = 'EUR',
    this.freshness = false,
    this.freshnessNotifications = false,
  });

  final ThemeMode themeMode;
  final String currency;

  /// Freshness is always shown when a bag has a roast date. Kept for
  /// compatibility with saved preferences; not used any more.
  final bool freshness;

  /// Optional Android reminders about freshness.
  final bool freshnessNotifications;

  AppSettings copyWith({
    ThemeMode? themeMode,
    String? currency,
    bool? freshness,
    bool? freshnessNotifications,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        currency: currency ?? this.currency,
        freshness: freshness ?? this.freshness,
        freshnessNotifications: freshnessNotifications ?? this.freshnessNotifications,
      );
}

class SettingsNotifier extends Notifier<AppSettings> {
  static const _theme = 'themeMode';
  static const _currency = 'currency';
  static const freshnessKey = 'freshness';
  static const freshnessNotificationsKey = 'freshnessNotifications';

  /// Grinder range of the v1 Magnifica-only settings; only read once when
  /// the database is migrated to equipment.
  static const legacyGrindMaxKey = 'grindMax';

  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  @override
  AppSettings build() {
    final p = ref.watch(sharedPrefsProvider);
    return AppSettings(
      themeMode: ThemeMode.values.firstWhere(
        (m) => m.name == p.getString(_theme),
        orElse: () => ThemeMode.system,
      ),
      currency: p.getString(_currency) ?? 'EUR',
      freshness: p.getBool(freshnessKey) ?? false,
      freshnessNotifications: p.getBool(freshnessNotificationsKey) ?? false,
    );
  }

  Future<void> setFreshness(bool v) async {
    await _prefs.setBool(freshnessKey, v);
    if (!v) await _prefs.setBool(freshnessNotificationsKey, false);
    state = state.copyWith(freshness: v, freshnessNotifications: v ? null : false);
  }

  Future<void> setFreshnessNotifications(bool v) async {
    await _prefs.setBool(freshnessNotificationsKey, v);
    state = state.copyWith(freshnessNotifications: v);
  }

  Future<void> setThemeMode(ThemeMode m) async {
    await _prefs.setString(_theme, m.name);
    state = state.copyWith(themeMode: m);
  }

  Future<void> setCurrency(String v) async {
    await _prefs.setString(_currency, v);
    state = state.copyWith(currency: v);
  }
}

final settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

// ------------------------------------------------------------------ account

/// Who the library belongs to. Always [LocalAccount] until the Coffee DB
/// brings accounts.
final accountProvider = Provider<Account>((ref) => const LocalAccount());

// -------------------------------------------------------------- remote APIs

final openFoodFactsProvider = Provider((ref) => OpenFoodFactsClient());

final backupServiceProvider =
    Provider((ref) => BackupService(ref.watch(repositoryProvider)));

// ------------------------------------------------------------------ library

class FilterNotifier extends Notifier<CoffeeFilter> {
  @override
  CoffeeFilter build() {
    // A picked equipment, roaster or country can disappear (deleted, renamed,
    // a backup replaced the library). The filter sheet only shows the ones
    // that exist, so a gone one could never be unticked: drop it.
    ref.listen(equipmentListProvider, (_, next) {
      if (next case AsyncData(:final value)) {
        final ids = {for (final e in value) e.id!};
        _keep(state.equipmentIds, ids, (s) => state.copyWith(equipmentIds: s));
      }
    });
    ref.listen(roastersProvider, (_, next) {
      if (next case AsyncData(:final value)) {
        _keep(state.roasters, value.toSet(), (s) => state.copyWith(roasters: s));
      }
    });
    ref.listen(usedCountriesProvider, (_, next) {
      if (next case AsyncData(:final value)) {
        _keep(state.countries, value.toSet(), (s) => state.copyWith(countries: s));
      }
    });
    return const CoffeeFilter(shelf: ShelfView.atHome);
  }

  /// Leaves in [picked] only what is in [existing].
  void _keep<T>(Set<T> picked, Set<T> existing, CoffeeFilter Function(Set<T>) withSet) {
    if (picked.every(existing.contains)) return;
    state = withSet(picked.intersection(existing));
  }

  void update(CoffeeFilter f) => state = f;
  void setQuery(String q) => state = state.copyWith(query: q);
  void setSort(SortOption s, {bool reversed = false}) =>
      state = state.copyWith(sort: s, sortReversed: reversed);
  void clear() => state = state.clearFilters();
}

final filterProvider =
    NotifierProvider<FilterNotifier, CoffeeFilter>(FilterNotifier.new);

/// A list of coffees and the filter it was loaded with.
typedef ShelfList = ({CoffeeFilter filter, List<CoffeeListItem> items});

/// The coffees the library screen shows. It carries its filter because,
/// while the next list loads, the screen keeps showing the previous one and
/// must draw it as the shelf it came from, not the shelf just picked.
final coffeeListProvider = FutureProvider<ShelfList>((ref) async {
  ref.watch(dataRevisionProvider);
  final filter = ref.watch(filterProvider);
  return (filter: filter, items: await ref.watch(repositoryProvider).search(filter));
});

/// The Wishlist's order. Temporary, like the library's filters: it stays
/// while the app is open and starts again from "Date added".
class WishlistSortNotifier extends Notifier<WishlistSort> {
  @override
  WishlistSort build() => WishlistSort.added;

  void set(WishlistSort s) => state = s;
}

final wishlistSortProvider =
    NotifierProvider<WishlistSortNotifier, WishlistSort>(WishlistSortNotifier.new);

/// The coffees on the Wishlist, in its order. Carries the order it was loaded
/// with, like [coffeeListProvider] carries its filter.
final wishlistProvider =
    FutureProvider<({WishlistSort sort, List<CoffeeListItem> items})>((ref) async {
  ref.watch(dataRevisionProvider);
  final sort = ref.watch(wishlistSortProvider);
  return (sort: sort, items: await ref.watch(repositoryProvider).wishlist(sort: sort));
});

/// Whether a library coffee is on the wishlist.
final isWishlistedProvider = FutureProvider.family<bool, int>((ref, coffeeId) {
  ref.watch(dataRevisionProvider);
  return ref.watch(repositoryProvider).isWishlisted(coffeeId);
});

/// The coffee catalog the Wishlist reads from (the library for now).
final coffeeCatalogProvider =
    Provider<CoffeeCatalog>((ref) => LibraryCatalog(ref.watch(repositoryProvider)));

/// The catalog sheet of a coffee, with nothing personal.
final catalogEntryProvider = FutureProvider.family<Coffee?, int>((ref, id) {
  ref.watch(dataRevisionProvider);
  return ref.watch(coffeeCatalogProvider).entry(id);
});

final coffeeDetailProvider =
    FutureProvider.family<CoffeeDetail?, int>((ref, id) {
  ref.watch(dataRevisionProvider);
  return ref.watch(repositoryProvider).getDetail(id);
});

final roastersProvider = FutureProvider<List<String>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(repositoryProvider).roasters();
});

final usedCountriesProvider = FutureProvider<List<String>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(repositoryProvider).usedCountryCodes();
});

final tastingNotesProvider = FutureProvider<List<String>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(repositoryProvider).tastingNotes();
});

/// Library searches the user confirmed, newest first. Kept on the device.
class RecentSearchesNotifier extends Notifier<List<String>> {
  static const key = 'recentSearches';
  static const max = 8;

  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  @override
  List<String> build() => ref.watch(sharedPrefsProvider).getStringList(key) ?? const [];

  Future<void> add(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    final next = [
      q,
      ...state.where((s) => s.toLowerCase() != q.toLowerCase()),
    ].take(max).toList();
    state = next;
    await _prefs.setStringList(key, next);
  }

  Future<void> remove(String query) async {
    final next = state.where((s) => s != query).toList();
    state = next;
    await _prefs.setStringList(key, next);
  }

  Future<void> clear() async {
    state = const [];
    await _prefs.remove(key);
  }
}

final recentSearchesProvider =
    NotifierProvider<RecentSearchesNotifier, List<String>>(RecentSearchesNotifier.new);

final shopsProvider = FutureProvider<List<String>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(repositoryProvider).shops();
});

final equipmentListProvider = FutureProvider<List<Equipment>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(repositoryProvider).listEquipment();
});

/// A recipe with its full coffee detail (other recipes, purchases…).
final recipeDetailProvider =
    FutureProvider.family<(Recipe, CoffeeDetail)?, int>((ref, id) async {
  ref.watch(dataRevisionProvider);
  final repo = ref.watch(repositoryProvider);
  final recipe = await repo.getRecipe(id);
  if (recipe == null) return null;
  final detail = await repo.getDetail(recipe.coffeeId);
  return detail == null ? null : (recipe, detail);
});

final allRecipesProvider = FutureProvider<List<RecipeListItem>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(repositoryProvider).listAllRecipes();
});

final statsProvider = FutureProvider<LibraryStats>((ref) {
  ref.watch(dataRevisionProvider);
  final currency = ref.watch(settingsProvider.select((s) => s.currency));
  return ref.watch(repositoryProvider).stats(currency: currency);
});
