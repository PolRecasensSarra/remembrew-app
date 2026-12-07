import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'coffee_repository.dart';
import 'photo_storage.dart';

/// JSON backup of the whole library (photos embedded as base64).
class BackupService {
  BackupService(this.repo);

  final CoffeeRepository repo;

  static const format = 'remembrew-backup';

  /// Format id used before the app was renamed; still accepted on import.
  static const legacyFormat = 'coffee-beans-log-backup';
  /// v3: equipment `defaults_json` holds only each drink's volume (ml).
  /// v4: wishlist.
  static const version = 4;

  /// Builds the backup document. When [includePhotos] is true, photo files
  /// are embedded so the backup can be restored on another phone.
  Future<Map<String, Object?>> buildBackup({bool includePhotos = true}) async {
    final tables = await repo.dumpTables();
    final coffees = <Map<String, Object?>>[];
    for (final row in tables['coffees']!) {
      final copy = Map<String, Object?>.from(row);
      final path = row['photo_path'] as String?;
      copy.remove('photo_path');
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
      'purchases': tables['purchases'],
      'equipment': tables['equipment'],
      'recipes': tables['recipes'],
      'wishlist': tables['wishlist'],
    };
  }

  Future<File> writeBackupFile(Directory dir) async {
    final data = await buildBackup();
    final stamp = DateTime.now().toIso8601String().split('T').first;
    final file = File(p.join(dir.path, 'remembrew-$stamp.json'));
    await file.writeAsString(const JsonEncoder.withIndent(' ').convert(data));
    return file;
  }

  /// Parses and restores a backup. Returns the number of coffees imported.
  Future<int> restore(Uint8List bytes, {required bool replace}) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const FormatException('The file is not valid JSON.');
    }
    if (decoded is! Map || !{format, legacyFormat}.contains(decoded['format'])) {
      throw const FormatException('This is not a Remembrew backup.');
    }
    // A newer app may have tables or columns this one does not know: say so
    // instead of failing half way with a database error.
    final fileVersion = decoded['version'];
    if (fileVersion is num && fileVersion > version) {
      throw const FormatException(
          'This backup is from a newer version of Remembrew. Update the app to import it.');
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
      imported = await repo.restoreTables({
        'coffees': table('coffees'),
        'coffee_origins': table('coffee_origins'),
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
