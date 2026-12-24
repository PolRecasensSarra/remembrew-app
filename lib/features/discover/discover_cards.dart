import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../l10n/l10n.dart';
import '../common/catalog_photo.dart';
import '../common/widgets.dart';

/// The origin cards, in turn. White text reads at 6.9:1 on each.
const originColors = [
  Color(0xFF74523B), // brown (seed)
  Color(0xFF376435), // green
  Color(0xFF8A4541), // red
  Color(0xFF1D6365), // teal
  Color(0xFF785209), // ochre
  Color(0xFF7B4873), // plum
  Color(0xFF4C5B69), // slate
  Color(0xFF6E4C81), // violet
];

/// Multiplies every photo of Discover: a white background ends up a step below
/// the page, so that the photo has an edge.
const photoTone = Color(0xFFF0E9E4);

const _radius = BorderRadius.all(Radius.circular(16));

TextStyle _nameStyle(Color color) => TextStyle(
  fontSize: 15,
  height: 1.3,
  fontWeight: FontWeight.w600,
  letterSpacing: -0.1,
  color: color,
);

TextStyle _roasterStyle(Color color) => TextStyle(
  fontSize: 13,
  height: 1.35,
  fontWeight: FontWeight.w400,
  letterSpacing: 0,
  color: color,
);

/// What a line of text grows by with the text size of the phone.
double _growth(BuildContext context, double size, double height) =>
    (MediaQuery.textScalerOf(context).scale(size) - size) * height;

double _nameGrowth(BuildContext context) => _growth(context, 15, 1.3);
double _roasterGrowth(BuildContext context) => _growth(context, 13, 1.35);

/// The outline of a country: a path in a box of [width] by [height].
typedef CountryShape = ({double width, double height, String path});

/// The outlines of the Origins cards, by country code. Read once.
final countryShapesProvider = FutureProvider<Map<String, CountryShape>>((ref) async {
  final text = await rootBundle.loadString('assets/discover/country_shapes.json');
  final json = jsonDecode(text) as Map<String, dynamic>;
  return {
    for (final MapEntry(key: code, value: shape as Map<String, dynamic>) in json.entries)
      code: (
        width: (shape['w'] as num).toDouble(),
        height: (shape['h'] as num).toDouble(),
        path: shape['d'] as String,
      ),
  };
});

/// The colour behind the bag of a photo, by its path: read near the foot of
/// the square that shows. Null when it cannot be had.
final photoColorProvider = FutureProvider.autoDispose.family<Color?, String>((ref, path) async {
  final photos = ref.watch(catalogPhotosProvider);
  if (photos == null) return null;
  final file = photos.cached(path) ?? await photos.fetch(path);
  if (file == null) return null;
  try {
    final color = await _footColor(await file.readAsBytes());
    // Not read again each time its card comes back on screen.
    if (color != null && ref.mounted) ref.keepAlive();
    return color;
  } catch (_) {
    return null;
  }
});

Future<Color?> _footColor(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: 40);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final w = image.width;
      final h = image.height;
      final data = await image.toByteData();
      if (data == null) return null;
      final side = min(w, h);
      final y = ((h - side) / 2 + side * .94).round().clamp(0, h - 1);
      final from = ((w - side) / 2 + side * .08).round();
      final to = ((w - side) / 2 + side * .92).round();
      var r = 0, g = 0, b = 0;
      for (var x = from; x < to; x++) {
        final i = (y * w + x) * 4;
        if (data.getUint8(i + 3) < 250) return null;
        r += data.getUint8(i);
        g += data.getUint8(i + 1);
        b += data.getUint8(i + 2);
      }
      final all = (to - from) * 255;
      if (all <= 0) return null;
      return Color.from(
        alpha: 1,
        red: r / all * photoTone.r,
        green: g / all * photoTone.g,
        blue: b / all * photoTone.b,
      );
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

/// The title of a section of Discover, with an optional "See all".
class DiscoverTitle extends StatelessWidget {
  const DiscoverTitle(this.title, {super.key, this.onSeeAll});
  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Semantics(
      header: true,
      child: Text(
        title,
        style: TextStyle(
          fontSize: 21,
          height: 1.2,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          color: scheme.onSurface,
        ),
      ),
    );
    if (onSeeAll == null) {
      return Padding(padding: const EdgeInsets.fromLTRB(16, 32, 8, 12), child: text);
    }
    // "See all" is 48 high to touch; what it adds comes off the margins, so
    // that the title stays where it would be without it.
    final spare = max(0.0, (48 - MediaQuery.textScalerOf(context).scale(21) * 1.2) / 2);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 32 - spare, 8, 12 - spare),
      child: Row(
        children: [
          Expanded(child: text),
          TextButton(
            onPressed: onSeeAll,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 48),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
            ),
            child: Text(
              l10n.seeAll,
              style: DefaultTextStyle.of(context).style.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A card that is one thing to touch and to read aloud. The wave goes over
/// everything in it. With a [color] it is a box of that colour.
class _TapCard extends StatelessWidget {
  const _TapCard({required this.id, required this.onTap, required this.child, this.color});

  /// The key of the card.
  final String id;
  final VoidCallback onTap;
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final card = Stack(
      key: ValueKey(id),
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned.fill(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(borderRadius: _radius, onTap: onTap),
          ),
        ),
      ],
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: color == null
            ? card
            : Material(
                color: color,
                borderRadius: _radius,
                clipBehavior: Clip.antiAlias,
                child: card,
              ),
      ),
    );
  }
}

