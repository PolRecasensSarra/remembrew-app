import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/data/catalog/catalog_sync.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/data/recently_viewed.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/catalog_files.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/catalog/catalog_coffee_screen.dart';
import 'package:remembrew/features/common/widgets.dart';
import 'package:remembrew/features/compare/compare_drawings.dart';
import 'package:remembrew/features/compare/compare_picker.dart';
import 'package:remembrew/features/compare/compare_screen.dart';
import 'package:remembrew/features/detail/coffee_detail_screen.dart';
import 'package:remembrew/features/discover/discover_cards.dart' show countryShapesProvider;
import 'package:remembrew/features/library/coffee_card.dart';
import 'package:remembrew/features/lookup/lookup_screen.dart';
import 'package:remembrew/features/wishlist/wishlist_coffee_screen.dart';
import 'package:remembrew/l10n/l10n.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'catalog/fake_content.dart';
import 'library_harness.dart';

Future<void> _clear(CoffeeRepository repo) async {
  for (final c in await repo.search(const CoffeeFilter())) {
    await repo.deleteCoffee(c.coffee.id!);
  }
}

Future<void> _three(CoffeeRepository repo) async {
  await _clear(repo);
  for (final (name, rating) in [('Alpha', 4.0), ('Bravo', 3.5), ('Charlie', 5.0)]) {
    await repo.saveCoffee(Coffee(name: name, roaster: 'Nomad')..rating = rating);
  }
}

final _noResults = lookupAppLocalizations(const Locale('en')).noResults;

/// The page is tall enough to have all of it on the screen.
const _tall = Size(360, 3000);

/// The ids in the library of the coffees saved by [_open], by name.
final _ids = <String, int>{};

/// The app at [location], with [library] saved in that order (the last one is
/// the newest) and a catalog of [catalog]; null has no catalog at all.
Future<CoffeeRepository> _open(
  WidgetTester tester, {
  required String Function() location,
  List<Coffee> library = const [],
  Map<String, List<Purchase>> bags = const {},
  List<Map<String, Object?>>? catalog = const [],
  Map<String, String> merges = const {},
  Future<void> Function(CoffeeRepository)? seed,
  List<String> seen = const [],
  CoffeeFilter? filter,
  Size size = const Size(360, 780),
  double textScale = 1,
}) async {
  CatalogSync? sync;
  if (catalog != null) {
    final root = Directory.systemTemp.createTempSync('remembrew_compare_');
    addTearDown(() => root.deleteSync(recursive: true));
    sqfliteFfiInit();
    final database = (await tester.runAsync(() async {
      final db = await CatalogDatabase.open(
        databaseFactoryFfiNoIsolate,
        p.join(root.path, CatalogDatabase.fileName),
      );
      await db.replaceAll(
        version: 1,
        coffees: [for (final c in catalog) CatalogCoffee.fromJson(c)!],
        roasters: [CatalogRoaster.fromJson(roasterJson('r1', 'Nomad'))!],
        checkedAt: DateTime.now(),
      );
      if (merges.isNotEmpty) {
        await db.applyPatches([
          CatalogPatch(from: 1, to: 2, removals: [...merges.keys], merges: merges),
        ], checkedAt: DateTime.now());
      }
      return db;
    }))!;
    addTearDown(() => tester.runAsync(database.close));
    sync = CatalogSync(database: database, content: FakeContent().client);
  }
  _ids.clear();
  final repo = await pumpLibrary(
    tester,
    size: size,
    textScale: textScale,
    filter: filter,
    prefs: {RecentlyViewed.key: seen},
    overrides: [
      if (sync != null) catalogSyncProvider.overrideWithValue(sync),
      countryShapesProvider.overrideWith(
        (_) async => {
          for (final code in ['BR', 'CO', 'ET', 'KE', 'PG', 'CD', 'DO'])
            code: (width: 100, height: 80, path: 'M0 0H100V80H0Z'),
        },
      ),
    ],
    seed: (repo) async {
      await _clear(repo);
      final start = DateTime(2026);
      for (final (i, c) in library.indexed) {
        c.createdAt = start.add(Duration(days: i));
        final id = _ids[c.name] = await repo.saveCoffee(c);
        for (final bag in bags[c.name] ?? const <Purchase>[]) {
          await repo.savePurchase(bag..coffeeId = id);
        }
      }
      await seed?.call(repo);
    },
  );
  appRouter.push(location());
  await settle(tester, 12);
  return repo;
}

