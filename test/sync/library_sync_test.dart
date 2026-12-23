import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/sync/library_items.dart';
import 'package:remembrew/data/sync/library_store.dart';
import 'package:remembrew/data/sync/library_sync.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/equipment.dart';
import 'package:remembrew/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../catalog/fake_content.dart';
import '../helpers.dart';
import 'fake_library_server.dart';

class FakeTimer implements Timer {
  FakeTimer(this.duration, this.callback);

  final Duration duration;
  final void Function() callback;
  bool cancelled = false;

  @override
  void cancel() => cancelled = true;

  @override
  bool get isActive => !cancelled;

  @override
  int get tick => 0;
}

/// One phone: its library and what syncs it.
class Phone {
  Phone(this.repo, this.settings, FakeLibraryServer server) {
    sync = LibrarySync(
      repository: repo,
      api: server.api(),
      settings: settings,
      onSessionExpired: () async => expired++,
      now: () => now,
      timer: (duration, callback) {
        final timer = FakeTimer(duration, callback);
        timers.add(timer);
        return timer;
      },
    );
    addTearDown(sync.dispose);
  }

  final CoffeeRepository repo;
  final SyncSettings settings;
  late final LibrarySync sync;
  final timers = <FakeTimer>[];
  int expired = 0;
  DateTime now = DateTime(2026, 12, 16);

  Iterable<FakeTimer> get waiting => timers.where((t) => t.isActive);

  Future<void> run([SyncTrigger trigger = SyncTrigger.opened]) =>
      sync.request(trigger);

  Future<List<Coffee>> coffees() => repo.coffeesWhere(repo.db, '1');

  Future<int> count(String table) async =>
      (await repo.db.rawQuery('SELECT COUNT(*) AS n FROM $table')).single['n']
          as int;

  Future<List<Map<String, Object?>>> rows(String table) => repo.db.query(table);
}

late FakeLibraryServer server;
late SharedPreferences prefs;

Future<Phone> phone(String name) async => Phone(
  await openTestRepo(separate: true),
  SyncSettings(prefs, '$name.'),
  server,
);

Future<Coffee> addCoffee(Phone p, String name) async {
  final coffee = Coffee(
    name: name,
    origins: [
      Origin(countryCode: 'KE', varieties: ['SL28']),
    ],
    packages: [CoffeePackage(weightG: 250, barcode: '123')],
    bestFor: {},
    rating: 4.5,
    flavorTags: ['Berry'],
    photoPath: '/only/on/this/phone.jpg',
  );
  await p.repo.saveCoffee(coffee);
  return coffee;
}

/// A coffee with a bag and a recipe.
Future<({Coffee coffee, Equipment equipment, Purchase bag, Recipe recipe})>
fill(Phone p) async {
  final coffee = await addCoffee(p, 'Kiamabara');
  final equipment = magnificaStartPreset();
  await p.repo.saveEquipment(equipment);
  final bag = Purchase(coffeeId: coffee.id!, price: 12.5, weightG: 250);
  await p.repo.savePurchase(bag);
  final recipe = Recipe(
    coffeeId: coffee.id!,
    equipmentId: equipment.id!,
    drink: 'Espresso',
    values: {'grind': 6},
  );
  await p.repo.saveRecipe(recipe);
  return (coffee: coffee, equipment: equipment, bag: bag, recipe: recipe);
}

CatalogEntry entry(String id) =>
    CatalogEntry(CatalogCoffee.fromJson(coffeeJson(id))!);

