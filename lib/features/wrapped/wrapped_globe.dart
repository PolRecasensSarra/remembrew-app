import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/wrapped.dart';
import 'wrapped_paint.dart';
import 'wrapped_text.dart';

/// A country of the globe.
class GlobeCountry {
  const GlobeCountry(this.code, this.x, this.y, this._outlines);
  final String code;

  /// The longitude and latitude of its pin.
  final double x, y;

  /// For each outline, three numbers a point: its place on a ball of radius 1.
  final List<Float64List> _outlines;
}

const _degree = math.pi / 180;

/// The countries of the world. `US` is only Hawaii, as in [coffeeCountries];
/// the rest of the United States is `US-`.
class WrappedWorld {
  WrappedWorld._(this.countries);

  factory WrappedWorld.parse(String json) => WrappedWorld._([
    for (final c in (jsonDecode(json) as List).cast<Map<String, Object?>>())
      GlobeCountry(
        c['c']! as String,
        (c['x']! as num).toDouble(),
        (c['y']! as num).toDouble(),
        [for (final p in c['p']! as List) _onBall((p as List).cast<num>())],
      ),
  ]);

  static const asset = 'assets/wrapped/globe.json';

  static Future<WrappedWorld> load() async => WrappedWorld.parse(await rootBundle.loadString(asset));

  final List<GlobeCountry> countries;

  static Float64List _onBall(List<num> outline) {
    final out = Float64List(outline.length ~/ 2 * 3);
    for (var i = 0, o = 0; i + 1 < outline.length; i += 2, o += 3) {
      final lon = outline[i] * _degree, lat = outline[i + 1] * _degree;
      out[o] = math.cos(lat) * math.sin(lon);
      out[o + 1] = math.cos(lat) * math.cos(lon);
      out[o + 2] = math.sin(lat);
    }
    return out;
  }
}

/// The globe that turns once and stops at the favourite origin.
class WrappedGlobe {
  WrappedGlobe({
    required WrappedWorld world,
    required this.data,
    required this.width,
    required this.height,
  }) {
    final byCode = {for (final c in world.countries) c.code: c};
    final counts = data.countries;
    _front = byCode[counts.first.$1];
    _lead = counts.first.$2 > (counts.length > 1 ? counts[1].$2 : 0);
    for (final (i, (code, n)) in counts.indexed) {
      final country = byCode[code];
      if (country == null) continue;
      final big = i == 0 && _lead;
      _mine.add((
        order: i,
        country: country,
        big: big,
        label: CenteredText('$n', mona(big ? 21 : 13, 800, color: Colors.white)),
      ));
    }
    final codes = {for (final m in _mine) m.country.code};
    _others = [
      for (final c in world.countries)
        if (!codes.contains(c.code)) c,
    ];
    // Drawn in the order of the world, like the others.
    final at = {for (final (i, c) in world.countries.indexed) c: i};
    _mineInWorld = [..._mine]..sort((a, b) => at[a.country]!.compareTo(at[b.country]!));
  }

  final WrappedData data;
  final double width, height;

  late final GlobeCountry? _front;

  /// Whether one country has more coffees than any other.
  late final bool _lead;
  final _mine = <({int order, GlobeCountry country, bool big, CenteredText label})>[];
  late final List<({int order, GlobeCountry country, bool big, CenteredText label})> _mineInWorld;
  late final List<GlobeCountry> _others;

  void dispose() {
    for (final m in _mine) {
      m.label.dispose();
    }
  }

