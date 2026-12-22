import 'countries.dart';
import 'flavor_wheel.dart';
import 'models.dart';
import 'stats.dart';

/// The screens of Wrapped, in order.
enum WrappedSlide { open, coffees, kilos, world, height, year, taste, roaster, best, bag }

/// A coffee and the altitude it grew at.
class WrappedHeight {
  const WrappedHeight({required this.coffee, required this.meters, this.countryCode});
  final Coffee coffee;
  final int meters;

  /// Of the part of the coffee that grew that high.
  final String? countryCode;
}

/// A roaster, its bags of the year and its coffees, the most bought first.
class WrappedRoaster {
  const WrappedRoaster({required this.name, required this.bags, required this.coffees});
  final String name;
  final int bags;
  final List<Coffee> coffees;
}

/// A family of the flavour wheel, its words (the most tasted first) and its
/// part of everything tasted, from 0 to 1.
class WrappedFamily {
  const WrappedFamily({required this.category, required this.words, required this.share});
  final FlavorCategory category;
  final List<String> words;
  final double share;
}

/// A year in coffee.
class WrappedData {
  const WrappedData({
    required this.year,
    required this.coffees,
    required this.bagDates,
    required this.grams,
    required this.countries,
    required this.highs,
    required this.roasters,
    required this.top,
    required this.topBags,
    required this.families,
    required this.tagCount,
    required this.topTaste,
    required this.months,
    required this.bagDays,
    required this.busiest,
    required this.slides,
  });

  final int year;

  /// The different coffees, in the order of their first bag.
  final List<Coffee> coffees;

  /// The day each bag was bought, the first one first.
  final List<DateTime> bagDates;
  final int grams;

  /// Country codes and how many of the coffees come from each.
  final List<(String code, int n)> countries;

  /// The coffees with an altitude, the highest first.
  final List<WrappedHeight> highs;
  final List<WrappedRoaster> roasters;

  /// The most drunk coffees, five at most.
  final List<Coffee> top;

  /// The bags of the first of [top].
  final int topBags;

  /// Five at most.
  final List<WrappedFamily> families;
  final int tagCount;

  /// The word most coffees share.
  final String? topTaste;

  /// Bags bought in each month, January first.
  final List<int> months;

  /// The days a bag lasts; null when none was finished.
  final int? bagDays;

  /// The month (0–11) with the most bags; null when several have as many.
  final ({int month, int bags})? busiest;
  final List<WrappedSlide> slides;

  int get bagCount => bagDates.length;
}

/// A bag without a weight counts as one of these.
const _usualGrams = 250;

DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// The year to look back on, or null outside 1 December – 31 January.
int? wrappedYear(DateTime today) => switch (today.month) {
  DateTime.december => today.year,
  DateTime.january => today.year - 1,
  _ => null,
};

/// [list] in order; what ties stays in the order it had, which [List.sort]
/// does not promise.
List<T> _ranked<T>(Iterable<T> list, int Function(T a, T b) compare) {
  final indexed = list.indexed.toList()
    ..sort((a, b) {
      final c = compare(a.$2, b.$2);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final (_, x) in indexed) x];
}

/// How a flavour is written on the wheel, by its lower case.
final Map<String, String> _wheelWords = {
  for (final c in FlavorCategory.values)
    for (final d in c.descriptors) d.toLowerCase(): d,
};

