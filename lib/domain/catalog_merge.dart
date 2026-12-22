// Field by field merge of a library coffee with its entry of the Coffee DB. What
// the user changed stays; what was not touched takes the catalog's corrections.
// "Not touched" means equal to the snapshot: the entry as last read.

import 'dart:convert';

import 'catalog_coffee.dart';
import 'catalog_submission.dart';
import 'enums.dart';
import 'models.dart';
import 'package_barcode.dart';

/// [mine] merged with [entry], linked to it and with its new snapshot. [mine]
/// is not changed. Rating, tasting, notes, favourite, photo, purchases,
/// recipes and uuid never come from the catalog.
///
/// Without a snapshot (the first link) only the empty fields are filled. A
/// field the entry does not have never removes mine, and the new snapshot
/// keeps its previous value, so that it does not look touched from then on.
Coffee mergeFromCatalog(Coffee mine, CatalogEntry entry) {
  final theirs = entry.toCoffee();
  final previousJson = _snapshotJson(mine.catalogSnapshot);
  final previous = _previous(previousJson);
  final merged = mine.copy();
  final snapshot = <String, Object?>{...entry.coffee.json, 'roasterName': ?entry.roasterName};
  for (final unit in _units) {
    final value = _encode(unit, merged);
    if (unit.absent(entry)) {
      for (final key in unit.keys) {
        if (previousJson != null && previousJson.containsKey(key)) {
          snapshot[key] = previousJson[key];
        }
      }
      continue;
    }
    final untouched = previous == null ? unit.empty(mine) : value == _encode(unit, previous);
    if (untouched && value != _encode(unit, theirs)) unit.take(theirs, merged);
  }
  return merged
    ..catalogId = entry.id
    ..catalogStatus = theirs.catalogStatus
    ..catalogSnapshot = jsonEncode(snapshot)
    ..catalogUpdatedAt = entry.coffee.updatedAt;
}

/// [mine], a coffee being added, as [entry], which the user said it is: what
/// the catalog says replaces what was typed, and only where it says nothing
/// does that stay. Photo, rating, tasting, notes and favourite are the user's.
Coffee useCatalogEntry(Coffee mine, CatalogEntry entry) {
  final theirs = entry.toCoffee();
  final used = mine.copy();
  for (final unit in _units) {
    if (!unit.absent(entry)) unit.take(theirs, used);
  }
  // The barcode in the user's hand is news for the catalog: it is not lost.
  for (final bag in mine.packages) {
    used.packages = withBarcodeOf(bag, used.packages);
  }
  return used
    ..catalogId = entry.id
    ..catalogStatus = theirs.catalogStatus
    ..catalogSnapshot = entry.snapshot
    ..catalogUpdatedAt = entry.coffee.updatedAt;
}

/// The groups of keys of a submission a change is made of. The roaster is never
/// proposed.
final List<List<String>> catalogChangeUnits = [
  for (final unit in _units)
    if (!unit.keys.contains('roasterName')) unit.keys,
];

/// Whether the user has something in the unit of [keys].
bool hasCatalogUnit(Coffee mine, List<String> keys) =>
    _units.any((u) => u.keys.contains(keys.first) && !u.empty(mine));

/// What the user changed of [mine], a coffee of the catalog, in the format of
/// `submissionOf`: whole units whose value is not the snapshot's. A unit left
/// empty is not proposed. Empty without a snapshot to compare with.
Map<String, Object?> catalogChangesOf(Coffee mine) {
  final previous = _previous(_snapshotJson(mine.catalogSnapshot));
  if (previous == null) return {};
  final now = submissionOf(mine);
  final before = submissionOf(previous);
  String sent(Map<String, Object?> body, List<String> keys) =>
      jsonEncode([for (final key in keys) body[key]]);
  return {
    for (final unit in _units)
      if (!unit.keys.contains('roasterName') &&
          !unit.empty(mine) &&
          _encode(unit, mine) != _encode(unit, previous) &&
          // What cannot be sent is not a change.
          sent(now, unit.keys) != sent(before, unit.keys))
        for (final key in unit.keys)
          if (now.containsKey(key)) key: now[key],
  };
}

/// A group of fields that is taken or kept as a whole.
class _Unit {
  const _Unit({
    required this.keys,
    required this.value,
    required this.take,
    required this.empty,
    this.absent = _never,
  });

  /// Its keys in the published JSON.
  final List<String> keys;

  /// The value in a comparable form: texts trimmed, empty as missing, lists of
  /// tags without order.
  final Object? Function(Coffee c) value;
  final void Function(Coffee from, Coffee to) take;

  /// Whether the user has nothing there.
  final bool Function(Coffee c) empty;

  /// Whether the catalog has nothing there.
  final bool Function(CatalogEntry e) absent;

  static bool _never(CatalogEntry e) => false;
}

String _encode(_Unit unit, Coffee c) => jsonEncode(unit.value(c));

String? _text(String? value) {
  final text = value?.trim();
  return text == null || text.isEmpty ? null : text;
}

List<String> _tags(Iterable<String> values) => [for (final v in values) ?_text(v)]..sort();

_Unit _textUnit(
  String key,
  String? Function(Coffee c) get,
  void Function(Coffee c, String? value) set,
  String? Function(CatalogEntry e) published,
) => _Unit(
  keys: [key],
  value: (c) => _text(get(c)),
  take: (from, to) => set(to, get(from)),
  empty: (c) => _text(get(c)) == null,
  absent: (e) => _text(published(e)) == null,
);

/// A switch: off counts as empty, and the catalog always says which.
_Unit _switch(String key, bool Function(Coffee c) get, void Function(Coffee c, bool value) set) =>
    _Unit(keys: [key], value: get, take: (from, to) => set(to, get(from)), empty: (c) => !get(c));

