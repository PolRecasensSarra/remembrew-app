import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

const wrappedOrange = Color(0xFFFF5A1F);

/// The bag: its paper, its folds and shine, and what is printed on it.
const wrappedBag = Color(0xFF5B3322);
const wrappedBagShade = Color(0xFF26150E);
const wrappedBagShine = Color(0xFFBDA492);
const wrappedBagInk = wrappedCream;
const wrappedDark = Color(0xFF1B0F0A);
const wrappedCream = Color(0xFFFFF1DC);

/// The box of a coffee without a photo.
const wrappedBrown = Color(0xFF8A5A3C);

const tau = math.pi * 2;

// ------------------------------------------------------------------ numbers

double clamp(double v, [double a = 0, double b = 1]) => math.min(b, math.max(a, v));

double ease(double x) => 1 - math.pow(1 - clamp(x), 4).toDouble();

double io(double x) {
  final v = clamp(x);
  return v < .5 ? 4 * v * v * v : 1 - math.pow(-2 * v + 2, 3) / 2;
}

double mix(double a, double b, double k) => a + (b - a) * k;

double hypot(double x, double y) => math.sqrt(x * x + y * y);

/// The same "random" numbers, from 0 to 1, for the same [_seed].
class Rnd {
  Rnd(this._seed);
  int _seed;

  double call() {
    _seed = (_seed * 16807) % 2147483647;
    return _seed / 2147483647;
  }
}

// ------------------------------------------------------------------- colours

/// The hue (0–360), saturation and lightness of [color].
(double h, double s, double l) hsl(Color color) {
  final r = color.r, g = color.g, b = color.b;
  final high = math.max(r, math.max(g, b)), low = math.min(r, math.min(g, b));
  final l = (high + low) / 2, d = high - low;
  if (d == 0) return (0, 0, l);
  final h = high == r
      ? ((g - b) / d + 6) % 6
      : high == g
      ? (b - r) / d + 2
      : (r - g) / d + 4;
  return (h * 60, d / (1 - (2 * l - 1).abs()), l);
}

/// The colour of a photo, strong enough to fill a screen.
Color solid(Color color) {
  final (h, s, l) = hsl(color);
  final light = clamp(l, .45, .56), a = (s < .3 ? .3 : .97) * math.min(light, 1 - light);
  int channel(int n) {
    final k = (n + h / 30) % 12;
    return ((light - a * math.max(-1, math.min(k - 3, math.min(9 - k, 1)))) * 255).round();
  }

  return Color.fromARGB(255, channel(0), channel(8), channel(4));
}

/// The colour of the text over [background]: dark, or cream.
Color inkOn(Color background) {
  double linear(double x) =>
      x <= .04 ? x / 12.9 : math.pow((x + .055) / 1.055, 2.4).toDouble();
  final light =
      .2126 * linear(background.r) + .7152 * linear(background.g) + .0722 * linear(background.b);
  return light > .2 ? wrappedDark : wrappedCream;
}

Paint fillOf(Color color) => Paint()..color = color;

Paint strokeOf(Color color, double width, {bool round = false}) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = round ? StrokeCap.round : StrokeCap.butt;

// ------------------------------------------------------------------ the bag


/// The height of the sealed strip.
const _seal = 96.0;

/// Where the bag tears, from left to right.
List<Offset> tearLine(double width) {
  final r = Rnd(11);
  return [
    for (var x = 0.0; x <= width; x += 6)
      Offset(x, _seal + math.sin(x / 47) * 3 + (r() - .5) * 5),
  ];
}

