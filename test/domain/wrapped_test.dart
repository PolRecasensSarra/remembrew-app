import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/flavor_wheel.dart';
import 'package:remembrew/domain/tasting_words.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/domain/stats.dart';
import 'package:remembrew/domain/wrapped.dart';

import '../features/wrapped_people.dart';

/// The families of the prototype that have another name here.
const _families = {
  'cocoa': FlavorCategory.nuttyCocoa,
  'sour': FlavorCategory.sourFermented,
  'green': FlavorCategory.greenVegetative,
};

Coffee _coffee(
  int id, {
  String? name,
  String? roaster,
  double? rating,
  List<String> tags = const [],
  List<Origin>? origins,
}) => Coffee(
  id: id,
  name: name ?? 'C$id',
  roaster: roaster,
  rating: rating,
  flavorTags: tags,
  origins: origins,
);

var _nextId = 0;

Purchase _bag(
  int coffee, {
  DateTime? date,
  int? grams = 250,
  DateTime? opened,
  DateTime? finished,
}) => Purchase(
  id: ++_nextId,
  coffeeId: coffee,
  date: date ?? DateTime(2026, 3, 1),
  weightG: grams,
  openedDate: opened,
  finishedDate: finished,
);

WrappedData? _wrap(List<Coffee> coffees, List<Purchase> bags, {DateTime? today}) =>
    computeWrapped(StatsData(coffees: coffees, purchases: bags), today: today ?? DateTime(2026, 12, 22));

/// Three coffees with nothing written, one bag each.
WrappedData _three(List<Coffee> coffees, {List<Purchase>? bags}) =>
    _wrap(coffees, bags ?? [for (final c in coffees) _bag(c.id!)])!;

List<int> _ids(Iterable<Coffee> coffees) => [for (final c in coffees) c.id!];

