import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show MatrixUtils, RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/domain/countries.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/domain/stats.dart';
import 'package:remembrew/domain/wrapped.dart';
import 'package:remembrew/features/wrapped/wrapped_branch.dart';
import 'package:remembrew/features/wrapped/wrapped_card.dart';
import 'package:remembrew/features/wrapped/wrapped_globe.dart';
import 'package:remembrew/features/wrapped/wrapped_label.dart';
import 'package:remembrew/features/wrapped/wrapped_paint.dart';
import 'package:remembrew/features/wrapped/wrapped_photos.dart';
import 'package:remembrew/features/wrapped/wrapped_player.dart';
import 'package:remembrew/features/wrapped/wrapped_screen.dart';
import 'package:remembrew/features/wrapped/wrapped_slides.dart';
import 'package:remembrew/features/wrapped/wrapped_text.dart';
import 'package:remembrew/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'wrapped_people.dart';

final _world = WrappedWorld.parse(File(WrappedWorld.asset).readAsStringSync());
final _december = DateTime(2026, 12, 22);

WrappedData _yearOf(StatsData data) => computeWrapped(data, today: _december)!;

/// Only the player, on a screen of [size] with one pixel for each unit.
class _Show {
  _Show(this.tester);
  final WidgetTester tester;
  final photos = WrappedPhotos(const {});
  int closed = 0, shared = 0;

