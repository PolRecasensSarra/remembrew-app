import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/backup_service.dart';
import 'package:remembrew/data/catalog/catalog_sync.dart';
import 'package:remembrew/data/catalog/library_reconciler.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/catalog_files.dart';
import 'package:remembrew/domain/catalog_submission.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers.dart';
import 'fake_content.dart';

late CoffeeRepository repo;
late CatalogDatabase catalog;
late SharedPreferences prefs;
late EditingCoffees editing;
late LibraryReconciler reconciler;
var now = DateTime(2026, 12, 12);
var version = 0;

CatalogCoffee published(String id, {String name = 'Kiamabara', Map<String, Object?>? extra}) =>
    CatalogCoffee.fromJson(coffeeJson(id, name: name, extra: extra ?? const {}))!;

CatalogRoaster roaster(String name) => CatalogRoaster.fromJson(roasterJson('r1', name))!;

/// Replaces the whole copy.
Future<void> publish(List<CatalogCoffee> coffees) => catalog.replaceAll(
  version: ++version,
  coffees: coffees,
  roasters: [roaster('Nomad')],
  checkedAt: now,
);

Future<void> patch({
  List<CatalogCoffee> upserts = const [],
  List<String> removals = const [],
  Map<String, String> merges = const {},
  List<CatalogRoaster> roasters = const [],
}) async {
  await catalog.applyPatches([
    CatalogPatch.fromJson(
      patchJson(
        version,
        version + 1,
        upserts: [for (final c in upserts) c.json],
        removals: removals,
        merges: merges,
        roasterUpserts: [for (final r in roasters) r.json],
      ),
    )!,
  ], checkedAt: now);
  version++;
}

Future<CatalogEntry> entry(String id) async => (await catalog.coffee(id))!;

Future<Coffee> coffee(int id) async => (await repo.getCoffee(id))!;

Future<List<Map<String, Object?>>> wishlist() => repo.db.query('wishlist', orderBy: 'added_at');

LibraryReconciler reconcilerFor(CoffeeRepository library, String uid) => LibraryReconciler(
  repository: library,
  catalog: catalog,
  prefs: prefs,
  linkedKey: '$uid.${LibraryReconciler.linkedSetting}',
  editing: editing,
  now: () => now,
);

/// Saves [coffee] with its own dates.
Future<int> keep(Coffee coffee) async {
  var id = 0;
  await repo.update((txn) async {
    id = await repo.writeCoffee(txn, coffee);
    return true;
  });
  return id;
}

