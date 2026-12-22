import 'package:sqflite/sqflite.dart';

import '../legacy_migration.dart';
import 'legacy_schema.dart';
import 'schema.dart';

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
  /// v10: the shape of the shared catalog: uuids, formats in their own table,
  /// new coffee fields, varieties as a list, components without a country.
  /// v11: a Wishlist entry of the catalog keeps a copy of it.
  /// v12: cloud sync (outbox, triggers, cursor).
  /// v13: own photos in the cloud (photo ids, pending deletes).
  /// v14: a bag is whole bean or ground.
  static const int schemaVersion = 14;
  static const String fileName = 'remembrew.db';

  /// [legacyGrindMax] is the grinder range the user had configured in v1;
  /// it is used when old Magnifica settings are migrated to equipment.
  ///
  /// [singleInstance] false gives a connection of its own, which the
  /// background task needs: closing it must not close the app's.
  static Future<Database> open(DatabaseFactory factory, String path,
      {int legacyGrindMax = 13, bool singleInstance = true}) {
    return factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        singleInstance: singleInstance,
        // A write waits while the other connection has the database.
        onConfigure: (db) => db.rawQuery('PRAGMA busy_timeout = 5000'),
        // Foreign keys are switched on in onOpen, not here: the upgrade runs in
        // a transaction, where the pragma does nothing, and rebuilding
        // `coffees` with them on would delete its purchases and recipes.
        onOpen: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          await createCoreTables(db);
          await createEquipmentTables(db);
          await createWishlistTable(db);
          await createSyncTables(db);
          await migrateToV13(db);
        },
        onUpgrade: (db, from, to) async {
          if (from < 2) {
            await createEquipmentTablesV9(db);
            await migrateBrewSettingsTable(db, grindMax: legacyGrindMax);
          } else if (from < 3) {
            await db.execute(
                "ALTER TABLE equipment ADD COLUMN defaults_json TEXT NOT NULL DEFAULT '{}'");
            await fillStandardVolumes(db);
          }
          if (from < 4) {
            await addColumnIfMissing(db, 'purchases', 'finished_date', 'INTEGER');
          }
          if (from < 5) await keepOnlyDrinkVolumes(db);
          if (from < 8) {
            for (final (col, type) in originDetailColumns) {
              await addColumnIfMissing(db, 'coffee_origins', col, type);
            }
            await moveOriginDetails(db);
          }
          if (from < 9) await createWishlistTableV9(db);
          if (from < 10) await migrateToV10(db);
          if (from < 11) await addColumnIfMissing(db, 'wishlist', 'catalog_snapshot', 'TEXT');
          if (from < 12) await migrateToV12(db);
          if (from < 13) await migrateToV13(db);
          if (from < 14) await addColumnIfMissing(db, 'purchases', 'form', 'TEXT');
        },
      ),
    );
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
}
