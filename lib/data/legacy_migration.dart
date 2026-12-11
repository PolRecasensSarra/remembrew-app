import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../domain/enums.dart';
import '../domain/equipment.dart';
import '../domain/uuid_v7.dart';
import '../domain/varieties.dart';
import 'db/schema.dart';

/// Converts one v1 `brew_settings` row (Magnifica-only) into a recipe row
/// for [equipmentId]. Returns null for rows without a coffee.
Map<String, Object?>? legacyBrewToRecipeRow(
    Map<String, Object?> row, int equipmentId, {int? coffeeId}) {
  final coffee = coffeeId ?? (row['coffee_id'] as num?)?.toInt();
  if (coffee == null) return null;
  final drinkName = row['drink_type'] as String?;
  final drink = LegacyDrink.values
      .firstWhere((d) => d.name == drinkName, orElse: () => LegacyDrink.espresso)
      .label;
  return Recipe(
    coffeeId: coffee,
    equipmentId: equipmentId,
    drink: drink,
    values: {
      if (row['temperature'] != null) 'temperature': row['temperature'],
      if (row['coffee_amount'] != null) 'strength': row['coffee_amount'],
      if (row['grind_level'] != null) 'grind': row['grind_level'],
      if (row['volume_ml'] != null) 'volume': row['volume_ml'],
    },
    notes: row['notes'] as String?,
    rating: (row['rating'] as num?)?.toDouble(),
  ).toRow()
    // The table does not have this column yet (v10 adds it).
    ..remove('uuid');
}

/// v2 → v3: give existing equipment the standard volume of each drink.
Future<void> fillStandardVolumes(DatabaseExecutor db) async {
  for (final row in await db.query('equipment')) {
    final e = Equipment.fromRow(row);
    final key = e.volumeParam?.key;
    if (e.drinkVolumes.isNotEmpty || key == null) continue;
    final volumes = {
      for (final d in standardDefaultsFor(e).entries)
        if (d.value[key] is num) d.key: d.value[key],
    };
    await db.update('equipment', {'defaults_json': jsonEncode(volumes)},
        where: 'id = ?', whereArgs: [e.id]);
  }
}

/// v4 → v5: drinks keep only their volume. Each drink's default values
/// become just the ml it pours; recipes are not touched.
Future<void> keepOnlyDrinkVolumes(DatabaseExecutor db) async {
  for (final row in await db.query('equipment')) {
    final e = Equipment.fromRow(row);
    await db.update('equipment', {'defaults_json': jsonEncode(e.drinkVolumes)},
        where: 'id = ?', whereArgs: [e.id]);
  }
}

/// v5 → v8: farm, altitude, varieties and harvest move from the coffee to
/// its first origin. Each value fills the origin only where it has none of
/// its own (altitude as a min–max pair). The process goes to every origin
/// without one. Coffees without any origin keep them on the coffee. Also run after restoring a backup, so older backups
/// end up in the same shape. Safe to run more than once.
Future<void> moveOriginDetails(DatabaseExecutor db) async {
  const fields = ['producer', 'altitude_min', 'altitude_max', 'varieties', 'harvest'];
  final coffees = await db.rawQuery(
      'SELECT c.id, ${fields.map((f) => 'c.$f').join(', ')} FROM coffees c '
      'WHERE (${fields.map((f) => 'c.$f IS NOT NULL').join(' OR ')}) '
      'AND EXISTS (SELECT 1 FROM coffee_origins o WHERE o.coffee_id = c.id)');
  for (final c in coffees) {
    final origin = (await db.query('coffee_origins',
            where: 'coffee_id = ?', whereArgs: [c['id']], orderBy: 'position, id', limit: 1))
        .single;
    final noAltitude = origin['altitude_min'] == null && origin['altitude_max'] == null;
    final update = <String, Object?>{
      for (final f in ['producer', 'varieties', 'harvest'])
        if (origin[f] == null && c[f] != null) f: c[f],
      if (noAltitude) ...{'altitude_min': c['altitude_min'], 'altitude_max': c['altitude_max']},
    };
    if (update.isNotEmpty) {
      await db.update('coffee_origins', update, where: 'id = ?', whereArgs: [origin['id']]);
    }
    await db.update('coffees', {for (final f in fields) f: null},
        where: 'id = ?', whereArgs: [c['id']]);
  }

  // v8: the process described the whole coffee, so every origin without a
  // process of its own takes it.
  await db.rawUpdate(
      'UPDATE coffee_origins SET process = '
      '(SELECT c.process FROM coffees c WHERE c.id = coffee_origins.coffee_id) '
      'WHERE process IS NULL AND coffee_id IN '
      '(SELECT id FROM coffees WHERE process IS NOT NULL)');
  await db.rawUpdate(
      'UPDATE coffees SET process = NULL WHERE process IS NOT NULL '
      'AND EXISTS (SELECT 1 FROM coffee_origins o WHERE o.coffee_id = coffees.id)');
}

