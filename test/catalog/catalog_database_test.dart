import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/catalog_files.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers.dart';
import 'fake_content.dart';

final _now = DateTime(2026, 12, 12);

CatalogCoffee _coffee(Map<String, Object?> json) => CatalogCoffee.fromJson(json)!;

CatalogRoaster _roaster(String id, String name) => CatalogRoaster.fromJson(roasterJson(id, name))!;

Future<CatalogDatabase> _open([String? path]) async {
  sqfliteFfiInit();
  final db = await CatalogDatabase.open(databaseFactoryFfi, path ?? tempDbPath('catalog'));
  addTearDown(db.close);
  return db;
}

Future<void> _fill(CatalogDatabase db, List<Map<String, Object?>> coffees, {int version = 1}) =>
    db.replaceAll(
      version: version,
      coffees: coffees.map(_coffee).toList(),
      roasters: [_roaster('r1', 'Nomad Coffee'), _roaster('r2', 'Right Side')],
      checkedAt: _now,
    );

List<String> _ids(List<CatalogEntry> entries) => [for (final e in entries) e.id];

void main() {
  test('starts empty', () async {
    final db = await _open();
    final meta = await db.meta();
    expect([meta.version, meta.checkedAt], [null, null]);
    expect(await db.coffeeCount(), 0);
    expect(await db.coffee('c1'), isNull);
    expect(await db.roasters(), isEmpty);
    expect((await db.search('kenya')).verifiedCount, 0);
  });

  test('a coffee is read by id with its roaster', () async {
    final db = await _open();
    await _fill(db, [
      coffeeJson('c1'),
      coffeeJson('c2', roaster: 'nobody', extra: {'future': true}),
    ]);
    final entry = (await db.coffee('c1'))!;
    expect(entry.roasterName, 'Nomad Coffee');
    expect((await db.coffee('c2'))!.roasterName, isNull);
    expect((await db.coffee('c2'))!.coffee.json['future'], true);
    expect((await db.coffees(['c1', 'c2', 'c3', 'c1'])).keys, unorderedEquals(['c1', 'c2']));
    expect((await db.coffees([for (var i = 0; i < 1200; i++) 'x$i', 'c1'])).keys, ['c1']);
    expect((await db.roasters()).map((r) => r.name), ['Nomad Coffee', 'Right Side']);
    expect(await db.roasterName('r2'), 'Right Side');
    expect(await db.coffeeCount(), 2);
    expect((await db.meta()).version, 1);
  });

  test('barcodes: UPC-A and EAN-13 are the same, shop codes are not looked up', () async {
    final db = await _open();
    await _fill(db, [
      coffeeJson('upc', barcodes: ['036000291452']),
      coffeeJson('ean', barcodes: ['0012345678905', '2000000000008']),
    ]);
    expect((await db.coffeeByBarcode('036000291452'))!.id, 'upc');
    expect((await db.coffeeByBarcode('0036000291452'))!.id, 'upc');
    expect((await db.coffeeByBarcode('012345678905'))!.id, 'ean');
    expect(await db.coffeeByBarcode('2000000000008'), isNull);
    expect(await db.coffeeByBarcode('4006381333931'), isNull);
  });

  test('coffees are found by their duplicate keys', () async {
    final db = await _open();
    await _fill(db, [coffeeJson('c1', name: 'Café de Kenya 250g')]);
    expect(_ids(await db.coffeesByKeys(roasterKey: 'nomad', nameKey: 'kenya')), ['c1']);
    expect(await db.coffeesByKeys(roasterKey: 'other', nameKey: 'kenya'), isEmpty);
  });

  group('search', () {
    late CatalogDatabase db;

    setUp(() async {
      db = await _open();
      await _fill(db, [
        coffeeJson(
          'b',
          name: 'Zumbona',
          extra: {
            'roasterNotes': ['Kenya-like'],
          },
        ),
        coffeeJson(
          'a',
          name: 'Kenya Nyéri',
          extra: {
            'edition': 'Harvest 9',
            'origins': [
              {
                'countryCode': 'KE',
                'region': 'Nyeri',
                'producer': 'Gakundu',
                'varieties': ['SL28'],
                'process': 'natural',
              },
            ],
          },
        ),
        coffeeJson(
          'c',
          name: 'Huila',
          roaster: 'r2',
          verified: false,
          extra: {
            'origins': [
              {'countryCode': 'CO', 'varieties': <String>[]},
            ],
          },
        ),
      ]);
    });

    test('every word must be there, in any field', () async {
      for (final text in [
        'NYÉRI', 'nomad kenya', 'harvest 9', 'gakundu', 'sl28', 'natural', 'kenya-like', //
      ]) {
        expect((await db.search(text)).verifiedCount, greaterThan(0), reason: text);
      }
      expect((await db.search('colombia right')).unverified.single.id, 'c');
      expect((await db.search('kenya colombia')).verifiedCount, 0);
      expect((await db.search('%')).verifiedCount, 0);
      expect((await db.search('   ')).verifiedCount, 0);
    });

    test('names that start with the text go first, then by name', () async {
      expect(_ids((await db.search('kenya')).verified), ['a', 'b']);
      expect(_ids((await db.search('zum')).verified), ['b']);
      expect(_ids((await db.search('nomad')).verified), ['a', 'b']);
    });

    test('groups, exclusions and limits', () async {
      final all = await db.search('e');
      expect(all.verifiedCount, 2);
      expect(all.unverifiedCount, 1);
      final some = await db.search('e', excluding: {'a'}, limit: 0);
      expect(some.verifiedCount, 1);
      expect(some.verified, isEmpty);
      expect(_ids((await db.search('e', limit: 1)).verified), ['a']);
    });
  });

  group('patches', () {
    late CatalogDatabase db;

    setUp(() async {
      db = await _open();
      await _fill(db, [
        coffeeJson('a', barcodes: ['4006381333931']),
        coffeeJson('b'),
        coffeeJson('c', roaster: 'r2'),
      ]);
    });

    test('upserts, merges, removals and roasters', () async {
      await db.applyPatches([
        CatalogPatch.fromJson(
          patchJson(
            1,
            2,
            upserts: [
              coffeeJson('a', name: 'Renamed', barcodes: ['5449000000996']),
              coffeeJson('d', roaster: 'r3'),
            ],
            merges: {'b': 'a'},
            roasterUpserts: [roasterJson('r3', 'New one')],
          ),
        )!,
        CatalogPatch.fromJson(
          patchJson(
            2,
            3,
            removals: ['d'],
            merges: {'a': 'e'},
            upserts: [coffeeJson('e')],
            roasterRemovals: ['r3'],
            roasterUpserts: [roasterJson('r2', 'Left Side')],
          ),
        )!,
      ], checkedAt: _now);

      expect((await db.meta()).version, 3);
      expect((await db.coffees(['a', 'b', 'c', 'd', 'e'])).keys, unorderedEquals(['c', 'e']));
      expect(await db.coffeeByBarcode('4006381333931'), isNull);
      expect(await db.coffeeByBarcode('5449000000996'), isNull);
      // A chain of merges ends at the coffee that stays.
      expect(await db.mergedInto('b'), 'e');
      expect(await db.mergedInto('a'), 'e');
      expect(await db.mergedInto('e'), isNull);
      // A renamed roaster is found by its new name only.
      expect(_ids((await db.search('left')).verified), ['c']);
      expect((await db.search('right')).verifiedCount, 0);
      expect(_ids(await db.coffeesByKeys(roasterKey: 'left side', nameKey: 'kiamabara')), ['c']);
      expect(await db.roasterName('r3'), isNull);
    });

    test('a loop of merges ends', () async {
      await db.applyPatches([
        CatalogPatch.fromJson(patchJson(1, 2, merges: {'a': 'b', 'b': 'a'}))!,
      ], checkedAt: _now);
      expect(await db.mergedInto('a'), 'b');
      expect(await db.mergedInto('b'), 'a');
    });

    test('all or nothing', () async {
      await expectLater(
        db.applyPatches([
          CatalogPatch.fromJson(patchJson(1, 2, removals: ['a']))!,
          CatalogPatch.fromJson(patchJson(5, 6, removals: ['b']))!,
        ], checkedAt: _now),
        throwsStateError,
      );
      expect(await db.coffeeCount(), 3);
      expect((await db.meta()).version, 1);
    });

    test('the whole catalog keeps the merges', () async {
      await db.applyPatches([
        CatalogPatch.fromJson(patchJson(1, 2, merges: {'b': 'a'}))!,
      ], checkedAt: _now);
      await _fill(db, [coffeeJson('a')], version: 9);
      expect(await db.mergedInto('b'), 'a');
      expect(await db.coffeeCount(), 1);
    });
  });

  test('a file that is not a database is replaced by an empty one', () async {
    final path = tempDbPath('catalog');
    File(path).writeAsStringSync('this is not a database ' * 100);
    final db = await _open(path);
    expect(await db.coffeeCount(), 0);
  });

  test('another schema version starts again', () async {
    for (final version in [0, 99]) {
      final path = tempDbPath('catalog');
      sqfliteFfiInit();
      final old = await databaseFactoryFfi.openDatabase(path);
      await old.execute('CREATE TABLE catalog_coffees (id TEXT)');
      await old.execute('CREATE TABLE something_else (id TEXT)');
      // 0 would mean a new file: 2 and up go down, so use one below too.
      await old.setVersion(version == 0 ? 2 : version);
      await old.close();
      final db = await _open(path);
      expect((await db.meta()).version, isNull);
      await _fill(db, [coffeeJson('a')]);
      expect(await db.coffeeCount(), 1);
      await db.close();
    }
  });

  test('damage found while in use empties the copy and says so', () async {
    final path = tempDbPath('catalog');
    final db = await _open(path);
    var resets = 0;
    db.onReset = () => resets++;
    await _fill(db, [coffeeJson('a')]);
    final other = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    await other.execute('DROP TABLE catalog_coffees');
    await other.close();

    expect(await db.coffeeCount(), 0);
    expect(resets, 1);
    expect((await db.meta()).version, isNull);
  });

  test('a row that cannot be read is skipped', () async {
    final path = tempDbPath('catalog');
    final db = await _open(path);
    await _fill(db, [coffeeJson('a'), coffeeJson('b')]);
    final other = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    await other.update('catalog_coffees', {'data': '{'}, where: "id = 'a'");
    await other.close();
    expect((await db.coffees(['a', 'b'])).keys, ['b']);
  });
}
