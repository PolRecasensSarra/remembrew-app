// The published catalog of the Coffee DB (coffee-db docs/DATA.md and
// packages/core-ts/src/published.ts). Everything here comes from the network:
// it is checked while being read. A value that is not there is a missing key.

import 'dart:convert';

import 'enums.dart';
import 'gtin.dart';
import 'models.dart';
import 'product_link.dart';

/// The paths of the two sizes of a catalog photo, on the content server.
class CatalogPhoto {
  const CatalogPhoto({required this.front, required this.thumb});

  /// What a photo path must look like; nothing else is ever requested.
  static final pathPattern = RegExp(r'^/img/[0-9a-z-]+/(front|thumb)\.webp$');

  final String front;
  final String thumb;

  /// The photo in what the library keeps of a linked coffee, or null.
  static CatalogPhoto? ofSnapshot(String? snapshot) =>
      CatalogEntry.fromSnapshot(snapshot)?.coffee.photo;
}

/// A roaster of the published catalog.
class CatalogRoaster {
  const CatalogRoaster._(
    this.json,
    this.id,
    this.name,
    this.countryCode,
    this.website,
    this.verified,
  );

  /// As received, with the fields this app does not know.
  final Map<String, Object?> json;
  final String id;
  final String name;
  final String? countryCode;

  /// Only for verified roasters; always https.
  final String? website;
  final bool verified;

  /// Null when [value] is not a roaster.
  static CatalogRoaster? fromJson(Object? value) {
    if (value is! Map<String, Object?>) return null;
    final id = _text(value['id']);
    final name = _text(value['name']);
    final verified = value['verified'];
    if (id == null || name == null || verified is! bool) return null;
    return CatalogRoaster._(
      value,
      id,
      name,
      _text(value['countryCode']),
      verified ? _link(value['website']) : null,
      verified,
    );
  }
}

/// A coffee of the published catalog.
///
/// Values of a closed list that this app does not know become `other` where
/// the list has it, else they are left out. [json] keeps them as received.
class CatalogCoffee {
  CatalogCoffee._({
    required this.json,
    required this.id,
    required this.slug,
    required this.name,
    required this.roasterId,
    required this.verified,
    required this.edition,
    required this.limitedEdition,
    required this.discontinued,
    required this.composition,
    required this.importer,
    required this.roastLevel,
    required this.bestFor,
    required this.species,
    required this.arabicaPercent,
    required this.isDecaf,
    required this.decafMethod,
    required this.isSpecialty,
    required this.scaScore,
    required this.roasterNotes,
    required this.certifications,
    required this.origins,
    required this.packages,
    required this.updatedAt,
    required this.description,
    required this.productUrl,
    required this.photo,
  });

  /// As received, with the fields this app does not know.
  final Map<String, Object?> json;
  final String id;
  final String slug;
  final String name;
  final String roasterId;

  /// Approved by the admin. Without it there is no [description],
  /// [productUrl] or [photo]: not published, which is not the same as empty.
  final bool verified;
  final String? edition;
  final bool limitedEdition;
  final bool discontinued;
  final Composition composition;
  final String? importer;
  final RoastLevel? roastLevel;
  final Set<BrewTarget> bestFor;
  final Species? species;
  final int? arabicaPercent;
  final bool isDecaf;
  final DecafMethod? decafMethod;
  final bool isSpecialty;
  final double? scaScore;
  final List<String> roasterNotes;
  final Set<Certification> certifications;

  /// Copy them before changing anything ([toCoffee] does).
  final List<Origin> origins;
  final List<CoffeePackage> packages;
  final DateTime updatedAt;
  final String? description;
  final String? productUrl;
  final CatalogPhoto? photo;

  /// The barcodes that identify this coffee (see [isCatalogBarcode]).
  Set<String> get barcodes => {
    for (final p in packages)
      if (p.barcode != null && isCatalogBarcode(p.barcode!)) p.barcode!,
  };

  /// Null when a mandatory field is missing or has the wrong type: that coffee
  /// is ignored, not the whole download.
  static CatalogCoffee? fromJson(Object? value) {
    if (value is! Map<String, Object?>) return null;
    final id = _text(value['id']);
    final slug = _text(value['slug']);
    final name = _text(value['name']);
    final roasterId = _text(value['roasterId']);
    final composition = _text(value['composition']);
    final updatedAt = _date(value['updatedAt']);
    final verified = value['verified'];
    final limitedEdition = value['limitedEdition'];
    final discontinued = value['discontinued'];
    final isDecaf = value['isDecaf'];
    final isSpecialty = value['isSpecialty'];
    final bestFor = value['bestFor'];
    final roasterNotes = value['roasterNotes'];
    final certifications = value['certifications'];
    final origins = value['origins'];
    final packages = value['packages'];
    if (id == null ||
        slug == null ||
        name == null ||
        roasterId == null ||
        composition == null ||
        updatedAt == null ||
        verified is! bool ||
        limitedEdition is! bool ||
        discontinued is! bool ||
        isDecaf is! bool ||
        isSpecialty is! bool ||
        bestFor is! List ||
        roasterNotes is! List ||
        certifications is! List ||
        origins is! List ||
        packages is! List) {
      return null;
    }
    final parts = [
      for (final o in origins)
        if (o is Map<String, Object?>) _origin(o),
    ];
    final sca = value['scaScore'];
    return CatalogCoffee._(
      json: value,
      id: id,
      slug: slug,
      name: name,
      roasterId: roasterId,
      verified: verified,
      edition: _text(value['edition']),
      limitedEdition: limitedEdition,
      discontinued: discontinued,
      composition:
          _known(Composition.values, composition) ??
          (parts.length > 1 ? Composition.blend : Composition.singleOrigin),
      importer: _text(value['importer']),
      roastLevel: _known(RoastLevel.values, value['roastLevel']),
      bestFor: {for (final b in bestFor) ?_known(BrewTarget.values, b)},
      species: _orOther(Species.values, value['species'], Species.other),
      arabicaPercent: _int(value['arabicaPercent'], 0, 100),
      isDecaf: isDecaf,
      decafMethod: _orOther(DecafMethod.values, value['decafMethod'], DecafMethod.other),
      isSpecialty: isSpecialty,
      scaScore: sca is num && sca >= 0 && sca <= 100 ? sca.toDouble() : null,
      roasterNotes: _texts(roasterNotes),
      certifications: {for (final c in certifications) ?_known(Certification.values, c)},
      origins: parts,
      packages: [
        for (final p in packages)
          if (p is Map<String, Object?>)
            CoffeePackage(
              form: _known(CoffeeForm.values, p['form']) ?? CoffeeForm.wholeBean,
              weightG: _int(p['weightG'], 1, 1000000),
              barcode: _text(p['barcode']),
            ),
      ],
      updatedAt: updatedAt,
      description: verified ? _text(value['description']) : null,
      productUrl: verified ? _link(value['productUrl']) : null,
      photo: verified ? _photo(value['photo']) : null,
    );
  }

