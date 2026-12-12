import 'package:sqflite/sqflite.dart';

/// The schema of the current version (v11). A new database is created in this
/// shape; an older one is brought to it by `AppDatabase.open`.

/// Columns of `coffees`, in order. The v10 rebuild and the conversion of old
/// backups use this list to keep only what the table has.
const coffeeColumnsV10 = [
  'id',
  'uuid',
  'name',
  'roaster',
  'edition',
  'limited_edition',
  'discontinued',
  'photo_path',
  'is_favorite',
  'is_specialty',
  'sca_score',
  'roast_level',
  'species',
  'arabica_percent',
  'composition',
  'is_decaf',
  'decaf_method',
  'best_for',
  'roaster_notes',
  'description',
  'product_url',
  'importer',
  'certifications',
  'rating',
  'aroma_tags',
  'aroma_notes',
  'flavor_tags',
  'flavor_notes',
  'acidity',
  'body',
  'sweetness',
  'bitterness',
  'aftertaste',
  'personal_notes',
  'would_buy_again',
  'source_url',
  'catalog_id',
  'catalog_status',
  'catalog_snapshot',
  'catalog_updated_at',
  'catalog_notice_shown',
  'created_at',
  'updated_at',
];

const originColumnsV10 = [
  'id',
  'coffee_id',
  'country_code',
  'region',
  'producer',
  'washing_station',
  'process',
  'process_detail',
  'altitude_min',
  'altitude_max',
  'varieties',
  'harvest',
  'percent',
  'position',
];

/// `coffees` (or [name], while the table is being rebuilt).
Future<void> createCoffeesTable(DatabaseExecutor db, {String name = 'coffees'}) =>
    db.execute('''
      CREATE TABLE $name (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL,
        name TEXT NOT NULL,
        roaster TEXT,
        edition TEXT,
        limited_edition INTEGER NOT NULL DEFAULT 0,
        discontinued INTEGER NOT NULL DEFAULT 0,
        photo_path TEXT,
        is_favorite INTEGER NOT NULL DEFAULT 0,
        is_specialty INTEGER NOT NULL DEFAULT 0,
        sca_score REAL,
        roast_level TEXT,
        species TEXT,
        arabica_percent INTEGER,
        composition TEXT NOT NULL,
        is_decaf INTEGER NOT NULL DEFAULT 0,
        decaf_method TEXT,
        best_for TEXT,
        roaster_notes TEXT,
        description TEXT,
        product_url TEXT,
        importer TEXT,
        certifications TEXT,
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
        catalog_id TEXT,
        catalog_status TEXT NOT NULL DEFAULT 'personal'
          CHECK (catalog_status IN ('personal','waitingUpload','unverified','verified')),
        catalog_snapshot TEXT,
        catalog_updated_at INTEGER,
        catalog_notice_shown INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )''');

/// `coffee_origins`: the components of a coffee. A component may have no
/// country (a coffee whose origin is not known but whose process or farm is).
Future<void> createOriginsTable(DatabaseExecutor db,
        {String name = 'coffee_origins'}) =>
    db.execute('''
      CREATE TABLE $name (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        coffee_id INTEGER NOT NULL REFERENCES coffees(id) ON DELETE CASCADE,
        country_code TEXT,
        region TEXT,
        producer TEXT,
        washing_station TEXT,
        process TEXT,
        process_detail TEXT,
        altitude_min INTEGER,
        altitude_max INTEGER,
        varieties TEXT,
        harvest TEXT,
        percent INTEGER,
        position INTEGER NOT NULL DEFAULT 0
      )''');

/// `coffee_packages`: the formats a coffee is sold in (form, weight, code).
Future<void> createPackagesTable(DatabaseExecutor db) => db.execute('''
      CREATE TABLE coffee_packages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        coffee_id INTEGER NOT NULL REFERENCES coffees(id) ON DELETE CASCADE,
        position INTEGER NOT NULL DEFAULT 0,
        form TEXT NOT NULL,
        weight_g INTEGER,
        barcode TEXT
      )''');

/// Indexes of `coffees`, `coffee_origins` and `coffee_packages`. They are
/// created after a table is renamed, so they keep their usual names.
Future<void> createCoffeeIndexes(DatabaseExecutor db) async {
  final batch = db.batch();
  batch.execute('CREATE UNIQUE INDEX idx_coffees_uuid ON coffees(uuid)');
  batch.execute('CREATE INDEX idx_coffees_catalog_id ON coffees(catalog_id)');
  batch.execute('CREATE INDEX idx_origins_coffee ON coffee_origins(coffee_id)');
  batch.execute('CREATE INDEX idx_packages_coffee ON coffee_packages(coffee_id)');
  batch.execute('CREATE INDEX idx_packages_barcode ON coffee_packages(barcode)');
  await batch.commit(noResult: true);
}

/// Tables of the library: coffees, components, formats and purchases.
Future<void> createCoreTables(DatabaseExecutor db) async {
  await createCoffeesTable(db);
  await createOriginsTable(db);
  await createPackagesTable(db);
  await createCoffeeIndexes(db);
  final batch = db.batch();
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
        notes TEXT,
        uuid TEXT
      )''');
  batch.execute('CREATE INDEX idx_purchases_coffee ON purchases(coffee_id)');
  batch.execute('CREATE UNIQUE INDEX idx_purchases_uuid ON purchases(uuid)');
  await batch.commit(noResult: true);
}

Future<void> createEquipmentTables(DatabaseExecutor db) async {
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
        position INTEGER NOT NULL DEFAULT 0,
        uuid TEXT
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
        updated_at INTEGER NOT NULL,
        uuid TEXT
      )''');
  batch.execute('CREATE INDEX idx_recipes_coffee ON recipes(coffee_id)');
  batch.execute('CREATE INDEX idx_recipes_equipment ON recipes(equipment_id)');
  batch.execute('CREATE UNIQUE INDEX idx_recipes_uuid ON recipes(uuid)');
  batch.execute('CREATE UNIQUE INDEX idx_equipment_uuid ON equipment(uuid)');
  await batch.commit(noResult: true);
}

/// Coffees saved to buy later. An entry points either to a library coffee
/// ([coffee_id]) or, once the shared Coffee DB exists, to a catalog coffee
/// that is not in the library ([catalog_id], with the entry as last read in
/// [catalog_snapshot]). Each coffee appears once.
Future<void> createWishlistTable(DatabaseExecutor db) async {
  await db.execute('''
      CREATE TABLE IF NOT EXISTS wishlist (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        coffee_id INTEGER UNIQUE REFERENCES coffees(id) ON DELETE CASCADE,
        catalog_id TEXT UNIQUE,
        added_at INTEGER NOT NULL,
        uuid TEXT,
        catalog_snapshot TEXT,
        CHECK (coffee_id IS NOT NULL OR catalog_id IS NOT NULL)
      )''');
  await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_wishlist_uuid ON wishlist(uuid)');
}

/// Adds a `uuid` column to [table] and gives every existing row one.
Future<void> addUuidColumn(
    DatabaseExecutor db, String table, String Function() newUuid) async {
  final cols = await db.rawQuery('PRAGMA table_info($table)');
  if (!cols.any((c) => c['name'] == 'uuid')) {
    await db.execute('ALTER TABLE $table ADD COLUMN uuid TEXT');
  }
  for (final r in await db.query(table, columns: ['id'], where: 'uuid IS NULL')) {
    await db.update(table, {'uuid': newUuid()}, where: 'id = ?', whereArgs: [r['id']]);
  }
  await db.execute('CREATE UNIQUE INDEX idx_${table}_uuid ON $table(uuid)');
}
