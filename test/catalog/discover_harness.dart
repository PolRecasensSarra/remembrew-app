import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/data/catalog/catalog_photos.dart';
import 'package:remembrew/data/catalog/catalog_sync.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/data/recently_viewed.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fake_content.dart';

/// A coffee of the Coffee DB with what the filters look at.
Map<String, Object?> filterCoffee(
  String id,
  String name, {
  String country = 'KE',
  String? process = 'washed',
  String roaster = 'r1',
  bool verified = true,
  bool photo = true,
  List<String> varieties = const [],
  List<String> bestFor = const [],
  List<String> notes = const [],
  int? altitudeMin,
  int? altitudeMax,
  double? sca,
  bool decaf = false,
  bool specialty = true,
  bool blend = false,
}) => coffeeJson(
  id,
  name: name,
  roaster: roaster,
  verified: verified,
  extra: {
    'origins': [
      {
        'countryCode': country,
        'process': ?process,
        'varieties': varieties,
        'altitudeMin': ?altitudeMin,
        'altitudeMax': ?altitudeMax,
      },
    ],
    'bestFor': bestFor,
    'roasterNotes': notes,
    'scaScore': sca,
    'isDecaf': decaf,
    'isSpecialty': specialty,
    'composition': blend ? 'blend' : 'singleOrigin',
    'photo': verified && photo
        ? {'front': '/img/$id/front.webp', 'thumb': '/img/$id/thumb.webp'}
        : null,
  },
);

/// The whole app, to take pictures of it.
final harnessBoundary = GlobalKey();

/// What the harness left behind, to look at the library and the router.
class DiscoverHarness {
  DiscoverHarness(this.repo, this.catalog);
  final CoffeeRepository repo;
  final CatalogDatabase catalog;
}

/// The app on Discover with these coffees, on a screen of [size] logical pixels
/// (one pixel per logical one) and a status bar of [statusBar].
Future<DiscoverHarness> pumpDiscover(
  WidgetTester tester,
  List<Map<String, Object?>> coffees, {
  Size size = const Size(360, 780),
  double statusBar = 28,
  double textScale = 1,
  Future<void> Function(CoffeeRepository)? seed,
  List<Map<String, Object?>>? roasters,
  CatalogPhotos? photos,
  Brightness brightness = Brightness.light,
  List<String> recent = const [],
  List<String> popular = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(top: statusBar);
  tester.view.viewPadding = FakeViewPadding(top: statusBar);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  addTearDown(tester.view.reset);
  // What it keeps belongs to the clock of this test: the next one would wait for it forever.
  addTearDown(rootBundle.clear);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  SharedPreferences.setMockInitialValues({RecentlyViewed.key: recent});
  final prefs = await SharedPreferences.getInstance();
  sqfliteFfiInit();
  final root = Directory.systemTemp.createTempSync('remembrew_discover_h_');
  addTearDown(() => root.deleteSync(recursive: true));
  final content = FakeContent();
  late CatalogDatabase catalog;
  late CoffeeRepository repo;
  await tester.runAsync(() async {
    repo = CoffeeRepository(
      await AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath),
    );
    for (final c in await repo.search(const CoffeeFilter())) {
      await repo.deleteCoffee(c.coffee.id!);
    }
    await seed?.call(repo);
    catalog = await CatalogDatabase.open(
      databaseFactoryFfiNoIsolate,
      p.join(root.path, CatalogDatabase.fileName),
    );
    await catalog.replaceAll(
      version: 1,
      coffees: [for (final c in coffees) CatalogCoffee.fromJson(c)!],
      roasters: roasters == null
          ? [
              CatalogRoaster.fromJson(roasterJson('r1', 'Nomad'))!,
              CatalogRoaster.fromJson(roasterJson('r2', 'Alpha'))!,
              CatalogRoaster.fromJson(roasterJson('r3', 'Zed'))!,
            ]
          : [for (final r in roasters) CatalogRoaster.fromJson(r)!],
      checkedAt: DateTime.now(),
    );
    if (popular.isNotEmpty) await catalog.setPopular(popular);
  });
  addTearDown(
    () => tester.runAsync(() async {
      await repo.close();
      await catalog.close();
    }),
  );
  final sync = CatalogSync(database: catalog, content: content.client);
  appRouter.go('/discover');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        sharedPrefsProvider.overrideWithValue(prefs),
        catalogSyncProvider.overrideWithValue(sync),
        if (photos != null) catalogPhotosProvider.overrideWithValue(photos),
      ],
      child: RepaintBoundary(key: harnessBoundary, child: const RemembrewApp()),
    ),
  );
  await settle(tester);
  return DiscoverHarness(repo, catalog);
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await settle(tester);
}

String get appLocation => appRouter.routerDelegate.currentConfiguration.last.matchedLocation;

/// Touches the card of a country in the Origins row of Discover, scrolling to it first. [first] is
/// the first card of the row.
Future<void> tapOrigin(WidgetTester tester, String code, {String first = 'CO'}) async {
  final start = find.byKey(ValueKey('origin-$first'));
  await tester.scrollUntilVisible(start, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(start);
  await tester.pump();
  final target = find.byKey(ValueKey('origin-$code'));
  if (target.evaluate().isEmpty) {
    final row = find.ancestor(of: start, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(target, 100, scrollable: row);
  }
  await tester.ensureVisible(target);
  await tester.pump();
  await tapAndSettle(tester, target);
}
