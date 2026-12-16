import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:remembrew/data/photo_storage.dart';

void main() {
  late Directory docs;

  setUp(() {
    docs = Directory.systemTemp.createTempSync('remembrew_photos_');
    PhotoStorage.documentsDirectory = () async => docs;
  });

  tearDown(() {
    if (docs.existsSync()) docs.deleteSync(recursive: true);
  });


  test('saveBytes writes into the photos folder', () async {
    final path = await PhotoStorage.saveBytes(Uint8List.fromList([1, 2, 3]), ext: '.png');
    expect(p.dirname(path), p.join(docs.path, 'photos'));
    expect(p.extension(path), '.png');
    expect(File(path).readAsBytesSync(), [1, 2, 3]);
  });

  test('importFile copies and keeps the extension, defaulting to .jpg', () async {
    final src = File(p.join(docs.path, 'picked.webp'))..writeAsBytesSync([9]);
    final copy = await PhotoStorage.importFile(src.path);
    expect(copy, isNot(src.path));
    expect(p.extension(copy), '.webp');
    expect(File(copy).readAsBytesSync(), [9]);
    expect(src.existsSync(), isTrue);

    final bare = File(p.join(docs.path, 'noext'))..writeAsBytesSync([7]);
    expect(p.extension(await PhotoStorage.importFile(bare.path)), '.jpg');
  });

  test('every saved photo gets its own name', () async {
    // Saved in a row, faster than the clock ticks on some systems: none may
    // overwrite another.
    final paths = [
      for (var i = 0; i < 20; i++) await PhotoStorage.saveBytes(Uint8List.fromList([i])),
    ];
    expect(paths.toSet(), hasLength(20));
    for (final (i, path) in paths.indexed) {
      expect(File(path).readAsBytesSync(), [i]);
    }
  });

  test('delete removes the file and ignores null or missing paths', () async {
    final path = await PhotoStorage.saveBytes(Uint8List.fromList([1]));
    await PhotoStorage.delete(path);
    expect(File(path).existsSync(), isFalse);
    await PhotoStorage.delete(path);
    await PhotoStorage.delete(null);
  });
}
