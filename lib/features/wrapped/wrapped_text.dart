import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart' show NumberFormat;

import 'wrapped_paint.dart';

// ------------------------------------------------------------------- styles

/// Mona Sans. [spacing] is a part of [size].
TextStyle mona(
  double size,
  double wght, {
  double wdth = 100,
  double spacing = 0,
  double height = 1.2,
  Color? color,
}) => TextStyle(
  fontFamily: 'Mona Sans',
  fontSize: size,
  height: height,
  color: color,
  letterSpacing: spacing * size,
  leadingDistribution: TextLeadingDistribution.even,
  // Nothing from the theme of the app.
  fontWeight: FontWeight.normal,
  decoration: TextDecoration.none,
  fontVariations: [FontVariation('wght', wght), FontVariation('wdth', wdth)],
  // Letters set closer or apart are never joined ("ff").
  fontFeatures: spacing == 0 ? null : const [FontFeature.disable('liga')],
);

TextStyle bigText(double size, Color color, {double wdth = 125, double height = .82, double spacing = -.045}) =>
    mona(size, 900, wdth: wdth, spacing: spacing, height: height, color: color);

TextStyle midText(Color color, {double size = 31}) =>
    mona(size, 800, spacing: -.03, height: 1.02, color: color);

TextStyle smallText(Color color, {double size = 18}) =>
    mona(size, 650, spacing: -.01, height: 1.25, color: color);

/// 69500 → "69,500".
String thousands(int n) => NumberFormat('#,##0', 'en_US').format(n);

/// "750 g", "9.3 kg", "10 kg".
String kilos(int grams) =>
    grams < 1000 ? '$grams g' : '${(grams / 1000).toStringAsFixed(1).replaceFirst('.0', '')} kg';

// -------------------------------------------------------------------- lines

/// One line of text in a box exactly as tall as its line: Flutter rounds the
/// height of a paragraph, and here every unit counts. What does not fit across
/// ends in "…".
class Line extends StatelessWidget {
  const Line(this.text, this.style, {super.key});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => _LineBox(
    height: style.fontSize! * style.height!,
    // Half of the space between letters goes before the first one: put back,
    // so that every size starts at the same edge.
    shift: -(style.letterSpacing ?? 0) / 2,
    child: Text(text, style: style, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis),
  );
}

class _LineBox extends SingleChildRenderObjectWidget {
  const _LineBox({required this.height, required this.shift, required super.child});
  final double height, shift;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLineBox(height, shift);

  @override
  void updateRenderObject(BuildContext context, _RenderLineBox box) => box
    ..lineHeight = height
    ..shift = shift;
}

class _RenderLineBox extends RenderShiftedBox {
  _RenderLineBox(this._height, this._shift) : super(null);

  double _height;
  set lineHeight(double v) {
    if (v == _height) return;
    _height = v;
    markNeedsLayout();
  }

  double _shift;
  set shift(double v) {
    if (v == _shift) return;
    _shift = v;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicHeight(double width) => _height;

  @override
  double computeMaxIntrinsicHeight(double width) => _height;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    Size(child!.getDryLayout(BoxConstraints(maxWidth: constraints.maxWidth)).width, _height),
  );

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(BoxConstraints(maxWidth: constraints.maxWidth), parentUsesSize: true);
    size = constraints.constrain(Size(child.size.width, _height));
    (child.parentData! as BoxParentData).offset = Offset(_shift, (size.height - child.size.height) / 2);
  }
}

/// The width of [text] in one line.
double measure(String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  final width = painter.computeLineMetrics().fold(0.0, (w, l) => math.max(w, l.width));
  painter.dispose();
  return width;
}

/// [text] in the lines it takes in [width], [maxLines] at most: the last one
/// keeps everything left. A "\n" always breaks. With [balance] the lines are
/// as even as they can be without being more.
List<String> breakLines(
  String text,
  TextStyle style,
  double width, {
  int? maxLines,
  bool balance = false,
}) {
  final out = <String>[];
  for (final part in text.split('\n')) {
    final painter = TextPainter(
      text: TextSpan(text: part, style: style),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width);
    final count = painter.computeLineMetrics().length;
    if (balance && count > 1) {
      var low = 0.0, high = width;
      while (high - low > .5) {
        final middle = (low + high) / 2;
        painter.layout(maxWidth: middle);
        // A word cut in two is not an even line.
        final fits =
            painter.computeLineMetrics().length <= count && painter.minIntrinsicWidth <= middle;
        fits ? high = middle : low = middle;
      }
      painter.layout(maxWidth: high);
    }
    var at = 0;
    while (at < part.length) {
      final end = math.max(at + 1, painter.getLineBoundary(TextPosition(offset: at)).end);
      out.add(part.substring(at, end).trimRight());
      at = end;
    }
    if (part.isEmpty) out.add('');
    painter.dispose();
  }
  if (maxLines == null || out.length <= maxLines) return out;
  return [...out.take(maxLines - 1), out.skip(maxLines - 1).join(' ')];
}

/// Lines of the same [style], one under the other.
class Lines extends StatelessWidget {
  const Lines(this.lines, this.style, {super.key, this.center = false});
  final List<String> lines;
  final TextStyle style;
  final bool center;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
    children: [for (final l in lines) Line(l, style)],
  );
}

// ----------------------------------------------------------------- fit lines

