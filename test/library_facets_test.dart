import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/equipment.dart';
import 'package:remembrew/domain/flavor_wheel.dart';
import 'package:remembrew/domain/library_facets.dart';
import 'package:remembrew/domain/models.dart';

import 'helpers.dart';

/// Every option of the menu of the library, alone: the 17 filters.
Map<String, List<CoffeeFilter>> options(List<int> equipment) => {
  'favourites': [const CoffeeFilter(favoritesOnly: true)],
  'would buy again': [const CoffeeFilter(wouldBuyAgainOnly: true)],
  'my rating': [for (final v in const [3.0, 4.0, 4.5, 5.0]) CoffeeFilter(minRating: v)],
  'SCA': [for (final v in const [80.0, 83.0, 85.0, 88.0]) CoffeeFilter(minSca: v)],
  'origin': [for (final c in const ['BR', 'KE', 'ET', 'CO']) CoffeeFilter(countries: {c})],
  'roaster': [for (final r in const ['Nømad', 'Ciano', 'Hola']) CoffeeFilter(roasters: {r})],
  'flavour': [for (final c in FlavorCategory.values) CoffeeFilter(flavorCategories: {c})],
  'process': [for (final p in ProcessMethod.values) CoffeeFilter(processes: {p})],
  'brew method': [for (final b in BrewTarget.values) CoffeeFilter(bestFor: {b})],
  'form': [for (final f in CoffeeForm.values) CoffeeFilter(forms: {f})],
  'composition': [for (final c in Composition.values) CoffeeFilter(composition: c)],
  'specialty': [for (final v in const [true, false]) CoffeeFilter(specialty: v)],
  'decaf': [for (final v in const [true, false]) CoffeeFilter(decaf: v)],
  'acidity and body': [
    for (final r in const [NumRange<int>(1, 2), NumRange<int>(3, 3), NumRange<int>(4, 5)]) ...[
      CoffeeFilter(acidity: r),
      CoffeeFilter(body: r),
    ],
  ],
  'altitude': const [
    CoffeeFilter(minAltitude: 1500),
    CoffeeFilter(maxAltitude: 1200),
    CoffeeFilter(minAltitude: 1000, maxAltitude: 1400),
  ],
  'roast level': [for (final r in RoastLevel.values) CoffeeFilter(roastLevels: {r})],
  'brewed with': [for (final e in equipment) CoffeeFilter(equipmentIds: {e})],
};

/// [b] added to [a]; each option only sets its own group.
CoffeeFilter both(CoffeeFilter a, CoffeeFilter b) => a.copyWith(
  favoritesOnly: b.favoritesOnly ? true : null,
  wouldBuyAgainOnly: b.wouldBuyAgainOnly ? true : null,
  minRating: b.minRating ?? a.minRating,
  minSca: b.minSca ?? a.minSca,
  countries: {...a.countries, ...b.countries},
  roasters: {...a.roasters, ...b.roasters},
  flavorCategories: {...a.flavorCategories, ...b.flavorCategories},
  processes: {...a.processes, ...b.processes},
  bestFor: {...a.bestFor, ...b.bestFor},
  forms: {...a.forms, ...b.forms},
  composition: b.composition ?? a.composition,
  specialty: b.specialty ?? a.specialty,
  decaf: b.decaf ?? a.decaf,
  acidity: b.acidity.isOpen ? null : b.acidity,
  body: b.body.isOpen ? null : b.body,
  minAltitude: b.minAltitude ?? a.minAltitude,
  maxAltitude: b.maxAltitude ?? a.maxAltitude,
  roastLevels: {...a.roastLevels, ...b.roastLevels},
  equipmentIds: {...a.equipmentIds, ...b.equipmentIds},
);

