import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Stores bag photos inside the app documents directory.
class PhotoStorage {
  /// Where photos live; replaced in tests.
  @visibleForTesting
  static Future<Directory> Function() documentsDirectory = getApplicationDocumentsDirectory;

  /// HTTP client for [download]; replaced in tests.
  @visibleForTesting
  static http.Client Function() httpClient = http.Client.new;

  /// The signed-in account's uid: its photos go in `photos/<uid>/`. Null
  /// without accounts.
  static String? accountFolder;

  static Future<Directory> _dir() async {
    final docs = await documentsDirectory();
    final dir = Directory(p.join(docs.path, 'photos', accountFolder ?? ''));
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  static int _lastStamp = 0;

  /// A path in [dir] no photo uses yet. The clock alone is not enough: on
  /// Windows two calls can read the same microsecond, and the second photo
  /// would overwrite the first.
  static String _newPath(Directory dir, String ext) {
    var stamp = DateTime.now().microsecondsSinceEpoch;
    if (stamp <= _lastStamp) stamp = _lastStamp + 1;
    String path(int s) => p.join(dir.path, 'coffee_$s$ext');
    while (File(path(stamp)).existsSync()) {
      stamp++;
    }
    _lastStamp = stamp;
    return path(stamp);
  }

  /// Copies a picked file into app storage and returns the new path.
  static Future<String> importFile(String sourcePath) async {
    final dir = await _dir();
    final ext = p.extension(sourcePath).isEmpty ? '.jpg' : p.extension(sourcePath);
    final target = _newPath(dir, ext);
    await File(sourcePath).copy(target);
    return target;
  }

  static Future<String> saveBytes(Uint8List bytes, {String ext = '.jpg'}) async {
    final dir = await _dir();
    final target = _newPath(dir, ext);
    await File(target).writeAsBytes(bytes);
    return target;
  }

  /// Downloads a remote image (e.g. Open Food Facts front picture).
  /// Returns null on any failure: a photo is never essential.
  static Future<String?> download(String url) async {
    final client = httpClient();
    try {
      final res = await client
          .get(Uri.parse(url), headers: {'User-Agent': 'Remembrew/1.0'})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
      final ext = p.extension(Uri.parse(url).path);
      return saveBytes(res.bodyBytes, ext: ext.isEmpty ? '.jpg' : ext);
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static Future<void> delete(String? path) async {
    if (path == null) return;
    try {
      final f = File(path);
      if (f.existsSync()) await f.delete();
    } catch (_) {}
  }
}
