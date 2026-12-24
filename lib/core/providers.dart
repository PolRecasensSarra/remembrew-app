import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/sync/library_sync.dart';
import '../data/api/account_api.dart';
import '../data/api/barcode_api.dart';
import '../data/api/content_client.dart';
import '../data/api/report_api.dart';
import '../data/auth/auth_service.dart';
import '../data/backup_service.dart';
import '../data/catalog/catalog_photos.dart';
import '../data/catalog/catalog_sync.dart';
import '../data/catalog/library_reconciler.dart';
import '../data/catalog/upload_queue.dart';
import '../data/coffee_catalog.dart';
import '../data/coffee_repository.dart';
import '../data/freshness_notifications.dart';
import '../data/recently_viewed.dart';
import '../data/db/catalog_database.dart';
import '../domain/account.dart';
import '../domain/catalog_coffee.dart';
import '../domain/coffee_filter.dart';
import '../domain/duplicate_keys.dart';
import '../domain/enums.dart';
import '../domain/for_you.dart';
import '../domain/equipment.dart';
import '../domain/models.dart';
import '../domain/stats.dart';
import '../domain/wrapped.dart';
import '../l10n/l10n.dart';
import 'session.dart';

/// Overridden in main() once the database is open.
final repositoryProvider = Provider<CoffeeRepository>(
  (ref) => throw UnimplementedError('repositoryProvider not overridden'),
);

/// Overridden in main() with the loaded SharedPreferences.
final sharedPrefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('sharedPrefsProvider not overridden'),
);

/// Opens a web page in the phone's browser; false when it could not.
final openLinkProvider = Provider<Future<bool> Function(Uri)>(
  (ref) => (link) => launchUrl(link, mode: LaunchMode.externalApplication),
);

/// The version of the app.
final appInfoProvider = FutureProvider<PackageInfo>((_) => PackageInfo.fromPlatform());

/// Increases on every write, so read providers refresh automatically.
final dataRevisionProvider = StreamProvider<int>(
  (ref) => ref.watch(repositoryProvider).changes,
);

// ----------------------------------------------------------------- settings

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.language = AppLanguage.system,
    this.currency = 'EUR',
    this.freshness = false,
    this.freshnessNotifications = false,
    this.reminderAsked = false,
  });

  final ThemeMode themeMode;
  final AppLanguage language;
  final String currency;

  /// Freshness is always shown when a bag has a roast date. Kept for
  /// compatibility with saved preferences; not used any more.
  final bool freshness;

  /// Optional Android reminders about freshness.
  final bool freshnessNotifications;

  /// The reminders were already offered after saving a bag: never again.
  final bool reminderAsked;

  AppSettings copyWith({
    ThemeMode? themeMode,
    AppLanguage? language,
    String? currency,
    bool? freshness,
    bool? freshnessNotifications,
    bool? reminderAsked,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        language: language ?? this.language,
        currency: currency ?? this.currency,
        freshness: freshness ?? this.freshness,
        freshnessNotifications: freshnessNotifications ?? this.freshnessNotifications,
        reminderAsked: reminderAsked ?? this.reminderAsked,
      );
}

class SettingsNotifier extends Notifier<AppSettings> {
  static const _theme = 'themeMode';
  static const _currency = 'currency';
  static const freshnessKey = 'freshness';
  static const freshnessNotificationsKey = 'freshnessNotifications';
  static const _reminderAsked = 'reminderAsked';

  /// Grinder range of the v1 Magnifica-only settings; only read once when
  /// the database is migrated to equipment.
  static const legacyGrindMaxKey = 'grindMax';

  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  /// Each account has its own copy of the settings about its library; the
  /// theme and the language belong to the phone.
  String _key = '';

  @override
  AppSettings build() {
    _key = ref.watch(accountProvider.select(accountSettingsPrefix));
    final p = ref.watch(sharedPrefsProvider);
    // Settings that arrive from the cloud are read again.
    final arrived =
        ref.watch(librarySyncProvider)?.settingsApplied.listen((_) => ref.invalidateSelf());
    ref.onDispose(() => arrived?.cancel());
    return AppSettings(
      themeMode: ThemeMode.values.firstWhere(
        (m) => m.name == p.getString(_theme),
        orElse: () => ThemeMode.system,
      ),
      language: AppLanguage.read(p),
      currency: p.getString('$_key$_currency') ?? 'EUR',
      freshness: p.getBool('$_key$freshnessKey') ?? false,
      freshnessNotifications: p.getBool('$_key$freshnessNotificationsKey') ?? false,
      reminderAsked: p.getBool('$_key$_reminderAsked') ?? false,
    );
  }

