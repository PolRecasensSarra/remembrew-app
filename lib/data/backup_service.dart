import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../l10n/l10n.dart';
import 'coffee_repository.dart';
import 'legacy_migration.dart';
import 'photo_storage.dart';

/// JSON backup of the whole library (photos embedded as base64).
class BackupService {
  BackupService(this.repo);

  final CoffeeRepository repo;

  static const format = 'brewari-backup';

  /// Format id used before the app was renamed; still accepted on import.
  static const legacyFormat = 'coffee-beans-log-backup';

  /// And before it was called Brewari.
  static const remembrewFormat = 'remembrew-backup';
  /// v3: equipment `defaults_json` holds only each drink's volume (ml).
  /// v4: wishlist.
  /// v5: the shape of the shared catalog (see schema v10): uuids, formats in
  /// `coffee_packages`, new coffee fields. Versions 1–4 are converted when
  /// imported.
  static const version = 5;

  /// Builds the backup document. When [includePhotos] is true, photo files
  /// are embedded so the backup can be restored on another phone.
  Future<Map<String, Object?>> buildBackup({bool includePhotos = true}) async {
    final tables = await repo.dumpTables();
    final coffees = <Map<String, Object?>>[];
    for (final row in tables['coffees']!) {
      final copy = Map<String, Object?>.from(row);
      final path = row['photo_path'] as String?;
      copy.remove('photo_path');
      // Cloud ids are not the backup's: an imported photo goes up as a new one.
      copy.remove('photo_id');
      copy.remove('photo_local_id');
      if (includePhotos && path != null) {
        final f = File(path);
        if (f.existsSync()) {
          copy['photo_base64'] = base64Encode(await f.readAsBytes());
          copy['photo_ext'] = p.extension(path);
        }
      }
      coffees.add(copy);
    }
    return {
      'format': format,
      'version': version,
      'exportedAt': DateTime.now().toIso8601String(),
      'coffees': coffees,
      'coffee_origins': tables['coffee_origins'],
      'coffee_packages': tables['coffee_packages'],
      'purchases': tables['purchases'],
      'equipment': tables['equipment'],
      'recipes': tables['recipes'],
      'wishlist': tables['wishlist'],
    };
  }

  Future<File> writeBackupFile(Directory dir) async {
    final data = await buildBackup();
    final stamp = DateTime.now().toIso8601String().split('T').first;
    final file = File(p.join(dir.path, 'brewari-$stamp.json'));
    await file.writeAsString(const JsonEncoder.withIndent(' ').convert(data));
    return file;
  }

  /// Parses and restores a backup. Returns the number of coffees imported.
  Future<int> restore(Uint8List bytes, {required bool replace}) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw FormatException(l10n.backupNotJson);
    }
    if (decoded is! Map || !{format, legacyFormat, remembrewFormat}.contains(decoded['format'])) {
      throw FormatException(l10n.backupNotOurs);
    }
    // A newer app may have tables or columns this one does not know: say so
    // instead of failing half way with a database error.
    final fileVersion = decoded['version'];
    if (fileVersion is num && fileVersion > version) {
      throw FormatException(
          l10n.backupNewer);
    }
    List<Map<String, Object?>> table(String key) => [
          for (final r in (decoded as Map)[key] as List? ?? const [])
            Map<String, Object?>.from(r as Map),
        ];

    final oldPhotos = replace ? await repo.photoPaths() : const <String>[];
    // Photos written for this import, removed again if it fails: the
    // database rolls back, and they would belong to no coffee.
    final written = <String>[];
    final int imported;
    try {
      var coffees = table('coffees');
      var origins = table('coffee_origins');
      var packages = table('coffee_packages');
      if (fileVersion is! num || fileVersion < 5) {
        // Up to version 4: farm, process, barcode and form are still on the
        // coffee. Bring each coffee to the current shape, as the upgrade does.
        final originsOf = <Object?, List<Map<String, Object?>>>{};
        for (final o in origins) {
          originsOf.putIfAbsent(o['coffee_id'], () => []).add(o);
        }
        final purchasesOf = <Object?, List<Map<String, Object?>>>{};
        for (final pr in table('purchases')) {
          purchasesOf.putIfAbsent(pr['coffee_id'], () => []).add(pr);
        }
        final newCoffees = <Map<String, Object?>>[];
        final newOrigins = <Map<String, Object?>>[];
        final newPackages = <Map<String, Object?>>[];
        for (final c in coffees) {
          final converted = convertV9Coffee(
              c, originsOf[c['id']] ?? const [], purchasesOf[c['id']] ?? const []);
          newCoffees.add({
            ...converted.coffee,
            // Photos travel inside the coffee's row.
            if (c.containsKey('photo_base64')) 'photo_base64': c['photo_base64'],
            if (c.containsKey('photo_ext')) 'photo_ext': c['photo_ext'],
          });
          for (final o in converted.origins) {
            newOrigins.add({...o, 'coffee_id': c['id']});
          }
          newPackages.add({...converted.package, 'coffee_id': c['id']});
        }
        coffees = newCoffees;
        origins = newOrigins;
        packages = newPackages;
      }
      imported = await repo.restoreTables({
        'coffees': coffees,
        'coffee_origins': origins,
        'coffee_packages': packages,
        'purchases': table('purchases'),
        'equipment': table('equipment'),
        'recipes': table('recipes'),
        // Missing in backups before version 4.
        'wishlist': table('wishlist'),
        // Present only in version 1 backups (Magnifica-only settings).
        'brew_settings': table('brew_settings'),
      }, replace: replace, photoFor: (row) async {
        final b64 = row['photo_base64'] as String?;
        if (b64 == null) return null;
        final path = await PhotoStorage.saveBytes(base64Decode(b64),
            ext: row['photo_ext'] as String? ?? '.jpg');
        written.add(path);
        return path;
      });
    } catch (_) {
      for (final p in written) {
        await PhotoStorage.delete(p);
      }
      rethrow;
    }
    // The replaced coffees are gone: remove their photo files too.
    for (final p in oldPhotos) {
      await PhotoStorage.delete(p);
    }
    return imported;
  }
}
