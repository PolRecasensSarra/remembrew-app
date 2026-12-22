import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart';
import '../../domain/duplicate_keys.dart' show normalizeText;
import '../../domain/enums.dart';
import '../../domain/flavor_wheel.dart';

/// One pill of Discover: a single value of a filter that is on.
class ActiveFilter {
  const ActiveFilter({
    required this.group,
    required this.value,
    required this.label,
    required this.without,
    this.flag,
  });

  /// `roaster`, `origin`, `process`, `flavour`, `method`, `composition`,
  /// `specialty`, `decaf`, `variety`, `altitude` or `sca`.
  final String group;
  final String value;
  final String label;

  /// The flag in front of the text, for countries.
  final String? flag;

  /// The filter without this value.
  final CoffeeFilter without;
}

/// "1,200" for 1200.
String thousands(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// The altitude as the pills and the menu write it: `200 – 1,000 m`,
/// `From 1,500 m`, `Up to 800 m`; null when there is none.
String? altitudeText(int? min, int? max) {
  if (min != null && max != null) {
    return '${thousands(min)} – ${thousands(max)} m';
  }
  if (min != null) return 'From ${thousands(min)} m';
  if (max != null) return 'Up to ${thousands(max)} m';
  return null;
}

/// The pills of the filters that are on, one per value, always in the same
/// order. [roasterNames] gives the name of each roaster by id.
List<ActiveFilter> activeFilters(CoffeeFilter f, Map<String, String> roasterNames) {
  return [
    for (final id
        in f.roasterIds.toList()
          ..sort((a, b) => (roasterNames[a] ?? a).compareTo(roasterNames[b] ?? b)))
      ActiveFilter(
        group: 'roaster',
        value: id,
        label: roasterNames[id] ?? '',
        without: f.copyWith(roasterIds: {...f.roasterIds}..remove(id)),
      ),
    for (final code
        in f.countries.toList()..sort((a, b) => countryName(a).compareTo(countryName(b))))
      ActiveFilter(
        group: 'origin',
        value: code,
        label: countryName(code),
        flag: countryByCode(code)?.flag,
        without: f.copyWith(countries: {...f.countries}..remove(code)),
      ),
    for (final p in ProcessMethod.values)
      if (f.processes.contains(p))
        ActiveFilter(
          group: 'process',
          value: p.name,
          label: p.label,
          without: f.copyWith(processes: {...f.processes}..remove(p)),
        ),
    for (final c in FlavorCategory.values)
      if (f.flavorCategories.contains(c))
        ActiveFilter(
          group: 'flavour',
          value: c.name,
          label: c.label,
          without: f.copyWith(flavorCategories: {...f.flavorCategories}..remove(c)),
        ),
    for (final t in BrewTarget.values)
      if (f.bestFor.contains(t))
        ActiveFilter(
          group: 'method',
          value: t.name,
          label: t.label,
          without: f.copyWith(bestFor: {...f.bestFor}..remove(t)),
        ),
    if (f.composition != null)
      ActiveFilter(
        group: 'composition',
        value: f.composition!.name,
        label: f.composition == Composition.blend ? 'Blend' : 'Single origin',
        without: f.copyWith(composition: null),
      ),
    if (f.specialty != null)
      ActiveFilter(
        group: 'specialty',
        value: 'specialty',
        label: 'Specialty',
        without: f.copyWith(specialty: null),
      ),
    if (f.decaf != null)
      ActiveFilter(
        group: 'decaf',
        value: f.decaf! ? 'decaf' : 'no-decaf',
        label: f.decaf! ? 'Decaf' : 'No decaf',
        without: f.copyWith(decaf: null),
      ),
    for (final v in f.varieties.toList()..sort(_byName))
      ActiveFilter(
        group: 'variety',
        value: v,
        label: v,
        without: f.copyWith(varieties: {...f.varieties}..remove(v)),
      ),
    if (f.minAltitude != null || f.maxAltitude != null)
      ActiveFilter(
        group: 'altitude',
        value: 'altitude',
        label: altitudeText(f.minAltitude, f.maxAltitude)!,
        without: f.copyWith(minAltitude: null, maxAltitude: null),
      ),
    if (f.minSca != null)
      ActiveFilter(
        group: 'sca',
        value: 'sca',
        label: 'SCA ${f.minSca!.round()}+',
        without: f.copyWith(minSca: null),
      ),
  ];
}

int _byName(String a, String b) {
  final n = normalizeText(a).compareTo(normalizeText(b));
  return n != 0 ? n : a.compareTo(b);
}
