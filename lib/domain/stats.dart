import '../l10n/l10n.dart';
import 'countries.dart';
import 'enums.dart';
import 'models.dart';

/// The period the Stats screen looks at.
enum StatsPeriod {
  year,
  all;

  String get label => switch (this) {
    year => l10n.period12Months,
    all => l10n.periodAll,
  };
}

/// Everything the Stats screen needs, read in one go.
class StatsData {
  const StatsData({required this.coffees, required this.purchases});
  final List<Coffee> coffees;
  final List<Purchase> purchases;
}

/// A roaster with the bags bought from it in the period.
class StatsRoaster {
  const StatsRoaster({
    required this.name,
    required this.bags,
    required this.covers,
  });
  final String name;
  final int bags;

  /// Up to four of its coffees, the most recently bought first.
  final List<Coffee> covers;
}

/// The five sensory axes, in the order of the radar.
typedef StatsTaste = List<double>;

/// Every number of the Stats screen for one period.
class StatsSummary {
  const StatsSummary({
    required this.coffeeCount,
    required this.bagCount,
    required this.grams,
    required this.spendBars,
    required this.spent,
    required this.spendAverage,
    required this.pricePerKg,
    required this.gramsPerDay,
    required this.bagDays,
    required this.topRated,
    required this.ratedCount,
    required this.ratingAverage,
    required this.ratingRows,
    required this.countries,
    required this.roasters,
    required this.taste,
    required this.roastCounts,
    required this.processCounts,
  });

  final int coffeeCount;
  final int bagCount;
  final int grams;

  /// One bar per month (12 months) or per year (All time, the last 6).
  final List<(DateTime start, double amount)> spendBars;
  final double spent;
  final double spendAverage;
  final double? pricePerKg;
  final int? gramsPerDay;
  final int? bagDays;
  final List<Coffee> topRated;
  final int ratedCount;
  final double? ratingAverage;

  /// Coffees per row, from 5 down to 1.
  final Map<int, int> ratingRows;

  /// Country code and the number of different coffees from it.
  final List<(String code, int n)> countries;
  final List<StatsRoaster> roasters;

  /// Acidity, body, sweetness, bitterness, aftertaste; null with too little data.
  final StatsTaste? taste;
  final Map<RoastLevel, int> roastCounts;
  final List<(ProcessMethod process, int n)> processCounts;
}

DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

int _daysBetween(DateTime a, DateTime b) => _day(b).difference(_day(a)).inDays;

/// The first day of the 12 months that end with the month of [now].
DateTime statsYearStart(DateTime now) => DateTime(now.year, now.month - 11, 1);