  Future<void> setFreshness(bool v) async {
    await _prefs.setBool('$_key$freshnessKey', v);
    if (!v) await _prefs.setBool('$_key$freshnessNotificationsKey', false);
    state = state.copyWith(freshness: v, freshnessNotifications: v ? null : false);
    await ref.read(repositoryProvider).noteSettingsChange();
  }

  Future<void> setFreshnessNotifications(bool v) async {
    await _prefs.setBool('$_key$freshnessNotificationsKey', v);
    state = state.copyWith(freshnessNotifications: v);
  }

  /// There is no way back: it travels with the account so that it is not asked
  /// again on another phone.
  Future<void> markReminderAsked() async {
    await _prefs.setBool('$_key$_reminderAsked', true);
    state = state.copyWith(reminderAsked: true);
    await ref.read(repositoryProvider).noteSettingsChange();
  }

  Future<void> setThemeMode(ThemeMode m) async {
    await _prefs.setString(_theme, m.name);
    state = state.copyWith(themeMode: m);
  }

  Future<void> setLanguage(AppLanguage l) async {
    await _prefs.setString(AppLanguage.prefsKey, l.name);
    state = state.copyWith(language: l);
  }

  Future<void> setCurrency(String v) async {
    await _prefs.setString('$_key$_currency', v);
    state = state.copyWith(currency: v);
    await ref.read(repositoryProvider).noteSettingsChange();
  }
}

final settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

/// Whether this phone can show the freshness reminders, and what asks for its
/// permission. Tests override it.
final reminderPermissionProvider = Provider<({bool supported, Future<bool> Function() request})>(
  (ref) => (
    supported: FreshnessNotifications.supported,
    request: FreshnessNotifications.requestPermission,
  ),
);

// ------------------------------------------------------------------ account

/// Who the library belongs to: [LocalAccount] in builds without a backend,
/// else the signed-in account (overridden by the session).
final accountProvider = Provider<Account>((ref) => const LocalAccount());

/// The prefix of the settings keys of [account].
String accountSettingsPrefix(Account account) => switch (account) {
      LocalAccount() => '',
      SignedInAccount(:final uid) => '$uid.',
    };

// The next four only exist while signed in; the session overrides them.

final sessionProvider = Provider<SessionController>(
  (ref) => throw UnimplementedError('sessionProvider not overridden'),
);

final authServiceProvider = Provider<AuthService>(
  (ref) => throw UnimplementedError('authServiceProvider not overridden'),
);

final accountApiProvider = Provider<AccountApi>(
  (ref) => throw UnimplementedError('accountApiProvider not overridden'),
);

final reportApiProvider = Provider<ReportApi>(
  (ref) => throw UnimplementedError('reportApiProvider not overridden'),
);

// -------------------------------------------------------------- remote APIs

final backupServiceProvider =
    Provider((ref) => BackupService(ref.watch(repositoryProvider)));

// ------------------------------------------------------------------ catalog

/// Asks the Coffee DB about a barcode (overridden by the session); null without
/// a backend.
final barcodeApiProvider = Provider<BarcodeApi?>((ref) => null);

/// The copy of the Coffee DB catalog and what keeps it up to date, shared by
/// every account (overridden by the session). Null in builds without a
/// backend, which have no catalog.
final catalogSyncProvider = Provider<CatalogSync?>((ref) => null);

/// The catalog to read from; null without a backend.
final catalogDatabaseProvider =
    Provider<CatalogDatabase?>((ref) => ref.watch(catalogSyncProvider)?.database);

/// Downloads catalog photos; null without a backend.
final contentClientProvider =
    Provider<ContentClient?>((ref) => ref.watch(catalogSyncProvider)?.content);

/// The catalog photos kept on the phone (overridden by the session); null
/// without a backend.
final catalogPhotosProvider = Provider<CatalogPhotos?>((ref) => null);

/// Where the copy stands. Its `revision` grows when the content changes.
class CatalogStateNotifier extends Notifier<CatalogSyncState> {
  @override
  CatalogSyncState build() {
    final sync = ref.watch(catalogSyncProvider);
    if (sync == null) return const CatalogSyncState();
    void follow() => state = sync.state;
    sync.addListener(follow);
    ref.onDispose(() => sync.removeListener(follow));
    return sync.state;
  }
}

final catalogStateProvider =
    NotifierProvider<CatalogStateNotifier, CatalogSyncState>(CatalogStateNotifier.new);

/// The library coffees open in the edit form.
final editingCoffeesProvider = Provider<EditingCoffees>((ref) => EditingCoffees());

/// Sends the coffees waiting for the Coffee DB (overridden by the session);
/// null without a backend.
final uploadQueueProvider = Provider<UploadQueue?>((ref) => null);

/// Keeps the library and its copy in the cloud the same (overridden by the
/// session); null without a backend.
final librarySyncProvider = Provider<LibrarySync?>((ref) => null);

