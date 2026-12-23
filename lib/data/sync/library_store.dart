/// The database side of the sync: reading what is left to upload and applying
/// what comes from the cloud. Every function runs inside a transaction.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../domain/enums.dart';
import '../../domain/models.dart';
import 'library_items.dart';
import 'library_sync_api.dart';

const settingsKind = 'settings';
const settingsId = 'account';

/// The account's settings that travel.
class SyncSettings {
  const SyncSettings(this.prefs, this.prefix);

  final SharedPreferences prefs;
  final String prefix;

  Map<String, Object?> read() => {
        'currency': prefs.getString('${prefix}currency') ?? 'EUR',
        'freshness': prefs.getBool('${prefix}freshness') ?? false,
        'reminderAsked': prefs.getBool('${prefix}reminderAsked') ?? false,
      };

  /// What [read] gives; anything else that arrives is of a newer version.
  static const keys = {'currency', 'freshness', 'reminderAsked'};

  Future<void> write(Map<String, Object?> data) async {
    final currency = data['currency'];
    final freshness = data['freshness'];
    if (currency is String) await prefs.setString('${prefix}currency', currency);
    if (freshness is bool) {
      await prefs.setBool('${prefix}freshness', freshness);
      if (!freshness) await prefs.setBool('${prefix}freshnessNotifications', false);
    }
    // Once asked, it is never asked again: a false never takes it back.
    if (data['reminderAsked'] == true) await prefs.setBool('${prefix}reminderAsked', true);
  }
}

Future<String?> readMeta(DatabaseExecutor db, String key) async {
  final rows = await db.query('sync_meta', where: 'key = ?', whereArgs: [key]);
  return rows.firstOrNull?['value'] as String?;
}

Future<void> writeMeta(DatabaseExecutor db, String key, String? value) => value == null
    ? db.delete('sync_meta', where: 'key = ?', whereArgs: [key])
    : db.insert('sync_meta', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);

/// Nothing was ever synced and there is nothing of the user's on the phone.
Future<bool> isUnsyncedAndEmpty(DatabaseExecutor db) async {
  if (await readMeta(db, 'cursor') != null) return false;
  for (final table in ['coffees', 'equipment', 'wishlist']) {
    if ((await db.query(table, columns: ['id'], limit: 1)).isNotEmpty) return false;
  }
  return true;
}

/// While on, the triggers note nothing.
Future<void> setApplying(DatabaseExecutor db, bool on) =>
    writeMeta(db, 'applying', on ? '1' : '0');

/// The item as it is uploaded, or null when it is not on the phone.
Future<Map<String, Object?>?> readItem(
    DatabaseExecutor db, String kind, String uuid, SyncSettings settings) async {
  final extra = await db.query('sync_extra',
      where: 'kind = ? AND uuid = ?', whereArgs: [kind, uuid]);
  final unknown = extra.isEmpty
      ? const <String, Object?>{}
      : jsonDecode(extra.single['data'] as String) as Map<String, Object?>;
  if (kind == settingsKind) return {...unknown, ...settings.read()};

  final shape = itemShapes[kind]!;
  final rows = await db.query(shape.table, where: 'uuid = ?', whereArgs: [uuid]);
  if (rows.isEmpty) return null;
  final row = rows.single;
  final data = <String, Object?>{
    ...unknown,
    for (final column in shape.columns) column: row[column],
  };
  for (final (link, table) in [('coffee', 'coffees'), ('equipment', 'equipment')]) {
    if (!shape.links.contains(link)) continue;
    final id = row['${link}_id'];
    data[link] = id == null
        ? null
        : (await db.query(table, columns: ['uuid'], where: 'id = ?', whereArgs: [id]))
            .single['uuid'];
  }
  if (kind == 'coffee') {
    for (final (key, child) in [('origins', originShape), ('packages', packageShape)]) {
      data[key] = [
        for (final c in await db.query(child.table,
            where: 'coffee_id = ?', whereArgs: [row['id']], orderBy: 'position, id'))
          {for (final column in child.columns) column: c[column]},
      ];
    }
  }
  return data;
}

/// What applying the cloud's changes did.
class Applied {
  /// Rows of the library changed: the screens reload.
  bool library = false;
  bool purchases = false;

  /// The settings that arrived, to write once the transaction is done.
  Map<String, Object?>? settings;

  /// Photos of coffees deleted elsewhere, to remove after the commit.
  final photos = <String>[];
}

