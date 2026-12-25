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
