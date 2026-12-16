import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

import 'catalog_schema.g.dart' show CatalogLimits;

/// Makes the photo that goes with a submission.
abstract interface class PhotoEncoder {
  /// The photo at [path] as a small WebP, or null to send the coffee without
  /// one.
  Future<Uint8List?> encode(String path);
}

/// The longest side the Coffee DB takes.
const maxPhotoSide = 1200;

/// Tried in this order until the photo fits in [CatalogLimits.photoBytes].
const photoQualities = [80, 65, 50];

/// WebP with the Android encoder.
class WebpPhotoEncoder implements PhotoEncoder {
  WebpPhotoEncoder({
    Future<Uint8List?> Function(String path, int side, int quality)? compress,
    Future<(int, int)> Function(String path)? sizeOf,
  })  : _compress = compress ?? _compressWithPlugin,
        _sizeOf = sizeOf ?? _imageSize;

  final Future<Uint8List?> Function(String path, int side, int quality) _compress;
  final Future<(int, int)> Function(String path) _sizeOf;

  @override
  Future<Uint8List?> encode(String path) async {
    try {
      if (!File(path).existsSync()) return null;
      final (width, height) = await _sizeOf(path);
      // The plugin takes a minimum for both sides: the short side that leaves
      // the long one at [maxPhotoSide] (the same before and after rotating).
      final short = min(width, height);
      final long = max(width, height);
      final side = long <= maxPhotoSide ? short : short * maxPhotoSide ~/ long;
      for (final quality in photoQualities) {
        final bytes = await _compress(path, max(side, 1), quality);
        if (bytes != null && bytes.length <= CatalogLimits.photoBytes) return bytes;
      }
    } catch (e) {
      debugPrint('Photo not sent: $e');
    }
    return null;
  }

  static Future<Uint8List?> _compressWithPlugin(String path, int side, int quality) =>
      FlutterImageCompress.compressWithFile(
        path,
        minWidth: side,
        minHeight: side,
        quality: quality,
        format: CompressFormat.webp,
      );

  static Future<(int, int)> _imageSize(String path) async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final image = await ui.ImageDescriptor.encoded(buffer);
    final size = (image.width, image.height);
    image.dispose();
    buffer.dispose();
    return size;
  }
}
