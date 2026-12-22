/// The shape of each item of the library in the cloud (its `data`): keys are
/// the SQLite column names.
library;

import '../../domain/enums.dart';
import '../db/schema.dart';

/// The columns of an item that travel as they are, with the value one takes
/// when `data` lacks it. [required] ones have none: without them the item
/// cannot be stored.
class ItemShape {
  const ItemShape(this.table, this.columns,
      {this.required = const {}, this.links = const {}, this.defaults = const {}});

  final String table;
  final List<String> columns;
  final Set<String> required;
  final Map<String, Object> defaults;

  /// Keys of `data` that are not columns: the coffee and the equipment the
  /// item belongs to (by uuid), or a coffee's components and formats.
  final Set<String> links;

  bool knows(String key) => columns.contains(key) || links.contains(key);

  /// The row for [data], or null when it cannot be stored.
  Map<String, Object?>? row(Map<String, Object?> data) {
    final row = <String, Object?>{};
    for (final column in columns) {
      var value = data[column];
      if (value is bool) value = value ? 1 : 0;
      value ??= defaults[column];
      if (value == null && required.contains(column)) return null;
      if (value != null && value is! num && value is! String) return null;
      row[column] = value;
    }
    return row;
  }

  /// What `data` holds that this version of the app does not know.
  Map<String, Object?> unknown(Map<String, Object?> data) => {
        for (final MapEntry(:key, :value) in data.entries)
          if (!knows(key)) key: value,
      };
}

/// The columns of `coffees` that travel: photo_path stays on the phone;
/// photo_id (which cloud photo) travels. `photo_local_id` never does.
final _coffeeColumns = [
  for (final c in coffeeColumnsV10)
    if (c != 'id' && c != 'uuid' && c != 'photo_path') c,
];

final originShape = ItemShape(
  'coffee_origins',
  [
    for (final c in originColumnsV10)
      if (c != 'id' && c != 'coffee_id') c,
  ],
  defaults: const {'position': 0},
);

const packageShape = ItemShape(
  'coffee_packages',
  ['position', 'form', 'weight_g', 'barcode'],
  required: {'form'},
  defaults: {'position': 0},
);

/// The shapes by kind. `settings` has no table.
final itemShapes = <String, ItemShape>{
  'coffee': ItemShape(
    'coffees',
    [..._coffeeColumns, 'photo_id'],
    required: const {'name', 'composition', 'created_at', 'updated_at'},
    defaults: {
      'limited_edition': 0,
      'discontinued': 0,
      'is_favorite': 0,
      'is_specialty': 0,
      'is_decaf': 0,
      'catalog_status': CatalogStatus.personal.name,
      'catalog_notice_shown': 0,
    },
    links: const {'origins', 'packages'},
  ),
  'equipment': const ItemShape(
    'equipment',
    ['name', 'type', 'grinder', 'notes', 'params_json', 'drinks_json', 'defaults_json', 'position'],
    required: {'name', 'type', 'params_json', 'drinks_json'},
    defaults: {'defaults_json': '{}', 'position': 0},
  ),
  'purchase': const ItemShape(
    'purchases',
    [
      'date', 'price', 'currency', 'weight_g', 'shop', 'roast_date', 'opened_date',
      'finished_date', 'notes', 'form',
    ],
    required: {'date'},
    defaults: {'currency': 'EUR'},
    links: {'coffee'},
  ),
  'recipe': const ItemShape(
    'recipes',
    ['drink', 'name', 'values_json', 'notes', 'rating', 'is_favorite', 'updated_at'],
    required: {'drink', 'values_json', 'updated_at'},
    defaults: {'is_favorite': 0},
    links: {'coffee', 'equipment'},
  ),
  'wishlist': const ItemShape(
    'wishlist',
    ['added_at', 'catalog_id', 'catalog_snapshot'],
    required: {'added_at'},
    links: {'coffee'},
  ),
};
