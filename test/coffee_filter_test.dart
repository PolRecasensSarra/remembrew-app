import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/db/filter_query.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/flavor_wheel.dart';

/// A filter with every criterion set.
const _everything = CoffeeFilter(
  query: 'kenya',
  countries: {'KE'},
  specialty: true,
  roastLevels: {RoastLevel.light},
  acidity: NumRange<int>(3),
  body: NumRange<int>(null, 4),
  processes: {ProcessMethod.washed},
  varieties: {'Geisha'},
  forms: {CoffeeForm.wholeBean},
  bestFor: {BrewTarget.filter},
  minSca: 85,
  minAltitude: 1500,
  maxAltitude: 2000,
  minRating: 4,
  flavorCategories: {FlavorCategory.fruity},
  decaf: false,
  composition: Composition.singleOrigin,
  roasters: {'Nomad'},
  roasterIds: {'r1'},
  equipmentIds: {1},
  favoritesOnly: true,
  wouldBuyAgainOnly: true,
  sort: SortOption.name,
  sortReversed: true,
  shelf: ShelfView.atHome,
);

void main() {
  group('NumRange', () {
    test('open only without bounds', () {
      expect(const NumRange<int>().isOpen, isTrue);
      expect(const NumRange<int>(1).isOpen, isFalse);
      expect(const NumRange<int>(null, 5).isOpen, isFalse);
    });

    test('equality by bounds', () {
      expect(const NumRange<int>(1, 3), const NumRange<int>(1, 3));
      expect(const NumRange<int>(1, 3).hashCode, const NumRange<int>(1, 3).hashCode);
      expect(const NumRange<int>(1, 3), isNot(const NumRange<int>(1, 4)));
    });
  });

  group('CoffeeFilter', () {
    test('defaults: nothing active, newest first, all coffees', () {
      const f = CoffeeFilter();
      expect(f.activeCount, 0);
      expect(f.sort, SortOption.recent);
      expect(f.sortReversed, isFalse);
      expect(f.shelf, ShelfView.library);
    });

    test('activeCount counts every criterion but not query, sort or shelf', () {
      expect(_everything.activeCount, 20);
      expect(const CoffeeFilter(query: 'x', sort: SortOption.name, shelf: ShelfView.atHome)
          .activeCount, 0);
      expect(const CoffeeFilter(specialty: false, decaf: false).activeCount, 2);
    });

    test('clearFilters keeps query, sort and shelf', () {
      final c = _everything.clearFilters();
      expect(c.activeCount, 0);
      expect(c.query, 'kenya');
      expect(c.sort, SortOption.name);
      expect(c.sortReversed, isTrue);
      expect(c.shelf, ShelfView.atHome);
    });

    test('copyWith without arguments keeps everything', () {
      final c = _everything.copyWith();
      expect(c.activeCount, 20);
      expect(c.varieties, {'Geisha'});
      expect(c.specialty, isTrue);
      expect(c.minSca, 85);
      expect(c.minAltitude, 1500);
      expect(c.minRating, 4);
      expect(c.decaf, isFalse);
      expect(c.composition, Composition.singleOrigin);
      expect(c.body, const NumRange<int>(null, 4));
    });

    test('copyWith can clear nullable criteria with null', () {
      final c = _everything.copyWith(
        specialty: null,
        minSca: null,
        minAltitude: null,
        maxAltitude: null,
        minRating: null,
        decaf: null,
        composition: null,
      );
      expect(c.specialty, isNull);
      expect(c.minSca, isNull);
      expect(c.minAltitude, isNull);
      expect(c.maxAltitude, isNull);
      expect(c.minRating, isNull);
      expect(c.decaf, isNull);
      expect(c.composition, isNull);
      expect(c.activeCount, 14);
    });

    test('the altitude counts once, with one limit or with both', () {
      expect(const CoffeeFilter(minAltitude: 200).activeCount, 1);
      expect(const CoffeeFilter(maxAltitude: 800).activeCount, 1);
      expect(const CoffeeFilter(minAltitude: 200, maxAltitude: 800).activeCount, 1);
    });

    test('copyWith replaces values', () {
      final c = const CoffeeFilter().copyWith(
        query: 'q',
        countries: {'BR'},
        specialty: false,
        minSca: 80.0,
        sort: SortOption.rating,
        shelf: ShelfView.atHome,
      );
      expect(c.query, 'q');
      expect(c.countries, {'BR'});
      expect(c.specialty, isFalse);
      expect(c.minSca, 80);
      expect(c.sort, SortOption.rating);
      expect(c.shelf, ShelfView.atHome);
    });
  });

  group('SQL', () {
    test('no filter matches everything', () {
      final c = buildFilterClause(const CoffeeFilter());
      expect(c.where, '1 = 1');
      expect(c.args, isEmpty);
    });

    test('placeholders and arguments always line up', () {
      for (final f in [
        _everything,
        const CoffeeFilter(query: 'ab'),
        const CoffeeFilter(query: 'colombia', countries: {'CO', 'BR'}),
        const CoffeeFilter(bestFor: {BrewTarget.espresso, BrewTarget.milk}),
        const CoffeeFilter(flavorCategories: {FlavorCategory.sweet, FlavorCategory.floral}),
      ]) {
        final c = buildFilterClause(f);
        expect('?'.allMatches(c.where).length, c.args.length, reason: c.where);
      }
    });

    test('the text query is passed as an argument, never inlined', () {
      final c = buildFilterClause(const CoffeeFilter(query: "o'brien; DROP TABLE coffees"));
      expect(c.where, isNot(contains('DROP')));
      expect(c.args, contains("%o'brien; drop table coffees%"));
    });

    test('order by for every sort option and direction', () {
      expect(orderByFor(SortOption.recent), 'c.created_at DESC');
      expect(orderByFor(SortOption.recent, reversed: true), 'c.created_at ASC');
      expect(orderByFor(SortOption.name), 'c.name COLLATE NOCASE ASC');
      expect(orderByFor(SortOption.name, reversed: true), 'c.name COLLATE NOCASE DESC');
      expect(orderByFor(SortOption.rating, reversed: true),
          'c.rating IS NULL, c.rating ASC, c.name COLLATE NOCASE');
      expect(orderByFor(SortOption.scaScore),
          'c.sca_score IS NULL, c.sca_score DESC, c.name COLLATE NOCASE');
      expect(orderByFor(SortOption.lastPurchase),
          'last_purchase IS NULL, last_purchase DESC, c.created_at DESC');
    });
  });

  test('the shelf survives copies and clearing filters; the Wishlist is not one', () {
    expect(ShelfView.values, [ShelfView.atHome, ShelfView.library]);
    final f = const CoffeeFilter(shelf: ShelfView.atHome).copyWith(minSca: 85.0);
    expect(f.copyWith(query: 'x').shelf, ShelfView.atHome);
    expect(f.clearFilters().shelf, ShelfView.atHome);
    expect(f.clearFilters().minSca, isNull);
  });
}
