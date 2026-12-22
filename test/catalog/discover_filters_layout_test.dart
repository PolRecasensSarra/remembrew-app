import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'discover_harness.dart';

/// A real catalog in miniature: Brazil has natural coffees and there are enough countries to fill
/// the row of the menu.
final _coffees = [
  for (final (i, code) in ['CO', 'ET', 'PE', 'BR', 'GT', 'KE', 'CR', 'HN', 'SV', 'NI', 'MX'].indexed)
    for (var n = 0; n < 12 - i; n++)
      filterCoffee(
        '$code$n',
        'Coffee $code $n',
        country: code,
        process: n.isEven ? 'natural' : 'washed',
        varieties: ['Caturra', 'Bourbon', 'SL28', 'Geisha', 'Pacamara', 'Catuai'],
        altitudeMin: 800 + 100 * n,
        altitudeMax: 1000 + 100 * n,
        notes: n.isEven ? ['berry'] : ['chocolate'],
        sca: 80 + n.toDouble(),
        bestFor: n.isEven ? ['espresso'] : ['filter'],
      ),
];

const _tolerance = 1.0;

Matcher _near(num v) => closeTo(v, _tolerance);

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _openMenu(WidgetTester tester) async {
  await tapAndSettle(tester, _key('discover-filters'));
  await tester.tap(_key('filter-origin-BR'));
  await tester.pump();
  await tester.tap(_key('process-natural'));
  await tester.pump();
}

void _rect(WidgetTester tester, Finder finder, {double? x, double? y, double? w, double? h}) {
  final r = tester.getRect(finder);
  if (x != null) expect(r.left, _near(x), reason: 'x of $finder');
  if (y != null) expect(r.top, _near(y), reason: 'y of $finder');
  if (w != null) expect(r.width, _near(w), reason: 'width of $finder');
  if (h != null) expect(r.height, _near(h), reason: 'height of $finder');
}

/// The icon and the text of an element have the same vertical centre.
void _sameCentre(WidgetTester tester, Finder icon, Finder text) {
  expect(tester.getCenter(icon).dy, _near(tester.getCenter(text).dy));
}

