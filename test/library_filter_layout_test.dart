import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';

import 'library_harness.dart';

const _ratio = 2.0;

/// How far the drawing may be from the centre of its circle, in dp.
const _tolerance = 0.5;

void main() {
  setUpAll(() async {
    final loader = FontLoader('RemembrewIcons')
      ..addFont(
        Future.value(
          ByteData.sublistView(File('assets/fonts/RemembrewIcons.ttf').readAsBytesSync()),
        ),
      );
    await loader.load();
  });

  // Measured on the picture, not on the boxes: a box can be centred and its
  // drawing not.
  testWidgets('the drawing of each brew method is in the middle of its circle', (tester) async {
    await pumpLibrary(
      tester,
      pixelRatio: _ratio,
      filter: const CoffeeFilter(shelf: ShelfView.library),
      seed: (r) async {
        for (final b in BrewTarget.values) {
          await r.saveCoffee(Coffee(name: b.label, bestFor: {b}));
        }
      },
    );
    await tester.tap(find.byTooltip('Filters'));
    await settle(tester, 12);

    final table = <String>[];
    for (final method in BrewTarget.values) {
      final option = find.byKey(ValueKey('library-filter-method-${method.name}'));
      for (final marked in [false, true]) {
        await tester.ensureVisible(option);
        await tester.pump();
        if (marked) {
          await tester.tap(option);
          await settle(tester, 12); // the ripple goes
        }
        final circle = tester.getRect(
          find.descendant(
            of: option,
            matching: find.byWidgetPredicate(
              (w) => w is Container && w.constraints?.maxWidth == 60,
            ),
          ),
        );
        final ink = (await tester.runAsync(() => _ink(tester, option, circle.center)))!;
        final off = ink.center - circle.center;
        table.add(
          '${method.label.padRight(13)} ${marked ? 'marked  ' : 'unmarked'} '
          '${off.dx.toStringAsFixed(2)} ${off.dy.toStringAsFixed(2)}',
        );
        expect(ink.width, inInclusiveRange(14, 30), reason: 'the drawing of ${method.name}');
        expect(off.dx.abs(), lessThanOrEqualTo(_tolerance), reason: '${method.name} $marked');
        expect(off.dy.abs(), lessThanOrEqualTo(_tolerance), reason: '${method.name} $marked');

        final name = tester.getCenter(
          find.descendant(of: option, matching: find.text(method.label)),
        );
        expect(name.dx, closeTo(circle.center.dx, _tolerance), reason: 'name of ${method.name}');
        if (marked) {
          await tester.tap(option);
          await tester.pump();
        }
      }
    }
    printOnFailure(table.join('\n'));
    if (Platform.environment['SHOW_TABLE'] != null) debugPrint(table.join('\n'));
  });
}

/// What is drawn in the 40 dp in the middle of the circle: everything that is
/// not its background.
Future<Rect> _ink(WidgetTester tester, Finder option, Offset centre) async {
  RenderObject node = tester.renderObject(option);
  while (node is! RenderRepaintBoundary) {
    node = node.parent!;
  }
  final image = await node.toImage(pixelRatio: _ratio);
  final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final middle = node.globalToLocal(centre) * _ratio;
  int at(int x, int y) => data.getUint32((y * image.width + x) * 4);
  // Beside the drawing, inside the circle.
  final background = at((middle.dx - 24 * _ratio).round(), middle.dy.round());
  int far(int a, int b) => [
    for (final s in [8, 16, 24]) ((a >> s & 255) - (b >> s & 255)).abs(),
  ].reduce(max);

  // The mark of a chosen one, in the corner, does not count.
  final badge = middle + const Offset(24, 22) * _ratio;
  var box = Rect.zero;
  const half = 20 * _ratio;
  for (var y = (middle.dy - half).round(); y < middle.dy + half; y++) {
    for (var x = (middle.dx - half).round(); x < middle.dx + half; x++) {
      if ((Offset(x + .5, y + .5) - badge).distance <= 12 * _ratio) continue;
      if (far(at(x, y), background) < 24) continue;
      final pixel = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
      box = box == Rect.zero ? pixel : box.expandToInclude(pixel);
    }
  }
  final origin = node.localToGlobal(Offset.zero);
  image.dispose();
  return Rect.fromLTRB(
    box.left / _ratio,
    box.top / _ratio,
    box.right / _ratio,
    box.bottom / _ratio,
  ).shift(origin);
}
