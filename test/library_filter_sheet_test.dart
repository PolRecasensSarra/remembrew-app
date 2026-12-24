import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/countries.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/equipment.dart';
import 'package:remembrew/domain/flavor_wheel.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/common/filter_menu.dart';

import 'library_harness.dart';

/// Has a bit of everything, so that no option is off with it.
Coffee _full(String name, {String roaster = 'Nømad', String country = 'BR'}) => Coffee(
  name: name,
  roaster: roaster,
  origins: [
    Origin(
      countryCode: country,
      process: ProcessMethod.washed,
      altitudeMin: 1200,
      altitudeMax: 1400,
    ),
  ],
  packages: [CoffeePackage(form: CoffeeForm.wholeBean)],
  isSpecialty: true,
  isDecaf: true,
  composition: Composition.blend,
  scaScore: 88,
  roastLevel: RoastLevel.medium,
  bestFor: {BrewTarget.espresso},
  roasterNotes: ['Caramel'],
  acidity: 4,
  body: 3,
  rating: 5,
  isFavorite: true,
  wouldBuyAgain: true,
);

Future<void> _seedFull(CoffeeRepository r) async {
  final v60 = await r.saveEquipment(Equipment(name: 'V60', type: EquipmentType.pourOver));
  final id = await r.saveCoffee(_full('Full'));
  await r.saveRecipe(Recipe(coffeeId: id, equipmentId: v60, drink: 'Coffee'));
  await r.savePurchase(Purchase(coffeeId: id, form: CoffeeForm.wholeBean));
  await r.savePurchase(Purchase(coffeeId: id, form: CoffeeForm.wholeBean));
  await r.saveCoffee(
    Coffee(
      name: 'Plain',
      roaster: 'Ciano',
      origins: [Origin(countryCode: 'KE', process: ProcessMethod.natural)],
      composition: Composition.singleOrigin,
      isSpecialty: false,
      isDecaf: false,
    ),
  );
}

/// One option per filter: the 17 of the library.
const _oneOfEach = {
  'Favourites': 'opinion-favourites',
  'Would buy again': 'opinion-buy-again',
  'My rating': 'rating-4.5',
  'SCA score': 'sca-85',
  'Origin': 'origin-BR',
  'Roaster': 'roaster-Nømad',
  'Flavour': 'flavour-sweet',
  'Process': 'process-washed',
  'Brew method': 'method-espresso',
  'Format': 'form-wholeBean',
  'Composition': 'type-blend',
  'Specialty': 'type-specialty',
  'Decaf': 'type-decaf',
  'Acidity': 'acidity-high',
  'Body': 'body-medium',
  'Roast level': 'roast-medium',
  'Brewed with': 'equipment-1',
};

Finder _key(String key) => find.byKey(ValueKey('library-filter-$key'));

bool _isOff(String key) => find
    .descendant(
      of: _key(key),
      matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0.38),
    )
    .evaluate()
    .isNotEmpty;

bool _marked(WidgetTester tester, String key) => switch (tester.widget(_key(key))) {
  final FilterPill p => p.selected,
  final Circle c => c.selected,
  final w => throw StateError('$w'),
};

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.pump();
  await tester.tap(_key(key));
  await tester.pump();
}

FilledButton _button(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byType(FilledButton).last);

String _label(WidgetTester tester) => (_button(tester).child! as Text).data!;

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(NavigationBar)));

CoffeeFilter _filter(WidgetTester tester) => _container(tester).read(filterProvider);

Future<void> _library(WidgetTester tester) async {
  await tester.tap(find.text('Library'));
  await settle(tester);
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Filters'));
  await settle(tester, 12);
  expect(find.text('Filters'), findsOneWidget);
}

Future<void> _apply(WidgetTester tester) async {
  await tester.tap(find.byType(FilledButton).last);
  await settle(tester, 12);
}