class FittedLine {
  const FittedLine(this.text, this.size, this.wdth);
  final String text;
  final double size;
  final double wdth;
}

class FittedLines {
  const FittedLines(this.lines, this.height);
  final List<FittedLine> lines;
  final double height;
}

/// Each line of [text] as wide as [width] allows: short words get wide
/// letters. No letter is over [max], and all of it fits in [maxHeight].
FittedLines fitLines(String text, double width, double max, double maxHeight) {
  final lines = <String>[];
  for (final word in text.trim().split(RegExp(r'\s+'))) {
    if (lines.isNotEmpty && lines.last.length + 1 + word.length <= 10) {
      lines.last = '${lines.last} $word';
    } else {
      lines.add(word);
    }
  }
  final fitted = [
    for (final line in lines)
      () {
        var wdth = 125.0, size = 0.0;
        for (; ; wdth -= 5) {
          final measured = measure(line, bigText(100, wrappedDark, wdth: wdth)).roundToDouble();
          size = width / math.max(1, measured) * 100;
          if (size >= max || wdth <= 75) break;
        }
        return FittedLine(line, math.min(max, size * .985), wdth);
      }(),
  ];
  final height = fitted.fold(0.0, (sum, l) => sum + l.size * .9), k = math.min(1.0, maxHeight / height);
  return FittedLines([
    for (final l in fitted) FittedLine(l.text, l.size * k, l.wdth),
  ], height * k);
}

/// [fitted] on the screen, each line entering just after the one before.
class FittedText extends StatelessWidget {
  const FittedText(this.fitted, {super.key, required this.clock, required this.color, required this.delay});
  final FittedLines fitted;
  final ValueListenable<double> clock;
  final Color color;
  final double delay;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, l) in fitted.lines.indexed)
        Rise(
          clock: clock,
          delay: delay + i * .09,
          child: Line(l.text, bigText(l.size, color, wdth: l.wdth, height: .9)),
        ),
    ],
  );
}

// ---------------------------------------------------------------- entrances

/// Something that enters the screen [delay] seconds after its start. It has no
/// clock of its own: stopping the one of the screen stops it.
abstract class _Entrance extends StatelessWidget {
  const _Entrance({super.key, required this.clock, required this.delay, required this.child});
  final ValueListenable<double> clock;
  final double delay;
  final Widget child;

  double get _length;
  Curve get _curve;
  Matrix4 _at(double p);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: clock,
    child: child,
    builder: (context, child) {
      final x = (clock.value - delay) / _length;
      final p = x <= 0 ? 0.0 : x >= 1 ? 1.0 : _curve.transform(x);
      return Opacity(
        opacity: clamp(p),
        child: Transform(alignment: Alignment.center, transform: _at(p), child: child),
      );
    },
  );
}

/// Comes up into its place.
class Rise extends _Entrance {
  const Rise({super.key, required super.clock, required super.delay, required super.child});

  @override
  double get _length => .7;
  @override
  Curve get _curve => const Cubic(.16, 1, .3, 1);
  @override
  Matrix4 _at(double p) => Matrix4.translationValues(0, 46 * (1 - p), 0);
}

/// Pops out, a little too big at first.
class Pop extends _Entrance {
  const Pop({super.key, required super.clock, required super.delay, required super.child});

  @override
  double get _length => .7;
  @override
  Curve get _curve => const Cubic(.3, 1.5, .5, 1);
  @override
  Matrix4 _at(double p) {
    final s = mix(.2, 1, p);
    return Matrix4.rotationZ(-18 * (1 - p) * math.pi / 180)..scaleByDouble(s, s, 1, 1);
  }
}

/// Lands on the screen from closer.
class Slam extends _Entrance {
  const Slam({super.key, required super.clock, required super.delay, required super.child});

  @override
  double get _length => .55;
  @override
  Curve get _curve => const Cubic(.16, 1, .3, 1);
  @override
  Matrix4 _at(double p) => Matrix4.diagonal3Values(mix(1.7, 1, p), mix(1.7, 1, p), 1);
}

/// A number that counts up to [to].
class Counter extends StatelessWidget {
  const Counter({
    super.key,
    required this.clock,
    required this.to,
    required this.style,
    required this.start,
    this.from = 0,
    this.length = .9,
    this.suffix = '',
  });
  final ValueListenable<double> clock;
  final int from, to;
  final double start, length;
  final TextStyle style;
  final String suffix;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: clock,
    builder: (_, _) {
      final k = io((clock.value - start) / length);
      return Line('${thousands(mix(from.toDouble(), to.toDouble(), k).round())}$suffix', style);
    },
  );
}

// ----------------------------------------------------------------- on canvas

/// Text for a drawing, by its centre.
class CenteredText {
  CenteredText(this.text, this.style);
  final String text;
  final TextStyle style;
  final _painters = <double, TextPainter>{};

  void paint(Canvas c, Offset center, {double scale = 1, double opacity = 1}) {
    // Only a few opacities while it appears; the rest of the time, one.
    final alpha = (opacity * 20).round() / 20;
    if (alpha == 0) return;
    final painter = _painters[alpha] ??= TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(color: style.color!.withValues(alpha: alpha)),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    c.save();
    c.translate(center.dx, center.dy);
    c.scale(scale);
    painter.paint(c, Offset(-painter.width / 2, -painter.height / 2));
    c.restore();
  }

  void dispose() {
    for (final p in _painters.values) {
      p.dispose();
    }
  }
}
