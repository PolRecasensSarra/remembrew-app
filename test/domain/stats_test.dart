import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/domain/stats.dart';

final _now = DateTime(2026, 12, 18, 12);

Coffee _coffee(
  int id, {
  String name = 'Coffee',
  String? roaster = 'Roaster',
  double? rating,
  RoastLevel? roast,
  List<Origin> origins = const [],
  DateTime? created,
  int? acidity,
  int? body,
  int? sweetness,
  int? bitterness,
  int? aftertaste,
}) => Coffee(
  id: id,
  name: name,
  roaster: roaster,
  rating: rating,
  roastLevel: roast,
  origins: origins,
  createdAt: created ?? DateTime(2020),
  acidity: acidity,
  body: body,
  sweetness: sweetness,
  bitterness: bitterness,
  aftertaste: aftertaste,
);

Purchase _bag(
  int coffeeId,
  DateTime date, {
  double? price,
  String currency = 'EUR',
  int? weight,
  DateTime? opened,
  DateTime? finished,
}) => Purchase(
  coffeeId: coffeeId,
  date: date,
  price: price,
  currency: currency,
  weightG: weight,
  openedDate: opened,
  finishedDate: finished,
);

StatsSummary _year(List<Coffee> coffees, List<Purchase> bags) => computeStats(
  StatsData(coffees: coffees, purchases: bags),
  StatsPeriod.year,
  currency: 'EUR',
  now: _now,
);

StatsSummary _all(List<Coffee> coffees, List<Purchase> bags) => computeStats(
  StatsData(coffees: coffees, purchases: bags),
  StatsPeriod.all,
  currency: 'EUR',
  now: _now,
);