void main() {
  testWidgets('the menu has every option of the library filters, in order', (tester) async {
    await pumpLibrary(tester, seed: _seedFull);
    await _open(tester);
    final titles = [
      'My opinion', 'SCA score', 'Origin', 'Roaster', 'Flavour', 'Process', 'Brew method', //
      'Format', 'Type', 'Acidity in my tasting', 'Body in my tasting', 'Altitude',
      'Roast level', 'Brewed with',
    ];
    final tops = [for (final t in titles) tester.getTopLeft(find.text(t)).dy];
    expect(tops, [...tops]..sort());
    for (final key in [
      ..._oneOfEach.values,
      for (final v in ['3', '4', '4.5', '5']) 'rating-$v',
      for (final v in [80, 83, 85, 88]) 'sca-$v',
      for (final c in FlavorCategory.values) 'flavour-${c.name}',
      for (final p in ProcessMethod.values) 'process-${p.name}',
      for (final b in BrewTarget.values) 'method-${b.name}',
      for (final x in CoffeeForm.values) 'form-${x.name}',
      for (final t in ['single', 'blend', 'specialty', 'not-specialty', 'decaf', 'no-decaf'])
        'type-$t',
      for (final l in ['low', 'medium', 'high']) 'acidity-$l',
      for (final l in ['light', 'medium', 'full']) 'body-$l',
      for (final r in RoastLevel.values) 'roast-${r.name}',
    ]) {
      expect(_key(key), findsOneWidget, reason: key);
    }
    expect(find.byType(RangeSlider), findsOneWidget);
    // Omni comes last.
    expect(
      tester.getTopLeft(_key('method-omni')).dx,
      greaterThan(tester.getTopLeft(_key('method-coldBrew')).dx),
    );
    expect(find.text('See all'), findsNothing);
  });

  testWidgets('one of each of the 17 filters, applied together', (tester) async {
    final repo = await pumpLibrary(tester, seed: _seedFull);
    await _library(tester);
    await _open(tester);
    final equipment = (await tester.runAsync(repo.listEquipment))!.single.id!;
    for (final key in _oneOfEach.values) {
      final k = key == 'equipment-1' ? 'equipment-$equipment' : key;
      await _tap(tester, k);
      expect(_marked(tester, k), isTrue, reason: k);
    }
    // The altitude: its two stops.
    tester.widget<RangeSlider>(find.byType(RangeSlider)).onChanged!(const RangeValues(1000, 1500));
    await tester.pump();
    expect(_label(tester), 'Show 1 coffee');
    // Nothing applies until the button.
    expect(_filter(tester).activeCount, 0);
    await _apply(tester);

    final f = _filter(tester);
    expect(f.favoritesOnly, isTrue);
    expect(f.wouldBuyAgainOnly, isTrue);
    expect(f.minRating, 4.5);
    expect(f.minSca, 85);
    expect(f.countries, {'BR'});
    expect(f.roasters, {'Nømad'});
    expect(f.flavorCategories, {FlavorCategory.sweet});
    expect(f.processes, {ProcessMethod.washed});
    expect(f.bestFor, {BrewTarget.espresso});
    expect(f.forms, {CoffeeForm.wholeBean});
    expect(f.composition, Composition.blend);
    expect(f.specialty, isTrue);
    expect(f.decaf, isTrue);
    expect(f.acidity, const NumRange<int>(4, 5));
    expect(f.body, const NumRange<int>(3, 3));
    expect([f.minAltitude, f.maxAltitude], [1000, 1500]);
    expect(f.roastLevels, {RoastLevel.medium});
    expect(f.equipmentIds, {equipment});
    expect(f.shelf, ShelfView.library);
    expect(find.text('Full'), findsOneWidget);
    expect(find.text('1 coffee'), findsOneWidget);

    // Every one is a pill on the screen; touching them all empties the filter.
    final pills = find.byType(ActivePill);
    expect(pills, findsNWidgets(18));
    while (pills.evaluate().isNotEmpty) {
      await tester.tap(pills.first);
      await settle(tester, 2);
    }
    expect(_filter(tester).activeCount, 0);
    expect(find.text('2 coffees'), findsOneWidget);
  });

  testWidgets('what would leave nothing is off, and is not touched', (tester) async {
    await pumpLibrary(tester, seed: _seedFull);
    await _library(tester);
    await _open(tester);
    expect(_isOff('process-honey'), isTrue);
    expect(_isOff('process-natural'), isFalse);
    await _tap(tester, 'process-honey');
    expect(_marked(tester, 'process-honey'), isFalse);

    // Inside a group they add up; between groups they cross.
    await _tap(tester, 'origin-BR');
    expect(_isOff('origin-KE'), isFalse);
    expect(_isOff('process-natural'), isTrue);
    await _tap(tester, 'origin-KE');
    expect(_isOff('process-natural'), isFalse);
    await _tap(tester, 'process-natural');
    // What is marked is never off, and touching it again takes it away.
    expect(_isOff('origin-BR'), isFalse);
    await _tap(tester, 'origin-KE');
    expect(_isOff('process-natural'), isFalse);
    expect(_label(tester), 'No coffees');
    expect(_button(tester).onPressed, isNull);
    await _tap(tester, 'process-natural');
    expect(_label(tester), 'Show 1 coffee');
  });

  testWidgets('the button counts what the list then shows: bags at home, coffees in the library', (tester) async {
    await pumpLibrary(tester, seed: _seedFull);
    await _open(tester);
    expect(_label(tester), 'Show all');
    // Only the coffee with bags counts at home.
    expect(_isOff('origin-KE'), isTrue);
    await _tap(tester, 'origin-BR');
    expect(_label(tester), 'Show 2 bags');
    await _apply(tester);
    expect(find.text('2 bags'), findsOneWidget);

    await _library(tester);
    await _open(tester);
    expect(_label(tester), 'Show 1 coffee');
    expect(_marked(tester, 'origin-BR'), isTrue);
    await _tap(tester, 'origin-KE');
    expect(_label(tester), 'Show 2 coffees');
    await _apply(tester);
    expect(find.text('2 coffees'), findsOneWidget);
  });

  testWidgets('with nothing left at home, the button says No bags', (tester) async {
    await pumpLibrary(
      tester,
      seed: _seedFull,
      filter: const CoffeeFilter(shelf: ShelfView.atHome, countries: {'KE'}),
    );
    await _open(tester);
    expect(_label(tester), 'No bags');
    expect(_button(tester).onPressed, isNull);
  });

  testWidgets('each pair of Type leaves out the other; the levels are one at a time', (
    tester,
  ) async {
    await pumpLibrary(tester, seed: (r) async {
      for (final (i, v) in [true, false].indexed) {
        await r.saveCoffee(
          Coffee(
            name: 'C$i',
            isSpecialty: v,
            isDecaf: v,
            composition: v ? Composition.blend : Composition.singleOrigin,
            acidity: v ? 1 : 5,
            body: v ? 1 : 5,
            rating: v ? 3 : 5,
            scaScore: v ? 80 : 90,
          ),
        );
      }
    });
    await _library(tester);
    await _open(tester);
    for (final (a, b) in [
      ('type-single', 'type-blend'),
      ('type-specialty', 'type-not-specialty'),
      ('type-decaf', 'type-no-decaf'),
      ('acidity-low', 'acidity-high'),
      ('body-light', 'body-full'),
      ('rating-3', 'rating-5'),
      ('sca-80', 'sca-88'),
    ]) {
      await _tap(tester, a);
      expect([_marked(tester, a), _marked(tester, b)], [true, false], reason: a);
      await _tap(tester, b);
      expect([_marked(tester, a), _marked(tester, b)], [false, true], reason: b);
      await _tap(tester, b);
      expect([_marked(tester, a), _marked(tester, b)], [false, false], reason: '$b off');
    }
    expect(_label(tester), 'Show all');
  });

  Future<void> roasters(CoffeeRepository r, int n) async {
    for (var i = 0; i < n; i++) {
      final name = 'Roaster ${String.fromCharCode(65 + i)}';
      await r.saveCoffee(_full('Coffee $i', roaster: name, country: coffeeCountries[i].code));
    }
  }

  testWidgets('with ten roasters and ten countries they all show, without See all', (
    tester,
  ) async {
    await pumpLibrary(tester, seed: (r) => roasters(r, 10));
    await _library(tester);
    await _open(tester);
    expect(find.text('See all'), findsNothing);
    expect(_key('roaster-Roaster J'), findsOneWidget);
  });

  testWidgets('with eleven, ten and See all, which keeps what is marked in it', (tester) async {
    await pumpLibrary(tester, seed: (r) => roasters(r, 11));
    await _library(tester);
    await _open(tester);
    expect(find.text('See all'), findsNWidgets(2));
    expect(_key('roaster-Roaster J'), findsOneWidget);
    expect(_key('roaster-Roaster K'), findsNothing);

    Future<void> seeAll(String title) async {
      final open = find.byKey(ValueKey('open-see-all-$title'));
      await tester.ensureVisible(open);
      await tester.pump();
      await tester.tap(open);
      await settle(tester, 2);
    }

    await seeAll('roaster');
    expect(find.text('Roaster'), findsOneWidget);
    expect(_label(tester), 'Done');
    final row = find.byKey(const ValueKey('see-all-Roaster K'));
    await tester.scrollUntilVisible(row, 100, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await tester.pump();
    await tester.tap(find.byType(FilledButton).last);
    await settle(tester, 2);
    expect(_marked(tester, 'roaster-Roaster K'), isTrue);
    expect(_label(tester), 'Show 1 coffee');

    // Back closes the page, not the menu. Countries go by continent.
    await seeAll('origin');
    expect(find.text(coffeeCountries.first.continent.label), findsWidgets);
    await tester.binding.handlePopRoute();
    await settle(tester, 2);
    expect(find.text('Filters'), findsOneWidget);
  });

  testWidgets('Reset takes everything away and keeps the shelf', (tester) async {
    await pumpLibrary(tester, seed: _seedFull);
    await _library(tester);
    await _open(tester);
    await _tap(tester, 'origin-BR');
    await _tap(tester, 'type-decaf');
    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(_marked(tester, 'origin-BR'), isFalse);
    expect(_label(tester), 'Show all');
    await _apply(tester);
    expect(_filter(tester).activeCount, 0);
    expect(_filter(tester).shelf, ShelfView.library);
    expect(find.byType(ActivePill), findsNothing);
  });

  testWidgets('sections with nothing to offer do not show', (tester) async {
    await pumpLibrary(tester, seed: (r) => r.saveCoffee(Coffee(name: 'Bare')));
    await _open(tester);
    for (final t in ['Origin', 'Roaster', 'Brewed with']) {
      expect(find.text(t), findsNothing, reason: t);
    }
    for (final t in ['My opinion', 'Flavour', 'Process', 'Brew method', 'Altitude']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
  });

  testWidgets('nothing is cut on a narrow screen with large text', (tester) async {
    await pumpLibrary(
      tester,
      seed: _seedFull,
      size: const Size(320, 700),
      textScale: 2,
      filter: const CoffeeFilter(
        shelf: ShelfView.library,
        countries: {'BR'},
        minRating: 4,
      ),
    );
    expect(tester.takeException(), isNull);
    final bar = tester.getRect(find.byType(AppBar));
    for (final pill in find.byType(ActivePill).evaluate()) {
      final box = tester.getRect(find.byWidget(pill.widget));
      expect(box.bottom, lessThanOrEqualTo(bar.bottom - 12));
      expect(box.top, greaterThanOrEqualTo(bar.top + kToolbarHeight));
      final texts = find.descendant(of: find.byWidget(pill.widget), matching: find.byType(Text));
      for (final e in texts.evaluate()) {
        expect(tester.getSize(find.byWidget(e.widget)).height, lessThanOrEqualTo(box.height));
      }
    }
    await _open(tester);
    expect(tester.takeException(), isNull);
    await tester.drag(
      find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(SingleChildScrollView),
          )
          .first,
      const Offset(0, -9000),
    );
    await settle(tester, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the button and the pills are where the design has them', (tester) async {
    await pumpLibrary(
      tester,
      seed: _seedFull,
      filter: const CoffeeFilter(shelf: ShelfView.library, minRating: 4, countries: {'BR'}),
    );
    final bar = tester.getRect(find.byType(AppBar));
    final button = tester.getRect(find.byKey(const ValueKey('library-filters')));
    expect([button.width, button.height, 360 - button.right], [40, 40, 12]);
    expect(button.center.dy, tester.getCenter(find.byTooltip('Search')).dy);
    final rating = tester.getRect(find.byKey(const ValueKey('active-rating-4')));
    final origin = tester.getRect(find.byKey(const ValueKey('active-origin-BR')));
    expect(rating.left, 16);
    expect(rating.height, 36);
    expect(origin.left - rating.right, 8);
    expect(origin.top, rating.top);
    expect(bar.bottom - rating.bottom, 12);
  });
}
