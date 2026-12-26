import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../l10n/l10n.dart';
import 'coffee_repository.dart';
import 'photo_storage.dart';

/// JSON backup of the whole library (photos embedded as base64).
class BackupService {
  BackupService(this.repo);

  final CoffeeRepository repo;

  static const format = 'brewari-backup';

  /// The only version read: nobody has an older backup. v5 is the shape of the
  /// shared catalog (see schema v10): uuids and formats in `coffee_packages`.
  /// The admin panel reads backups too: raise its version with this one.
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
    if (decoded is! Map || decoded['format'] != format) {
      throw FormatException(l10n.backupNotOurs);
    }
    // A newer app may have tables or columns this one does not know: say so
    // instead of failing half way with a database error.
    final fileVersion = decoded['version'];
    if (fileVersion is num && fileVersion > version) {
      throw FormatException(
          l10n.backupNewer);
    }
    if (fileVersion != version) throw FormatException(l10n.backupNotOurs);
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
      imported = await repo.restoreTables({
        'coffees': table('coffees'),
        'coffee_origins': table('coffee_origins'),
        'coffee_packages': table('coffee_packages'),
        'purchases': table('purchases'),
        'equipment': table('equipment'),
        'recipes': table('recipes'),
        'wishlist': table('wishlist'),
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