/// Keeps the account's library up to date with the catalog while it is
/// watched; null without a backend.
final libraryReconcilerProvider = Provider<LibraryReconciler?>((ref) {
  final sync = ref.watch(catalogSyncProvider);
  if (sync == null) return null;
  final prefix = ref.watch(accountProvider.select(accountSettingsPrefix));
  final reconciler = LibraryReconciler(
    repository: ref.watch(repositoryProvider),
    catalog: sync.database,
    prefs: ref.watch(sharedPrefsProvider),
    linkedKey: '$prefix${LibraryReconciler.linkedSetting}',
    editing: ref.watch(editingCoffeesProvider),
  )..follow(sync);
  ref.onDispose(reconciler.dispose);
  return reconciler;
});

/// A coffee of the catalog, following merges; null when it is not there.
final catalogCoffeeProvider = FutureProvider.autoDispose.family<CatalogEntry?, String>((
  ref,
  id,
) async {
  final database = ref.watch(catalogDatabaseProvider);
  ref.watch(catalogStateProvider.select((s) => s.revision));
  if (database == null) return null;
  final entry = await database.coffee(id);
  if (entry != null) return entry;
  final into = await database.mergedInto(id);
  return into == null ? null : database.coffee(into);
});

/// Whether a coffee was deleted from the Coffee DB: there is a copy, and it
/// has neither the coffee nor one it was merged into.
final catalogGoneProvider = FutureProvider.autoDispose.family<bool, String>((ref, id) async {
  final database = ref.watch(catalogDatabaseProvider);
  if (database == null) return false;
  if (await ref.watch(catalogCoffeeProvider(id).future) != null) return false;
  // An empty copy says nothing.
  return await database.coffeeCount() > 0;
});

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

/// Whether a Coffee DB coffee is on the wishlist.
final isCatalogWishlistedProvider = FutureProvider.autoDispose.family<bool, String>((ref, id) {
  ref.watch(dataRevisionProvider);
  return ref.watch(repositoryProvider).isCatalogWishlisted(id);
});

/// The Wishlist's own copy of a Coffee DB coffee, as it was when its sheet was
/// opened: it stays there if the bookmark is taken off.
final wishlistEntryProvider = FutureProvider.autoDispose.family<CatalogEntry?, String>(
  (ref, id) => ref.watch(repositoryProvider).wishlistEntry(id),
);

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

