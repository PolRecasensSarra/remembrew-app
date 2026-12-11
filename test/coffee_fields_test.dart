import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:remembrew/features/edit/form_widgets.dart';

/// Pumps the whole app on a fresh in-memory library, at [location].
Future<CoffeeRepository> _pumpApp(WidgetTester tester,
    {String location = '/', Future<void> Function(CoffeeRepository)? seed}) async {
  await tester.binding.setSurfaceSize(const Size(500, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  sqfliteFfiInit();
  final repo = (await tester.runAsync(() async {
    final db = await AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath);
    final r = CoffeeRepository(db);
    // In-memory databases are shared: start every test empty.
    for (final c in await r.search(const CoffeeFilter())) {
      await r.deleteCoffee(c.coffee.id!);
    }
    if (seed != null) await seed(r);
    return r;
  }))!;
  addTearDown(() => tester.runAsync(repo.close));

  appRouter.go(location);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      sharedPrefsProvider.overrideWithValue(prefs),
    ],
    child: const RemembrewApp(),
  ));
  await _settle(tester);
  return repo;
}

/// Lets database futures complete between frames.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}


Finder _fieldWith(String text) =>
    find.byWidgetPredicate((w) => w is TextField && w.controller?.text == text);

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 250, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

void main() {
  group('formats in the form', () {
    testWidgets('a second format is added from its sheet and saved', (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Duo', packages: [
          CoffeePackage(form: CoffeeForm.wholeBean, weightG: 250, barcode: '8410000000011'),
        ]));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      expect(_fieldWith('250'), findsOneWidget);
      expect(_fieldWith('8410000000011'), findsOneWidget);

      await _scrollTo(tester, find.text('Add another format'));
      await tester.tap(find.text('Add another format'));
      await _settle(tester);
      expect(find.text('Remove format'), findsOneWidget);
      final sheetFields = find.descendant(
          of: find.byType(BottomSheet), matching: find.byType(TextFormField));
      await tester.enterText(sheetFields.at(0), '1000');
      await tester.enterText(
          find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)).last,
          '8410000000028');
      await tester.tap(find.text('Done'));
      await _settle(tester);
      expect(find.text('Formats'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await _settle(tester);
      final saved = (await tester.runAsync(() => repo.getCoffee(id)))!;
      expect(saved.packages.map((p) => p.weightG), [250, 1000]);
      expect(saved.barcodes, ['8410000000011', '8410000000028']);
      final found = await tester.runAsync(() => repo.findByBarcode('8410000000028'));
      expect(found!.map((c) => c.id), [id]);
    });

    testWidgets('closing the sheet without Done drops the new format', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Solo'));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      await _scrollTo(tester, find.text('Add another format'));
      await tester.tap(find.text('Add another format'));
      await _settle(tester);
      await tester.tapAt(const Offset(250, 20));
      await _settle(tester);
      expect(find.text('Add another format'), findsOneWidget);
      expect(find.text('Formats'), findsNothing);
    });

    testWidgets('a format can be removed while another remains', (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Duo', packages: [
          CoffeePackage(weightG: 250),
          CoffeePackage(weightG: 1000),
        ]));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      await _scrollTo(tester, find.text('Formats'));
      await tester.tap(find.textContaining('1 kg').first);
      await _settle(tester);
      await tester.tap(find.text('Remove format'));
      await _settle(tester);
      await tester.tap(find.text('Save'));
      await _settle(tester);
      final saved = (await tester.runAsync(() => repo.getCoffee(id)))!;
      expect(saved.packages.map((p) => p.weightG), [250]);
    });

    testWidgets('a weight out of range blocks saving', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Solo'));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      await _scrollTo(tester, find.text('Add another format'));
      await tester.enterText(
          find.widgetWithText(TextFormField, '250').evaluate().isEmpty
              ? find.byType(TextFormField).at(2)
              : find.widgetWithText(TextFormField, '250'),
          '0');
      await tester.tap(find.text('Save'));
      await _settle(tester);
      expect(find.text('Between 1 and 100000'), findsOneWidget);
    });
  });

  group('from the roaster', () {
    testWidgets('decaf method shows only with Decaf, and is dropped without it',
        (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(
            Coffee(name: 'D', isDecaf: true, decafMethod: DecafMethod.swissWater));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      await _scrollTo(tester, find.text('Decaf method'));
      expect(find.text('Decaf method'), findsOneWidget);
      final sw = find.byType(Switch).last;
      await tester.ensureVisible(sw);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 250));
      await tester.pumpAndSettle();
      await tester.tap(sw);
      await _settle(tester);
      expect(find.text('Decaf method'), findsNothing);
      await tester.tap(find.text('Save'));
      await _settle(tester);
      final saved = (await tester.runAsync(() => repo.getCoffee(id)))!;
      expect(saved.isDecaf, isFalse);
      expect(saved.decafMethod, isNull);
    });

    testWidgets('description, link, importer and certifications are saved', (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'R'));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      await _scrollTo(tester, find.text('Product link'));
      await tester.enterText(
          find.widgetWithIcon(TextFormField, Icons.link), 'https://roaster.example/r');
      await tester.enterText(
          find.descendant(
              of: find.ancestor(of: find.text('Description'), matching: find.byType(Labeled)),
              matching: find.byType(TextField)),
          'Sweet and clean.');
      await tester.ensureVisible(find.text(Certification.values.first.label));
      await tester.tap(find.text(Certification.values.first.label));
      await _settle(tester);
      await tester.tap(find.text('Save'));
      await _settle(tester);
      final saved = (await tester.runAsync(() => repo.getCoffee(id)))!;
      expect(saved.productUrl, 'https://roaster.example/r');
      expect(saved.description, 'Sweet and clean.');
      expect(saved.certifications, {Certification.values.first});
    });

    testWidgets('a link that is not https is refused', (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'R'));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      await _scrollTo(tester, find.text('Product link'));
      await tester.enterText(find.widgetWithIcon(TextFormField, Icons.link), 'http://x.test');
      await tester.tap(find.text('Save'));
      await _settle(tester);
      expect(find.text('Use an https:// link'), findsOneWidget);
      final saved = (await tester.runAsync(() => repo.getCoffee(id)))!;
      expect(saved.productUrl, isNull);
    });
  });

  group('components', () {
    testWidgets('washing station, process detail and several varieties are saved',
        (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(
            Coffee(name: 'Solo', origins: [Origin(countryCode: 'CO', region: 'Huila')]));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      await _scrollTo(tester, find.text('Washing station'));
      await tester.enterText(
          find.descendant(
              of: find.ancestor(
                  of: find.text('Washing station'), matching: find.byType(Labeled)),
              matching: find.byType(TextField)),
          'Finca Norte');
      await tester.enterText(
          find.descendant(
              of: find.ancestor(of: find.text('Process detail'), matching: find.byType(Labeled)),
              matching: find.byType(TextField)),
          '72 h anaerobic');
      // Varieties: pick a suggestion and a free one.
      await _scrollTo(tester, find.text('Variety'));
      await tester.tap(find.text('Add variety'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Gesha');
      await _settle(tester);
      await tester.tap(find.text('Gesha').last);
      await _settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Mi variedad');
      await _settle(tester);
      await tester.tap(find.textContaining('Add "Mi variedad"'));
      await _settle(tester);
      await tester.tap(find.textContaining('Done'));
      await _settle(tester);
      await tester.tap(find.text('Save'));
      await _settle(tester);
      final o = (await tester.runAsync(() => repo.getCoffee(id)))!.origins.single;
      expect(o.washingStation, 'Finca Norte');
      expect(o.processDetail, '72 h anaerobic');
      expect(o.varieties, ['Gesha', 'Mi variedad']);
    });
  });

  group('the sheet', () {
    testWidgets('everything filled shows every part', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(
          name: 'Full',
          edition: 'Winter 2026',
          limitedEdition: true,
          discontinued: true,
          isDecaf: true,
          decafMethod: DecafMethod.swissWater,
          description: 'A very long description. ' * 40,
          productUrl: 'https://roaster.example/full',
          importer: 'Importer SL',
          certifications: {Certification.values.first},
          packages: [
            CoffeePackage(weightG: 250, barcode: '8410000000011'),
            CoffeePackage(form: CoffeeForm.ground, weightG: 1000),
          ],
          origins: [
            Origin(
                countryCode: 'CO',
                region: 'Huila',
                washingStation: 'Finca Norte',
                processDetail: '72 h anaerobic',
                process: ProcessMethod.natural,
                varieties: ['Gesha', 'Caturra']),
          ],
        ));
      });
      appRouter.go('/coffee/$id');
      await _settle(tester);
      expect(find.text('Winter 2026'), findsOneWidget);
      expect(find.text('Limited edition'), findsOneWidget);
      expect(find.text('No longer sold'), findsOneWidget);
      expect(find.textContaining('Swiss'), findsWidgets);
      await _scrollTo(tester, find.text('Finca Norte'));
      expect(find.text('Finca Norte'), findsOneWidget);
      expect(find.text('72 h anaerobic'), findsOneWidget);
      await _scrollTo(tester, find.byKey(const Key('roaster-description')));
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);
      await tester.tap(find.text('Show less'));
      await tester.pumpAndSettle();
      expect(find.text('Show more'), findsOneWidget);
      await _scrollTo(tester, find.text('Importer SL'));
      expect(find.byKey(const Key('details-format-0')), findsOneWidget);
      expect(find.byKey(const Key('details-format-1')), findsOneWidget);
      expect(find.byKey(const Key('details-product-url')), findsOneWidget);
      await tester.tap(find.byKey(const Key('details-product-url')));
      await _settle(tester);
      expect(find.text('Link copied'), findsOneWidget);
    });

    testWidgets('an empty coffee shows none of the new parts', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Bare'));
      });
      appRouter.go('/coffee/$id');
      await _settle(tester);
      expect(find.text('From the roaster'), findsNothing);
      expect(find.text('Limited edition'), findsNothing);
      expect(find.text('Importer'), findsNothing);
      expect(find.text('Washing station'), findsNothing);
      expect(find.byKey(const Key('details-product-url')), findsNothing);
    });
  });

  group('compare', () {
    testWidgets('lists the new rows', (tester) async {
      late int a, b;
      await _pumpApp(tester, seed: (r) async {
        a = await r.saveCoffee(Coffee(name: 'A', edition: 'E1', importer: 'Imp A', packages: [
          CoffeePackage(weightG: 250),
          CoffeePackage(weightG: 1000),
        ]));
        b = await r.saveCoffee(Coffee(name: 'B', origins: [
          Origin(countryCode: 'CO', washingStation: 'WS'),
        ]));
      });
      appRouter.go('/compare?a=$a&b=$b');
      await _settle(tester);
      for (final t in ['WASHING STATION', 'EDITION', 'IMPORTER', 'FORMATS']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
    });
  });
}