  static Future<_Show> start(
    WidgetTester tester,
    WrappedData data, {
    Size size = const Size(390, 844),
    FakeViewPadding padding = FakeViewPadding.zero,
    bool quiet = false,
    bool ready = true,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1
      ..viewPadding = padding;
    addTearDown(tester.view.reset);
    final show = _Show(tester);
    await show.pump(data, quiet: quiet, ready: ready);
    return show;
  }

  Future<void> pump(WrappedData data, {bool quiet = false, bool ready = true}) => tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: quiet),
          child: Scaffold(
            body: WrappedPlayer(
              data: data,
              photos: ready ? photos : null,
              world: _world,
              onClose: () => closed++,
              onShare: (_) => shared++,
            ),
          ),
        ),
      ),
    ),
  );

  WrappedPlayerState get player => tester.state(find.byType(WrappedPlayer));
  WrappedSlide get slide => player.slide;

  /// Lets [seconds] pass, in steps the clock takes whole.
  Future<void> play(double seconds) async {
    for (var i = 0; i < (seconds / .05).round(); i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> tapAt(double x, double y) async {
    await tester.tapAt(Offset(x, y));
    await tester.pump();
  }

  Future<void> next() => tapAt(300, 200);

  /// Puts [slide] on show, [at] some second; without animations, finished.
  Future<void> open(WrappedData data, WrappedSlide slide, {double? at}) async {
    player.show(data.slides.indexOf(slide));
    if (at != null) player.seek(at);
    await tester.pump();
  }
}

/// Where the letters of a line are: it can be in a wider box.
Rect _lettersOf(Element line) {
  late Element letters;
  void visit(Element e) =>
      e.renderObject is RenderParagraph ? letters = e : e.visitChildElements(visit);
  line.visitChildElements(visit);
  final at = _boxOf(letters);
  // The space between letters goes half before the first one here, and all
  // after the last one there.
  return Rect.fromLTWH(_boxOf(line).left, at.top, at.width, at.height);
}

/// Where a box ends up on the screen, turned or not.
Rect _boxOf(Element element) {
  final box = element.renderObject! as RenderBox;
  return MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
}

Rect _rect(Object? json) {
  final [x, y, w, h] = [for (final n in json! as List) (n as num).toDouble()];
  return Rect.fromLTWH(x, y, w, h);
}

typedef _Written = ({String text, Rect rect, Map<String, dynamic> style});

/// The texts of a screen of the prototype. There a number and its unit are
/// two: here, one.
List<_Written> _written(Map<String, dynamic> screen) {
  final out = <_Written>[];
  for (final t in (screen['texts'] as List).cast<Map<String, dynamic>>()) {
    final text = t['text'] as String, rect = _rect(t['rect']);
    if (text.startsWith(' ')) {
      final before = out.removeLast();
      out.add((
        text: before.text + text,
        rect: before.rect.expandToInclude(rect),
        style: before.style,
      ));
    } else {
      out.add((text: text, rect: rect, style: t));
    }
  }
  return out;
}

double _axis(TextStyle style, String axis) =>
    style.fontVariations!.singleWhere((v) => v.axis == axis).value;

void main() {
  setUpAll(loadMona);

  test('the lines of a big text are those of the prototype', () {
    final cases = (wrappedFixture('linies.json')! as List).cast<Map<String, dynamic>>();
    for (final c in cases) {
      final [text, width, max, room] = c['args'] as List;
      final fitted = fitLines(
        text as String,
        (width as num).toDouble(),
        (max as num).toDouble(),
        (room as num).toDouble(),
      );
      final lines = (c['lines'] as List).cast<Map<String, dynamic>>();
      expect([for (final l in fitted.lines) l.text], [for (final l in lines) l['text']]);
      for (final (i, l) in lines.indexed) {
        expect(fitted.lines[i].wdth, l['wdth'], reason: text);
        expect(fitted.lines[i].size, closeTo(l['size'] as num, .5), reason: text);
      }
      expect(fitted.height, closeTo(c['h'] as num, .9), reason: text);
    }
  });

  // But for the tastes on two lines: the waves covered their small line there,
  // so those are as the app has them.
  group('everything is where the prototype has it', () {
    final measures = wrappedFixture('mides.json')! as Map<String, dynamic>;
    for (final (name, who, size, padding) in [
      ('full', 'full', const Size(390, 844), FakeViewPadding.zero),
      ('june', 'june', const Size(390, 844), FakeViewPadding.zero),
      ('few', 'few', const Size(390, 844), FakeViewPadding.zero),
      ('petit', 'full', const Size(390, 667), FakeViewPadding.zero),
      ('barres', 'full', const Size(390, 866), const FakeViewPadding(top: 40, bottom: 48)),
    ]) {
      testWidgets(name, (tester) async {
        final data = _yearOf(person(who));
        final show = await _Show.start(tester, data, size: size, padding: padding, quiet: true);
        final screens = measures[name] as Map<String, dynamic>;
        expect([for (final s in data.slides) s.name], screens.keys);
        for (final slide in data.slides) {
          await show.open(data, slide);
          _compare(tester, '$name ${slide.name}', screens[slide.name] as Map<String, dynamic>);
        }
      });
    }
  });

  testWidgets('the small tastes keep clear of the next wave', (tester) async {
    // How far up the waves go, as in paintWaves.
    const wave = 9 * 1.4;
    final data = _yearOf(person('full'));
    for (final height in [667.0, 740.0, 780.0, 844.0, 932.0]) {
      final show = await _Show.start(tester, data, size: Size(390, height), quiet: true);
      await show.open(data, WrappedSlide.taste);
      final bands = tasteBands(data.families, height);
      for (final (i, f) in data.families.indexed) {
        for (final e in find.byType(Line).evaluate()) {
          final line = e.widget as Line;
          if (line.style.fontSize != 16 || !line.text.startsWith('${f.words.elementAtOrNull(1)}')) {
            continue;
          }
          expect(
            _boxOf(e).bottom,
            lessThanOrEqualTo(bands[i].y + bands[i].height - wave),
            reason: '${line.text} at $height',
          );
        }
      }
    }
  });

  group('the player', () {
    late WrappedData data;
    setUp(() => data = _yearOf(person('full')));

    testWidgets('goes from one screen to the next alone, and stays on the last', (tester) async {
      final show = await _Show.start(tester, data);
      expect(show.slide, WrappedSlide.open);
      await show.play(4.9);
      expect(show.slide, WrappedSlide.open);
      await show.play(.2);
      expect(show.slide, WrappedSlide.coffees);
      // The bag tears open; the clock of the next one waits a little.
      expect(show.player.changing, isTrue);
      expect(show.player.seconds, 0);
      await show.play(1);
      expect(show.player.changing, isFalse);
      expect(show.player.seconds, closeTo(.7, .15));

      for (final slide in data.slides.skip(2)) {
        for (var i = 0; i < 400 && show.slide != slide; i++) {
          await show.play(.05);
        }
        expect(show.slide, slide);
        expect(show.player.changing, isTrue);
      }
      await show.play(30);
      expect(show.slide, WrappedSlide.bag);
    });

    testWidgets('waits, stopped, until the photos are there', (tester) async {
      final show = await _Show.start(tester, data, ready: false);
      await show.play(8);
      await show.next();
      expect(show.slide, WrappedSlide.open);
      expect(show.player.seconds, 0);
      await show.pump(data);
      await show.play(1);
      expect(show.player.seconds, closeTo(1, .06));
    });

    testWidgets('a tap goes on, or back on the left; not past the ends', (tester) async {
      final show = await _Show.start(tester, data);
      await show.play(2);
      await show.tapAt(50, 400);
      // Back on the first one: from its start.
      expect(show.slide, WrappedSlide.open);
      expect(show.player.seconds, 0);

      await show.next();
      expect(show.slide, WrappedSlide.coffees);
      // In the middle of the change: it ends at once and goes on.
      expect(show.player.changing, isTrue);
      await show.play(.2);
      await show.next();
      expect(show.slide, WrappedSlide.kilos);
      await show.play(1);
      // Going back there is no change to see.
      await show.tapAt(109, 200);
      expect(show.slide, WrappedSlide.coffees);
      expect(show.player.changing, isFalse);
      expect(show.player.seconds, 0);

      show.player.show(data.slides.length - 1);
      await show.play(2);
      await show.next();
      expect(show.slide, WrappedSlide.bag);
      expect(show.player.seconds, greaterThan(1.9));
      await tester.tap(find.bySemanticsLabel('Replay'), warnIfMissed: false);
      await tester.pump();
      expect(show.slide, WrappedSlide.open);
    });

    testWidgets('a finger held stops everything, also a change', (tester) async {
      final show = await _Show.start(tester, data);
      await show.play(1);
      final before = show.player.seconds;
      var finger = await tester.startGesture(const Offset(300, 200));
      await show.play(10);
      expect(show.player.seconds, before);
      await finger.up(timeStamp: const Duration(seconds: 10));
      await show.play(.5);
      expect(show.slide, WrappedSlide.open);
      expect(show.player.seconds, closeTo(before + .5, .06));

      await show.next();
      await show.play(.1);
      finger = await tester.startGesture(const Offset(300, 200));
      await show.play(5);
      expect(show.player.changing, isTrue);
      await finger.up(timeStamp: const Duration(seconds: 5));
      await show.play(1);
      expect(show.player.changing, isFalse);

      // A finger that moves is not a tap, and a second one is nobody.
      finger = await tester.startGesture(const Offset(300, 200));
      final other = await tester.startGesture(const Offset(200, 200), pointer: 9);
      await other.up();
      await finger.moveBy(const Offset(0, 30));
      await finger.up();
      await tester.pump();
      expect(show.slide, WrappedSlide.coffees);
      finger = await tester.startGesture(const Offset(300, 200));
      await finger.cancel();
      final at = show.player.seconds;
      await show.play(.5);
      expect(show.player.seconds, greaterThan(at));
    });

    testWidgets('stops while the app is away and goes on from there', (tester) async {
      final show = await _Show.start(tester, data);
      await show.play(1);
      final before = show.player.seconds;
      for (final state in const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump(const Duration(minutes: 5));
      for (final state in const [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      await show.play(.5);
      expect(show.player.seconds, closeTo(before + .5, .11));
    });

    testWidgets('without animations every screen comes finished and waits', (tester) async {
      final show = await _Show.start(tester, data, quiet: true);
      expect(show.player.seconds, 4.9);
      await show.play(20);
      expect(show.slide, WrappedSlide.open);
      await show.next();
      expect(show.slide, WrappedSlide.coffees);
      expect(show.player.changing, isFalse);
      expect(show.player.seconds, 6.4);
      expect(find.text('27'), findsOneWidget);
      show.player.show(data.slides.length - 1);
      await tester.pump();
      expect(show.player.seconds, 9);
      // They come back on.
      await show.pump(data);
      await show.play(.5);
      expect(show.player.seconds, greaterThan(9));
    });

    testWidgets('says each screen in one phrase, and names its buttons', (tester) async {
      final handle = tester.ensureSemantics();
      final show = await _Show.start(tester, data, quiet: true);
      for (final (slide, phrase) in const [
        (WrappedSlide.open, 'Your 2026 in coffee'),
        (WrappedSlide.coffees, '27 different coffees, from 37 bags'),
        (WrappedSlide.kilos, "You bought 9.3 kg of coffee. That's about 69,500 beans."),
        (WrappedSlide.world, '14 countries in your cup. Brazil the most'),
        (WrappedSlide.height, 'Your highest coffee grew at 2,300 m: Basha Bekele, Ethiopia'),
        (
          WrappedSlide.year,
          'September was your ripest month: 5 bags. A bag lasts you about 10 days.',
        ),
        (WrappedSlide.taste, 'Your year tasted of Orange, Milk chocolate, Caramel, Jasmine'),
        (WrappedSlide.roaster, 'You kept going back to Hola Coffee. 14 bags from them'),
        (WrappedSlide.best, 'Your coffee of the year: Chocomonkey'),
      ]) {
        await show.open(data, slide);
        expect(find.bySemanticsLabel(phrase), findsOneWidget);
      }
      await show.open(data, WrappedSlide.bag);
      expect(
        find.bySemanticsLabel(
          RegExp(r'^2026, Top coffees, Chocomonkey, .*Top taste, Milk chocolate, 27 coffees, .*Remembrew$'),
        ),
        findsOneWidget,
      );
      for (final name in ['Close', 'Share', 'Replay']) {
        expect(find.bySemanticsLabel(name), findsOneWidget);
      }
      await tester.tap(find.bySemanticsLabel('Close'));
      await tester.tap(find.bySemanticsLabel('Share'));
      expect((show.closed, show.shared), (1, 1));
      handle.dispose();
    });

    testWidgets('turning the phone keeps the screen and its second', (tester) async {
      final show = await _Show.start(tester, data);
      await show.open(data, WrappedSlide.world, at: 3);
      tester.view.physicalSize = const Size(844, 390);
      await tester.pump();
      expect(show.slide, WrappedSlide.world);
      expect(show.player.seconds, 3);
    });
  });

  group('the beans', () {
    test('all fall inside and come to rest', () {
      final pile = Beans(390, 844, 150)..advanceTo(7);
      expect(pile.beans, hasLength(150));
      for (final b in pile.beans) {
        expect(b.x, inInclusiveRange(0, 390));
        expect(b.y, inInclusiveRange(0, 844));
        expect(math.sqrt(b.vx * b.vx + b.vy * b.vy), lessThan(30));
      }
    });

    testWidgets('get out of the way of a finger, that does not stop the screen', (tester) async {
      final data = _yearOf(person('full'));
      final show = await _Show.start(tester, data);
      await show.open(data, WrappedSlide.kilos, at: 6);
      final beans = show.player.beans!;
      const at = Offset(195, 600);
      int near() => beans.beans.where((b) => (Offset(b.x, b.y) - at).distance < 50).length;
      final before = near();
      expect(before, greaterThan(6));
      final finger = await tester.startGesture(at);
      await show.play(.3);
      expect(near(), lessThan(before));
      expect(show.player.seconds, closeTo(6.3, .06));
      await finger.moveBy(const Offset(40, 0));
      expect(beans.touch, const Offset(235, 600));
      await finger.up();
      expect(beans.touch, isNull);
      expect(show.slide, WrappedSlide.kilos);
    });

    testWidgets('are 45 at least, and no more than fit', (tester) async {
      Future<int> count(int grams) async {
        final data = _yearOf(
          StatsData(
            coffees: [for (var i = 1; i <= 3; i++) Coffee(id: i, name: 'C$i')],
            purchases: [
              for (var i = 1; i <= 3; i++)
                Purchase(id: i, coffeeId: i, date: DateTime(2026, 3), weightG: grams),
            ],
          ),
        );
        final show = await _Show.start(tester, data, quiet: true);
        await show.open(data, WrappedSlide.kilos);
        return show.player.beans!.count;
      }

      expect(await count(400), 45);
      expect(await count(100000), ((844 - 340) * .3).round());
    });
  });

  testWidgets('a month with 30 bags has 12 cherries, and any other one at least', (tester) async {
    expect(cherriesOf([1, 0, 30, 15, 0, 0, 0, 0, 0, 0, 0, 2]), [1, 0, 12, 6, 0, 0, 0, 0, 0, 0, 0, 1]);
    expect(cherriesOf([1, 12, 3]), [1, 12, 3]);

    final data = _yearOf(
      StatsData(
        coffees: [for (var i = 1; i <= 3; i++) Coffee(id: i, name: 'C$i')],
        purchases: [
          for (var i = 0; i < 31; i++)
            Purchase(id: i + 1, coffeeId: i % 3 + 1, date: DateTime(2026, i == 0 ? 1 : 3, 5)),
        ],
      ),
    );
    final show = await _Show.start(tester, data, quiet: true);
    await show.open(data, WrappedSlide.year);
    expect(find.text('ripest month: 30 bags'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('nothing overflows', () {
    const long = 'Gesha Village Estate Chaka Illubabor Forest Reserve Extraordinariamente Largo';
    final sizes = {
      'a phone': const Size(390, 844),
      'the smallest one': const Size(320, 640),
      'a tablet': const Size(800, 1280),
      'a phone on its side': const Size(844, 390),
    };
    StatsData names(String name) => StatsData(
      coffees: [
        for (var i = 1; i <= 6; i++)
          Coffee(
            id: i,
            name: '$name $i',
            roaster: i < 5 ? '$name Roasters' : 'Otro tostador $name',
            flavorTags: ['$name $i', 'Honey'],
            // The longest name of a country.
            origins: [Origin(countryCode: i.isEven ? 'CD' : 'PG', altitudeMin: 1000 + i * 200)],
          ),
      ],
      purchases: [
        for (var i = 0; i < 12; i++)
          Purchase(
            id: i + 1,
            coffeeId: i % 6 + 1,
            date: DateTime(2026, i + 1),
            weightG: 1000,
            openedDate: DateTime(2026, 1, 1),
            finishedDate: DateTime(2026, 5, 1),
          ),
      ],
    );
    final many = StatsData(
      coffees: [
        for (var i = 1; i <= 100; i++)
          Coffee(
            id: i,
            name: 'Coffee $i',
            roaster: 'Roaster ${i % 40}',
            flavorTags: ['Honey', 'Jasmine', 'Orange'],
            origins: [
              Origin(
                countryCode: coffeeCountries[i % coffeeCountries.length].code,
                altitudeMin: 900 + i * 14,
              ),
            ],
          ),
      ],
      purchases: [
        for (var i = 0; i < 400; i++)
          Purchase(
            id: i + 1,
            coffeeId: i % 100 + 1,
            date: DateTime(2026, 1, 1 + i % 340),
            weightG: 1000,
          ),
      ],
    );
    for (final MapEntry(key: where, value: size) in sizes.entries) {
      for (final (what, library) in [
        ('long names', names(long)),
        ('one endless word', names('Donaudampfschifffahrtsgesellschaft')),
        ('100 coffees', many),
        ('three coffees', person('few')),
      ]) {
        testWidgets('$what on $where', (tester) async {
          final data = _yearOf(library);
          final show = await _Show.start(tester, data, size: size, quiet: true);
          for (final slide in data.slides) {
            await show.open(data, slide);
            expect(tester.takeException(), isNull, reason: slide.name);
            // Every line stays on the canvas.
            for (final line in find.byType(Line).evaluate()) {
              final box = _lettersOf(line);
              expect(box.left, greaterThanOrEqualTo(-1), reason: '${slide.name}: ${line.widget}');
              expect(box.right, lessThanOrEqualTo(size.width + 1), reason: slide.name);
            }
          }
        });
      }
    }
  });

  test('the globe has every coffee country', () {
    expect(coffeeCountries, hasLength(46));
    expect(
      [for (final c in _world.countries) c.code],
      containsAll([for (final c in coffeeCountries) c.code]),
    );
  });

  test('the wall of photos is always full, and keeps neighbours apart', () {
    List<int> wall(int n) =>
        [for (final c in wallCoffees([for (var i = 0; i < n; i++) Coffee(id: i, name: '')])) c.id!];
    expect(wall(3), [for (var i = 0; i < 24; i++) (i + i ~/ 3) % 3]);
    expect(wall(27), hasLength(24));
    expect(wall(27).toSet(), hasLength(24));
    expect(wall(27).take(3), [0, 7, 14]);
  });

  testWidgets('a photo gives its main colour; a missing or broken one, brown', (tester) async {
    final folder = Directory.systemTemp.createTempSync('remembrew_wrapped_');
    addTearDown(() => folder.deleteSync(recursive: true));
    await tester.runAsync(() async {
      Future<String> photo(Color color) async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder)
          ..drawColor(Colors.white, BlendMode.src)
          ..drawRect(const Rect.fromLTWH(10, 10, 80, 100), Paint()..color = color);
        final image = await recorder.endRecording().toImage(100, 120);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('${folder.path}/${color.toARGB32()}.png')
          ..writeAsBytesSync(png!.buffer.asUint8List());
        return file.path;
      }

      final broken = File('${folder.path}/broken.png')..writeAsStringSync('nothing');
      final data = _yearOf(
        StatsData(
          coffees: [
            Coffee(id: 1, name: 'A', photoPath: await photo(const Color(0xFFE05010))),
            Coffee(id: 2, name: 'B', photoPath: broken.path),
            Coffee(id: 3, name: 'C'),
          ],
          purchases: [
            for (var i = 1; i <= 3; i++) Purchase(id: i, coffeeId: i, date: DateTime(2026, 3)),
          ],
        ),
      );
      final photos = await loadWrappedPhotos(data, null);
      addTearDown(photos.dispose);
      expect(photos.of(data.coffees[0]).image, isNotNull);
      expect(photos.of(data.coffees[0]).tint, const Color(0xFFE05010));
      for (final c in data.coffees.skip(1)) {
        expect(photos.of(c), WrappedPhotos.none);
      }
      // No time for any: it goes on without them.
      final late = await loadWrappedPhotos(data, null, limit: Duration.zero);
      expect(late.of(data.coffees[0]).image, isNull);
    });
  });

  group('in the app', () {
    testWidgets('You has the way in from 1 December to 31 January', (tester) async {
      var today = DateTime(2026, 11, 30, 23);
      await _app(tester, () => today);
      expect(find.byType(WrappedCard), findsNothing);
      for (final (day, out) in [
        (DateTime(2026, 12, 1), true),
        (DateTime(2027, 1, 31, 23), true),
        (DateTime(2027, 2, 1), false),
      ]) {
        today = day;
        // Back to the app on another day.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await _settle(tester);
        expect(find.byType(WrappedCard), out ? findsOneWidget : findsNothing, reason: '$day');
      }
    });

    testWidgets('the card opens it, and the X and back leave it', (tester) async {
      final asked = <Object?>[];
      _onChannel(tester, 'remembrew/screen', (call) async => asked.add(call.arguments));
      await _app(tester, () => _december);
      for (final leave in [
        () => tester.tap(find.byTooltip('Close')),
        () => tester.binding.handlePopRoute(),
      ]) {
        await tester.tap(find.byType(WrappedCard));
        await _settle(tester);
        expect(find.byType(WrappedPlayer), findsOneWidget);
        expect(asked, [true]);
        await leave();
        await _settle(tester);
        await _settle(tester);
        expect(find.byType(WrappedScreen), findsNothing);
        expect(appRouter.state.matchedLocation, '/you');
        // The phone may turn its screen off again.
        expect(asked, [true, false]);
        asked.clear();
      }
    });

    testWidgets('without a year to show it goes to You', (tester) async {
      await _app(tester, () => DateTime(2027, 2, 1), location: '/wrapped');
      await _settle(tester);
      expect(find.byType(WrappedScreen), findsNothing);
      expect(appRouter.state.matchedLocation, '/you');
    });

    testWidgets('Share sends an image of 1080 × 1920', (tester) async {
      final folder = Directory.systemTemp.createTempSync('remembrew_wrapped_');
      addTearDown(() => folder.deleteSync(recursive: true));
      _onChannel(tester, 'plugins.flutter.io/path_provider', (_) async => folder.path);
      final sent = <List<Object?>>[];
      var broken = false;
      _onChannel(tester, 'dev.fluttercommunity.plus/share', (call) async {
        if (broken) throw PlatformException(code: 'no');
        sent.add((call.arguments as Map)['paths'] as List);
        return 'dev.fluttercommunity.plus/share/success';
      });
      await _app(tester, () => _december);
      await tester.tap(find.byType(WrappedCard));
      await _settle(tester);
      final player = tester.state<WrappedPlayerState>(find.byType(WrappedPlayer))
        ..show(4)
        ..seek(3);
      await tester.pump();
      expect(player.slide, WrappedSlide.bag);

      await tester.tap(find.text('Share'));
      await _settle(tester);
      final path = sent.single.single! as String;
      expect(path, endsWith('remembrew-2026.png'));
      final size = await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
        final image = (await codec.getNextFrame()).image;
        return (image.width, image.height);
      });
      expect(size, (1080, 1920));
      expect(find.text("Couldn't share the image"), findsNothing);

      broken = true;
      await tester.tap(find.text('Share'));
      await _settle(tester);
      expect(find.text("Couldn't share the image"), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  });
}

void _compare(WidgetTester tester, String where, Map<String, dynamic> screen) {
  expect(tester.takeException(), isNull, reason: where);
  // The image to share is painted underneath.
  final hidden = find.descendant(of: find.byType(ShareImage), matching: find.byType(Line));
  final lines = {...find.byType(Line).evaluate()}..removeAll(hidden.evaluate());
  final off = <String>[];
  // The four rules of the label were measured 1 thick, not the 1.5 they have:
  // from its middle out, everything there moves up to half a unit more.
  // The other hundredths are what the browser rounds.
  final unit = lines.any((e) => e.findAncestorWidgetOfExactType<WrappedLabel>() != null) ? 1.5 : 1.05;
  for (final w in _written(screen)) {
    // One text of the prototype can be several lines here.
    final found = [
      for (final e in lines)
        if (w.text == (e.widget as Line).text || w.text.startsWith('${(e.widget as Line).text} '))
          (e, _lettersOf(e)),
    ];
    if (found.isEmpty) {
      off.add('"${w.text}" is missing');
      continue;
    }
    found.sort(
      (a, b) => (a.$2.topLeft - w.rect.topLeft).distance.compareTo(
        (b.$2.topLeft - w.rect.topLeft).distance,
      ),
    );
    final (element, first) = found.first;
    final line = element.widget as Line;
    var box = first;
    if (line.text != w.text) {
      final rest = w.text.substring(line.text.length + 1);
      final more = lines.where((e) => (e.widget as Line).text == rest).map(_lettersOf);
      box = box.expandToInclude(
        more.reduce((a, b) => (a.top - box.top).abs() < (b.top - box.top).abs() ? a : b),
      );
    }
    // One that ends in "…" there has the width of its box.
    final cut = (w.style['lines'] as int) > 1 && line.text == w.text;
    final d = cut
        ? box.centerLeft - w.rect.centerLeft
        : box.center - w.rect.center;
    if (d.dx.abs() > unit || d.dy.abs() > unit) off.add('"${w.text}" is off by $d');
    final style = line.style, theirs = w.style;
    final ink = style.color!;
    String channel(double v) => '${(v * 255).round()}';
    final color = 'rgb(${channel(ink.r)}, ${channel(ink.g)}, ${channel(ink.b)})';
    if ((style.fontSize! - (theirs['size'] as num)).abs() > .5 ||
        _axis(style, 'wght') != theirs['wght'] ||
        _axis(style, 'wdth') != theirs['wdth'] ||
        ((style.letterSpacing ?? 0) - (theirs['spacing'] as num)).abs() > .05 ||
        color != theirs['color']) {
      off.add('"${w.text}" is $style $color, not $theirs');
    }
  }

  final boxes = <(String, List<Rect>)>[
    ('x', [for (final e in find.byTooltip('Close').evaluate()) _boxOf(e)]),
    (
      'tile',
      [
        for (final e in find.byType(PhotoTile).evaluate())
          if (e.findAncestorWidgetOfExactType<ShareImage>() == null) _boxOf(e),
      ],
    ),
    (
      'seal',
      [
        for (final e in find.byType(CustomPaint).evaluate())
          if ((e.renderObject! as RenderBox).size == const Size.square(100)) _boxOf(e),
      ],
    ),
    (
      'label',
      [
        for (final e in find.byType(WrappedLabel).evaluate())
          if (e.findAncestorWidgetOfExactType<ShareImage>() == null) _boxOf(e),
      ],
    ),
    ('', [for (final e in _partsOfLabel()) _boxOf(e)]),
  ];
  for (final b in (screen['boxes'] as List).cast<Map<String, dynamic>>()) {
    final what = b['what'] as String, rect = _rect(b['rect']);
    if (what == 'bars') {
      // Painted, not a box.
      final count = tester.state<WrappedPlayerState>(find.byType(WrappedPlayer)).widget.data.slides.length;
      final width = (rect.width - 4 * (count - 1)) / count;
      final bars = paints;
      for (var i = 0; i < count; i++) {
        bars.rrect(
          rrect: RRect.fromRectAndRadius(
            Rect.fromLTWH(rect.left + i * (width + 4), rect.top, width, rect.height),
            const Radius.circular(2),
          ),
        );
      }
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_ChromePainter',
        ),
        bars,
        reason: where,
      );
      continue;
    }
    final kind = boxes.firstWhere((k) => k.$1.isNotEmpty && what.contains(k.$1), orElse: () => boxes.last);
    final gaps = [
      for (final box in kind.$2)
        math.max(
          math.max((box.center.dx - rect.center.dx).abs(), (box.center.dy - rect.center.dy).abs()),
          math.max((box.width - rect.width).abs(), (box.height - rect.height).abs()) / 2,
        ),
    ];
    final least = gaps.fold(double.infinity, math.min);
    if (least > unit) off.add('box "$what" $rect is off by $least');
  }
  expect(off, isEmpty, reason: where);
}

/// The rows of the label, its bar code and the buttons under it.
Iterable<Element> _partsOfLabel() sync* {
  for (final label in find.byType(WrappedLabel).evaluate()) {
    if (label.findAncestorWidgetOfExactType<ShareImage>() != null) continue;
    bool inside(Element e) => e.findAncestorWidgetOfExactType<WrappedLabel>() == label.widget;
    yield* find.byType(Row).evaluate().where(inside);
    yield* find.byType(Container).evaluate().where(inside);
    yield* find.byType(CustomPaint).evaluate().where(inside);
  }
  yield* find.byType(DecoratedBox).evaluate();
}

void _onChannel(WidgetTester tester, String name, Future<Object?> Function(MethodCall) answer) {
  final messenger = tester.binding.defaultBinaryMessenger, channel = MethodChannel(name);
  messenger.setMockMethodCallHandler(channel, answer);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

/// Lets database futures complete between frames.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The app with a library of three coffees of 2026, on You.
Future<void> _app(WidgetTester tester, DateTime Function() today, {String location = '/you'}) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  sqfliteFfiInit();
  final repo = (await tester.runAsync(() async {
    final db = await AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath);
    final repo = CoffeeRepository(db);
    final data = person('few');
    for (final c in data.coffees) {
      final id = await repo.saveCoffee(
        Coffee(name: c.name, roaster: c.roaster, origins: c.origins),
      );
      for (final p in data.purchases.where((p) => p.coffeeId == c.id)) {
        await repo.savePurchase(Purchase(coffeeId: id, date: p.date, weightG: p.weightG));
      }
    }
    return repo;
  }))!;
  addTearDown(() => tester.runAsync(repo.close));
  appRouter.go(location);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        sharedPrefsProvider.overrideWithValue(prefs),
        wrappedClockProvider.overrideWithValue(today),
      ],
      child: const RemembrewApp(),
    ),
  );
  await _settle(tester);
}