/// Works out the year in coffee. Pure: no clock, no database. Null when there
/// is nothing to show.
WrappedData? computeWrapped(StatsData data, {required DateTime today}) {
  final year = wrappedYear(today);
  if (year == null) return null;
  final now = _day(today);
  final byId = {for (final c in data.coffees) c.id: c};

  final bags = _ranked(
    data.purchases.where(
      (p) => p.date.year == year && !_day(p.date).isAfter(now) && byId.containsKey(p.coffeeId),
    ),
    (a, b) {
      final byDate = _day(a.date).compareTo(_day(b.date));
      return byDate != 0 ? byDate : (a.id ?? 0).compareTo(b.id ?? 0);
    },
  );
  final coffees = [
    for (final id in {for (final p in bags) p.coffeeId}) byId[id]!,
  ];
  if (coffees.length < 3) return null;

  final bagsOf = <int, int>{};
  final drunk = <int, int>{};
  final lastBag = <int, int>{};
  for (final (i, p) in bags.indexed) {
    final weight = p.weightG ?? 0;
    bagsOf[p.coffeeId] = (bagsOf[p.coffeeId] ?? 0) + 1;
    drunk[p.coffeeId] = (drunk[p.coffeeId] ?? 0) + (weight > 0 ? weight : _usualGrams);
    lastBag[p.coffeeId] = i;
  }
  final grams = bags.fold(0, (sum, p) => sum + (p.weightG ?? 0));

  final countries = _countries(coffees);
  final highs = _ranked([
    for (final c in coffees) ?_height(c),
  ], (a, b) => b.meters.compareTo(a.meters));

  final roasterBags = <String, int>{};
  for (final p in bags) {
    final name = byId[p.coffeeId]!.displayRoaster;
    if (name == 'Unknown roaster') continue;
    roasterBags[name] = (roasterBags[name] ?? 0) + 1;
  }
  final roasters = [
    for (final e in _ranked(roasterBags.entries, (a, b) => b.value.compareTo(a.value)))
      WrappedRoaster(
        name: e.key,
        bags: e.value,
        coffees: _ranked(
          coffees.where((c) => c.displayRoaster == e.key),
          (a, b) => bagsOf[b.id]!.compareTo(bagsOf[a.id]!),
        ),
      ),
  ];

  final top = _ranked(coffees, (a, b) {
    final byGrams = drunk[b.id]!.compareTo(drunk[a.id]!);
    if (byGrams != 0) return byGrams;
    final byRating = (b.rating ?? 0).compareTo(a.rating ?? 0);
    return byRating != 0 ? byRating : lastBag[b.id]!.compareTo(lastBag[a.id]!);
  }).take(5).toList();

  final (:families, :tagCount, :topTaste) = _tastes(coffees);

  final months = List.filled(12, 0);
  for (final p in bags) {
    months[p.date.month - 1]++;
  }
  final most = months.reduce((a, b) => a > b ? a : b);
  final busiest = months.where((n) => n == most).length == 1
      ? (month: months.indexOf(most), bags: most)
      : null;

  final lasted = <int>[];
  for (final p in bags) {
    final opened = p.openedDate, finished = p.finishedDate;
    if (opened == null || finished == null) continue;
    if (_day(opened).isAfter(now) || _day(finished).isAfter(now)) continue;
    final days = _day(finished).difference(_day(opened)).inDays;
    lasted.add(days < 1 ? 1 : days);
  }
  lasted.sort();

  final weighed = bags.where((p) => (p.weightG ?? 0) > 0).length;
  bool shows(WrappedSlide slide) => switch (slide) {
    WrappedSlide.open || WrappedSlide.coffees || WrappedSlide.best || WrappedSlide.bag => true,
    WrappedSlide.kilos => grams >= 1000 && weighed >= bags.length * 0.75,
    WrappedSlide.world => countries.length >= 2,
    WrappedSlide.height => highs.length >= 3 && highs.first.meters > highs.last.meters,
    WrappedSlide.year => bags.length >= 4 && months.where((n) => n > 0).length >= 2,
    WrappedSlide.taste => tagCount >= 5 && families.length >= 2,
    WrappedSlide.roaster =>
      roasters.length >= 2 && roasters[0].bags >= 2 && roasters[0].bags > roasters[1].bags,
  };

  return WrappedData(
    year: year,
    coffees: coffees,
    bagDates: [for (final p in bags) p.date],
    grams: grams,
    countries: countries,
    highs: highs,
    roasters: roasters,
    top: top,
    topBags: bagsOf[top.first.id]!,
    families: families,
    tagCount: tagCount,
    topTaste: topTaste,
    months: months,
    bagDays: lasted.isEmpty ? null : lasted[lasted.length ~/ 2],
    busiest: busiest,
    slides: WrappedSlide.values.where(shows).toList(),
  );
}

List<(String, int)> _countries(List<Coffee> coffees) {
  final counts = <String, int>{};
  for (final c in coffees) {
    final codes = {for (final o in c.origins) ?countryByCode(o.countryCode)?.code}.toList()..sort();
    for (final code in codes) {
      counts[code] = (counts[code] ?? 0) + 1;
    }
  }
  return _ranked([
    for (final e in counts.entries) (e.key, e.value),
  ], (a, b) => b.$2.compareTo(a.$2));
}

/// The highest part of [coffee]; null when no altitude is known.
WrappedHeight? _height(Coffee coffee) {
  WrappedHeight? best;
  for (final o in coffee.origins) {
    final meters = o.altitudeMax ?? o.altitudeMin ?? 0;
    if (meters > (best?.meters ?? 0)) {
      best = WrappedHeight(
        coffee: coffee,
        meters: meters,
        countryCode: countryByCode(o.countryCode)?.code,
      );
    }
  }
  return best;
}

({List<WrappedFamily> families, int tagCount, String? topTaste}) _tastes(List<Coffee> coffees) {
  // By lower case: "honey " and "Honey" are the same word.
  final counts = <String, int>{};
  final written = <String, String>{};
  for (final c in coffees) {
    final own = <String>{};
    for (final tag in c.flavorTags) {
      final word = tag.trim();
      final key = word.toLowerCase();
      if (key.isEmpty || !own.add(key)) continue;
      counts[key] = (counts[key] ?? 0) + 1;
      written[key] ??= _wheelWords[key] ?? word[0].toUpperCase() + word.substring(1);
    }
  }
  final words = _ranked(counts.entries, (a, b) => b.value.compareTo(a.value));
  final total = counts.values.fold(0, (a, b) => a + b);
  final families = <WrappedFamily>[];
  for (final category in FlavorCategory.values) {
    final mine = words.where((w) => (categoryOfTag(w.key) ?? FlavorCategory.other) == category);
    if (mine.isEmpty) continue;
    families.add(
      WrappedFamily(
        category: category,
        words: [for (final w in mine) written[w.key]!],
        share: mine.fold(0, (sum, w) => sum + w.value) / total,
      ),
    );
  }
  return (
    families: _ranked(families, (a, b) => b.share.compareTo(a.share)).take(5).toList(),
    tagCount: total,
    topTaste: words.isEmpty ? null : written[words.first.key],
  );
}
