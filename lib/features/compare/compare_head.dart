import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../discover/discover_cards.dart' show photoTone;
import 'compare_drawings.dart';

/// The two coffees: their photos edge to edge, a thin strip once the page moves.
class CompareHead extends SliverPersistentHeaderDelegate {
  const CompareHead({
    required this.a,
    required this.b,
    required this.top,
    required this.scale,
    required this.twoLines,
    required this.onChangeA,
    required this.onChangeB,
  });
  final VoidCallback onChangeA, onChangeB;

  /// A name needs two lines.
  final bool twoLines;
  final Coffee a, b;

  /// The height of the status bar.
  final double top;

  /// How much the text of the phone is enlarged.
  final double scale;

  double get _photo => top + 190;
  @override
  double get maxExtent => _photo + 24 + (twoLines ? 62 : 43) * scale + 40;
  @override
  double get minExtent => top + 60;
  @override
  bool shouldRebuild(CompareHead old) =>
      old.a != a || old.b != b || old.top != top || old.scale != scale || old.twoLines != twoLines;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    final p = (shrink / (maxExtent - minExtent)).clamp(0.0, 1.0);
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final (colA, colB) = compareColors(context);
    final fade = (1 - p * 1.8).clamp(0.0, 1.0);
    final thin = ((p - .7) / .3).clamp(0.0, 1.0);
    final back = scheme.surface;
    Widget photo(Coffee c) => Expanded(
      child: ColorFiltered(
        colorFilter: const ColorFilter.mode(photoTone, BlendMode.modulate),
        child: LayoutBuilder(
          builder: (_, box) =>
              CoffeeThumb(coffee: c, size: box.maxWidth, height: _photo, radius: 0),
        ),
      ),
    );
    Widget words(Coffee c, Color color, VoidCallback onChange) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Column(
          children: [
            Container(
              width: 28,
              height: 4,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Column(
                children: [
                  Text(
                    c.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: t.titleMedium!.copyWith(fontWeight: FontWeight.w800, height: 1.2),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    c.displayRoaster,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: t.bodySmall!.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 36,
              child: TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  foregroundColor: scheme.primary,
                ),
                onPressed: onChange,
                child: Text(l10n.changeCoffee),
              ),
            ),
          ],
        ),
      ),
    );
    Widget strip(Coffee c, Color color) => Expanded(
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              border: Border.all(color: color, width: 2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: CoffeeThumb(coffee: c, size: 34, radius: 8),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              c.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: t.labelLarge!.copyWith(fontWeight: FontWeight.w700, height: 1.15),
            ),
          ),
        ],
      ),
    );
    return Material(
      color: back,
      elevation: thin == 1 ? 2 : 0,
      shadowColor: Colors.black38,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24 * (1 - thin))),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: -shrink * .6,
            height: _photo,
            child: Opacity(
              opacity: 1 - thin,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [photo(a), const SizedBox(width: 2), photo(b)],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: _photo - shrink,
            height: maxExtent - _photo,
            child: ColoredBox(
              color: back,
              child: IgnorePointer(
                ignoring: fade < .5,
                child: Opacity(
                  opacity: fade,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [words(a, colA, onChangeA), words(b, colB, onChangeB)],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (thin > 0)
            Positioned.fill(
              child: Opacity(
                opacity: thin,
                child: ColoredBox(
                  color: back,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(56, top, 12, 0),
                    child: Row(
                      children: [strip(a, colA), const SizedBox(width: 10), strip(b, colB)],
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 8,
            top: top + 6,
            child: IconButton(
              tooltip: l10n.back,
              style: IconButton.styleFrom(
                backgroundColor: scheme.surface.withValues(alpha: .8 * (1 - thin)),
              ),
              onPressed: () => context.pop(),
              icon: const Icon(Icons.arrow_back),
            ),
          ),
        ],
      ),
    );
  }
}