void main() {
  late CoffeeRepository repo;
  late List<int> equipment;
  late LibraryFacets facets;

  setUp(() async {
    repo = await openTestRepo(separate: true);
    equipment = [
      for (final n in ['Magnifica', 'V60'])
        await repo.saveEquipment(Equipment(name: n, type: EquipmentType.other)),
    ];
    final r = Random(7);
    T? one<T>(List<T> from) => r.nextInt(4) == 0 ? null : from[r.nextInt(from.length)];
    final words = [for (final c in FlavorCategory.values) c.descriptors.first, 'My own word'];
    for (var i = 0; i < 80; i++) {
      final low = one([600, 1000, 1200, 1500, 1900]);
      final id = await repo.saveCoffee(Coffee(
        name: 'Coffee $i',
        roaster: one(['Nømad', 'Ciano', 'Hola']),
        origins: [
          for (var k = 0; k < 1 + r.nextInt(2); k++)
            Origin(
              countryCode: one(['BR', 'KE', 'ET', 'CO']),
              process: one(ProcessMethod.values),
              altitudeMin: low,
              altitudeMax: r.nextBool() ? null : (low ?? 1300) + 200,
            ),
        ],
        packages: [for (var k = 0; k < 1 + r.nextInt(2); k++) CoffeePackage(form: CoffeeForm.values[r.nextInt(2)])],
        isSpecialty: r.nextBool(),
        isDecaf: r.nextInt(4) == 0,
        composition: Composition.values[r.nextInt(Composition.values.length)],
        scaScore: one([79.5, 80.0, 84.0, 86.25, 90.0]),
        roastLevel: one(RoastLevel.values),
        bestFor: {?one(BrewTarget.values), ?one(BrewTarget.values)},
        roasterNotes: [?one(words)],
        flavorTags: [?one(words)],
        aromaTags: [?one(words)],
        acidity: one([1, 2, 3, 4, 5]),
        body: one([1, 2, 3, 4, 5]),
        rating: one([2.5, 3.0, 4.0, 4.5, 5.0]),
        isFavorite: r.nextInt(3) == 0,
        wouldBuyAgain: one([true, false]),
      ));
      for (var k = 0; k < r.nextInt(4); k++) {
        final day = DateTime(2026, 1, 1 + r.nextInt(200));
        final opened = r.nextBool() ? day.add(const Duration(days: 2)) : null;
        await repo.savePurchase(Purchase(
          coffeeId: id,
          date: day,
          form: one(CoffeeForm.values),
          openedDate: opened,
          finishedDate: opened != null && r.nextBool() ? opened.add(const Duration(days: 9)) : null,
        ));
      }
      for (final e in equipment) {
        if (r.nextInt(3) == 0) {
          await repo.saveRecipe(Recipe(coffeeId: id, equipmentId: e, drink: 'Coffee'));
        }
      }
    }
    facets = await repo.libraryFacets();
  });

  /// The number over the list.
  Future<int> shown(CoffeeFilter f) async {
    final items = await repo.search(f);
    return f.shelf == ShelfView.atHome
        ? items.fold<int>(0, (n, i) => n + i.bagCount)
        : items.length;
  }

  test('the menu counts what the list then shows, for every option of every filter', () async {
    final all = options(equipment);
    expect(all, hasLength(17));
    for (final shelf in ShelfView.values) {
      var useful = 0;
      for (final MapEntry(key: name, value: filters) in all.entries) {
        for (final f in filters) {
          final n = await shown(f.copyWith(shelf: shelf));
          expect(facets.count(f.copyWith(shelf: shelf)), n, reason: '$name on $shelf');
          if (n > 0) useful++;
        }
      }
      expect(useful, greaterThan(50));
    }
  });

  test('and for any mix of them', () async {
    final all = [for (final o in options(equipment).values) ...o];
    final r = Random(11);
    var useful = 0;
    for (var i = 0; i < 400; i++) {
      var f = CoffeeFilter(shelf: ShelfView.values[i % 2]);
      for (var k = 0; k < 2 + r.nextInt(2); k++) {
        f = both(f, all[r.nextInt(all.length)]);
      }
      final n = await shown(f);
      expect(facets.count(f), n);
      if (n > 0) useful++;
    }
    expect(useful, greaterThan(100));
  });

  test('countries and roasters: the ones with most coffees first', () {
    int of(String c) =>
        facets.coffees.where((x) => x.coffee.origins.any((o) => o.countryCode == c)).length;
    final counts = [for (final c in facets.countries) of(c)];
    expect(counts, [...counts]..sort((a, b) => b.compareTo(a)));
    expect(facets.countries.toSet(), {'BR', 'KE', 'ET', 'CO'});
    expect(facets.roasters.toSet(), {'Nømad', 'Ciano', 'Hola'});
  });
}