void main() {
  test('gives the same as the prototype for its four people, on six days', () {
    final cases = (wrappedFixture('esperat.json')! as List).cast<Map<String, dynamic>>();
    expect(cases, hasLength(24));
    for (final c in cases) {
      final what = '${c['who']} on ${c['today']}';
      final data = computeWrapped(
        person(c['who'] as String),
        today: DateTime.parse(c['today'] as String),
      );
      final want = c['out'] as Map<String, dynamic>?;
      if (want == null) {
        expect(data, isNull, reason: what);
        continue;
      }
      List<int> theirs(Iterable<Coffee> coffees) => [for (final c in coffees) c.id! - 1];
      expect(
        {
          'year': data!.year,
          'screens': [for (final s in data.slides) s.name],
          'coffees': theirs(data.coffees),
          'bags': data.bagCount,
          'grams': data.grams,
          'countries': [for (final (code, n) in data.countries) [code, n]],
          'highs': theirs(data.highs.map((h) => h.coffee)),
          'roasters': [
            for (final r in data.roasters)
              {'name': r.name, 'n': r.bags, 'coffees': theirs(r.coffees)},
          ],
          'top': theirs(data.top),
          'topBags': data.topBags,
          'tags': data.tagCount,
          'topTaste': data.topTaste,
          'months': data.months,
          'bagDays': data.bagDays,
        },
        {
          for (final key in const [
            'year', 'screens', 'coffees', 'bags', 'grams', 'countries', 'highs', 'roasters', //
            'top', 'topBags', 'tags', 'topTaste', 'months', 'bagDays',
          ])
            key: want[key],
        },
        reason: what,
      );
      expect(_busiestOf(data), want['busiest'], reason: what);
      final families = (want['families'] as List).cast<Map<String, dynamic>>();
      expect(data.families, hasLength(families.length), reason: what);
      for (final (i, f) in families.indexed) {
        final (:category, :words) = _familyOf(f);
        expect(data.families[i].category, category, reason: what);
        expect(data.families[i].words, words, reason: what);
        expect(data.families[i].share, closeTo(f['share'] as num, .0001), reason: what);
      }
    }
  });

  test('is out from 1 December to 31 January, always about the same year', () {
    for (final (who, days) in [('full', 62), ('june', 62), ('few', 62), ('two', 0)]) {
      final data = person(who);
      final out = <DateTime>[];
      for (
        var day = DateTime(2026, 11, 15, 12);
        !day.isAfter(DateTime(2027, 2, 5, 12));
        day = DateTime(day.year, day.month, day.day + 1, 12)
      ) {
        final wrapped = computeWrapped(data, today: day);
        if (wrapped == null) continue;
        expect(wrapped.year, 2026);
        out.add(day);
      }
      expect(out, hasLength(days), reason: who);
      if (days == 0) continue;
      expect(out.first, DateTime(2026, 12, 1, 12));
      expect(out.last, DateTime(2027, 1, 31, 12));
    }
  });

  group('the bags', () {
    final coffees = [for (var i = 1; i <= 4; i++) _coffee(i)];

    test('count until today, by the day and not the hour', () {
      final bags = [
        _bag(1, date: DateTime(2026, 1, 1)),
        _bag(2, date: DateTime(2026, 12, 31, 23, 59)),
        _bag(3, date: DateTime(2026, 6, 1)),
        // Other years.
        _bag(4, date: DateTime(2025, 12, 31, 23, 59)),
        _bag(4, date: DateTime(2027, 1, 1)),
      ];
      expect(_wrap(coffees, bags, today: DateTime(2026, 12, 30, 23)), isNull);
      final data = _wrap(coffees, bags, today: DateTime(2026, 12, 31, 8))!;
      expect(_ids(data.coffees), [1, 3, 2]);
      expect(data.months, [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1]);
      expect(_wrap(coffees, bags, today: DateTime(2027, 1, 31))!.bagCount, 3);
    });

    test('of a coffee that is gone are left out', () {
      expect(_wrap(coffees, [_bag(1), _bag(2), _bag(99)]), isNull);
      expect(_wrap(coffees, [_bag(1), _bag(2), _bag(3), _bag(99)])!.bagCount, 3);
    });

    test('of the same day go in the order they were written', () {
      final first = _bag(2, date: DateTime(2026, 3, 1, 20)), second = _bag(1, date: DateTime(2026, 3, 1, 9));
      expect(_ids(_wrap(coffees, [second, _bag(3, date: DateTime(2026, 4)), first])!.coffees), [2, 1, 3]);
    });

    test('last the middle number of days, one at least, never with a future date', () {
      DateTime d(int day) => DateTime(2026, 12, day);
      WrappedData of(List<(int, int)> days) => _wrap(coffees, [
        _bag(1),
        _bag(2),
        _bag(3),
        for (final (a, b) in days) _bag(1, opened: d(a), finished: d(b)),
      ])!;
      expect(of([]).bagDays, isNull);
      expect(of([(1, 1)]).bagDays, 1);
      expect(of([(1, 3), (1, 11)]).bagDays, 10);
      expect(of([(1, 3), (1, 11), (1, 6)]).bagDays, 5);
      // Finished tomorrow: as if it was not.
      expect(of([(1, 22), (1, 23)]).bagDays, 21);
      expect(of([(1, 23)]).bagDays, isNull);
      // Only opened.
      expect(_three(coffees, bags: [_bag(1, opened: d(1)), _bag(2), _bag(3)]).bagDays, isNull);
    });

    test('have a busiest month only when it is alone', () {
      final march = [for (var i = 1; i <= 3; i++) _bag(i, date: DateTime(2026, 3, i))];
      expect(_wrap(coffees, march)!.busiest, (month: 2, bags: 3));
      final may = [for (var i = 1; i <= 3; i++) _bag(i, date: DateTime(2026, 5, i))];
      expect(_wrap(coffees, [...march, ...may])!.busiest, isNull);
    });
  });

  group('the coffee of the year', () {
    test('is the one drunk the most: 1 kg beats two bags of 250 g', () {
      final data = _wrap(
        [for (var i = 1; i <= 3; i++) _coffee(i)],
        [_bag(1), _bag(1), _bag(2, grams: 1000), _bag(3)],
      )!;
      expect(_ids(data.top), [2, 1, 3]);
      expect(data.topBags, 1);
    });

    test('counts 250 g for a bag without a weight, only to choose it', () {
      final data = _wrap(
        [for (var i = 1; i <= 3; i++) _coffee(i)],
        [_bag(1, grams: 200), _bag(2, grams: null), _bag(3, grams: 0), _bag(3, grams: 1)],
      )!;
      expect(_ids(data.top), [3, 2, 1]);
      expect(data.grams, 201);
    });

    test('on a tie is the best rated, then the last one bought', () {
      final bags = [
        _bag(1, date: DateTime(2026, 2)),
        _bag(2, date: DateTime(2026, 5)),
        _bag(3, date: DateTime(2026, 4)),
        _bag(4, date: DateTime(2026, 5)),
      ];
      final data = _wrap([_coffee(1, rating: 3), _coffee(2), _coffee(3), _coffee(4)], bags)!;
      // 4 was written after 2 on the same day.
      expect(_ids(data.top), [1, 4, 2, 3]);
    });

    test('has four more behind it at most', () {
      final data = _three([for (var i = 1; i <= 7; i++) _coffee(i)]);
      expect(data.top, hasLength(5));
    });
  });

  group('the roasters', () {
    test('leave out the unknown one', () {
      final data = _wrap(
        [_coffee(1), _coffee(2, roaster: ''), _coffee(3, roaster: 'Nomad')],
        [_bag(1), _bag(1), _bag(2), _bag(3)],
      )!;
      expect([for (final r in data.roasters) r.name], ['Nomad']);
      expect(data.slides, isNot(contains(WrappedSlide.roaster)));
    });

    test('need a clear winner with two bags for their screen', () {
      final coffees = [
        _coffee(1, roaster: 'A'),
        _coffee(2, roaster: 'B'),
        _coffee(3, roaster: 'A'),
        _coffee(4),
      ];
      bool shown(List<int> bags) =>
          _wrap(coffees, [for (final id in bags) _bag(id)])!.slides.contains(WrappedSlide.roaster);
      expect(shown([1, 2, 3]), isTrue);
      expect(shown([1, 2, 3, 2]), isFalse);
      expect(shown([1, 2, 4]), isFalse);
      // One roaster alone.
      expect(shown([1, 3, 4]), isFalse);
      final data = _wrap(coffees, [_bag(1), _bag(3), _bag(3), _bag(2)])!;
      expect(data.roasters.first.bags, 3);
      expect(_ids(data.roasters.first.coffees), [3, 1]);
    });
  });

  group('the origins', () {
    test('count each country once for a coffee, and only the known ones', () {
      final data = _three([
        _coffee(1, origins: [Origin(countryCode: 'KE'), Origin(countryCode: 'KE')]),
        _coffee(2, origins: [Origin(countryCode: 'ET'), Origin(countryCode: 'BR')]),
        _coffee(3, origins: [Origin(countryCode: 'ET'), Origin(countryCode: 'XX'), Origin()]),
      ]);
      expect(data.countries, [('ET', 2), ('KE', 1), ('BR', 1)]);
    });

    test('need two countries for the globe', () {
      List<Coffee> from(List<String> codes) => [
        for (final (i, code) in codes.indexed)
          _coffee(i + 1, origins: [Origin(countryCode: code)]),
      ];
      expect(_three(from(['KE', 'KE', 'KE'])).slides, isNot(contains(WrappedSlide.world)));
      expect(_three(from(['KE', 'KE', 'CO'])).slides, contains(WrappedSlide.world));
    });

    test('are as high as their highest part', () {
      final data = _three([
        _coffee(
          1,
          origins: [
            Origin(countryCode: 'BR', altitudeMin: 900),
            Origin(countryCode: 'ET', altitudeMin: 1800, altitudeMax: 2200),
          ],
        ),
        _coffee(2, origins: [Origin(altitudeMin: 2200)]),
        _coffee(3, origins: [Origin(countryCode: 'KE', altitudeMin: 0)]),
      ]);
      expect([for (final h in data.highs) (h.coffee.id, h.meters, h.countryCode)], [
        (1, 2200, 'ET'),
        (2, 2200, null),
      ]);
    });

    test('need three altitudes that are not the same for the mountain', () {
      bool shown(List<int?> meters) => _three([
        for (final (i, m) in meters.indexed) _coffee(i + 1, origins: [Origin(altitudeMin: m)]),
      ]).slides.contains(WrappedSlide.height);
      expect(shown([1500, 1500, 1500]), isFalse);
      expect(shown([1500, 1500, 1501]), isTrue);
      expect(shown([1500, 1600, null]), isFalse);
    });
  });

  group('the taste', () {
    test('counts any word, the same however it is written', () {
      final data = _three([
        _coffee(1, tags: ['honey ', 'Honey', 'Winey', '  ']),
        _coffee(2, tags: ['HONEY', 'grandma cake']),
        _coffee(3, tags: ['Grandma Cake']),
      ]);
      expect(data.tagCount, 5);
      expect(data.topTaste, 'Honey');
      expect({for (final f in data.families) f.category: f.words}, {
        FlavorCategory.sweet: ['Honey'],
        FlavorCategory.other: ['Grandma cake'],
        categoryOfTag('Winey'): ['Winey'],
      });
      expect(data.families.map((f) => f.share), [.4, .4, .2]);
      // As many of both: in the order of the wheel.
      expect(data.families.first.category, FlavorCategory.sweet);
    });

    test('needs five words of two families for its screen', () {
      bool shown(List<List<String>> tags) => _three([
        for (final (i, t) in tags.indexed) _coffee(i + 1, tags: t),
      ]).slides.contains(WrappedSlide.taste);
      expect(shown([['Honey', 'Caramel'], ['Honey'], ['Jasmine']]), isFalse);
      expect(shown([['Honey', 'Caramel'], ['Honey'], ['Jasmine', 'Honey']]), isTrue);
      expect(shown([['Honey', 'Caramel'], ['Honey'], ['Caramel', 'Honey']]), isFalse);
    });

    test('has five families at most', () {
      final data = _three([
        _coffee(1, tags: [for (final c in FlavorCategory.values) c.descriptors.first]),
        _coffee(2),
        _coffee(3),
      ]);
      expect(data.families, hasLength(5));
      expect(data.families.first.share, closeTo(1 / 9, 1e-9));
    });
  });

  test('the kilos need a kilo, and a weight in three bags of every four', () {
    bool shown(List<int?> grams) => _wrap(
      [for (var i = 1; i <= 4; i++) _coffee(i)],
      [for (final (i, g) in grams.indexed) _bag(i + 1, grams: g)],
    )!.slides.contains(WrappedSlide.kilos);
    expect(shown([250, 250, 250, 249]), isFalse);
    expect(shown([250, 250, 250, 250]), isTrue);
    expect(shown([500, 500, 500, null]), isTrue);
    expect(shown([1000, 1000, null, 0]), isFalse);
  });

  test('the branch needs four bags in two months', () {
    bool shown(List<int> months) => _wrap(
      [for (var i = 1; i <= 3; i++) _coffee(i)],
      [for (final (i, m) in months.indexed) _bag(i % 3 + 1, date: DateTime(2026, m))],
    )!.slides.contains(WrappedSlide.year);
    expect(shown([1, 2, 3]), isFalse);
    expect(shown([1, 1, 1, 1]), isFalse);
    expect(shown([1, 1, 1, 2]), isTrue);
  });
}

Object? _busiestOf(WrappedData data) => switch (data.busiest) {
  null => null,
  (:final month, :final bags) => {'month': month, 'n': bags},
};

({FlavorCategory category, List<String> words}) _familyOf(Map<String, dynamic> f) => (
  category: _families[f['family']] ?? FlavorCategory.values.byName(f['family'] as String),
  words: (f['words'] as List).cast<String>(),
);
