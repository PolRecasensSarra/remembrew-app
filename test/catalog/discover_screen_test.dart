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
import 'package:remembrew/data/recently_viewed.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/catalog/catalog_coffee_screen.dart';
import 'package:remembrew/features/common/widgets.dart';
import 'package:remembrew/features/discover/discover_cards.dart';
import 'package:remembrew/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fake_content.dart';

late FakeContent _content;
late CoffeeRepository _repo;

Map<String, Object?> _coffee(
  String id,
  String name, {
  String country = 'KE',
  String process = 'washed',
  String roaster = 'r1',
  bool verified = true,
  bool photo = true,
  List<String> bestFor = const [],
  List<String> notes = const [],
}) => coffeeJson(
  id,
  name: name,
  roaster: roaster,
  verified: verified,
  extra: {
    'origins': [
      {'countryCode': country, 'process': process, 'varieties': <String>[]},
    ],
    'bestFor': bestFor,
    'roasterNotes': notes,
    'photo': verified && photo
        ? {'front': '/img/$id/front.webp', 'thumb': '/img/$id/thumb.webp'}
        : null,
  },
);

/// The app on Discover. With no [coffees] there is no copy of the Coffee DB.
Future<void> _pump(
  WidgetTester tester, {
  List<Map<String, Object?>> coffees = const [],
  List<String>? popular,
  List<String>? viewed,
  bool backend = true,
  Future<void> Function(CoffeeRepository)? seed,
  void Function(FakeContent)? server,
  Size size = const Size(500, 1400),
  DateTime? checkedAt,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({RecentlyViewed.key: ?viewed});
  final prefs = await SharedPreferences.getInstance();
  sqfliteFfiInit();
  final root = Directory.systemTemp.createTempSync('remembrew_discover_');
  addTearDown(() => root.deleteSync(recursive: true));
  _content = FakeContent();
  server?.call(_content);
  late CatalogDatabase catalog;
  await tester.runAsync(() async {
    _repo = CoffeeRepository(await AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath));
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
        roasters: [
          CatalogRoaster.fromJson(roasterJson('r1', 'Nomad'))!,
          CatalogRoaster.fromJson(roasterJson('r2', 'Alpha'))!,
          CatalogRoaster.fromJson(roasterJson('r3', 'Zed'))!,
        ],
        checkedAt: checkedAt ?? DateTime.now(),
      );
      if (popular != null) await catalog.setPopular(popular);
    }
  });
  addTearDown(
    () => tester.runAsync(() async {
      await _repo.close();
      await catalog.close();
    }),
  );
  final sync = CatalogSync(database: catalog, content: _content.client);
  appRouter.go('/discover');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(_repo),
        sharedPrefsProvider.overrideWithValue(prefs),
        wrappedClockProvider.overrideWithValue(() => DateTime(2026, 11, 15)),
        if (backend) catalogSyncProvider.overrideWithValue(sync),
      ],
      child: const RemembrewApp(),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

String get _location => appRouter.routerDelegate.currentConfiguration.last.matchedLocation;

/// The names of the result cards on screen, in order (rows, then left to right).
List<String> _tiles(WidgetTester tester) {
  final cards = find
      .byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('result-'),
      )
      .evaluate()
      .map((e) => e.widget)
      .toList();
  Offset at(Widget w) => tester.getTopLeft(find.byWidget(w));
  cards.sort((a, b) {
    final dy = at(a).dy.compareTo(at(b).dy);
    return dy != 0 ? dy : at(a).dx.compareTo(at(b).dx);
  });
  return [
    for (final c in cards)
      (tester.widget<Text>(find.descendant(of: find.byWidget(c), matching: find.byType(Text)).first)).data!,
  ];
}

Finder _pill(String group, String value) => find.byKey(ValueKey('active-$group-$value'));

List<String> _pills(WidgetTester tester) => [
  for (final e in find
      .byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('active-'),
      )
      .evaluate())
    (e.widget.key! as ValueKey<String>).value,
];

Finder get _filtersButton => find.byKey(const ValueKey('discover-filters'));

double _top(WidgetTester tester, String text) => tester.getTopLeft(find.text(text)).dy;

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await _settle(tester);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await _settle(tester);
}