/// What the form suggests for the roaster: those of the library and those of
/// the Coffee DB, one per roaster (the catalog's way of writing it).
final roasterSuggestionsProvider = FutureProvider.autoDispose<List<String>>((ref) async {
  final mine = await ref.watch(roastersProvider.future);
  final catalog = ref.watch(catalogDatabaseProvider);
  ref.watch(catalogStateProvider.select((s) => s.revision));
  final names = <String, String>{};
  for (final name in [
    if (catalog != null)
      for (final r in await catalog.roasters()) r.name,
    ...mine,
  ]) {
    final key = roasterNameKey(name);
    names.putIfAbsent(key.isEmpty ? name : key, () => name);
  }
  return names.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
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

  String _key = key;

  @override
  List<String> build() {
    _key = '${ref.watch(accountProvider.select(accountSettingsPrefix))}$key';
    return ref.watch(sharedPrefsProvider).getStringList(_key) ?? const [];
  }

  Future<void> add(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    final next = [
      q,
      ...state.where((s) => s.toLowerCase() != q.toLowerCase()),
    ].take(max).toList();
    state = next;
    await _prefs.setStringList(_key, next);
  }

  Future<void> remove(String query) async {
    final next = state.where((s) => s != query).toList();
    state = next;
    await _prefs.setStringList(_key, next);
  }

  Future<void> clear() async {
    state = const [];
    await _prefs.remove(_key);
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

/// The period of the Stats screen and its two "See all". Not saved: it starts
/// on 12 months every time the app opens.
class StatsPeriodNotifier extends Notifier<StatsPeriod> {
  @override
  StatsPeriod build() => StatsPeriod.year;

  void set(StatsPeriod p) => state = p;
}

final statsPeriodProvider = NotifierProvider<StatsPeriodNotifier, StatsPeriod>(
  StatsPeriodNotifier.new,
);

final statsSummaryProvider = FutureProvider<StatsSummary>((ref) async {
  ref.watch(dataRevisionProvider);
  final period = ref.watch(statsPeriodProvider);
  final currency = ref.watch(settingsProvider.select((s) => s.currency));
  final data = await ref.watch(repositoryProvider).statsData();
  return computeStats(data, period, currency: currency, now: DateTime.now());
});

/// What the You tab shows: every number since the first coffee, and the photos
/// next to them. It does not follow the period chosen on Stats.
final youStatsProvider =
    FutureProvider<({StatsSummary stats, List<Coffee> covers})>((ref) async {
  ref.watch(dataRevisionProvider);
  final currency = ref.watch(settingsProvider.select((s) => s.currency));
  final data = await ref.watch(repositoryProvider).statsData();
  final stats = computeStats(data, StatsPeriod.all, currency: currency, now: DateTime.now());
  return (stats: stats, covers: youCovers(stats, data.coffees));
});

const _fakeToday = String.fromEnvironment('WRAPPED_TODAY');

/// The clock of Wrapped. A build can pretend to be on another day:
/// --dart-define=WRAPPED_TODAY=2027-01-31
final wrappedClockProvider = Provider<DateTime Function()>(
  (_) => _fakeToday.isEmpty ? DateTime.now : () => DateTime.parse(_fakeToday),
);

/// The year in coffee, or null when there is none to show today.
final wrappedProvider = FutureProvider<WrappedData?>((ref) async {
  ref.watch(dataRevisionProvider);
  final today = ref.watch(wrappedClockProvider)();
  if (wrappedYear(today) == null) return null;
  return computeWrapped(await ref.watch(repositoryProvider).statsData(), today: today);
});

// ----------------------------------------------------------------- discover

/// The brew methods of Discover, in order ("omni" is in all of them).
const discoverMethods = [
  BrewTarget.espresso,
  BrewTarget.filter,
  BrewTarget.milk,
  BrewTarget.moka,
  BrewTarget.frenchPress,
  BrewTarget.aeroPress,
  BrewTarget.coldBrew,
];

/// Every block of the Discover page. The lists come already cut to what the
/// page shows.
typedef DiscoverHome = ({
  List<CatalogEntry> forYou,
  List<CatalogEntry> recent,
  List<CatalogEntry> popular,
  List<CatalogEntry> newest,
  List<DiscoverRoaster> roasters,
  List<(String, int)> origins,
  List<BrewTarget> methods,
});

const _emptyDiscover = (
  forYou: <CatalogEntry>[],
  recent: <CatalogEntry>[],
  popular: <CatalogEntry>[],
  newest: <CatalogEntry>[],
  roasters: <DiscoverRoaster>[],
  origins: <(String, int)>[],
  methods: <BrewTarget>[],
);

final discoverHomeProvider = FutureProvider.autoDispose<DiscoverHome>((ref) async {
  final database = ref.watch(catalogDatabaseProvider);
  ref.watch(catalogStateProvider.select((s) => s.revision));
  ref.watch(dataRevisionProvider);
  final viewed = ref.watch(recentlyViewedProvider);
  if (database == null) return _emptyDiscover;
  final repo = ref.watch(repositoryProvider);
  final library = [
    for (final item in await repo.search(const CoffeeFilter(shelf: ShelfView.library))) item.coffee,
  ];
  final owned = await repo.libraryCatalogIds();
  final candidates = [
    for (final e in await database.browsable())
      if (!owned.contains(e.id)) e,
  ];
  final found = await database.coffees(viewed);
  final origins = <(String, int)>[];
  for (final (code, _) in (await database.countries()).take(10)) {
    // The number that shows once the card is touched.
    final n = await database.search('', filter: CoffeeFilter(countries: {code}), limit: 1);
    origins.add((code, n.verifiedCount > 0 ? n.verifiedCount : n.unverifiedCount));
  }
  final methods = <BrewTarget>[];
  for (final t in discoverMethods) {
    final found = await database.search('', filter: CoffeeFilter(bestFor: {t}), limit: 1);
    if (found.verifiedCount + found.unverifiedCount > 0) methods.add(t);
  }
  return (
    forYou: forYou(library: library, candidates: candidates, max: 10),
    recent: [for (final id in viewed) ?found[id]].take(10).toList(),
    popular: (await database.popular()).take(10).toList(),
    newest: await database.newest(10),
    roasters: (await database.discoverRoasters()).take(12).toList(),
    origins: origins,
    methods: methods,
  );
});

/// The catalog entries in the library, and whether an unopened bag is at home.
final libraryCatalogBagsProvider = FutureProvider.autoDispose<Map<String, bool>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(repositoryProvider).libraryCatalogBags();
});

/// Every roaster, for "See all".
final allRoastersProvider = FutureProvider.autoDispose<List<DiscoverRoaster>>((ref) async {
  final database = ref.watch(catalogDatabaseProvider);
  ref.watch(catalogStateProvider.select((s) => s.revision));
  if (database == null) return const [];
  return [
    ...await database.discoverRoasters(),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
});

/// Every country with coffees and how many, for "See all".
final allOriginsProvider = FutureProvider.autoDispose<List<(String, int)>>((ref) async {
  final database = ref.watch(catalogDatabaseProvider);
  ref.watch(catalogStateProvider.select((s) => s.revision));
  return database == null ? const [] : database.countries();
});
