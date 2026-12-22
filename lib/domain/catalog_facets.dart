import 'coffee_filter.dart';
import 'enums.dart';

/// What the filters look at in one coffee of the Coffee DB.
class CatalogFacet {
  const CatalogFacet({
    required this.verified,
    this.roasterId,
    this.countries = const {},
    this.processes = const {},
    this.varieties = const {},
    this.bestFor = const {},
    this.notes = const {},
    this.specialty = false,
    this.decaf = false,
    this.composition,
    this.sca,
    this.altitudeMin,
    this.altitudeMax,
  });

  /// Reads a row of `catalog_coffees`. Lists are written as ",a,b," (notes as
  /// "|a|b|").
  factory CatalogFacet.fromRow(Map<String, Object?> row) {
    Set<String> list(String column, [String mark = ',']) => {
      for (final v in (row[column] as String? ?? '').split(mark))
        if (v.isNotEmpty) v,
    };
    return CatalogFacet(
      verified: row['verified'] == 1,
      roasterId: row['roaster_id'] as String?,
      countries: list('countries'),
      processes: list('processes'),
      varieties: list('varieties'),
      bestFor: list('best_for'),
      notes: list('notes', '|'),
      specialty: row['is_specialty'] == 1,
      decaf: row['is_decaf'] == 1,
      composition: row['composition'] as String?,
      sca: (row['sca_score'] as num?)?.toDouble(),
      altitudeMin: (row['altitude_min'] as num?)?.toInt(),
      altitudeMax: (row['altitude'] as num?)?.toInt(),
    );
  }

  final bool verified;
  final String? roasterId;
  final Set<String> countries;
  final Set<String> processes;

  /// Lower case.
  final Set<String> varieties;
  final Set<String> bestFor;

  /// Lower case.
  final Set<String> notes;
  final bool specialty;
  final bool decaf;
  final String? composition;
  final double? sca;
  final int? altitudeMin;
  final int? altitudeMax;

  /// Same rules as `CatalogDatabase._filterConditions`: inside a group one
  /// value is enough, every group has to hold.
  bool matches(CoffeeFilter f) {
    if (f.roasterIds.isNotEmpty && !f.roasterIds.contains(roasterId)) {
      return false;
    }
    if (f.countries.isNotEmpty && !f.countries.any(countries.contains)) {
      return false;
    }
    if (f.processes.isNotEmpty && !f.processes.any((p) => processes.contains(p.name))) {
      return false;
    }
    if (f.varieties.isNotEmpty && !f.varieties.any((v) => varieties.contains(v.toLowerCase()))) {
      return false;
    }
    // An "omni" roast is suitable for every method.
    if (f.bestFor.isNotEmpty &&
        !(bestFor.contains(BrewTarget.omni.name) ||
            f.bestFor.any((b) => bestFor.contains(b.name)))) {
      return false;
    }
    if (f.flavorCategories.isNotEmpty &&
        !f.flavorCategories.any((c) => c.descriptors.any((d) => notes.contains(d.toLowerCase())))) {
      return false;
    }
    if (f.specialty != null && specialty != f.specialty) return false;
    if (f.decaf != null && decaf != f.decaf) return false;
    if (f.composition != null && composition != f.composition!.name) {
      return false;
    }
    if (f.minSca != null && (sca == null || sca! < f.minSca!)) return false;
    if (f.minAltitude != null && (altitudeMax == null || altitudeMax! < f.minAltitude!)) {
      return false;
    }
    if (f.maxAltitude != null && (altitudeMin == null || altitudeMin! > f.maxAltitude!)) {
      return false;
    }
    return true;
  }
}

/// The coffees a set of filters would leave, without asking the database.
class CatalogFacets {
  const CatalogFacets(this.coffees);
  final List<CatalogFacet> coffees;

  /// How many coffees the results would show: the verified ones (and the
  /// unverified ones if [unverified]), or the unverified alone when there is
  /// no verified one.
  int count(CoffeeFilter f, {bool unverified = false}) {
    var verifiedCount = 0;
    var unverifiedCount = 0;
    for (final c in coffees) {
      if (!c.matches(f)) continue;
      if (c.verified) {
        verifiedCount++;
      } else {
        unverifiedCount++;
      }
    }
    if (verifiedCount == 0) return unverifiedCount;
    return unverified ? verifiedCount + unverifiedCount : verifiedCount;
  }

  /// Coffees per 100 m, from 0 to 2,500 (25 bars), ignoring the altitude of [f].
  List<int> altitudes(CoffeeFilter f) {
    final g = f.copyWith(minAltitude: null, maxAltitude: null);
    final bars = List.filled(25, 0);
    for (final c in coffees) {
      final low = c.altitudeMin;
      final high = c.altitudeMax;
      if (low == null || high == null || !c.matches(g)) continue;
      for (var k = 0; k < 25; k++) {
        final last = k == 24;
        if (low < (k + 1) * 100 || last) {
          if (high >= k * 100) bars[k]++;
        }
      }
    }
    return bars;
  }
}