Finder _inBar(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

/// Enough for every row: four with a photo, so For you has its three.
final _basic = [
  _coffee('a', 'Kiamabara', bestFor: ['espresso'], notes: ['berry']),
  _coffee('b', 'Kii AA', bestFor: ['filter'], notes: ['berry']),
  _coffee('c', 'Kiambu', roaster: 'r2'),
  _coffee('d', 'Karatina', roaster: 'r2', country: 'ET'),
  _coffee('e', 'Gachatha', roaster: 'r3'),
];

Future<void> _mine(CoffeeRepository r) async {
  await r.saveCoffee(
    Coffee(name: 'Mine', roaster: 'Nomad', origins: [Origin(countryCode: 'KE')], isFavorite: true),
  );
}

void main() {
  testWidgets('five tabs, and Discover has its title and its search field', (tester) async {
    await _pump(tester, coffees: _basic);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      [for (final d in bar.destinations) (d as NavigationDestination).label],
      ['Coffees', 'Discover', 'Wishlist', 'Recipes', 'You'],
    );
    await _tap(tester, _inBar('Wishlist'));
    await _tap(tester, _inBar('Discover'));
    expect(find.widgetWithText(AppBar, 'Discover'), findsOneWidget);
    expect(find.text('Coffees, roasters, origins'), findsOneWidget);
  });

  testWidgets('the rows come in order, and each one only with coffees', (tester) async {
    await _pump(
      tester,
      coffees: [
        ..._basic,
        _coffee('np', 'No photo', photo: false, roaster: 'r3'),
      ],
      popular: ['a', 'b', 'np'],
      viewed: ['np', 'a'],
      seed: _mine,
      size: const Size(500, 2600),
    );
    final titles = [
      'For you',
      'Recently viewed',
      'Popular',
      'New',
      'Roasters',
      'Origins',
      'Brew method',
    ];
    final tops = [for (final t in titles) _top(tester, t)];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.text('See all'), findsNWidgets(2));
    // The coffee without a photo is not Popular; it is in Recently viewed, with its drawing.
    expect(find.byKey(const ValueKey('bag-np')), findsOneWidget);
  });

  testWidgets('without a library there is no For you; without popular, no Popular', (tester) async {
    await _pump(tester, coffees: _basic, size: const Size(500, 2600));
    expect(find.text('For you'), findsNothing);
    expect(find.text('Popular'), findsNothing);
    expect(find.text('Recently viewed'), findsNothing);
    expect(find.text('New'), findsOneWidget);
  });

  testWidgets('Roasters: See all lists them by name, one comes back as a filter, back goes back', (
    tester,
  ) async {
    await _pump(tester, coffees: _basic, size: const Size(500, 2600));
    final all = find.widgetWithText(TextButton, 'See all');
    await _tap(tester, all.first);
    expect(_location, '/discover/roasters');
    expect(find.widgetWithText(AppBar, 'Roasters'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(_top(tester, 'Alpha') < _top(tester, 'Nomad'), isTrue);
    expect(_top(tester, 'Nomad') < _top(tester, 'Zed'), isTrue);

    await _tap(tester, find.text('Alpha'));
    expect(_location, '/discover');
    expect(_pills(tester), ['active-roaster-r2']);
    expect(find.descendant(of: _pill('roaster', 'r2'), matching: find.text('Alpha')), findsOneWidget);
    expect(find.text('2 coffees'), findsOneWidget);
    expect(_tiles(tester), ['Karatina', 'Kiambu']);
    expect(find.byType(NavigationBar), findsOneWidget);

    // Back goes to the rows.
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(_location, '/discover');
    expect(_pills(tester), isEmpty);
    expect(find.text('New'), findsOneWidget);
  });

  testWidgets('a roaster card puts its filter without opening another page', (tester) async {
    await _pump(
      tester,
      coffees: _basic,
      seed: (r) async {
        await r.saveCoffee(Coffee(name: 'Karatina', roaster: 'Alpha', catalogId: 'd'));
      },
      size: const Size(500, 2600),
    );
    await _tap(tester, find.byKey(const ValueKey('roaster-r2')));
    expect(_location, '/discover');
    expect(_pills(tester), ['active-roaster-r2']);
    expect(_tiles(tester), ['Karatina', 'Kiambu']);
    expect(
      find.descendant(of: find.byKey(const ValueKey('result-d')), matching: find.text('In your library')),
      findsOneWidget,
    );
    expect(find.text('In your library'), findsOneWidget);
  });

  group('Origins', () {
    final countries = ['KE', 'ET', 'BR', 'CO', 'CR', 'SV', 'GT', 'HN', 'MX', 'NI', 'PA', 'PE'];
    final many = [
      for (final (i, code) in countries.indexed)
        _coffee('o$i', 'Coffee $code', country: code),
      _coffee('o-ke2', 'Second KE'),
      _coffee('o-ke3', 'Third KE'),
      _coffee('o-et2', 'Second ET', country: 'ET'),
    ];

    testWidgets('the row has ten, most coffees first, with their colours in turn', (tester) async {
      await _pump(tester, coffees: many, size: const Size(1700, 2600));
      final cards = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('origin-'),
      );
      expect(cards, findsNWidgets(10));
      Color colorOf(String code) => tester
          .widget<Material>(
            find.ancestor(of: find.byKey(ValueKey('origin-$code')), matching: find.byType(Material)).first,
          )
          .color!;
      // KE (3 coffees) first; the ninth in the row (index 9) is Nicaragua.
      expect(colorOf('KE'), originColors[0]);
      expect(colorOf('NI'), originColors[1]);
      expect(find.byKey(const ValueKey('origin-PE')), findsNothing);
    });

    testWidgets('See all groups them by continent, and a country opens only its coffees', (tester) async {
      await _pump(
        tester,
        coffees: [
          ...many,
          _coffee('o-id', 'Coffee ID', country: 'ID'),
          _coffee('o-pg', 'Coffee PG', country: 'PG'),
        ],
        size: const Size(1700, 2600),
      );
      await _tap(tester, find.widgetWithText(TextButton, 'See all').last);
      expect(_location, '/discover/origins');
      expect(find.widgetWithText(AppBar, 'Origins'), findsOneWidget);
      final order = ['Africa', 'Central America', 'South America', 'Asia', 'Oceania'];
      final tops = [for (final c in order) _top(tester, c)];
      expect(tops, orderedEquals([...tops]..sort()));
      // Most coffees first inside Africa: Kenya before Ethiopia.
      expect(_top(tester, 'Kenya') < _top(tester, 'Ethiopia'), isTrue);

      await _tap(tester, find.text('Kenya'));
      expect(_location, '/discover');
      expect(_pills(tester), ['active-origin-KE']);
      expect(_tiles(tester), unorderedEquals(['Coffee KE', 'Second KE', 'Third KE']));
    });
  });

  group('Recently viewed', () {
    final coffees = [
      ..._basic,
      _coffee('np1', 'Old one', photo: false, roaster: 'r3'),
      _coffee('np2', 'Older one', photo: false, roaster: 'r3'),
    ];

    testWidgets('is not there until a coffee is opened; then the last one is first, without repeats', (
      tester,
    ) async {
      await _pump(tester, coffees: coffees);
      expect(find.text('Recently viewed'), findsNothing);

      for (final id in ['np1', 'np2']) {
        unawaited(appRouter.push('/catalog/$id'));
        await _settle(tester);
        await tester.binding.handlePopRoute();
        await _settle(tester);
      }
      Finder bag(String id) => find.byKey(ValueKey('bag-$id'));
      expect(bag('np1'), findsOneWidget);
      expect(tester.getTopLeft(bag('np2')).dx < tester.getTopLeft(bag('np1')).dx, isTrue);

      unawaited(appRouter.push('/catalog/np1'));
      await _settle(tester);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(bag('np1'), findsOneWidget);
      expect(tester.getTopLeft(bag('np1')).dx < tester.getTopLeft(bag('np2')).dx, isTrue);
    });

    testWidgets('one you added to the library is still there', (tester) async {
      await _pump(
        tester,
        coffees: coffees,
        viewed: ['np1'],
        seed: (r) async {
          await r.saveCoffee(Coffee(name: 'Old one', roaster: 'Zed', catalogId: 'np1'));
        },
      );
      expect(find.byKey(const ValueKey('bag-np1')), findsOneWidget);
    });

    testWidgets('looking at a coffee while adding one does not count', (tester) async {
      await _pump(tester, coffees: coffees);
      final context = tester.element(find.byType(TextField));
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const CatalogCoffeeScreen(catalogId: 'np1', onUse: _noop)),
        ),
      );
      await _settle(tester);
      expect(find.byType(CatalogCoffeeScreen), findsOneWidget);
      Navigator.of(context).pop();
      await _settle(tester);
      expect(find.text('Recently viewed'), findsNothing);
    });

    test('keeps 20 at most, newest first, without repeats', () async {
      SharedPreferences.setMockInitialValues({});
      final views = RecentlyViewed(await SharedPreferences.getInstance());
      for (var i = 0; i < 25; i++) {
        await views.add('c$i');
      }
      await views.add('c10');
      final ids = views.ids();
      expect(ids.length, 20);
      expect(ids.first, 'c10');
      expect(ids.toSet().length, 20);
      expect(ids.sublist(1, 3), ['c24', 'c23']);
    });
  });

  testWidgets('Brew method: only those with coffees, never Omni; a coffee for them is in the list', (
    tester,
  ) async {
    await _pump(tester, coffees: _basic, size: const Size(500, 2600));
    expect(find.text('Espresso'), findsOneWidget);
    expect(find.text('Filter'), findsOneWidget);
    for (final other in ['Milk drinks', 'Moka pot', 'French press', 'AeroPress', 'Cold brew', 'Omni']) {
      expect(find.text(other), findsNothing, reason: other);
    }
    await _tap(tester, find.text('Espresso'));
    expect(_location, '/discover');
    expect(_pills(tester), ['active-method-espresso']);
    expect(_tiles(tester), ['Kiamabara']);
  });

  testWidgets('an "omni" coffee is in every method', (tester) async {
    await _pump(
      tester,
      coffees: [
        _coffee('a', 'Kiamabara', bestFor: ['omni']),
      ],
      size: const Size(500, 2600),
    );
    expect(find.text('Omni'), findsNothing);
    expect(find.text('Espresso'), findsOneWidget);
    await _tap(tester, find.text('Espresso'));
    expect(_location, '/discover');
    expect(_tiles(tester), ['Kiamabara']);
  });

  group('searching', () {
    testWidgets('one letter keeps the rows; two search, with "In your library" where it is', (tester) async {
      await _pump(
        tester,
        coffees: _basic,
        seed: (r) async {
          await r.saveCoffee(Coffee(name: 'Kiamabara', roaster: 'Nomad', catalogId: 'a'));
        },
      );
      await _type(tester, 'k');
      expect(find.text('New'), findsOneWidget);
      expect(_tiles(tester), isEmpty);

      await _type(tester, 'ki');
      expect(find.text('New'), findsNothing);
      expect(_tiles(tester), ['Kiamabara', 'Kiambu', 'Kii AA']);
      expect(find.text('In your library'), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(const ValueKey('result-a')), matching: find.text('In your library')),
        findsOneWidget,
      );

      await _tap(tester, find.text('Kii AA'));
      expect(_location, '/catalog/b');
    });

    testWidgets('no result says so, shortly', (tester) async {
      await _pump(tester, coffees: _basic);
      await _type(tester, 'zzzz');
      expect(find.text('No coffees match'), findsOneWidget);
    });

    testWidgets('the filters button is always in the field; filters alone search', (tester) async {
      await _pump(tester, coffees: _basic);
      expect(_filtersButton, findsOneWidget);
      await _tap(tester, _filtersButton);
      await _tap(tester, find.byKey(const ValueKey('filter-origin-KE')));
      await _tap(tester, find.text('Show 4 coffees'));
      expect(_pills(tester), ['active-origin-KE']);
      expect(find.text('4 coffees'), findsOneWidget);
      expect(_tiles(tester), unorderedEquals(['Kiamabara', 'Kii AA', 'Kiambu', 'Gachatha']));
    });

    testWidgets('back clears the search and brings the rows back', (tester) async {
      await _pump(tester, coffees: _basic);
      await _type(tester, 'kia');
      expect(_tiles(tester), isNotEmpty);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(_tiles(tester), isEmpty);
      expect(find.text('New'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    });
  });

  group('without a copy', () {
    testWidgets('while it downloads: a spinner and nothing else', (tester) async {
      final answer = Completer<http.Response?>();
      await _pump(tester, server: (s) => s.answer = (_) => answer.future);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // Only the title, the tab names and the hint of the field.
      expect(
        find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>(),
        unorderedEquals(['Discover', 'Coffees', 'Discover', 'Wishlist', 'Recipes', 'You', 'Coffees, roasters, origins']),
      );
      answer.complete(http.Response('', 500));
      await _settle(tester);
    });

    testWidgets('offline: No connection and Try again, which checks again', (tester) async {
      await _pump(
        tester,
        server: (s) => s.answer = (_) async => throw http.ClientException('offline'),
      );
      expect(find.text('No connection'), findsWidgets);
      expect(find.text('Try again'), findsOneWidget);
      _content.requests.clear();
      await _tap(tester, find.text('Try again'));
      expect(_content.paths, contains('/data/version.json'));
    });
  });

  testWidgets('without a backend there is only the search field', (tester) async {
    await _pump(tester, backend: false);
    expect(find.text('Coffees, roasters, origins'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('New'), findsNothing);
    expect(_filtersButton, findsNothing);
  });

  testWidgets('the filters button is there from the start; not without a copy or a backend', (tester) async {
    await _pump(tester, coffees: _basic);
    expect(_filtersButton, findsOneWidget);
    expect(find.byTooltip('Filters'), findsOneWidget);
    final size = tester.getSize(_filtersButton);
    expect([size.width, size.height], [40, 40]);
  });

  testWidgets('without a copy there is no filters button', (tester) async {
    await _pump(tester);
    expect(_filtersButton, findsNothing);
  });


  group('filters that add up', () {
    final brazil = [
      _coffee('b1', 'Brasil Natural', country: 'BR', process: 'natural'),
      _coffee('b2', 'Brasil Natural 2', country: 'BR', process: 'natural'),
      _coffee('b3', 'Brasil Washed', country: 'BR'),
      _coffee('k1', 'Kenya Washed'),
      _coffee('e1', 'Ethiopia Natural', country: 'ET', process: 'natural'),
    ];

    testWidgets("Pol's case: Brazil, then Natural from the menu, then take them away", (tester) async {
      await _pump(tester, coffees: brazil, size: const Size(500, 2600));
      await _tap(tester, find.byKey(const ValueKey('origin-BR')));
      expect(_location, '/discover');
      expect(_pills(tester), ['active-origin-BR']);
      expect(_tiles(tester), unorderedEquals(['Brasil Natural', 'Brasil Natural 2', 'Brasil Washed']));

      await _tap(tester, _filtersButton);
      await _tap(tester, find.byKey(const ValueKey('process-natural')));
      await _tap(tester, find.text('Show 2 coffees'));
      expect(_pills(tester), ['active-origin-BR', 'active-process-natural']);
      expect(_tiles(tester), unorderedEquals(['Brasil Natural', 'Brasil Natural 2']));

      await _tap(tester, _pill('process', 'natural'));
      expect(_pills(tester), ['active-origin-BR']);
      expect(_tiles(tester), unorderedEquals(['Brasil Natural', 'Brasil Natural 2', 'Brasil Washed']));

      await _tap(tester, _pill('origin', 'BR'));
      expect(_pills(tester), isEmpty);
      expect(find.text('New'), findsOneWidget);
    });

    testWidgets('only the filters that are on have a pill', (tester) async {
      await _pump(tester, coffees: brazil, size: const Size(500, 2600));
      expect(_pills(tester), isEmpty);
      await _type(tester, 'bra');
      expect(_pills(tester), isEmpty);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      await _tap(tester, find.byKey(const ValueKey('origin-BR')));
      expect(_pills(tester), hasLength(1));
      // The button is filled with a filter on, and shows no number.
      final button = tester.widget<Material>(_filtersButton);
      expect(button.color, isNot(Colors.transparent));
      expect(find.descendant(of: _filtersButton, matching: find.byType(Text)), findsNothing);
    });

    testWidgets('going to the results scrolls to the top; back brings the scroll back', (tester) async {
      await _pump(tester, coffees: brazil, size: const Size(500, 600));
      final list = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('origin-BR')), 100, scrollable: list);
      await tester.ensureVisible(find.byKey(const ValueKey('origin-BR')));
      await tester.pump();
      double offset() => tester.state<ScrollableState>(list).position.pixels;
      final before = offset();
      expect(before, greaterThan(0));
      await _tap(tester, find.byKey(const ValueKey('origin-BR')));
      expect(offset(), 0);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(offset(), before);
    });

    testWidgets('coming back from See all without choosing puts nothing', (tester) async {
      await _pump(tester, coffees: brazil, size: const Size(500, 2600));
      await _tap(tester, find.widgetWithText(TextButton, 'See all').last);
      expect(_location, '/discover/origins');
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(_location, '/discover');
      expect(_pills(tester), isEmpty);
      expect(find.text('New'), findsOneWidget);
    });

    testWidgets('the cross of the text leaves the filters; the arrow takes both away', (tester) async {
      await _pump(tester, coffees: brazil, size: const Size(500, 2600));
      await _tap(tester, find.byKey(const ValueKey('origin-BR')));
      await _type(tester, 'natural');
      expect(_tiles(tester), unorderedEquals(['Brasil Natural', 'Brasil Natural 2']));
      await _tap(tester, find.byTooltip('Clear'));
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      expect(_pills(tester), ['active-origin-BR']);
      expect(_tiles(tester), hasLength(3));

      await _type(tester, 'natural');
      await _tap(tester, find.byTooltip('Back'));
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      expect(_pills(tester), isEmpty);
      expect(find.text('New'), findsOneWidget);
    });

    testWidgets('"N coffees" counts what is on screen, with and without the unverified', (tester) async {
      await _pump(
        tester,
        coffees: [..._basic, _coffee('u', 'Unknown KE', verified: false)],
        size: const Size(500, 2600),
      );
      await _tap(tester, find.byKey(const ValueKey('origin-KE')));
      expect(find.text('4 coffees'), findsOneWidget);
      expect(_tiles(tester), hasLength(4));
      await _tap(tester, find.text('Include unverified · 1'));
      expect(find.text('5 coffees'), findsOneWidget);
      expect(_tiles(tester), hasLength(5));
      expect(find.text('Unverified'), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(const ValueKey('result-u')), matching: find.text('Unverified')),
        findsOneWidget,
      );
      await _tap(tester, find.text('Include unverified · 1'));
      expect(find.text('4 coffees'), findsOneWidget);
    });

    testWidgets('an odd number leaves the last card on the left, as wide as the others', (tester) async {
      await _pump(
        tester,
        coffees: [
          _coffee('b1', 'Alfa', country: 'BR'),
          _coffee('b2', 'Bravo', country: 'BR'),
          _coffee('b3', 'Charlie', country: 'BR'),
        ],
        size: const Size(500, 2600),
      );
      await _tap(tester, find.byKey(const ValueKey('origin-BR')));
      expect(find.text('3 coffees'), findsOneWidget);
      Rect card(String id) => tester.getRect(find.byKey(ValueKey('result-$id')));
      final first = card('b1');
      final third = card('b3');
      expect(third.left, first.left);
      expect(third.width, first.width);
      expect(third.top > first.top, isTrue);
      final second = card('b2');
      expect(second.left, first.right + 12);
      expect(second.width, first.width);
    });

    testWidgets('a coffee without a photo has its drawing', (tester) async {
      await _pump(
        tester,
        coffees: [
          _coffee('a', 'Kiamabara'),
          _coffee('np', 'No photo', photo: false),
        ],
        size: const Size(500, 2600),
      );
      await _tap(tester, find.byKey(const ValueKey('origin-KE')));
      expect(_tiles(tester), unorderedEquals(['Kiamabara', 'No photo']));
      expect(
        find.descendant(of: find.byKey(const ValueKey('result-np')), matching: find.byType(CoffeeThumbDrawing)),
        findsOneWidget,
      );
    });

    testWidgets('no coffees match says so without a count', (tester) async {
      await _pump(tester, coffees: _basic, size: const Size(500, 2600));
      await _type(tester, 'zzzz');
      expect(find.text('No coffees match'), findsOneWidget);
      expect(find.text('0 coffees'), findsNothing);
    });
  });
}

void _noop() {}
