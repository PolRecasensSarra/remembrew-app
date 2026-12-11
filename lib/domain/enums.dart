/// Enumerations shared across the app. Each value has a stable [name]
/// (persisted in the database) and a human readable [label].
library;

export '../data/catalog/catalog_schema.g.dart'
    show
        CoffeeForm,
        RoastLevel,
        ProcessMethod,
        Species,
        Composition,
        BrewTarget,
        Certification,
        DecafMethod;

T enumByName<T extends Enum>(List<T> values, String? name, T fallback) {
  if (name == null) return fallback;
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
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

/// Order of the Wishlist: a shopping list, so only what helps to find a
/// coffee in it.
enum WishlistSort {
  added('Date added'),
  roaster('Roaster'),
  name('Name');

  const WishlistSort(this.label);
  final String label;
}

/// Where a coffee of the library stands in the shared catalog. Only the app
/// uses it; the name is what the database stores.
enum CatalogStatus {
  /// Only in this library (not sent, or sent and rejected).
  personal('Personal'),
  waitingUpload('Waiting to upload'),
  unverified('Unverified'),
  verified('Verified');

  const CatalogStatus(this.label);
  final String label;
}
