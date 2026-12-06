import 'package:sqflite/sqflite.dart';

import '../legacy_migration.dart';

/// SQLite schema and opening logic. The [DatabaseFactory] is injectable so
/// tests can run against an in-memory FFI database.
class AppDatabase {
  /// v1: Magnifica-only brew_settings. v2: user equipment + recipes.
  /// v3: per-drink default values on equipment.
  /// v4: purchases can be marked as finished.
  /// v5: drinks on equipment keep only their volume (ml).
  /// v6: farm, altitude, varieties and blend share per origin.
  /// v7: harvest per origin.
  /// v8: process per origin.
  /// v9: wishlist.
  static const int schemaVersion = 9;
  static const String fileName = 'remembrew.db';

  /// [legacyGrindMax] is the grinder range the user had configured in v1;
  /// it is used when old Magnifica settings are migrated to equipment.
  static Future<Database> open(DatabaseFactory factory, String path,
      {int legacyGrindMax = 13}) {
    return factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          await createCoreTables(db);
          await createEquipmentTables(db);
          await createWishlistTable(db);
        },
        onUpgrade: (db, from, to) async {
          if (from < 2) {
            await createEquipmentTables(db);
            await migrateBrewSettingsTable(db, grindMax: legacyGrindMax);
          } else if (from < 3) {
            await db.execute(
                "ALTER TABLE equipment ADD COLUMN defaults_json TEXT NOT NULL DEFAULT '{}'");
            await fillStandardVolumes(db);
          }
          if (from < 4) {
            await _addColumnIfMissing(db, 'purchases', 'finished_date', 'INTEGER');
          }
          if (from < 5) await keepOnlyDrinkVolumes(db);
          if (from < 8) {
            for (final (col, type) in originDetailColumns) {
              await _addColumnIfMissing(db, 'coffee_origins', col, type);
            }
            await moveOriginDetails(db);
          }
          if (from < 9) await createWishlistTable(db);
        },
      ),
    );
  }

  /// Tables shared by every schema version (coffees, origins, purchases).
  static Future<void> createCoreTables(DatabaseExecutor db) async {
    final batch = db.batch();
    batch.execute('''
      CREATE TABLE coffees (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        roaster TEXT,
        barcode TEXT,
        form TEXT NOT NULL,
        photo_path TEXT,
        is_favorite INTEGER NOT NULL DEFAULT 0,
        is_specialty INTEGER NOT NULL DEFAULT 0,
        sca_score REAL,
        roast_level TEXT,
        process TEXT,
        altitude_min INTEGER,
        altitude_max INTEGER,
        varieties TEXT,
        species TEXT,
        arabica_percent INTEGER,
        composition TEXT NOT NULL,
        is_decaf INTEGER NOT NULL DEFAULT 0,
        producer TEXT,
        harvest TEXT,
        best_for TEXT,
        roaster_notes TEXT,
        rating REAL,
        aroma_tags TEXT,
        aroma_notes TEXT,
        flavor_tags TEXT,
        flavor_notes TEXT,
        acidity INTEGER,
        body INTEGER,
        sweetness INTEGER,
        bitterness INTEGER,
        aftertaste INTEGER,
        personal_notes TEXT,
        would_buy_again INTEGER,
        source_url TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )''');
    batch.execute('CREATE INDEX idx_coffees_barcode ON coffees(barcode)');
    batch.execute('''
      CREATE TABLE coffee_origins (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        coffee_id INTEGER NOT NULL REFERENCES coffees(id) ON DELETE CASCADE,
        country_code TEXT NOT NULL,
        region TEXT,
        producer TEXT,
        altitude_min INTEGER,
        altitude_max INTEGER,
        varieties TEXT,
        harvest TEXT,
        process TEXT,
        percent INTEGER,
        position INTEGER NOT NULL DEFAULT 0
      )''');
    batch.execute(
        'CREATE INDEX idx_origins_coffee ON coffee_origins(coffee_id)');
    batch.execute('''
      CREATE TABLE purchases (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        coffee_id INTEGER NOT NULL REFERENCES coffees(id) ON DELETE CASCADE,
        date INTEGER NOT NULL,
        price REAL,
        currency TEXT NOT NULL DEFAULT 'EUR',
        weight_g INTEGER,
        shop TEXT,
        roast_date INTEGER,
        opened_date INTEGER,
        finished_date INTEGER,
        notes TEXT
      )''');
    batch.execute('CREATE INDEX idx_purchases_coffee ON purchases(coffee_id)');
    await batch.commit(noResult: true);
  }

  /// Columns added to `coffee_origins` in v6 (harvest in v7, process in v8).
  static const originDetailColumns = [
    ('process', 'TEXT'),
    ('producer', 'TEXT'),
    ('altitude_min', 'INTEGER'),
    ('altitude_max', 'INTEGER'),
    ('varieties', 'TEXT'),
    ('harvest', 'TEXT'),
    ('percent', 'INTEGER'),
  ];

  static Future<void> _addColumnIfMissing(
      DatabaseExecutor db, String table, String column, String type) async {
    final cols = await db.rawQuery('PRAGMA table_info($table)');
    if (cols.any((c) => c['name'] == column)) return;
    await db.execute('ALTER TABLE $table ADD COLUMN $column $type');
  }

  /// Coffees saved to buy later. An entry points either to a library coffee
  /// ([coffee_id]) or, once the shared Coffee DB exists, to a catalog coffee
  /// that is not in the library ([catalog_id]). Each coffee appears once.
  static Future<void> createWishlistTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS wishlist (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        coffee_id INTEGER UNIQUE REFERENCES coffees(id) ON DELETE CASCADE,
        catalog_id TEXT UNIQUE,
        added_at INTEGER NOT NULL,
        CHECK (coffee_id IS NOT NULL OR catalog_id IS NOT NULL)
      )''');
  }

  static Future<void> createEquipmentTables(DatabaseExecutor db) async {
    final batch = db.batch();
    batch.execute('''
      CREATE TABLE equipment (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        grinder TEXT,
        notes TEXT,
        params_json TEXT NOT NULL,
        drinks_json TEXT NOT NULL,
        defaults_json TEXT NOT NULL DEFAULT '{}',
        position INTEGER NOT NULL DEFAULT 0
      )''');
    batch.execute('''
      CREATE TABLE recipes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        coffee_id INTEGER NOT NULL REFERENCES coffees(id) ON DELETE CASCADE,
        equipment_id INTEGER NOT NULL REFERENCES equipment(id) ON DELETE CASCADE,
        drink TEXT NOT NULL,
        name TEXT,
        values_json TEXT NOT NULL,
        notes TEXT,
        rating REAL,
        is_favorite INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )''');
    batch.execute('CREATE INDEX idx_recipes_coffee ON recipes(coffee_id)');
    batch.execute('CREATE INDEX idx_recipes_equipment ON recipes(equipment_id)');
    await batch.commit(noResult: true);
  }
}