/// The photo of a coffee filling the space it is given, or its drawing.
/// Nothing ever goes over it.
class DiscoverPhoto extends StatelessWidget {
  const DiscoverPhoto(this.entry, {super.key, required this.width, this.thumb = false});
  final CatalogEntry entry;

  /// How wide it shows, to decode no more than that.
  final double width;
  final bool thumb;

  @override
  Widget build(BuildContext context) {
    final photo = entry.coffee.photo;
    final drawing = CoffeeThumbDrawing(coffee: entry.toCoffee());
    return ExcludeSemantics(
      child: SizedBox.expand(
        child: photo == null
            ? drawing
            : CatalogPhotoImage(
                path: thumb ? photo.thumb : photo.front,
                cacheWidth: (width * 3).round(),
                filter: const ColorFilter.mode(photoTone, BlendMode.modulate),
                fallback: drawing,
              ),
      ),
    );
  }
}

/// A coffee: its photo, name and roaster, and whether it is in the library.
class DiscoverCard extends ConsumerWidget {
  const DiscoverCard(this.entry, {super.key, required this.width, this.result = false});
  final CatalogEntry entry;
  final double width;

  /// A result of a search: it says when it is unverified.
  final bool result;

  /// The height of a row of these cards, some of them [withStatus].
  static double heightOf(BuildContext context, double width, {required bool withStatus}) {
    final line = _roasterGrowth(context);
    return width * 1.18 + 48 + _nameGrowth(context) + line + (withStatus ? 21 + line : 0);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final coffee = entry.toCoffee();
    final unopened = ref.watch(libraryCatalogBagsProvider.select((b) => b.value?[entry.id]));
    return SizedBox(
      width: width,
      child: _TapCard(
        id: '${result ? 'result' : 'bag'}-${entry.id}',
        onTap: () => context.push('/catalog/${entry.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: _radius,
              child: SizedBox(
                width: width,
                height: width * 1.18,
                child: DiscoverPhoto(entry, width: width),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              coffee.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _nameStyle(scheme.onSurface),
            ),
            Text(
              coffee.displayRoaster,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _roasterStyle(scheme.onSurfaceVariant),
            ),
            if (unopened != null) ...[
              const SizedBox(height: 3),
              Text(
                unopened ? l10n.unopenedBag : l10n.inYourLibrary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _roasterStyle(scheme.primary).copyWith(fontWeight: FontWeight.w600),
              ),
            ],
            if (result && !entry.coffee.verified) ...[
              const SizedBox(height: 4),
              const UnverifiedTag(),
            ],
          ],
        ),
      ),
    );
  }
}

/// A coffee of For you: the photo runs into a box of its own colour.
class ForYouCard extends ConsumerWidget {
  const ForYouCard(this.entry, {super.key});
  final CatalogEntry entry;

  static const _width = 148.0;

  /// The last 16 % of the photo fades into the colour.
  static const _fadeTop = _width * .84;

  static double heightOf(BuildContext context) =>
      200 + _nameGrowth(context) + _roasterGrowth(context);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = entry.coffee.photo;
    final read = photo == null ? null : ref.watch(photoColorProvider(photo.front)).value;
    final color = read ?? Theme.of(context).colorScheme.surfaceContainer;
    final ink = color.computeLuminance() < .2 ? Colors.white : const Color(0xFF1F1511);
    final coffee = entry.toCoffee();
    return SizedBox(
      width: _width,
      height: heightOf(context),
      child: _TapCard(
        id: 'bag-${entry.id}',
        color: color,
        onTap: () => context.push('/catalog/${entry.id}'),
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              width: _width,
              height: _width,
              child: DiscoverPhoto(entry, width: _width),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: _fadeTop,
              // One more than the photo, so that its edge never shows.
              height: _width - _fadeTop + 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [color.withValues(alpha: 0), color],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 10,
              bottom: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    coffee.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _nameStyle(ink),
                  ),
                  Text(
                    coffee.displayRoaster,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _roasterStyle(ink.withValues(alpha: .82)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A roaster: four of its bags in a mosaic, and its name.
class RoasterCard extends StatelessWidget {
  const RoasterCard(this.roaster, {super.key, required this.onTap});
  final DiscoverRoaster roaster;
  final VoidCallback onTap;

  static double heightOf(BuildContext context) => 158 + _nameGrowth(context);

  Widget _tile(int i) => SizedBox.square(
    dimension: 63,
    child: i < roaster.covers.length
        ? DiscoverPhoto(roaster.covers[i], width: 63, thumb: true)
        : const ExcludeSemantics(child: CoffeeThumbDrawing()),
  );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 128,
      child: _TapCard(
        id: 'roaster-${roaster.id}',
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: _radius,
              child: Column(
                spacing: 2,
                children: [
                  Row(spacing: 2, children: [_tile(0), _tile(1)]),
                  Row(spacing: 2, children: [_tile(2), _tile(3)]),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              roaster.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _nameStyle(Theme.of(context).colorScheme.onSurface),
            ),
          ],
        ),
      ),
    );
  }
}

/// A country: its outline, its name and how many coffees it has.
class OriginCard extends ConsumerWidget {
  const OriginCard(
    this.code, {
    super.key,
    required this.count,
    required this.color,
    required this.onTap,
  });
  final String code;
  final int count;
  final Color color;
  final VoidCallback onTap;

