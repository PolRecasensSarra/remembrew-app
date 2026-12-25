import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/remembrew_icons.dart';
import '../l10n/l10n.dart';
import 'uuid_v7.dart';

/// The uuid of a row, or null (a new one is made) when it has none.
String? _uuidOf(Map<String, Object?> r) {
  final u = r['uuid'];
  return u is String && u.isNotEmpty ? u : null;
}

/// Kind of equipment. Each type comes with a template of typical
/// parameters and drinks that the user can then change freely.
enum EquipmentType {
  superAutomatic(RemembrewIcons.superAutomatic),
  espressoMachine(RemembrewIcons.espressoMachine),
  pourOver(RemembrewIcons.filter),
  immersion(RemembrewIcons.frenchPress),
  moka(RemembrewIcons.moka),
  other(Icons.handyman_outlined);

  const EquipmentType(this.icon);
  final IconData icon;

  String get label => switch (this) {
        superAutomatic => l10n.typeSuperAutomatic,
        espressoMachine => l10n.typeEspresso,
        pourOver => l10n.typePourOver,
        immersion => l10n.typeImmersion,
        moka => l10n.typeMoka,
        other => l10n.typeOther,
      };

  /// Whether a separate grinder is usually involved.
  bool get usesExternalGrinder => this != EquipmentType.superAutomatic;
}

enum ParamKind {
  level,
  number,
  grind,
  text,
  choice;

  String get label => switch (this) {
        level => l10n.kindLevel,
        number => l10n.kindNumber,
        grind => l10n.kindGrind,
        text => l10n.kindText,
        choice => l10n.kindChoice,
      };
}

/// The names of the templates, which are saved in English, in the language of
/// the app. What the user wrote stays as it is.
String equipmentTerm(String name) => switch (name) {
      'Temperature' => l10n.termTemperature,
      'Coffee strength' => l10n.termStrength,
      'Coffee amount' => l10n.termAmount,
      'Grind' => l10n.termGrind,
      'Volume' => l10n.termVolume,
      'Dose' => l10n.termDose,
      'Yield' => l10n.termYield,
      'Time' => l10n.termTime,
      'Water temperature' => l10n.termWaterTemperature,
      'Water' => l10n.termWater,
      'Bloom' => l10n.termBloom,
      'Total time' => l10n.termTotalTime,
      'Steep time' => l10n.termSteepTime,
      'Heat' => l10n.termHeat,
      'With milk' => l10n.drinkWithMilk,
      'Filter' => l10n.drinkFilter,
      'Regular' => l10n.drinkRegular,
      'Concentrate' => l10n.drinkConcentrate,
      'Coffee with milk' => l10n.drinkCoffeeWithMilk,
      'Long' => l10n.drinkLong,
      'Filter style' => l10n.drinkFilterStyle,
      _ => name,
    };

/// One configurable setting of a piece of equipment (e.g. "Temperature",
/// level 1–3, or "Dose", number in g).
class EquipmentParam {
  EquipmentParam({
    required this.key,
    required this.label,
    required this.kind,
    this.min,
    this.max,
    this.step,
    this.unit,
    List<String>? options,
  }) : options = options ?? [];

  /// Stable id used as the key of recipe values. Never changes when the
  /// label is renamed.
  final String key;
  String label;
  ParamKind kind;
  num? min;
  num? max;
  num? step;
  String? unit;
  List<String> options;

  num get effectiveMin => min ?? 1;
  num get effectiveMax => max ?? (kind == ParamKind.level ? 3 : 10);

  /// Formats a stored value for display, e.g. "2/3", "18 g", "Grind 4".
  String format(Object? value) {
    if (value == null || (value is String && value.isEmpty)) return '–';
    switch (kind) {
      case ParamKind.level:
        return '${value is num ? _n(value) : value}/${_n(effectiveMax)}';
      case ParamKind.number:
        final v = value is num ? _n(value) : '$value';
        return unit == null || unit!.isEmpty ? v : '$v $unit';
      case ParamKind.grind:
        return value is num ? _n(value) : '$value';
      case ParamKind.text:
      case ParamKind.choice:
        return '$value';
    }
  }

  static String _n(num v) => decimalText(v);

  /// [label] in the language of the app.
  String get title => equipmentTerm(label);

  Map<String, Object?> toJson() => {
        'key': key,
        'label': label,
        'kind': kind.name,
        if (min != null) 'min': min,
        if (max != null) 'max': max,
        if (step != null) 'step': step,
        if (unit != null) 'unit': unit,
        if (options.isNotEmpty) 'options': options,
      };

