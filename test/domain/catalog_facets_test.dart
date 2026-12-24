import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/catalog_facets.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/flavor_wheel.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../catalog/fake_content.dart';
import '../helpers.dart';

Map<String, Object?> _origin(
  String? country, {
  String? process,
  List<String> varieties = const [],
  int? min,
  int? max,
}) => {
  'countryCode': ?country,
  'process': ?process,
  'varieties': varieties,
  'altitudeMin': ?min,
  'altitudeMax': ?max,
};

Future<CatalogDatabase> _open(List<Map<String, Object?>> coffees) async {
  sqfliteFfiInit();
  final db = await CatalogDatabase.open(databaseFactoryFfi, tempDbPath('catalog'));
  addTearDown(db.close);
  await db.replaceAll(
    version: 1,
    coffees: [for (final c in coffees) CatalogCoffee.fromJson(c)!],
    roasters: [
      CatalogRoaster.fromJson(roasterJson('r1', 'Nomad Coffee'))!,
      CatalogRoaster.fromJson(roasterJson('r2', 'Right Side'))!,
    ],
    checkedAt: DateTime(2026, 12, 12),
  );
  return db;
}

/// The three coffees of "search with filters" of the catalog database test.
List<Map<String, Object?>> _three() => [
  coffeeJson(
    'ke',
    name: 'Kiamabara',
    extra: {
      'bestFor': ['filter'],
      'roasterNotes': ['CHERRY'],
      'scaScore': 88,
      'origins': [
        _origin('KE', process: 'washed', varieties: ['SL28'], min: 1700, max: 1900),
      ],
    },
  ),
  coffeeJson(
    'et',
    name: 'Ethiopia Guji',
    extra: {
      'bestFor': ['omni'],
      'isSpecialty': false,
      'roasterNotes': ['Chocolate'],
      'origins': [
        _origin('ET', process: 'natural', varieties: ['Geisha', '74110'], min: 2100),
      ],
    },
  ),
  coffeeJson(
    'blend',
    name: 'House',
    verified: false,
    extra: {
      'composition': 'blend',
      'isDecaf': true,
      'bestFor': ['espresso'],
      'origins': [
        _origin('BR', varieties: ['Bourbon']),
        _origin('KE', varieties: ['SL28', 'Mystery Kind']),
        _origin(null),
      ],
    },
  ),
];