/// The film of the coffee bag, with its closed strip at the top unless [seal]
/// is false.
void paintBag(Canvas c, double width, double height, {bool seal = true}) {
  c.drawRect(Rect.fromLTWH(0, -80, width, height + 80), fillOf(wrappedBag));
  // Soft folds: long, almost vertical lights and shades.
  void fold(double x, double w, double alpha, Color color, double lean) {
    c.save();
    c.skew(lean, 0);
    c.drawRect(
      Rect.fromLTWH(x - w, -80, w * 2, height + 100),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(x - w, 0),
          Offset(x + w, w * .15),
          [color.withValues(alpha: 0), color.withValues(alpha: alpha), color.withValues(alpha: 0)],
          const [0, .5, 1],
        ),
    );
    c.restore();
  }

  fold(width * .05, 34, .26, wrappedBagShade, .01);
  fold(width * .15, 24, .3, wrappedBagShine, .012);
  fold(width * .93, 40, .3, wrappedBagShade, -.012);
  fold(width * .84, 20, .2, wrappedBagShine, -.015);
  fold(width * .42, 70, .13, wrappedBagShine, .05);
  fold(width * .66, 60, .12, wrappedBagShade, .05);
  c.drawRect(
    Rect.fromLTWH(0, height * .7, width, height * .3),
    Paint()
      ..shader = ui.Gradient.linear(Offset(0, height * .72), Offset(0, height), [
        wrappedBagShade.withValues(alpha: 0),
        wrappedBagShade.withValues(alpha: .24),
      ]),
  );
  if (!seal) return;
  for (var y = -80.0; y < _seal - 14; y += 5) {
    c.drawRect(Rect.fromLTWH(0, y, width, 1.6), fillOf(wrappedBagShade.withValues(alpha: .2)));
    c.drawRect(
      Rect.fromLTWH(0, y + 1.6, width, 1.1),
      fillOf(wrappedBagShine.withValues(alpha: .28)),
    );
  }
  c.drawRect(
    Rect.fromLTWH(0, _seal - 14, width, 1.5),
    fillOf(wrappedBagShade.withValues(alpha: .22)),
  );
}

/// The round valve that lets the gas of the coffee out.
void paintValve(Canvas c, double x, double y, double r) {
  c.save();
  c.translate(x, y);
  c.drawCircle(const Offset(1.5, 3), r, fillOf(wrappedBagShade.withValues(alpha: .35)));
  c.drawCircle(Offset.zero, r, fillOf(const Color(0xFF6F4B3D)));
  c.drawCircle(Offset.zero, r * .68, strokeOf(wrappedBagShade.withValues(alpha: .5), 1.3));
  c.drawArc(
    Rect.fromCircle(center: Offset.zero, radius: r * .93),
    3.4,
    2,
    false,
    strokeOf(wrappedBagShine.withValues(alpha: .7), 1.3),
  );
  for (var i = 0; i < 5; i++) {
    final a = i * tau / 5 - 1.57;
    c.drawCircle(
      Offset(math.cos(a) * r * .32, math.sin(a) * r * .32),
      r * .085,
      fillOf(wrappedBagShade.withValues(alpha: .75)),
    );
  }
  c.restore();
}

// ------------------------------------------------------------------ sprites

/// A drawing of radius [radius] kept as an image, to put many of them at once.
class Sprite {
  Sprite(this.radius, void Function(Canvas c) paint, {this.copies = 1, double reach = 1.35})
    : _half = radius * reach {
    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder)..scale(_scale);
    c.translate(_half, _half);
    for (var i = 0; i < copies; i++) {
      paint(c);
      c.translate(_half * 2, 0);
    }
    final picture = recorder.endRecording();
    image = picture.toImageSync(
      (_half * 2 * _scale * copies).ceil(),
      (_half * 2 * _scale).ceil(),
    );
    picture.dispose();
  }

  static const _scale = 3.0;

  final double radius;
  final double _half;
  final int copies;
  late final ui.Image image;

  Rect source(int copy) {
    final side = _half * 2 * _scale;
    return Rect.fromLTWH(side * copy, 0, side, side);
  }

  /// Centred at [x], [y], turned [angle], as if drawn with radius [r].
  RSTransform place(double x, double y, double angle, double r) => RSTransform.fromComponents(
    rotation: angle,
    scale: r / radius / _scale,
    anchorX: _half * _scale,
    anchorY: _half * _scale,
    translateX: x,
    translateY: y,
  );

  void dispose() => image.dispose();
}