void main() {
  late Phone a;
  late Phone b;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    server = FakeLibraryServer();
    a = await phone('a');
    b = await phone('b');
  });

  test(
    'every column of the database travels or is left on the phone on purpose',
    () async {
      const left = {'id', 'uuid', 'photo_path', 'photo_local_id', 'coffee_id', 'equipment_id'};
      for (final shape in [...itemShapes.values, originShape, packageShape]) {
        final columns = (await a.repo.db.rawQuery(
          'PRAGMA table_info(${shape.table})',
        )).map((c) => c['name'] as String).toSet();
        expect(
          shape.columns.toSet(),
          columns.difference(left),
          reason: shape.table,
        );
      }
    },
  );

  test('what is added or changed on one phone appears on the other', () async {
    final l = await fill(a);
    await a.repo.addToWishlist(l.coffee.id!);
    await a.repo.addCatalogToWishlist(entry('cat-1'));
    await prefs.setString('a.currency', 'JPY');
    await a.repo.noteSettingsChange();
    await a.run();
    await b.run();

    final coffee = (await b.coffees()).single;
    expect(coffee.uuid, l.coffee.uuid);
    expect(
      [coffee.name, coffee.rating, coffee.flavorTags],
      [
        'Kiamabara',
        4.5,
        ['Berry'],
      ],
    );
    expect(coffee.origins.single.varieties, ['SL28']);
    expect(
      (coffee.packages.single.weightG, coffee.packages.single.barcode),
      (250, '123'),
    );
    expect(coffee.photoPath, isNull);
    final detail = (await b.repo.getDetail(coffee.id!))!;
    expect(detail.purchases.single.price, 12.5);
    expect(detail.recipes.single.values, {'grind': 6});
    expect(detail.equipment.values.single.uuid, l.equipment.uuid);
    expect(await b.count('wishlist'), 2);
    expect(prefs.getString('b.currency'), 'JPY');
    // What came from the cloud does not go back.
    expect(await b.count('sync_outbox'), 0);

    final requests = server.requests.length;
    await a.repo.setFavorite(l.coffee.id!, true);
    await a.run();
    await b.run();
    expect((await b.coffees()).single.isFavorite, isTrue);
    // The photo of the phone that had it stays.
    expect((await a.coffees()).single.photoPath, '/only/on/this/phone.jpg');
    expect(server.requests.length, requests + 2);
  });

  test('a deletion arrives, with the bags and recipes of the coffee', () async {
    final l = await fill(a);
    await a.run();
    await b.run();
    await a.repo.deleteCoffee(l.coffee.id!);
    await a.run();
    await b.run();
    expect(await b.count('coffees'), 0);
    expect(await b.count('purchases'), 0);
    expect(await b.count('recipes'), 0);
    expect(await b.count('equipment'), 1);
    expect(await b.count('sync_outbox'), 0);
    expect(await a.count('sync_outbox'), 0);
  });

  test(
    'without a network it waits longer each time, and goes when it is back',
    () async {
      server.fail = () => null;
      await addCoffee(a, 'Offline');
      await a.run();
      expect(await a.count('sync_outbox'), 1);
      Duration retry() =>
          a.waiting.lastWhere((t) => t.duration != LibrarySync.settle).duration;
      expect(retry(), const Duration(minutes: 1));
      for (final minutes in [2, 4, 8, 15, 15]) {
        await a.run(SyncTrigger.paused);
        expect(retry(), Duration(minutes: minutes));
      }
      server.fail = null;
      await a.run(SyncTrigger.network);
      expect(await a.count('sync_outbox'), 0);
      await b.run();
      expect((await b.coffees()).single.name, 'Offline');
    },
  );

  for (final (name, status, code) in [
    ('the lockdown', 503, 'lockdown'),
    ('the rate limit', 429, 'rateLimited'),
  ]) {
    test('$name pauses it and nothing is lost', () async {
      server.fail = () => http.Response(
        jsonEncode({
          'error': {'code': code},
        }),
        status,
      );
      await addCoffee(a, 'Waits');
      await a.run();
      expect(await a.count('sync_outbox'), 1);
      expect(
        a.waiting.where((t) => t.duration == LibrarySync.firstPause),
        hasLength(1),
      );
      // A change does not break the pause.
      a.waiting.firstWhere((t) => t.duration == LibrarySync.settle);
      server.fail = null;
      a.now = a.now.add(LibrarySync.firstPause);
      await a.run(SyncTrigger.resumed);
      expect(await a.count('sync_outbox'), 0);
    });
  }

  test("past the day's maximum it still downloads, and uploads later", () async {
    await addCoffee(b, 'From the other phone');
    await b.run();
    await addCoffee(a, 'Waits');
    server.limited = true;
    await a.run();
    expect(
      (await a.coffees()).map((c) => c.name),
      unorderedEquals(['From the other phone', 'Waits']),
    );
    expect(await a.count('sync_outbox'), 1);
    expect(
      a.waiting.where((t) => t.duration == LibrarySync.firstPause),
      hasLength(1),
    );

    server.limited = false;
    await a.run(SyncTrigger.resumed);
    expect(await a.count('sync_outbox'), 0);
    await b.run();
    expect(await b.count('coffees'), 2);
  });

  test("a full download past the day's maximum keeps what is unsent", () async {
    await addCoffee(b, 'Cloud');
    await b.run();
    await a.run();
    await addCoffee(a, 'Waits');
    server.now += FakeLibraryServer.tombstoneMs + 1000;
    server.limited = true;
    await a.run();
    expect(await a.count('coffees'), 2);
    expect(await a.count('sync_outbox'), 1);
  });

  test('a change goes 2 seconds after the last one', () async {
    await addCoffee(a, 'One');
    await addCoffee(a, 'Two');
    await pumpEventQueue();
    final timer = a.waiting.single;
    expect(timer.duration, const Duration(seconds: 2));
    expect(server.requests, isEmpty);
    timer.callback();
    // The pass the timer started: this one only waits for it.
    await pumpEventQueue(times: 200);
    for (var i = 0; i < 100 && await a.count('sync_outbox') > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(server.items, hasLength(2));
  });

  test('a session that is over is told, and the library stays', () async {
    server.fail = () => http.Response(
      jsonEncode({
        'error': {'code': 'unauthorized'},
      }),
      401,
    );
    await addCoffee(a, 'Kept');
    await a.run();
    expect(a.expired, 1);
    expect(await a.count('coffees'), 1);
    expect(await a.count('sync_outbox'), 1);
    expect(a.waiting.where((t) => t.duration != LibrarySync.settle), isEmpty);
  });

  test('a new phone gets the whole library, page by page', () async {
    final equipment = magnificaStartPreset();
    await a.repo.saveEquipment(equipment);
    await a.repo.update((txn) async {
      for (var i = 0; i < 1000; i++) {
        final coffee = Coffee(
          name: 'C$i',
          origins: [Origin(countryCode: 'KE')],
        );
        final id = await a.repo.writeCoffee(txn, coffee);
        await txn.insert('purchases', Purchase(coffeeId: id).toRow());
        await txn.insert(
          'recipes',
          Recipe(
            coffeeId: id,
            equipmentId: equipment.id!,
            drink: 'Espresso',
            values: {},
          ).toRow(),
        );
      }
      return true;
    });
    await a.run();
    expect(await a.count('sync_outbox'), 0);
    // The first upload goes in batches the server takes.
    expect(server.requests.length, greaterThanOrEqualTo(7));
    for (final request in server.requests) {
      expect(
        (request['changes'] as List).length,
        lessThanOrEqualTo(LibrarySync.maxItems),
      );
    }
    expect(server.sizes.every((s) => s <= 1000000), isTrue);
    expect(server.items, hasLength(3001));

    expect(await b.sync.restore(), isTrue);
    for (final table in [
      'coffees',
      'coffee_origins',
      'coffee_packages',
      'purchases',
      'recipes',
    ]) {
      expect(await b.count(table), 1000, reason: table);
    }
    expect(await b.count('equipment'), 1);
    expect(await b.count('sync_inbox'), 0);
    expect(await b.count('sync_outbox'), 0);
  });

  test(
    'a batch never passes 900,000 bytes, and a huge item stays behind',
    () async {
      for (var i = 0; i < 60; i++) {
        await a.repo.saveCoffee(
          Coffee(name: 'Long $i', personalNotes: 'é' * 15000),
        );
      }
      final huge = Coffee(name: 'Huge', personalNotes: 'x' * 40000);
      await a.repo.saveCoffee(huge);
      await a.run();
      expect(server.requests.length, greaterThan(1));
      expect(server.sizes.every((s) => s <= 901000), isTrue);
      expect(server.items, hasLength(60));
      expect((await a.rows('sync_outbox')).single['uuid'], huge.uuid);
    },
  );

  test('a change made while uploading is not lost', () async {
    final coffee = await addCoffee(a, 'Before');
    server.meanwhile = () async {
      server.meanwhile = null;
      await a.repo.saveCoffee(coffee..name = 'After');
    };
    await a.run();
    expect(await a.count('sync_outbox'), 0);
    expect(server.items[('coffee', coffee.uuid)]!.data!['name'], 'After');
  });

  test(
    'what the cloud brings does not overwrite what is still to upload',
    () async {
      final coffee = await addCoffee(a, 'Start');
      await a.run();
      await b.run();
      final theirs = (await b.coffees()).single;
      await b.repo.saveCoffee(theirs..name = 'From B');
      await b.run();
      // A changes it while its request is on the way.
      server.meanwhile = () async {
        server.meanwhile = null;
        await a.repo.saveCoffee(coffee..name = 'From A');
      };
      await a.run();
      expect((await a.coffees()).single.name, 'From A');
      await b.run();
      expect((await b.coffees()).single.name, 'From A');
    },
  );

  test(
    'a recipe that comes before its coffee and equipment waits for them',
    () async {
      final l = await fill(a);
      await a.run();
      // The recipe and the bag are the oldest in the cloud.
      var at = 1;
      for (final kind in ['recipe', 'purchase']) {
        for (final key
            in server.items.keys.where((k) => k.$1 == kind).toList()) {
          server.items[key] = (data: server.items[key]!.data, updatedAt: at++);
        }
      }
      final rest = {
        for (final key in server.items.keys.toList())
          if (key.$1 == 'coffee' || key.$1 == 'equipment')
            key: server.items.remove(key)!,
      };
      await b.run();
      expect(await b.count('sync_inbox'), 2);
      expect(await b.count('recipes'), 0);

      server.now += 100000;
      for (final MapEntry(:key, :value) in rest.entries) {
        server.items[key] = (data: value.data, updatedAt: server.now);
      }
      await b.run();
      expect(await b.count('sync_inbox'), 0);
      expect(await b.count('recipes'), 1);
      expect(await b.count('purchases'), 1);
      expect((await b.coffees()).single.uuid, l.coffee.uuid);
    },
  );

  test('what waits for a coffee that was deleted is forgotten', () async {
    final l = await fill(a);
    await a.run();
    final key = ('coffee', l.coffee.uuid);
    final coffee = server.items.remove(key)!;
    await b.run();
    expect(await b.count('sync_inbox'), 2);
    server.now += 100000;
    server.items[key] = (data: null, updatedAt: server.now);
    expect(coffee.data, isNotNull);
    await b.run();
    expect(await b.count('sync_inbox'), 0);
  });

  for (final extra in [0, 600]) {
    test(
      'after 90 days away, what was deleted does not come back ($extra more)',
      () async {
        final l = await fill(a);
        await a.repo.update((txn) async {
          for (var i = 0; i < extra; i++) {
            await a.repo.writeCoffee(txn, Coffee(name: 'C$i'));
          }
          return true;
        });
        await a.run();
        await b.run();
        await a.repo.deleteCoffee(l.coffee.id!);
        await a.run();
        server.purge();
        server.now += FakeLibraryServer.tombstoneMs + 100000;
        await b.repo.saveCoffee(Coffee(name: 'Only on B'));

        final before = server.requests.length;
        await b.run();
        expect(server.requests.length - before, extra == 0 ? 1 : 2);
        final names = [for (final c in await b.coffees()) c.name];
        expect(names, contains('Only on B'));
        expect(names, isNot(contains('Kiamabara')));
        expect(names, hasLength(extra + 1));
        expect(await b.count('purchases'), 0);
        expect(await b.count('sync_seen'), 0);
        expect(await b.count('sync_outbox'), 0);
        expect(await readMeta(b.repo.db, 'resync'), isNull);
      },
    );
  }

  test(
    'the settings that arrive are written, and whoever shows them is told',
    () async {
      await prefs.setBool('b.freshness', true);
      await prefs.setBool('b.freshnessNotifications', true);
      server.items[('settings', 'account')] = (
        data: {'currency': 'GBP', 'freshness': false},
        updatedAt: 1,
      );
      var told = 0;
      final listening = b.sync.settingsApplied.listen((_) => told++);
      addTearDown(listening.cancel);
      await b.run();
      await pumpEventQueue();
      expect(prefs.getString('b.currency'), 'GBP');
      expect(prefs.getBool('b.freshness'), isFalse);
      expect(prefs.getBool('b.freshnessNotifications'), isFalse);
      expect(told, 1);
      expect(await b.count('sync_outbox'), 0);
    },
  );

  test('having been asked about the reminders reaches the other phone, and stays', () async {
    await prefs.setBool('a.reminderAsked', true);
    await a.repo.noteSettingsChange();
    await a.run();
    expect(server.items[('settings', 'account')]!.data!['reminderAsked'], isTrue);
    await b.run();
    expect(prefs.getBool('b.reminderAsked'), isTrue);
    // It is a known field: it is not also kept as one of a newer version.
    expect(await b.count('sync_extra'), 0);

    // A false, or nothing as an older version sends, does not take it back.
    for (final old in [
      {'currency': 'GBP', 'freshness': false, 'reminderAsked': false},
      {'currency': 'USD', 'freshness': false},
    ]) {
      final c = await phone('c');
      await prefs.setBool('c.reminderAsked', true);
      server.items[('settings', 'account')] = (data: old, updatedAt: 2);
      await c.run();
      expect(prefs.getString('c.currency'), old['currency']);
      expect(prefs.getBool('c.reminderAsked'), isTrue);
    }
  });

  test('fields of a newer version of the app are kept', () async {
    final coffee = await addCoffee(a, 'Newer');
    await a.run();
    final key = ('coffee', coffee.uuid);
    server.items[key] = (
      data: {...server.items[key]!.data!, 'campo_nuevo': 1},
      updatedAt: server.items[key]!.updatedAt + 1,
    );
    await b.run();
    await b.repo.saveCoffee(
      (await b.coffees()).single..name = 'Edited on the old one',
    );
    await b.run();
    final data = server.items[key]!.data!;
    expect([data['name'], data['campo_nuevo']], ['Edited on the old one', 1]);
  });

  test(
    'a missing column takes its default; an item that cannot be stored is left out',
    () async {
      server.items[('coffee', 'u1')] = (
        data: {
          'name': 'Bare',
          'composition': 'blend',
          'created_at': 0,
          'updated_at': 0,
          'catalog_status': 'rejected',
        },
        updatedAt: 1,
      );
      server.items[('coffee', 'u2')] = (
        data: {'composition': 'blend'},
        updatedAt: 2,
      );
      await b.run();
      final coffee = (await b.coffees()).single;
      expect(
        [coffee.name, coffee.catalogStatus.name, coffee.isFavorite],
        ['Bare', 'personal', false],
      );
      expect(coffee.packages, hasLength(1));
    },
  );

  test(
    'two phones add the same coffee to the Wishlist: one entry stays',
    () async {
      await a.repo.addCatalogToWishlist(entry('cat-1'));
      await b.repo.addCatalogToWishlist(entry('cat-1'));
      await a.run();
      await b.run();
      await a.run();
      await b.run();
      final onA = await a.rows('wishlist'), onB = await b.rows('wishlist');
      expect(onA.single['uuid'], onB.single['uuid']);
      expect(server.items.values.where((i) => i.data != null), hasLength(1));
    },
  );

  test('two accounts on one phone never send each other\'s library', () async {
    final other = FakeLibraryServer();
    final second = Phone(
      await openTestRepo(separate: true),
      SyncSettings(prefs, 'u2.'),
      other,
    );
    await addCoffee(a, 'Mine');
    await addCoffee(second, 'Theirs');
    await a.run();
    await second.run();
    expect(server.items.values.single.data!['name'], 'Mine');
    expect(other.items.values.single.data!['name'], 'Theirs');
  });

  test('nothing goes after it is disposed', () async {
    await addCoffee(a, 'Stays');
    a.sync.dispose();
    await a.run();
    expect(server.requests, isEmpty);
    expect(a.waiting, isEmpty);
  });
}