/// The components that say something, as the edit form keeps them: a single
/// origin has no share and one altitude fills both ends.
List<Object?> _origins(Coffee c) {
  final kept = [
    for (final o in c.origins)
      if (_text(o.countryCode) != null || o.hasDetails) o,
  ];
  final single = c.composition == Composition.singleOrigin && kept.length == 1;
  return [
    for (final o in kept)
      [
        _text(o.countryCode),
        _text(o.region),
        _text(o.producer),
        _text(o.washingStation),
        o.altitudeMin ?? o.altitudeMax,
        o.altitudeMax ?? o.altitudeMin,
        _tags(o.varieties),
        _text(o.harvest),
        o.process?.name,
        _text(o.processDetail),
        single ? null : o.percent,
      ],
  ];
}

final List<_Unit> _units = [
  _textUnit('name', (c) => c.name, (c, v) => c.name = v ?? '', (e) => e.coffee.name),
  _textUnit('roasterName', (c) => c.roaster, (c, v) => c.roaster = v, (e) => e.roasterName),
  _textUnit('edition', (c) => c.edition, (c, v) => c.edition = v, (e) => e.coffee.edition),
  _switch('limitedEdition', (c) => c.limitedEdition, (c, v) => c.limitedEdition = v),
  _switch('discontinued', (c) => c.discontinued, (c, v) => c.discontinued = v),
  _switch('isSpecialty', (c) => c.isSpecialty, (c, v) => c.isSpecialty = v),
  _Unit(
    keys: ['scaScore'],
    value: (c) => c.scaScore,
    take: (from, to) => to.scaScore = from.scaScore,
    empty: (c) => c.scaScore == null,
    absent: (e) => e.coffee.scaScore == null,
  ),
  _Unit(
    keys: ['roastLevel'],
    value: (c) => c.roastLevel?.name,
    take: (from, to) => to.roastLevel = from.roastLevel,
    empty: (c) => c.roastLevel == null,
    absent: (e) => e.coffee.roastLevel == null,
  ),
  _Unit(
    keys: ['bestFor'],
    value: (c) => _tags(c.bestFor.map((b) => b.name)),
    take: (from, to) => to.bestFor = from.bestFor,
    empty: (c) => c.bestFor.isEmpty,
    absent: (e) => e.coffee.bestFor.isEmpty,
  ),
  _Unit(
    keys: ['roasterNotes'],
    value: (c) => _tags(c.roasterNotes),
    take: (from, to) => to.roasterNotes = from.roasterNotes,
    empty: (c) => c.roasterNotes.isEmpty,
    absent: (e) => e.coffee.roasterNotes.isEmpty,
  ),
  _textUnit(
    'description',
    (c) => c.description,
    (c, v) => c.description = v,
    (e) => e.coffee.description,
  ),
  _textUnit(
    'productUrl',
    (c) => c.productUrl,
    (c, v) => c.productUrl = v,
    (e) => e.coffee.productUrl,
  ),
  _textUnit('importer', (c) => c.importer, (c, v) => c.importer = v, (e) => e.coffee.importer),
  _Unit(
    keys: ['certifications'],
    value: (c) => _tags(c.certifications.map((x) => x.name)),
    take: (from, to) => to.certifications = from.certifications,
    empty: (c) => c.certifications.isEmpty,
    absent: (e) => e.coffee.certifications.isEmpty,
  ),
  _Unit(
    keys: ['composition', 'origins'],
    value: (c) => [c.composition.name, _origins(c)],
    take: (from, to) => to
      ..composition = from.composition
      ..origins = from.origins,
    empty: (c) => _origins(c).isEmpty,
    absent: (e) => e.coffee.origins.isEmpty,
  ),
  _Unit(
    keys: ['packages'],
    value: (c) => [
      for (final p in c.packages) [p.form.name, p.weightG, _text(p.barcode)],
    ],
    take: (from, to) => to.packages = from.packages,
    // The one format every coffee has, with nothing filled in.
    empty: (c) =>
        c.packages.length == 1 &&
        c.packages.single.weightG == null &&
        _text(c.packages.single.barcode) == null,
    absent: (e) => e.coffee.packages.isEmpty,
  ),
  _Unit(
    keys: ['species', 'arabicaPercent'],
    value: (c) => [c.species?.name, c.arabicaPercent],
    take: (from, to) => to
      ..species = from.species
      ..arabicaPercent = from.arabicaPercent,
    empty: (c) => c.species == null && c.arabicaPercent == null,
    absent: (e) => e.coffee.species == null && e.coffee.arabicaPercent == null,
  ),
  _Unit(
    keys: ['isDecaf', 'decafMethod'],
    value: (c) => [c.isDecaf, c.isDecaf ? c.decafMethod?.name : null],
    take: (from, to) => to
      ..isDecaf = from.isDecaf
      ..decafMethod = from.decafMethod,
    empty: (c) => !c.isDecaf && c.decafMethod == null,
  ),
];

Map<String, Object?>? _snapshotJson(String? text) {
  if (text == null) return null;
  try {
    final json = jsonDecode(text);
    return json is Map<String, Object?> ? json : null;
  } on FormatException {
    return null;
  }
}

/// The coffee the snapshot describes, or null when it cannot be read. What was
/// kept from a verified entry counts even if the last one was not verified.
Coffee? _previous(Map<String, Object?>? json) {
  if (json == null) return null;
  final coffee = CatalogCoffee.fromJson({...json, 'verified': true}..remove('roasterName'));
  final roaster = json['roasterName'];
  return coffee?.toCoffee(roaster is String ? roaster : null);
}