final _smooth = Paint()..filterQuality = FilterQuality.medium;

// -------------------------------------------------------------------- beans

const _roasts = [
  (Color(0xFF6B3A1E), Color(0xFF4C2511), Color(0xFF8F5630)),
  (Color(0xFF5C2F17), Color(0xFF3E1C0C), Color(0xFF7E4826)),
  (Color(0xFF7A4524), Color(0xFF573017), Color(0xFFA06538)),
];

Rect _ellipse(double x, double y, double rx, double ry) =>
    Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2);

void _paintBean(Canvas c, double r, int roast) {
  final (middle, dark, light) = _roasts[roast];
  final rx = r * 1.2, ry = r * .88, body = _ellipse(0, 0, rx, ry);
  c.drawOval(body, fillOf(middle));
  c.save();
  c.clipPath(Path()..addOval(body));
  c.drawPath(
    Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(_ellipse(-rx * .12, -ry * .42, rx * 1.12, ry * 1.12))
      ..addRect(Rect.fromLTRB(-rx * 2, -ry * 2, rx * 2, ry * 2)),
    fillOf(dark),
  );
  c.drawArc(_ellipse(0, 0, rx * .78, ry * .72), 3.5, 1, false, strokeOf(light, r * .15, round: true));
  c.drawPath(
    Path()
      ..moveTo(-rx, r * .08)
      ..cubicTo(-rx * .4, -r * .42, rx * .35, r * .46, rx, -r * .06),
    strokeOf(dark, r * .17, round: true),
  );
  c.restore();
}

class Bean {
  Bean({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.angle,
    required this.spin,
    required this.radius,
    required this.roast,
  });
  double x, y, vx, vy, angle, spin;
  final double radius;
  final int roast;
  double _px = 0, _py = 0;
}

/// Coffee beans that fall and pile up. Every run is the same.
class Beans {
  Beans(this.width, this.height, this.count);
  final double width, height;
  final int count;

  double time = 0;
  final beans = <Bean>[];
  final _random = Rnd(5);

  /// The finger that stirs them.
  Offset? touch;

  static const _step = 1 / 60;

  void _add() {
    final r = _random;
    final radius = 17 + r() * 5;
    beans.add(
      Bean(
        x: width * .5 + (r() - .5) * width * .7,
        y: -30 - r() * 60,
        vx: (r() - .5) * 90,
        vy: 380,
        angle: r() * tau,
        spin: (r() - .5) * 7,
        radius: radius,
        roast: (r() * 3).toInt(),
      ),
    );
  }

  /// From left to right. They hardly move between steps, so this is quick.
  void _sort() {
    for (var i = 1; i < beans.length; i++) {
      final b = beans[i];
      var j = i - 1;
      while (j >= 0 && beans[j].x > b.x) {
        beans[j + 1] = beans[j];
        j--;
      }
      beans[j + 1] = b;
    }
  }