/// Applies the changes of one page. [pending] are the items with something
/// still to upload: what the cloud says about them is left out.
Future<void> applyChanges(DatabaseExecutor db, List<SyncItem> changes,
    Set<(String, String)> pending, Applied applied) async {
  const order = ['settings', 'coffee', 'equipment', 'purchase', 'recipe', 'wishlist'];
  final wanted = [
    for (final c in changes)
      if (order.contains(c.kind) && !pending.contains((c.kind, c.id))) c,
  ];
  // Deletions first: a row moved away from a deleted coffee comes back.
  for (final c in wanted) {
    if (c.data == null) await _delete(db, c.kind, c.id, applied);
  }
  final upserts = [
    for (final c in wanted)
      if (c.data != null) c,
  ]..sort((a, b) => order.indexOf(a.kind).compareTo(order.indexOf(b.kind)));
  for (final c in upserts) {
    await _apply(db, c.kind, c.id, c.data!, applied);
  }
  // What was waiting for a coffee or an equipment may go in now.
  for (final row in await db.query('sync_inbox')) {
    final kind = row['kind'] as String, uuid = row['uuid'] as String;
    if (pending.contains((kind, uuid))) continue;
    await _apply(
        db, kind, uuid, jsonDecode(row['data'] as String) as Map<String, Object?>, applied);
  }
}

Future<void> _delete(DatabaseExecutor db, String kind, String uuid, Applied applied) async {
  for (final table in ['sync_extra', 'sync_inbox']) {
    await db.delete(table, where: 'kind = ? AND uuid = ?', whereArgs: [kind, uuid]);
  }
  final shape = itemShapes[kind];
  if (shape == null) return;
  if (kind == 'coffee' || kind == 'equipment') {
    for (final row in await db.query('sync_inbox')) {
      final data = jsonDecode(row['data'] as String) as Map<String, Object?>;
      if (data[kind] != uuid) continue;
      await db.delete('sync_inbox',
          where: 'kind = ? AND uuid = ?', whereArgs: [row['kind'], row['uuid']]);
    }
  }
  if (kind == 'coffee') {
    final rows = await db.query('coffees',
        columns: ['photo_path'], where: 'uuid = ?', whereArgs: [uuid]);
    if (rows.firstOrNull?['photo_path'] case final String photo) applied.photos.add(photo);
  }
  if (await db.delete(shape.table, where: 'uuid = ?', whereArgs: [uuid]) > 0) {
    applied.library = true;
    if (kind == 'purchase' || kind == 'coffee') applied.purchases = true;
  }
}

Future<int?> _idOf(DatabaseExecutor db, String table, Object? uuid) async {
  if (uuid is! String) return null;
  final rows = await db.query(table, columns: ['id'], where: 'uuid = ?', whereArgs: [uuid]);
  return rows.firstOrNull?['id'] as int?;
}

