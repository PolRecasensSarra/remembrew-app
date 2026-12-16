// coffeeSubmissionSchema of coffee-db (packages/core-ts/src/coffee.ts) in
// Dart: strict keys and the same limits.

import 'package:remembrew/data/catalog/catalog_schema.g.dart';
import 'package:remembrew/domain/uuid_v7.dart';

/// Why the server would answer 400, or nothing.
List<String> submissionErrors(Object? value) {
  final errors = <String>[];
  void check(bool ok, String what) {
    if (!ok) errors.add(what);
  }

  bool text(Object? v, int max) => v is String && v.trim().isNotEmpty && v.trim().length <= max;
  bool whole(Object? v, int min, int max) => v is int && v >= min && v <= max;
  bool oneOf(Object? v, List<Enum> values) => values.any((e) => e.name == v);
  bool list(Object? v, int max, bool Function(Object?) item) =>
      v is List && v.length <= max && v.every(item) && v.toSet().length == v.length;

  void object(Object? v, Map<String, bool Function(Object?)> fields, Set<String> required) {
    if (v is! Map) {
      errors.add('not an object');
      return;
    }
    for (final key in v.keys) {
      check(fields.containsKey(key), 'unknown key $key');
      final rule = fields[key];
      if (rule != null) check(rule(v[key]), 'bad $key: ${v[key]}');
    }
    for (final key in required) {
      check(v.containsKey(key), 'missing $key');
    }
  }

  bool flag(Object? v) => v is bool;
  object(value, {
    'id': (v) => v is String && isUuidV7(v),
    'name': (v) => text(v, CatalogLimits.name),
    'roaster': (v) =>
        v is Map &&
        v.length == 1 &&
        ((v['id'] is String && isUuidV7(v['id'] as String)) ||
            text(v['name'], CatalogLimits.roasterName)),
    'packages': (v) => v is List && v.length <= CatalogLimits.packages,
    'description': (v) => text(v, CatalogLimits.description),
    'productUrl': (v) => v is String && v.startsWith('https://') && v.length <= CatalogLimits.url,
    'edition': (v) => text(v, CatalogLimits.edition),
    'limitedEdition': flag,
    'discontinued': flag,
    'composition': (v) => oneOf(v, Composition.values),
    'origins': (v) => v is List && v.length <= CatalogLimits.origins,
    'importer': (v) => text(v, CatalogLimits.importer),
    'roastLevel': (v) => oneOf(v, RoastLevel.values),
    'bestFor': (v) => list(v, CatalogLimits.bestFor, (x) => oneOf(x, BrewTarget.values)),
    'species': (v) => oneOf(v, Species.values),
    'arabicaPercent': (v) => whole(v, 1, 100),
    'isDecaf': flag,
    'decafMethod': (v) => oneOf(v, DecafMethod.values),
    'isSpecialty': flag,
    'scaScore': (v) => v is num && v >= 80 && v <= 100,
    'roasterNotes': (v) =>
        list(v, CatalogLimits.roasterNotes, (x) => text(x, CatalogLimits.listItem)),
    'certifications': (v) =>
        list(v, CatalogLimits.certifications, (x) => oneOf(x, Certification.values)),
    'dismissedDuplicates': (v) => list(v, 20, (x) => x is String && isUuidV7(x)),
  }, {'id', 'name', 'roaster', 'composition'});
  if (value is! Map) return errors;

  for (final p in value['packages'] as List? ?? const []) {
    object(p, {
      'weightG': (v) => whole(v, 1, CatalogLimits.weightGMax),
      'form': (v) => oneOf(v, CoffeeForm.values),
      'barcode': (v) => v is String && RegExp(r'^\d{6,14}$').hasMatch(v),
    }, {'form'});
  }
  var percent = 0;
  for (final o in value['origins'] as List? ?? const []) {
    object(o, {
      'countryCode': (v) => v is String && v.length == 2,
      'region': (v) => text(v, CatalogLimits.region),
      'producer': (v) => text(v, CatalogLimits.producer),
      'washingStation': (v) => text(v, CatalogLimits.washingStation),
      'altitudeMin': (v) => whole(v, 0, CatalogLimits.altitudeMax),
      'altitudeMax': (v) => whole(v, 0, CatalogLimits.altitudeMax),
      'varieties': (v) =>
          list(v, CatalogLimits.varieties, (x) => text(x, CatalogLimits.listItem)),
      'harvest': (v) => text(v, CatalogLimits.harvest),
      'process': (v) => oneOf(v, ProcessMethod.values),
      'processDetail': (v) => text(v, CatalogLimits.processDetail),
      'percent': (v) => whole(v, 1, 100),
    }, {'countryCode'});
    if (o is Map) {
      percent += o['percent'] as int? ?? 0;
      final min = o['altitudeMin'], max = o['altitudeMax'];
      check(min is! int || max is! int || min <= max, 'altitudes swapped');
    }
  }
  check(percent <= 100, 'percent $percent');
  check(value['decafMethod'] == null || value['isDecaf'] == true, 'decafMethod needs isDecaf');
  return errors;
}