  void _advance() {
    time += _step;
    while (beans.length < count && beans.length < (time - .25) * count / 2.1) {
      _add();
    }
    final finger = touch;
    for (final p in beans) {
      p.vy += 1500 * _step;
      if (finger != null) {
        final dx = p.x - finger.dx, dy = p.y - finger.dy;
        final far = hypot(dx, dy), q = far == 0 ? 1.0 : far;
        if (q < 92) {
          p.vx += dx / q * 90;
          p.vy += dy / q * 120 - 26;
        }
      }
      p._px = p.x;
      p._py = p.y;
      p.vx *= .995;
      p.x += p.vx * _step;
      p.y += p.vy * _step;
    }
    for (var turn = 0; turn < 5; turn++) {
      _sort();
      for (var i = 0; i < beans.length; i++) {
        final p = beans[i];
        for (var j = i + 1; j < beans.length; j++) {
          final q = beans[j];
          final dx = q.x - p.x;
          if (dx > 44) break;
          final dy = q.y - p.y, m = (p.radius + q.radius) * .95, d2 = dx * dx + dy * dy;
          if (d2 >= m * m || d2 == 0) continue;
          final d = math.sqrt(d2), o = (m - d) / d * .5;
          p.x -= dx * o;
          p.y -= dy * o;
          q.x += dx * o;
          q.y += dy * o;
          final roll = (q.x - q._px - p.x + p._px) * .008;
          p.angle += roll;
          q.angle -= roll;
        }
      }
      for (final p in beans) {
        p.y = math.min(p.y, height - p.radius * .8);
        p.x = clamp(p.x, p.radius * .6, width - p.radius * .6);
      }
    }
    for (final p in beans) {
      p.vx = (p.x - p._px) / _step * .985;
      p.vy = (p.y - p._py) / _step * .985;
      if (hypot(p.vx, p.vy) < 14) {
        p.vx *= .5;
        p.vy *= .5;
        p.spin *= .8;
      }
      p.angle += p.spin * _step;
      p.spin *= .985;
    }
  }

  /// Brings them to [t] seconds.
  void advanceTo(double t) {
    for (var i = 0; time < t && i < 900; i++) {
      _advance();
    }
  }

  Sprite? _sprite;

  void paint(Canvas c, double t) {
    advanceTo(t);
    if (beans.isEmpty) return;
    var roast = 0;
    final sprite = _sprite ??= Sprite(22, (c) => _paintBean(c, 22, roast++), copies: 3);
    final sorted = [...beans]..sort((a, b) => a.y.compareTo(b.y));
    c.drawAtlas(
      sprite.image,
      [for (final b in sorted) sprite.place(b.x, b.y, b.angle, b.radius)],
      [for (final b in sorted) sprite.source(b.roast)],
      null,
      null,
      null,
      _smooth,
    );
  }

  void dispose() => _sprite?.dispose();
}

// ----------------------------------------------------------------- cherries

/// Coffee cherries, all from one drawing.
class Cherries {
  static const _r = 17.0;

  final _sprite = Sprite(_r, (c) {
    c.drawCircle(Offset.zero, _r, fillOf(const Color(0xFFA80F2B)));
    c.save();
    c.clipPath(Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: _r)));
    c.drawCircle(
      const Offset(-_r * .2, -_r * .22),
      _r * .98,
      fillOf(const Color(0xFFEE2B3B)),
    );
    c.drawArc(
      Rect.fromCircle(center: const Offset(-_r * .1, -_r * .1), radius: _r * .62),
      3.5,
      1,
      false,
      strokeOf(const Color(0xFFFFB3A8), _r * .17, round: true),
    );
    c.restore();
  }, reach: 1.1);

  /// One of radius [r], with its navel towards [angle].
  void paint(Canvas c, double x, double y, double r, double angle) {
    c.drawAtlas(
      _sprite.image,
      [_sprite.place(x, y, 0, r)],
      [_sprite.source(0)],
      null,
      null,
      null,
      _smooth,
    );
    c.drawCircle(
      Offset(x + math.cos(angle) * r * .5, y + math.sin(angle) * r * .5),
      r * .17,
      fillOf(const Color(0xFF7A0820)),
    );
  }

  void dispose() => _sprite.dispose();
}

// ----------------------------------------------------------------- mountain

List<Offset> _ridge(double w, double base, double amp, double seed, double f) => [
  for (var x = -10.0; x <= w + 10; x += 6)
    Offset(
      x,
      base +
          math.sin(x * f + seed) * amp +
          math.sin(x * f * 2.7 + seed * 3) * amp * .34 +
          math.sin(x * f * 6.1 + seed) * amp * .1,
    ),
];