/// The comparison of two coffees of the library.
Future<void> _compare(
  WidgetTester tester,
  Coffee a,
  Coffee b, {
  Map<String, List<Purchase>> bags = const {},
  Size size = _tall,
  double textScale = 1,
  CoffeeFilter? filter,
}) => _open(
  tester,
  filter: filter,
  library: [a, b],
  bags: bags,
  size: size,
  textScale: textScale,
  location: () => '/compare?a=${_ids[a.name]}&b=${_ids[b.name]}',
);

Finder _inPicker(String text) =>
    find.descendant(of: find.byType(ComparePicker), matching: find.text(text));
Finder _onPage(String text) =>
    find.descendant(of: find.byType(CompareScreen), matching: find.text(text));

/// The names of the rows of the picker and the titles of its groups, from top
/// to bottom.
List<String> _listed(WidgetTester tester, Set<String> known) {
  final found = [
    for (final text in known)
      for (final e in _inPicker(text).evaluate())
        (text, tester.getTopLeft(find.byElementPredicate((x) => x == e)).dy),
  ]..sort((x, y) => x.$2.compareTo(y.$2));
  return [for (final (text, _) in found) text];
}

/// Writes in the search field and waits for its answer.
Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump(LookupScreen.typingPause + const Duration(milliseconds: 10));
  await settle(tester);
}

/// Which side of the page [finder] is on.
bool _isLeft(WidgetTester tester, Finder finder) =>
    tester.getCenter(finder).dx < tester.view.physicalSize.width / 2;

Purchase _bag(int day, {double? price, int? weight, String currency = 'EUR'}) => Purchase(
  coffeeId: 0,
  date: DateTime(2026, 5, day),
  price: price,
  weightG: weight,
  currency: currency,
);

Origin _origin(String code, {int? min, int? max, ProcessMethod? process, String? region}) =>
    Origin(countryCode: code, altitudeMin: min, altitudeMax: max, process: process, region: region);

