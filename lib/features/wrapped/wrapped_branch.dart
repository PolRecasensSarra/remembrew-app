import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/wrapped.dart';
import '../../l10n/l10n.dart';
import 'wrapped_paint.dart';
import 'wrapped_text.dart';

/// The letters of [month] (from 0) on the branch.
String monthAbbreviation(int month) => switch (l10n.localeName) {
  'ca' => _ca,
  'es' => _es,
  _ => _en,
}[month];

const _en = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const _ca = [
  'Gen', 'Feb', 'Mar', 'Abr', 'Mai', 'Jun', //
  'Jul', 'Ago', 'Set', 'Oct', 'Nov', 'Des',
];
const _es = [
  'Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', //
  'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic',
];

/// The most cherries a month can have.
const _maxCherries = 12;

/// The cherries of each month: one for each bag. When a month has more than
/// twelve, that one gets twelve and the others their part, one at least.
List<int> cherriesOf(List<int> months) {
  final most = months.reduce(math.max);
  if (most <= _maxCherries) return months;
  return [for (final n in months) n == 0 ? 0 : math.max(1, (n / most * _maxCherries).round())];
}

/// A leaf from 0,0 towards the right.
void _leaf(Canvas c, double l, double w, double k, Color base, Color shade, Color vein) {
  if (k <= 0) return;
  c.save();
  c.scale(k, k * mix(.35, 1, k));
  void half(double s, Color color) => c.drawPath(
    Path()
      ..moveTo(0, 0)
      ..cubicTo(l * .16, s * w * .52, l * .42, s * w * .66, l * .68, s * w * .42)
      ..cubicTo(l * .84, s * w * .26, l * .92, s * w * .06, l, 0)
      ..quadraticBezierTo(l * .5, -s * w * .05, 0, 0),
    fillOf(color),
  );
  half(-1, base);
  half(1, shade);
  c.drawLine(Offset.zero, Offset(l * .95, 0), strokeOf(vein, 1.8, round: true));
  final veins = Path();
  for (var i = 1; i < 7; i++) {
    final x = l * (.1 + i * .115), r = w * .4 * math.sin(math.pi * clamp(.14 + i * .125));
    for (final s in const [-1, 1]) {
      veins
        ..moveTo(x, 0)
        ..quadraticBezierTo(x + l * .05, s * r * .6, x + l * .1, s * r);
    }
  }
  c.drawPath(veins, strokeOf(vein, 1.1, round: true));
  c.restore();
}

void _flower(Canvas c, double x, double y, double r, double angle) {
  c.save();
  c.translate(x, y);
  c.rotate(angle);
  final petal = Path()
    ..moveTo(0, 0)
    ..cubicTo(-r * .5, -r * .5, -r * .34, -r * 1.1, 0, -r * 1.3)
    ..cubicTo(r * .34, -r * 1.1, r * .5, -r * .5, 0, 0);
  for (var i = 0; i < 5; i++) {
    c.rotate(tau / 5);
    c.drawPath(petal, fillOf(Colors.white));
  }
  c.drawCircle(Offset.zero, r * .26, fillOf(const Color(0xFFFFC93A)));
  c.restore();
}

class _Node {
  const _Node(this.month, this.y, this.side, this.angle, this.backAngle, this.length);
  final int month;
  final double y, side, angle, backAngle, length;
}

/// The year as a branch of coffee: a leaf for each month from the first with
/// bags, a cherry for each bag and a flower where there is none.
class YearBranch {
  YearBranch({required this.data, required this.width, required this.height, required this.top}) {
    _first = math.min(9, data.months.indexWhere((n) => n > 0));
    final n = 12 - _first;
    _gap = math.min(82, (height - 58 - top) / (n - 1));
    _q = clamp(_gap / 46, .72, 1.34);
    final r = Rnd(23);
    for (var i = 0; i < n; i++) {
      final angle = -.02 - r() * .24, back = .5 + r() * .4, length = .93 + r() * .14;
      _nodes.add(_Node(_first + i, top + i * _gap, i.isOdd ? 1 : -1, angle, back, length));
    }
    final busiest = data.busiest?.month;
    for (final node in _nodes) {
      _names[node.month] = CenteredText(
        monthAbbreviation(node.month),
        mona(
          clamp(20 * _q, 15, 23),
          800,
          color: busiest == node.month ? wrappedDark : const Color(0xFFFFF6E2),
        ),
      );
    }
  }

  final WrappedData data;
  final double width, height, top;

  late final int _first;
  late final double _gap, _q;
  final _nodes = <_Node>[];
  final _names = <int, CenteredText>{};
  final _cherries = Cherries();
  late final _fruit = cherriesOf(data.months);

  void dispose() {
    _cherries.dispose();
    for (final n in _names.values) {
      n.dispose();
    }
  }