  /// What the library keeps of the entry it is linked to: the published JSON
  /// plus `roasterName`, as text. Read it back with [CatalogEntry.fromSnapshot].
  String snapshot(String? roasterName) => jsonEncode({...json, 'roasterName': ?roasterName});

  /// A new library coffee with every catalog field of this entry and its link
  /// to the catalog. Nothing personal.
  Coffee toCoffee(String? roasterName) => Coffee(
    name: name,
    roaster: roasterName,
    edition: edition,
    limitedEdition: limitedEdition,
    discontinued: discontinued,
    packages: [for (final p in packages) p.copy()],
    isSpecialty: isSpecialty,
    scaScore: scaScore,
    roastLevel: roastLevel,
    species: species,
    arabicaPercent: arabicaPercent,
    composition: composition,
    isDecaf: isDecaf,
    decafMethod: decafMethod,
    bestFor: {...bestFor},
    roasterNotes: [...roasterNotes],
    description: description,
    productUrl: productUrl,
    importer: importer,
    certifications: {...certifications},
    origins: [for (final o in origins) o.copy()],
    catalogId: id,
    catalogStatus: verified ? CatalogStatus.verified : CatalogStatus.unverified,
    catalogSnapshot: snapshot(roasterName),
    catalogUpdatedAt: updatedAt,
  );
}

/// A roaster on Discover: its name and the coffees its tile shows.
class DiscoverRoaster {
  const DiscoverRoaster({required this.id, required this.name, required this.covers});
  final String id;
  final String name;

  /// Up to 4 of its coffees, those with a photo first.
  final List<CatalogEntry> covers;
}

/// A catalog coffee together with its roaster's name.
class CatalogEntry {
  const CatalogEntry(this.coffee, {this.roasterName});

  final CatalogCoffee coffee;

  /// Null when the catalog does not have the roaster.
  final String? roasterName;

  String get id => coffee.id;

  /// See [CatalogCoffee.snapshot].
  String get snapshot => coffee.snapshot(roasterName);

  /// See [CatalogCoffee.toCoffee].
  Coffee toCoffee() => coffee.toCoffee(roasterName);

  /// The entry stored as a snapshot, or null when [text] is not one.
  static CatalogEntry? fromSnapshot(String? text) {
    if (text == null) return null;
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (json is! Map<String, Object?>) return null;
    final coffee = CatalogCoffee.fromJson({...json}..remove('roasterName'));
    return coffee == null ? null : CatalogEntry(coffee, roasterName: _text(json['roasterName']));
  }
}

Origin _origin(Map<String, Object?> o) => Origin(
  countryCode: _text(o['countryCode']),
  region: _text(o['region']),
  producer: _text(o['producer']),
  washingStation: _text(o['washingStation']),
  altitudeMin: _int(o['altitudeMin'], 0, 10000),
  altitudeMax: _int(o['altitudeMax'], 0, 10000),
  varieties: _texts(o['varieties']),
  harvest: _text(o['harvest']),
  process: _orOther(ProcessMethod.values, o['process'], ProcessMethod.other),
  processDetail: _text(o['processDetail']),
  percent: _int(o['percent'], 1, 100),
);

String? _text(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

List<String> _texts(Object? value) => value is List ? [for (final v in value) ?_text(v)] : [];

int? _int(Object? value, int min, int max) =>
    value is int && value >= min && value <= max ? value : null;

/// Milliseconds, within what [DateTime] accepts.
DateTime? _date(Object? value) {
  final ms = _int(value, 0, 8640000000000000);
  return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
}

T? _known<T extends Enum>(List<T> values, Object? name) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return null;
}

/// Like [_known], but an unknown value (not a missing one) is [other].
T? _orOther<T extends Enum>(List<T> values, Object? name, T other) =>
    _text(name) == null ? null : _known(values, name) ?? other;

String? _link(Object? value) {
  final text = _text(value);
  return text != null && parseProductLink(text) != null ? text : null;
}

CatalogPhoto? _photo(Object? value) {
  if (value is! Map<String, Object?>) return null;
  final front = value['front'];
  final thumb = value['thumb'];
  if (front is! String ||
      thumb is! String ||
      !CatalogPhoto.pathPattern.hasMatch(front) ||
      !CatalogPhoto.pathPattern.hasMatch(thumb)) {
    return null;
  }
  return CatalogPhoto(front: front, thumb: thumb);
}
