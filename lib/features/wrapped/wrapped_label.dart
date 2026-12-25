import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/countries.dart';
import '../../domain/tasting_words.dart';
import '../../domain/wrapped.dart';
import '../../l10n/l10n.dart';
import 'wrapped_paint.dart';
import 'wrapped_photos.dart';
import 'wrapped_text.dart';

/// The name of a country, short enough for a big title.
String wrappedCountry(String code) => code == 'US' ? inLanguage(en: 'Hawaii', ca: 'Hawaii', es: 'Hawái') : countryName(code);

/// What the label says, apart from the drawing of it.
class LabelContent {
  LabelContent(WrappedData d)
    : years = ('${d.year}'.substring(0, 2), '${d.year}'.substring(2)),
      coffees = [for (final c in d.top) c.name],
      origins = [for (final (code, _) in d.countries.take(5)) wrappedCountry(code)],
      roaster = d.slides.contains(WrappedSlide.roaster) || d.roasters.length == 1
          ? d.roasters.first.name
          : null,
      taste = d.slides.contains(WrappedSlide.taste) ? noteLabel(d.topTaste!) : null,
      numbers = [
        ('${d.coffees.length}', l10n.statCoffees(d.coffees.length)),
        ('${d.bagCount}', l10n.statBags(d.bagCount)),
        if (d.grams > 0) (kilos(d.grams), l10n.statOfCoffee),
        if (d.countries.isNotEmpty)
          ('${d.countries.length}', l10n.wrappedNumOrigins(d.countries.length)),
        if (d.roasters.isNotEmpty) ('${d.roasters.length}', l10n.wrappedNumRoasters(d.roasters.length)),
        if (d.highs.length > 2) ('${thousands(d.highs.first.meters)} m', l10n.wrappedNumHighest),
      ];

  final (String, String) years;
  final List<String> coffees, origins;
  final String? roaster, taste;
  final List<(String, String)> numbers;

  /// All of it, one thing after another.
  String get spoken => [
    '${years.$1}${years.$2}',
    l10n.wrappedTopCoffees,
    ...coffees,
    if (origins.isNotEmpty) ...[l10n.wrappedTopOrigins, ...origins],
    if (roaster case final r?) ...[l10n.wrappedTopRoaster, r],
    if (taste case final t?) ...[l10n.wrappedTopTaste, t],
    for (final (n, word) in numbers) '$n $word',
    'Remembrew',
  ].join(', ');
}

/// The label of the bag: the whole year on one piece of paper.
class WrappedLabel extends StatelessWidget {
  const WrappedLabel({super.key, required this.data, required this.photos, required this.width});
  final WrappedData data;
  final WrappedPhotos photos;
  final double width;

  static const _rule = BorderSide(color: wrappedDark, width: 1.5);

  // The letters of the lists are apart by a part of 15, whatever their size.
  static final _title = mona(13.5, 500, spacing: -.225 / 13.5, height: 19.5 / 13.5, color: wrappedDark);
  static final _place = mona(15, 500, spacing: -.015, height: 1.3, color: wrappedDark);
  static final _name = mona(15, 780, spacing: -.015, height: 1.3, color: wrappedDark);

  @override
  Widget build(BuildContext context) {
    final content = LabelContent(data);
    final year = bigText(92, wrappedDark, height: .77);
    return Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF6E8),
        borderRadius: BorderRadius.circular(6),
        boxShadow: const [
          BoxShadow(color: Color(0x447A1C00), offset: Offset(0, 12), blurRadius: 21.7),
          BoxShadow(color: Color(0x22000000), offset: Offset(0, 1)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Lines([content.years.$1, content.years.$2], year),
              PhotoTile(photos.of(data.top.first), width: 112, height: 140, radius: 10),
            ],
          ),
          const SizedBox(height: 11),
          _pair(
            _list(l10n.wrappedTopCoffees, content.coffees),
            content.origins.isEmpty ? null : _list(l10n.wrappedTopOrigins, content.origins),
          ),
          if (content.roaster != null || content.taste != null)
            _pair(
              content.roaster == null ? null : _single(l10n.wrappedTopRoaster, content.roaster!),
              content.taste == null ? null : _single(l10n.wrappedTopTaste, content.taste!, fit: true),
            ),
          Container(
            decoration: const BoxDecoration(border: Border(top: _rule)),
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: _Numbers(content.numbers, width - 32),
          ),
          Container(
            decoration: const BoxDecoration(border: Border(top: _rule)),
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 30,
                    child: CustomPaint(painter: _WeeksPainter(weekBags(data))),
                  ),
                ),
                const SizedBox(width: 14),
                Line('Remembrew', mona(15, 850, spacing: -.03, height: 1.45, color: wrappedDark)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Two columns of the same width. One alone takes the first.
  Widget _pair(Widget? a, Widget? b) => Container(
    decoration: const BoxDecoration(border: Border(top: _rule)),
    padding: const EdgeInsets.only(top: 9, bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: a ?? b!),
        const SizedBox(width: 14),
        Expanded(child: a == null || b == null ? const SizedBox() : b),
      ],
    ),
  );

  /// It sits on the same base as the letters of 15 below it.
  Widget _heading(String text) =>
      Transform.translate(offset: const Offset(0, .5), child: Line(text, _title));

  Widget _list(String title, List<String> names) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _heading(title),
      const SizedBox(height: 2),
      for (final (i, name) in names.indexed)
        Row(
          children: [
            SizedBox(width: 9, child: Line('${i + 1}', _place)),
            const SizedBox(width: 7),
            Expanded(child: Line(name, _name)),
          ],
        ),
    ],
  );

  /// With [fit], a [value] that is too long gets smaller instead of cut.
  Widget _single(String title, String value, {bool fit = false}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _heading(title),
      const SizedBox(height: 1),
      if (fit) FittedBox(fit: BoxFit.scaleDown, child: Line(value, _name)) else Line(value, _name),
    ],
  );
}