void _area(Canvas c, List<Offset> line, double height, Color color) {
  final path = Path()..moveTo(line.first.dx, height + 400);
  for (final p in line) {
    path.lineTo(p.dx, p.dy);
  }
  path.lineTo(line.last.dx, height + 400);
  c.drawPath(path, fillOf(color));
}

/// Where the summit is, from the left.
const peakX = 264.0;

double _peakY(double height) => math.max(height * .4, 338);

/// The height of the slope at x: from the valley on the left to the summit.
double Function(double x) slopeOf(double height) {
  final top = _peakY(height), base = height - 96;
  return (x) => x <= peakX
      ? base -
            (base - top) * math.pow(clamp((x + 20) / (peakX + 20)), 1.55) -
            math.sin(x * .05) * 5 * clamp((peakX - x) / 60)
      : top + math.pow((x - peakX) / 126, 1.25) * (height * .26);
}

void paintMountain(Canvas c, double t, double w, double h) {
  c.drawRect(
    Rect.fromLTWH(0, -80, w, h + 80),
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, Offset(0, h * .75), const [
        Color(0xFFFF9EC0),
        Color(0xFFFFD9B0),
      ]),
  );
  // The camera climbs to the summit.
  final cam = 1 - io(t / 2.6);
  double up(double k) => cam * 330 * k;
  void layer(double dy, void Function() paint) {
    c.save();
    c.translate(0, dy);
    paint();
    c.restore();
  }

  c.drawCircle(
    Offset(h < 740 ? 58 : 84, math.max(h * .47, 350) - up(.25) + cam * 150),
    h < 740 ? 34 : 46,
    fillOf(const Color(0xFFFFF0CF)),
  );
  layer(up(.3), () => _area(c, _ridge(w, h * .6, 30, 1.2, .012), h, const Color(0xFFF58FB4)));
  layer(up(.55), () => _area(c, _ridge(w, h * .68, 34, 4.1, .014), h, const Color(0xFFD9669B)));
  layer(up(.9), () {
    final y = slopeOf(h);
    _area(c, [for (var x = -10.0; x <= w + 10; x += 3) Offset(x, y(x))], h, const Color(0xFF8E2F6B));
    final dark = Path()..moveTo(peakX, y(peakX));
    for (var x = peakX; x <= w + 10; x += 3) {
      dark.lineTo(x, y(x));
    }
    dark
      ..lineTo(w + 10, h + 400)
      ..lineTo(peakX - 60, h + 400)
      ..cubicTo(peakX + 34, h * .8, peakX - 46, h * .62, peakX, y(peakX));
    c.drawPath(dark, fillOf(const Color(0xFF6F1F58)));
  });
  layer(up(1.25), () {
    _area(c, _ridge(w, h - 62, 15, 2.2, .017), h, const Color(0xFF4E1446));
    // Rows of coffee shrubs.
    const greens = [Color(0xFF2F7A4B), Color(0xFF256640), Color(0xFF1B5233)];
    for (var r = 0; r < 3; r++) {
      final by = h - 40 + r * 22;
      for (var i = -1; i < 12; i++) {
        final x = i * 38 + (r % 2) * 19 + 4.0, q = Rnd(i * 7 + r * 31 + 9);
        for (final (dx, dy, s) in const [(-9.0, 2.0, 11.0), (9.0, 2.0, 11.0), (0.0, -7.0, 12.0)]) {
          c.drawCircle(Offset(x + dx, by + dy), s, fillOf(greens[r]));
        }
        for (var k = 0; k < 3; k++) {
          final cx = x - 11 + q() * 22, cy = by - 8 + q() * 12;
          c.drawCircle(Offset(cx, cy), 2.4, fillOf(const Color(0xFFFF5A3C)));
        }
      }
    }
  });
}

// ------------------------------------------------------------ waves, petals

