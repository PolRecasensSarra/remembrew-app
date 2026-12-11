import 'package:sqflite/sqflite.dart';

/// The schema as it was at version 9. Frozen: the upgrade steps of the old
/// versions and the tests that build old databases use these, so they must
/// not change. New databases use `schema.dart`.

Future<void> addColumnIfMissing(
    DatabaseExecutor db, String table, String column, String type) async {
  final cols = await db.rawQuery('PRAGMA table_info($table)');
  if (cols.any((c) => c['name'] == column)) return;
  await db.execute('ALTER TABLE $table ADD COLUMN $column $type');
}

/// Tables shared by every schema version up to v9 (coffees, origins, purchases).
Future<void> createCoreTablesV9(DatabaseExecutor db) async {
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


/// Coffees saved to buy later. An entry points either to a library coffee
/// ([coffee_id]) or, once the shared Coffee DB exists, to a catalog coffee
/// that is not in the library ([catalog_id]). Each coffee appears once.
Future<void> createWishlistTableV9(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS wishlist (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      coffee_id INTEGER UNIQUE REFERENCES coffees(id) ON DELETE CASCADE,
      catalog_id TEXT UNIQUE,
      added_at INTEGER NOT NULL,
      CHECK (coffee_id IS NOT NULL OR catalog_id IS NOT NULL)
    )''');
}

Future<void> createEquipmentTablesV9(DatabaseExecutor db) async {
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
