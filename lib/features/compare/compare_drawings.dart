import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The colour of each side, on every drawing of the page.
(Color, Color) compareColors(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? (const Color(0xFFE8A97E), const Color(0xFF79C2BE))
    : (const Color(0xFF9A5B34), const Color(0xFF1D7573));

/// A 1–5 score of both, growing from the middle to each one's side.
class TasteMirror extends StatelessWidget {
  const TasteMirror(this.name, this.a, this.b, {super.key});
  final String name;
  final int? a, b;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final (colA, colB) = compareColors(context);
    Widget bar(int? v, Color c, Alignment from) => Expanded(
      child: Container(
        height: 14,
        decoration: BoxDecoration(
          color: c.withValues(alpha: .14),
          borderRadius: BorderRadius.circular(7),
        ),
        alignment: from,
        child: v == null
            ? null
            : FractionallySizedBox(
                widthFactor: v / 5,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(7)),
                ),
              ),
      ),
    );
    Widget num(int? v) => SizedBox(
      width: MediaQuery.textScalerOf(context).scale(14) + 6,
      child: Text(
        v == null ? '–' : '$v',
        textAlign: TextAlign.center,
        style: t.titleMedium!.copyWith(
          fontWeight: FontWeight.w700,
          color: v == null ? scheme.outline : null,
        ),
      ),
    );
    return Semantics(
      label: '$name: ${a ?? '–'}, ${b ?? '–'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            num(a),
            const SizedBox(width: 6),
            bar(a, colA, Alignment.centerRight),
            SizedBox(
              width: MediaQuery.textScalerOf(context).scale(74) + 10,
              child: Text(name, maxLines: 1, textAlign: TextAlign.center, style: t.bodyMedium),
            ),
            bar(b, colB, Alignment.centerLeft),
            const SizedBox(width: 6),
            num(b),
          ],
        ),
      ),
    );
  }
}

/// A bean in the colour of its roast.
class RoastBean extends CustomPainter {
  const RoastBean(this.color, this.dark);
  final Color color;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    canvas.translate(12 * k, 12 * k);
    canvas.rotate(.5);
    canvas.translate(-12 * k, -12 * k);
    final box = Rect.fromCenter(center: Offset(12 * k, 12 * k), width: 15 * k, height: 21.5 * k);
    final light = Color.lerp(color, Colors.white, .22)!,
        deep = Color.lerp(color, Colors.black, .28)!;
    canvas.drawOval(
      box,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light, color, deep],
          stops: const [0, .5, 1],
        ).createShader(box),
    );
    if (dark) {
      canvas.drawOval(
        box,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white.withValues(alpha: .34),
      );
    }
    final crease = Path()
      ..moveTo(12 * k, 1.9 * k)
      ..cubicTo(7.8 * k, 7.4 * k, 16.2 * k, 16.6 * k, 12 * k, 22.1 * k);
    canvas.drawPath(
      crease,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 * k
        ..strokeCap = StrokeCap.round
        ..color = Color.lerp(color, Colors.black, .5)!,
    );
  }

  @override
  bool shouldRepaint(RoastBean old) => old.color != color || old.dark != dark;
}

/// A mountain for each coffee, as high as it grows, on the same scale.
class AltitudePeaks extends CustomPainter {
  const AltitudePeaks(this.a, this.b, this.colA, this.colB, this.dark);
  final (int, int)? a, b;
  final Color colA, colB;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    void peak(double cx, (int, int)? alt, Color c, bool flip) {
      if (alt == null) return;
      canvas.save();
      if (flip) {
        canvas.translate(2 * cx, 0);
        canvas.scale(-1, 1);
      }
      final highest = math.max(a?.$2 ?? 0, b?.$2 ?? 0);
      final top = h - (alt.$2 / highest).clamp(.18, 1.0) * (h - 4);
      double y(double f) => h - (h - top) * f;
      final half = w * .205;
      // The far ridge.
      final far = Path()
        ..moveTo(cx - half * .2, h)
        ..lineTo(cx + half * .52, y(.66))
        ..quadraticBezierTo(cx + half * .6, y(.70), cx + half * .68, y(.62))
        ..lineTo(cx + half * 1.05, h)
        ..close();
      canvas.drawPath(far, Paint()..color = c.withValues(alpha: .38));
      final main = Path()
        ..moveTo(cx - half, h)
        ..lineTo(cx - half * .46, y(.52))
        ..lineTo(cx - half * .34, y(.56))
        ..lineTo(cx - 5, y(.96))
        ..quadraticBezierTo(cx, y(1.03), cx + 5, y(.96))
        ..lineTo(cx + half * .3, y(.6))
        ..lineTo(cx + half * .42, y(.56))
        ..lineTo(cx + half * .86, h)
        ..close();
      canvas.drawPath(main, Paint()..color = c);
      // Snow on the top.
      canvas.save();
      canvas.clipPath(main);
      final s = (h - top) * .24;
      final snow = Path()
        ..moveTo(cx - 40, top - 6)
        ..lineTo(cx - 40, top + s)
        ..lineTo(cx - s * .42, top + s)
        ..lineTo(cx - s * .16, top + s * .74)
        ..lineTo(cx + s * .1, top + s * 1.12)
        ..lineTo(cx + s * .32, top + s * .8)
        ..lineTo(cx + 40, top + s)
        ..lineTo(cx + 40, top - 6)
        ..close();
      canvas.drawPath(snow, Paint()..color = Color.lerp(c, Colors.white, dark ? .8 : .72)!);
      canvas.restore();
      canvas.restore();
    }

    peak(w * .25, a, colA, false);
    peak(w * .75, b, colB, true);
    canvas.drawLine(
      Offset(20, h),
      Offset(w - 20, h),
      Paint()
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = (dark ? Colors.white : Colors.black).withValues(alpha: .10),
    );
  }

  @override
  bool shouldRepaint(AltitudePeaks old) =>
      old.a != a || old.b != b || old.colA != colA || old.colB != colB || old.dark != dark;
}
