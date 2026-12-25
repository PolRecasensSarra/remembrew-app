import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/l10n.dart';
import 'wrapped_paint.dart';
import 'wrapped_text.dart';

/// The way to the year in coffee, first on You while it is out.
class WrappedCard extends StatelessWidget {
  const WrappedCard({super.key, required this.year});
  final int year;

  static const _height = 148.0;

  static void _paint(Canvas c, Size size) {
    c.clipRect(Offset.zero & size);
    paintBag(c, size.width, _height, seal: false);
    for (final y in const [0.0, 4.0, 8.0]) {
      c.drawRect(
        Rect.fromLTWH(0, y, size.width, 1.4),
        fillOf(wrappedBagShade.withValues(alpha: .25)),
      );
      c.drawRect(
        Rect.fromLTWH(0, y + 1.4, size.width, 1),
        fillOf(wrappedBagShine.withValues(alpha: .3)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = mona(25, 800, spacing: -.025, height: 1, color: wrappedBagInk);
    final number = mona(66, 900, wdth: 125, spacing: -.05, height: .8, color: wrappedBagInk);
    return Semantics(
      container: true,
      button: true,
      label: l10n.wrappedYourYear(year),
      onTap: () => context.push('/wrapped'),
      excludeSemantics: true,
      child: MediaQuery.withNoTextScaling(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: _height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const CustomPaint(painter: WrappedPainter(_paint)),
                Positioned(
                  left: 18,
                  bottom: 16,
                  child: Lines(l10n.wrappedYourYearLines.split('\n'), title),
                ),
                Positioned(
                  right: 14,
                  top: 21,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Line('$year'.substring(0, 2), number),
                      Line('$year'.substring(2), number),
                    ],
                  ),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: () => context.push('/wrapped')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
