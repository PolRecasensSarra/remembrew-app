import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/legacy_migration.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/equipment.dart';
import 'package:remembrew/domain/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
            await AppDatabase.createCoreTables(db);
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
            await AppDatabase.createCoreTables(db);
            await AppDatabase.createEquipmentTables(db);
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
            final row = magnificaStartPreset().toRow()..remove('defaults_json');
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
            await AppDatabase.createCoreTables(db);
            await AppDatabase.createEquipmentTables(db);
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
            await AppDatabase.createCoreTables(db);
            await AppDatabase.createEquipmentTables(db);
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
    expect(single.producer, isNull);
    final o = single.origins.single;
    expect([o.region, o.producer, o.altitudeMin, o.altitudeMax, o.varieties, o.harvest, o.process],
        ['Huila', 'Farm 1', 1700, 1900, 'Caturra', '2025', ProcessMethod.washed]);
    expect(single.process, isNull);

    final blend = (await repo.getCoffee(2))!;
    expect(blend.origins.map((o) => o.countryCode), ['BR', 'ET']);
    expect(blend.origins.first.producer, 'Farm 2');
    // Only the process described the whole blend: it goes to every origin.
    expect(blend.origins.map((o) => o.process), [ProcessMethod.washed, ProcessMethod.washed]);
    expect(blend.origins.last.producer, isNull);

    final unknown = (await repo.getCoffee(3))!;
    expect([unknown.producer, unknown.altitudeMin, unknown.varieties, unknown.harvest,
        unknown.process], ['Farm 3', 1700, 'Caturra', '2025', ProcessMethod.washed]);
    expect(unknown.origins, isEmpty);

    // Running it again changes nothing.
    await moveOriginDetails(repo.db);
    final again = (await repo.getCoffee(2))!;
    expect(again.origins.last.producer, isNull);
    expect(again.origins.map((o) => o.process), [ProcessMethod.washed, ProcessMethod.washed]);
  });

  test('v6 databases upgrade: the harvest joins the details already on the origin', () async {
    final path = tempDbPath('v6');
    final v6 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 6,
          onCreate: (db, _) async {
            await AppDatabase.createCoreTables(db);
            await AppDatabase.createEquipmentTables(db);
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
    expect(c.harvest, isNull);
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
            await AppDatabase.createCoreTables(db);
            await AppDatabase.createEquipmentTables(db);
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
    expect(blend.process, isNull);
    expect(blend.origins.map((o) => o.process), [ProcessMethod.washed, ProcessMethod.washed]);
    expect(blend.origins.first.producer, 'Farm');
    // Without origins the coffee keeps its process.
    expect((await repo.getCoffee(2))!.process, ProcessMethod.natural);

    await moveOriginDetails(repo.db);
    expect((await repo.getCoffee(1))!.processLabel, 'Washed');
  });

  test('v8 databases upgrade: an empty wishlist is created, data kept', () async {
    final path = tempDbPath('v8');
    final v8 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 8,
          onCreate: (db, _) async {
            await AppDatabase.createCoreTables(db);
            await AppDatabase.createEquipmentTables(db);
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