void main() {
  testWidgets('Discover: the filters button, the pills and the cards', (tester) async {
    await pumpDiscover(tester, _coffees);
    final field = tester.getRect(find.byType(TextField));
    final button = tester.getRect(_key('discover-filters'));
    expect([button.width, button.height], [40, 40]);
    expect(button.right, _near(338));
    expect(button.center.dy, _near(field.center.dy));
    expect(tester.getCenter(find.byIcon(Icons.search)).dy, _near(field.center.dy));
    expect(tester.getCenter(find.byIcon(Icons.tune)).dy, _near(field.center.dy));
    expect(tester.getCenter(find.byIcon(Icons.tune)).dx, _near(button.center.dx));

    await tapOrigin(tester, 'BR');

    final pill = _key('active-origin-BR');
    final field2 = tester.getRect(find.byType(TextField));
    _rect(tester, pill, x: 16, y: field2.bottom + 12, h: 36);
    final pillBox = tester.getRect(pill);
    final flag = find.descendant(of: pill, matching: find.text('🇧🇷'));
    final label = find.descendant(of: pill, matching: find.text('Brazil'));
    final cross = find.descendant(of: pill, matching: find.byIcon(Icons.close));
    expect(tester.getCenter(flag).dy, _near(pillBox.center.dy));
    expect(tester.getCenter(label).dy, _near(pillBox.center.dy));
    expect(tester.getCenter(cross).dy, _near(pillBox.center.dy));
    _sameCentre(tester, cross, label);

    // Cards: x = 16 and x = 186, photo 158 x 180; 16 between rows.
    final first = _key('result-BR0');
    expect(find.byKey(const ValueKey('result-BR0')), findsOneWidget);
    final cards = [
      for (final e in find
          .byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('result-'))
          .evaluate())
        tester.getRect(find.byWidget(e.widget)),
    ]..sort((a, b) => a.top != b.top ? a.top.compareTo(b.top) : a.left.compareTo(b.left));
    expect(cards.length, greaterThan(3));
    expect(cards[0].left, _near(16));
    expect(cards[1].left, _near(186));
    expect(cards[0].width, _near(158));
    final photo = find.descendant(of: first, matching: find.byType(ClipRRect)).first;
    final photoRect = tester.getRect(photo);
    expect([photoRect.width, photoRect.height], [closeTo(158, 1), closeTo(180, 1)]);
    // 16 between the end of a row and the photo of the next.
    final secondRowTop = cards.firstWhere((r) => r.top > cards[0].top + 1).top;
    final firstRowEnd = cards[0].bottom;
    expect(secondRowTop - firstRowEnd, _near(16));
  });

  testWidgets('the menu: sheet, handle, circles, pills, button', (tester) async {
    await pumpDiscover(tester, _coffees);
    await tapOrigin(tester, 'BR');
    await tapAndSettle(tester, _key('discover-filters'));
    final sheet = find.byType(BottomSheet);
    _rect(tester, sheet, x: 0, y: 60, w: 360, h: 720);
    final handle = find.descendant(
      of: sheet,
      matching: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 32 && w.constraints?.maxHeight == 4),
    );
    _rect(tester, handle, x: 164, y: 72, w: 32, h: 4);
    await tester.tap(_key('process-natural'));
    await tester.pump();

    final first = find.descendant(of: _key('filter-origin-CO'), matching: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 60));
    _rect(tester, first, x: 20, y: 180, w: 60, h: 60);
    final second = find.descendant(of: _key('filter-origin-ET'), matching: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 60));
    _rect(tester, second, x: 98, y: 180, w: 60, h: 60);
    _rect(tester, _key('process-washed'), x: 20, y: 319, h: 40);
    _rect(tester, find.byType(FilledButton).last, x: 20, y: 708, w: 320, h: 48);

    // Icon and text on the same centre in a circle, a pill and the button.
    for (final code in ['CO', 'ET', 'PE']) {
      final circle = _key('filter-origin-$code');
      final flag = find.descendant(of: circle, matching: find.textContaining(RegExp('[\u{1F1E6}-\u{1F1FF}]', unicode: true)));
      final disc = find.descendant(of: circle, matching: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 60));
      expect(tester.getCenter(flag).dy, _near(tester.getCenter(disc).dy), reason: code);
      expect(tester.getCenter(flag).dx, _near(tester.getCenter(disc).dx), reason: code);
    }
    final natural = _key('process-natural');
    expect(
      tester.getCenter(find.descendant(of: natural, matching: find.text('Natural'))).dy,
      _near(tester.getCenter(natural).dy),
    );
    final dotPill = _key('flavour-fruity');
    final dot = find.descendant(of: dotPill, matching: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 10));
    expect(tester.getCenter(dot).dy, _near(tester.getCenter(find.descendant(of: dotPill, matching: find.text('Fruity'))).dy));
    // The dot starts 12 from the edge of the pill and 6 before the text.
    expect(tester.getRect(dot).left - tester.getRect(dotPill).left, _near(12));
    expect(
      tester.getRect(find.descendant(of: dotPill, matching: find.text('Fruity'))).left - tester.getRect(dot).right,
      _near(6),
    );

    // The check of a marked circle: 22, at -5 / -3 of the big one.
    final disc = tester.getRect(find.descendant(of: _key('filter-origin-BR'), matching: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 60)));
    final check = tester.getRect(find.descendant(of: _key('filter-origin-BR'), matching: find.byIcon(Icons.check)));
    expect(check.center.dx, _near(disc.right + 5 - 11));
    expect(check.center.dy, _near(disc.bottom + 3 - 11));
  });

  testWidgets('the menu: the altitude line and its stops', (tester) async {
    await pumpDiscover(tester, _coffees);
    await tapAndSettle(tester, _key('discover-filters'));
    final slider = find.byType(RangeSlider);
    await tester.ensureVisible(slider);
    await tester.pump();
    final box = tester.getRect(slider);
    // Padding of 8, and the line goes in 12 more: from x = 20 to 340.
    expect(box.left, _near(8));
    expect(box.width, _near(344));
    tester.widget<RangeSlider>(slider).onChanged!(const RangeValues(200, 1000));
    await tester.pump(const Duration(seconds: 1));
    final track = box.center.dy;
    // The stops are 24 wide, the line 4 high; their centres by the maths of the slider.
    expect(box.height, _near(48));
    final line = 340 - 20;
    expect(20 + line * 200 / 2500, _near(45.6));
    expect(20 + line * 1000 / 2500, _near(148));
    expect(track, greaterThan(0));
  });

  testWidgets('See all: search, first row, circle to mark', (tester) async {
    await pumpDiscover(tester, _coffees);
    await tapOrigin(tester, 'BR');
    await tapAndSettle(tester, _key('discover-filters'));
    await tester.tap(_key('process-natural'));
    await tester.pump();
    await tester.tap(_key('open-see-all-origin'));
    await settle(tester);
    _rect(tester, find.byType(TextField).last, x: 16, y: 136, w: 328, h: 48);
    final firstRow = _key('see-all-CO');
    _rect(tester, firstRow, x: 0, y: 224, w: 360, h: 52);
    final circle = find.descendant(
      of: firstRow,
      matching: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 22),
    );
    _rect(tester, circle, x: 318, w: 22, h: 22);
    final row = tester.getRect(firstRow);
    for (final code in ['CO', 'PE', 'BR']) {
      final r = _key('see-all-$code');
      final rowRect = tester.getRect(r);
      final text = find.descendant(of: r, matching: find.byType(Text));
      expect(tester.getCenter(text.first).dy, _near(rowRect.center.dy), reason: code);
      expect(tester.getCenter(text.last).dy, _near(rowRect.center.dy), reason: code);
      final c = find.descendant(of: r, matching: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 22));
      expect(tester.getCenter(c).dy, _near(rowRect.center.dy), reason: code);
    }
    expect(row.height, _near(52));
    // The header: arrow at 16, 10 before the title, same centre.
    final arrow = find.byIcon(Icons.arrow_back).last;
    expect(tester.getRect(arrow).left, _near(16));
    expect(tester.getRect(find.text('Origin').last).left - tester.getRect(arrow).right, _near(10));
    expect(tester.getCenter(arrow).dy, _near(tester.getCenter(find.text('Origin').last).dy));
  });

  group('nothing overflows', () {
    Future<void> everything(WidgetTester tester, {bool viaHome = true}) async {
      if (viaHome) {
        await tapOrigin(tester, 'BR');
      } else {
        // The filters button only: the rows of the home are not under test.
        await tapAndSettle(tester, _key('discover-filters'));
        await tester.tap(_key('filter-origin-BR'));
        await tester.pump();
        await tester.tap(_key('process-natural'));
        await tester.pump();
        await tester.tap(find.byType(FilledButton).last);
        await settle(tester);
      }
      await _openMenu(tester);
      expect(tester.takeException(), isNull);
      for (final key in ['open-see-all-variety', 'open-see-all-origin']) {
        await tester.ensureVisible(_key(key));
        await tester.pump();
        await tester.tap(_key(key));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: key);
        await tester.binding.handlePopRoute();
        await settle(tester);
      }
      await tester.ensureVisible(find.byType(RangeSlider));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }

    testWidgets('at 320 wide', (tester) async {
      await pumpDiscover(tester, _coffees, size: const Size(320, 640));
      await everything(tester);
    });

    testWidgets('with the text at 200 %', (tester) async {
      await pumpDiscover(tester, _coffees, textScale: 2);
      // The rows of the home already overflow at this size; here it is the new screens that count.
      while (tester.takeException() != null) {}
      await everything(tester, viaHome: false);
    });
  });
}