  void paint(Canvas c, double t) {
    final r = math.min(232.0, height * .29), cx = width / 2;
    final cy = height - r - 34 + mix(r * 1.5, 0, ease(t / 1.2)), center = Offset(cx, cy);
    final turn = 1 - math.pow(1 - clamp((t - .1) / 4), 3).toDouble();
    final lon = ((_front?.x ?? 0) + 8 + mix(-400, 0, turn)) * _degree;
    final lat = mix(8, clamp(_front?.y ?? 0, -14, 20), io((t - 1.5) / 2.4)) * _degree;
    final sinLat = math.sin(lat), cosLat = math.cos(lat), sinLon = math.sin(lon), cosLon = math.cos(lon);

    // Null when nothing of it is on this side.
    Path? shape(GlobeCountry country) {
      Path? path;
      for (final p in country._outlines) {
        var seen = false;
        final flat = Float64List(p.length ~/ 3 * 2);
        for (var i = 0, o = 0; i < p.length; i += 3, o += 2) {
          final across = p[i] * cosLon - p[i + 1] * sinLon;
          final ahead = p[i + 1] * cosLon + p[i] * sinLon;
          final up = cosLat * p[i + 2] - sinLat * ahead;
          if (sinLat * p[i + 2] + cosLat * ahead > 0) {
            seen = true;
            flat[o] = across;
            flat[o + 1] = up;
          } else {
            // Behind: to the edge of the ball.
            final m = hypot(across, up), d = m == 0 ? 1.0 : m;
            flat[o] = across / d;
            flat[o + 1] = up / d;
          }
        }
        if (!seen) continue;
        path ??= Path();
        path.moveTo(cx + flat[0] * r, cy - flat[1] * r);
        for (var i = 2; i < flat.length; i += 2) {
          path.lineTo(cx + flat[i] * r, cy - flat[i + 1] * r);
        }
        path.close();
      }
      return path;
    }

    c.drawCircle(center, r + 16, fillOf(const Color(0xFF0A3225)));
    c.drawCircle(center, r, fillOf(const Color(0xFF1B6E58)));
    c.save();
    c.clipPath(Path()..addOval(Rect.fromCircle(center: center, radius: r)));
    c.drawRect(
      Rect.fromCircle(center: center, radius: r),
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          r * 1.05,
          const [
            Color.fromRGBO(120, 220, 180, .42),
            Color.fromRGBO(120, 220, 180, 0),
            Color.fromRGBO(0, 30, 20, .38),
          ],
          const [0, .6, 1],
          TileMode.clamp,
          null,
          Offset(cx - r * .4, cy - r * .5),
          r * .1,
        ),
    );
    final land = fillOf(const Color(0xFF7FC8A2)), border = strokeOf(const Color(0xFF1B6E58), .7);
    void plain(Path path) {
      c.drawPath(path, land);
      c.drawPath(path, border);
    }

    for (final country in _others) {
      final path = shape(country);
      if (path != null) plain(path);
    }
    for (final m in _mineInWorld) {
      final path = shape(m.country);
      if (path == null) continue;
      plain(path);
      final k = ease((t - 1 - m.order * .16) / .5);
      if (k <= 0) continue;
      final color = m.big ? wrappedOrange : const Color(0xFFFFC21A);
      c.drawPath(path, fillOf(color.withValues(alpha: k)));
      c.drawPath(path, strokeOf(const Color(0xFF0F4A36).withValues(alpha: k), 1));
    }
    c.restore();

    // Pins: how many coffees from each country. One that would touch another
    // is left out.
    final put = <(Offset, double)>[];
    for (final m in _mine) {
      final lo = m.country.x * _degree - lon, la = m.country.y * _degree;
      final a = math.cos(la), b = math.sin(la), ahead = a * math.cos(lo);
      final front = sinLat * b + cosLat * ahead;
      final k = ease((t - 1.15 - m.order * .16) / .5) * clamp((front - .16) * 5);
      if (k <= 0) continue;
      final radius = (m.big ? 21 : 12) * k;
      final at = Offset(cx + a * math.sin(lo) * r, cy - (cosLat * b - sinLat * ahead) * r);
      if (put.any((p) => (p.$1 - at).distance < p.$2 + radius)) continue;
      put.add((at, radius));
      c.drawCircle(at, radius, fillOf(const Color(0xFF0B2B20)));
      m.label.paint(c, at + const Offset(0, .5), scale: k);
    }
  }
}
