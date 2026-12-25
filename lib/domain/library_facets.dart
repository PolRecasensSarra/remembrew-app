import 'coffee_filter.dart';
import 'enums.dart';
import 'flavor_wheel.dart';
import 'models.dart';
import 'tasting_words.dart';

Set<FlavorCategory> flavoursOf(Coffee c) =>
    familiesOf([...c.flavorTags, ...c.aromaTags, ...c.roasterNotes]);

/// What the filters look at in one coffee of the library.
class LibraryFacet {
  LibraryFacet(this.coffee, {this.bags = const [], this.equipmentIds = const {}})
    : flavours = flavoursOf(coffee);

  final Coffee coffee;

  /// Every bag ever bought: its form (the coffee's when it does not say) and
  /// whether it is still at home.
  final List<({CoffeeForm form, bool atHome})> bags;

  /// The equipment of its recipes.
  final Set<int> equipmentIds;

  /// The families of its notes, the user's and the roaster's.
  final Set<FlavorCategory> flavours;

  /// Everything but the form, which depends on the shelf. The same rules as
  /// `buildFilterClause`.
  bool _matches(CoffeeFilter f) {
    final c = coffee;
    bool within(int? v, NumRange<int> r) =>
        r.isOpen || (v != null && (r.min == null || v >= r.min!) && (r.max == null || v <= r.max!));

    if (f.favoritesOnly && !c.isFavorite) return false;
    if (f.wouldBuyAgainOnly && c.wouldBuyAgain != true) return false;
    if (f.minRating != null && (c.rating == null || c.rating! < f.minRating!)) return false;
    if (f.minSca != null && (c.scaScore == null || c.scaScore! < f.minSca!)) return false;
    if (f.countries.isNotEmpty && !c.origins.any((o) => f.countries.contains(o.countryCode))) {
      return false;
    }
    if (f.roasters.isNotEmpty && !f.roasters.contains(c.roaster)) return false;
    if (f.flavorCategories.isNotEmpty && !f.flavorCategories.any(flavours.contains)) return false;
    if (f.processes.isNotEmpty && !c.origins.any((o) => f.processes.contains(o.process))) {
      return false;
    }
    // An "omni" roast is suitable for every method.
    if (f.bestFor.isNotEmpty &&
        !c.bestFor.contains(BrewTarget.omni) &&
        !f.bestFor.any(c.bestFor.contains)) {
      return false;
    }
    if (f.composition != null && c.composition != f.composition) return false;
    if (f.specialty != null && c.isSpecialty != f.specialty) return false;
    if (f.decaf != null && c.isDecaf != f.decaf) return false;
    if (!within(c.acidity, f.acidity) || !within(c.body, f.body)) return false;
    if ((f.minAltitude != null || f.maxAltitude != null) &&
        !c.origins.any((o) {
          final low = o.altitudeMin ?? o.altitudeMax;
          final high = o.altitudeMax ?? o.altitudeMin;
          return low != null &&
              high! >= (f.minAltitude ?? 0) &&
              (f.maxAltitude == null || low <= f.maxAltitude!);
        })) {
      return false;
    }
    if (f.roastLevels.isNotEmpty && !f.roastLevels.contains(c.roastLevel)) return false;
    if (f.equipmentIds.isNotEmpty && !f.equipmentIds.any(equipmentIds.contains)) return false;
    return true;
  }

  /// What it adds to the number over the list: 1 per coffee in the library, 1
  /// per bag at home.
  int count(CoffeeFilter f) {
    if (!_matches(f)) return 0;
    bool wanted(CoffeeForm form) => f.forms.isEmpty || f.forms.contains(form);
    if (f.shelf == ShelfView.atHome) {
      return bags.where((b) => b.atHome && wanted(b.form)).length;
    }
    if (f.forms.isEmpty) return 1;
    final forms = bags.isEmpty ? coffee.packages.map((p) => p.form) : bags.map((b) => b.form);
    return forms.any(wanted) ? 1 : 0;
  }
}

/// The library as its filter menu needs it: how much a set of filters would
/// leave, without asking the database.
class LibraryFacets {
  const LibraryFacets(this.coffees);
  final List<LibraryFacet> coffees;

  int count(CoffeeFilter f) => coffees.fold(0, (n, c) => n + c.count(f));

  /// Coffees per 100 m, from 0 to 2,500 (25 bars), ignoring the altitude of [f].
  List<int> altitudes(CoffeeFilter f) {
    final g = f.copyWith(minAltitude: null, maxAltitude: null);
    final bars = List.filled(25, 0);
    for (final c in coffees) {
      if (c.count(g) == 0) continue;
      for (var k = 0; k < 25; k++) {
        final hit = c.coffee.origins.any((o) {
          final low = o.altitudeMin ?? o.altitudeMax;
          final high = o.altitudeMax ?? o.altitudeMin;
          return low != null && (low < (k + 1) * 100 || k == 24) && high! >= k * 100;
        });
        if (hit) bars[k]++;
      }
    }
    return bars;
  }

  static List<String> _mostFirst(Iterable<String> values) {
    final n = <String, int>{};
    for (final v in values) {
      n[v] = (n[v] ?? 0) + 1;
    }
    return n.keys.toList()..sort((a, b) {
      final more = n[b]!.compareTo(n[a]!);
      return more != 0 ? more : a.toLowerCase().compareTo(b.toLowerCase());
    });
  }

  /// The countries of the library (codes), the one with most coffees first.
  List<String> get countries =>
      _mostFirst([for (final c in coffees) ...{for (final o in c.coffee.origins) ?o.countryCode}]);

  /// Its roasters, the one with most coffees first.
  List<String> get roasters => _mostFirst([
    for (final c in coffees)
      if ((c.coffee.roaster ?? '').isNotEmpty) c.coffee.roaster!,
  ]);
}