  void paint(Canvas c, double t) {
    final w = width, h = height, q = _q;
    // Far leaves, only a shade darker than the sky.
    for (final (x, y, a, l, k) in [
      (-30.0, h * .5, -.5, 260.0, 1.0),
      (w + 34, h * .4, 2.75, 240.0, .8),
      (-40.0, h * .98, -.75, 300.0, .9),
      (w + 30, h * .86, 3.6, 280.0, 1.1),
      (w * .3, h + 40, -1.2, 230.0, .7),
    ]) {
      c.save();
      c.translate(x, y);
      c.rotate(a + math.sin(t * .6 * k + x) * .02);
      _leaf(
        c,
        l,
        l * .46,
        ease((t - .1) / 1.4),
        const Color(0xFFA3D6EE),
        const Color(0xFF97CEE9),
        const Color(0xFFB4DFF3),
      );
      c.restore();
    }

    final end = h + 30, grow = io((t - .15) / 2.3), reach = mix(top - 60, end + _gap * 1.5, grow);
    double stem(double y) =>
        w / 2 +
        math.sin((y - top) / 104 + .3) * 15 +
        math.sin(t * .9 + y * .006) * 2.2 * clamp((y - top) / 300);
    double grown(_Node n) => ease((reach - n.y) / 100);
    void at(_Node n, double side, double angle, void Function() paint) {
      c.save();
      c.translate(stem(n.y), n.y);
      c.scale(side, 1);
      c.rotate(angle + math.sin(t * 1.1 + n.month) * .02);
      paint();
      c.restore();
    }

    final l = math.min(178.0, 138 + 34 * q), lw = math.min(84.0, 68 * q);
    for (final n in _nodes) {
      at(n, -n.side, n.backAngle, () {
        _leaf(
          c,
          l * .62 * n.length,
          lw * .8,
          grown(n),
          const Color(0xFF63B56F),
          const Color(0xFF4E9F60),
          const Color(0xFF86CB8D),
        );
      });
    }
    if (_nodes.length < 9) {
      for (final n in _nodes) {
        at(n, -n.side, n.backAngle - .95, () {
          _leaf(
            c,
            l * .5 * n.length,
            lw * .62,
            grown(n),
            const Color(0xFF4E9F60),
            const Color(0xFF3E8D52),
            const Color(0xFF6DB879),
          );
        });
      }
    }

    // The stem comes in from the right and hangs down out of the screen.
    void line(double width, Color color, double dx) {
      final path = Path()
        ..moveTo(w + 20, top - 50 + dx)
        ..cubicTo(w * .8, top - 56 + dx, stem(top) + 10, top - 54, stem(top) + dx, top - 6);
      for (var y = top - 6; y <= math.min(end, math.max(reach, top - 6)); y += 6) {
        path.lineTo(stem(y) + dx, y);
      }
      c.drawPath(path, strokeOf(color, width, round: true));
    }

    c.save();
    if (grow < .1) c.clipRect(Rect.fromLTWH(w * (1 - grow / .1), 0, w * 2, h));
    line(8 * q, const Color(0xFF5B3A20), 0);
    line(2.6 * q, const Color(0xFF94683F), -1.8 * q);
    c.restore();

    for (final n in _nodes) {
      final big = data.busiest?.month == n.month, none = data.months[n.month] == 0, k = grown(n);
      at(n, n.side, n.angle, () {
        _leaf(
          c,
          l * n.length,
          lw,
          k,
          big ? const Color(0xFFFFC93A) : const Color(0xFF23774A),
          big ? const Color(0xFFF5AE12) : const Color(0xFF17603A),
          big ? const Color(0xFFFFE08A) : const Color(0xFF3E9560),
        );
        final o = clamp((k - .8) * 5) * (none ? .7 : 1);
        if (o <= 0) return;
        c.translate(l * n.length * .67, 0);
        c.scale(n.side, 1);
        _names[n.month]!.paint(c, const Offset(0, 1), opacity: o);
      });
    }

    // Cherries last, so no leaf hides one.
    for (final n in _nodes) {
      final count = _fruit[n.month], x = stem(n.y), r = 12.6 * q * (count > 7 ? .78 : 1);
      final start = 1 + (n.month - _first) * .15, sway = math.sin(t * 1.1 + n.month) * .7;
      if (count == 0) {
        final z = ease((t - start) / .6);
        if (z > 0) {
          _flower(c, x + n.side * 17 * q + sway, n.y + 3, 12 * q * z, n.month.toDouble());
        }
      }
      for (var i = count - 1; i >= 0; i--) {
        final g = clamp((t - start - i * .09) / .45);
        if (g <= 0) continue;
        final z = 1 + 2.2 * math.pow(g - 1, 3) + 1.2 * math.pow(g - 1, 2);
        if (z <= 0) continue;
        final a = i * 2.4 + n.month * 1.7, d = i == 0 ? 0.0 : r * 1.08 * math.sqrt(i);
        _cherries.paint(
          c,
          x + n.side * r * 1.9 + math.cos(a) * d + sway,
          n.y + r * .3 + math.sin(a) * d * .9,
          r * z,
          a,
        );
      }
    }
  }
}