/// Stores one item, or leaves it in `sync_inbox` until what it belongs to is
/// here. One that cannot be stored is left out.
Future<void> _apply(DatabaseExecutor db, String kind, String uuid,
    Map<String, Object?> data, Applied applied) async {
  Future<void> done(Map<String, Object?> unknown) async {
    await db.delete('sync_inbox', where: 'kind = ? AND uuid = ?', whereArgs: [kind, uuid]);
    if (unknown.isEmpty) {
      await db.delete('sync_extra', where: 'kind = ? AND uuid = ?', whereArgs: [kind, uuid]);
    } else {
      await db.insert('sync_extra', {'kind': kind, 'uuid': uuid, 'data': jsonEncode(unknown)},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  if (kind == settingsKind) {
    applied.settings = data;
    await done({
      for (final MapEntry(:key, :value) in data.entries)
        if (!SyncSettings.keys.contains(key)) key: value,
    });
    return;
  }

  final shape = itemShapes[kind]!;
  if (kind == 'coffee' &&
      !CatalogStatus.values.any((s) => s.name == data['catalog_status'])) {
    data = {...data, 'catalog_status': CatalogStatus.personal.name};
  }
  final row = shape.row(data);
  if (row == null) {
    debugPrint('Sync: $kind $uuid left out, it cannot be stored');
    return;
  }

  // The coffee and the equipment it belongs to.
  for (final (link, table) in [('coffee', 'coffees'), ('equipment', 'equipment')]) {
    if (!shape.links.contains(link)) continue;
    final wanted = data[link];
    // A Wishlist entry of the catalog has no coffee.
    if (kind == 'wishlist' && wanted == null) {
      row['coffee_id'] = null;
      continue;
    }
    final id = await _idOf(db, table, wanted);
    if (id == null) {
      await db.insert('sync_inbox', {'kind': kind, 'uuid': uuid, 'data': jsonEncode(data)},
          conflictAlgorithm: ConflictAlgorithm.replace);
      return;
    }
    row['${link}_id'] = id;
  }

  if (kind == 'wishlist') {
    final coffeeId = row['coffee_id'], catalogId = row['catalog_id'];
    if (coffeeId == null && catalogId == null) return;
    // Two phones added the same coffee: the one that arrives stays. The local
    // one is deleted with the triggers on, so that it is deleted everywhere.
    await setApplying(db, false);
    await db.delete('wishlist',
        where: 'uuid != ? AND (coffee_id = ? OR catalog_id = ?)',
        whereArgs: [uuid, coffeeId ?? -1, catalogId ?? '']);
    await setApplying(db, true);
  }

  // The photo this phone has of the coffee (card BumxdFXf).
  Map<String, Object?>? local;
  if (kind == 'coffee') {
    local = (await db.query('coffees',
            columns: ['photo_path', 'photo_local_id'], where: 'uuid = ?', whereArgs: [uuid]))
        .firstOrNull;
  }

  var id = await _idOf(db, shape.table, uuid);
  if (id == null) {
    id = await db.insert(shape.table, {...row, 'uuid': uuid});
  } else {
    await db.update(shape.table, row, where: 'id = ?', whereArgs: [id]);
  }
  // Its photo was removed on another phone: an uploaded one goes here too. A
  // new one not uploaded yet (`photo_local_id` NULL) stays: the upload wins.
  if (local != null &&
      row['photo_id'] == null &&
      local['photo_path'] != null &&
      local['photo_local_id'] != null) {
    applied.photos.add(local['photo_path'] as String);
    await db.update('coffees', {'photo_path': null, 'photo_local_id': null},
        where: 'uuid = ?', whereArgs: [uuid]);
  }
  if (kind == 'coffee') await _writeParts(db, id, data);
  await done(shape.unknown(data));
  applied.library = true;
  if (kind == 'purchase') applied.purchases = true;
}

/// The components and formats of the coffee [id], as `writeCoffee` does.
Future<void> _writeParts(DatabaseExecutor db, int id, Map<String, Object?> data) async {
  var formats = 0;
  for (final (key, shape) in [('origins', originShape), ('packages', packageShape)]) {
    await db.delete(shape.table, where: 'coffee_id = ?', whereArgs: [id]);
    for (final item in data[key] is List ? data[key] as List : const []) {
      if (item is! Map<String, Object?>) continue;
      final row = shape.row(item);
      if (row == null) continue;
      await db.insert(shape.table, {...row, 'coffee_id': id});
      if (key == 'packages') formats++;
    }
  }
  // Every coffee has at least one format.
  if (formats == 0) await db.insert('coffee_packages', CoffeePackage().toRow(id, 0));
}

/// The end of a full resync: what did not come was deleted on another phone,
/// unless it is still to be uploaded.
Future<void> dropUnseen(DatabaseExecutor db, Applied applied) async {
  for (final kind in ['coffee', 'equipment', 'purchase', 'recipe', 'wishlist']) {
    final shape = itemShapes[kind]!;
    final gone = await db.rawQuery(
        'SELECT uuid FROM ${shape.table} WHERE uuid IS NOT NULL '
        'AND uuid NOT IN (SELECT uuid FROM sync_seen WHERE kind = ?1) '
        'AND uuid NOT IN (SELECT uuid FROM sync_outbox WHERE kind = ?1)',
        [kind]);
    for (final row in gone) {
      await _delete(db, kind, row['uuid'] as String, applied);
    }
  }
  // What waits for something that does not exist any more.
  for (final row in await db.query('sync_inbox')) {
    final data = jsonDecode(row['data'] as String) as Map<String, Object?>;
    var missing = false;
    for (final (link, table) in [('coffee', 'coffees'), ('equipment', 'equipment')]) {
      if (data[link] != null && await _idOf(db, table, data[link]) == null) missing = true;
    }
    if (!missing) continue;
    await db.delete('sync_inbox',
        where: 'kind = ? AND uuid = ?', whereArgs: [row['kind'], row['uuid']]);
  }
  await db.delete('sync_seen');
}
