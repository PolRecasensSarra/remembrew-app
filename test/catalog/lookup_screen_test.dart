import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/data/catalog/catalog_sync.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/common/widgets.dart';
import 'package:remembrew/features/library/coffee_card.dart';
import 'package:remembrew/features/library/library_screen.dart';
import 'package:remembrew/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fake_content.dart';

late FakeContent _content;
late CoffeeRepository _repo;

Map<String, Object?> _coffee(String id, String name, {bool verified = true}) =>
    coffeeJson(
      id,
      name: name,
      verified: verified,
      extra: {
        'origins': [
          {'countryCode': 'KE', 'process': 'washed', 'varieties': <String>[]},
        ],
      },
    );

/// The app on the search screen. With no [coffees] there is no copy of the
/// Coffee DB yet; with them, one checked at [checkedAt].
Future<void> _pumpSearch(
  WidgetTester tester, {
  List<Map<String, Object?>> coffees = const [],
  DateTime? checkedAt,
  bool backend = true,
  Future<void> Function(CoffeeRepository)? seed,
  void Function(FakeContent)? server,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  sqfliteFfiInit();
  final root = Directory.systemTemp.createTempSync('remembrew_search_');
  addTearDown(() => root.deleteSync(recursive: true));
  _content = FakeContent();
  server?.call(_content);
  late CatalogDatabase catalog;
  await tester.runAsync(() async {
    _repo = CoffeeRepository(
      await AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath),
    );
    for (final c in await _repo.search(const CoffeeFilter())) {
      await _repo.deleteCoffee(c.coffee.id!);
    }
    await seed?.call(_repo);
    catalog = await CatalogDatabase.open(
      databaseFactoryFfiNoIsolate,
      p.join(root.path, CatalogDatabase.fileName),
    );
    if (coffees.isNotEmpty) {
      await catalog.replaceAll(
        version: 1,
        coffees: [for (final c in coffees) CatalogCoffee.fromJson(c)!],
        roasters: [CatalogRoaster.fromJson(roasterJson('r1', 'Nomad'))!],
        checkedAt: checkedAt ?? DateTime.now(),
      );
    }
  });
  addTearDown(
    () => tester.runAsync(() async {
      await _repo.close();
      await catalog.close();
    }),
  );
  final sync = CatalogSync(database: catalog, content: _content.client);
  appRouter.go('/lookup');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(_repo),
        sharedPrefsProvider.overrideWithValue(prefs),
        if (backend) catalogSyncProvider.overrideWithValue(sync),
      ],
      child: const RemembrewApp(),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await _settle(tester);
}

/// The names of the Coffee DB results, in order.
List<String> _results(WidgetTester tester) => [
  for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
    if (tile.title case final Row row)
      ((row.children.first as Flexible).child as Text).data!,
];

final _coffees = [
  _coffee('a', 'Kiamabara'),
  _coffee('b', 'Kii AA'),
  _coffee('c', 'Kiambu', verified: false),
];

