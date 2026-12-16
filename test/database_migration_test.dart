import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/db/legacy_schema.dart';
import 'package:remembrew/data/db/schema.dart';
import 'package:remembrew/data/legacy_migration.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/equipment.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/domain/uuid_v7.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;

import 'helpers.dart';

/// Purchases table as it was before v4 (no finished_date).
Future<void> _createV3Purchases(Database db) async {
  await db.execute('DROP TABLE purchases');
  await db.execute('''CREATE TABLE purchases (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    coffee_id INTEGER NOT NULL REFERENCES coffees(id) ON DELETE CASCADE,
    date INTEGER NOT NULL, price REAL, currency TEXT NOT NULL DEFAULT 'EUR',
    weight_g INTEGER, shop TEXT, roast_date INTEGER, opened_date INTEGER, notes TEXT)''');
}

Future<CoffeeRepository> _upgrade(String path, {int legacyGrindMax = 13}) async {
  final repo = CoffeeRepository(
      await AppDatabase.open(databaseFactoryFfi, path, legacyGrindMax: legacyGrindMax));
  addTearDown(() async {
    if (repo.db.isOpen) await repo.close();
  });
  return repo;
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('a new database is at the current version with foreign keys on', () async {
    final repo = await openTestRepo();
    expect(await repo.db.getVersion(), AppDatabase.schemaVersion);
    final fk = await repo.db.rawQuery('PRAGMA foreign_keys');
    expect(fk.first.values.first, 1);
  });

  test('v1 database upgrades: brew settings become Magnifica recipes', () async {
    final path = tempDbPath('v1');
    final v1 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            await createCoreTablesV9(db);
            await db.execute('''CREATE TABLE brew_settings (
              id INTEGER PRIMARY KEY AUTOINCREMENT, coffee_id INTEGER NOT NULL,
              drink_type TEXT NOT NULL, temperature INTEGER NOT NULL,
              coffee_amount INTEGER NOT NULL, grind_level INTEGER NOT NULL,
              volume_ml INTEGER, notes TEXT, rating REAL, UNIQUE(coffee_id, drink_type))''');
            await db.insert('coffees', {
              'id': 1, 'name': 'Legacy', 'form': 'wholeBean', 'composition': 'singleOrigin',
              'created_at': 0, 'updated_at': 0,
            });
            await db.insert('brew_settings', {
              'coffee_id': 1, 'drink_type': 'espresso', 'temperature': 3,
              'coffee_amount': 2, 'grind_level': 9, 'rating': 4.5,
            });
          },
        ));
    await v1.close();

    final upgraded = await _upgrade(path, legacyGrindMax: 9);
    expect(await upgraded.db.getVersion(), AppDatabase.schemaVersion);
    final equipment = await upgraded.listEquipment();
    expect(equipment.single.name, 'Magnifica Start');
    expect(equipment.single.param('grind')!.max, 9);
    expect(equipment.single.drinkVolumes['Espresso'], 40);
    final r = (await upgraded.getDetail(1))!.recipes.single;
    expect(r.drink, 'Espresso');
    expect(r.values, {'temperature': 3, 'strength': 2, 'grind': 9});
    expect(r.rating, 4.5);
    final tables = await upgraded.db
        .rawQuery("SELECT name FROM sqlite_master WHERE name = 'brew_settings'");
    expect(tables, isEmpty);
  });

  test('v2 databases upgrade with standard defaults', () async {
    final path = tempDbPath('v2');
    final v2 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, _) async {
            await createCoreTablesV9(db);
            await createEquipmentTablesV9(db);
            // v2 had no defaults column: rebuild the table without it.
            await db.execute('DROP TABLE recipes');
            await db.execute('DROP TABLE equipment');
            await db.execute('''CREATE TABLE equipment (
              id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, type TEXT NOT NULL,
              grinder TEXT, notes TEXT, params_json TEXT NOT NULL, drinks_json TEXT NOT NULL,
              position INTEGER NOT NULL DEFAULT 0)''');
            await db.execute('''CREATE TABLE recipes (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              coffee_id INTEGER NOT NULL REFERENCES coffees(id) ON DELETE CASCADE,
              equipment_id INTEGER NOT NULL REFERENCES equipment(id) ON DELETE CASCADE,
              drink TEXT NOT NULL, name TEXT, values_json TEXT NOT NULL, notes TEXT,
              rating REAL, is_favorite INTEGER NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL)''');
            await _createV3Purchases(db);
            final row = magnificaStartPreset().toRow()
              ..remove('defaults_json')
              ..remove('uuid');
            await db.insert('equipment', row);
          },
        ));
    await v2.close();

    final repo = await _upgrade(path);
    final e = (await repo.listEquipment()).single;
    expect(e.drinkVolumes['Long'], 90);
    // v2 → v4 also gets the finished_date column.
    final id = await repo.saveCoffee(Coffee(name: 'X'));
    await repo.savePurchase(Purchase(coffeeId: id, finishedDate: DateTime(2026)));
    expect((await repo.getDetail(id))!.purchases.single.isFinished, isTrue);
  });

  test('v3 databases upgrade: purchases can be finished, data is kept', () async {
    final path = tempDbPath('v3');
    final v3 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (db, _) async {
            await createCoreTablesV9(db);
            await createEquipmentTablesV9(db);
            await _createV3Purchases(db);
            await db.insert('coffees', {
              'id': 1, 'name': 'Kept', 'form': 'wholeBean', 'composition': 'singleOrigin',
              'created_at': 0, 'updated_at': 0,
            });
            await db.insert('purchases', {'coffee_id': 1, 'date': 0, 'price': 9.5});
          },
        ));
    await v3.close();

    final repo = await _upgrade(path);
    expect(await repo.db.getVersion(), AppDatabase.schemaVersion);
    final cols = await repo.db.rawQuery('PRAGMA table_info(purchases)');
    expect(cols.map((c) => c['name']), contains('finished_date'));

    final p = (await repo.getDetail(1))!.purchases.single;
    expect(p.price, 9.5);
    expect(p.isFinished, isFalse);
    await repo.savePurchase(p..finishedDate = DateTime(2026, 2));
    expect(await repo.search(const CoffeeFilter(shelf: ShelfView.atHome)), isEmpty);
  });

  test('v5 databases upgrade: farm, altitude and variety move to the first origin', () async {
    final path = tempDbPath('v5');
    final v5 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 5,
          onCreate: (db, _) async {
            await createCoreTablesV9(db);
            await createEquipmentTablesV9(db);
            // coffee_origins as it was before v6.
            await db.execute('DROP TABLE coffee_origins');
            await db.execute('''CREATE TABLE coffee_origins (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              coffee_id INTEGER NOT NULL REFERENCES coffees(id) ON DELETE CASCADE,
              country_code TEXT NOT NULL, region TEXT, position INTEGER NOT NULL DEFAULT 0)''');
            Map<String, Object?> coffee(int id, String name) => {
                  'id': id, 'name': name, 'form': 'wholeBean', 'composition': 'singleOrigin',
                  'producer': 'Farm $id', 'altitude_min': 1700, 'altitude_max': 1900,
                  'varieties': 'Caturra', 'harvest': '2025', 'process': 'washed',
                  'created_at': 0, 'updated_at': 0,
                };
            await db.insert('coffees', coffee(1, 'Single'));
            await db.insert('coffees', coffee(2, 'Blend')..['composition'] = 'blend');
            await db.insert('coffees', coffee(3, 'Unknown origin'));
            await db.insert('coffee_origins',
                {'coffee_id': 1, 'country_code': 'CO', 'region': 'Huila', 'position': 0});
            await db.insert('coffee_origins', {'coffee_id': 2, 'country_code': 'ET', 'position': 1});
            await db.insert('coffee_origins', {'coffee_id': 2, 'country_code': 'BR', 'position': 0});
          },
        ));
    await v5.close();

    final repo = await _upgrade(path);
    expect(await repo.db.getVersion(), AppDatabase.schemaVersion);

    final single = (await repo.getCoffee(1))!;
    final o = single.origins.single;
    expect([o.region, o.producer, o.altitudeMin, o.altitudeMax, o.varieties, o.harvest, o.process],
        ['Huila', 'Farm 1', 1700, 1900, ['Caturra'], '2025', ProcessMethod.washed]);

    final blend = (await repo.getCoffee(2))!;
    expect(blend.origins.map((o) => o.countryCode), ['BR', 'ET']);
    expect(blend.origins.first.producer, 'Farm 2');
    // Only the process described the whole blend: it goes to every origin.
    expect(blend.origins.map((o) => o.process), [ProcessMethod.washed, ProcessMethod.washed]);
    expect(blend.origins.last.producer, isNull);

    // No component: its details go to one without a country.
    final unknown = (await repo.getCoffee(3))!.origins.single;
    expect(unknown.countryCode, isNull);
    expect([unknown.producer, unknown.altitudeMin, unknown.altitudeMax, unknown.varieties,
        unknown.harvest, unknown.process],
        ['Farm 3', 1700, 1900, ['Caturra'], '2025', ProcessMethod.washed]);

  });

  test('v6 databases upgrade: the harvest joins the details already on the origin', () async {
    final path = tempDbPath('v6');
    final v6 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 6,
          onCreate: (db, _) async {
            await createCoreTablesV9(db);
            await createEquipmentTablesV9(db);
            // coffee_origins as it was in v6 (no harvest).
            await db.execute('DROP TABLE coffee_origins');
            await db.execute('''CREATE TABLE coffee_origins (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              coffee_id INTEGER NOT NULL REFERENCES coffees(id) ON DELETE CASCADE,
              country_code TEXT NOT NULL, region TEXT, producer TEXT, altitude_min INTEGER,
              altitude_max INTEGER, varieties TEXT, percent INTEGER,
              position INTEGER NOT NULL DEFAULT 0)''');
            await db.insert('coffees', {
              'id': 1, 'name': 'Duo', 'form': 'wholeBean', 'composition': 'blend',
              'harvest': '2025', 'created_at': 0, 'updated_at': 0,
            });
            await db.insert('coffee_origins', {
              'coffee_id': 1, 'country_code': 'CO', 'producer': 'El Paraíso',
              'altitude_min': 1800, 'altitude_max': 1800, 'percent': 60, 'position': 0,
            });
            await db.insert('coffee_origins',
                {'coffee_id': 1, 'country_code': 'ET', 'producer': 'Hambela', 'position': 1});
          },
        ));
    await v6.close();

    final repo = await _upgrade(path);
    expect(await repo.db.getVersion(), AppDatabase.schemaVersion);
    final c = (await repo.getCoffee(1))!;
    final first = c.origins.first;
    expect([first.producer, first.altitudeMin, first.percent, first.harvest],
        ['El Paraíso', 1800, 60, '2025']);
    expect(c.origins.last.harvest, isNull);
  });

  test('v7 databases upgrade: the process goes to every origin without one', () async {
    final path = tempDbPath('v7');
    final v7 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 7,
          onCreate: (db, _) async {
            await createCoreTablesV9(db);
            await createEquipmentTablesV9(db);
            // coffee_origins as it was in v7 (no process).
            await db.execute('DROP TABLE coffee_origins');
            await db.execute('''CREATE TABLE coffee_origins (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              coffee_id INTEGER NOT NULL REFERENCES coffees(id) ON DELETE CASCADE,
              country_code TEXT NOT NULL, region TEXT, producer TEXT, altitude_min INTEGER,
              altitude_max INTEGER, varieties TEXT, harvest TEXT, percent INTEGER,
              position INTEGER NOT NULL DEFAULT 0)''');
            Map<String, Object?> coffee(int id, String process) => {
                  'id': id, 'name': 'C$id', 'form': 'wholeBean', 'composition': 'blend',
                  'process': process, 'created_at': 0, 'updated_at': 0,
                };
            await db.insert('coffees', coffee(1, 'washed'));
            await db.insert('coffees', coffee(2, 'natural'));
            await db.insert('coffee_origins',
                {'coffee_id': 1, 'country_code': 'CO', 'producer': 'Farm', 'position': 0});
            await db.insert('coffee_origins', {'coffee_id': 1, 'country_code': 'PE', 'position': 1});
          },
        ));
    await v7.close();

    final repo = await _upgrade(path);
    expect(await repo.db.getVersion(), AppDatabase.schemaVersion);
    final blend = (await repo.getCoffee(1))!;
    expect(blend.origins.map((o) => o.process), [ProcessMethod.washed, ProcessMethod.washed]);
    expect(blend.origins.first.producer, 'Farm');
    // Without components the process goes to one without a country.
    final alone = (await repo.getCoffee(2))!.origins.single;
    expect([alone.countryCode, alone.process], [null, ProcessMethod.natural]);
    expect((await repo.getCoffee(1))!.processLabel, 'Washed');
  });

  test('v8 databases upgrade: an empty wishlist is created, data kept', () async {
    final path = tempDbPath('v8');
    final v8 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 8,
          onCreate: (db, _) async {
            await createCoreTablesV9(db);
            await createEquipmentTablesV9(db);
            await db.insert('coffees', {
              'id': 1, 'name': 'Kept', 'form': 'wholeBean', 'composition': 'singleOrigin',
              'created_at': 0, 'updated_at': 0,
            });
          },
        ));
    await v8.close();

    final repo = await _upgrade(path);
    expect(await repo.db.getVersion(), AppDatabase.schemaVersion);
    expect((await repo.getCoffee(1))!.name, 'Kept');
    expect(await repo.wishlist(), isEmpty);
    await repo.addToWishlist(1);
    expect(await repo.isWishlisted(1), isTrue);
  });

  group('v9 → v10', () {
    /// A v9 database with a bit of everything, at [path].
    Future<void> makeV9(String path, {bool orphanPurchase = false}) async {
      final db = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(
            version: 9,
            onCreate: (db, _) async {
              await createCoreTablesV9(db);
              await createEquipmentTablesV9(db);
              await createWishlistTableV9(db);
              Map<String, Object?> coffee(int id, String name, {Map<String, Object?> more = const {}}) =>
                  {
                    'id': id, 'name': name, 'form': 'wholeBean', 'composition': 'singleOrigin',
                    'created_at': 1000 * id, 'updated_at': 1000 * id, ...more,
                  };
              // 1: single origin with a component, a photo, a barcode and a varieties text.
              await db.insert('coffees', coffee(1, 'Huila', more: {
                'photo_path': '/p/huila.jpg', 'barcode': '8410091000000', 'roaster': 'Nomad',
                'rating': 4.5, 'form': 'ground',
              }));
              await db.insert('coffee_origins', {
                'coffee_id': 1, 'country_code': 'CO', 'region': 'Huila', 'varieties': 'Bourbon, Caturra',
                'process': 'washed', 'producer': 'Coop', 'position': 0,
              });
              // 2: no components but loose details (as v9 allows).
              await db.insert('coffees', coffee(2, 'Loose', more: {
                'process': 'natural', 'producer': 'Farm', 'varieties': 'SL28 and SL34',
                'altitude_min': 1700, 'altitude_max': 1900, 'harvest': '2025',
              }));
              // 3: a blend of two components.
              await db.insert('coffees', coffee(3, 'Blend', more: {'composition': 'blend'}));
              await db.insert('coffee_origins',
                  {'coffee_id': 3, 'country_code': 'BR', 'percent': 60, 'position': 0});
              await db.insert('coffee_origins',
                  {'coffee_id': 3, 'country_code': 'ET', 'percent': 40, 'position': 1});
              // 4: nothing else.
              await db.insert('coffees', coffee(4, 'Plain'));
              // Purchases, with and without weight.
              await db.insert('purchases',
                  {'id': 10, 'coffee_id': 1, 'date': 100, 'price': 12.0, 'weight_g': 250});
              await db.insert('purchases',
                  {'id': 11, 'coffee_id': 1, 'date': 200, 'price': 20.0, 'weight_g': 1000});
              await db.insert('purchases', {'id': 12, 'coffee_id': 1, 'date': 300, 'price': 9.0});
              await db.insert('purchases', {'id': 13, 'coffee_id': 3, 'date': 100});
              if (orphanPurchase) {
                await db.insert('purchases', {'id': 99, 'coffee_id': 777, 'date': 1});
              }
              final eq = magnificaStartPreset().toRow()..remove('uuid')..['id'] = 1;
              await db.insert('equipment', eq);
              await db.insert('recipes', {
                'id': 20, 'coffee_id': 1, 'equipment_id': 1, 'drink': 'Espresso',
                'values_json': '{}', 'updated_at': 5,
              });
              await db.insert('recipes', {
                'id': 21, 'coffee_id': 3, 'equipment_id': 1, 'drink': 'Long',
                'values_json': '{}', 'updated_at': 6,
              });
              await db.insert('wishlist', {'coffee_id': 4, 'added_at': 7});
              await db.insert('wishlist', {'catalog_id': 'cat-1', 'added_at': 8});
            },
          ));
      await db.close();
    }

    Future<int> count(CoffeeRepository repo, String table) async => Sqflite.firstIntValue(
        await repo.db.rawQuery('SELECT COUNT(*) FROM $table'))!;

    test('a full v9 library migrates without losing anything', () async {
      final path = tempDbPath('v9full');
      await makeV9(path);
      final repo = await _upgrade(path);
      expect(await repo.db.getVersion(), AppDatabase.schemaVersion);

      // The same rows, with the same ids, in every table that hangs from coffees.
      expect(await count(repo, 'coffees'), 4);
      expect(await count(repo, 'purchases'), 4);
      expect(await count(repo, 'recipes'), 2);
      expect(await count(repo, 'equipment'), 1);
      expect(await count(repo, 'wishlist'), 2);
      expect(await count(repo, 'coffee_origins'), 4); // 1 + 1 (loose) + 2
      expect(await count(repo, 'coffee_packages'), 4);
      expect(
          (await repo.db.query('coffees', columns: ['id'], orderBy: 'id')).map((r) => r['id']),
          [1, 2, 3, 4]);
      expect((await repo.db.query('recipes', orderBy: 'id')).map((r) => r['coffee_id']), [1, 3]);
      expect(await repo.wishlist(), hasLength(1));
      expect((await repo.db.query('wishlist', where: 'catalog_id IS NOT NULL')), hasLength(1));

      // Photo, rating and roaster stay.
      final huila = (await repo.getCoffee(1))!;
      expect([huila.photoPath, huila.rating, huila.roaster], ['/p/huila.jpg', 4.5, 'Nomad']);
      // The format: form and barcode of the coffee, weight of the latest bag with one.
      expect(huila.packages.single.form, CoffeeForm.ground);
      expect(huila.packages.single.barcode, '8410091000000');
      expect(huila.packages.single.weightG, 1000);
      expect(huila.varietiesLabel, 'Bourbon, Caturra');
      expect((await repo.getCoffee(4))!.packages.single.weightG, isNull);
      expect((await repo.findByBarcode('8410091000000')).single.id, 1);

      final loose = (await repo.getCoffee(2))!.origins.single;
      expect(loose.countryCode, isNull);
      expect([loose.process, loose.producer, loose.altitudeMin, loose.harvest, loose.varieties],
          [ProcessMethod.natural, 'Farm', 1700, '2025', ['SL28', 'SL34']]);
      expect((await repo.getCoffee(3))!.origins.map((o) => o.percent), [60, 40]);
      expect((await repo.getCoffee(4))!.origins, isEmpty);

      // Every row of a table with a uuid has its own, a v7 one.
      for (final table in ['coffees', 'purchases', 'equipment', 'recipes', 'wishlist']) {
        final uuids = [
          for (final r in await repo.db.query(table, columns: ['uuid'])) r['uuid'] as String?,
        ];
        expect(uuids.every((u) => u != null && isUuidV7(u)), isTrue, reason: table);
        expect(uuids.toSet(), hasLength(uuids.length), reason: table);
      }
      expect(
          (await repo.db.query('coffees', columns: ['catalog_status'])).map((r) => r['catalog_status']),
          everyElement('personal'));

      // Keys are on after opening, and nothing points nowhere.
      expect((await repo.db.rawQuery('PRAGMA foreign_keys')).first.values.first, 1);
      expect(await repo.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    });

    test('rebuilding coffees does not cascade-delete purchases, recipes or the wishlist',
        () async {
      // The whole point of switching foreign keys on only after the upgrade.
      final path = tempDbPath('v9cascade');
      await makeV9(path);
      final repo = await _upgrade(path);
      expect(await count(repo, 'purchases'), 4);
      expect(await count(repo, 'recipes'), 2);
      expect(await count(repo, 'wishlist'), 2);
      // Foreign keys work afterwards: deleting a coffee takes its children.
      await repo.deleteCoffee(1);
      expect(await count(repo, 'purchases'), 1);
      expect(await count(repo, 'recipes'), 1);
      expect(await count(repo, 'coffee_packages'), 3);
    });

    test('a failed upgrade leaves the v9 database as it was', () async {
      final path = tempDbPath('v9fail');
      await makeV9(path, orphanPurchase: true); // points at a coffee that does not exist
      await expectLater(
          AppDatabase.open(databaseFactoryFfi, path), throwsA(anything));

      final db = await databaseFactoryFfi.openDatabase(path);
      addTearDown(db.close);
      expect(await db.getVersion(), 9);
      expect(Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM coffees')), 4);
      expect(Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM purchases')), 5);
      final columns = (await db.rawQuery('PRAGMA table_info(coffees)')).map((c) => c['name']);
      expect(columns, containsAll(['barcode', 'form', 'process']));
      expect(columns, isNot(contains('uuid')));
      expect(
          await db.rawQuery("SELECT name FROM sqlite_master WHERE name LIKE '%_new' "
              "OR name = 'coffee_packages'"),
          isEmpty);
    });

    /// Columns (name, type, not null, default) and indexes of every table.
    Future<Map<String, Object>> schemaOf(Database db) async {
      final out = <String, Object>{};
      final tables = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' "
          'ORDER BY name');
      for (final t in tables) {
        final name = t['name'] as String;
        final columns = [
          for (final c in await db.rawQuery('PRAGMA table_info($name)'))
            '${c['name']}|${c['type']}|${c['notnull']}|${c['dflt_value']}|${c['pk']}',
        ]..sort();
        final indexes = [
          for (final i in await db.rawQuery('PRAGMA index_list($name)'))
            '${i['name']}|${i['unique']}|'
                '${[for (final c in await db.rawQuery("PRAGMA index_info('${i['name']}')")) c['name']]}',
        ]..sort();
        final fks = [
          for (final f in await db.rawQuery('PRAGMA foreign_key_list($name)'))
            '${f['from']}->${f['table']}.${f['to']} ${f['on_delete']}',
        ]..sort();
        out[name] = {'columns': columns, 'indexes': indexes, 'foreign keys': fks};
      }
      return out;
    }

    test('a new database and a migrated v9 one have the same tables, columns and indexes',
        () async {
      final path = tempDbPath('v9same');
      await makeV9(path);
      final migrated = await _upgrade(path);
      final fresh = await openTestRepo(separate: true);
      final a = await schemaOf(fresh.db), b = await schemaOf(migrated.db);
      expect(b.keys, a.keys);
      for (final table in a.keys) {
        expect(b[table], a[table], reason: table);
      }
      expect(a.keys, containsAll(['coffees', 'coffee_origins', 'coffee_packages', 'wishlist']));
    });

    test('a new database has the v10 tables and indexes', () async {
      final repo = await openTestRepo();
      final coffeeColumns =
          (await repo.db.rawQuery('PRAGMA table_info(coffees)')).map((c) => c['name']).toSet();
      expect(coffeeColumns, containsAll([
        'uuid', 'edition', 'limited_edition', 'discontinued', 'description', 'product_url',
        'importer', 'decaf_method', 'certifications', 'catalog_id', 'catalog_status',
        'catalog_snapshot', 'catalog_updated_at', 'catalog_notice_shown',
      ]));
      for (final gone in ['barcode', 'form', 'process', 'producer', 'harvest', 'varieties',
          'altitude_min', 'altitude_max']) {
        expect(coffeeColumns, isNot(contains(gone)), reason: gone);
      }
      // The status can only be one of the four.
      expect(
          () => repo.db.insert('coffees', {
                'uuid': newUuidV7(), 'name': 'X', 'composition': 'blend',
                'catalog_status': 'rejected', 'created_at': 0, 'updated_at': 0,
              }),
          throwsA(isA<DatabaseException>()));
      // Two rows cannot share a uuid.
      final id = await repo.saveCoffee(Coffee(name: 'A'));
      final uuid = (await repo.getCoffee(id))!.uuid;
      expect(
          () => repo.db.insert('coffees', {
                'uuid': uuid, 'name': 'B', 'composition': 'blend', 'created_at': 0,
                'updated_at': 0,
              }),
          throwsA(isA<DatabaseException>()));
      // But the same catalog coffee can be linked twice.
      await repo.saveCoffee(Coffee(name: 'C', catalogId: 'x'));
      await repo.saveCoffee(Coffee(name: 'D', catalogId: 'x'));
    });

    test('every older version reaches v10 with its data', () async {
      // v8: the oldest one with wishlist-less coffees and a barcode.
      final path = tempDbPath('v8barcode');
      final db = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(
            version: 8,
            onCreate: (db, _) async {
              await createCoreTablesV9(db);
              await createEquipmentTablesV9(db);
              await db.insert('coffees', {
                'id': 1, 'name': 'Old', 'form': 'ground', 'barcode': '123',
                'composition': 'singleOrigin', 'created_at': 0, 'updated_at': 0,
              });
              await db.insert('purchases', {'coffee_id': 1, 'date': 0, 'weight_g': 500});
            },
          ));
      await db.close();
      final repo = await _upgrade(path);
      expect(await repo.db.getVersion(), AppDatabase.schemaVersion);
      final c = (await repo.findByBarcode('123')).single;
      expect(c.packages.single.label, 'Ground · 500 g');
      expect(await count(repo, 'purchases'), 1);
    });

    test('a database already at v10 is not touched', () async {
      final path = tempDbPath('v10again');
      final first = await _upgrade(path);
      final id = await first.saveCoffee(Coffee(name: 'Stays', origins: [Origin(countryCode: 'KE')]));
      final uuid = (await first.getCoffee(id))!.uuid;
      await first.close();
      final again = await _upgrade(path);
      expect((await again.getCoffee(id))!.uuid, uuid);
    });
  });

  test('v10 databases upgrade: the wishlist can keep a catalog entry', () async {
    final path = tempDbPath('v10wish');
    final v10 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 10,
          onCreate: (db, _) async {
            await createCoreTables(db);
            await createEquipmentTables(db);
            await createWishlistTableV9(db);
            await db.execute('ALTER TABLE wishlist ADD COLUMN uuid TEXT');
            await db.insert('wishlist', {'uuid': 'u1', 'catalog_id': 'cat-1', 'added_at': 8});
          },
        ));
    await v10.close();

    final repo = await _upgrade(path);
    expect(await repo.db.getVersion(), AppDatabase.schemaVersion);
    final row = (await repo.db.query('wishlist')).single;
    expect(row['catalog_id'], 'cat-1');
    expect(row.containsKey('catalog_snapshot'), isTrue);
    expect(row['catalog_snapshot'], isNull);
  });

  test('v11 databases upgrade: the whole library waits to be uploaded', () async {
    final path = tempDbPath('v11full');
    final v11 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 11,
          onCreate: (db, _) async {
            await createCoreTables(db);
            await createEquipmentTables(db);
            await createWishlistTable(db);
            for (final id in [1, 2]) {
              await db.insert('coffees', {
                'id': id, 'uuid': 'c$id', 'name': 'C$id', 'composition': 'singleOrigin',
                'created_at': 0, 'updated_at': 0,
              });
              await db.insert('coffee_origins', {'coffee_id': id, 'country_code': 'KE'});
              await db.insert('coffee_packages', {'coffee_id': id, 'form': 'wholeBean'});
            }
            await db.insert('purchases', {'coffee_id': 1, 'uuid': 'p1', 'date': 0});
            // The column allows no uuid: the upgrade gives it one.
            await db.insert('purchases', {'coffee_id': 2, 'date': 0});
            await db.insert('equipment', magnificaStartPreset().toRow()
              ..['id'] = 1
              ..['uuid'] = 'e1');
            await db.insert('recipes', {
              'coffee_id': 1, 'equipment_id': 1, 'uuid': 'r1', 'drink': 'Espresso',
              'values_json': '{}', 'updated_at': 0,
            });
            await db.insert('wishlist', {'uuid': 'w1', 'coffee_id': 2, 'added_at': 0});
            await db.insert('wishlist', {'uuid': 'w2', 'catalog_id': 'cat-1', 'added_at': 1});
          },
        ));
    await v11.close();

    final repo = await _upgrade(path);
    expect(await repo.db.getVersion(), AppDatabase.schemaVersion);
    final added = (await repo.db.query('purchases', where: "uuid != 'p1'")).single['uuid'];
    expect(isUuidV7(added as String), isTrue);
    final outbox = await repo.db.query('sync_outbox');
    expect(outbox.map((r) => r['deleted']), everyElement(0));
    expect(
      [for (final r in outbox) '${r['kind']} ${r['uuid']}']..sort(),
      [
        'coffee c1', 'coffee c2', 'equipment e1', 'purchase $added', 'purchase p1',
        'recipe r1', 'settings account', 'wishlist w1', 'wishlist w2',
      ]..sort(),
    );
    expect((await repo.db.query('sync_meta')).map((r) => (r['key'], r['value'])),
        [('applying', '0')]);
    // The triggers work after the upgrade too.
    await repo.db.delete('sync_outbox');
    await repo.deleteCoffee(1);
    expect((await repo.db.query('sync_outbox')).map((r) => r['deleted']), everyElement(1));
    expect(await repo.db.query('sync_outbox'), hasLength(3));
  });

  group('wishlist table', () {
    late CoffeeRepository repo;
    late int id;
    setUp(() async {
      repo = await openTestRepo();
      id = await repo.saveCoffee(Coffee(name: 'A'));
    });

    test('a coffee can be on it only once', () async {
      await repo.db.insert('wishlist', {'coffee_id': id, 'added_at': 0});
      expect(() => repo.db.insert('wishlist', {'coffee_id': id, 'added_at': 1}),
          throwsA(isA<DatabaseException>()));
    });

    test('a catalog coffee can be on it only once', () async {
      await repo.db.insert('wishlist', {'catalog_id': 'c1', 'added_at': 0});
      expect(() => repo.db.insert('wishlist', {'catalog_id': 'c1', 'added_at': 1}),
          throwsA(isA<DatabaseException>()));
    });

    test('a row must point to a library or a catalog coffee', () async {
      expect(() => repo.db.insert('wishlist', {'added_at': 0}),
          throwsA(isA<DatabaseException>()));
    });

    test('a row cannot point to a missing coffee', () async {
      expect(() => repo.db.insert('wishlist', {'coffee_id': 999, 'added_at': 0}),
          throwsA(isA<DatabaseException>()));
    });

    test('deleting the coffee deletes its row', () async {
      await repo.addToWishlist(id);
      await repo.deleteCoffee(id);
      expect(await repo.db.query('wishlist'), isEmpty);
    });
  });

  group('legacy brew settings', () {
    test('a v1 row becomes a recipe row', () {
      final row = legacyBrewToRecipeRow({
        'coffee_id': 7, 'drink_type': 'americano', 'temperature': 1, 'coffee_amount': 3,
        'grind_level': 6, 'volume_ml': 150, 'notes': 'n', 'rating': 4,
      }, 2)!;
      final r = Recipe.fromRow(row);
      expect(r.coffeeId, 7);
      expect(r.equipmentId, 2);
      expect(r.drink, 'Americano');
      expect(r.values, {'temperature': 1, 'strength': 3, 'grind': 6, 'volume': 150});
      expect(r.notes, 'n');
      expect(r.rating, 4);
    });

    test('coffee id can be remapped; missing values are left out', () {
      final r = Recipe.fromRow(legacyBrewToRecipeRow(
          {'coffee_id': 7, 'drink_type': 'long', 'grind_level': 6}, 2, coffeeId: 70)!);
      expect(r.coffeeId, 70);
      expect(r.drink, 'Long');
      expect(r.values, {'grind': 6});
    });

    test('unknown drinks become Espresso; rows without coffee are skipped', () {
      expect(Recipe.fromRow(legacyBrewToRecipeRow(
              {'coffee_id': 1, 'drink_type': 'cappuccino'}, 1)!).drink,
          'Espresso');
      expect(legacyBrewToRecipeRow({'drink_type': 'espresso'}, 1), isNull);
    });

    test('filling standard volumes leaves customised equipment alone', () async {
      final repo = await openTestRepo();
      final custom = magnificaStartPreset()..drinkVolumes = {'Espresso': 30};
      final bare = magnificaStartPreset()
        ..name = 'Bare'
        ..drinkVolumes = {};
      final customId = await repo.saveEquipment(custom);
      final bareId = await repo.saveEquipment(bare);
      await fillStandardVolumes(repo.db);
      expect((await repo.getEquipment(customId))!.drinkVolumes, {'Espresso': 30});
      expect((await repo.getEquipment(bareId))!.drinkVolumes, {
        'Espresso': 40, 'Coffee with milk': 40, 'Long': 90, 'Filter style': 120, 'Americano': 150,
      });
    });

    test('v5 keeps only the volume of each drink; recipes are untouched', () async {
      final repo = await openTestRepo();
      final m = magnificaStartPreset();
      final id = await repo.saveEquipment(m);
      final coffee = await repo.saveCoffee(Coffee(name: 'Kept'));
      await repo.saveRecipe(Recipe(
          coffeeId: coffee, equipmentId: id, drink: 'Espresso',
          values: {'temperature': 3, 'volume': 35}));
      // Old v4 shape: every default value per drink.
      await repo.db.update('equipment', {
        'defaults_json': jsonEncode({
          'Espresso': {'temperature': 2, 'strength': 2, 'volume': 45},
          'Long': {'temperature': 2},
        }),
      }, where: 'id = ?', whereArgs: [id]);
      await keepOnlyDrinkVolumes(repo.db);
      final row = (await repo.db.query('equipment', where: 'id = ?', whereArgs: [id])).single;
      expect(jsonDecode(row['defaults_json'] as String), {'Espresso': 45});
      expect((await repo.getDetail(coffee))!.recipes.single.values,
          {'temperature': 3, 'volume': 35});
    });

    test('migrating without a brew_settings table does nothing', () async {
      final repo = await openTestRepo();
      await migrateBrewSettingsTable(repo.db);
      expect(await repo.listEquipment(), isEmpty);
    });
  });
}
