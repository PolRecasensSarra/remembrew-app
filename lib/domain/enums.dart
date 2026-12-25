/// Enumerations shared across the app. Each value has a stable [name]
/// (persisted in the database) and a human readable [label].
library;

import '../l10n/l10n.dart';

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
export 'enum_labels.dart';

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
  recent,
  rating,
  scaScore,
  name,
  lastPurchase;

  String get label => switch (this) {
    recent => l10n.sortDateAdded,
    rating => l10n.myRating,
    scaScore => l10n.scaScore,
    name => l10n.name,
    lastPurchase => l10n.sortLastPurchase,
  };

  /// Default direction (e.g. newest first, highest score first, A → Z).
  String get naturalOrder => switch (this) {
    recent => l10n.orderNewest,
    rating || scaScore => l10n.orderHighest,
    name => 'A → Z',
    lastPurchase => l10n.orderMostRecent,
  };

  /// The opposite direction.
  String get reversedOrder => switch (this) {
    recent || lastPurchase => l10n.orderOldest,
    rating || scaScore => l10n.orderLowest,
    name => 'Z → A',
  };

  String directionLabel(bool reversed) => reversed ? reversedOrder : naturalOrder;

  /// Short description such as "Date added · Newest first".
  String describe(bool reversed) => '$label · ${directionLabel(reversed)}';
}

/// Order of the Wishlist: a shopping list, so only what helps to find a
/// coffee in it.
enum WishlistSort {
  added,
  roaster,
  name;

  String get label => switch (this) {
    added => l10n.sortDateAdded,
    roaster => l10n.roaster,
    name => l10n.name,
  };
}

/// Where a coffee of the library stands in the shared catalog. Only the app
/// uses it; the name is what the database stores.
enum CatalogStatus {
  /// Only in this library (not sent, or sent and rejected).
  personal,
  waitingUpload,
  unverified,
  verified;
}