void main() {
  group('the same rules as the SQL', () {
    final filters = <CoffeeFilter>[
      const CoffeeFilter(countries: {'KE'}),
      const CoffeeFilter(countries: {'BI'}),
      const CoffeeFilter(countries: {'KE', 'ET'}),
      const CoffeeFilter(processes: {ProcessMethod.natural}),
      const CoffeeFilter(varieties: {'geisha'}),
      const CoffeeFilter(varieties: {'Geisha'}),
      const CoffeeFilter(varieties: {'mystery kind'}),
      const CoffeeFilter(bestFor: {BrewTarget.espresso}),
      const CoffeeFilter(bestFor: {BrewTarget.filter}),
      const CoffeeFilter(bestFor: {BrewTarget.coldBrew}),
      const CoffeeFilter(flavorCategories: {FlavorCategory.fruity}),
      const CoffeeFilter(specialty: false),
      const CoffeeFilter(specialty: true),
      const CoffeeFilter(decaf: true),
      const CoffeeFilter(decaf: false),
      const CoffeeFilter(composition: Composition.blend),
      const CoffeeFilter(composition: Composition.singleOrigin),
      const CoffeeFilter(minAltitude: 1800),
      const CoffeeFilter(minAltitude: 2000),
      const CoffeeFilter(minSca: 87),
      const CoffeeFilter(minSca: 89),
      const CoffeeFilter(maxAltitude: 1700),
      const CoffeeFilter(maxAltitude: 1600),
      const CoffeeFilter(maxAltitude: 2100),
      const CoffeeFilter(minAltitude: 1800, maxAltitude: 2000),
      const CoffeeFilter(minAltitude: 1950, maxAltitude: 2050),
      const CoffeeFilter(roasterIds: {'r1'}),
      const CoffeeFilter(roasterIds: {'nobody'}),
      const CoffeeFilter(countries: {'KE'}, composition: Composition.blend),
      const CoffeeFilter(countries: {'KE'}, decaf: false),
      const CoffeeFilter(processes: {ProcessMethod.washed}, minSca: 85),
      const CoffeeFilter(countries: {'KE', 'ET'}, bestFor: {BrewTarget.filter}, specialty: true),
      const CoffeeFilter(
        roasterIds: {'r1'},
        countries: {'ET'},
        minAltitude: 2000,
        maxAltitude: 2500,
      ),
      const CoffeeFilter(
        varieties: {'SL28'},
        decaf: false,
        flavorCategories: {FlavorCategory.fruity},
      ),
    ];

    for (final text in ['', 'ethi', 'kenya', 'house']) {
      test('count equals what the search finds, text "$text"', () async {
        final db = await _open(_three());
        final facets = await db.facets(text);
        for (final f in filters) {
          if (text.isEmpty && f.activeCount == 0) continue;
          final found = await db.search(text, filter: f);
          expect(
            facets.count(f, unverified: true),
            found.verifiedCount + found.unverifiedCount,
            reason: '${filters.indexOf(f)}',
          );
        }
      });
    }
  });

  test(
    'count: verified only, with the unverified if asked, or alone when there are no others',
    () async {
      final db = await _open(_three());
      final facets = await db.facets('');
      const kenya = CoffeeFilter(countries: {'KE'});
      expect(facets.count(kenya), 1);
      expect(facets.count(kenya, unverified: true), 2);
      // Brazil only has the unverified blend.
      const brazil = CoffeeFilter(countries: {'BR'});
      expect(facets.count(brazil), 1);
      expect(facets.count(brazil, unverified: true), 1);
    },
  );

  test('an option is off when no coffee is left with what the other groups say', () async {
    final db = await _open([
      coffeeJson(
        'a',
        extra: {
          'origins': [_origin('KE', process: 'washed')],
        },
      ),
      coffeeJson(
        'b',
        extra: {
          'origins': [_origin('KE', process: 'natural')],
        },
      ),
      coffeeJson(
        'c',
        extra: {
          'origins': [_origin('ET', process: 'honey')],
        },
      ),
    ]);
    final facets = await db.facets('');
    const kenya = CoffeeFilter(countries: {'KE'});
    int with_(CoffeeFilter f, ProcessMethod p) => facets.count(f.copyWith(processes: {p}));
    expect(with_(kenya, ProcessMethod.washed), greaterThan(0));
    expect(with_(kenya, ProcessMethod.natural), greaterThan(0));
    expect(with_(kenya, ProcessMethod.honey), 0);
    // What is marked in the same group does not turn the others off.
    final natural = kenya.copyWith(processes: {ProcessMethod.natural});
    expect(with_(natural, ProcessMethod.washed), greaterThan(0));
  });

  test('altitudes: 25 bars of 100 m, the altitude of the filter does not count', () async {
    final db = await _open([
      coffeeJson(
        'a',
        extra: {
          'origins': [_origin('KE', min: 900, max: 1100)],
        },
      ),
      coffeeJson(
        'b',
        extra: {
          'origins': [_origin('KE', min: 2600, max: 2600)],
        },
      ),
      coffeeJson(
        'none',
        extra: {
          'origins': [_origin('KE')],
        },
      ),
    ]);
    final facets = await db.facets('');
    final bars = facets.altitudes(const CoffeeFilter());
    expect(bars, hasLength(25));
    expect(
      [
        for (var k = 0; k < 25; k++)
          if (bars[k] > 0) k,
      ],
      [9, 10, 11, 24],
    );
    expect(bars.reduce((a, b) => a + b), 4);
    expect(facets.altitudes(const CoffeeFilter(minAltitude: 2000, maxAltitude: 2200)), bars);
    expect(facets.altitudes(const CoffeeFilter(countries: {'ET'})).reduce((a, b) => a + b), 0);
  });

  test('a variety is matched by its whole name; omni suits every method', () async {
    final db = await _open([
      coffeeJson(
        'red',
        extra: {
          'bestFor': ['omni'],
          'origins': [
            _origin('KE', varieties: ['Bourbon rojo']),
          ],
        },
      ),
    ]);
    final facets = await db.facets('');
    expect(facets.count(const CoffeeFilter(varieties: {'Bourbon'})), 0);
    expect(facets.count(const CoffeeFilter(varieties: {'Bourbon rojo'})), 1);
    for (final t in BrewTarget.values) {
      expect(facets.count(CoffeeFilter(bestFor: {t})), 1, reason: t.name);
    }
  });

  test('CatalogFacet reads the lists of a row', () {
    final facet = CatalogFacet.fromRow({
      'verified': 1,
      'roaster_id': 'r1',
      'countries': ',KE,ET,',
      'processes': ',washed,',
      'varieties': ',sl28,',
      'best_for': ',filter,omni,',
      'flavours': ',fruity,nuttyCocoa,',
      'is_specialty': 1,
      'is_decaf': 0,
      'composition': 'blend',
      'sca_score': 88,
      'altitude': 1900,
      'altitude_min': 1700,
    });
    expect(facet.countries, {'KE', 'ET'});
    expect(facet.flavours, {'fruity', 'nuttyCocoa'});
    expect(facet.verified, isTrue);
    expect(facet.sca, 88.0);
    expect([facet.altitudeMin, facet.altitudeMax], [1700, 1900]);
    expect(facet.matches(const CoffeeFilter(composition: Composition.blend)), isTrue);
    final empty = CatalogFacet.fromRow({'verified': 0, 'countries': null, 'flavours': ''});
    expect(empty.countries, isEmpty);
    expect(empty.verified, isFalse);
  });
}