/// The bags bought in each of the 52 weeks of the year.
List<int> weekBags(WrappedData data) {
  final weeks = List.filled(52, 0), first = DateTime.utc(data.year);
  for (final d in data.bagDates) {
    weeks[math.min(51, DateTime.utc(d.year, d.month, d.day).difference(first).inDays ~/ 7)]++;
  }
  return weeks;
}

/// Three columns as wide as what they hold, spread from side to side.
class _Numbers extends StatelessWidget {
  const _Numbers(this.numbers, this.width);
  final List<(String, String)> numbers;
  final double width;

  @override
  Widget build(BuildContext context) {
    final big = mona(25, 850, spacing: -.035, height: 1, color: wrappedDark);
    final small = mona(13.5, 500, height: 1.15, color: wrappedDark);
    final columns = List.filled(3, 0.0);
    for (final (i, (n, word)) in numbers.indexed) {
      columns[i % 3] = math.max(columns[i % 3], math.max(measure(n, big), measure(word, small)));
    }
    final taken = columns.fold(0.0, (a, b) => a + b), gap = math.max(0.0, (width - taken) / 2);
    final left = [0.0, columns[0] + gap, columns[0] + columns[1] + gap * 2];
    const row = 25 + 13.5 * 1.15, step = row + 9;
    return SizedBox(
      height: ((numbers.length + 2) ~/ 3) * step - 9,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final (i, (n, word)) in numbers.indexed)
            Positioned(
              left: left[i % 3],
              top: (i ~/ 3) * step,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Line(n, big), Line(word, small)],
              ),
            ),
        ],
      ),
    );
  }
}

/// The year as a bar code: a bar for each week, wider with more bags.
class _WeeksPainter extends CustomPainter {
  const _WeeksPainter(this.weeks);
  final List<int> weeks;

  @override
  void paint(Canvas canvas, Size size) {
    final bars = <(double, double)>[];
    var x = 0.0;
    for (final (i, n) in weeks.indexed) {
      final w = n > 0 ? 3.6 + n * 1.2 : 1.3;
      bars.add((x, w));
      x += w + 2 + (i % 4 == 3 ? 1.6 : 0);
    }
    final k = size.width / x, paint = fillOf(wrappedDark);
    for (final (left, w) in bars) {
      canvas.drawRect(Rect.fromLTWH(left * k, 0, w * k, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_WeeksPainter old) => old.weeks != weeks;
}

/// The shared image is this wide on the screen, and 1080 across once made.
const shareWidth = 390.0;
const shareHeight = shareWidth * 1920 / 1080;

/// What is shared: the bag with its label, without anything of the player.
class ShareImage extends StatelessWidget {
  const ShareImage({super.key, required this.data, required this.photos});
  final WrappedData data;
  final WrappedPhotos photos;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: shareWidth,
    height: shareHeight,
    child: ClipRect(
      child: CustomPaint(
        painter: WrappedPainter((c, size) => paintBag(c, size.width, size.height)),
        child: CustomSingleChildLayout(
          delegate: const _ShareLayout(),
          child: WrappedLabel(data: data, photos: photos, width: shareWidth - 52),
        ),
      ),
    ),
  );
}

class _ShareLayout extends SingleChildLayoutDelegate {
  const _ShareLayout();

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => const BoxConstraints();

  @override
  Offset getPositionForChild(Size size, Size child) =>
      Offset(26, size.height / 2 - child.height * .46);

  @override
  bool shouldRelayout(_ShareLayout old) => false;
}