  factory EquipmentParam.fromJson(Map<String, dynamic> j) => EquipmentParam(
        key: j['key'] as String,
        label: j['label'] as String? ?? '',
        kind: ParamKind.values.firstWhere((k) => k.name == j['kind'],
            orElse: () => ParamKind.text),
        min: j['min'] as num?,
        max: j['max'] as num?,
        step: j['step'] as num?,
        unit: j['unit'] as String?,
        options: ((j['options'] as List?) ?? const []).map((e) => '$e').toList(),
      );

  EquipmentParam copy() => EquipmentParam.fromJson(toJson());
}

/// A machine or brewer the user owns (e.g. "Magnifica Start", "V60").
class Equipment {
  Equipment({
    this.id,
    String? uuid,
    required this.name,
    required this.type,
    this.grinder,
    this.notes,
    List<EquipmentParam>? params,
    List<String>? drinks,
    Map<String, num>? drinkVolumes,
    this.position = 0,
  })  : uuid = uuid ?? newUuidV7(),
        params = params ?? [],
        drinks = drinks ?? [],
        drinkVolumes = drinkVolumes ?? {};

  int? id;
  String uuid;
  String name;
  EquipmentType type;

  /// Grinder used with it (for equipment without a built-in grinder).
  String? grinder;
  String? notes;
  List<EquipmentParam> params;
  List<String> drinks;

  /// Millilitres each drink pours (drink name → ml). A drink is only a name
  /// and a volume: every other value belongs to the recipe.
  Map<String, num> drinkVolumes;
  int position;

  /// The setting that holds the volume in ml: the one keyed `volume`, else
  /// the first number setting measured in ml.
  EquipmentParam? get volumeParam {
    EquipmentParam? ml;
    for (final p in params) {
      if (p.key == 'volume') return p;
      if (ml == null && p.kind == ParamKind.number && p.unit?.trim().toLowerCase() == 'ml') {
        ml = p;
      }
    }
    return ml;
  }

  EquipmentParam? param(String key) {
    for (final p in params) {
      if (p.key == key) return p;
    }
    return null;
  }

  Map<String, Object?> toRow() => {
        if (id != null) 'id': id,
        'uuid': uuid,
        'name': name.trim(),
        'type': type.name,
        'grinder': grinder,
        'notes': notes,
        'params_json': jsonEncode(params.map((p) => p.toJson()).toList()),
        'drinks_json': jsonEncode(drinks),
        // Column name kept from when drinks held every default value.
        'defaults_json': jsonEncode(drinkVolumes),
        'position': position,
      };

  factory Equipment.fromRow(Map<String, Object?> r) {
    final params = [
      for (final p in (jsonDecode(r['params_json'] as String? ?? '[]') as List))
        EquipmentParam.fromJson(Map<String, dynamic>.from(p as Map)),
    ];
    final e = Equipment(
        id: (r['id'] as num?)?.toInt(),
        uuid: _uuidOf(r),
        name: r['name'] as String? ?? '',
        type: EquipmentType.values.firstWhere((t) => t.name == r['type'],
            orElse: () => EquipmentType.other),
        grinder: r['grinder'] as String?,
        notes: r['notes'] as String?,
        params: params,
        drinks: ((jsonDecode(r['drinks_json'] as String? ?? '[]') as List))
            .map((e) => '$e')
            .toList(),
        position: (r['position'] as num?)?.toInt() ?? 0,
      );
    e.drinkVolumes = _decodeVolumes(r['defaults_json'], e.volumeParam?.key);
    return e;
  }

  /// Reads `{drink: ml}`. Rows from before v5 (and older backups) hold
  /// `{drink: {param key: value}}`: only the volume setting's value is kept.
  static Map<String, num> _decodeVolumes(Object? raw, String? volumeKey) {
    if (raw is! String || raw.isEmpty) return {};
    final m = jsonDecode(raw);
    if (m is! Map) return {};
    final out = <String, num>{};
    for (final e in m.entries) {
      final v = e.value;
      final ml = v is Map ? (volumeKey == null ? null : v[volumeKey]) : v;
      final n = ml is num ? ml : num.tryParse('${ml ?? ''}');
      if (n != null && n > 0) out['${e.key}'] = n;
    }
    return out;
  }

  Equipment copy() => Equipment.fromRow(toRow());

  /// A new, unsaved piece of equipment prefilled from its type's template.
  factory Equipment.fromTemplate(EquipmentType type, {String? name}) {
    final t = templateFor(type);
    return Equipment(
      name: name ?? '',
      type: type,
      params: [for (final p in t.params) p.copy()],
      drinks: [...t.drinks],
      drinkVolumes: _volumesOf(t.defaults),
    );
  }
}

