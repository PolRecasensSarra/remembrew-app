import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/data/catalog/catalog_sync.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/edit/duplicate_check.dart';
import 'package:remembrew/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'catalog/fake_content.dart';
import 'helpers.dart';

List<CatalogCoffee> _catalog() => [
  for (final json in [
    coffeeJson('a', name: 'Kiamabara', barcodes: ['0012345678905']),
    coffeeJson('b', name: 'Huila Reserve', verified: false),
    coffeeJson('c', name: 'Huila Reserva'),
  ])
    CatalogCoffee.fromJson(json)!,
];

Future<void> _publish(CatalogDatabase catalog) => catalog.replaceAll(
  version: 1,
  coffees: _catalog(),
  roasters: [CatalogRoaster.fromJson(roasterJson('r1', 'Nomad Coffee'))!],
  checkedAt: DateTime.now(),
);

late CoffeeRepository _repo;

/// The app on "New coffee", with a copy of the Coffee DB.
Future<void> _pumpForm(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(500, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  sqfliteFfiInit();
  final root = Directory.systemTemp.createTempSync('remembrew_duplicates_');
  addTearDown(() => root.deleteSync(recursive: true));
  final content = FakeContent();
  late CatalogDatabase catalog;
  await tester.runAsync(() async {
    _repo = CoffeeRepository(
      await AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath),
    );
    for (final c in await _repo.search(const CoffeeFilter())) {
      await _repo.deleteCoffee(c.coffee.id!);
    }
    catalog = await CatalogDatabase.open(
      databaseFactoryFfiNoIsolate,
      p.join(root.path, CatalogDatabase.fileName),
    );
    await _publish(catalog);
  });
  final sync = CatalogSync(database: catalog, content: content.client, now: DateTime.now);
  addTearDown(
    () => tester.runAsync(() async {
      await _repo.close();
      await catalog.close();
    }),
  );
  appRouter.go('/add');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(_repo),
        sharedPrefsProvider.overrideWithValue(prefs),
        catalogSyncProvider.overrideWithValue(sync),
      ],
      child: const RemembrewApp(),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 80));
  }
}

Future<void> _save(WidgetTester tester, String name, {String roaster = 'nomad'}) async {
  await tester.enterText(find.byType(TextFormField).at(0), name);
  await tester.enterText(find.byType(TextFormField).at(1), roaster);
  await tester.tap(find.widgetWithText(FilledButton, 'Save'));
  await _settle(tester);
}

Future<List<Coffee>> _saved(WidgetTester tester) async => [
  for (final item in (await tester.runAsync(() => _repo.search(const CoffeeFilter())))!)
    item.coffee,
];

/// Lets "Coffee added" go before the test ends.
Future<void> _finish(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a coffee that is there: back to the form, or use that one', (tester) async {
    await _pumpForm(tester);
    await _save(tester, 'Kiamabara');
    expect(find.text('This coffee already exists'), findsOneWidget);
    // A question, not a save in progress.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.text('Keep editing'));
    await _settle(tester);
    expect(await _saved(tester), isEmpty);
    expect(find.text('New coffee'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await _settle(tester);
    await tester.tap(find.text('Use this one'));
    await _settle(tester);
    final coffee = (await _saved(tester)).single;
    expect((coffee.catalogId, coffee.catalogStatus), ('a', CatalogStatus.verified));
    // The catalog's, not what was typed.
    expect(coffee.roaster, 'Nomad Coffee');
    expect(coffee.origins.single.countryCode, 'KE');
    await _finish(tester);
  });

  testWidgets('a similar one: pick it', (tester) async {
    await _pumpForm(tester);
    await _save(tester, 'Huila Reserv');
    expect(find.text('Is it one of these?'), findsOneWidget);
    // Its sheet first, and back to the question.
    await tester.tap(find.text('Huila Reserve'));
    await _settle(tester);
    expect(find.widgetWithText(FilledButton, 'Use this one'), findsOneWidget);
    expect(find.byTooltip('Add to Wishlist'), findsNothing);
    expect(await _saved(tester), isEmpty);
    await tester.pageBack();
    await _settle(tester);
    expect(find.text('Is it one of these?'), findsOneWidget);

    await tester.tap(find.text('Huila Reserve'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Use this one'));
    await _settle(tester);
    final coffee = (await _saved(tester)).single;
    expect((coffee.catalogId, coffee.catalogStatus), ('b', CatalogStatus.unverified));
    await _finish(tester);
  });

  testWidgets('a similar one: closing goes back, a different one is saved', (tester) async {
    await _pumpForm(tester);
    await _save(tester, 'Huila Reserv');
    await tester.tapAt(const Offset(20, 20));
    await _settle(tester);
    expect(await _saved(tester), isEmpty);

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await _settle(tester);
    await tester.tap(find.text("No, it's a different coffee"));
    await _settle(tester);
    expect((await _saved(tester)).single.name, 'Huila Reserv');
    await _finish(tester);
  });

  testWidgets('nothing like it: saved without asking', (tester) async {
    await _pumpForm(tester);
    await _save(tester, 'Something else entirely', roaster: 'Right Side');
    expect((await _saved(tester)).single.catalogId, isNull);
    await _finish(tester);
  });

  testWidgets('the roaster suggestions include those of the catalog', (tester) async {
    await _pumpForm(tester);
    await tester.enterText(find.byType(TextFormField).at(1), 'Nom');
    await _settle(tester);
    expect(find.widgetWithText(ListTile, 'Nomad Coffee'), findsOneWidget);
  });

  group('the check', () {
    late CatalogDatabase catalog;

    setUp(() async {
      sqfliteFfiInit();
      catalog = await CatalogDatabase.open(databaseFactoryFfi, tempDbPath('catalog'));
      addTearDown(catalog.close);
    });

    Coffee coffee(String name, {String? barcode, String roaster = 'Nomad'}) => Coffee(
      name: name,
      roaster: roaster,
      packages: [CoffeePackage(barcode: barcode)],
    );

    test('by barcode, written either way', () async {
      await _publish(catalog);
      final found = await checkDuplicate(catalog, coffee('Other', barcode: '012345678905'));
      expect((found as ExactDuplicate).entry.id, 'a');
    });

    test('a shop barcode says nothing', () async {
      await _publish(catalog);
      final found = await checkDuplicate(catalog, coffee('Other', barcode: '2000000000008'));
      expect(found, isA<NoDuplicate>());
    });

    test('without a copy there is nothing to say', () async {
      expect(await checkDuplicate(catalog, coffee('Kiamabara')), isA<NoDuplicate>());
      expect(await checkDuplicate(null, coffee('Kiamabara')), isA<NoDuplicate>());
    });
  });
}
