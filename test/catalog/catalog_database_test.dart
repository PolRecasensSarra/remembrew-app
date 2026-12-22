import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/catalog_files.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/flavor_wheel.dart';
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

  group('search with filters', () {
    late CatalogDatabase db;

    Map<String, Object?> origin(
      String? country, {
      String? process,
      List<String> varieties = const [],
      int? min,
      int? max,
    }) => {
      'countryCode': ?country,
      'process': ?process,
      'varieties': varieties,
      'altitudeMin': ?min,
      'altitudeMax': ?max,
    };

    setUp(() async {
      db = await _open();
      await _fill(db, [
        coffeeJson(
          'ke',
          name: 'Kiamabara',
          extra: {
            'bestFor': ['filter'],
            'roasterNotes': ['CHERRY'],
            'scaScore': 88,
            'origins': [
              origin('KE', process: 'washed', varieties: ['SL28'], min: 1700, max: 1900),
            ],
          },
        ),
        coffeeJson(
          'et',
          name: 'Ethiopia Guji',
          extra: {
            'bestFor': ['omni'],
            'isSpecialty': false,
            'roasterNotes': ['Chocolate'],
            'origins': [
              origin('ET', process: 'natural', varieties: ['Geisha', '74110'], min: 2100),
            ],
          },
        ),
        coffeeJson(
          'blend',
          name: 'House',
          verified: false,
          extra: {
            'composition': 'blend',
            'isDecaf': true,
            'bestFor': ['espresso'],
            'origins': [
              origin('BR', varieties: ['Bourbon']),
              origin('KE', varieties: ['SL28', 'Mystery Kind']),
              origin(null),
            ],
          },
        ),
      ]);
    });

    Future<List<String>> found(CoffeeFilter filter, {String text = ''}) async {
      final result = await db.search(text, filter: filter);
      return [..._ids(result.verified), ..._ids(result.unverified)]..sort();
    }

    test('nothing to look for finds nothing', () async {
      expect(await found(const CoffeeFilter()), isEmpty);
      // What the catalog does not know is not a filter.
      expect(await found(const CoffeeFilter(favoritesOnly: true, roasters: {'x'})), isEmpty);
    });

    test('each filter on its own', () async {
      final cases = <CoffeeFilter, List<String>>{
        const CoffeeFilter(countries: {'KE'}): ['blend', 'ke'],
        const CoffeeFilter(countries: {'BI'}): [],
        const CoffeeFilter(processes: {ProcessMethod.natural}): ['et'],
        const CoffeeFilter(varieties: {'geisha'}): ['et'],
        const CoffeeFilter(varieties: {'mystery kind'}): ['blend'],
        const CoffeeFilter(bestFor: {BrewTarget.espresso}): ['blend', 'et'],
        const CoffeeFilter(flavorCategories: {FlavorCategory.fruity}): ['ke'],
        const CoffeeFilter(specialty: false): ['et'],
        const CoffeeFilter(specialty: true): ['blend', 'ke'],
        const CoffeeFilter(decaf: true): ['blend'],
        const CoffeeFilter(decaf: false): ['et', 'ke'],
        const CoffeeFilter(composition: Composition.blend): ['blend'],
        const CoffeeFilter(composition: Composition.singleOrigin): ['et', 'ke'],
        const CoffeeFilter(minAltitude: 1800): ['et', 'ke'],
        const CoffeeFilter(minAltitude: 2000): ['et'],
        const CoffeeFilter(minSca: 87): ['ke'],
        const CoffeeFilter(minSca: 89): [],
        const CoffeeFilter(maxAltitude: 1700): ['ke'],
        const CoffeeFilter(maxAltitude: 1600): [],
        const CoffeeFilter(maxAltitude: 2100): ['et', 'ke'],
        const CoffeeFilter(minAltitude: 1800, maxAltitude: 2000): ['ke'],
        const CoffeeFilter(minAltitude: 1950, maxAltitude: 2050): [],
        const CoffeeFilter(roasterIds: {'r1'}): ['blend', 'et', 'ke'],
        const CoffeeFilter(roasterIds: {'nobody'}): [],
      };
      for (final MapEntry(key: filter, value: ids) in cases.entries) {
        expect(await found(filter), ids, reason: '${cases.keys.toList().indexOf(filter)}');
      }
    });

    test(
      'the altitude of a blend goes from its lowest to its highest origin',
      () async {
        await _fill(db, [
          coffeeJson(
            'two',
            extra: {
              'origins': [
                origin('KE', min: 900, max: 1100),
                origin('ET', min: 1450, max: 1750),
              ],
            },
          ),
        ]);
        expect(
          await found(const CoffeeFilter(minAltitude: 1200, maxAltitude: 1300)),
          ['two'],
        );
        expect(
          await found(const CoffeeFilter(minAltitude: 1800, maxAltitude: 2000)),
          isEmpty,
        );
        expect(await found(const CoffeeFilter(maxAltitude: 800)), isEmpty);
      },
    );

    test('values of one filter add coffees, filters together narrow', () async {
      expect(await found(const CoffeeFilter(countries: {'KE', 'ET'})), ['blend', 'et', 'ke']);
      expect(
        await found(const CoffeeFilter(countries: {'KE'}, composition: Composition.blend)),
        ['blend'],
      );
    });

    test('text and filters together', () async {
      const natural = CoffeeFilter(processes: {ProcessMethod.natural});
      expect(await found(natural, text: 'ethi'), ['et']);
      expect(await found(natural, text: 'kiama'), isEmpty);
    });

    test('groups and exclusions', () async {
      const kenya = CoffeeFilter(countries: {'KE'});
      final all = await db.search('', filter: kenya);
      expect([_ids(all.verified), _ids(all.unverified)], [
        ['ke'],
        ['blend'],
      ]);
      expect((await db.search('', filter: kenya, excluding: {'ke'})).verifiedCount, 0);
    });

    test('the most common countries and varieties, ties by name', () async {
      expect(await db.topCountries(10), ['KE', 'BR', 'ET']);
      expect(await db.topCountries(1), ['KE']);
      expect(await db.topVarieties(3), ['SL28', '74110', 'Bourbon']);
      expect(await db.varieties(), ['74110', 'Bourbon', 'Geisha', 'Mystery Kind', 'SL28']);
    });

    test('patches keep what the filters look at', () async {
      await db.applyPatches([
        CatalogPatch.fromJson(
          patchJson(
            1,
            2,
            upserts: [
              coffeeJson(
                'new',
                extra: {
                  'origins': [origin('RW')],
                },
              ),
            ],
            // Writes the coffees of the roaster again.
            roasterUpserts: [roasterJson('r1', 'Renamed')],
          ),
        )!,
      ], checkedAt: _now);
      expect(await found(const CoffeeFilter(countries: {'RW'})), ['new']);
      expect(await found(const CoffeeFilter(varieties: {'SL28'})), ['blend', 'ke']);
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

  test('a version 1 copy ends up empty, to be downloaded again', () async {
    final path = tempDbPath('catalog');
    sqfliteFfiInit();
    final old = await databaseFactoryFfi.openDatabase(path);
    await old.execute('CREATE TABLE catalog_coffees (id TEXT)');
    await old.execute('CREATE TABLE catalog_meta (key TEXT PRIMARY KEY, value TEXT)');
    await old.insert('catalog_meta', {'key': 'version', 'value': '7'});
    await old.setVersion(1);
    await old.close();
    final db = await _open(path);
    expect((await db.meta()).version, isNull);
    expect(await db.coffeeCount(), 0);
  });

  test('a version 2 copy ends up empty, to be downloaded again', () async {
    final path = tempDbPath('catalog');
    sqfliteFfiInit();
    final old = await databaseFactoryFfi.openDatabase(path);
    await old.execute('CREATE TABLE catalog_coffees (id TEXT)');
    await old.execute(
      'CREATE TABLE catalog_meta (key TEXT PRIMARY KEY, value TEXT)',
    );
    await old.insert('catalog_meta', {'key': 'version', 'value': '7'});
    await old.setVersion(2);
    await old.close();
    final db = await _open(path);
    expect((await db.meta()).version, isNull);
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

  group('for Discover', () {
    Map<String, Object?> photo(String id) => {
      'front': '/img/$id/front.webp',
      'thumb': '/img/$id/thumb.webp',
    };

    Map<String, Object?> withPhoto(
      String id, {
      String roaster = 'r1',
      bool verified = true,
      bool discontinued = false,
      Map<String, Object?> extra = const {},
    }) => coffeeJson(
      id,
      roaster: roaster,
      verified: verified,
      extra: {'photo': verified ? photo(id) : null, 'discontinued': discontinued, ...extra},
    );

    test('setPopular says whether it changed, and popular() filters and keeps the order', () async {
      final db = await _open();
      await _fill(db, [
        withPhoto('a'),
        withPhoto('b'),
        withPhoto('c', discontinued: true),
        withPhoto('d', verified: false),
        coffeeJson('e', extra: {'photo': null}),
      ]);
      expect(await db.popular(), isEmpty);
      expect(await db.setPopular(['b', 'gone', 'c', 'd', 'e', 'a']), isTrue);
      expect(await db.setPopular(['b', 'gone', 'c', 'd', 'e', 'a']), isFalse);
      expect(_ids(await db.popular()), ['b', 'a']);
      expect(await db.setPopular(const []), isTrue);
      expect(await db.popular(), isEmpty);
    });

    test('replacing the copy keeps Popular', () async {
      final db = await _open();
      await _fill(db, [withPhoto('a'), withPhoto('b')]);
      await db.setPopular(['b', 'a']);
      await _fill(db, [withPhoto('a'), withPhoto('b')], version: 2);
      expect(_ids(await db.popular()), ['b', 'a']);
    });

    test('newest and browsable: verified, with a photo, not discontinued, by id', () async {
      final db = await _open();
      await _fill(db, [
        withPhoto('a'),
        withPhoto('b'),
        withPhoto('c', discontinued: true),
        withPhoto('d', verified: false),
        coffeeJson('e', extra: {'photo': null}),
        withPhoto('f'),
      ]);
      expect(_ids(await db.newest(2)), ['f', 'b']);
      expect(_ids(await db.newest(10)), ['f', 'b', 'a']);
      expect(_ids(await db.browsable()), ['f', 'b', 'a']);
    });

    test('roasters: with coffees, most photos first, covers with photos first', () async {
      final db = await _open();
      await db.replaceAll(
        version: 1,
        coffees: [
          for (final c in [
            withPhoto('a1'),
            withPhoto('a2'),
            coffeeJson('a3', extra: {'photo': null}),
            withPhoto('b1', roaster: 'r2'),
            withPhoto('b2', roaster: 'r2', discontinued: true),
            withPhoto('b3', roaster: 'r2'),
            withPhoto('b4', roaster: 'r2'),
            withPhoto('b5', roaster: 'r2'),
            withPhoto('b6', roaster: 'r2'),
            withPhoto('c1', roaster: 'r3'),
            withPhoto('c2', roaster: 'r3'),
            coffeeJson('z1', roaster: 'r9', extra: {'photo': null}),
            coffeeJson('n1', roaster: 'nobody'),
          ])
            _coffee(c),
        ],
        roasters: [
          _roaster('r1', 'Nomad Coffee'),
          _roaster('r2', 'Right Side'),
          _roaster('r3', 'alpha'),
          _roaster('r4', 'No coffees'),
          _roaster('r9', 'Zeta'),
        ],
        checkedAt: _now,
      );
      final roasters = await db.discoverRoasters();
      // r2 has 6 photos; r1 and r3 have 2: r1 has 3 coffees; Zeta has none with photo.
      expect([for (final r in roasters) r.name], ['Right Side', 'Nomad Coffee', 'alpha', 'Zeta']);
      expect(_ids(roasters[0].covers), ['b6', 'b5', 'b4', 'b3']);
      expect(_ids(roasters[1].covers), ['a2', 'a1', 'a3']);
      expect(_ids(roasters[3].covers), ['z1']);
    });

    test('roasterName', () async {
      final db = await _open();
      await _fill(db, [
        withPhoto('1', extra: {'name': 'Zulu'}),
        withPhoto('2', extra: {'name': 'Alfa', 'discontinued': true}),
        coffeeJson('3', extra: {'name': 'Bravo'}, verified: false),
        withPhoto('4', extra: {'name': 'Bravo'}),
        withPhoto('5', roaster: 'r2'),
      ]);
      expect(await db.roasterName('r1'), 'Nomad Coffee');
      expect(await db.roasterName('nobody'), isNull);
    });

    test('countries: all of them, most first, then by name; unknown codes out', () async {
      final db = await _open();
      Map<String, Object?> from(String id, List<String> codes) => coffeeJson(
        id,
        extra: {
          'origins': [
            for (final c in codes) {'countryCode': c, 'varieties': <String>[]},
          ],
        },
      );
      await _fill(db, [
        from('1', ['KE']),
        from('2', ['KE', 'ET']),
        from('3', ['BR']),
        from('4', ['XX']),
        from('5', ['ET']),
      ]);
      expect(await db.countries(), [('ET', 2), ('KE', 2), ('BR', 1)]);
      expect(await db.topCountries(2), ['ET', 'KE']);
    });

    test('coverOfCountry: verified, photo, not discontinued, one origin of that country', () async {
      final db = await _open();
      Map<String, Object?> from(String id, List<String> codes, {bool discontinued = false}) =>
          withPhoto(
            id,
            discontinued: discontinued,
            extra: {
              'origins': [
                for (final c in codes) {'countryCode': c, 'varieties': <String>[]},
              ],
            },
          );
      await _fill(db, [
        from('1', ['KE']),
        from('2', ['KE']),
        from('3', ['KE', 'ET']),
        from('4', ['KE'], discontinued: true),
        from('5', ['ET', 'KE']),
      ]);
      expect((await db.coverOfCountry('KE'))!.id, '2');
      expect(await db.coverOfCountry('ET'), isNull);
      expect(await db.coverOfCountry('BR'), isNull);
    });
  });
}
