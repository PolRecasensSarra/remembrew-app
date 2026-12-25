import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/equipment.dart';
import 'package:remembrew/domain/freshness.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/common/widgets.dart';
import 'package:remembrew/features/detail/coffee_detail_screen.dart';
import 'package:remembrew/features/library/coffee_card.dart';
import 'package:remembrew/features/library/open_coffee_cards.dart';
import 'package:remembrew/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Lets database futures complete between frames.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The app at At home, on a fresh in-memory library.
Future<CoffeeRepository> _pumpApp(
  WidgetTester tester,
  Future<void> Function(CoffeeRepository) seed, {
  Size size = const Size(400, 1400),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  sqfliteFfiInit();
  final repo = (await tester.runAsync(() async {
    final r = CoffeeRepository(
      await AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath),
    );
    // In-memory databases are shared: start every test empty.
    for (final c in await r.search(const CoffeeFilter())) {
      await r.deleteCoffee(c.coffee.id!);
    }
    await seed(r);
    return r;
  }))!;
  addTearDown(() => tester.runAsync(repo.close));
  appRouter.go('/');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        sharedPrefsProvider.overrideWithValue(prefs),
      ],
      child: const RemembrewApp(),
    ),
  );
  await _settle(tester);
  return repo;
}

/// Saves [coffee] with [bags] equal bags, open unless [sealed], and gives its id.
Future<int> _add(
  CoffeeRepository r,
  Coffee coffee, {
  bool sealed = false,
  bool roasted = true,
  int bags = 1,
}) async {
  final now = DateTime.now();
  final id = await r.saveCoffee(coffee);
  for (var i = 0; i < bags; i++) {
    await r.savePurchase(
      Purchase(
        coffeeId: id,
        date: now.subtract(const Duration(days: 12)),
        roastDate: roasted ? now.subtract(const Duration(days: 16)) : null,
        openedDate: sealed ? null : now.subtract(const Duration(days: 5)),
      ),
    );
  }
  return id;
}

Future<void> _addFavoriteRecipe(CoffeeRepository r, int coffeeId) async {
  final v60 = await r.saveEquipment(
    Equipment.fromTemplate(EquipmentType.pourOver, name: 'Hario V60'),
  );
  await r.saveRecipe(
    Recipe(coffeeId: coffeeId, equipmentId: v60, drink: 'Filter', isFavorite: true),
  );
}

Coffee _kenya({bool favorite = false}) => Coffee(
  name: 'Kenya Nyeri',
  roaster: 'Nomad',
  rating: 4.5,
  scaScore: 86,
  roasterNotes: ['Blackcurrant', 'Tomato', 'Sugar', 'Lime'],
  isFavorite: favorite,
);