void main() {
  setUp(() async {
    now = DateTime(2026, 12, 12);
    version = 0;
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    repo = await openTestRepo(separate: true);
    final path = tempDbPath('catalog');
    catalog = await CatalogDatabase.open(databaseFactoryFfi, path);
    addTearDown(catalog.close);
    editing = EditingCoffees();
    reconciler = reconcilerFor(repo, 'u1');
  });

  group('corrections', () {
    test('arrive to an untouched field and leave the touched one', () async {
      await publish([published('a')]);
      final id = await repo.addFromCatalog(await entry('a'));
      await repo.saveCoffee((await coffee(id))..name = 'My name');
      await patch(
        upserts: [
          published('a', name: 'Fixed', extra: {'edition': 'Lot 2'}),
        ],
      );

      await reconciler.run();
      final c = await coffee(id);
      expect((c.name, c.edition), ('My name', 'Lot 2'));
    });

    test('nothing changed: nothing is written and nobody is told', () async {
      await publish([published('a')]);
      final id = await repo.addFromCatalog(await entry('a'));
      final before = await coffee(id);
      await pumpEventQueue();
      final revisions = <int>[];
      final sub = repo.changes.listen(revisions.add);
      addTearDown(sub.cancel);
      await reconciler.run();
      await reconciler.run();
      await pumpEventQueue();
      expect(revisions, isEmpty);
      expect((await coffee(id)).updatedAt, before.updatedAt);
    });

    test('what the reconciler writes is noted for the cloud', () async {
      await publish([published('a')]);
      final id = await repo.addFromCatalog(await entry('a'));
      await patch(upserts: [published('a', name: 'Fixed')]);
      await repo.db.delete('sync_outbox');
      await reconciler.run();
      expect((await repo.db.query('sync_outbox')).single['uuid'], (await coffee(id)).uuid);
    });

    test('a renamed roaster reaches the coffee', () async {
      await publish([published('a')]);
      final id = await repo.addFromCatalog(await entry('a'));
      await patch(roasters: [roaster('Nomad Lab')]);
      await reconciler.run();
      expect((await coffee(id)).roaster, 'Nomad Lab');
    });

    test('a coffee waiting to be uploaded is not touched', () async {
      await publish([published('a', name: 'Catalog')]);
      final id = await repo.saveCoffee(
        Coffee(name: 'Mine', catalogId: 'a', catalogStatus: CatalogStatus.waitingUpload),
      );
      await reconciler.run();
      final c = await coffee(id);
      expect((c.name, c.catalogSnapshot), ('Mine', null));
    });

    test('a coffee being edited waits until it is closed', () async {
      await publish([published('a')]);
      final id = await repo.addFromCatalog(await entry('a'));
      await patch(upserts: [published('a', name: 'Fixed')]);
      editing.add(id);
      await reconciler.run();
      expect((await coffee(id)).name, 'Kiamabara');
      editing.remove(id);
      await reconciler.run();
      expect((await coffee(id)).name, 'Fixed');
    });

    test('an empty copy changes nothing', () async {
      final id = await repo.saveCoffee(Coffee(name: 'Mine', catalogId: 'a', catalogSnapshot: '{}'));
      await reconciler.run();
      expect((await coffee(id)).catalogId, 'a');
      expect(prefs.getBool('u1.catalogLinked'), isNull);
    });
  });

  group('a coffee sent from this phone', () {
    Future<int> sent() async {
      final mine = Coffee(
        name: 'Kiamabara',
        roaster: 'Nomad',
        description: 'Juicy',
        catalogId: 'new',
        catalogStatus: CatalogStatus.unverified,
        origins: [Origin(countryCode: 'KE', region: 'Nyer')],
        createdAt: now.subtract(const Duration(days: 30)),
        updatedAt: now,
      );
      mine.catalogSnapshot = snapshotOfSubmission(submissionOf(mine), mine.roaster);
      return keep(mine);
    }

    Map<String, Object?> origins(String region) => {
      'origins': [
        {'countryCode': 'KE', 'region': region, 'varieties': <String>[]},
      ],
      'packages': [
        {'form': 'wholeBean'},
      ],
      'isSpecialty': false,
    };

    test('appears unverified, then verified with the correction', () async {
      await publish([published('a')]);
      final id = await sent();
      await reconciler.run();
      expect((await coffee(id)).catalogId, 'new');

      await patch(
        upserts: [
          published('new', extra: {...origins('Nyer'), 'verified': false, 'updatedAt': 2000}),
        ],
      );
      await reconciler.run();
      var c = await coffee(id);
      expect((c.catalogStatus, c.description), (CatalogStatus.unverified, 'Juicy'));

      await patch(
        upserts: [
          published('new', extra: {...origins('Nyeri'), 'updatedAt': 3000}),
        ],
      );
      await reconciler.run();
      c = await coffee(id);
      expect(c.catalogStatus, CatalogStatus.verified);
      expect(c.origins.single.region, 'Nyeri');
      expect(c.description, 'Juicy');
    });

    test('rejected before being published: on its own after 7 days', () async {
      await publish([published('a')]);
      final id = await sent();
      now = now.add(const Duration(days: 6));
      await reconciler.run();
      expect((await coffee(id)).catalogId, 'new');
      now = now.add(const Duration(days: 2));
      await reconciler.run();
      final c = await coffee(id);
      expect((c.catalogId, c.catalogStatus), (null, CatalogStatus.personal));
      expect(c.name, 'Kiamabara');
    });

    test('rejected after being published: on its own at once', () async {
      await publish([published('a')]);
      final id = await sent();
      await patch(
        upserts: [
          published('new', extra: {...origins('Nyer'), 'verified': false}),
        ],
      );
      await reconciler.run();
      await patch(removals: ['new']);
      await reconciler.run();
      expect((await coffee(id)).catalogStatus, CatalogStatus.personal);
    });
  });

  group('merged and deleted', () {
    test('follows a chain of merges', () async {
      await publish([published('a')]);
      final id = await repo.addFromCatalog(await entry('a'));
      await patch(upserts: [published('b')], merges: {'a': 'b'});
      await patch(
        upserts: [published('c', name: 'Good one')],
        merges: {'b': 'c'},
      );
      await reconciler.run();
      final c = await coffee(id);
      expect((c.catalogId, c.name), ('c', 'Good one'));
    });

    test('merged into one the library already has: both are kept', () async {
      await publish([published('a'), published('b', name: 'Other')]);
      final first = await repo.addFromCatalog(await entry('a'));
      final second = await repo.addFromCatalog(await entry('b'));
      await patch(merges: {'a': 'b'});
      await reconciler.run();
      expect((await coffee(first)).catalogId, 'b');
      expect((await coffee(second)).catalogId, 'b');
      expect((await coffee(first)).name, 'Other');
    });

    test('deleted: the coffee stays, on its own', () async {
      await publish([published('a'), published('z')]);
      final id = await repo.addFromCatalog(await entry('a'));
      await repo.addToWishlist(id);
      await patch(removals: ['a']);
      await reconciler.run();
      final c = await coffee(id);
      expect(
        (c.catalogId, c.catalogSnapshot, c.catalogUpdatedAt, c.catalogStatus, c.name),
        (null, null, null, CatalogStatus.personal, 'Kiamabara'),
      );
      expect((await wishlist()).single['coffee_id'], id);
    });

    test('deleted, not on the Wishlist: nothing is added to it', () async {
      await publish([published('a'), published('z')]);
      await repo.addFromCatalog(await entry('a'));
      await patch(removals: ['a']);
      await reconciler.run();
      expect(await wishlist(), isEmpty);
    });

    test('never published: unlinked after seven days', () async {
      await publish([published('z')]);
      final id = await keep(
        Coffee(
          name: 'Just added',
          catalogId: 'a',
          catalogStatus: CatalogStatus.unverified,
          createdAt: now.subtract(const Duration(days: 6)),
          updatedAt: now.subtract(const Duration(days: 6)),
        ),
      );
      await reconciler.run();
      expect((await coffee(id)).catalogId, 'a');
      now = now.add(const Duration(days: 1));
      await reconciler.run();
      final c = await coffee(id);
      expect((c.catalogId, c.catalogStatus), (null, CatalogStatus.personal));
    });
  });

  group('wishlist entries of the catalog', () {
    test('follow corrections, and stay when deleted', () async {
      await publish([published('a'), published('z')]);
      await repo.addCatalogToWishlist(await entry('a'));
      await patch(upserts: [published('a', name: 'Fixed')]);
      await reconciler.run();
      expect((await repo.wishlist()).single.coffee.name, 'Fixed');
      await patch(removals: ['a']);
      await reconciler.run();
      expect((await repo.wishlist()).single.coffee.name, 'Fixed');
    });

    test('merged into another entry on the list: one stays, with the oldest date', () async {
      await publish([published('a'), published('b')]);
      await repo.addCatalogToWishlist(await entry('b'), addedAt: DateTime(2026, 5));
      await repo.addCatalogToWishlist(await entry('a'), addedAt: DateTime(2026, 1));
      await patch(merges: {'a': 'b'});
      await reconciler.run();
      final row = (await wishlist()).single;
      expect(row['catalog_id'], 'b');
      expect(row['added_at'], DateTime(2026, 1).millisecondsSinceEpoch);
    });

    test('merged into a new entry', () async {
      await publish([published('a'), published('b', name: 'Good one')]);
      await repo.addCatalogToWishlist(await entry('a'));
      await patch(merges: {'a': 'b'});
      await reconciler.run();
      expect((await wishlist()).single['catalog_id'], 'b');
      expect((await repo.wishlist()).single.coffee.name, 'Good one');
    });

    test('merged into a coffee of the library: it becomes that coffee', () async {
      await publish([published('a'), published('b')]);
      final id = await repo.addFromCatalog(await entry('b'));
      await repo.addCatalogToWishlist(await entry('a'));
      await patch(merges: {'a': 'b'});
      await reconciler.run();
      final row = (await wishlist()).single;
      expect((row['coffee_id'], row['catalog_id'], row['catalog_snapshot']), (id, null, null));
    });
  });

  group('linking what the user already had', () {
    Future<int> save(String name, {String? roaster = 'Nomad', String? code}) => repo.saveCoffee(
      Coffee(
        name: name,
        roaster: roaster,
        packages: [CoffeePackage(barcode: code)],
      ),
    );

    test('by barcode or by roaster and name, filling what is empty', () async {
      await publish([
        published(
          'a',
          extra: {
            'edition': 'Lot 1',
            'packages': [
              {'form': 'wholeBean', 'barcode': '8412345678905'},
            ],
          },
        ),
        published('b', name: 'Santos'),
      ]);
      final byCode = await save('Whatever', roaster: null, code: '8412345678905');
      final byName = await save('santos', roaster: 'Nomad Coffee');
      final other = await save('Santos Dulce');
      await reconciler.run();
      expect((await coffee(byCode)).catalogId, 'a');
      expect((await coffee(byCode)).name, 'Whatever');
      expect((await coffee(byCode)).edition, 'Lot 1');
      expect((await coffee(byName)).catalogId, 'b');
      expect((await coffee(byName)).catalogSnapshot, isNotNull);
      expect((await coffee(other)).catalogId, isNull);
      expect(prefs.getBool('u1.catalogLinked'), isTrue);
    });

    test('not with two candidates, nor a second time', () async {
      await publish([published('a'), published('b')]);
      final two = await save('Kiamabara');
      await reconciler.run();
      expect((await coffee(two)).catalogId, isNull);

      await publish([published('a'), published('c', name: 'Santos')]);
      final later = await save('Santos');
      await reconciler.run();
      expect((await coffee(later)).catalogId, isNull);
    });

    test('a shop code (starting with 2) links nothing', () async {
      await publish([
        published(
          'a',
          extra: {
            'packages': [
              {'form': 'wholeBean', 'barcode': '2000000000008'},
            ],
          },
        ),
      ]);
      final id = await save('Whatever', roaster: null, code: '2000000000008');
      await reconciler.run();
      expect((await coffee(id)).catalogId, isNull);
    });

    test('a coffee being edited is linked on the next run', () async {
      await publish([published('a')]);
      final id = await save('Kiamabara');
      editing.add(id);
      await reconciler.run();
      expect(prefs.getBool('u1.catalogLinked'), isNull);
      editing.remove(id);
      await reconciler.run();
      expect((await coffee(id)).catalogId, 'a');
      expect(prefs.getBool('u1.catalogLinked'), isTrue);
    });
  });

  test('two accounts: the closed one is merged when it is opened', () async {
    await publish([published('a')]);
    final other = await openTestRepo(separate: true);
    final id = await other.addFromCatalog(await entry('a'));
    await patch(upserts: [published('a', name: 'Fixed')]);
    await reconciler.run();
    expect((await other.getCoffee(id))!.name, 'Kiamabara');
    await reconcilerFor(other, 'u2').run();
    expect((await other.getCoffee(id))!.name, 'Fixed');
  });

  test('following: each sync and save, until disposed', () async {
    final content = FakeContent()..publish(1, [coffeeJson('a')]);
    final sync = CatalogSync(database: catalog, content: content.client, now: () => now);
    addTearDown(sync.dispose);
    Future<void> settled() async {
      await pumpEventQueue();
      await reconciler.run();
    }

    final mine = await repo.saveCoffee(Coffee(name: 'Kiamabara', roaster: 'Nomad'));
    reconciler.follow(sync);
    await sync.sync();
    await settled();
    expect((await coffee(mine)).catalogId, 'a');

    // A saved coffee is merged again at once (a restored one, say).
    await repo.saveCoffee((await coffee(mine))..catalogSnapshot = null);
    await settled();
    expect((await coffee(mine)).catalogSnapshot, isNotNull);

    reconciler.dispose();
    await repo.saveCoffee((await coffee(mine))..catalogSnapshot = null);
    editing.add(mine);
    editing.remove(mine);
    await settled();
    expect((await coffee(mine)).catalogSnapshot, isNull);
  });

  test('an imported backup with linked coffees is brought up to date', () async {
    await publish([published('a')]);
    await repo.addFromCatalog(await entry('a'));
    final backup = await BackupService(repo).buildBackup();
    await patch(upserts: [published('a', name: 'Fixed')]);
    final other = await openTestRepo(separate: true);
    await BackupService(other).restore(utf8.encode(jsonEncode(backup)), replace: true);
    await reconcilerFor(other, 'u2').run();
    expect((await other.search(const CoffeeFilter())).single.coffee.name, 'Fixed');
  });

  test('a closed library fails quietly', () async {
    await publish([published('a')]);
    await repo.close();
    await reconciler.run();
  });
}