/// v1 → v2 database upgrade: creates the "Magnifica Start" equipment and
/// turns every saved Magnifica setting into a recipe, then drops the old
/// table. The equipment is always created: v1 was built for that machine.
Future<void> migrateBrewSettingsTable(DatabaseExecutor db, {int grindMax = 13}) async {
  final exists = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'brew_settings'");
  if (exists.isEmpty) return;
  final rows = await db.query('brew_settings');
  // The table has no uuid column yet (v10 adds it).
  final equipmentId = await db.insert(
      'equipment', magnificaStartPreset(grindMax: grindMax).toRow()..remove('uuid'));
  for (final r in rows) {
    final recipe = legacyBrewToRecipeRow(r, equipmentId);
    if (recipe != null) await db.insert('recipes', recipe);
  }
  await db.execute('DROP TABLE brew_settings');
}

// ------------------------------------------------------------------- v9 → v10

/// A coffee of an older shape (database v9 or a backup up to version 4) turned
/// into the v10 shape: its row, its components and its one format.
class LegacyCoffee {
  LegacyCoffee(this.coffee, this.origins, this.package);

  /// Row for `coffees`, with only the v10 columns.
  final Map<String, Object?> coffee;

  /// Rows for `coffee_origins`, in order, with only the v10 columns.
  final List<Map<String, Object?>> origins;

  /// Row for `coffee_packages` (without `coffee_id`).
  final Map<String, Object?> package;
}

String? _text(Object? v) {
  if (v is! String) return null;
  return v.trim().isEmpty ? null : v;
}

/// Varieties of an old row: text ("Bourbon, Caturra") or already a JSON list.
List<String> _oldVarieties(Object? v) {
  final text = _text(v);
  if (text == null) return [];
  if (text.startsWith('[')) {
    try {
      final list = jsonDecode(text);
      if (list is List) return [for (final e in list) '$e'];
    } catch (_) {}
  }
  return splitVarieties(text);
}

/// Converts a coffee as v9 (or a backup up to version 4) stored it into the v10
/// shape. Pure: it only reads the rows it is given.
///
/// - The format takes the coffee's `form` and `barcode`, and the weight of
///   the latest purchase that has one.
/// - Farm, harvest and altitude of the coffee go to its first component where
///   that has none; the process goes to every component without one; varieties
///   of both are joined. Values that clash keep the component's.
/// - A coffee without components but with any of those values gets one
///   component without a country that holds them.
/// - Varieties become a list.
LegacyCoffee convertV9Coffee(Map<String, Object?> coffeeRow,
    List<Map<String, Object?>> originRows, List<Map<String, Object?>> purchaseRows) {
  final c = coffeeRow;
  final origins = [
    for (final o in originRows) Map<String, Object?>.from(o),
  ]..sort((a, b) {
      final byPos = ((a['position'] as num?) ?? 0).compareTo((b['position'] as num?) ?? 0);
      return byPos != 0 ? byPos : ((a['id'] as num?) ?? 0).compareTo((b['id'] as num?) ?? 0);
    });

  final varieties = _oldVarieties(c['varieties']);
  final process = _text(c['process']);
  final hasLooseDetails = process != null ||
      _text(c['producer']) != null ||
      _text(c['harvest']) != null ||
      c['altitude_min'] != null ||
      c['altitude_max'] != null ||
      varieties.isNotEmpty;

  final outOrigins = <Map<String, Object?>>[];
  for (final o in origins) {
    outOrigins.add({
      for (final col in originColumnsV10)
        if (o.containsKey(col)) col: o[col],
      'varieties': jsonEncode(_oldVarieties(o['varieties'])),
    });
  }
  if (outOrigins.isNotEmpty) {
    for (final o in outOrigins) {
      if (_text(o['process']) == null) o['process'] = process;
    }
    final first = outOrigins.first;
    if (_text(first['producer']) == null) first['producer'] = c['producer'];
    if (_text(first['harvest']) == null) first['harvest'] = c['harvest'];
    if (first['altitude_min'] == null && first['altitude_max'] == null) {
      first['altitude_min'] = c['altitude_min'];
      first['altitude_max'] = c['altitude_max'];
    }
    first['varieties'] = jsonEncode(
        mergeVarieties(_oldVarieties(first['varieties']), varieties));
  } else if (hasLooseDetails) {
    outOrigins.add({
      'country_code': null,
      'producer': _text(c['producer']),
      'altitude_min': c['altitude_min'],
      'altitude_max': c['altitude_max'],
      'varieties': jsonEncode(varieties),
      'harvest': _text(c['harvest']),
      'process': process,
      'position': 0,
    });
  }

  int? weight;
  Map<String, Object?>? latest;
  for (final p in purchaseRows) {
    final w = (p['weight_g'] as num?)?.toInt();
    if (w == null) continue;
    if (latest == null) {
      latest = p;
      weight = w;
      continue;
    }
    final byDate = ((p['date'] as num?) ?? 0).compareTo((latest['date'] as num?) ?? 0);
    final later = byDate != 0
        ? byDate > 0
        : ((p['id'] as num?) ?? 0) > ((latest['id'] as num?) ?? 0);
    if (later) {
      latest = p;
      weight = w;
    }
  }

  final uuid = _text(c['uuid']);
  final created = (c['created_at'] as num?)?.toInt();
  final row = <String, Object?>{
    for (final col in coffeeColumnsV10)
      if (c.containsKey(col)) col: c[col],
    'uuid': uuid ??
        newUuidV7(now: created == null ? null : DateTime.fromMillisecondsSinceEpoch(created)),
    'name': c['name'] ?? '',
    'composition': c['composition'] ?? Composition.singleOrigin.name,
    'catalog_status': _text(c['catalog_status']) ?? CatalogStatus.personal.name,
    'limited_edition': c['limited_edition'] ?? 0,
    'discontinued': c['discontinued'] ?? 0,
    'catalog_notice_shown': c['catalog_notice_shown'] ?? 0,
    'created_at': c['created_at'] ?? 0,
    'updated_at': c['updated_at'] ?? c['created_at'] ?? 0,
  };
  final barcode = _text(c['barcode'])?.trim();
  return LegacyCoffee(
    row,
    outOrigins,
    {
      'form': _text(c['form']) ?? CoffeeForm.wholeBean.name,
      'weight_g': weight,
      'barcode': barcode,
      'position': 0,
    },
  );
}

