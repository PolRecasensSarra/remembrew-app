import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/freshness_notifications.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/domain/stats.dart';

void main() {
  final roast = DateTime(2026, 11, 1);

  CoffeeListItem item(Coffee c,
          {DateTime? roastDate, DateTime? finished, DateTime? opened, BagState? state}) =>
      CoffeeListItem(c, roastDate, 1,
          roastDate: roastDate,
          openedDate: opened,
          finishedDate: finished,
          state: state ?? (finished != null ? BagState.finished : BagState.open),
          bagCount: 1);

  List<PlannedReminder> plan(List<CoffeeListItem> items, DateTime now) =>
      FreshnessNotifications.planReminders(items, now);

  test('a freshly roasted bag gets "ready" and "use soon" reminders at 10:00', () {
    final c = Coffee(id: 3, name: 'Kenya', bestFor: {BrewTarget.espresso});
    final r = plan([item(c, roastDate: roast, opened: roast)], roast);
    expect(r.map((e) => e.id), [31, 32]);
    expect(r[0].when, DateTime(2026, 11, 11, 10)); // 10 days of rest for espresso
    expect(r[0].title, 'Kenya is ready to brew');
    expect(r[1].title, 'Use Kenya soon');
    // Tapping either one opens the coffee.
    expect(r.map((e) => FreshnessNotifications.routeOf(e.payload)), ['/coffee/3', '/coffee/3']);
    expect(r[1].when.isAfter(r[0].when), isTrue);
    expect(r.every((e) => e.when.hour == 10 && e.when.minute == 0), isTrue);
  });

  test('reminders already in the past are skipped', () {
    final c = Coffee(id: 1, name: 'A', bestFor: {BrewTarget.filter});
    // Day 20: rested (5 days) but not yet in its last week.
    final r = plan([item(c, roastDate: roast)], roast.add(const Duration(days: 20)));
    expect(r.map((e) => e.id), [12]);
  });

  test('ready day at 10:00 itself is not scheduled again', () {
    final c = Coffee(id: 1, name: 'A', bestFor: {BrewTarget.filter});
    final r = plan([item(c, roastDate: roast)], DateTime(2026, 11, 6, 10));
    expect(r.map((e) => e.id), [12]);
  });

  test('ground coffee needs no rest, so it only gets "use soon"', () {
    final c = Coffee(id: 2, name: 'G', packages: [CoffeePackage(form: CoffeeForm.ground)]);
    expect(plan([item(c, roastDate: roast)], roast).map((e) => e.id), [22]);
  });

  test('no reminders without roast date, for finished bags or unsaved coffees', () {
    expect(plan([item(Coffee(id: 1, name: 'A'))], roast), isEmpty);
    expect(
        plan([item(Coffee(id: 1, name: 'A'), roastDate: roast, finished: roast)], roast), isEmpty);
    expect(plan([item(Coffee(name: 'A'), roastDate: roast)], roast), isEmpty);
  });

  test('nothing once the bag is past its best', () {
    final c = Coffee(id: 1, name: 'A');
    expect(plan([item(c, roastDate: roast)], roast.add(const Duration(days: 120))), isEmpty);
  });

  test('an open and an unopened bag of the same coffee get their own ids', () {
    final c = Coffee(id: 5, name: 'K', bestFor: {BrewTarget.espresso});
    final r = plan([
      item(c, roastDate: roast, opened: roast),
      item(c, roastDate: roast, state: BagState.unopened),
    ], roast);
    expect(r.map((e) => e.id), [51, 52, 53, 54]);
  });

  test('only bags at home get reminders', () {
    final c = Coffee(id: 1, name: 'A');
    expect(plan([item(c, roastDate: roast, state: BagState.none)], roast), isEmpty);
  });

  test('a notification opens only the routes it knows', () {
    expect(FreshnessNotifications.routeOf('wrapped'), '/wrapped');
    expect(FreshnessNotifications.routeOf('coffee/12'), '/coffee/12');
    for (final other in [null, '', 'coffee/', 'coffee/x', 'coffee/1/edit', '/settings']) {
      expect(FreshnessNotifications.routeOf(other), isNull, reason: '$other');
    }
  });

  test('ids are unique across several bags', () {
    final items = [
      for (var i = 1; i <= 3; i++) item(Coffee(id: i, name: 'C$i'), roastDate: roast),
    ];
    final ids = plan(items, roast).map((e) => e.id).toList();
    expect(ids.toSet().length, ids.length);
    expect(ids.length, 6);
  });

  group('the year in coffee', () {
    PlannedReminder? plan(DateTime now, {int coffees = 3}) => FreshnessNotifications.planWrapped(
          StatsData(
            coffees: [for (var i = 1; i <= coffees; i++) Coffee(id: i, name: 'C$i')],
            purchases: [
              for (var i = 1; i <= coffees; i++)
                Purchase(id: i, coffeeId: i, date: DateTime(2026, i)),
            ],
          ),
          now,
        );

    test('is announced once, on 1 December at 10:00', () {
      final r = plan(DateTime(2026, 8, 3))!;
      expect(r.id, 5);
      expect(r.when, DateTime(2026, 12, 1, 10));
      expect(r.title, 'Your 2026 in coffee');
      expect(r.body, "It's ready to open.");
      expect(r.payload, 'wrapped');
      expect(plan(DateTime(2026, 12, 1, 9, 59)), isNotNull);
      expect(plan(DateTime(2026, 12, 1, 10)), isNull);
      expect(plan(DateTime(2026, 12, 1, 10, 1)), isNull);
      // The bags of 2026 say nothing about 2027.
      expect(plan(DateTime(2027, 1, 10)), isNull);
    });

    test('needs three coffees', () {
      expect(plan(DateTime(2026, 8, 3), coffees: 2), isNull);
    });
  });
}
