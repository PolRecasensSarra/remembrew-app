import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/catalog/photo_encoder.dart';

void main() {
  late String photo;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('remembrew_photo_');
    addTearDown(() => dir.deleteSync(recursive: true));
    photo = '${dir.path}/a.jpg';
    File(photo).writeAsBytesSync([1]);
  });

  final calls = <(int, int)>[];
  setUp(calls.clear);

  WebpPhotoEncoder encoder(int Function(int quality) length, {(int, int) size = (1600, 1200)}) =>
      WebpPhotoEncoder(
        sizeOf: (_) async => size,
        compress: (_, side, quality) async {
          calls.add((side, quality));
          return Uint8List(length(quality));
        },
      );

  test('the long side ends at 1200, either way up', () async {
    await encoder((_) => 10).encode(photo);
    await encoder((_) => 10, size: (1200, 1600)).encode(photo);
    await encoder((_) => 10, size: (800, 600)).encode(photo);
    expect(calls, [(900, 80), (900, 80), (600, 80)]);
  });

  test('lower qualities until it fits', () async {
    final bytes = await encoder((q) => q > 50 ? 200000 : 1000).encode(photo);
    expect(bytes, hasLength(1000));
    expect(calls.map((c) => c.$2), [80, 65, 50]);
  });

  test('none when it never fits, without the file or on a failure', () async {
    expect(await encoder((_) => 200000).encode(photo), isNull);
    expect(await encoder((_) => 1).encode('$photo.gone'), isNull);
    final broken = WebpPhotoEncoder(
      sizeOf: (_) async => throw StateError('no'),
      compress: (_, _, _) async => null,
    );
    expect(await broken.encode(photo), isNull);
  });
}
