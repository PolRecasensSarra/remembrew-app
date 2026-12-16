// What the app sends to `POST /v1/coffees` (coffee-db
// packages/core-ts/src/coffee.ts). The server's schema is strict: only these
// keys, within these limits, or the whole coffee is refused. Nothing personal
// (rating, tasting, notes, favourite, purchases, recipes) is ever here.

import 'dart:convert';

import '../data/catalog/catalog_schema.g.dart' show CatalogLimits;
import 'gtin.dart';
import 'models.dart';
import 'product_link.dart';

/// [c] as the body of a submission; `c.catalogId` is its id.
///
/// [roasterId] is the catalog's roaster when the typed one is that one, else
/// its name goes. [dismissed] are the similar coffees the user said were
/// another one.
Map<String, Object?> submissionOf(
  Coffee c, {
  String? roasterId,
  List<String> dismissed = const [],
}) {
  final origins = _origins(c.origins);
  final packages = [
    for (final p in c.packages.take(CatalogLimits.packages))
      <String, Object?>{
        'weightG': ?_within(p.weightG, 1, CatalogLimits.weightGMax),
        'form': p.form.name,
        'barcode': ?_barcode(p.barcode),
      },
  ];
  final link = parseProductLink(c.productUrl);
  final sca = c.scaScore;
  return {
    'id': c.catalogId,
    'name': _text(c.name, CatalogLimits.name) ?? '',
    'roaster': roasterId != null
        ? {'id': roasterId}
        : {'name': _text(c.roaster, CatalogLimits.roasterName) ?? ''},
    'packages': packages,
    'description': ?_text(c.description, CatalogLimits.description),
    'productUrl': ?(link == null ? null : c.productUrl!.trim()),
    'edition': ?_text(c.edition, CatalogLimits.edition),
    'limitedEdition': c.limitedEdition,
    'discontinued': c.discontinued,
    'composition': c.composition.name,
    'origins': origins,
    'importer': ?_text(c.importer, CatalogLimits.importer),
    'roastLevel': ?c.roastLevel?.name,
    'bestFor': [for (final b in c.bestFor.take(CatalogLimits.bestFor)) b.name],
    'species': ?c.species?.name,
    'arabicaPercent': ?_within(c.arabicaPercent, 1, 100),
    'isDecaf': c.isDecaf,
    'decafMethod': ?(c.isDecaf ? c.decafMethod?.name : null),
    'isSpecialty': c.isSpecialty,
    'scaScore': ?(sca != null && sca >= 80 && sca <= 100 ? sca : null),
    'roasterNotes': _list(c.roasterNotes, CatalogLimits.roasterNotes),
    'certifications': [
      for (final x in c.certifications.take(CatalogLimits.certifications)) x.name,
    ],
    'dismissedDuplicates': dismissed.toSet().take(20).toList(),
  };
}

/// The components with a country (the others stay on the phone). Without them
/// the shares can add up to more than 100: then none has a share.
List<Map<String, Object?>> _origins(List<Origin> origins) {
  final kept = [
    for (final o in origins)
      if ((o.countryCode ?? '').isNotEmpty) o,
  ].take(CatalogLimits.origins).toList();
  int? share(Origin o) => _within(o.percent, 1, 100);
  final tooMuch = kept.fold(0, (sum, o) => sum + (share(o) ?? 0)) > 100;
  return [
    for (final o in kept)
      () {
        var min = _altitude(o.altitudeMin);
        var max = _altitude(o.altitudeMax);
        if (min != null && max != null && min > max) (min, max) = (max, min);
        return <String, Object?>{
          'countryCode': o.countryCode,
          'region': ?_text(o.region, CatalogLimits.region),
          'producer': ?_text(o.producer, CatalogLimits.producer),
          'washingStation': ?_text(o.washingStation, CatalogLimits.washingStation),
          'altitudeMin': ?min,
          'altitudeMax': ?max,
          'varieties': _list(o.varieties, CatalogLimits.varieties),
          'harvest': ?_text(o.harvest, CatalogLimits.harvest),
          'process': ?o.process?.name,
          'processDetail': ?_text(o.processDetail, CatalogLimits.processDetail),
          'percent': ?(tooMuch ? null : share(o)),
        };
      }(),
  ];
}

int? _within(int? value, int min, int max) =>
    value != null && value >= min && value <= max ? value : null;

int? _altitude(int? value) => _within(value, 0, CatalogLimits.altitudeMax);

String? _barcode(String? value) {
  final code = value?.trim();
  return code != null && isCatalogBarcode(code) ? code : null;
}

/// Trimmed and cut to [max] characters; null when there is nothing.
String? _text(String? value, int max) {
  var text = value?.trim() ?? '';
  if (text.length > max) {
    var end = max;
    // Never half of an emoji.
    if (text.codeUnitAt(end - 1) >= 0xD800 && text.codeUnitAt(end - 1) <= 0xDBFF) end--;
    text = text.substring(0, end).trim();
  }
  return text.isEmpty ? null : text;
}

List<String> _list(Iterable<String> values, int max) =>
    {for (final v in values) ?_text(v, CatalogLimits.listItem)}.take(max).toList();

/// [submission] in the shape of a published coffee, as the snapshot the library
/// keeps until the coffee comes back in the catalog: what the user changes
/// afterwards stays, what the admin corrects and they did not touch is taken.
///
/// [roasterName] is the one typed.
String snapshotOfSubmission(Map<String, Object?> submission, String? roasterName) {
  final roaster = submission['roaster'];
  final json = {...submission}
    ..remove('roaster')
    ..remove('dismissedDuplicates');
  return jsonEncode({
    ...json,
    'slug': submission['id'],
    'roasterId': (roaster is Map ? roaster['id'] : null) ?? 'pending',
    'verified': false,
    'updatedAt': 0,
    'roasterName': ?roasterName?.trim(),
  });
}