void main() {
  group('the period of 12 months', () {
    test('starts on the 1st of the month 11 months ago', () {
      expect(statsYearStart(_now), DateTime(2026, 1, 1));
    });

    test('takes the bag of that day and leaves out the one before', () {
      final inside = _bag(1, DateTime(2026, 1, 1), price: 10, weight: 250);
      final before = _bag(
        1,
        DateTime(2025, 12, 31, 23, 59),
        price: 20,
        weight: 250,
      );
      final s = _year([_coffee(1)], [inside, before]);
      expect(s.bagCount, 1);
      expect(s.grams, 250);
      expect(s.spent, 10);
    });

    test('counts a coffee with a bag or created in the period', () {
      final coffees = [
        _coffee(1), // a bag inside
        _coffee(2), // nothing inside
        _coffee(3, created: DateTime(2026, 3, 1)), // created inside
      ];
      final s = _year(coffees, [
        _bag(1, DateTime(2026, 5, 1)),
        _bag(2, DateTime(2024, 1, 1)),
      ]);
      expect(s.coffeeCount, 2);
      expect(_all(coffees, [_bag(1, DateTime(2026, 5, 1))]).coffeeCount, 3);
    });
  });

  group('spending', () {
    test(
      '12 months give 12 bars, the oldest first and the current month last',
      () {
        final s = _year(
          [_coffee(1)],
          [
            _bag(1, DateTime(2026, 12, 2), price: 10),
            _bag(1, DateTime(2026, 12, 5), price: 5),
            _bag(1, DateTime(2026, 1, 20), price: 7),
          ],
        );
        expect(s.spendBars.length, 12);
        expect(s.spendBars.first.$1, DateTime(2026, 1, 1));
        expect(s.spendBars.first.$2, 7);
        expect(s.spendBars.last.$1, DateTime(2026, 12, 1));
        expect(s.spendBars.last.$2, 15);
        expect(s.spent, 22);
        expect(s.spendAverage, closeTo(22 / 12, 1e-9));
      },
    );

    test('all time gives a bar a year, from the oldest bag', () {
      final s = _all(
        [_coffee(1)],
        [
          _bag(1, DateTime(2024, 6, 1), price: 10),
          _bag(1, DateTime(2026, 2, 1), price: 30),
        ],
      );
      expect(s.spendBars.map((b) => b.$1.year), [2024, 2025, 2026]);
      expect(s.spendBars.map((b) => b.$2), [10, 0, 30]);
      expect(s.spendAverage, closeTo(40 / 3, 1e-9));
    });

    test('all time keeps only the last 6 years', () {
      final s = _all(
        [_coffee(1)],
        [
          for (var y = 2018; y <= 2026; y++)
            _bag(1, DateTime(y, 3, 1), price: 1),
        ],
      );
      expect(s.spendBars.map((b) => b.$1.year), [
        2021,
        2022,
        2023,
        2024,
        2025,
        2026,
      ]);
      expect(s.spent, 6);
      expect(s.spendAverage, 1);
    });

    test(
      'other currencies are left out of the bars and of the price per kg',
      () {
        final s = _year(
          [_coffee(1)],
          [
            _bag(1, DateTime(2026, 6, 1), price: 20, weight: 500),
            _bag(
              1,
              DateTime(2026, 6, 2),
              price: 100,
              weight: 250,
              currency: 'USD',
            ),
          ],
        );
        expect(s.spent, 20);
        expect(s.pricePerKg, 40);
      },
    );

    test('the price per kg ignores bags without a weight or a price', () {
      final s = _year(
        [_coffee(1)],
        [
          _bag(1, DateTime(2026, 6, 1), price: 12, weight: 250),
          _bag(1, DateTime(2026, 6, 2), price: 50),
          _bag(1, DateTime(2026, 6, 3), weight: 1000),
        ],
      );
      expect(s.pricePerKg, closeTo(48, 1e-9));
      expect(
        _year(
          [_coffee(1)],
          [_bag(1, DateTime(2026, 6, 1), price: 5)],
        ).pricePerKg,
        isNull,
      );
    });
  });

  group('rhythm', () {
    test('grams a day need at least 30 days', () {
      // All time since 10 days ago: too soon to say.
      final recent = _all(
        [_coffee(1)],
        [_bag(1, DateTime(2026, 12, 8), weight: 250)],
      );
      expect(recent.gramsPerDay, isNull);
      // 31 days, both ends counted: 2026-11-18 to 2026-12-18.
      final s = _all(
        [_coffee(1)],
        [_bag(1, DateTime(2026, 11, 18), weight: 620)],
      );
      expect(s.gramsPerDay, 20);
    });

    test('grams a day are null without grams', () {
      expect(
        _year([_coffee(1)], [_bag(1, DateTime(2026, 6, 1))]).gramsPerDay,
        isNull,
      );
    });

    test('12 months count the days from the start of the period', () {
      // The period starts on 2026-01-01.
      final s = _year(
        [_coffee(1)],
        [_bag(1, DateTime(2026, 6, 1), weight: 3500)],
      );
      final days =
          DateTime.utc(
            2026,
            12,
            18,
          ).difference(DateTime.utc(2026, 1, 1)).inDays +
          1;
      expect(s.gramsPerDay, (3500 / days).round());
    });

    test('a bag lasts the median of the finished ones, for 250 g', () {
      Purchase done(int days, int weight) => _bag(
        1,
        DateTime(2026, 5, 1),
        weight: weight,
        opened: DateTime(2026, 5, 1),
        finished: DateTime(2026, 5, 1 + days),
      );
      // 250 g in 10 days, 250 g in 20 days, 500 g in 60 days (30 per 250 g).
      final s = _year(
        [_coffee(1)],
        [done(10, 250), done(20, 250), done(60, 500)],
      );
      expect(s.bagDays, 20);
      // An even number: the mean of the two in the middle.
      final even = _year([_coffee(1)], [done(10, 250), done(20, 250)]);
      expect(even.bagDays, 15);
    });

    test('a bag lasts needs two finished bags', () {
      final one = _bag(
        1,
        DateTime(2026, 5, 1),
        weight: 250,
        opened: DateTime(2026, 5, 1),
        finished: DateTime(2026, 5, 11),
      );
      expect(_year([_coffee(1)], [one]).bagDays, isNull);
    });

    test('a bag finished the day it was opened counts as one day', () {
      Purchase same() => _bag(
        1,
        DateTime(2026, 5, 1),
        weight: 250,
        opened: DateTime(2026, 5, 1),
        finished: DateTime(2026, 5, 1),
      );
      expect(_year([_coffee(1)], [same(), same()]).bagDays, 1);
    });
  });

  group('ratings', () {
    test('rows: 4.5 goes to 4 and 0.5 to 1', () {
      final coffees = [
        _coffee(1, rating: 5),
        _coffee(2, rating: 4.5),
        _coffee(3, rating: 4),
        _coffee(4, rating: 0.5),
        _coffee(5, rating: 2.5),
      ];
      final s = _all(coffees, []);
      expect(s.ratingRows, {5: 1, 4: 2, 3: 0, 2: 1, 1: 1});
      expect(s.ratedCount, 5);
      expect(s.ratingAverage, closeTo((5 + 4.5 + 4 + 0.5 + 2.5) / 5, 1e-9));
    });

    test('no rated coffee: no average', () {
      final s = _all([_coffee(1)], []);
      expect(s.ratedCount, 0);
      expect(s.ratingAverage, isNull);
      expect(s.topRated, isEmpty);
    });

    test(
      'top rated: rating, then the latest bag, then the name; ten at most',
      () {
        final coffees = [
          _coffee(1, name: 'B', rating: 4),
          _coffee(2, name: 'A', rating: 4),
          _coffee(3, name: 'C', rating: 5),
          _coffee(4, name: 'D', rating: 4),
          for (var i = 5; i < 16; i++) _coffee(i, name: 'X$i', rating: 1),
        ];
        final s = _all(coffees, [
          _bag(1, DateTime(2026, 5, 1)),
          _bag(2, DateTime(2026, 1, 1)),
          _bag(4, DateTime(2026, 8, 1)),
        ]);
        // C is best; then D (latest bag), B, A (older), and the 1-star ones.
        expect(s.topRated.map((c) => c.name).take(4), ['C', 'D', 'B', 'A']);
        expect(s.topRated.length, 10);
      },
    );
  });

  group('origins, roasters, roasts and processes', () {
    test('ties go to the most recent bag, then to the name', () {
      final coffees = [
        _coffee(1, roaster: 'Ciano', origins: [Origin(countryCode: 'CR')]),
        _coffee(2, roaster: 'D Origen', origins: [Origin(countryCode: 'GT')]),
      ];
      final bags = [
        _bag(1, DateTime(2026, 3, 1)),
        _bag(2, DateTime(2026, 5, 1)),
      ];
      final s = _all(coffees, bags);
      expect(s.countries, [('GT', 1), ('CR', 1)]);
      expect(s.roasters.map((r) => r.name), ['D Origen', 'Ciano']);
    });

    test('a country counts different coffees, not origins', () {
      final coffees = [
        _coffee(
          1,
          origins: [
            Origin(countryCode: 'ET'),
            Origin(countryCode: 'ET'),
          ],
        ),
        _coffee(
          2,
          origins: [
            Origin(countryCode: 'ET'),
            Origin(countryCode: 'CO'),
          ],
        ),
        _coffee(3, origins: [Origin(countryCode: 'CO')]),
        _coffee(4, origins: [Origin(countryCode: 'BR')]),
      ];
      final s = _all(coffees, []);
      // Colombia and Ethiopia tie on 2: by name.
      expect(s.countries, [('CO', 2), ('ET', 2), ('BR', 1)]);
    });

    test(
      'roasters group the bags of the period and leave out unknown ones',
      () {
        final coffees = [
          _coffee(1, name: 'A', roaster: 'Hola'),
          _coffee(2, name: 'B', roaster: 'Hola'),
          _coffee(3, name: 'C', roaster: 'Marks'),
          _coffee(4, name: 'D', roaster: null),
          _coffee(5, name: 'E', roaster: 'Nobody'),
        ];
        final s = _year(coffees, [
          _bag(1, DateTime(2026, 2, 1)),
          _bag(1, DateTime(2026, 3, 1)),
          _bag(2, DateTime(2026, 6, 1)),
          _bag(3, DateTime(2026, 4, 1)),
          _bag(4, DateTime(2026, 4, 1)),
          _bag(5, DateTime(2020, 4, 1)),
        ]);
        expect(s.roasters.map((r) => (r.name, r.bags)), [
          ('Hola', 3),
          ('Marks', 1),
        ]);
        // The coffee of the latest bag first, each coffee once.
        expect(s.roasters.first.covers.map((c) => c.name), ['B', 'A']);
      },
    );

    test('a roaster shows four covers at most', () {
      final coffees = [for (var i = 1; i <= 6; i++) _coffee(i, name: 'C$i')];
      final s = _all(coffees, [
        for (var i = 1; i <= 6; i++) _bag(i, DateTime(2026, i, 1)),
      ]);
      expect(s.roasters.single.covers.map((c) => c.name), [
        'C6',
        'C5',
        'C4',
        'C3',
      ]);
    });

    test('roasts count the coffees, from light to dark', () {
      final s = _all([
        _coffee(1, roast: RoastLevel.medium),
        _coffee(2, roast: RoastLevel.light),
        _coffee(3, roast: RoastLevel.light),
        _coffee(4),
      ], []);
      expect(s.roastCounts, {RoastLevel.light: 2, RoastLevel.medium: 1});
      expect(s.roastCounts.keys.toList(), [
        RoastLevel.light,
        RoastLevel.medium,
      ]);
    });

    test(
      'processes with more than four keep three and add the rest as Other',
      () {
        Coffee c(int id, ProcessMethod p) =>
            _coffee(id, origins: [Origin(process: p)]);
        final coffees = [
          c(1, ProcessMethod.washed),
          c(2, ProcessMethod.washed),
          c(3, ProcessMethod.washed),
          c(4, ProcessMethod.washed),
          c(5, ProcessMethod.natural),
          c(6, ProcessMethod.natural),
          c(7, ProcessMethod.natural),
          c(8, ProcessMethod.honey),
          c(9, ProcessMethod.honey),
          c(10, ProcessMethod.anaerobic),
          c(11, ProcessMethod.wetHulled),
        ];
        final s = _all(coffees, []);
        expect(s.processCounts, [
          (ProcessMethod.washed, 4),
          (ProcessMethod.natural, 3),
          (ProcessMethod.honey, 2),
          (ProcessMethod.other, 2),
        ]);
      },
    );

    test(
      'with Other already among the first three the rest is added there',
      () {
        Coffee c(int id, ProcessMethod p) =>
            _coffee(id, origins: [Origin(process: p)]);
        final coffees = [
          for (var i = 0; i < 5; i++) c(i + 1, ProcessMethod.washed),
          for (var i = 0; i < 4; i++) c(i + 10, ProcessMethod.other),
          for (var i = 0; i < 3; i++) c(i + 20, ProcessMethod.natural),
          c(30, ProcessMethod.honey),
          c(31, ProcessMethod.anaerobic),
        ];
        final s = _all(coffees, []);
        expect(s.processCounts, [
          (ProcessMethod.washed, 5),
          (ProcessMethod.other, 6),
          (ProcessMethod.natural, 3),
        ]);
      },
    );

    test('a blend counts in each of its processes', () {
      final s = _all([
        _coffee(
          1,
          origins: [
            Origin(process: ProcessMethod.washed),
            Origin(process: ProcessMethod.natural),
          ],
        ),
      ], []);
      expect(
        s.processCounts.map((e) => e.$1),
        containsAll([ProcessMethod.washed, ProcessMethod.natural]),
      );
    });
  });

  group('taste', () {
    test('is the mean of the coffees rated 4 or more, and null with one', () {
      final one = _all([_coffee(1, rating: 5, acidity: 4, body: 3)], []);
      expect(one.taste, isNull);

      final s = _all([
        _coffee(1, rating: 5, acidity: 4, body: 3, sweetness: 5),
        _coffee(2, rating: 4, acidity: 2),
        _coffee(3, rating: 3, acidity: 1, body: 1), // not rated 4 or more
      ], []);
      // Acidity (4+2)/2, body 3 alone, sweetness 5 alone, the others 0.
      expect(s.taste, [3.0, 3.0, 5.0, 0.0, 0.0]);
    });

    test('is null when the loved coffees have no sensory values', () {
      final s = _all([
        _coffee(1, rating: 5),
        _coffee(2, rating: 4.5, acidity: 3),
      ], []);
      expect(s.taste, isNull);
    });
  });

  test('an empty period has zeros and nothing else', () {
    final s = _year([_coffee(1)], []);
    expect(s.bagCount, 0);
    expect(s.spent, 0);
    expect(s.spendBars.length, 12);
    expect(s.gramsPerDay, isNull);
    expect(s.roasters, isEmpty);
    expect(s.countries, isEmpty);
  });

  group('the photos of You', () {
    Coffee coffee(int id, {double? rating, int day = 1}) => Coffee(
        id: id, name: 'C$id', rating: rating, createdAt: DateTime(2026, 1, day));
    List<int?> covers(List<Coffee> coffees) {
      final stats = computeStats(StatsData(coffees: coffees, purchases: const []), StatsPeriod.all,
          currency: 'EUR', now: DateTime(2026, 12, 21));
      return [for (final c in youCovers(stats, coffees)) c.id];
    }

    test('the three best rated', () {
      expect(
          covers([
            coffee(1, rating: 3),
            coffee(2, rating: 5),
            coffee(3, rating: 4),
            coffee(4, rating: 4.5),
            coffee(5, day: 9),
          ]),
          [2, 4, 3]);
    });

    test('with fewer than three rated, the last ones added follow', () {
      expect(covers([coffee(1, rating: 3), coffee(2, day: 5), coffee(3, day: 8), coffee(4)]),
          [1, 3, 2]);
      expect(covers([coffee(1)]), [1]);
      expect(covers([]), isEmpty);
    });
  });
}