void main() {
  testWidgets('searches on its own while typing, from two letters', (
    tester,
  ) async {
    await _pumpSearch(tester, coffees: _coffees);
    expect(
      find.text('We search your library and the Coffee DB.'),
      findsOneWidget,
    );
    expect(find.text('Not found? Enter it manually'), findsOneWidget);
    expect(find.byTooltip('Clear'), findsNothing);

    await _type(tester, 'k');
    expect(find.text('Find your coffee'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'ki');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('REMEMBREW COFFEE DB'), findsOneWidget);
    expect(_results(tester), isEmpty);
    await _settle(tester);
    expect(_results(tester), ['Kiamabara', 'Kii AA']);
    expect(find.text('Nomad · Kenya · Washed'), findsNWidgets(2));
    expect(find.byType(VerifiedIcon), findsNWidgets(2));
    expect(find.byType(UnverifiedTag), findsNothing);
    // Everything is in the copy on the phone.
    expect(_content.requests, isEmpty);

    await tester.tap(find.byTooltip('Clear'));
    await _settle(tester);
    expect(find.text('Find your coffee'), findsOneWidget);
    expect(_results(tester), isEmpty);
  });

  testWidgets('a coffee in the library is only in the first section', (
    tester,
  ) async {
    await _pumpSearch(
      tester,
      coffees: _coffees,
      seed: (r) async {
        await r.saveCoffee(
          Coffee(name: 'Kiamabara', roaster: 'Nomad', catalogId: 'a'),
        );
      },
    );
    await _type(tester, 'kia');
    expect(find.text('ALREADY IN MY LIBRARY'), findsOneWidget);
    expect(find.byType(CoffeeCard), findsOneWidget);
    // The verified match is owned: only the unverified one is left to offer.
    expect(_results(tester), ['Kiambu']);
    expect(find.byType(FilterChip), findsNothing);
  });

  testWidgets('unverified coffees come last, once asked for', (tester) async {
    await _pumpSearch(tester, coffees: _coffees);
    await _type(tester, 'ki');
    final chip = find.widgetWithText(FilterChip, 'Include unverified · 1');
    expect(tester.widget<FilterChip>(chip).selected, isFalse);
    await tester.tap(chip);
    await _settle(tester);
    expect(_results(tester), ['Kiamabara', 'Kii AA', 'Kiambu']);
    expect(find.byType(UnverifiedTag), findsOneWidget);
    expect(find.byType(VerifiedIcon), findsNWidgets(2));
  });

  testWidgets('with only unverified coffees they are shown at once', (
    tester,
  ) async {
    await _pumpSearch(tester, coffees: _coffees);
    await _type(tester, 'kiambu');
    expect(find.textContaining('waiting for review'), findsNothing);
    expect(find.byType(UnverifiedTag), findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);
    expect(_results(tester), ['Kiambu']);

    await _type(tester, 'zzz');
    expect(find.text('No results.'), findsOneWidget);
    expect(find.text('Not found? Enter it manually'), findsOneWidget);
  });

  testWidgets('a result opens its sheet, and what was added moves up', (
    tester,
  ) async {
    await _pumpSearch(tester, coffees: _coffees);
    await _type(tester, 'kii');
    await tester.tap(find.text('Kii AA'));
    await _settle(tester);
    expect(find.text('Add to library'), findsOneWidget);

    await tester.runAsync(
      () => _repo.saveCoffee(Coffee(name: 'Kii AA', catalogId: 'b')),
    );
    appRouter.pop();
    await _settle(tester);
    expect(find.byType(CoffeeCard), findsOneWidget);
    expect(_results(tester), isEmpty);
    expect(find.text('No results.'), findsOneWidget);
  });

  testWidgets('the first download says so', (tester) async {
    final answer = Completer<http.Response?>();
    await _pumpSearch(tester, server: (s) => s.answer = (_) => answer.future);
    await tester.enterText(find.byType(TextField), 'ki');
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Getting the coffees for the first time…'),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    answer.complete(http.Response('', 500));
    await _settle(tester);
    expect(find.text('REMEMBREW COFFEE DB'), findsNothing);
    expect(find.text("Couldn't get the coffees."), findsNothing);
    expect(find.text('No connection'), findsNothing);
    expect(find.text('Not found? Enter it manually'), findsOneWidget);
  });

  testWidgets('without a copy and offline, the Coffee DB is not shown', (
    tester,
  ) async {
    await _pumpSearch(
      tester,
      server: (s) =>
          s.answer = (_) async => throw http.ClientException('offline'),
    );
    await _type(tester, 'ki');
    expect(find.text('No connection'), findsOneWidget);
    expect(find.text('REMEMBREW COFFEE DB'), findsNothing);
    expect(find.text('Try again'), findsNothing);
    expect(find.textContaining('Connect to the internet'), findsNothing);
    expect(find.text('Not found? Enter it manually'), findsOneWidget);

    _content
      ..answer = null
      ..publish(1, _coffees);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TextField)),
    );
    await tester.runAsync(
      () => container.read(catalogSyncProvider)!.networkChanged(online: true),
    );
    await _settle(tester);
    expect(find.text('No connection'), findsNothing);
    expect(find.text('REMEMBREW COFFEE DB'), findsOneWidget);
    expect(_results(tester), ['Kiamabara', 'Kii AA']);
  });

  testWidgets(
    'with a copy, only being offline is said; pulling retries',
    (tester) async {
      await _pumpSearch(
        tester,
        coffees: _coffees,
        checkedAt: DateTime(2025, 12, 10, 12),
        server: (s) =>
            s.answer = (_) async => throw http.ClientException('offline'),
      );
      await _type(tester, 'ki');
      expect(find.text('No connection'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off), findsOneWidget);
      expect(find.textContaining('updated'), findsNothing);
      expect(_results(tester), ['Kiamabara', 'Kii AA']);

      Future<void> pull() async {
        await tester.fling(find.byType(TextField), const Offset(0, 400), 1000);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await _settle(tester);
      }

      _content.answer = (_) async => http.Response('', 500);
      await pull();
      // The server answered, so the network is there: the pill says so and goes.
      await tester.pump(OfflineBanner.backFor);
      await tester.pumpAndSettle();
      expect(find.text('Back online'), findsNothing);
      expect(find.text('No connection'), findsNothing);
      expect(find.textContaining('updated'), findsNothing);
      expect(_results(tester), ['Kiamabara', 'Kii AA']);

      _content
        ..answer = null
        ..publish(2, [..._coffees, _coffee('d', 'Kirinyaga')]);
      await pull();
      expect(find.text('No connection'), findsNothing);
      expect(_results(tester), ['Kiamabara', 'Kii AA', 'Kirinyaga']);
    },
  );

  testWidgets('without a backend only the library is searched', (tester) async {
    await _pumpSearch(
      tester,
      backend: false,
      seed: (r) async {
        await r.saveCoffee(Coffee(name: 'Kiamabara'));
      },
    );
    await _type(tester, 'ki');
    expect(find.byType(CoffeeCard), findsOneWidget);
    expect(find.text('REMEMBREW COFFEE DB'), findsNothing);
    expect(find.byType(RefreshIndicator), findsNothing);
  });

  group('filters', () {
    Map<String, Object?> from(String id, String name, String country, String variety) =>
        coffeeJson(
          id,
          name: name,
          extra: {
            'origins': [
              {
                'countryCode': country,
                'varieties': [variety],
              },
            ],
          },
        );

    final coffees = [
      from('a', 'Kiamabara', 'KE', 'SL28'),
      from('b', 'Guji', 'ET', 'Gesha'),
      from('c', 'Huila', 'CO', 'Caturra'),
    ];

    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.byType(FiltersChip));
      await _settle(tester);
    }

    Future<void> chip(WidgetTester tester, String label) async {
      final found = find.widgetWithText(FilterChip, label);
      await tester.scrollUntilVisible(found, 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(found);
      await tester.pump();
    }

    Future<void> apply(WidgetTester tester, int count) async {
      await tester.tap(find.textContaining('Apply $count filter'));
      await _settle(tester);
    }

    testWidgets('the sheet has the sections of the Coffee DB only', (tester) async {
      await _pumpSearch(tester, coffees: coffees);
      await open(tester);
      for (final label in [
        'TYPE',
        'ORIGIN COUNTRY',
        'FLAVOUR FAMILY',
        'PROCESS',
        'VARIETY',
        'BEST FOR',
        'ALTITUDE & SCORE',
        'SCA score',
      ]) {
        await tester.scrollUntilVisible(
          find.text(label),
          200,
          scrollable: find.byType(Scrollable).last,
        );
      }
      for (final label in [
        'ROAST LEVEL',
        'MY TASTING PROFILE',
        'SCORES',
        'My rating',
        'ROASTER / BRAND',
        'PERSONAL',
        'Whole bean',
      ]) {
        expect(find.text(label), findsNothing, reason: label);
      }
    });

    testWidgets('filters alone find coffees, in the library too', (tester) async {
      await _pumpSearch(
        tester,
        coffees: coffees,
        seed: (r) async {
          await r.saveCoffee(Coffee(name: 'Mine', origins: [Origin(countryCode: 'KE')]));
          await r.saveCoffee(Coffee(name: 'Other', origins: [Origin(countryCode: 'PE')]));
        },
      );
      await open(tester);
      await chip(tester, '🇰🇪 Kenya');
      await apply(tester, 1);
      expect(find.text('Filters · 1'), findsOneWidget);
      expect(find.byType(CoffeeCard), findsOneWidget);
      expect(find.text('Mine'), findsOneWidget);
      expect(_results(tester), ['Kiamabara']);
      expect(_content.requests, isEmpty);

      // Text narrows it; one letter does not count yet.
      await _type(tester, 'z');
      expect(_results(tester), ['Kiamabara']);
      await _type(tester, 'zz');
      expect(_results(tester), isEmpty);
      expect(find.text('No results.'), findsOneWidget);
      await _type(tester, '');
      expect(_results(tester), ['Kiamabara']);

      // Reset goes back to the start.
      await open(tester);
      await tester.tap(find.text('Reset'));
      await tester.pump();
      await tester.tap(find.text('Show all'));
      await _settle(tester);
      expect(find.text('Find your coffee'), findsOneWidget);
    });

    testWidgets('any country and any variety can be picked', (tester) async {
      await _pumpSearch(tester, coffees: coffees);
      Future<void> pick(String all, String hint, String text, String tile) async {
        final button = find.widgetWithText(ActionChip, all);
        await tester.scrollUntilVisible(button, 200, scrollable: find.byType(Scrollable).last);
        await tester.tap(button);
        await _settle(tester);
        await tester.enterText(find.widgetWithText(TextField, hint), text);
        await tester.pump();
        await tester.tap(find.widgetWithText(ListTile, tile));
        await _settle(tester);
      }

      await open(tester);
      await pick('All countries…', 'Search country', 'burun', 'Burundi');
      final burundi = find.widgetWithText(FilterChip, '🇧🇮 Burundi');
      expect(tester.widget<FilterChip>(burundi).selected, isTrue);
      await apply(tester, 1);
      expect(find.text('No results.'), findsOneWidget);

      await open(tester);
      await tester.tap(find.widgetWithText(FilterChip, '🇧🇮 Burundi'));
      await tester.pump();
      // Already a chip: it is marked, not added twice.
      await pick('All varieties…', 'Search variety', 'gesh', 'Gesha');
      expect(find.widgetWithText(FilterChip, 'Gesha'), findsOneWidget);
      // One that no coffee has yet.
      await pick('All varieties…', 'Search variety', 'batian', 'Batian');
      expect(find.widgetWithText(FilterChip, 'Batian'), findsOneWidget);
      await apply(tester, 1);
      expect(_results(tester), ['Guji']);
    });

    testWidgets('they are not the library filters', (tester) async {
      await _pumpSearch(tester, coffees: coffees);
      await open(tester);
      await chip(tester, '🇰🇪 Kenya');
      await apply(tester, 1);
      final container = ProviderScope.containerOf(tester.element(find.byType(FiltersChip)));
      expect(container.read(filterProvider).activeCount, 0);

      // Gone with the screen.
      appRouter.go('/library');
      await _settle(tester);
      appRouter.go('/lookup');
      await _settle(tester);
      expect(find.text('Filters · 1'), findsNothing);
    });
  });

  testWidgets('Add coffee offers the Coffee DB', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showAddCoffeeSheet(context),
              child: const Text('Add'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Look it up in the Coffee DB'), findsOneWidget);
    expect(find.text('Your library and the Coffee DB'), findsOneWidget);
  });
}
