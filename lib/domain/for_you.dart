import 'catalog_coffee.dart';
import 'models.dart';
import 'tasting_words.dart';

/// Catalog coffees like the ones in [library], best first; at most [max].
List<CatalogEntry> forYou({
  required List<Coffee> library,
  required List<CatalogEntry> candidates,
  int max = 10,
}) {
  final liked = [
    for (final c in library)
      if (_weight(c) > 0) (coffee: c, weight: _weight(c)),
  ];
  final scored = <({CatalogEntry entry, int points})>[];
  for (final entry in candidates) {
    final c = entry.toCoffee();
    var points = 0;
    for (final (:coffee, :weight) in liked) {
      points += weight * _likeness(c, coffee);
    }
    if (points > 0) scored.add((entry: entry, points: points));
  }
  scored.sort((a, b) {
    final points = b.points.compareTo(a.points);
    return points != 0 ? points : b.entry.id.compareTo(a.entry.id);
  });
  final best = [for (final s in scored.take(max)) s.entry];
  return best.length < 3 ? const [] : best;
}

/// How much a coffee of the library says about what you like: nothing when you
/// would not buy it again or rated it 2 or less.
int _weight(Coffee c) {
  final rating = c.rating;
  if (c.wouldBuyAgain == false || (rating != null && rating <= 2)) return 0;
  return 1 +
      (c.isFavorite ? 2 : 0) +
      (c.wouldBuyAgain == true ? 1 : 0) +
      (rating != null && rating >= 4 ? 1 : 0);
}

/// How alike a candidate [c] and a coffee [b] of the library are.
int _likeness(Coffee c, Coffee b) {
  Set<String> countries(Coffee x) => {for (final o in x.origins) ?o.countryCode};
  Set<String> processes(Coffee x) => {for (final o in x.origins) ?o.process?.name};
  Set<String> notes(Coffee x) => {for (final n in x.roasterNotes) noteKey(n)};
  var likeness = 0;
  if (countries(c).intersection(countries(b)).isNotEmpty) likeness += 3;
  if (processes(c).intersection(processes(b)).isNotEmpty) likeness += 2;
  likeness += notes(c).intersection(notes(b)).length.clamp(0, 3);
  if (c.displayRoaster.toLowerCase() == b.displayRoaster.toLowerCase()) likeness += 1;
  return likeness;
}