/// Bands of flavour that rise from the bottom, each from its y down.
void paintWaves(Canvas c, double t, double w, double h, List<({double y, Color color})> rows) {
  for (final (i, r) in rows.indexed) {
    final k = ease((t - .25 - (rows.length - 1 - i) * .22) / 1.3);
    final y0 = mix(h + 40, r.y, k), a = 9 + 26 * (1 - k);
    final path = Path()..moveTo(0, h);
    for (var x = 0.0; x <= w + 6; x += 6) {
      path.lineTo(
        x,
        y0 +
            math.sin(x * .017 + t * 1.1 + i * 2.1) * a +
            math.sin(x * .031 - t * .8 + i) * a * .4,
      );
    }
    path.lineTo(w, h);
    c.drawPath(path, fillOf(r.color));
  }
}

/// Petals of colour that open, [k] from 0 to 1, and turn slowly.
void paintPetals(Canvas c, double t, Offset center, double k) {
  if (k <= 0) return;
  final petal = Path()
    ..moveTo(0, 0)
    ..cubicTo(-90 * k, -200 * k, -100 * k, -520 * k, 0, -560 * k)
    ..cubicTo(100 * k, -520 * k, 90 * k, -200 * k, 0, 0);
  final paint = fillOf(const Color(0xFFFF7FAE));
  c.save();
  c.translate(center.dx, center.dy);
  c.rotate(t * .07);
  for (var i = 0; i < 9; i++) {
    c.rotate(tau / 9);
    c.drawPath(petal, paint);
  }
  c.restore();
}

// ------------------------------------------------------------ small drawings

/// Paints with [draw]; again only when [repaint] says so.
class WrappedPainter extends CustomPainter {
  const WrappedPainter(this.draw, {super.repaint});
  final void Function(Canvas canvas, Size size) draw;

  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size);

  @override
  bool shouldRepaint(WrappedPainter old) => old.draw != draw;
}

/// The stamp with a scalloped edge, 100 wide.
void paintSeal(Canvas c, Size size) {
  final path = Path();
  for (var i = 0; i <= 128; i++) {
    final a = i / 128 * tau, r = 45 + math.cos(a * 16) * 2.8;
    final x = size.width / 2 + math.cos(a) * r, y = size.height / 2 + math.sin(a) * r;
    i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
  }
  c.drawPath(path..close(), fillOf(const Color(0xFF3A0A32)));
}

/// A bean in outline: a coffee without a photo.
void paintNoPhoto(Canvas c, Size size) {
  final side = math.min(size.width, size.height) * .44;
  final paint = strokeOf(Colors.white, 1.6);
  c.saveLayer(null, Paint()..color = const Color(0xCC000000));
  c.translate((size.width - side) / 2, (size.height - side) / 2);
  c.scale(side / 24);
  c.save();
  c.translate(12, 12);
  c.rotate(35 * math.pi / 180);
  c.drawOval(_ellipse(0, 0, 6.5, 9), paint);
  c.restore();
  c.drawPath(
    Path()
      ..moveTo(17, 5)
      ..relativeCubicTo(-1, 5, -8, 6, -10, 14),
    paint,
  );
  c.restore();
}

/// The X, in a box of 22.
void paintClose(Canvas c, Color color) {
  final paint = strokeOf(color, 2.6 * 22 / 24, round: true);
  const a = 4 * 22 / 24, b = 20 * 22 / 24;
  c.drawLine(const Offset(a, a), const Offset(b, b), paint);
  c.drawLine(const Offset(b, a), const Offset(a, b), paint);
}

/// The arrow that starts again, in a box of 24.
void paintReplay(Canvas c, Size size) {
  c.drawPath(
    Path()
      ..moveTo(4, 5)
      ..relativeLineTo(0, 5)
      ..relativeLineTo(5, 0)
      ..moveTo(4.6, 10)
      ..arcToPoint(const Offset(4, 14), radius: const Radius.circular(8), largeArc: true),
    strokeOf(wrappedBagInk, 2.4, round: true),
  );
}