void main() {
  final card = find.byType(OpenCoffeeCard);
  Finder inCard(Finder what) => find.descendant(of: card, matching: what);

  group('At home', () {
    testWidgets('an open bag has a card across the page with all it knows', (tester) async {
      await _pumpApp(tester, (r) async => _addFavoriteRecipe(r, await _add(r, _kenya())));
      expect(find.text('OPEN · 1'), findsOneWidget);
      expect(card, findsOneWidget);
      expect(tester.getSize(card).width, 400 - 32);
      expect(tester.getTopLeft(card).dx, 16);
      for (final text in [
        'NOMAD',
        'Kenya Nyeri',
        '4.5',
        'Blackcurrant · Tomato · Sugar',
        'Hario V60 · Filter',
        'SCA 86',
        'At its best',
        'Day 16',
      ]) {
        expect(inCard(find.text(text)), findsOneWidget, reason: text);
      }
      expect(find.byType(CoffeeCard), findsNothing);
    });

    testWidgets('the heart is there only on a favourite', (tester) async {
      final repo = await _pumpApp(tester, (r) => _add(r, _kenya()));
      expect(inCard(find.byIcon(Icons.favorite)), findsNothing);
      expect(inCard(find.byIcon(Icons.favorite_border)), findsNothing);

      await tester.runAsync(() async {
        final item = (await repo.search(const CoffeeFilter())).single;
        await repo.setFavorite(item.coffee.id!, true);
      });
      await _settle(tester);
      expect(inCard(find.byIcon(Icons.favorite)), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Favourite')), findsOneWidget);
    });

    testWidgets('the heart is no button: it opens the coffee like the rest', (tester) async {
      final repo = await _pumpApp(tester, (r) => _add(r, _kenya(favorite: true)));
      await tester.tap(inCard(find.byIcon(Icons.favorite)));
      await _settle(tester);
      expect(find.byType(CoffeeDetailScreen), findsOneWidget);
      final item = (await tester.runAsync(() => repo.search(const CoffeeFilter())))!.single;
      expect(item.coffee.isFavorite, isTrue);
    });

    testWidgets('several open coffees go side by side, as tall as each other', (tester) async {
      await _pumpApp(tester, (r) async {
        await _add(r, Coffee(name: 'Brazil Cerrado'), roasted: false);
        await _add(r, _kenya());
      });
      expect(card, findsNWidgets(2));
      final first = tester.getRect(card.first);
      final second = tester.getRect(card.last);
      expect(first.width, 400 - 32 - 36);
      expect(second.left - first.right, 10);
      expect(second.left, lessThan(400));
      expect(second.right, greaterThan(400));
      expect(second.top, first.top);
      expect(second.height, first.height);

      await tester.drag(card.first, const Offset(-400, 0));
      await _settle(tester);
      expect(tester.getRect(card.last).right, 400 - 16);
    });

    testWidgets('two open bags of a coffee are one card that says ×2', (tester) async {
      await _pumpApp(tester, (r) => _add(r, _kenya(), bags: 2));
      expect(find.text('OPEN · 2'), findsOneWidget);
      expect(card, findsOneWidget);
      expect(inCard(find.textContaining('×2')), findsOneWidget);
    });

    testWidgets('without a roast date there is no freshness', (tester) async {
      await _pumpApp(tester, (r) => _add(r, _kenya(), roasted: false));
      expect(card, findsOneWidget);
      expect(find.byType(OpenFreshness), findsNothing);
    });

    testWidgets('an unopened bag shows its notes and recipe in the library only', (tester) async {
      await _pumpApp(
        tester,
        (r) async => _addFavoriteRecipe(r, await _add(r, _kenya(), sealed: true)),
      );
      final notes = find.text('Blackcurrant · Tomato · Sugar');
      final recipe = find.text('Hario V60 · Filter');
      expect(find.text('UNOPENED · 1'), findsOneWidget);
      expect(find.byType(OpenCoffeeCards), findsNothing);
      expect(find.byType(CoffeeCard), findsOneWidget);
      expect(find.text('4.5'), findsOneWidget);
      expect(notes, findsNothing);
      expect(recipe, findsNothing);

      await tester.tap(find.text('Library'));
      await _settle(tester);
      expect(notes, findsOneWidget);
      expect(recipe, findsOneWidget);
    });

    testWidgets('a coffee both open and unopened is in the two sections', (tester) async {
      await _pumpApp(tester, (r) async {
        final id = await _add(r, _kenya());
        await r.savePurchase(Purchase(coffeeId: id, date: DateTime.now()));
      });
      expect(card, findsOneWidget);
      expect(find.byType(CoffeeCard), findsOneWidget);
      // Two photos that flew to the same place would throw here.
      await tester.tap(card);
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(CoffeeDetailScreen), findsOneWidget);
    });

    testWidgets('fits a small phone with very large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpApp(tester, size: const Size(320, 1400), (r) async {
        await _addFavoriteRecipe(r, await _add(r, _kenya(favorite: true), bags: 2));
        await _add(r, Coffee(name: 'A coffee with a very long name indeed', roaster: 'Right Side'));
      });
      expect(card, findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });

  group('freshness', () {
    final roast = DateTime(2026, 9, 1);

    /// Rests 7 days, best until day 42, with "use soon" from day 35.
    Future<double> dotAt(WidgetTester tester, int day) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: OpenFreshness(
                  Freshness.of(
                    Coffee(name: 'X'),
                    roastDate: roast,
                    now: DateTime(2026, 9, 1 + day),
                  )!,
                ),
              ),
            ),
          ),
        ),
      );
      final bar = tester.getRect(find.byType(OpenFreshness));
      final dot = tester.getRect(find.byKey(const ValueKey('open-today')));
      return (dot.left - bar.left) / (bar.width - dot.width);
    }

    for (final (day, stage, days, at) in [
      (0, 'Resting', 'Ready in 7 days', 0.0),
      (21, 'At its best', 'Day 21', 0.5),
      (38, 'Use soon', '4 days left', 38 / 42),
      (50, 'Past its best', 'Day 50', 1.0),
    ]) {
      testWidgets('day $day: $stage', (tester) async {
        expect(await dotAt(tester, day), moreOrLessEquals(at, epsilon: 0.001));
        expect(find.text(stage), findsOneWidget);
        expect(find.text(days), findsOneWidget);
      });
    }
  });

  group('wide photo', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('wide_photo'));
    tearDown(() => dir.deleteSync(recursive: true));

    Future<void> pump(WidgetTester tester, File file, {bool framed = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 328,
              height: 176,
              child: WidePhoto(file, framed: framed, fallback: const CoffeeThumbDrawing()),
            ),
          ),
        ),
      );
      // Read, and then looked at: twice as many frames.
      await _settle(tester);
      await _settle(tester);
    }

    testWidgets('a photo is a square in the middle', (tester) async {
      final file = File('${dir.path}/photo.png')
        ..writeAsBytesSync(File('assets/icon/icon.png').readAsBytesSync());
      await pump(tester, file);
      expect(find.byType(CoffeeThumbDrawing), findsNothing);
      expect(tester.getSize(find.byType(RawImage)), const Size.square(176));
      expect(tester.takeException(), isNull);
    });

    /// A photo of [width] by [height], its lower half [low], with a dark [patch].
    Future<File> photo(
      WidgetTester tester,
      String name,
      int width,
      int height,
      Color low, {
      Rect patch = Rect.zero,
    }) async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..drawPaint(Paint()..color = const Color(0xFFF0F0F0))
        ..drawRect(Rect.fromLTWH(0, height / 2, width.toDouble(), height / 2), Paint()..color = low)
        ..drawRect(patch, Paint()..color = const Color(0xFF503020));
      final file = File('${dir.path}/$name.png');
      await tester.runAsync(() async {
        final image = await recorder.endRecording().toImage(width, height);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
      });
      return file;
    }

    testWidgets('a photo of a real place is framed whole', (tester) async {
      await pump(tester, await photo(tester, 'scene', 300, 400, const Color(0xFF503020)));
      expect(tester.getSize(find.byType(RawImage)), const Size(117, 156));
      expect(find.byType(ShaderMask), findsNothing);
    });

    testWidgets('a soft shadow is still a plain background', (tester) async {
      await pump(tester, await photo(tester, 'shadow', 300, 400, const Color(0xFFDCDCDC)));
      expect(tester.getSize(find.byType(RawImage)), const Size.square(176));
    });

    testWidgets('a sticker that reaches a side leaves the background plain', (tester) async {
      final file = await photo(
        tester,
        'sticker',
        300,
        300,
        const Color(0xFFF0F0F0),
        patch: const Rect.fromLTWH(200, 60, 100, 24),
      );
      await pump(tester, file);
      expect(tester.getSize(find.byType(RawImage)), const Size.square(176));
    });

    testWidgets('a photo with two different sides is framed whole', (tester) async {
      final file = await photo(
        tester,
        'sides',
        300,
        300,
        const Color(0xFFF0F0F0),
        patch: const Rect.fromLTWH(150, 0, 150, 300),
      );
      await pump(tester, file);
      expect(tester.getSize(find.byType(RawImage)), const Size.square(156));
    });

    testWidgets('a wide photo is framed whole, also with a plain background', (tester) async {
      await pump(tester, await photo(tester, 'wide', 400, 300, const Color(0xFFF0F0F0)));
      expect(tester.getSize(find.byType(RawImage)), const Size(208, 156));
    });

    testWidgets('a photo of the user is framed whole on any background', (tester) async {
      final file = await photo(tester, 'own', 300, 400, const Color(0xFFF0F0F0));
      await pump(tester, file, framed: true);
      expect(tester.getSize(find.byType(RawImage)), const Size(117, 156));
    });

    testWidgets('a photo already in memory shows at once', (tester) async {
      final file = await photo(tester, 'again', 300, 400, const Color(0xFF503020));
      await pump(tester, file);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(home: WidePhoto(file, fallback: const CoffeeThumbDrawing())),
      );
      expect(find.byType(RawImage), findsOneWidget);
    });

    testWidgets('a change of photo shows the new one', (tester) async {
      await pump(tester, await photo(tester, 'one', 300, 400, const Color(0xFFF0F0F0)));
      expect(tester.getSize(find.byType(RawImage)), const Size.square(176));
      await pump(tester, await photo(tester, 'two', 300, 400, const Color(0xFF503020)));
      expect(tester.getSize(find.byType(RawImage)), const Size(117, 156));
    });

    testWidgets('a file that is no photo leaves the drawing', (tester) async {
      await pump(tester, File('${dir.path}/broken.webp')..writeAsStringSync('no photo'));
      expect(find.byType(CoffeeThumbDrawing), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