/// Works out the Stats of [period]. Pure: no database, no clock.
StatsSummary computeStats(
  StatsData data,
  StatsPeriod period, {
  required String currency,
  required DateTime now,
}) {
  final isYear = period == StatsPeriod.year;
  final start = statsYearStart(now);
  bool inPeriod(DateTime d) =>
      !isYear || (!d.isBefore(start) && !d.isAfter(now));

  final bags = [
    for (final p in data.purchases)
      if (inPeriod(p.date)) p,
  ];
  final bagCoffeeIds = {for (final p in bags) p.coffeeId};
  final coffees = [
    for (final c in data.coffees)
      if (!isYear || bagCoffeeIds.contains(c.id) || inPeriod(c.createdAt)) c,
  ];
  final byId = {for (final c in data.coffees) c.id: c};

  // The most recent bag of each coffee, whatever its period.
  final lastBag = <int, DateTime>{};
  for (final p in data.purchases) {
    final cur = lastBag[p.coffeeId];
    if (cur == null || p.date.isAfter(cur)) lastBag[p.coffeeId] = p.date;
  }

  final grams = bags.fold<int>(0, (a, p) => a + (p.weightG ?? 0));

  // Spending.
  final bars = <(DateTime, double)>[];
  if (isYear) {
    for (var i = 0; i < 12; i++) {
      final m = DateTime(start.year, start.month + i, 1);
      var amount = 0.0;
      for (final p in bags) {
        if (p.currency == currency &&
            p.price != null &&
            p.date.year == m.year &&
            p.date.month == m.month) {
          amount += p.price!;
        }
      }
      bars.add((m, amount));
    }
  } else if (bags.isNotEmpty) {
    final first = bags.map((p) => p.date.year).reduce((a, b) => a < b ? a : b);
    for (var y = first; y <= now.year; y++) {
      var amount = 0.0;
      for (final p in bags) {
        if (p.currency == currency && p.price != null && p.date.year == y) {
          amount += p.price!;
        }
      }
      bars.add((DateTime(y, 1, 1), amount));
    }
  }
  final spendBars = !isYear && bars.length > 6
      ? bars.sublist(bars.length - 6)
      : bars;
  final spent = spendBars.fold<double>(0, (a, b) => a + b.$2);
  final spendAverage = spendBars.isEmpty ? 0.0 : spent / spendBars.length;

  // €/kg: only bags with both a price and a weight, in the chosen currency.
  var kgPrice = 0.0;
  var kgGrams = 0;
  for (final p in bags) {
    if (p.currency == currency && p.price != null && (p.weightG ?? 0) > 0) {
      kgPrice += p.price!;
      kgGrams += p.weightG!;
    }
  }
  final pricePerKg = kgGrams == 0 ? null : kgPrice / kgGrams * 1000;

  // Grams a day.
  int? gramsPerDay;
  if (grams > 0) {
    final from = isYear
        ? start
        : bags.map((p) => p.date).reduce((a, b) => a.isBefore(b) ? a : b);
    final days = _daysBetween(from, now) + 1;
    if (days >= 30) gramsPerDay = (grams / days).round();
  }

  // Days a 250 g bag lasts: the median of the finished bags.
  final lasts = <double>[];
  for (final p in bags) {
    if (p.openedDate != null &&
        p.finishedDate != null &&
        (p.weightG ?? 0) > 0) {
      final days = _daysBetween(p.openedDate!, p.finishedDate!);
      lasts.add((days < 1 ? 1 : days) * 250 / p.weightG!);
    }
  }
  int? bagDays;
  if (lasts.length >= 2) {
    lasts.sort();
    final mid = lasts.length ~/ 2;
    final median = lasts.length.isOdd
        ? lasts[mid]
        : (lasts[mid - 1] + lasts[mid]) / 2;
    bagDays = median.round();
  }

  // Ratings.
  final rated = [
    for (final c in coffees)
      if (c.rating != null) c,
  ];
  final top = [...rated]
    ..sort((a, b) {
      final byRating = b.rating!.compareTo(a.rating!);
      if (byRating != 0) return byRating;
      final ad = lastBag[a.id], bd = lastBag[b.id];
      if (ad != bd) {
        if (ad == null) return 1;
        if (bd == null) return -1;
        return bd.compareTo(ad);
      }
      return a.name.compareTo(b.name);
    });
  final ratingRows = {for (var i = 5; i >= 1; i--) i: 0};
  for (final c in rated) {
    final row = c.rating!.floor().clamp(1, 5);
    ratingRows[row] = ratingRows[row]! + 1;
  }
  final ratingAverage = rated.isEmpty
      ? null
      : rated.fold<double>(0, (a, c) => a + c.rating!) / rated.length;

  // Origins.
  // Ties go to the group with the most recent bag, then to the name.
  DateTime? latestOf(Iterable<int> ids) {
    DateTime? best;
    for (final id in ids) {
      final d = lastBag[id];
      if (d != null && (best == null || d.isAfter(best))) best = d;
    }
    return best;
  }

  int byRecent(DateTime? a, DateTime? b) {
    if (a == b) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return b.compareTo(a);
  }

  final byCountry = <String, Set<int>>{};
  for (final c in coffees) {
    for (final o in c.origins) {
      final code = o.countryCode;
      if (code != null && code.isNotEmpty) (byCountry[code] ??= {}).add(c.id!);
    }
  }
  final countries = [for (final e in byCountry.entries) (e.key, e.value.length)]
    ..sort((a, b) {
      final byN = b.$2.compareTo(a.$2);
      if (byN != 0) return byN;
      final byDate = byRecent(
        latestOf(byCountry[a.$1]!),
        latestOf(byCountry[b.$1]!),
      );
      return byDate != 0
          ? byDate
          : countryName(a.$1).compareTo(countryName(b.$1));
    });

  // Roasters.
  final roasterBags = <String, List<Purchase>>{};
  for (final p in bags) {
    final c = byId[p.coffeeId];
    if (c == null) continue;
    if (!c.hasRoaster) continue;
    final name = c.displayRoaster;
    (roasterBags[name] ??= []).add(p);
  }
  final roasters =
      [
        for (final e in roasterBags.entries)
          StatsRoaster(
            name: e.key,
            bags: e.value.length,
            covers: _covers(e.value, byId),
          ),
      ]..sort((a, b) {
        final byN = b.bags.compareTo(a.bags);
        if (byN != 0) return byN;
        DateTime? last(String n) => roasterBags[n]!
            .map((p) => p.date)
            .reduce((x, y) => x.isAfter(y) ? x : y);
        final byDate = byRecent(last(a.name), last(b.name));
        return byDate != 0 ? byDate : a.name.compareTo(b.name);
      });

  // Taste of the coffees rated 4 or more.
  final loved = [
    for (final c in rated)
      if (c.rating! >= 4) c,
  ];
  StatsTaste? taste;
  int? axis(Coffee c, int i) => switch (i) {
    0 => c.acidity,
    1 => c.body,
    2 => c.sweetness,
    3 => c.bitterness,
    _ => c.aftertaste,
  };
  final withAxes = loved.where(
    (c) => [for (var i = 0; i < 5; i++) axis(c, i)].any((v) => v != null),
  );
  if (withAxes.length >= 2) {
    taste = [
      for (var i = 0; i < 5; i++)
        () {
          final v = [
            for (final c in loved)
              if (axis(c, i) != null) axis(c, i)!,
          ];
          return v.isEmpty ? 0.0 : v.reduce((a, b) => a + b) / v.length;
        }(),
    ];
  }

  // Roasts and processes.
  final roastCounts = <RoastLevel, int>{};
  for (final r in RoastLevel.values) {
    final n = coffees.where((c) => c.roastLevel == r).length;
    if (n > 0) roastCounts[r] = n;
  }
  final procCoffees = <ProcessMethod, Set<int>>{};
  for (final c in coffees) {
    for (final o in c.origins) {
      if (o.process != null) (procCoffees[o.process!] ??= {}).add(c.id!);
    }
  }
  var processCounts =
      [for (final e in procCoffees.entries) (e.key, e.value.length)]
        ..sort((a, b) {
          final byN = b.$2.compareTo(a.$2);
          if (byN != 0) return byN;
          final byDate = byRecent(
            latestOf(procCoffees[a.$1]!),
            latestOf(procCoffees[b.$1]!),
          );
          return byDate != 0 ? byDate : a.$1.name.compareTo(b.$1.name);
        });
  if (processCounts.length > 4) {
    final head = processCounts.sublist(0, 3);
    final rest = processCounts.sublist(3).fold<int>(0, (a, e) => a + e.$2);
    final otherAt = head.indexWhere((e) => e.$1 == ProcessMethod.other);
    if (otherAt >= 0) {
      head[otherAt] = (ProcessMethod.other, head[otherAt].$2 + rest);
      processCounts = head;
    } else {
      processCounts = [...head, (ProcessMethod.other, rest)];
    }
  }

  return StatsSummary(
    coffeeCount: coffees.length,
    bagCount: bags.length,
    grams: grams,
    spendBars: spendBars,
    spent: spent,
    spendAverage: spendAverage,
    pricePerKg: pricePerKg,
    gramsPerDay: gramsPerDay,
    bagDays: bagDays,
    topRated: top.take(10).toList(),
    ratedCount: rated.length,
    ratingAverage: ratingAverage,
    ratingRows: ratingRows,
    countries: countries,
    roasters: roasters,
    taste: taste,
    roastCounts: roastCounts,
    processCounts: processCounts,
  );
}

/// Up to four different coffees of [bags], the most recently bought first.
List<Coffee> _covers(List<Purchase> bags, Map<int?, Coffee> byId) {
  final sorted = [...bags]..sort((a, b) => b.date.compareTo(a.date));
  final seen = <int>{};
  final out = <Coffee>[];
  for (final p in sorted) {
    final c = byId[p.coffeeId];
    if (c != null && seen.add(p.coffeeId)) out.add(c);
    if (out.length == 4) break;
  }
  return out;
}

/// The coffees whose photos the You tab shows, at most three: the best rated
/// and, when there are fewer, the last ones added.
List<Coffee> youCovers(StatsSummary stats, List<Coffee> coffees) {
  final recent = [...coffees]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  final seen = <int?>{};
  return [
    for (final c in [...stats.topRated, ...recent])
      if (seen.add(c.id)) c,
  ].take(3).toList();
}
