import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'db/app_database.dart';

/// The points where the legacy migration can be cut, for tests.
enum MigrationStep { claimed, databaseCopied, photosCopied, pathsRewritten, renamed, saved }

/// Where each account's library lives on this phone: one database
/// (`remembrew_<uid>.db`) and one photo folder (`photos/<uid>/`).
///
/// Synchronous file calls: a few small files, and nothing else runs meanwhile.
class LibraryFiles {
  LibraryFiles({
    required this.factory,
    required this.databasesDir,
    required this.documentsDir,
    required this.prefs,
    this.onStep,
  });

  /// The account that got the library from before accounts existed.
  static const ownerKey = 'legacyLibraryOwner';

  /// Set while that library is being moved: only this account may finish.
  static const claimKey = 'legacyLibraryClaim';

  /// A deleted account whose files are still to be removed.
  static const pendingDeleteKey = 'pendingLocalDelete';

  /// Settings that belong to an account (stored as `<uid>.<key>`).
  static const accountSettings = [
    'currency',
    'freshness',
    'freshnessNotifications',
    'reminderAsked',
    'recentSearches',
    'catalogLinked',
    'uploadDismissed',
    'uploadInvalid',
  ];

  final DatabaseFactory factory;
  final String databasesDir;
  final String documentsDir;
  final SharedPreferences prefs;
  final void Function(MigrationStep)? onStep;

  String databasePath(String uid) => p.join(databasesDir, 'remembrew_$uid.db');

  Directory photosDir(String uid) => Directory(p.join(documentsDir, 'photos', uid));

  File get _legacyDb => File(p.join(databasesDir, AppDatabase.fileName));

  Directory get _legacyPhotos => Directory(p.join(documentsDir, 'photos'));

  int get _grindMax => prefs.getInt('grindMax') ?? 13;

  /// Opens the library of [uid]. The first account on this phone takes the
  /// library and settings that were there before.
  Future<Database> open(String uid, {bool singleInstance = true}) async {
    await _migrateLegacy(uid);
    return AppDatabase.open(factory, databasePath(uid),
        legacyGrindMax: _grindMax, singleInstance: singleInstance);
  }

  /// Removes the database and photos of [uid] (the account was deleted).
  Future<void> delete(String uid) async {
    await factory.deleteDatabase(databasePath(uid));
    final photos = photosDir(uid);
    if (photos.existsSync()) photos.deleteSync(recursive: true);
    for (final key in accountSettings) {
      await prefs.remove('$uid.$key');
    }
    if (prefs.getString(claimKey) == uid) await prefs.remove(claimKey);
    await prefs.remove(pendingDeleteKey);
  }

  /// Finishes a deletion that was cut short.
  Future<void> finishPendingDelete() async {
    final uid = prefs.getString(pendingDeleteKey);
    if (uid != null) await delete(uid);
  }

  /// Moves the library from before accounts to [uid], once. Copies first and
  /// removes the old files last, so it can be cut at any point and repeated.
  Future<void> _migrateLegacy(String uid) async {
    if (prefs.getString(ownerKey) != null) {
      await _deleteLegacy();
      return;
    }
    final claim = prefs.getString(claimKey);
    if (claim != null && claim != uid) return;
    await prefs.setString(claimKey, uid);
    onStep?.call(MigrationStep.claimed);

    if (_legacyDb.existsSync()) {
      // Opening it once applies pending upgrades and any unfinished write.
      final old = await AppDatabase.open(factory, _legacyDb.path, legacyGrindMax: _grindMax);
      await old.close();

      final target = databasePath(uid);
      final tmp = '$target.tmp';
      await factory.deleteDatabase(tmp);
      _legacyDb.copySync(tmp);
      onStep?.call(MigrationStep.databaseCopied);

      final photos = photosDir(uid)..createSync(recursive: true);
      for (final file in _legacyPhotos.listSync().whereType<File>()) {
        file.copySync(p.join(photos.path, p.basename(file.path)));
      }
      onStep?.call(MigrationStep.photosCopied);

      await _rewritePhotoPaths(tmp, photos.path);
      onStep?.call(MigrationStep.pathsRewritten);

      File(tmp).renameSync(target);
      onStep?.call(MigrationStep.renamed);
    }

    for (final key in accountSettings) {
      final value = prefs.get(key);
      switch (value) {
        case final String v:
          await prefs.setString('$uid.$key', v);
        case final bool v:
          await prefs.setBool('$uid.$key', v);
        case final List<Object?> v:
          await prefs.setStringList('$uid.$key', v.cast<String>());
        default:
          break;
      }
    }
    await prefs.setString(ownerKey, uid);
    await prefs.remove(claimKey);
    onStep?.call(MigrationStep.saved);
    await _deleteLegacy();
  }

  Future<void> _rewritePhotoPaths(String dbPath, String photos) async {
    final db = await factory.openDatabase(dbPath);
    try {
      final rows = await db.query('coffees',
          columns: ['id', 'photo_path'], where: 'photo_path IS NOT NULL');
      for (final row in rows) {
        final old = row['photo_path'] as String;
        if (p.basename(p.dirname(old)) != 'photos') continue;
        await db.update('coffees', {'photo_path': p.join(photos, p.basename(old))},
            where: 'id = ?', whereArgs: [row['id']]);
      }
    } finally {
      await db.close();
    }
  }

  /// Removes the old database and loose photos. Account folders stay.
  Future<void> _deleteLegacy() async {
    if (_legacyDb.existsSync()) await factory.deleteDatabase(_legacyDb.path);
    if (_legacyPhotos.existsSync()) {
      for (final file in _legacyPhotos.listSync().whereType<File>()) {
        file.deleteSync();
      }
    }
    for (final key in accountSettings) {
      await prefs.remove(key);
    }
  }
}