void main() {
  testWidgets('from a sheet to the comparison, changing a side, and back', (tester) async {
    await pumpLibrary(
      tester,
      seed: _three,
      filter: const CoffeeFilter(shelf: ShelfView.library),
    );
    await tester.tap(find.text('Alpha'));
    await settle(tester);
    await tester.tap(find.text('Compare'));
    await settle(tester);
    final picker = find.byType(ComparePicker);
    Finder inPicker(String text) => find.descendant(of: picker, matching: find.text(text));
    expect(inPicker('Alpha'), findsNothing);
    expect(inPicker('Bravo'), findsOneWidget);

    await tester.tap(inPicker('Bravo'));
    await settle(tester, 12);
    final page = find.byType(CompareScreen);
    Finder onPage(String text) => find.descendant(of: page, matching: find.text(text));
    expect(picker, findsNothing);
    expect(onPage('3.5'), findsOneWidget);

    await tester.tap(onPage('Change').first);
    await settle(tester);
    expect(inPicker('Alpha'), findsNothing);
    expect(inPicker('Bravo'), findsNothing);
    await tester.enterText(find.byType(TextField), 'char');
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);
    await tester.tap(inPicker('Charlie'));
    await settle(tester, 12);
    expect(onPage('5.0'), findsOneWidget);
    expect(onPage('4.0'), findsNothing);

    await tester.tap(find.byTooltip('Back'));
    await settle(tester, 12);
    expect(page, findsNothing);
    expect(find.text('Compare'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('the button of the sheet', () {
    final button = find.widgetWithText(OutlinedButton, 'Compare');

    testWidgets('is in the four sheets', (tester) async {
      await _open(
        tester,
        library: [
          Coffee(name: 'Alpha', roaster: 'Nomad', origins: [_origin('KE')]),
        ],
        catalog: [coffeeJson('k', name: 'Kiamabara')],
        seed: (repo) async {
          await repo.addToWishlist(_ids['Alpha']!);
          await repo.addCatalogToWishlist(
            CatalogEntry(CatalogCoffee.fromJson(coffeeJson('k'))!, roasterName: 'Nomad'),
          );
        },
        location: () => '/coffee/${_ids['Alpha']}',
      );
      final id = _ids['Alpha'];
      for (final (sheet, key) in [
        ('/coffee/$id', '$id'),
        ('/catalog/k', 'k'),
        ('/wishlist/coffee/$id', '$id'),
        ('/wishlist/catalog/k', 'k'),
      ]) {
        appRouter.go('/');
        await settle(tester);
        appRouter.push(sheet);
        await settle(tester, 12);
        expect(button, findsOneWidget, reason: sheet);
        await tester.tap(button);
        await settle(tester, 12);
        expect(tester.widget<ComparePicker>(find.byType(ComparePicker)).a, key, reason: sheet);
      }
    });

    testWidgets('is not in the sheet the form opens', (tester) async {
      await _open(
        tester,
        catalog: [coffeeJson('k', name: 'Kiamabara')],
        location: () => '/settings',
      );
      Navigator.of(tester.element(find.byType(Scaffold).last)).push(
        MaterialPageRoute<void>(
          builder: (_) => CatalogCoffeeScreen(catalogId: 'k', onUse: () {}),
        ),
      );
      await settle(tester, 12);
      expect(find.text('Use this one'), findsOneWidget);
      expect(find.text('Compare'), findsNothing);
      // The pause before it counts as seen.
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('is alone when there is no origin', (tester) async {
      await _open(
        tester,
        library: [Coffee(name: 'Alpha', roaster: 'Nomad')],
        location: () => '/coffee/${_ids['Alpha']}',
      );
      expect(button, findsOneWidget);
      expect(tester.getTopLeft(button).dx, 20);
    });

    testWidgets('fits a narrow phone with large text and a long origin', (tester) async {
      await _open(
        tester,
        library: [
          Coffee(
            name: 'Alpha',
            roaster: 'Nomad',
            origins: [_origin('CD'), _origin('PG'), _origin('KE')],
          ),
        ],
        size: const Size(320, 780),
        textScale: 2,
        // Only the sheet is measured, not the library under it.
        filter: const CoffeeFilter(minRating: 5),
        location: () => '/wishlist/coffee/${_ids['Alpha']}',
      );
      await tester.scrollUntilVisible(
        button,
        100,
        scrollable: find
            .descendant(of: find.byType(WishlistCoffeeScreen), matching: find.byType(Scrollable))
            .first,
      );
      expect(tester.getTopRight(button).dx, lessThanOrEqualTo(300));
      expect(tester.takeException(), isNull);
    });
  });

  group('the picker', () {
    testWidgets('has three groups in order, each coffee once', (tester) async {
      await _open(
        tester,
        size: const Size(360, 1600),
        library: [
          Coffee(name: 'Alpha', roaster: 'Nomad'),
          Coffee(name: 'Bravo', roaster: 'Nomad'),
          Coffee(name: 'Charlie', roaster: 'Nomad', catalogId: 'c1'),
          Coffee(name: 'Delta', roaster: 'Nomad'),
        ],
        catalog: [
          coffeeJson('c1', name: 'Charlie'),
          for (var i = 2; i <= 5; i++) coffeeJson('c$i', name: 'Seen $i'),
          coffeeJson('w', name: 'Wished'),
        ],
        seen: ['c2', 'c1', 'c3', 'c4', 'c5'],
        seed: (repo) async {
          await repo.addCatalogToWishlist(
            CatalogEntry(
              CatalogCoffee.fromJson(coffeeJson('w', name: 'Wished'))!,
              roasterName: 'Nomad',
            ),
            addedAt: DateTime(2026, 2),
          );
          await repo.addToWishlist(_ids['Bravo']!, addedAt: DateTime(2026, 3));
        },
        location: () => '/compare-with?a=${_ids['Alpha']}',
      );
      const titles = ['RECENTLY VIEWED', 'WISHLIST', 'LIBRARY'];
      expect(
        _listed(tester, {
          ...titles,
          'Alpha',
          'Bravo',
          'Charlie',
          'Delta',
          'Wished',
          for (var i = 2; i <= 5; i++) 'Seen $i',
        }),
        [
          titles[0],
          'Seen 2',
          'Charlie',
          'Seen 3',
          titles[1],
          'Bravo',
          'Wished',
          titles[2],
          'Delta',
        ],
      );
      // The keyboard waits for a tap.
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('a coffee seen before it was merged is the one of the library', (tester) async {
      await _open(
        tester,
        library: [
          Coffee(name: 'Alpha', roaster: 'Nomad'),
          Coffee(name: 'Mine', roaster: 'Nomad', catalogId: 'new'),
        ],
        catalog: [
          coffeeJson('old', name: 'Old'),
          coffeeJson('new', name: 'New'),
        ],
        merges: {'old': 'new'},
        seen: ['old', 'new'],
        location: () => '/compare-with?a=${_ids['Alpha']}',
      );
      expect(_inPicker('RECENTLY VIEWED'), findsOneWidget);
      expect(_inPicker('Mine'), findsOneWidget);
      expect(_inPicker('New'), findsNothing);
      expect(_inPicker('LIBRARY'), findsNothing);
    });

    testWidgets('does not offer the coffee of the sheet', (tester) async {
      await _open(
        tester,
        catalog: [
          coffeeJson('a', name: 'Here'),
          coffeeJson('b', name: 'Other'),
        ],
        seen: ['a', 'b'],
        seed: (repo) => repo.addCatalogToWishlist(
          CatalogEntry(
            CatalogCoffee.fromJson(coffeeJson('a', name: 'Here'))!,
            roasterName: 'Nomad',
          ),
        ),
        location: () => '/compare-with?a=a',
      );
      expect(_inPicker('Other'), findsOneWidget);
      expect(_inPicker('Here'), findsNothing);
      expect(_inPicker('WISHLIST'), findsNothing);
      await _type(tester, 'here');
      expect(_inPicker('Here'), findsNothing);
      expect(_inPicker(_noResults), findsOneWidget);
    });

    testWidgets('offers the whole library, whatever its filters', (tester) async {
      await _open(
        tester,
        library: [
          for (final name in ['Alpha', 'Bravo', 'Charlie']) Coffee(name: name, roaster: 'Nomad'),
        ],
        filter: const CoffeeFilter(shelf: ShelfView.atHome, minRating: 5),
        location: () => '/compare-with?a=${_ids['Alpha']}',
      );
      expect(_inPicker('Bravo'), findsOneWidget);
      expect(_inPicker('Charlie'), findsOneWidget);
    });

    testWidgets('searches the library and then the catalog', (tester) async {
      await _open(
        tester,
        library: [
          Coffee(name: 'Alpha', roaster: 'Nomad'),
          Coffee(name: 'Kiam mine', roaster: 'Nomad', catalogId: 'k1'),
        ],
        catalog: [
          coffeeJson('k1', name: 'Kiam one'),
          coffeeJson('k2', name: 'Kiam alone', verified: false),
          coffeeJson('k3', name: 'Kiam zero'),
        ],
        location: () => '/compare-with?a=${_ids['Alpha']}',
      );
      const known = {
        'LIBRARY',
        'REMEMBREW CATALOG',
        'Alpha',
        'Kiam mine',
        'Kiam one',
        'Kiam alone',
        'Kiam zero',
      };
      const all = ['LIBRARY', 'Kiam mine'];
      expect(_listed(tester, known), all);
      await _type(tester, 'z');
      expect(_listed(tester, known), all);
      await _type(tester, 'ki');
      expect(_listed(tester, known), [...all, 'REMEMBREW CATALOG', 'Kiam zero', 'Kiam alone']);
      await _type(tester, 'nothing like it');
      expect(_listed(tester, known), isEmpty);
      expect(_inPicker(_noResults), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await settle(tester);
      expect(_listed(tester, known), all);
      expect(_inPicker(_noResults), findsNothing);
    });

    testWidgets('works without a catalog', (tester) async {
      await _open(
        tester,
        catalog: null,
        library: [
          for (final name in ['Alpha', 'Bravo', 'Charlie']) Coffee(name: name, roaster: 'Nomad'),
        ],
        seen: ['gone'],
        location: () => '/compare-with?a=${_ids['Alpha']}',
      );
      expect(_inPicker('Bravo'), findsOneWidget);
      await _type(tester, 'char');
      expect(_inPicker('Bravo'), findsNothing);
      await tester.tap(_inPicker('Charlie'));
      await settle(tester, 12);
      expect(_onPage('Charlie'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('the comparison', () {
    testWidgets('a coffee of the catalog in the library has its rating', (tester) async {
      await _open(
        tester,
        size: _tall,
        library: [Coffee(name: 'Mine', roaster: 'Nomad', catalogId: 'a', rating: 4.5)],
        catalog: [
          coffeeJson('a', name: 'Theirs'),
          coffeeJson('b', name: 'Other'),
        ],
        location: () => '/compare?a=a&b=b',
      );
      expect(_onPage('Mine'), findsWidgets);
      expect(_onPage('Theirs'), findsNothing);
      expect(_onPage('4.5'), findsOneWidget);
    });

    testWidgets('one deleted from the catalog comes from the Wishlist', (tester) async {
      await _open(
        tester,
        size: _tall,
        catalog: [coffeeJson('b', name: 'Other')],
        seed: (repo) => repo.addCatalogToWishlist(
          CatalogEntry(
            CatalogCoffee.fromJson(coffeeJson('gone', name: 'Deleted'))!,
            roasterName: 'Nomad',
          ),
        ),
        location: () => '/compare?a=gone&b=b',
      );
      expect(_onPage('Deleted'), findsWidgets);
      expect(_onPage('Other'), findsWidgets);
    });

    for (final gone in ['999', 'gone']) {
      testWidgets('$gone is not found, and Back works', (tester) async {
        await _open(
          tester,
          library: [Coffee(name: 'Alpha', roaster: 'Nomad')],
          filter: const CoffeeFilter(shelf: ShelfView.library),
          location: () => '/compare?a=${_ids['Alpha']}&b=$gone',
        );
        expect(_onPage('Coffee not found'), findsOneWidget);
        await tester.tap(find.byTooltip('Back'));
        await settle(tester, 12);
        expect(find.byType(CompareScreen), findsNothing);
        expect(find.byType(CoffeeCard), findsOneWidget);
      });
    }

    testWidgets('Change changes only its side', (tester) async {
      await _open(
        tester,
        library: [
          for (final name in ['Alpha', 'Bravo', 'Charlie', 'Delta'])
            Coffee(name: name, roaster: 'Nomad'),
        ],
        location: () => '/compare?a=${_ids['Alpha']}&b=${_ids['Bravo']}',
      );
      void sides(String left, String right) {
        expect(find.byType(ComparePicker), findsNothing);
        expect(_isLeft(tester, _onPage(left)), isTrue);
        expect(_isLeft(tester, _onPage(right)), isFalse);
      }

      sides('Alpha', 'Bravo');
      await tester.tap(_onPage('Change').first);
      await settle(tester, 12);
      expect(_inPicker('Alpha'), findsNothing);
      expect(_inPicker('Bravo'), findsNothing);
      await tester.tap(_inPicker('Charlie'));
      await settle(tester, 12);
      sides('Charlie', 'Bravo');
      expect(_onPage('Alpha'), findsNothing);

      await tester.tap(_onPage('Change').last);
      await settle(tester, 12);
      await tester.tap(_inPicker('Delta'));
      await settle(tester, 12);
      sides('Charlie', 'Delta');
      expect(_onPage('Bravo'), findsNothing);

      await tester.tap(_onPage('Change').first);
      await settle(tester, 12);
      await tester.pageBack();
      await settle(tester, 12);
      sides('Charlie', 'Delta');
    });

    testWidgets('what only one has is a dash on the other; what none has is out', (tester) async {
      await _compare(
        tester,
        Coffee(name: 'Alpha', roaster: 'Nomad', rating: 4, acidity: 3),
        Coffee(name: 'Bravo', roaster: 'Nomad'),
      );
      expect(_onPage('My rating'), findsOneWidget);
      expect(_onPage('Acidity'), findsOneWidget);
      // One of the rating and one of the acidity, both on the right.
      expect(_onPage('–'), findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        expect(_isLeft(tester, _onPage('–').at(i)), isFalse);
      }
      for (final title in [
        'Body',
        'Tasting notes',
        'Recommended for',
        'Roast',
        'Origin',
        'Altitude',
        'Process',
        'Variety',
        'Species',
        'Caffeine',
        'SCA score',
        'Price',
      ]) {
        expect(_onPage(title), findsNothing, reason: title);
      }
    });

    testWidgets('the notes both have come first, on the same line', (tester) async {
      await _compare(
        tester,
        Coffee(name: 'Alpha', roasterNotes: ['Honey', 'Lemon', 'Blackberry']),
        Coffee(name: 'Bravo', roasterNotes: ['Mora', 'Caramel', 'llimona']),
      );
      for (final note in ['Lemon', 'Blackberry']) {
        final both = _onPage(note);
        expect(both, findsNWidgets(2), reason: note);
        expect(tester.getCenter(both.first).dy, tester.getCenter(both.last).dy);
        expect(tester.getCenter(both.first).dy, lessThan(tester.getCenter(_onPage('Honey')).dy));
        expect(tester.getCenter(both.last).dy, lessThan(tester.getCenter(_onPage('Caramel')).dy));
      }
    });

    testWidgets('five notes at most, and each one once', (tester) async {
      const seven = ['One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven'];
      await _compare(
        tester,
        Coffee(name: 'Alpha', roasterNotes: seven),
        Coffee(name: 'Bravo', roasterNotes: ['Blackberry', 'Mora', 'BLACKBERRY']),
      );
      for (final (i, note) in seven.indexed) {
        expect(_onPage(note), i < 5 ? findsOneWidget : findsNothing, reason: note);
      }
      expect(_onPage('Blackberry'), findsOneWidget);
    });

    testWidgets('omni is Espresso and Filter', (tester) async {
      await _compare(
        tester,
        Coffee(name: 'Alpha', bestFor: {BrewTarget.omni}),
        Coffee(name: 'Bravo', bestFor: {BrewTarget.omni, BrewTarget.espresso}),
      );
      expect(_onPage('Espresso'), findsNWidgets(2));
      expect(_onPage('Filter'), findsNWidgets(2));
      expect(_onPage('Omni'), findsNothing);
    });

    for (final (a, b) in [(true, false), (false, true), (true, true), (false, false)]) {
      testWidgets('caffeine, decaf: $a and $b', (tester) async {
        await _compare(
          tester,
          Coffee(name: 'Alpha', isDecaf: a),
          Coffee(name: 'Bravo', isDecaf: b),
        );
        expect(_onPage('Caffeine'), a == b ? findsNothing : findsOneWidget);
        if (a == b) return;
        expect(_isLeft(tester, _onPage('Decaf')), a);
        expect(_isLeft(tester, _onPage('With caffeine')), b);
      });
    }

    testWidgets('the price is of the last bag with price and weight', (tester) async {
      await _compare(
        tester,
        Coffee(name: 'Alpha'),
        Coffee(name: 'Bravo'),
        bags: {
          'Alpha': [
            _bag(1, price: 5, weight: 250),
            _bag(2, price: 12.9, weight: 250),
            _bag(3, weight: 250),
          ],
          'Bravo': [_bag(1, price: 20, weight: 500, currency: 'USD')],
        },
      );
      expect(_onPage('€51.60 /kg'), findsOneWidget);
      expect(_onPage('€12.90 · 250 g'), findsOneWidget);
      expect(_onPage(r'$40.00 /kg'), findsOneWidget);
      expect(_onPage(r'$20.00 · 500 g'), findsOneWidget);
    });

    testWidgets('without the weight there is no price', (tester) async {
      await _compare(
        tester,
        Coffee(name: 'Alpha'),
        Coffee(name: 'Bravo'),
        bags: {
          'Alpha': [_bag(1, price: 10, weight: 250)],
          'Bravo': [_bag(1, price: 10)],
        },
      );
      expect(_onPage('€40.00 /kg'), findsOneWidget);
      expect(_onPage('–'), findsOneWidget);
      expect(_isLeft(tester, _onPage('–')), isFalse);
    });

    testWidgets('altitude: a range, and the widest of a blend', (tester) async {
      await _compare(
        tester,
        Coffee(name: 'Alpha', origins: [_origin('KE', min: 1800, max: 2100)]),
        Coffee(
          name: 'Bravo',
          origins: [_origin('BR', min: 900, max: 1100), _origin('ET', min: 1500, max: 2000)],
        ),
      );
      expect(_onPage('1800–2100 m'), findsOneWidget);
      expect(_onPage('900–2000 m'), findsOneWidget);
    });

    testWidgets('altitude: one value, and 0 m does not fail', (tester) async {
      await _compare(
        tester,
        Coffee(name: 'Alpha', origins: [_origin('KE', min: 1700)]),
        Coffee(name: 'Bravo', origins: [_origin('BR', min: 0, max: 0)]),
      );
      expect(_onPage('1700 m'), findsOneWidget);
      expect(_onPage('–'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('altitude: 0 m on both has no card', (tester) async {
      await _compare(
        tester,
        Coffee(name: 'Alpha', origins: [_origin('KE', min: 0)]),
        Coffee(name: 'Bravo', origins: [_origin('BR', max: 0)]),
      );
      expect(_onPage('Altitude'), findsNothing);
      expect(
        find.byWidgetPredicate((w) => w is CustomPaint && w.painter is AltitudePeaks),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the process Other is as not knowing it', (tester) async {
      await _compare(
        tester,
        Coffee(
          name: 'Alpha',
          origins: [_origin('KE', process: ProcessMethod.other)],
        ),
        Coffee(
          name: 'Bravo',
          origins: [_origin('BR', process: ProcessMethod.other)],
        ),
      );
      expect(_onPage('Origin'), findsOneWidget);
      expect(_onPage('Process'), findsNothing);
    });

    testWidgets('a blend: two shapes, every country and no regions', (tester) async {
      await _compare(
        tester,
        Coffee(
          name: 'Alpha',
          composition: Composition.blend,
          origins: [
            _origin('BR', region: 'Cerrado'),
            _origin('CO', region: 'Huila'),
            _origin('ET', region: 'Guji'),
          ],
        ),
        Coffee(name: 'Bravo'),
      );
      expect(_onPage('Brazil · Colombia · Ethiopia'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(CompareScreen), matching: find.byType(SvgPicture)),
        findsNWidgets(2),
      );
      expect(find.textContaining('Huila'), findsNothing);
    });

    testWidgets('the head becomes a strip with both names', (tester) async {
      Coffee full(String name) => Coffee(
        name: name,
        roaster: 'Nomad',
        rating: 4,
        acidity: 3,
        body: 3,
        sweetness: 3,
        roasterNotes: ['Honey', 'Lemon', 'Caramel'],
        roastLevel: RoastLevel.medium,
        bestFor: {BrewTarget.espresso},
        origins: [_origin('KE', min: 1800)],
      );
      await _compare(tester, full('Alpha'), full('Bravo'), size: const Size(360, 780));
      final change = [
        tester.getCenter(_onPage('Change').first),
        tester.getCenter(_onPage('Change').last),
      ];
      await tester.drag(
        find.descendant(of: find.byType(CompareScreen), matching: find.byType(CustomScrollView)),
        const Offset(0, -500),
      );
      await settle(tester);
      final head = find.ancestor(of: find.byTooltip('Back'), matching: find.byType(Stack)).first;
      expect(tester.getSize(head).height, 60);
      for (final (name, left) in [('Alpha', true), ('Bravo', false)]) {
        // The one of the strip, painted over the large one.
        final small = _onPage(name).last;
        expect(tester.getRect(head).contains(tester.getCenter(small)), isTrue);
        expect(_isLeft(tester, small), left);
      }
      for (final at in [...change, for (var x = 60.0; x < 360; x += 40) Offset(x, 30)]) {
        await tester.tapAt(at);
        await settle(tester, 2);
        expect(find.byType(ComparePicker), findsNothing);
      }
    });

    testWidgets('the photos and the names open nothing', (tester) async {
      await _compare(
        tester,
        Coffee(name: 'Alpha', roaster: 'Nomad'),
        Coffee(name: 'Bravo', roaster: 'Nomad'),
      );
      final photos = find.descendant(
        of: find.byType(CompareScreen),
        matching: find.byType(CoffeeThumb),
      );
      expect(photos, findsNWidgets(2));
      for (final target in [photos.first, photos.last, _onPage('Alpha'), _onPage('Bravo')]) {
        await tester.tapAt(tester.getCenter(target));
        await settle(tester, 2);
      }
      expect(find.byType(CompareScreen), findsOneWidget);
      expect(find.byType(ComparePicker), findsNothing);
    });

    for (final language in ['en', 'ca', 'es']) {
      for (final brightness in Brightness.values) {
        testWidgets('fits a narrow phone with large text: $language ${brightness.name}', (
          tester,
        ) async {
          tester.platformDispatcher.localesTestValue = [Locale(language)];
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          Coffee full(String name) => Coffee(
            name: name,
            roaster: 'Cafès de la Vall de Sant Esteve Torradors Artesans',
            rating: 4.5,
            acidity: 1,
            body: 2,
            sweetness: 3,
            bitterness: 4,
            aftertaste: 5,
            roasterNotes: ['Blackberry', 'Milk chocolate', 'Orange blossom', 'Honey', 'Lemon'],
            bestFor: BrewTarget.values.toSet(),
            roastLevel: RoastLevel.mediumDark,
            species: Species.arabica,
            isDecaf: name.startsWith('Finca'),
            scaScore: 87.25,
            composition: Composition.blend,
            origins: [
              Origin(
                countryCode: 'PG',
                region: 'Eastern Highlands',
                altitudeMin: 1800,
                altitudeMax: 2100,
                varieties: ['Bourbon', 'Typica', 'Caturra'],
                process: ProcessMethod.washed,
              ),
              _origin('CD', process: ProcessMethod.natural),
              _origin('DO'),
            ],
          );
          const a = 'Finca La Esperanza Gesha Natural Anaeròbic Edició Limitada';
          const b = 'Hacienda Nuestra Señora de la Candelaria Pacamara';
          await _compare(
            tester,
            full(a),
            full(b),
            bags: {
              a: [_bag(1, price: 1234.5, weight: 250)],
              b: [_bag(1, price: 99.95, weight: 1000, currency: 'USD')],
            },
            size: const Size(320, 6000),
            textScale: 2,
            // Only the comparison is measured, not the library under it.
            filter: const CoffeeFilter(minRating: 5),
          );
          expect(l10n.localeName, language);
          expect(Theme.of(tester.element(_onPage(l10n.price))).brightness, brightness);
          expect(_onPage(l10n.price), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  testWidgets('in the library, holding a card picks nothing and a tap opens it', (tester) async {
    await pumpLibrary(
      tester,
      seed: _three,
      filter: const CoffeeFilter(shelf: ShelfView.library),
    );
    final hold = await tester.startGesture(tester.getCenter(find.text('Alpha')));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(find.byType(CoffeeCard), findsNWidgets(3));
    expect(find.byIcon(Icons.check_circle), findsNothing);
    expect(find.byIcon(Icons.radio_button_unchecked), findsNothing);
    expect(find.byIcon(Icons.compare_arrows), findsNothing);
    expect(find.byType(CoffeeDetailScreen), findsNothing);
    // Letting go is a tap.
    await hold.up();
    await settle(tester, 12);
    expect(find.byType(CoffeeDetailScreen), findsOneWidget);
    await tester.pageBack();
    await settle(tester, 12);
    expect(find.byType(CoffeeDetailScreen), findsNothing);
    await tester.tap(find.text('Alpha'));
    await settle(tester);
    expect(find.byType(CoffeeDetailScreen), findsOneWidget);
  });
}
