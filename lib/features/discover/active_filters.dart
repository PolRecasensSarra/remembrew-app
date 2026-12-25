import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart';
import '../../domain/duplicate_keys.dart' show normalizeText;
import '../../domain/enums.dart';
import '../../domain/flavor_wheel.dart';
import '../../l10n/l10n.dart';

/// One pill of Discover or of the library: a single value of a filter that is
/// on.
class ActiveFilter {
  const ActiveFilter({
    required this.group,
    required this.value,
    required this.label,
    required this.without,
    this.flag,
    this.star = false,
  });

  /// `favourites`, `buy-again`, `rating`, `roaster`, `origin`, `process`,
  /// `flavour`, `method`, `form`, `composition`, `specialty`, `decaf`,
  /// `variety`, `altitude`, `sca`, `acidity`, `body`, `roast` or `equipment`.
  final String group;
  final String value;
  final String label;

  /// The flag in front of the text, for countries.
  final String? flag;

  /// Whether a star goes in front of the text, for my rating.
  final bool star;

  /// The filter without this value.
  final CoffeeFilter without;
}

/// "4" for 4 and "4.5" for 4.5, to tell them apart in the code.
String shortNumber(double n) => n % 1 == 0 ? '${n.toInt()}' : '$n';

/// The lowest rating asked for: `4.5+`, and `5` for the top one.
String ratingText(double min) => min >= 5 ? '5' : '${decimalText(min)}+';

/// The levels of the 1–5 scores of a tasting that the filters offer.
/// [id] tells them apart, [name] is for their own section and [full] stands
/// alone.
typedef TastingLevel = ({String id, String name, String full, NumRange<int> range});

List<TastingLevel> get acidityLevels => [
  (id: 'low', name: l10n.levelLowAcidity, full: l10n.lowAcidity, range: const NumRange(1, 2)),
  (
    id: 'medium',
    name: l10n.levelMediumAcidity,
    full: l10n.mediumAcidity,
    range: const NumRange(3, 3),
  ),
  (id: 'high', name: l10n.levelHighAcidity, full: l10n.highAcidity, range: const NumRange(4, 5)),
];
List<TastingLevel> get bodyLevels => [
  (id: 'light', name: l10n.levelLightBody, full: l10n.lightBody, range: const NumRange(1, 2)),
  (id: 'medium', name: l10n.levelMediumBody, full: l10n.mediumBody, range: const NumRange(3, 3)),
  (id: 'full', name: l10n.levelFullBody, full: l10n.fullBody, range: const NumRange(4, 5)),
];

/// The altitude as the pills and the menu write it: `200 – 1,000 m`,
/// `From 1,500 m`, `Up to 800 m`; null when there is none.
String? altitudeText(int? min, int? max) {
  if (min != null && max != null) {
    return l10n.altitudeRange(thousands(min), thousands(max));
  }
  if (min != null) return l10n.altitudeFrom(thousands(min));
  if (max != null) return l10n.altitudeTo(thousands(max));
  return null;
}

/// The pills of the filters that are on, one per value, always in the same
/// order. [roasterNames] gives the name of each roaster by id, and
/// [equipmentNames] that of each piece of equipment.
List<ActiveFilter> activeFilters(
  CoffeeFilter f,
  Map<String, String> roasterNames, {
  Map<int, String> equipmentNames = const {},
}) {
  return [
    if (f.favoritesOnly)
      ActiveFilter(
        group: 'favourites',
        value: 'favourites',
        label: l10n.favourites,
        without: f.copyWith(favoritesOnly: false),
      ),
    if (f.wouldBuyAgainOnly)
      ActiveFilter(
        group: 'buy-again',
        value: 'buy-again',
        label: l10n.wouldBuyAgain,
        without: f.copyWith(wouldBuyAgainOnly: false),
      ),
    if (f.minRating != null)
      ActiveFilter(
        group: 'rating',
        value: shortNumber(f.minRating!),
        label: ratingText(f.minRating!),
        star: true,
        without: f.copyWith(minRating: null),
      ),
    for (final id
        in f.roasterIds.toList()
          ..sort((a, b) => (roasterNames[a] ?? a).compareTo(roasterNames[b] ?? b)))
      ActiveFilter(
        group: 'roaster',
        value: id,
        label: roasterNames[id] ?? '',
        without: f.copyWith(roasterIds: {...f.roasterIds}..remove(id)),
      ),
    for (final r in f.roasters.toList()..sort(_byName))
      ActiveFilter(
        group: 'roaster',
        value: r,
        label: r,
        without: f.copyWith(roasters: {...f.roasters}..remove(r)),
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
    for (final x in CoffeeForm.values)
      if (f.forms.contains(x))
        ActiveFilter(
          group: 'form',
          value: x.name,
          label: x.label,
          without: f.copyWith(forms: {...f.forms}..remove(x)),
        ),
    if (f.composition != null)
      ActiveFilter(
        group: 'composition',
        value: f.composition!.name,
        label: f.composition == Composition.blend ? l10n.blend : l10n.singleOrigin,
        without: f.copyWith(composition: null),
      ),
    if (f.specialty != null)
      ActiveFilter(
        group: 'specialty',
        value: f.specialty! ? 'specialty' : 'not-specialty',
        label: f.specialty! ? l10n.specialty : l10n.notSpecialty,
        without: f.copyWith(specialty: null),
      ),
    if (f.decaf != null)
      ActiveFilter(
        group: 'decaf',
        value: f.decaf! ? 'decaf' : 'no-decaf',
        label: f.decaf! ? l10n.decaf : l10n.noDecaf,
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
    for (final level in acidityLevels)
      if (f.acidity == level.range)
        ActiveFilter(
          group: 'acidity',
          value: level.id,
          label: level.full,
          without: f.copyWith(acidity: const NumRange<int>()),
        ),
    for (final level in bodyLevels)
      if (f.body == level.range)
        ActiveFilter(
          group: 'body',
          value: level.id,
          label: level.full,
          without: f.copyWith(body: const NumRange<int>()),
        ),
    for (final r in RoastLevel.values)
      if (f.roastLevels.contains(r))
        ActiveFilter(
          group: 'roast',
          value: r.name,
          label: r.roastLabel,
          without: f.copyWith(roastLevels: {...f.roastLevels}..remove(r)),
        ),
    for (final id
        in f.equipmentIds.toList()
          ..sort((a, b) => _byName(equipmentNames[a] ?? '', equipmentNames[b] ?? '')))
      ActiveFilter(
        group: 'equipment',
        value: '$id',
        label: equipmentNames[id] ?? '',
        without: f.copyWith(equipmentIds: {...f.equipmentIds}..remove(id)),
      ),
  ];
}

int _byName(String a, String b) {
  final n = normalizeText(a).compareTo(normalizeText(b));
  return n != 0 ? n : a.compareTo(b);
}
