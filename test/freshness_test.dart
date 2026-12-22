import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/freshness.dart';
import 'package:remembrew/domain/models.dart';

void main() {
  final roast = DateTime(2026, 11, 1);
  Freshness f(Coffee c, int day, {DateTime? opened}) => Freshness.of(c,
      roastDate: roast, openedDate: opened, now: roast.add(Duration(days: day)))!;

  final espresso = Coffee(name: 'E', bestFor: {BrewTarget.espresso});
  final filter = Coffee(name: 'F', bestFor: {BrewTarget.filter});
  final ground = Coffee(name: 'G', packages: [CoffeePackage(form: CoffeeForm.ground)]);

  group('rest days', () {
    test('espresso and milk roasts rest 10 days', () {
      expect(Freshness.restDaysFor(espresso), 10);
      expect(Freshness.restDaysFor(Coffee(bestFor: {BrewTarget.milk})), 10);
    });

    test('filter-style methods rest 5 days', () {
      for (final t in [
        BrewTarget.filter,
        BrewTarget.frenchPress,
        BrewTarget.aeroPress,
        BrewTarget.coldBrew,
      ]) {
        expect(Freshness.restDaysFor(Coffee(bestFor: {t})), 5, reason: t.name);
      }
    });

    test('omni, mixed, moka-only and unknown rest 7 days', () {
      expect(Freshness.restDaysFor(Coffee(bestFor: {BrewTarget.omni})), 7);
      expect(Freshness.restDaysFor(Coffee(bestFor: {BrewTarget.espresso, BrewTarget.filter})), 7);
      expect(Freshness.restDaysFor(Coffee(bestFor: {BrewTarget.moka})), 7);
      expect(Freshness.restDaysFor(Coffee()), 7);
    });

    test('ground coffee never rests, whatever it is for', () {
      expect(Freshness.restDaysFor(ground), 0);
      expect(
          Freshness.restDaysFor(Coffee(packages: [CoffeePackage(form: CoffeeForm.ground)], bestFor: {BrewTarget.espresso})),
          0);
    });
  });

  group('stages', () {
    test('espresso beans rest 10 days, then 6 weeks at their best', () {
      expect(f(espresso, 3).stage, FreshnessStage.resting);
      expect(f(espresso, 9).stage, FreshnessStage.resting);
      expect(f(espresso, 10).stage, FreshnessStage.peak);
      expect(f(espresso, 34).stage, FreshnessStage.peak);
      expect(f(espresso, 35).stage, FreshnessStage.useSoon);
      expect(f(espresso, 41).stage, FreshnessStage.useSoon);
      expect(f(espresso, 42).stage, FreshnessStage.past);
    });

    test('key dates are exposed', () {
      final x = f(espresso, 12);
      expect(x.roastDate, roast);
      expect(x.readyOn, DateTime(2026, 11, 11));
      expect(x.useSoonFrom, DateTime(2026, 12, 6));
      expect(x.bestUntil, DateTime(2026, 12, 13));
      expect(x.daysSinceRoast, 12);
    });

    test('opening the bag caps the window at 30 days for beans', () {
      final opened = roast.add(const Duration(days: 6));
      expect(f(filter, 10, opened: opened).bestUntil, roast.add(const Duration(days: 36)));
      // Opening late does not extend the 6 weeks after roasting.
      final late = roast.add(const Duration(days: 30));
      expect(f(filter, 31, opened: late).bestUntil, roast.add(const Duration(days: 42)));
    });

    test('ground coffee: a month sealed, a week once opened', () {
      expect(f(ground, 0).stage, FreshnessStage.peak);
      expect(f(ground, 0).bestUntil, roast.add(const Duration(days: 30)));
      expect(f(ground, 9, opened: roast.add(const Duration(days: 2))).stage, FreshnessStage.past);
      // Opened on the roast day: the whole week is "use soon".
      expect(f(ground, 0, opened: roast).stage, FreshnessStage.useSoon);
    });

    test('windows stay ordered even with an odd opening date', () {
      // Opened (by mistake) long before the roast date.
      final x = f(espresso, 10, opened: roast.subtract(const Duration(days: 25)));
      expect(x.readyOn.isAfter(x.useSoonFrom), isFalse);
      expect(x.useSoonFrom.isAfter(x.bestUntil), isFalse);
      expect(x.bestUntil, x.readyOn);
      expect(x.stage, FreshnessStage.past);
    });

    test('time of day is ignored', () {
      final x = Freshness.of(espresso,
          roastDate: DateTime(2026, 11, 1, 23, 59), now: DateTime(2026, 11, 2, 0, 1))!;
      expect(x.daysSinceRoast, 1);
      expect(x.roastDate, roast);
    });

    test('a clock change moves no date (Spain: 25 October and 28 March)', () {
      final autumn = Freshness.of(espresso,
          roastDate: DateTime(2026, 10, 20), now: DateTime(2026, 10, 27))!;
      expect(autumn.readyOn, DateTime(2026, 10, 30));
      expect(autumn.bestUntil, DateTime(2026, 12, 1));
      expect(autumn.summary, 'Resting · ready in 3 days');
      final spring = Freshness.of(espresso,
          roastDate: DateTime(2027, 3, 20), now: DateTime(2027, 3, 27))!;
      expect(spring.bestUntil, DateTime(2027, 5, 1));
      expect(spring.summary, 'Resting · ready in 3 days');
    });

    test('no roast date or a finished bag: no freshness', () {
      expect(Freshness.of(Coffee(name: 'X'), roastDate: null), isNull);
      expect(Freshness.of(espresso, roastDate: roast, finishedDate: roast), isNull);
    });
  });

  group('summary', () {
    test('resting counts down to the ready day', () {
      expect(f(espresso, 3).summary, 'Resting · ready in 7 days');
      expect(f(espresso, 9).summary, 'Resting · ready tomorrow');
    });

    test('at its best shows the day since roasting', () {
      expect(f(espresso, 10).summary, 'At its best · day 10');
    });

    test('use soon counts the days left', () {
      expect(f(espresso, 35).summary, 'Use soon · 7 days left');
      expect(f(espresso, 40).summary, 'Use soon · 2 days left');
      expect(f(espresso, 41).summary, 'Use soon · last day');
    });

    test('past its best keeps counting days', () {
      expect(f(espresso, 50).summary, 'Past its best · day 50');
    });
  });

  group('freshnessOfCurrent', () {
    test('null without purchases', () {
      expect(freshnessOfCurrent(CoffeeDetail(espresso, [], [], {})), isNull);
    });

    test('uses the open bag, not the latest bought', () {
      final sealed = Purchase(id: 2, coffeeId: 1, date: DateTime(2026, 2), roastDate: DateTime(2020));
      final open = Purchase(
          id: 1, coffeeId: 1, date: DateTime(2026, 1), roastDate: DateTime.now(), openedDate: DateTime.now());
      final x = freshnessOfCurrent(CoffeeDetail(espresso, [sealed, open], [], {}))!;
      expect(x.stage, FreshnessStage.resting);
    });

    test('no freshness once every bag is finished', () {
      final p = Purchase(coffeeId: 1, roastDate: roast, finishedDate: roast);
      expect(freshnessOfCurrent(CoffeeDetail(espresso, [p], [], {})), isNull);
    });
  });
}
