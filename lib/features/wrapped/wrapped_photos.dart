import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../data/catalog/catalog_photos.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/models.dart';
import '../../domain/wrapped.dart';
import 'wrapped_paint.dart';

/// The photo of a coffee, ready to draw, and its main colour.
typedef WrappedPhoto = ({ui.Image? image, Color tint});

/// The photos Wrapped shows, by the id of their coffee.
class WrappedPhotos {
  WrappedPhotos(this._photos);
  final Map<int, WrappedPhoto> _photos;

  static const none = (image: null, tint: wrappedBrown);

  WrappedPhoto of(Coffee coffee) => _photos[coffee.id] ?? none;

  void dispose() {
    for (final p in _photos.values) {
      p.image?.dispose();
    }
  }
}

/// The coffees on the wall of photos, 24 places. With many, neighbours in time
/// are kept apart.
List<Coffee> wallCoffees(List<Coffee> coffees) {
  final n = coffees.length, step = n > 9 ? 7 : 1;
  return [for (var i = 0; i < 24; i++) coffees[(i * step + i ~/ n) % n]];
}

/// Waits three seconds at most: a photo that is late, broken or missing is
/// left out for good.
Future<WrappedPhotos> loadWrappedPhotos(
  WrappedData data,
  CatalogPhotos? photos, {
  Duration limit = const Duration(seconds: 3),
}) async {
  final coffees = {
    for (final c in [
      ...wallCoffees(data.coffees),
      ...data.top,
      if (data.highs.isNotEmpty) data.highs.first.coffee,
      if (data.roasters.isNotEmpty) ...data.roasters.first.coffees.take(3),
    ])
      c.id!: c,
  };
  final ready = <int, WrappedPhoto>{};
  var closed = false;
  Future<void> load(Coffee coffee) async {
    final photo = await _load(coffee, photos, coffee.id == data.top.first.id ? 1000 : 480);
    if (photo == null) return;
    if (closed) {
      photo.image?.dispose();
    } else {
      ready[coffee.id!] = photo;
    }
  }

  await Future.wait([for (final c in coffees.values) load(c)]).timeout(limit, onTimeout: () => const []);
  closed = true;
  return WrappedPhotos(ready);
}

Future<WrappedPhoto?> _load(Coffee coffee, CatalogPhotos? photos, int width) async {
  try {
    final file = await _file(coffee, photos);
    if (file == null) return null;
    final image = await _decode(await file.readAsBytes(), width);
    return (image: image, tint: await photoTint(image));
  } catch (_) {
    return null;
  }
}

/// The user's own photo, else the one of the catalog.
Future<File?> _file(Coffee coffee, CatalogPhotos? photos) async {
  final path = coffee.photoPath;
  if (path != null && File(path).existsSync()) return File(path);
  final published = CatalogPhoto.ofSnapshot(coffee.catalogSnapshot);
  if (published == null || photos == null) return null;
  return photos.cached(published.front) ??
      await photos.fetch(published.front) ??
      photos.cached(published.thumb);
}

Future<ui.Image> _decode(Uint8List bytes, int width) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  // It also disposes of the buffer.
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (w, h) => ui.TargetImageSize(width: math.min(w, width)),
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// The main colour of the middle of [photo], where the bag is: the vivid ones
/// when there are enough of them.
Future<Color> photoTint(ui.Image photo) async {
  try {
    const side = 40;
    final w = photo.width.toDouble(), h = photo.height.toDouble();
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      photo,
      Rect.fromLTRB(w * .25, h * .3, w * .75, h * .75),
      const Rect.fromLTWH(0, 0, side + .0, side + .0),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    final small = await picture.toImage(side, side);
    picture.dispose();
    final bytes = await small.toByteData();
    small.dispose();
    final all = <(int, int, int)>[
      for (var i = 0; i < side * side; i++)
        (bytes!.getUint8(i * 4), bytes.getUint8(i * 4 + 1), bytes.getUint8(i * 4 + 2)),
    ];
    final vivid = [
      for (final (r, g, b) in all)
        if (_isVivid(math.max(r, math.max(g, b)), math.min(r, math.min(g, b)))) (r, g, b),
    ];
    final pixels = vivid.length > 400 ? vivid : all
      ..sort((a, b) => (a.$1 + a.$2 + a.$3).compareTo(b.$1 + b.$2 + b.$3));
    final (r, g, b) = pixels[pixels.length ~/ 2];
    return Color.fromARGB(255, r, g, b);
  } catch (_) {
    return wrappedBrown;
  }
}

bool _isVivid(int high, int low) => high > 120 && (high - low) / high > .45;

/// A photo filling a box of round corners.
class PhotoTile extends StatelessWidget {
  const PhotoTile(
    this.photo, {
    super.key,
    this.width,
    this.height,
    required this.radius,
    this.border = 0,
    this.shadow,
  });
  final WrappedPhoto photo;
  final double? width, height;
  final double radius;

  /// The width of a cream frame.
  final double border;
  final BoxShadow? shadow;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: CustomPaint(
      painter: _PhotoPainter(photo, radius, border, shadow),
      // Without a child it would shrink to nothing.
      size: Size.infinite,
    ),
  );
}

class _PhotoPainter extends CustomPainter {
  const _PhotoPainter(this.photo, this.radius, this.border, this.shadow);
  final WrappedPhoto photo;
  final double radius, border;
  final BoxShadow? shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size, shape = RRect.fromRectAndRadius(box, Radius.circular(radius));
    if (shadow case final shadow?) {
      canvas.drawRRect(shape.shift(shadow.offset), shadow.toPaint());
    }
    if (border > 0) canvas.drawRRect(shape, fillOf(wrappedCream));
    final inside = shape.deflate(border), area = inside.outerRect;
    canvas.save();
    canvas.clipRRect(inside);
    canvas.drawRect(area, fillOf(photo.tint));
    final image = photo.image;
    canvas.translate(area.left, area.top);
    if (image == null) {
      paintNoPhoto(canvas, area.size);
    } else {
      paintImage(
        canvas: canvas,
        rect: Offset.zero & area.size,
        image: image,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PhotoPainter old) =>
      old.photo != photo ||
      old.radius != radius ||
      old.border != border ||
      old.shadow != shadow;
}