  /// The name may take two lines.
  static double heightOf(BuildContext context) =>
      168 + 2 * _growth(context, 16, 1.25) + _growth(context, 12.5, 1.35);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shape = ref.watch(countryShapesProvider.select((s) => s.value?[code]));
    return SizedBox(
      width: 132,
      height: heightOf(context),
      child: _TapCard(
        id: 'origin-$code',
        color: color,
        onTap: onTap,
        child: Stack(
          children: [
            if (shape != null)
              Positioned(
                left: 14,
                right: 14,
                top: 14,
                height: 88,
                child: ExcludeSemantics(
                  child: SvgPicture.string(
                    '<svg xmlns="http://www.w3.org/2000/svg" '
                    'viewBox="-1 -1 ${shape.width + 2} ${shape.height + 2}">'
                    '<path fill="#fff" fill-opacity=".3" d="${shape.path}"/></svg>',
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            Positioned(
              left: 14,
              right: 10,
              bottom: 13,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    countryName(code),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    l10n.coffees(count),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      letterSpacing: 0,
                      color: Colors.white.withValues(alpha: .78),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The drawing of each brew method, and how far it moves sideways so that the
/// brewer looks centred.
const methodDrawings = <BrewTarget, (String, double)>{
  BrewTarget.espresso: ('espresso', 0),
  BrewTarget.filter: ('filter', -2),
  BrewTarget.milk: ('milk', 0),
  BrewTarget.moka: ('moka', -3),
  BrewTarget.frenchPress: ('french', -5),
  BrewTarget.aeroPress: ('aero', -2),
  BrewTarget.coldBrew: ('cold', 0),
};

/// The browns and creams of the drawings that are lost on the dark card.
class _DarkDrawing extends ColorMapper {
  const _DarkDrawing();

  @override
  Color substitute(String? id, String elementName, String attributeName, Color color) =>
      switch (color.toARGB32() & 0xFFFFFF) {
        0x3A231A => const Color(0xFFA87455),
        0xC6AC94 => const Color(0xFFC9B09A),
        0xFBF6F0 => const Color(0xFFF1E7DC),
        _ => color,
      };
}

/// A brew method: its brewer standing on a counter.
class MethodCard extends StatelessWidget {
  const MethodCard(this.target, {super.key, required this.onTap});
  final BrewTarget target;
  final VoidCallback onTap;

  static double heightOf(BuildContext context) => 148 + _nameGrowth(context);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (drawing, shift) = methodDrawings[target]!;
    final wider = 102 * (MediaQuery.textScalerOf(context).scale(15) / 15 - 1);
    return SizedBox(
      width: 124 + wider,
      height: heightOf(context),
      child: _TapCard(
        id: 'method-${target.name}',
        color: dark ? const Color(0xFF33271F) : const Color(0xFFF3E3D4),
        onTap: onTap,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 28,
              child: ColoredBox(color: dark ? const Color(0xFF49382C) : const Color(0xFFE3CAB2)),
            ),
            Positioned(
              left: 24 + wider / 2,
              right: 24 + wider / 2,
              bottom: 12,
              height: 6,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: const OvalBorder(),
                  color: Colors.black.withValues(alpha: dark ? .28 : .10),
                ),
              ),
            ),
            Positioned(
              left: 14 + shift + wider / 2,
              bottom: 15,
              width: 96,
              height: 96,
              child: ExcludeSemantics(
                child: SvgPicture.asset(
                  'assets/discover/brew/$drawing.svg',
                  colorMapper: dark ? const _DarkDrawing() : null,
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 8,
              top: 12,
              child: Text(
                target.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _nameStyle(Theme.of(context).colorScheme.onSurface),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
