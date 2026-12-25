import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../domain/flavor_wheel.dart';
import '../../domain/models.dart';
import '../../domain/tasting_words.dart';
import '../../domain/wrapped.dart';
import '../../l10n/l10n.dart';
import 'wrapped_branch.dart';
import 'wrapped_globe.dart';
import 'wrapped_label.dart';
import 'wrapped_paint.dart';
import 'wrapped_photos.dart';
import 'wrapped_text.dart';

/// The width of the canvas, always.
const canvasWidth = 390.0;

/// The size of the canvas, in its own units.
@immutable
class WrappedFrame {
  const WrappedFrame({required this.total, this.top = 0, this.bottom = 0});

  /// The canvas that fills [size], under bars of [padding].
  factory WrappedFrame.of(Size size, EdgeInsets padding) {
    final scale = scaleOf(size);
    return WrappedFrame(
      total: size.height / scale,
      top: math.max(0, padding.top / scale - 6),
      bottom: math.max(0, padding.bottom / scale - 10),
    );
  }

  static double scaleOf(Size size) => math.min(size.width / canvasWidth, size.height / 640);

  /// The whole height.
  final double total;

  /// What everything is moved down by the status bar.
  final double top;

  /// What the lowest things are moved up by the navigation bar.
  final double bottom;

  /// The height of the content, from [top] down.
  double get height => total - top;

  /// A short phone.
  bool get low => height < 740;

  @override
  bool operator ==(Object other) =>
      other is WrappedFrame && other.total == total && other.top == top && other.bottom == bottom;

  @override
  int get hashCode => Object.hash(total, top, bottom);
}

/// One screen: its colours, how long it stays, its drawing and what goes over
/// it. Everything follows the clock it was made with.
class SlideView {
  SlideView({
    required this.background,
    required this.ink,
    required this.seconds,
    required this.spoken,
    required this.content,
    this.draw,
    this.still = false,
    this.beans,
    this.behind,
    this.onDispose,
  });

  final Color background, ink;

  /// Infinite when it stays.
  final double seconds;

  /// What a screen reader says.
  final String spoken;

  /// Placed in the content box: 390 wide, from under the status bar down.
  final List<Widget> content;
  final void Function(Canvas c, double t)? draw;

  /// The drawing does not move, so it is only painted once.
  final bool still;

  /// The ones a finger can stir.
  final Beans? beans;

  /// Painted under everything, where nobody sees it.
  final Widget? behind;
  final VoidCallback? onDispose;

  void dispose() => onDispose?.call();
}

/// For the screen reader.
String _oneLine(String text) => text.replaceAll('\n', ' ');

/// The month (from 0) that starts a sentence, with its article where the
/// language needs one.
String _month(int month) => switch (l10n.localeName) {
  'ca' => const [
    'El gener', 'El febrer', 'El març', "L'abril", 'El maig', 'El juny', //
    'El juliol', "L'agost", 'El setembre', "L'octubre", 'El novembre', 'El desembre',
  ],
  'es' => const [
    'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', //
    'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
  ],
  _ => const [
    'January', 'February', 'March', 'April', 'May', 'June', //
    'July', 'August', 'September', 'October', 'November', 'December',
  ],
}[month];

/// Makes the screens of [data].
class SlideBuilder {
  const SlideBuilder({
    required this.data,
    required this.photos,
    required this.world,
    required this.frame,
    required this.clock,
    this.shareKey,
  });
  final WrappedData data;
  final WrappedPhotos photos;

  /// Null only before the screens that use it.
  final WrappedWorld? world;
  final WrappedFrame frame;

  /// The seconds since the screen started.
  final ValueListenable<double> clock;

  /// The image to share.
  final GlobalKey? shareKey;

  static const _w = canvasWidth;
  double get _h => frame.height;
  double get _hb => frame.height - frame.bottom;