/// How the user prepares a given coffee with a given equipment and drink.
class Recipe {
  Recipe({
    this.id,
    String? uuid,
    required this.coffeeId,
    required this.equipmentId,
    required this.drink,
    this.name,
    Map<String, Object?>? values,
    this.notes,
    this.rating,
    this.isFavorite = false,
    DateTime? updatedAt,
  })  : uuid = uuid ?? newUuidV7(),
        values = values ?? {},
        updatedAt = updatedAt ?? DateTime.now();

  int? id;
  String uuid;
  int coffeeId;
  int equipmentId;
  String drink;

  /// Optional variant name, e.g. "Short" for a second espresso recipe.
  String? name;

  /// Parameter values keyed by [EquipmentParam.key].
  Map<String, Object?> values;
  String? notes;
  double? rating;
  bool isFavorite;
  DateTime updatedAt;

  String get title =>
      (name == null || name!.trim().isEmpty) ? drinkTitle : '$drinkTitle · ${name!.trim()}';

  /// [drink] in the language of the app.
  String get drinkTitle => equipmentTerm(drink);

  Map<String, Object?> toRow() => {
        if (id != null) 'id': id,
        'uuid': uuid,
        'coffee_id': coffeeId,
        'equipment_id': equipmentId,
        'drink': drink,
        'name': name,
        'values_json': jsonEncode(values),
        'notes': notes,
        'rating': rating,
        'is_favorite': isFavorite ? 1 : 0,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory Recipe.fromRow(Map<String, Object?> r) => Recipe(
        id: (r['id'] as num?)?.toInt(),
        uuid: _uuidOf(r),
        coffeeId: (r['coffee_id'] as num).toInt(),
        equipmentId: (r['equipment_id'] as num).toInt(),
        drink: r['drink'] as String? ?? '',
        name: r['name'] as String?,
        values: Map<String, Object?>.from(
            jsonDecode(r['values_json'] as String? ?? '{}') as Map),
        notes: r['notes'] as String?,
        rating: (r['rating'] as num?)?.toDouble(),
        isFavorite: r['is_favorite'] == 1,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
            (r['updated_at'] as num?)?.toInt() ?? 0),
      );

  Recipe copy() => Recipe.fromRow(toRow());
}

// ------------------------------------------------------------------ templates

class EquipmentTemplate {
  const EquipmentTemplate(this.params, this.drinks, [this.defaults = const {}]);
  final List<EquipmentParam> params;
  final List<String> drinks;

  /// Standard starting values per drink (see [templateFor] for sources).
  final Map<String, Map<String, Object?>> defaults;
}

EquipmentParam _level(String key, String label, int max) =>
    EquipmentParam(key: key, label: label, kind: ParamKind.level, min: 1, max: max);
EquipmentParam _number(String key, String label, String unit, {num step = 1}) =>
    EquipmentParam(key: key, label: label, kind: ParamKind.number, unit: unit, step: step);
EquipmentParam _grind(int min, int max) =>
    EquipmentParam(key: 'grind', label: 'Grind', kind: ParamKind.grind, min: min, max: max, step: 1);

/// Templates with widely used starting values:
/// - Espresso: 1:2 brew ratio (18 g → 36 g) in 25–30 s at ~93 °C;
///   ristretto ~1:1.5, lungo ~1:3.
/// - Pour-over: SCA "Golden Cup" ~55–60 g/L (15 g → 250 g), 93 °C,
///   bloom ~45 s (≈3× the dose in water), ~3:00 total.
/// - Immersion (French press): ~1:15, 4 min steep.
/// - Super-automatic: De'Longhi presets of ~40 ml espresso and ~90 ml long.
/// Grind is never prefilled: every grinder's scale is different.
EquipmentTemplate templateFor(EquipmentType type) => switch (type) {
      EquipmentType.superAutomatic => EquipmentTemplate([
          _level('temperature', 'Temperature', 3),
          _level('strength', 'Coffee strength', 3),
          _grind(1, 13),
          _number('volume', 'Volume', 'ml'),
        ], ['Espresso', 'Lungo', 'Americano', 'With milk'], {
          'Espresso': {'temperature': 2, 'strength': 2, 'volume': 40},
          'Lungo': {'temperature': 2, 'strength': 2, 'volume': 90},
          'Americano': {'temperature': 2, 'strength': 2, 'volume': 150},
          'With milk': {'temperature': 2, 'strength': 3, 'volume': 40},
        }),
      EquipmentType.espressoMachine => EquipmentTemplate([
          _number('dose', 'Dose', 'g', step: 0.1),
          _number('yield', 'Yield', 'g', step: 0.1),
          _number('time', 'Time', 's'),
          _number('water_temp', 'Water temperature', '°C'),
          _grind(0, 40),
        ], ['Espresso', 'Ristretto', 'Lungo'], {
          'Espresso': {'dose': 18, 'yield': 36, 'time': 28, 'water_temp': 93},
          'Ristretto': {'dose': 18, 'yield': 27, 'time': 22, 'water_temp': 93},
          'Lungo': {'dose': 18, 'yield': 54, 'time': 35, 'water_temp': 93},
        }),
      EquipmentType.pourOver => EquipmentTemplate([
          _number('dose', 'Dose', 'g', step: 0.1),
          _number('water', 'Water', 'g'),
          _number('water_temp', 'Water temperature', '°C'),
          _grind(0, 40),
          _number('bloom', 'Bloom', 's'),
          _number('total_time', 'Total time', 's'),
        ], ['Filter'], {
          'Filter': {'dose': 15, 'water': 250, 'water_temp': 93, 'bloom': 45, 'total_time': 180},
        }),
      EquipmentType.immersion => EquipmentTemplate([
          _number('dose', 'Dose', 'g', step: 0.1),
          _number('water', 'Water', 'g'),
          _number('water_temp', 'Water temperature', '°C'),
          _grind(0, 40),
          _number('steep_time', 'Steep time', 's'),
        ], ['Regular', 'Concentrate'], {
          'Regular': {'dose': 20, 'water': 300, 'water_temp': 94, 'steep_time': 240},
          'Concentrate': {'dose': 18, 'water': 125, 'water_temp': 90, 'steep_time': 120},
        }),
      EquipmentType.moka => EquipmentTemplate([
          _number('dose', 'Dose', 'g', step: 0.1),
          _grind(0, 40),
          _level('heat', 'Heat', 5),
        ], ['Moka'], {
          'Moka': {'dose': 15, 'heat': 3},
        }),
      EquipmentType.other => const EquipmentTemplate([], []),
    };

