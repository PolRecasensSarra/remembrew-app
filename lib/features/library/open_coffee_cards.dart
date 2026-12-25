import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/freshness.dart';
import '../../domain/models.dart';
import '../../domain/tasting_words.dart';
import '../../l10n/l10n.dart';
import '../common/catalog_photo.dart';
import '../common/equipment_glyph.dart';
import '../common/widgets.dart';
import '../discover/discover_cards.dart' show photoTone;

/// The open bags of At home: one card across the page, or several side by side
/// with a glimpse of the next.
class OpenCoffeeCards extends StatelessWidget {
  const OpenCoffeeCards(this.items, {super.key});
  final List<CoffeeListItem> items;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final width = box.maxWidth - 32;
      if (items.length == 1) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OpenCoffeeCard(items.first, width: width),
        );
      }
      return SingleChildScrollView(
        key: const PageStorageKey('open-coffees'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        // All as tall as the tallest.
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [for (final i in items) OpenCoffeeCard(i, width: width - 36)],
          ),
        ),
      );
    },
  );
}

/// An open bag: its photo across the card and its freshness as a bar.
class OpenCoffeeCard extends StatelessWidget {
  const OpenCoffeeCard(this.item, {super.key, required this.width});
  final CoffeeListItem item;
  final double width;

  static const photoHeight = 176.0;

