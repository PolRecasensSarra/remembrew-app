import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/data/catalog/catalog_photos.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/domain/countries.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/discover/discover_cards.dart';

import '../helpers.dart';
import 'discover_harness.dart';
import 'fake_content.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Finder _in(String key, String text) => find.descendant(of: _key(key), matching: find.text(text));

const _unopened = 'Unopened bag';
const _library = 'In your library';

/// As tall as the whole page.
const _tall = Size(360, 2600);

final _coffees = [
  filterCoffee('a', 'Kiamabara', bestFor: ['omni']),
  filterCoffee('b', 'Kii AA', roaster: 'r2'),
  filterCoffee('c', 'Karatina', roaster: 'r3'),
  filterCoffee('d', 'Gachatha', country: 'ET'),
  filterCoffee('e', 'Kiambu', country: 'ET'),
];

Future<int> _own(CoffeeRepository r, String catalogId, {String name = 'Mine'}) => r.saveCoffee(
  Coffee(
    name: name,
    roaster: 'Nomad',
    origins: [Origin(countryCode: 'KE')],
    catalogId: catalogId,
  ),
);

/// A picture of [w] by [h], red but for [band], which is [color].
Future<Uint8List> _picture(int w, int h, Rect band, Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..color = const Color(0xFFFF0000),
    )
    ..drawRect(
      band,
      Paint()
        ..color = color
        ..blendMode = BlendMode.src,
    );
  final picture = recorder.endRecording();
  final image = await picture.toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  group('libraryCatalogBags', () {
    test('an unopened bag at home, or only in the library', () async {
      final repo = await openTestRepo(separate: true);
      final day = DateTime(2026, 5, 1);
      final later = DateTime(2026, 6, 1);
      Future<void> coffee(String id, List<Purchase Function(int)> bags) async {
        final coffee = await _own(repo, id, name: id);
        for (final bag in bags) {
          await repo.savePurchase(bag(coffee));
        }
      }

      await coffee('none', []);
      await coffee('unopened', [(c) => Purchase(coffeeId: c, date: day)]);
      await coffee('open', [(c) => Purchase(coffeeId: c, date: day, openedDate: later)]);
      await coffee('finished', [
        (c) => Purchase(coffeeId: c, date: day, openedDate: day, finishedDate: later),
      ]);
      await coffee('open and unopened', [
        (c) => Purchase(coffeeId: c, date: day, openedDate: later),
        (c) => Purchase(coffeeId: c, date: later),
      ]);
      // Bought before one that is already finished: it is not at home any more.
      await coffee('forgotten', [
        (c) => Purchase(coffeeId: c, date: day),
        (c) => Purchase(coffeeId: c, date: later, openedDate: later, finishedDate: later),
      ]);
      await repo.saveCoffee(Coffee(name: 'Not linked', roaster: 'Nomad'));

      expect(await repo.libraryCatalogBags(), {
        'none': false,
        'unopened': true,
        'open': false,
        'finished': false,
        'open and unopened': true,
        'forgotten': false,
      });
    });
  });

  group('what is in the library', () {
    late Purchase bag;
    Future<DiscoverHarness> pump(WidgetTester tester) => pumpDiscover(
      tester,
      _coffees,
      size: const Size(1200, 2600),
      seed: (r) async {
        bag = Purchase(coffeeId: await _own(r, 'a'));
        await r.savePurchase(bag);
        await _own(r, 'b');
      },
    );

    void expectCards(String prefix) {
      expect(_in('$prefix-a', _unopened), findsOneWidget);
      expect(_in('$prefix-a', _library), findsNothing);
      expect(_in('$prefix-b', _library), findsOneWidget);
      expect(_in('$prefix-c', _unopened), findsNothing);
      expect(_in('$prefix-c', _library), findsNothing);
    }

    testWidgets('each card of New says it, and it changes when the bag is opened', (tester) async {
      final h = await pump(tester);
      expectCards('bag');
      bag.openedDate = DateTime.now();
      await tester.runAsync(() => h.repo.savePurchase(bag));
      await settle(tester);
      expect(find.text(_unopened), findsNothing);
      expect(_in('bag-a', _library), findsOneWidget);
    });

    testWidgets('the results too', (tester) async {
      final h = await pump(tester);
      await tapAndSettle(tester, _key('origin-KE'));
      expectCards('result');
      bag.openedDate = DateTime.now();
      await tester.runAsync(() => h.repo.savePurchase(bag));
      await settle(tester);
      expect(find.text(_unopened), findsNothing);
      expect(_in('result-a', _library), findsOneWidget);
    });

    testWidgets('For you never has a coffee of the library', (tester) async {
      await pump(tester);
      expect(find.text('For you'), findsOneWidget);
      final cards = tester.widgetList<ForYouCard>(find.byType(ForYouCard));
      expect([for (final c in cards) c.entry.id], unorderedEquals(['c', 'd', 'e']));
    });

    testWidgets('a card is one button that says it all', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester);
      expect(find.bySemanticsLabel('Kiamabara\nNomad\n$_unopened'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Kiamabara\nNomad\n$_unopened')),
        containsSemantics(isButton: true, hasTapAction: true),
      );
      semantics.dispose();
    });
  });

  testWidgets('a country says the number of coffees that touching it shows', (tester) async {
    await pumpDiscover(tester, [
      filterCoffee('k1', 'Kenya 1'),
      filterCoffee('k2', 'Kenya 2'),
      filterCoffee('k3', 'Kenya 3', verified: false),
      filterCoffee('b1', 'Brazil 1', country: 'BR', verified: false),
      filterCoffee('b2', 'Brazil 2', country: 'BR', verified: false),
      filterCoffee('e1', 'Ethiopia 1', country: 'ET'),
    ], size: _tall);
    for (final (code, count) in [('KE', '2 coffees'), ('BR', '2 coffees'), ('ET', '1 coffee')]) {
      expect(_in('origin-$code', count), findsOneWidget, reason: code);
      await tapOrigin(tester, code, first: 'KE');
      expect(find.text(count), findsOneWidget, reason: code);
      await tester.binding.handlePopRoute();
      await settle(tester);
    }
  });

  group('sizes', () {
    testWidgets('cards, margins and gaps', (tester) async {
      await pumpDiscover(
        tester,
        _coffees,
        size: _tall,
        recent: ['a', 'b'],
        seed: (r) => _own(r, 'zz'),
      );

      void row(Finder first, Finder second, double width) {
        expect(tester.getRect(first).left, 16);
        expect(tester.getRect(first).width, width);
        expect(tester.getRect(second).left - tester.getRect(first).right, 12);
      }

      Finder card(Type type, int i) => find.byType(type).at(i);
      row(card(ForYouCard, 0), card(ForYouCard, 1), 148);
      expect(tester.getSize(card(ForYouCard, 0)), const Size(148, 200));

      final recent = [
        for (final e in find.byType(DiscoverCard).evaluate())
          if ((e.widget as DiscoverCard).width == 128) find.byWidget(e.widget),
      ];
      final newest = [
        for (final e in find.byType(DiscoverCard).evaluate())
          if ((e.widget as DiscoverCard).width == 148) find.byWidget(e.widget),
      ];
      row(recent[0], recent[1], 128);
      row(newest[0], newest[1], 148);
      Size photo(Finder card) =>
          tester.getSize(find.descendant(of: card, matching: find.byType(DiscoverPhoto)));
      expect(photo(recent[0]).width, 128);
      expect(photo(recent[0]).height, closeTo(151.04, .001));
      expect(photo(newest[0]).width, 148);
      expect(photo(newest[0]).height, closeTo(174.64, .001));

      row(card(RoasterCard, 0), card(RoasterCard, 1), 128);
      row(card(OriginCard, 0), card(OriginCard, 1), 132);
      expect(tester.getSize(card(OriginCard, 0)), const Size(132, 168));
      row(card(MethodCard, 0), card(MethodCard, 1), 124);
      expect(tester.getSize(card(MethodCard, 0)), const Size(124, 148));
    });

    testWidgets('a row makes room for the status only when a card has one', (tester) async {
      final h = await pumpDiscover(tester, _coffees, size: _tall);
      double height() => tester.getSize(find.byType(DiscoverCard).first).height;
      double row() => tester
          .getSize(
            find
                .ancestor(of: find.byType(DiscoverCard).first, matching: find.byType(ListView))
                .first,
          )
          .height;
      expect(row(), closeTo(148 * 1.18 + 48, .001));
      expect(height(), row());
      await tester.runAsync(() => _own(h.repo, 'a'));
      await settle(tester);
      expect(row(), closeTo(148 * 1.18 + 69, .001));
    });

    testWidgets('titles: 32 above and 12 below; See all is 48 high and on their centre', (
      tester,
    ) async {
      await pumpDiscover(tester, _coffees, size: _tall);
      final title = tester.getRect(find.text('Origins'));
      expect(title.left, 16);
      final roasters = tester.getRect(
        find.ancestor(of: find.byType(RoasterCard).first, matching: find.byType(ListView)).first,
      );
      expect(title.top - roasters.bottom, closeTo(32, .5));
      expect(tester.getRect(find.byType(OriginCard).first).top - title.bottom, closeTo(12, .5));
      final method = tester.getRect(find.text('Brew method'));
      expect(method.top - tester.getRect(find.byType(OriginCard).first).bottom, closeTo(32, .5));
      expect(tester.getRect(find.byType(MethodCard).first).top - method.bottom, closeTo(12, .5));

      final text = tester.getRect(find.text('See all').last);
      final button = tester.getRect(find.widgetWithText(TextButton, 'See all').last);
      expect(button.height, 48);
      expect(text.center.dy, closeTo(title.center.dy, .5));
      expect(text.right, 344);
    });
  });

  group('the colour of For you', () {
    const path = '/img/x/front.webp';
    Color toned(double r, double g, double b) =>
        Color.from(alpha: 1, red: r * photoTone.r, green: g * photoTone.g, blue: b * photoTone.b);

    /// What is read from a photo with these [bytes]; with none there is no photo.
    Future<Color?> read(WidgetTester tester, Future<List<int>> Function()? bytes) async {
      final color = await tester.runAsync(() async {
        final folder = Directory.systemTemp.createTempSync('remembrew_colour_');
        addTearDown(() => folder.deleteSync(recursive: true));
        if (bytes != null) {
          File(p.join(folder.path, CatalogPhotos.fileName(path))).writeAsBytesSync(await bytes());
        }
        final container = ProviderContainer(
          overrides: [
            catalogPhotosProvider.overrideWithValue(
              CatalogPhotos(content: FakeContent().client, directory: folder),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(photoColorProvider(path), (_, _) {});
        return (await container.read(photoColorProvider(path).future),);
      });
      return color!.$1;
    }

    void expectColor(Color? color, Color expected) {
      expect(color, isNotNull);
      expect(color!.a, 1);
      expect(color.r, closeTo(expected.r, .02));
      expect(color.g, closeTo(expected.g, .02));
      expect(color.b, closeTo(expected.b, .02));
    }

    testWidgets('an upright photo: near the foot of its middle square', (tester) async {
      // 80 x 120 is read as 40 x 60, on line 48.
      final color = await read(
        tester,
        () => _picture(80, 120, const Rect.fromLTRB(4, 92, 76, 102), const Color(0xFF0000FF)),
      );
      expectColor(color, toned(0, 0, 1));
    });

    testWidgets('a wide photo: the same, without its sides', (tester) async {
      // 120 x 60 is read as 40 x 20, on line 19 and from 12 to 28.
      final color = await read(
        tester,
        () => _picture(120, 60, const Rect.fromLTRB(30, 50, 90, 60), const Color(0xFF00FF00)),
      );
      expectColor(color, toned(0, 1, 0));
    });

    testWidgets('none when it is see-through there, broken or missing', (tester) async {
      final clear = await read(
        tester,
        () => _picture(80, 120, const Rect.fromLTRB(20, 92, 60, 102), const Color(0x00000000)),
      );
      expect(clear, isNull);
      expect(await read(tester, () async => [1, 2, 3]), isNull);
      expect(await read(tester, null), isNull);
    });

    testWidgets('the card takes it, with letters that read on it', (tester) async {
      final folder = Directory.systemTemp.createTempSync('remembrew_colour_');
      addTearDown(() => folder.deleteSync(recursive: true));
      await tester.runAsync(() async {
        for (final (id, color) in [
          ('c', const Color(0xFF101010)),
          ('d', const Color(0xFFFFFFFF)),
        ]) {
          final bytes = await _picture(80, 80, const Rect.fromLTRB(0, 0, 80, 80), color);
          File(p.join(folder.path, '$id-front.webp')).writeAsBytesSync(bytes);
        }
      });
      await pumpDiscover(
        tester,
        _coffees,
        size: const Size(1200, 2600),
        photos: CatalogPhotos(content: FakeContent().client, directory: folder),
        seed: (r) => _own(r, 'a'),
      );
      Finder card(String id) => find.byWidgetPredicate((w) => w is ForYouCard && w.entry.id == id);
      Color of(String id) => tester
          .widget<Material>(find.descendant(of: card(id), matching: find.byType(Material)).first)
          .color!;
      Color ink(String id) => tester
          .widget<Text>(find.descendant(of: card(id), matching: find.byType(Text)).first)
          .style!
          .color!;
      expectColor(of('c'), toned(16 / 255, 16 / 255, 16 / 255));
      expect(ink('c'), Colors.white);
      expectColor(of('d'), photoTone);
      expect(ink('d'), const Color(0xFF1F1511));
      // This one has no photo to read.
      final scheme = Theme.of(tester.element(card('b'))).colorScheme;
      expect(of('b'), scheme.surfaceContainer);
    });
  });

  group('drawings', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('the seven brewers load', () async {
      expect(methodDrawings.keys, unorderedEquals(discoverMethods));
      for (final (name, _) in methodDrawings.values) {
        final loader = SvgAssetLoader('assets/discover/brew/$name.svg');
        final picture = await vg.loadPicture(loader, null);
        expect(picture.size, const Size(96, 96), reason: name);
        picture.picture.dispose();
      }
    });

    test('every country has its outline, and it loads', () async {
      rootBundle.clear();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final shapes = await container.read(countryShapesProvider.future);
      expect(shapes.keys, unorderedEquals([for (final c in coffeeCountries) c.code]));
      expect(shapes, hasLength(46));
      for (final MapEntry(key: code, value: shape) in shapes.entries) {
        final svg =
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${shape.width} ${shape.height}">'
            '<path d="${shape.path}"/></svg>';
        final picture = await vg.loadPicture(SvgStringLoader(svg), null);
        expect(picture.size.isEmpty, isFalse, reason: code);
        picture.picture.dispose();
      }
    });

    testWidgets('the cards show them, on dark too', (tester) async {
      await pumpDiscover(tester, _coffees, size: _tall, brightness: Brightness.dark);
      for (final type in [OriginCard, MethodCard]) {
        expect(
          find.descendant(of: find.byType(type).first, matching: find.byType(SvgPicture)),
          findsOneWidget,
        );
      }
      final color = tester
          .widget<Material>(
            find
                .descendant(of: find.byType(MethodCard).first, matching: find.byType(Material))
                .first,
          )
          .color;
      expect(color, const Color(0xFF33271F));
    });
  });

  group('nothing overflows', () {
    /// Goes down the whole page and along each of its rows.
    Future<void> everywhere(WidgetTester tester) async {
      final page = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      final seen = <String>{};
      for (var y = 0.0; ; y += 300) {
        page.jumpTo(y.clamp(0, page.maxScrollExtent));
        await tester.pump();
        for (final title in tester.widgetList<DiscoverTitle>(find.byType(DiscoverTitle))) {
          seen.add(title.title);
        }
        for (final e in find.byType(Scrollable).evaluate().toList()) {
          if (!e.mounted) continue;
          final row = ((e as StatefulElement).state as ScrollableState).position;
          if (row.axis != Axis.horizontal) continue;
          for (var x = 0.0; x < row.maxScrollExtent; x += 200) {
            row.jumpTo(x);
            await tester.pump();
          }
          row.jumpTo(row.maxScrollExtent);
          await tester.pump();
        }
        expect(tester.takeException(), isNull, reason: 'at $y');
        if (y >= page.maxScrollExtent) break;
      }
      expect(seen, {
        'For you',
        'Recently viewed',
        'Popular',
        'New',
        'Roasters',
        'Origins',
        'Brew method',
      });
    }

    for (final (name, size, scale) in [
      ('at 320 wide', const Size(320, 640), 1.0),
      ('with the text at 200 %', const Size(360, 780), 2.0),
      ('at 320 wide with the text at 200 %', const Size(320, 640), 2.0),
    ]) {
      testWidgets(name, (tester) async {
        await pumpDiscover(
          tester,
          [
            ..._coffees,
            filterCoffee('f', 'A coffee with a very long name', country: 'DO'),
            filterCoffee('g', 'Not checked', country: 'DO', verified: false),
          ],
          size: size,
          textScale: scale,
          recent: ['a', 'b'],
          popular: ['a', 'c', 'd'],
          seed: (r) async {
            await r.savePurchase(Purchase(coffeeId: await _own(r, 'a')));
          },
        );
        await everywhere(tester);
        tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
        await tester.pump();
        await tapOrigin(tester, 'DO', first: 'KE');
        await tapAndSettle(tester, find.text('Include unverified · 1'));
        expect(find.text('Unverified'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