/// Defaults of the Magnifica Start preset (De'Longhi-style volumes).
const Map<String, Map<String, Object?>> magnificaDefaults = {
  'Espresso': {'temperature': 2, 'strength': 2, 'volume': 40},
  'Coffee with milk': {'temperature': 2, 'strength': 3, 'volume': 40},
  'Long': {'temperature': 2, 'strength': 2, 'volume': 90},
  'Filter style': {'temperature': 2, 'strength': 2, 'volume': 120},
  'Americano': {'temperature': 2, 'strength': 2, 'volume': 150},
};

/// The `volume` value of each drink in a table of standard values.
Map<String, num> _volumesOf(Map<String, Map<String, Object?>> values) => {
      for (final e in values.entries)
        if (e.value['volume'] is num) e.key: e.value['volume'] as num,
    };

/// Standard starting values per drink for [e]: the Magnifica preset's or
/// the type template's, only for drinks and settings it has.
Map<String, Map<String, Object?>> standardDefaultsFor(Equipment e) {
  final source = (e.type == EquipmentType.superAutomatic &&
          magnificaDefaults.keys.every(e.drinks.contains))
      ? magnificaDefaults
      : templateFor(e.type).defaults;
  final keys = {for (final p in e.params) p.key};
  return {
    for (final d in e.drinks)
      if (source[d] != null)
        d: {
          for (final v in source[d]!.entries)
            if (keys.contains(v.key)) v.key: v.value,
        },
  };
}

/// Values a new recipe of [drink] on [e] starts with: the standard values
/// for its type, with the volume the drink pours on this equipment.
Map<String, Object?> recipeStartValues(Equipment e, String drink) {
  final values = Map<String, Object?>.from(standardDefaultsFor(e)[drink] ?? const {});
  final ml = e.drinkVolumes[drink];
  final vp = e.volumeParam;
  if (ml != null && vp != null) values[vp.key] = ml;
  return values;
}

/// The last recipe of [drink] made with [e] that says something, whatever the
/// coffee: where the next one starts from.
Recipe? lastRecipeOf(Equipment e, String drink, Iterable<Recipe> recipes) {
  Recipe? last;
  for (final r in recipes) {
    if (r.equipmentId != e.id || r.drink != drink || r.values.isEmpty) continue;
    if (last == null || r.updatedAt.isAfter(last.updatedAt)) last = r;
  }
  return last;
}

/// The user's original machine, recreated when migrating old data.
Equipment magnificaStartPreset({int grindMax = 13}) => Equipment(
      name: 'Magnifica Start',
      type: EquipmentType.superAutomatic,
      params: [
        _level('temperature', 'Temperature', 3),
        _level('strength', 'Coffee amount', 3),
        _grind(1, grindMax),
        _number('volume', 'Volume', 'ml'),
      ],
      drinks: ['Espresso', 'Coffee with milk', 'Long', 'Filter style', 'Americano'],
      drinkVolumes: _volumesOf(magnificaDefaults),
    );

/// New stable key for a user-created parameter.
String newParamKey() => 'p${DateTime.now().microsecondsSinceEpoch}';
