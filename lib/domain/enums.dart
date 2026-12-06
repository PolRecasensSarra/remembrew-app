/// Enumerations shared across the app. Each value has a stable [name]
/// (persisted in the database) and a human readable [label].
library;

T enumByName<T extends Enum>(List<T> values, String? name, T fallback) {
  if (name == null) return fallback;
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

enum CoffeeForm {
  wholeBean('Whole bean'),
  ground('Ground');

  const CoffeeForm(this.label);
  final String label;
}

enum RoastLevel {
  light('Light'),
  mediumLight('Medium-light'),
  medium('Medium'),
  mediumDark('Medium-dark'),
  dark('Dark');

  const RoastLevel(this.label);
  final String label;
}

enum ProcessMethod {
  washed('Washed'),
  natural('Natural'),
  honey('Honey'),
  anaerobic('Anaerobic'),
  carbonicMaceration('Carbonic maceration'),
  wetHulled('Wet-hulled'),
  experimental('Experimental'),
  other('Other');

  const ProcessMethod(this.label);
  final String label;
}

enum Species {
  arabica('100% Arabica'),
  robusta('100% Robusta'),
  arabicaRobusta('Arabica / Robusta'),
  other('Other');

  const Species(this.label);
  final String label;
}

enum Composition {
  singleOrigin('Single origin'),
  blend('Blend');

  const Composition(this.label);
  final String label;
}

/// What a coffee is recommended for, as specialty roasters label it.
/// Describes the coffee itself, independent of the user's equipment.
enum BrewTarget {
  espresso('Espresso'),
  milk('Milk drinks'),
  filter('Filter'),
  frenchPress('French press'),
  aeroPress('AeroPress'),
  moka('Moka pot'),
  coldBrew('Cold brew'),
  omni('Omni');

  const BrewTarget(this.label);
  final String label;
}

/// What a specialty roast is developed for. Roasters rarely say light or
/// dark; they label the roast by its use: for filter, for espresso, or
/// omni (both). Derived from [BrewTarget]s, never stored.
enum RoastProfile {
  filter('Filter roast'),
  espresso('Espresso roast'),
  omni('Omni roast');

  const RoastProfile(this.label);
  final String label;
}

/// Drinks of the original Magnifica-only model (schema v1). Only used to
/// migrate old databases and backups into equipment recipes.
enum LegacyDrink {
  espresso('Espresso'),
  coffeeWithMilk('Coffee with milk'),
  long('Long'),
  filterStyle('Filter style'),
  americano('Americano');

  const LegacyDrink(this.label);
  final String label;
}

enum SortOption {
  recent('Date added', 'Newest first', 'Oldest first'),
  rating('My rating', 'Highest first', 'Lowest first'),
  scaScore('SCA score', 'Highest first', 'Lowest first'),
  name('Name', 'A → Z', 'Z → A'),
  lastPurchase('Last purchase', 'Most recent first', 'Oldest first');

  const SortOption(this.label, this.naturalOrder, this.reversedOrder);
  final String label;

  /// Default direction (e.g. newest first, highest score first, A → Z).
  final String naturalOrder;

  /// The opposite direction.
  final String reversedOrder;

  String directionLabel(bool reversed) => reversed ? reversedOrder : naturalOrder;

  /// Short description such as "Date added · Newest first".
  String describe(bool reversed) => '$label · ${directionLabel(reversed)}';
}