  SlideView build(WrappedSlide slide) => switch (slide) {
    WrappedSlide.open => _open(),
    WrappedSlide.coffees => _coffees(),
    WrappedSlide.kilos => _kilos(),
    WrappedSlide.world => _world(),
    WrappedSlide.height => _height(),
    WrappedSlide.year => _year(),
    WrappedSlide.taste => _taste(),
    WrappedSlide.roaster => _roaster(),
    WrappedSlide.best => _best(),
    WrappedSlide.bag => _bag(),
  };

  // ------------------------------------------------------------------ pieces

  Widget _rise(double delay, Widget child) => Rise(clock: clock, delay: delay, child: child);
  Widget _pop(double delay, Widget child) => Pop(clock: clock, delay: delay, child: child);
  Widget _slam(double delay, Widget child) => Slam(clock: clock, delay: delay, child: child);

  /// Across the screen, 22 from each side.
  Widget _at(double top, Widget child, {double left = 22}) =>
      Positioned(left: left, right: left == 22 ? 22 : null, top: top, child: child);

  Widget _atBottom(double bottom, Widget child) =>
      Positioned(left: 22, right: 22, bottom: bottom + frame.bottom, child: child);

  /// A title: up to the width of the screen, in even lines.
  Widget _mid(String text, Color color, {double size = 31}) {
    final style = midText(color, size: size);
    return Lines(breakLines(text, style, _w - 44, balance: true), style);
  }

  // ------------------------------------------------------------------- open

