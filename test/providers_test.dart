import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/app_tabs.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/domain/account.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/equipment.dart';
import 'package:remembrew/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

Future<ProviderContainer> _container(Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final repo = await openTestRepo();
  final c = ProviderContainer(overrides: [
    sharedPrefsProvider.overrideWithValue(p),
    repositoryProvider.overrideWithValue(repo),
  ]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('recent searches', () {
    test('newest first, without duplicates, capped and saved', () async {
      final c = await _container({});
      final n = c.read(recentSearchesProvider.notifier);
      for (var i = 0; i < RecentSearchesNotifier.max + 2; i++) {
        await n.add('q$i');
      }
      await n.add('  ');
      await n.add('Q3');
      final list = c.read(recentSearchesProvider);
      expect(list.first, 'Q3');
      expect(list, hasLength(RecentSearchesNotifier.max));
      expect(list.where((s) => s.toLowerCase() == 'q3'), hasLength(1));

      await n.remove('Q3');
      expect(c.read(recentSearchesProvider), isNot(contains('Q3')));
      final prefs = c.read(sharedPrefsProvider);
      expect(prefs.getStringList(RecentSearchesNotifier.key), c.read(recentSearchesProvider));

      await n.clear();
      expect(c.read(recentSearchesProvider), isEmpty);
      expect(prefs.getStringList(RecentSearchesNotifier.key), isNull);
    });
  });

  group('settings', () {
    test('defaults without saved preferences', () async {
      final c = await _container({});
      final s = c.read(settingsProvider);
      expect(s.themeMode, ThemeMode.system);
      expect(s.currency, 'EUR');
      expect(s.freshness, isFalse);
      expect(s.freshnessNotifications, isFalse);
    });

    test('reads saved preferences; unknown theme falls back to system', () async {
      var c = await _container({
        'themeMode': 'dark',
        'currency': 'JPY',
        'freshnessNotifications': true,
      });
      expect(c.read(settingsProvider).themeMode, ThemeMode.dark);
      expect(c.read(settingsProvider).currency, 'JPY');
      expect(c.read(settingsProvider).freshnessNotifications, isTrue);

      c = await _container({'themeMode': 'sepia'});
      expect(c.read(settingsProvider).themeMode, ThemeMode.system);
    });

    test('changes are saved and published', () async {
      final c = await _container({});
      final n = c.read(settingsProvider.notifier);
      await n.setThemeMode(ThemeMode.light);
      await n.setCurrency('USD');
      await n.setFreshnessNotifications(true);
      final prefs = c.read(sharedPrefsProvider);
      expect(prefs.getString('themeMode'), 'light');
      expect(prefs.getString('currency'), 'USD');
      expect(prefs.getBool('freshnessNotifications'), isTrue);
      // The currency goes to the cloud.
      final noted = await c.read(repositoryProvider).db.query('sync_outbox');
      expect(noted.map((r) => r['kind']), ['settings']);
      final s = c.read(settingsProvider);
      expect([s.themeMode, s.currency, s.freshnessNotifications],
          [ThemeMode.light, 'USD', true]);
    });

    test('turning freshness off also turns its reminders off', () async {
      final c = await _container({'freshness': true, 'freshnessNotifications': true});
      final n = c.read(settingsProvider.notifier);
      await n.setFreshness(false);
      expect(c.read(settingsProvider).freshnessNotifications, isFalse);
      expect(c.read(sharedPrefsProvider).getBool('freshnessNotifications'), isFalse);

      await n.setFreshnessNotifications(true);
      await n.setFreshness(true);
      // Turning it on keeps the reminders choice.
      expect(c.read(settingsProvider).freshnessNotifications, isTrue);
    });

    test('copyWith keeps what is not given', () {
      const s = AppSettings(themeMode: ThemeMode.dark, currency: 'GBP');
      final t = s.copyWith(freshness: true);
      expect([t.themeMode, t.currency, t.freshness], [ThemeMode.dark, 'GBP', true]);
    });
  });

  group('library filter', () {
    test('starts on "At home"', () async {
      final c = await _container({});
      expect(c.read(filterProvider).shelf, ShelfView.atHome);
    });

    test('query, sort and clear', () async {
      final c = await _container({});
      final n = c.read(filterProvider.notifier);
      n.setQuery('kenya');
      n.setSort(SortOption.rating, reversed: true);
      n.update(c.read(filterProvider).copyWith(decaf: true, roasters: {'Nomad'}));
      expect(c.read(filterProvider).activeCount, 2);

      n.clear();
      final f = c.read(filterProvider);
      expect(f.activeCount, 0);
      expect(f.query, 'kenya');
      expect(f.sort, SortOption.rating);
      expect(f.sortReversed, isTrue);
      expect(f.shelf, ShelfView.atHome);

      // A new sort resets the direction unless asked.
      n.setSort(SortOption.name);
      expect(c.read(filterProvider).sortReversed, isFalse);
    });

    test('equipment, roasters and countries that are gone leave the filter', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = await openTestRepo(separate: true);
      final c = ProviderContainer(overrides: [
        sharedPrefsProvider.overrideWithValue(await SharedPreferences.getInstance()),
        repositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(c.dispose);
      c.listen(dataRevisionProvider, (_, _) {});
      final kenya = Coffee(name: 'Kenya Nyeri', roaster: 'Nomad',
          origins: [Origin(countryCode: 'KE')]);
      await repo.saveCoffee(kenya);
      await repo.saveCoffee(Coffee(name: 'Brazil', roaster: 'Right Side',
          origins: [Origin(countryCode: 'BR')]));
      final v60 = await repo.saveEquipment(
          Equipment.fromTemplate(EquipmentType.pourOver, name: 'V60'));
      final moka = await repo.saveEquipment(
          Equipment.fromTemplate(EquipmentType.moka, name: 'Moka'));

      final n = c.read(filterProvider.notifier);
      n.update(c.read(filterProvider).copyWith(
          equipmentIds: {v60, moka}, roasters: {'Nomad', 'Right Side'}, countries: {'KE', 'BR'}));
      // Lets the lists reload after a write, and the filter hear of it.
      Future<void> settle() async {
        await Future<void>.delayed(Duration.zero);
        await c.read(equipmentListProvider.future);
        await c.read(roastersProvider.future);
        await c.read(usedCountriesProvider.future);
        await Future<void>.delayed(Duration.zero);
      }

      await settle();
      // Everything still exists: nothing changes.
      expect(c.read(filterProvider).equipmentIds, {v60, moka});
      expect(c.read(filterProvider).roasters, {'Nomad', 'Right Side'});
      expect(c.read(filterProvider).countries, {'KE', 'BR'});

      await repo.deleteEquipment(moka);
      await settle();
      expect(c.read(filterProvider).equipmentIds, {v60});

      // Renaming the roaster and moving the origin: the old ones go.
      await repo.saveCoffee(kenya
        ..roaster = 'Nomad Coffee'
        ..origins = [Origin(countryCode: 'ET')]);
      await settle();
      final f = c.read(filterProvider);
      expect(f.roasters, {'Right Side'});
      expect(f.countries, {'BR'});
      expect(f.activeCount, 3);
    });
  });

  group('data providers', () {
    test('the coffee list follows the filter and refreshes after writes', () async {
      final c = await _container({});
      final sub = c.listen(coffeeListProvider, (_, _) {});
      addTearDown(sub.close);
      // Let the change stream subscribe before the first write.
      c.listen(dataRevisionProvider, (_, _) {});
      expect((await c.read(coffeeListProvider.future)).items, isEmpty);

      final repo = c.read(repositoryProvider);
      final id = await repo.saveCoffee(Coffee(name: 'Fresh'));
      await Future<void>.delayed(Duration.zero);
      // No bag yet: in the library, not at home.
      expect((await c.read(coffeeListProvider.future)).items, isEmpty);
      await repo.savePurchase(Purchase(coffeeId: id));
      await Future<void>.delayed(Duration.zero);
      expect((await c.read(coffeeListProvider.future)).items.single.coffee.name, 'Fresh');

      c.read(filterProvider.notifier).setQuery('nothing like it');
      expect((await c.read(coffeeListProvider.future)).items, isEmpty);
    });

    test('stats use the chosen currency', () async {
      final c = await _container({'currency': 'USD'});
      final repo = c.read(repositoryProvider);
      final id = await repo.saveCoffee(Coffee(name: 'X'));
      await repo.savePurchase(Purchase(coffeeId: id, price: 10, currency: 'EUR'));
      await repo.savePurchase(Purchase(coffeeId: id, price: 7, currency: 'USD'));
      expect((await c.read(statsProvider.future)).totalSpent, 7);
    });

    test('the Wishlist and the bookmark state refresh after writes', () async {
      final c = await _container({});
      final repo = c.read(repositoryProvider);
      final id = await repo.saveCoffee(Coffee(name: 'Later'));
      final sub = c.listen(wishlistProvider, (_, _) {});
      final sub2 = c.listen(isWishlistedProvider(id), (_, _) {});
      addTearDown(sub.close);
      addTearDown(sub2.close);
      c.listen(dataRevisionProvider, (_, _) {});
      expect((await c.read(wishlistProvider.future)).items, isEmpty);
      expect(await c.read(isWishlistedProvider(id).future), isFalse);

      await repo.addToWishlist(id);
      await Future<void>.delayed(Duration.zero);
      expect((await c.read(wishlistProvider.future)).items.single.coffee.name, 'Later');
      expect(await c.read(isWishlistedProvider(id).future), isTrue);
    });

    test('the Wishlist order is temporary and reloads the list', () async {
      final c = await _container({});
      final repo = c.read(repositoryProvider);
      final b = await repo.saveCoffee(Coffee(name: 'B coffee'));
      final a = await repo.saveCoffee(Coffee(name: 'A coffee'));
      await repo.addToWishlist(a, addedAt: DateTime(2026, 1));
      await repo.addToWishlist(b, addedAt: DateTime(2026, 2));
      final sub = c.listen(wishlistProvider, (_, _) {});
      addTearDown(sub.close);

      expect(c.read(wishlistSortProvider), WishlistSort.added);
      var list = await c.read(wishlistProvider.future);
      expect(list.sort, WishlistSort.added);
      expect([for (final i in list.items) i.coffee.name], ['B coffee', 'A coffee']);

      c.read(wishlistSortProvider.notifier).set(WishlistSort.name);
      list = await c.read(wishlistProvider.future);
      expect(list.sort, WishlistSort.name);
      expect([for (final i in list.items) i.coffee.name], ['A coffee', 'B coffee']);

      // Nothing is saved: a new start is back to "Date added".
      final prefs = c.read(sharedPrefsProvider);
      final again = ProviderContainer(overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        repositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(again.dispose);
      expect(again.read(wishlistSortProvider), WishlistSort.added);
    });

    test('every tap on the tab on screen is a new reselect, even the same tab', () async {
      final c = await _container({});
      final seen = <TabReselect?>[];
      final sub = c.listen(tabReselectProvider, (_, next) => seen.add(next));
      addTearDown(sub.close);
      expect(c.read(tabReselectProvider), isNull);
      final n = c.read(tabReselectProvider.notifier);
      n.reselect(AppTab.wishlist);
      n.reselect(AppTab.wishlist);
      n.reselect(AppTab.you);
      expect(seen, [
        (tab: AppTab.wishlist, count: 1),
        (tab: AppTab.wishlist, count: 2),
        (tab: AppTab.you, count: 3),
      ]);
    });

    test('the account is local until accounts exist', () async {
      final c = await _container({});
      expect(c.read(accountProvider), isA<LocalAccount>());
    });

    test('recipe detail is null for a missing recipe', () async {
      final c = await _container({});
      expect(await c.read(recipeDetailProvider(42).future), isNull);
    });
  });
}