/// v9 → v10: every coffee gets a uuid, its components may have no country
/// and keep varieties as a list, its `barcode` and `form` move to a format in
/// `coffee_packages`, and the farm, altitude, varieties, process and harvest
/// of the coffee itself are gone (see [convertV9Coffee]). `purchases`,
/// `equipment`, `recipes` and `wishlist` get a uuid.
///
/// Runs inside the transaction of the upgrade, with foreign keys off: the
/// tables are rebuilt and `DROP TABLE coffees` would otherwise take purchases,
/// recipes and the wishlist with it. Ends with a foreign key check: if
/// anything points nowhere, it throws and the upgrade is undone.
Future<void> migrateToV10(DatabaseExecutor db) async {
  final coffees = await db.query('coffees', orderBy: 'id');
  final originsByCoffee = <Object?, List<Map<String, Object?>>>{};
  for (final o in await db.query('coffee_origins', orderBy: 'position, id')) {
    originsByCoffee.putIfAbsent(o['coffee_id'], () => []).add(o);
  }
  final purchasesByCoffee = <Object?, List<Map<String, Object?>>>{};
  for (final p in await db.query('purchases', columns: ['id', 'coffee_id', 'date', 'weight_g'])) {
    purchasesByCoffee.putIfAbsent(p['coffee_id'], () => []).add(p);
  }

  await createCoffeesTable(db, name: 'coffees_new');
  await createOriginsTable(db, name: 'coffee_origins_new');
  await createPackagesTable(db);
  for (final c in coffees) {
    final converted = convertV9Coffee(
        c, originsByCoffee[c['id']] ?? const [], purchasesByCoffee[c['id']] ?? const []);
    await db.insert('coffees_new', converted.coffee);
    for (final o in converted.origins) {
      // No id: nothing points at a component, and ids kept from the old rows
      // would clash with those given to the components made here.
      await db.insert('coffee_origins_new', {...o, 'coffee_id': c['id']}..remove('id'));
    }
    await db.insert('coffee_packages', {...converted.package, 'coffee_id': c['id']});
  }
  await db.execute('DROP TABLE coffee_origins');
  await db.execute('DROP TABLE coffees');
  await db.execute('ALTER TABLE coffees_new RENAME TO coffees');
  await db.execute('ALTER TABLE coffee_origins_new RENAME TO coffee_origins');
  await createCoffeeIndexes(db);

  for (final table in ['purchases', 'equipment', 'recipes', 'wishlist']) {
    await addUuidColumn(db, table, newUuidV7);
  }

  final broken = await db.rawQuery('PRAGMA foreign_key_check');
  if (broken.isNotEmpty) {
    throw StateError('The upgrade left ${broken.length} rows pointing at nothing.');
  }
}