  SlideView _open() {
    final year = '${data.year}';
    final style = bigText(253, wrappedBagInk, height: .79, spacing: -.06);
    return SlideView(
      background: wrappedBag,
      ink: wrappedBagInk,
      seconds: 5,
      spoken: l10n.wrappedYourYear(year),
      still: true,
      draw: (c, _) {
        paintBag(c, _w, _h);
        if (_h > 760) paintValve(c, _w - 52, 142, 17);
      },
      content: [
        _at(
          _h / 2 - 214,
          left: 16,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _rise(.1, Line(year.substring(0, 2), style)),
              _rise(.22, Line(year.substring(2), style)),
            ],
          ),
        ),
        _atBottom(56, _rise(.5, _mid(l10n.wrappedYourYearLines, wrappedBagInk, size: 36))),
      ],
    );
  }

  // ----------------------------------------------------------------- coffees

  SlideView _coffees() {
    const background = Color(0xFF1A0D07);
    final wall = wallCoffees(data.coffees), count = data.coffees.length;
    const width = _w + 140, column = (width - 24) / 3;
    return SlideView(
      background: background,
      ink: wrappedCream,
      seconds: 6.5,
      spoken: l10n.wrappedDifferentSpoken(data.bagCount, count),
      content: [
        Positioned(
          left: -70,
          top: 0,
          width: width,
          height: 1400,
          child: AnimatedBuilder(
            animation: clock,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var k = 0; k < 3; k++)
                  Positioned(
                    left: k * (column + 12),
                    top: 0,
                    width: column,
                    height: 8 * 202 - 12,
                    child: _WallColumn(
                      clock: clock,
                      odd: k.isOdd,
                      photos: [
                        for (var i = k; i < wall.length; i += 3) photos.of(wall[i]),
                      ],
                    ),
                  ),
              ],
            ),
            builder: (_, child) {
              final k = io((clock.value - .9) / 1.1), s = mix(1.25, 1, k);
              return Transform(
                alignment: Alignment.topCenter,
                transform:
                    Matrix4.translationValues(0, mix(-160, _h < 720 ? 330 : 350, k), 0)
                      ..rotateZ(-7 * math.pi / 180)
                      ..scaleByDouble(s, s, 1, 1),
                child: child,
              );
            },
          ),
        ),
        // The shade the words are read on.
        Positioned(
          left: 0,
          right: 0,
          top: -frame.top,
          height: frame.top + 392,
          child: AnimatedBuilder(
            animation: clock,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [background, background.withValues(alpha: 0)],
                  stops: [(frame.top + 392 * .82) / (frame.top + 392), 1],
                ),
              ),
            ),
            builder: (_, child) =>
                Opacity(opacity: io((clock.value - .9) / 1.1), child: child),
          ),
        ),
        Positioned(
          left: 14,
          right: 22,
          top: 74,
          child: _slam(
            1.5,
            Align(
              alignment: Alignment.topLeft,
              heightFactor: 1,
              child: Counter(
                clock: clock,
                to: count,
                start: 1.5,
                style: bigText(count > 99 ? 150 : 212, wrappedCream, spacing: -.06),
              ),
            ),
          ),
        ),
        _at(
          252,
          _rise(
            1.9,
            _mid(l10n.wrappedDifferent(data.bagCount), wrappedCream),
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------- kilos

  SlideView _kilos() {
    const ink = Color(0xFFFFF6E6);
    final weight = kilos(data.grams), fitted = fitLines(weight, 346, 132, 132);
    final count = thousands((data.grams * 7.5 / 500).round() * 500);
    final pile = Beans(_w, _h, clamp(data.grams / 1000 * 17, 45, (_h - 340) * .3).round());
    return SlideView(
      background: const Color(0xFF0C8AA3),
      ink: ink,
      seconds: 7.5,
      spoken: '${l10n.wrappedYouBought} $weight ${_oneLine(l10n.wrappedBeans(count))}',
      beans: pile,
      onDispose: pile.dispose,
      draw: pile.paint,
      content: [
        _at(78, _rise(.1, _mid(l10n.wrappedYouBought, ink))),
        _at(116, FittedText(fitted, clock: clock, color: ink, delay: .2)),
        _at(
          136 + fitted.height,
          _rise(1.4, _mid(l10n.wrappedBeans(count), ink, size: 27)),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------- world

  SlideView _world() {
    final globe = WrappedGlobe(world: world!, data: data, width: _w, height: _h);
    final countries = data.countries, n = countries.length;
    final favourite = countries[0].$2 > countries[1].$2
        ? l10n.wrappedTheMost(wrappedCountry(countries[0].$1))
        : null;
    return SlideView(
      background: const Color(0xFF0F4A36),
      ink: wrappedCream,
      seconds: 8,
      spoken: ['$n ${l10n.wrappedCountries}', ?favourite].join('. '),
      onDispose: globe.dispose,
      draw: globe.paint,
      content: [
        _at(78, left: 18, _slamAcross(.1, 18, Line('$n', bigText(112, wrappedCream)))),
        _at(178, _rise(.35, _mid(l10n.wrappedCountries, wrappedCream))),
        if (favourite != null) _at(216, _rise(3.1, _mid(favourite, const Color(0xFFFF8A54)))),
      ],
    );
  }

  /// A big number that lands from the middle of its whole row.
  Widget _slamAcross(double delay, double left, Widget child) => _slam(
    delay,
    SizedBox(
      width: _w - left - 22,
      child: Align(alignment: Alignment.topLeft, heightFactor: 1, child: child),
    ),
  );

  // ------------------------------------------------------------------ height

  SlideView _height() {
    const ink = Color(0xFF3A0A32);
    final highest = data.highs.first, lowest = data.highs.last.meters;
    final slope = slopeOf(_h), summit = slope(peakX);
    final others = _alongTheSlope(slope, summit);
    final country = highest.countryCode == null ? null : wrappedCountry(highest.countryCode!);
    final name = mona(21, 800, spacing: -.01, height: 1.08, color: ink);
    final otherName = mona(14, 750, height: 1.1, color: wrappedCream);
    final otherHeight = mona(14, 500, height: 1.1, color: wrappedCream);
    return SlideView(
      background: const Color(0xFFFF9EC0),
      ink: ink,
      seconds: 8,
      spoken: '${_oneLine(l10n.wrappedHighest)} ${thousands(highest.meters)} m: '
          '${[highest.coffee.name, ?country].join(', ')}',
      draw: (c, t) {
        paintMountain(c, t, _w, _h);
        for (final (i, o) in others.indexed) {
          final k = ease((t - 2.3 - (others.length - i) * .14) / .5);
          if (k > 0) c.drawCircle(Offset(o.x, o.y), 4.5 * k, fillOf(wrappedCream));
        }
      },
      content: [
        _at(78, _rise(.1, _mid(l10n.wrappedHighest, ink))),
        _at(
          146,
          Counter(
            clock: clock,
            from: math.min(800, lowest),
            to: highest.meters,
            start: .3,
            length: 2.4,
            suffix: ' m',
            style: bigText(88, ink, wdth: 100),
          ),
        ),
        Positioned(
          left: peakX - 42,
          top: summit - 100,
          child: _pop(
            2.5,
            PhotoTile(photos.of(highest.coffee), width: 84, height: 96, radius: 18, border: 4),
          ),
        ),
        Positioned(
          left: 22,
          top: summit - 92,
          width: 190,
          child: _rise(
            2.8,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Lines(breakLines(highest.coffee.name, name, 190, maxLines: 3), name),
                if (country != null)
                  // On the baseline of a line of the name.
                  Padding(
                    padding: const EdgeInsets.only(top: 4.6),
                    child: Line(
                      country,
                      mona(16, 600, spacing: -.21 / 16, height: 1.08, color: ink),
                    ),
                  ),
              ],
            ),
          ),
        ),
        for (final (i, o) in others.indexed)
          Positioned(
            left: o.x + 14,
            top: o.y + 2,
            width: math.min(190, 372 - o.x),
            child: _rise(
              2.35 + (others.length - i) * .14,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Lines(
                    breakLines(
                      o.height.coffee.name,
                      otherName,
                      math.min(190, 372 - o.x),
                      maxLines: 2,
                    ),
                    otherName,
                  ),
                  Line('${thousands(o.height.meters)} m', otherHeight),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// Up to five more coffees, each at its own height, none too close to
  /// another.
  List<({WrappedHeight height, double x, double y})> _alongTheSlope(
    double Function(double x) slope,
    double summit,
  ) {
    final top = data.highs.first.meters, low = data.highs.last.meters;
    final picked = <(WrappedHeight, double)>[];
    for (final h in data.highs.skip(1)) {
      final k = clamp((h.meters - low) / math.max(1, top - low));
      final y = mix(_h - 150, summit + 96, k);
      if (picked.length < 5 && picked.every((p) => (p.$2 - y).abs() > 52)) picked.add((h, y));
    }
    return [
      for (final (h, y) in picked)
        () {
          var x = 0.0;
          while (x < peakX && slope(x) > y) {
            x++;
          }
          x = clamp(x, 34, 250);
          return (height: h, x: x, y: slope(x));
        }(),
    ];
  }

  // -------------------------------------------------------------------- year

  SlideView _year() {
    const ink = Color(0xFF0B2B20);
    final branch = YearBranch(data: data, width: _w, height: _h, top: frame.low ? 252 : 274);
    final busiest = data.busiest;
    final title = busiest == null
        ? l10n.wrappedHarvest
        : l10n.wrappedRipest(busiest.bags, _month(busiest.month));
    final lasts = data.bagDays == null
        ? null
        : l10n.wrappedLasts(data.bagDays!);
    return SlideView(
      background: const Color(0xFFBDE3F4),
      ink: ink,
      seconds: 8,
      spoken: [_oneLine(title), ?lasts].join('. '),
      onDispose: branch.dispose,
      draw: branch.paint,
      content: [
        _at(78, _rise(.1, _mid(title, ink))),
        if (lasts != null) _at(148, _rise(.35, Line(lasts, smallText(ink)))),
      ],
    );
  }

  // ------------------------------------------------------------------- taste

  SlideView _taste() {
    final families = data.families, bands = tasteBands(families, _hb);
    final rows = <({double y, double height, Color color, Color ink, List<String> words})>[];
    for (final (i, f) in families.indexed) {
      final (color, ink) = tasteColors(f);
      rows.add((
        y: bands[i].y,
        height: bands[i].height,
        color: color,
        ink: ink,
        words: [for (final w in f.words) noteLabel(w)],
      ));
    }
    return SlideView(
      background: wrappedCream,
      ink: wrappedDark,
      seconds: 7.5,
      spoken: '${l10n.wrappedTasted} ${[for (final r in rows) r.words.first].join(', ')}',
      draw: (c, t) =>
          paintWaves(c, t, _w, _h, [for (final r in rows) (y: r.y, color: r.color)]),
      content: [
        _at(78, _rise(.1, _mid(l10n.wrappedTasted, wrappedDark))),
        for (final (i, r) in rows.indexed)
          ...() {
            final more = r.words.skip(1).take(r.height > 150 ? 3 : 2).join(', ');
            final also = more.isNotEmpty && r.height > 100;
            final fitted = fitLines(
              r.words.first,
              346,
              clamp(r.height * .42, 40, 78),
              r.height - (also ? 60 : 42),
            );
            final margin = (r.height - fitted.height - (also ? 26 : 0)) / 2;
            // A bit low, but the small line keeps clear of the next wave,
            // which goes up to 12.6 over its band.
            final top = r.y + margin + (also ? math.min(7, margin - 15) : 7);
            final wait = (rows.length - i) * .2;
            return [
              _at(top, FittedText(fitted, clock: clock, color: r.ink, delay: .9 + wait)),
              if (also)
                _at(
                  top + fitted.height + 6,
                  _rise(1.2 + wait, Line(more, smallText(r.ink, size: 16))),
                ),
            ];
          }(),
      ],
    );
  }

  // ----------------------------------------------------------------- roaster

  SlideView _roaster() {
    final first = data.roasters.first, next = data.roasters.skip(1).take(3).toList();
    final background = solid(photos.of(first.coffees.first).tint), ink = inkOn(background);
    final fitted = fitLines(first.name, 346, 118, _h * (frame.low ? .24 : .3));
    final fan = first.coffees.take(3).toList();
    final top = 122 + fitted.height + 58, room = _hb - top - 34 - next.length * 34;
    final s = clamp((room - 24) / 238, .4, 1.15);
    // How far from the middle each one is; the first goes in front.
    final places = switch (fan.length) {
      1 => const [0.0],
      2 => const [-.5, .5],
      _ => const [0.0, -1.0, 1.0],
    };
    Widget photo(int i) {
      final o = places[i], width = 164 * s, height = 208 * s;
      return Positioned(
        left: 195,
        top: top + 20 + o.abs() * 16,
        width: width,
        height: height,
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.translationValues(o * 96 * s - 82 * s, 0, 0)
            ..rotateZ(o * 9 * math.pi / 180),
          child: _pop(
            1 + i * .13,
            PhotoTile(
              photos.of(fan[i]),
              radius: 20,
              shadow: const BoxShadow(
                color: Color(0x44000000),
                offset: Offset(0, 10),
                blurRadius: 21.7,
              ),
            ),
          ),
        ),
      );
    }

    final row = mona(17, 750, height: 2, color: ink);
    final bags = l10n.wrappedBagsFromThem(first.bags);
    return SlideView(
      background: background,
      ink: ink,
      seconds: 7.5,
      spoken: '${l10n.wrappedGoingBack} ${first.name}. $bags',
      content: [
        for (var i = 1; i < fan.length; i++) photo(i),
        photo(0),
        _at(78, _rise(.1, _mid(l10n.wrappedGoingBack, ink))),
        _at(122, FittedText(fitted, clock: clock, color: ink, delay: .35)),
        _at(130 + fitted.height, _rise(.7, Line(bags, smallText(ink, size: 21)))),
        _atBottom(
          26,
          Column(
            children: [
              for (final (i, r) in next.indexed)
                _rise(
                  1.7 + i * .12,
                  Row(
                    children: [
                      Expanded(child: Line(r.name, row)),
                      const SizedBox(width: 12),
                      Line('${r.bags}', row),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------- best

  SlideView _best() {
    const ink = Color(0xFF3A0A32), photoTop = 96.0;
    final best = data.top.first, rest = data.top.skip(1).toList();
    final fitted = fitLines(best.name, 346, 92, _h * .2);
    final height = clamp(_hb - 122 - fitted.height - 60 - (frame.low ? 104 : 126), 190, 470);
    final width = math.min(330.0, height * .84), start = .55 * rest.length + .2;
    final small = mona(11.5, 700, spacing: -.03, height: 1.15, color: ink);
    final each = math.min(80.0, (346 - 10 * (rest.length - 1)) / rest.length);
    return SlideView(
      background: const Color(0xFFFF9EC0),
      ink: ink,
      seconds: 8 + start,
      spoken: '${l10n.wrappedCoffeeOfYear}: ${best.name}',
      // The petals open behind the photo.
      draw: (c, t) =>
          paintPetals(c, t, Offset(_w / 2, photoTop + height / 2), ease((t - start) / 1.1)),
      content: [
        for (var i = 0; i < rest.length; i++) _countdown(rest[rest.length - 1 - i], i, rest.length + 1 - i),
        Positioned(
          left: 195 - width / 2,
          top: photoTop,
          child: _pop(
            start,
            PhotoTile(
              photos.of(best),
              width: width,
              height: height,
              radius: 30,
              shadow: const BoxShadow(
                color: Color(0x557A1040),
                offset: Offset(0, 18),
                blurRadius: 33.8,
              ),
            ),
          ),
        ),
        if (data.topBags > 1)
          Positioned(
            left: math.min(195 + width / 2 - 62, 284),
            top: photoTop + height - 76,
            width: 100,
            height: 100,
            child: _pop(
              start + .5,
              CustomPaint(
                painter: const WrappedPainter(paintSeal),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Line(
                      '${data.topBags}',
                      mona(33, 900, spacing: -.04, height: .9, color: wrappedCream),
                    ),
                    const SizedBox(height: 2),
                    Line(l10n.wrappedSealBags, mona(16, 750, spacing: -.02, height: .9, color: wrappedCream)),
                  ],
                ),
              ),
            ),
          ),
        _at(
          photoTop + height + 22,
          _rise(start + .6, Line(l10n.wrappedCoffeeOfYear, smallText(ink, size: 19))),
        ),
        _at(
          photoTop + height + 48,
          FittedText(fitted, clock: clock, color: ink, delay: start + .7),
        ),
        _atBottom(
          22,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, c) in rest.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                _rise(
                  start + 1.4 + i * .1,
                  SizedBox(
                    width: each,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PhotoTile(
                          photos.of(c),
                          width: each,
                          height: frame.low ? 64 : 84,
                          radius: 14,
                        ),
                        const SizedBox(height: 6),
                        Lines(breakLines(c.name, small, each, maxLines: 2), small),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// One of the coffees before the first, alone on the screen for a moment.
  Widget _countdown(Coffee coffee, int turn, int place) {
    const ink = Color(0xFF3A0A32);
    final from = turn * .55, name = midText(ink);
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: _h,
      child: AnimatedBuilder(
        animation: clock,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Line('$place', bigText(120, ink)),
            const SizedBox(height: 22),
            PhotoTile(photos.of(coffee), width: 210, height: 250, radius: 24),
            const SizedBox(height: 18),
            Lines(
              breakLines(coffee.name, name, _w - 40, maxLines: 6, balance: true),
              name,
              center: true,
            ),
          ],
        ),
        builder: (_, child) {
          final t = clock.value;
          if (t < from || t >= from + .55) return const SizedBox();
          final k = ease((t - from) / .3);
          return Opacity(
            opacity: k,
            child: Transform.scale(scale: mix(.8, 1, k), child: child),
          );
        },
      ),
    );
  }

  // --------------------------------------------------------------------- bag

  SlideView _bag() {
    // On a short phone the label is made wider and then shrunk to its place.
    final low = frame.low, scale = low ? .8 : 1.0;
    final width = low ? 348.4 : _w - 52;
    return SlideView(
      background: wrappedBag,
      ink: wrappedBagInk,
      seconds: double.infinity,
      spoken: LabelContent(data).spoken,
      still: true,
      behind: Positioned(
        left: 0,
        top: 0,
        child: RepaintBoundary(
          key: shareKey,
          child: ShareImage(data: data, photos: photos),
        ),
      ),
      draw: (c, _) => paintBag(c, _w, _h),
      content: [
        Positioned(
          left: (_w - width) / 2,
          width: width,
          top: low ? 72 : 100,
          bottom: (low ? 92 : 98) + frame.bottom,
          child: OverflowBox(
            minHeight: 0,
            maxHeight: double.infinity,
            child: _slam(
              .25,
              FittedBox(
                child: WrappedLabel(data: data, photos: photos, width: width / scale),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Photos going up, or down, without end.
class _WallColumn extends StatelessWidget {
  const _WallColumn({required this.clock, required this.odd, required this.photos});
  final ValueListenable<double> clock;
  final bool odd;
  final List<WrappedPhoto> photos;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: clock,
    child: RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, p) in photos.indexed)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
              child: PhotoTile(p, height: 190, radius: 18),
            ),
        ],
      ),
    ),
    builder: (_, child) {
      final t = clock.value, moved = t * 16 - 260 * (1 - ease(t / 1.6));
      return Transform.translate(
        offset: Offset(0, (odd ? -moved : moved) - (odd ? 40 : 190)),
        child: child,
      );
    },
  );
}

const _citrus = (Color(0xFFFF7A12), Color(0xFF331000));
const _berry = (Color(0xFF4A3BB0), wrappedCream);

const _wordColors = {
  'Citrus': _citrus,
  'Orange': _citrus,
  'Grapefruit': _citrus,
  'Peach': _citrus,
  'Apricot': _citrus,
  'Mango': _citrus,
  'Blueberry': _berry,
  'Blackberry': _berry,
  'Blackcurrant': _berry,
  'Plum': _berry,
  'Grape': _berry,
};

/// The band of each family, down to [bottom]: higher with more of the year.
List<({double y, double height})> tasteBands(List<WrappedFamily> families, double bottom) {
  const start = 158.0, least = 82.0;
  final free = bottom - start - least * families.length;
  final bands = <({double y, double height})>[];
  var y = start;
  for (final f in families) {
    final height = least + free * f.share;
    bands.add((y: y, height: height));
    y += height;
  }
  return bands;
}

/// The colour of the band of [family] and of the letters on it: those of its
/// main word when it has its own.
(Color band, Color ink) tasteColors(WrappedFamily family) =>
    _wordColors[family.words.first] ??
    switch (family.category) {
      FlavorCategory.fruity => const (Color(0xFFFF4A3D), Color(0xFF2A0603)),
      FlavorCategory.floral => const (Color(0xFFF7A6D2), Color(0xFF3A0A26)),
      FlavorCategory.sweet => const (Color(0xFFFFB81F), Color(0xFF3A1D00)),
      FlavorCategory.nuttyCocoa => const (Color(0xFF5B2A16), Color(0xFFFFE6CC)),
      FlavorCategory.spices => const (Color(0xFFC8541A), wrappedCream),
      FlavorCategory.roasted => const (Color(0xFF2A1610), Color(0xFFFFE6CC)),
      FlavorCategory.sourFermented => const (Color(0xFF8A2C6B), Color(0xFFFFE3F2)),
      FlavorCategory.greenVegetative => const (Color(0xFF4E9A4A), Color(0xFF08210B)),
      FlavorCategory.other => const (Color(0xFF7D8A8F), Color(0xFF0E1517)),
    };
