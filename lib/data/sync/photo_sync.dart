import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../catalog/photo_encoder.dart';
import '../coffee_repository.dart';
import '../photo_storage.dart';
import 'library_photo_api.dart';
import 'library_store.dart';

/// How a round of [PhotoSync.run] ended: nothing left, more left (the cap per
/// pass, or the lock was lost), or a photo gave an error to try again later.
enum PhotoRound { done, more, failed }

/// Moves the user's own coffee photos between this phone and the cloud (card
/// BumxdFXf): deletes, downloads of the ones this phone lacks and uploads of
/// new photos. Only with the app open. A photo never makes the sync of the
/// library fail.
class PhotoSync {
  PhotoSync({
    required this.repository,
    required this.api,
    required this.encoder,
  });

  final CoffeeRepository repository;
  final LibraryPhotoApi api;

  /// The same encoder as the catalog submissions: WebP, ≤ 1200 px, ≤ 120 KB.
  final PhotoEncoder encoder;

  /// Photos per kind and pass.
  static const perPass = 30;

  /// Coffees that could not be encoded or passed the cloud's limit, until the
  /// app is opened again.
  final _skip = <String>{};

  static const _uploadFrom =
      'FROM coffees WHERE photo_path IS NOT NULL '
      'AND photo_local_id IS NULL '
      "AND uuid NOT IN (SELECT uuid FROM sync_outbox WHERE kind = 'coffee')";

  Future<List<Map<String, Object?>>> _uploads() async => [
    for (final r in await repository.db.rawQuery(
      'SELECT uuid, photo_path $_uploadFrom ORDER BY id',
    ))
      if (!_skip.contains(r['uuid'])) r,
  ];

  /// Something is still to upload or delete.
  Future<bool> hasPending() async {
    if ((await repository.db.query('photo_deletes', limit: 1)).isNotEmpty) {
      return true;
    }
    return (await _uploads()).isNotEmpty;
  }

  /// One round of deletes, downloads and uploads. [renew] keeps the sync
  /// lock; when it says false, stop (`more`). A photo that gives an error
  /// (not a 404 or a 409) ends the round as `failed`; a lost session is thrown.
  Future<PhotoRound> run(Future<bool> Function() renew) async {
    var more = false;
    try {
      more = await _deletes(renew) | more;
      // Uploads last: the cloud limits them, and that must not stop the rest.
      more = await _download(renew) | more;
      more = await _upload(renew) | more;
    } on _Stop {
      return PhotoRound.more;
    } on SessionExpired {
      rethrow;
    } catch (e) {
      debugPrint('Photo not synced: $e');
      return PhotoRound.failed;
    }
    return more ? PhotoRound.more : PhotoRound.done;
  }

  Future<bool> _deletes(Future<bool> Function() renew) async {
    final rows = await repository.db.query('photo_deletes');
    for (final row in rows.take(perPass)) {
      final uuid = row['uuid'] as String;
      final fresh = await repository.db.rawQuery(
        'SELECT 1 FROM coffees WHERE uuid = ? AND photo_path IS NOT NULL '
        'AND photo_local_id IS NULL',
        [uuid],
      );
      // A new photo waits to be uploaded: it replaces the one in the cloud.
      if (fresh.isEmpty) await api.delete(uuid);
      await repository.db.delete(
        'photo_deletes',
        where: 'uuid = ?',
        whereArgs: [uuid],
      );
      if (!await renew()) throw const _Stop();
    }
    return rows.length > perPass;
  }

  Future<bool> _upload(Future<bool> Function() renew) async {
    final candidates = await _uploads();
    for (final row in candidates.take(perPass)) {
      final uuid = row['uuid'] as String, path = row['photo_path'] as String;
      if (!File(path).existsSync()) {
        await repository.db.update(
          'coffees',
          {'photo_path': null},
          where: 'uuid = ? AND photo_path = ?',
          whereArgs: [uuid, path],
        );
        continue;
      }
      final bytes = await encoder.encode(path);
      if (bytes == null) {
        _skip.add(uuid);
        debugPrint('Photo of $uuid could not be encoded');
        continue;
      }
      final String id;
      try {
        id = await api.upload(uuid, bytes);
      } on ApiNotFound {
        // The coffee is not in the cloud yet: another pass.
        continue;
      } on ApiConflict {
        _skip.add(uuid);
        continue;
      }
      // The triggers note the coffee in `sync_outbox`: its photo_id goes up too.
      await repository.update(
        (txn) async =>
            await txn.rawUpdate(
              'UPDATE coffees SET photo_id = ?1, photo_local_id = ?1 '
              'WHERE uuid = ?2 AND photo_path = ?3 AND photo_local_id IS NULL',
              [id, uuid, path],
            ) >
            0,
      );
      if (!await renew()) throw const _Stop();
    }
    return candidates.length > perPass;
  }

  Future<bool> _download(Future<bool> Function() renew) async {
    final candidates = await repository.db.rawQuery(
      'SELECT uuid, photo_path, photo_id FROM coffees WHERE photo_id IS NOT NULL '
      'AND photo_local_id IS NOT photo_id '
      'AND (photo_path IS NULL OR photo_local_id IS NOT NULL) ORDER BY id',
    );
    for (final row in candidates.take(perPass)) {
      final uuid = row['uuid'] as String, wanted = row['photo_id'] as String;
      final photo = await api.download(uuid);
      if (photo == null) {
        // The cloud has none: stop asking until the id changes.
        await repository.update((txn) async {
          await setApplying(txn, true);
          await txn.rawUpdate(
            'UPDATE coffees SET photo_local_id = photo_id WHERE uuid = ? AND photo_id = ?',
            [uuid, wanted],
          );
          await setApplying(txn, false);
          return false;
        });
      } else {
        final (id, bytes) = photo;
        final path = await PhotoStorage.saveBytes(bytes, ext: '.webp');
        String? old;
        var stored = false;
        await repository.update((txn) async {
          await setApplying(txn, true);
          final now = (await txn.query(
            'coffees',
            columns: ['photo_path', 'photo_local_id'],
            where: 'uuid = ?',
            whereArgs: [uuid],
          )).firstOrNull;
          if (now != null &&
              (now['photo_path'] == null || now['photo_local_id'] != null)) {
            old = now['photo_path'] as String?;
            await txn.update(
              'coffees',
              {'photo_path': path, 'photo_local_id': id},
              where: 'uuid = ?',
              whereArgs: [uuid],
            );
            stored = true;
          }
          await setApplying(txn, false);
          return stored;
        });
        // The user put another photo meanwhile: this one is not needed.
        await PhotoStorage.delete(stored ? old : path);
      }
      if (!await renew()) throw const _Stop();
    }
    return candidates.length > perPass;
  }
}

class _Stop implements Exception {
  const _Stop();
}