  @override
  Widget build(BuildContext context) {
    final c = item.coffee;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final freshness = Freshness.of(
      c,
      form: item.bagForm,
      roastDate: item.roastDate,
      openedDate: item.openedDate,
    );
    final notes = c.roasterNotes.isNotEmpty ? c.roasterNotes : c.flavorTags;
    return SizedBox(
      width: width,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/coffee/${c.id}'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                children: [
                  SizedBox(
                    width: width,
                    height: photoHeight,
                    child: Hero(tag: 'coffee-thumb-${c.id}', child: _OpenPhoto(c)),
                  ),
                  if (c.isFavorite)
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: scheme.surface.withValues(alpha: 0.94),
                        ),
                        child: Icon(
                          Icons.favorite,
                          size: 19,
                          color: AppTheme.favoriteColor(context),
                          semanticLabel: l10n.favourite,
                        ),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            c.displayRoaster.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.labelSmall?.copyWith(color: scheme.outline),
                          ),
                        ),
                        if (c.rating != null) ...[
                          const SizedBox(width: 10),
                          RatingNumber(rating: c.rating!),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: c.name),
                          if (item.bagCount > 1)
                            TextSpan(
                              text: '  ×${item.bagCount}',
                              style: t.labelLarge?.copyWith(color: scheme.outline),
                            ),
                        ],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.titleLarge?.copyWith(
                        fontSize: 20,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    OriginFlags(origins: c.origins),
                    if (notes.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        noteLabels(notes).take(3).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall?.copyWith(fontStyle: FontStyle.italic),
                      ),
                    ],
                    if (item.favoriteRecipe != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          equipmentGlyph(item.favoriteRecipeType, size: 14, color: scheme.primary),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              item.favoriteRecipeTitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.labelMedium?.copyWith(color: scheme.primary),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (c.scaScore != null || c.isSpecialty) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: c.scaScore != null
                            ? ScaBadge(score: c.scaScore!)
                            : Text(
                                l10n.specialty,
                                style: t.labelSmall?.copyWith(color: scheme.tertiary),
                              ),
                      ),
                    ],
                    if (freshness != null) ...[
                      const SizedBox(height: 12),
                      OpenFreshness(freshness),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// How fresh an open bag is: the stages of its life, each as long as it lasts,
/// with a dot on today.
class OpenFreshness extends StatelessWidget {
  const OpenFreshness(this.freshness, {super.key});
  final Freshness freshness;

  /// Calendar days: in UTC, so a clock change does not lose one.
  static int _days(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

  /// The colour of a stage as text, readable on both themes.
  static Color _textColor(FreshnessStage stage, {required bool dark}) => switch (stage) {
    FreshnessStage.resting => dark ? const Color(0xFFB4C4D3) : const Color(0xFF566777),
    FreshnessStage.peak => dark ? const Color(0xFF8FD18F) : const Color(0xFF2F7A34),
    FreshnessStage.useSoon => dark ? const Color(0xFFFFC04D) : const Color(0xFF945F00),
    FreshnessStage.past => dark ? const Color(0xFFFF9A85) : const Color(0xFFB0432D),
  };

  @override
  Widget build(BuildContext context) {
    final f = freshness;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    Color barColor(FreshnessStage s) => dark ? _textColor(s, dark: true) : s.color;

    final rest = _days(f.roastDate, f.readyOn);
    final peak = _days(f.readyOn, f.useSoonFrom);
    final soon = _days(f.useSoonFrom, f.bestUntil);
    final total = max(1, rest + peak + soon);
    // At least a day, and at most as long as the rest, as in FreshnessTimeline.
    final past = f.stage == FreshnessStage.past ? _days(f.bestUntil, f.now).clamp(1, total) : 0;
    final at = past > 0 ? 1.0 : (_days(f.roastDate, f.now) / total).clamp(0.0, 1.0);
    final segments = [
      (FreshnessStage.resting, rest),
      (FreshnessStage.peak, peak),
      (FreshnessStage.useSoon, soon),
      (FreshnessStage.past, past),
    ].where((s) => s.$2 > 0);

    // "At its best · day 16": the stage, then the days.
    final parts = f.summary.split(' · ');
    final days = parts.last;
    const text = TextStyle(fontSize: 13, height: 1.35);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 14,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 4,
                child: Row(
                  spacing: 3,
                  children: [
                    for (final (stage, length) in segments)
                      Expanded(
                        flex: length,
                        child: Container(
                          height: 6,
                          decoration: BoxDecoration(
                            color: barColor(stage).withValues(alpha: stage == f.stage ? 1 : 0.28),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              // Today.
              Align(
                alignment: Alignment(at * 2 - 1, 0),
                child: Container(
                  key: const ValueKey('open-today'),
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: barColor(f.stage),
                    border: Border.all(color: scheme.surfaceContainerLow, width: 3),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 5),
        // With large text they go one under the other.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Text(
              parts.first,
              style: text.copyWith(
                fontWeight: FontWeight.w600,
                color: _textColor(f.stage, dark: dark),
              ),
            ),
            Text(
              days[0].toUpperCase() + days.substring(1),
              style: text.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ],
    );
  }
}

/// The photo of a bag, as [CoffeeThumb] picks it, on a wide stage.
class _OpenPhoto extends StatelessWidget {
  const _OpenPhoto(this.coffee);
  final Coffee coffee;

  @override
  Widget build(BuildContext context) {
    final path = coffee.photoPath;
    final drawing = CoffeeThumbDrawing(coffee: coffee);
    Widget wide(File file) => WidePhoto(file, fallback: drawing);
    final Widget photo;
    if (path != null && File(path).existsSync()) {
      photo = WidePhoto(File(path), framed: true, fallback: drawing);
    } else {
      final published = CatalogPhoto.ofSnapshot(coffee.catalogSnapshot);
      photo = published == null
          ? drawing
          : CatalogPhotoImage(
              path: published.front,
              builder: wide,
              // The small one is often here already.
              fallback: CatalogPhotoImage(path: published.thumb, builder: wide, fallback: drawing),
            );
    }
    // Also while it flies to the page of the coffee.
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      child: photo,
    );
  }
}

/// A photo across a wide space. With a plain background, as in a shop, its
/// square goes in the middle and the background goes on to both sides. Any other
/// photo is framed whole: going on with its sides would look broken.
class WidePhoto extends StatefulWidget {
  const WidePhoto(this.file, {super.key, this.framed = false, required this.fallback});
  final File file;

  /// Whether to frame it without looking at its background, as with the photos
  /// people take: a wall or a table is never as plain as the background of a shop.
  final bool framed;

  /// Shown when the file cannot be read as a photo.
  final Widget fallback;

  @override
  State<WidePhoto> createState() => _WidePhotoState();
}

class _WidePhotoState extends State<WidePhoto> {
  late final _listener = ImageStreamListener(
    (info, _) => _show(info),
    onError: (_, _) {
      if (mounted) setState(() => _failed = true);
    },
  );
  ImageStream? _stream;
  ImageInfo? _info;
  bool _plain = true;
  bool _failed = false;

  /// Whether each photo in memory has plain sides, so as to look only once.
  static final _plainOf = Expando<bool>();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(WidePhoto old) {
    super.didUpdateWidget(old);
    if (old.file.path != widget.file.path) _resolve();
  }

  void _resolve() {
    final stream = ResizeImage(
      FileImage(widget.file),
      width: 700,
    ).resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    // Kept first: a photo already in memory comes while the listener is added.
    _stream = stream;
    stream.addListener(_listener);
  }

  Future<void> _show(ImageInfo info) async {
    final completer = _stream?.completer;
    var plain = completer == null ? null : _plainOf[completer];
    if (plain == null && !widget.framed) {
      plain = await _hasPlainSides(info.image);
      if (completer != null) _plainOf[completer] = plain;
      // Another photo may have come in the meantime.
      if (!mounted || _stream?.completer != completer) return info.dispose();
    }
    if (!mounted) return info.dispose();
    setState(() {
      _info?.dispose();
      _info = info;
      _plain = plain ?? false;
      _failed = false;
    });
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.fallback;
    final image = _info?.image;
    if (image == null) return const SizedBox.expand();
    if (widget.framed || !_plain) return _FramedPhoto(image);
    return ColorFiltered(
      colorFilter: const ColorFilter.mode(photoTone, BlendMode.modulate),
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: _PhotoEdges(image)),
          Center(
            child: AspectRatio(
              aspectRatio: 1,
              // Fades into its edges at both sides.
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => const LinearGradient(
                  colors: [
                    Color(0x00000000),
                    Color(0xFF000000),
                    Color(0xFF000000),
                    Color(0x00000000),
                  ],
                  stops: [0, 0.07, 0.93, 1],
                ).createShader(rect),
                child: RawImage(image: image, fit: BoxFit.cover),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether both sides of the square in the middle of [image] are about the same
/// one colour from top to bottom, and so can go on past it. Never when the photo
/// is wide itself.
Future<bool> _hasPlainSides(ui.Image image) async {
  if (image.width > image.height * 1.2) return false;
  // The shadows of the photos of shops reach 23, and those taken at home start at 48.
  const most = 34;
  const n = 40;
  final square = min(image.width, image.height).toDouble();
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    image,
    Rect.fromLTWH((image.width - square) / 2, (image.height - square) / 2, square, square),
    Rect.fromLTWH(0, 0, n.toDouble(), n.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  final small = picture.toImageSync(n, n);
  picture.dispose();
  final data = await small.toByteData();
  small.dispose();
  if (data == null) return true;
  for (var channel = 0; channel < 3; channel++) {
    // Not the very edge, which may be a border of the file.
    final [left, right] = [
      for (final x in const [1, n - 3])
        [
          for (var y = 0; y < n; y++)
            (data.getUint8((y * n + x) * 4 + channel) +
                    data.getUint8((y * n + x + 1) * 4 + channel)) /
                2,
        ]..sort(),
    ];
    // Without the ends, as a sticker may reach a side.
    double spread(List<double> side) => side[n - 5] - side[4];
    if (spread(left) > most || spread(right) > most) return false;
    if ((left[n ~/ 2] - right[n ~/ 2]).abs() > most) return false;
  }
  return true;
}

/// The whole photo, of any shape, on a plain tone of the app.
class _FramedPhoto extends StatelessWidget {
  const _FramedPhoto(this.image);
  final ui.Image image;

  @override
  Widget build(BuildContext context) => Container(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    padding: const EdgeInsets.all(10),
    alignment: Alignment.center,
    child: AspectRatio(
      aspectRatio: image.width / image.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: ColorFiltered(
          colorFilter: const ColorFilter.mode(photoTone, BlendMode.modulate),
          child: RawImage(image: image, fit: BoxFit.cover),
        ),
      ),
    ),
  );
}

/// A thin strip of each side of the photo's square, stretched to the edge of
/// the space and blurred.
class _PhotoEdges extends CustomPainter {
  _PhotoEdges(this.image);
  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    final square = min(image.width, image.height).toDouble();
    final left = (image.width - square) / 2;
    final top = (image.height - square) / 2;
    final strip = square * 0.03;
    // The very edge may be a border of the file.
    final inset = square * 0.005;
    final side = max(0.0, (size.width - size.height) / 2);
    // Under the photo, for the fade, and out of the space, for the blur.
    final width = side + size.height * 0.25 + 30;
    final height = size.height + 8;
    final paint = Paint()
      ..filterQuality = FilterQuality.high
      ..imageFilter = ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6, tileMode: TileMode.clamp);
    canvas.clipRect(Offset.zero & size);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(left + inset, top, strip, square),
      Rect.fromLTWH(-30, -4, width, height),
      paint,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(left + square - inset - strip, top, strip, square),
      Rect.fromLTWH(size.width - width + 30, -4, width, height),
      paint,
    );
  }

  @override
  bool shouldRepaint(_PhotoEdges old) => old.image != image;
}
