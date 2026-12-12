import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../domain/catalog_coffee.dart';
import '../api/content_client.dart';

/// The catalog photos kept on this phone, shared by all accounts. They are
/// only copies of what is published: never written to a coffee's `photo_path`,
/// so they stay out of backups and are never taken for the user's own.
class CatalogPhotos {
  CatalogPhotos({
    required this.content,
    required this.directory,
    this.limit = 50 * 1024 * 1024,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const folderName = 'catalog_photos';

  /// Downloads running at the same time, at most.
  static const parallel = 4;

  final ContentClient content;
  final Directory directory;

  /// The least used photos are deleted above this many bytes.
  final int limit;
  final DateTime Function() _now;

  /// The photos that are never deleted: those the open library shows. See
  /// [libraryCatalogPhotos].
  Future<Set<String>> Function()? keep;

  final _running = <String, Future<File?>>{};
  final _waiting = Queue<Completer<void>>();
  var _active = 0;
  Future<void> _trimming = Future.value();

  /// `<folder>-front.webp` for `/img/<folder>/front.webp`.
  static String fileName(String path) => path.split('/').skip(2).join('-');

  File _file(String path) => File(p.join(directory.path, fileName(path)));

  /// The photo if it is already here, marking it as used.
  File? cached(String path) {
    if (!CatalogPhoto.pathPattern.hasMatch(path)) return null;
    final file = _file(path);
    try {
      final stat = file.statSync();
      if (stat.type == FileSystemEntityType.notFound) return null;
      // Its date says when it was last used; once an hour is precise enough.
      if (_now().difference(stat.modified) > const Duration(hours: 1)) {
        file.setLastModifiedSync(_now());
      }
    } on FileSystemException {
      return null;
    }
    return file;
  }

  /// The photo, downloaded when it is not here; null when it could not be.
  /// Asking again while it is on its way does not download it twice.
  Future<File?> fetch(String path) {
    final here = cached(path);
    if (here != null) return Future.value(here);
    return _running[path] ??= _download(path).whenComplete(() {
      _running.remove(path);
    });
  }

  Future<File?> _download(String path) async {
    if (!CatalogPhoto.pathPattern.hasMatch(path)) return null;
    await _takeTurn();
    try {
      final bytes = await content.image(path);
      if (!_isWebp(bytes)) return null;
      await directory.create(recursive: true);
      final file = _file(path);
      // Written aside first: a photo is either whole or not there.
      final temp = File('${file.path}.tmp');
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
      await (_trimming = _trimming.then((_) => _trim(file)));
      return file;
    } catch (_) {
      // The drawing is shown instead.
      return null;
    } finally {
      _endTurn();
    }
  }

  static bool _isWebp(Uint8List bytes) =>
      bytes.length > 12 &&
      String.fromCharCodes(bytes, 0, 4) == 'RIFF' &&
      String.fromCharCodes(bytes, 8, 12) == 'WEBP';

  Future<void> _takeTurn() async {
    if (_active < parallel) {
      _active++;
      return;
    }
    final turn = Completer<void>();
    _waiting.add(turn);
    await turn.future;
  }

  void _endTurn() {
    if (_waiting.isEmpty) {
      _active--;
    } else {
      _waiting.removeFirst().complete();
    }
  }

  /// Deletes the least used photos until they fit in [limit], sparing [keep]
  /// and [newest].
  Future<void> _trim(File newest) async {
    try {
      final files = <(File, FileStat)>[];
      var total = 0;
      await for (final entry in directory.list()) {
        if (entry is! File || entry.path.endsWith('.tmp')) continue;
        final stat = await entry.stat();
        files.add((entry, stat));
        total += stat.size;
      }
      if (total <= limit) return;
      final spared = {
        p.basename(newest.path),
        for (final path in await keep?.call() ?? const <String>{}) fileName(path),
      };
      files.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      for (final (file, stat) in files) {
        if (total <= limit) break;
        if (spared.contains(p.basename(file.path))) continue;
        await file.delete();
        total -= stat.size;
      }
    } catch (_) {
      // Tried again with the next photo.
    }
  }
}

/// The catalog photos of the coffees of [library] that have none of their own.
Future<Set<String>> libraryCatalogPhotos(Database library) async {
  final rows = await library.query(
    'coffees',
    columns: ['catalog_snapshot'],
    where: "catalog_snapshot IS NOT NULL AND (photo_path IS NULL OR photo_path = '')",
  );
  return {
    for (final row in rows)
      if (CatalogPhoto.ofSnapshot(row['catalog_snapshot'] as String?) case final photo?) ...[
        photo.front,
        photo.thumb,
      ],
  };
}
