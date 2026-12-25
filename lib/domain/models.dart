import 'dart:convert';

import '../l10n/l10n.dart';
import 'enums.dart';
import 'equipment.dart';
import 'uuid_v7.dart';

List<String> _decodeList(Object? raw) {
  if (raw == null || raw is! String || raw.isEmpty) return [];
  try {
    return (jsonDecode(raw) as List).map((e) => e.toString()).toList();
  } catch (_) {
    return [];
  }
}

/// The uuid of a row, or null (a new one is made) when it has none.
String? _uuidOf(Map<String, Object?> r) {
  final u = r['uuid'];
  return u is String && u.isNotEmpty ? u : null;
}

int? _toInt(Object? v) => v == null ? null : (v as num).toInt();
double? _toDouble(Object? v) => v == null ? null : (v as num).toDouble();
bool _toBool(Object? v) => v == 1 || v == true;
bool? _toNullableBool(Object? v) => v == null ? null : _toBool(v);
int? _fromNullableBool(bool? v) => v == null ? null : (v ? 1 : 0);
DateTime? _toDate(Object? v) =>
    v == null ? null : DateTime.fromMillisecondsSinceEpoch(_toInt(v)!);

/// One component of a coffee: where it comes from and, when known, the farm,
/// altitude, varieties, process and harvest of that part. A single origin has one; a blend has
/// one per component (two farms of the same country are two components).
///
/// A component can have no country: a coffee whose origin is not known but
/// whose process or farm is.
class Origin {
  Origin({
    this.countryCode,
    this.region,
    this.producer,
    this.washingStation,
    this.altitudeMin,
    this.altitudeMax,
    List<String>? varieties,
    this.harvest,
    this.process,
    this.processDetail,
    this.percent,
  }) : varieties = varieties ?? [];

  String? countryCode;
  String? region;
  String? producer;

  /// Mill or station where the coffee was washed and dried.
  String? washingStation;
  int? altitudeMin;
  int? altitudeMax;
  List<String> varieties;

  /// Harvest or crop year of this part, as the roaster gives it ("2024/25").
  String? harvest;

  /// How this part was processed. In a blend each part can differ
  /// (a natural Brazil with a washed Colombia).
  ProcessMethod? process;

  /// Free text about the process ("72 h anaerobic fermentation").
  String? processDetail;

  /// Share of the blend, 1..100. Optional.
  int? percent;

  bool get hasDetails =>
      producer != null ||
      washingStation != null ||
      altitudeMin != null ||
      altitudeMax != null ||
      varieties.isNotEmpty ||
      harvest != null ||
      process != null ||
      processDetail != null;

  String? get altitudeLabel => formatAltitude(altitudeMin, altitudeMax);

  Origin copy() => Origin(
        countryCode: countryCode,
        region: region,
        producer: producer,
        washingStation: washingStation,
        altitudeMin: altitudeMin,
        altitudeMax: altitudeMax,
        varieties: [...varieties],
        harvest: harvest,
        process: process,
        processDetail: processDetail,
        percent: percent,
      );

  Map<String, Object?> toRow(int coffeeId, int position) => {
        'coffee_id': coffeeId,
        'country_code': countryCode,
        'region': region,
        'producer': producer,
        'washing_station': washingStation,
        'altitude_min': altitudeMin,
        'altitude_max': altitudeMax,
        'varieties': jsonEncode(varieties),
        'harvest': harvest,
        'process': process?.name,
        'process_detail': processDetail,
        'percent': percent,
        'position': position,
      };

  factory Origin.fromRow(Map<String, Object?> r) => Origin(
        countryCode: r['country_code'] as String?,
        region: r['region'] as String?,
        producer: r['producer'] as String?,
        washingStation: r['washing_station'] as String?,
        altitudeMin: _toInt(r['altitude_min']),
        altitudeMax: _toInt(r['altitude_max']),
        varieties: _decodeList(r['varieties']),
        harvest: r['harvest'] as String?,
        process: r['process'] == null
            ? null
            : enumByName(ProcessMethod.values, r['process'] as String?, ProcessMethod.other),
        processDetail: r['process_detail'] as String?,
        percent: _toInt(r['percent']),
      );
}

/// One format a coffee is sold in: a form, optionally a weight and a barcode.
class CoffeePackage {
  CoffeePackage({this.form = CoffeeForm.wholeBean, this.weightG, this.barcode});

  CoffeeForm form;
  int? weightG;
  String? barcode;

  /// "Whole bean · 250 g", "Ground · 1 kg", "Whole bean · 1.5 kg"; just the
  /// form when the weight is unknown.
  String get label {
    final w = weightG;
    if (w == null) return form.label;
    return '${form.label} · ${formatWeight(w)}';
  }

  CoffeePackage copy() =>
      CoffeePackage(form: form, weightG: weightG, barcode: barcode);

  Map<String, Object?> toRow(int coffeeId, int position) => {
        'coffee_id': coffeeId,
        'position': position,
        'form': form.name,
        'weight_g': weightG,
        'barcode': barcode?.trim().isEmpty ?? true ? null : barcode!.trim(),
      };

  factory CoffeePackage.fromRow(Map<String, Object?> r) => CoffeePackage(
        form: enumByName(
            CoffeeForm.values, r['form'] as String?, CoffeeForm.wholeBean),
        weightG: _toInt(r['weight_g']),
        barcode: r['barcode'] as String?,
      );
}

/// "250 g", "1 kg", "1.5 kg" (from 1000 g on, in kg without spare zeros).
String formatWeight(int grams) {
  if (grams < 1000) return '$grams g';
  return '${decimalText(grams / 1000)} kg';
}

/// "1700–1900 m", "1500 m" or null.
String? formatAltitude(int? min, int? max) {
  if (min == null && max == null) return null;
  if (min != null && max != null && min != max) return l10n.altitudeValue('$min–$max');
  return l10n.altitudeValue('${min ?? max}');
}

/// A coffee (one product / bag reference) in the personal library.
class Coffee {
  Coffee({
    this.id,
    String? uuid,
    this.name = '',
    this.roaster,
    this.edition,
    this.limitedEdition = false,
    this.discontinued = false,
    List<CoffeePackage>? packages,
    this.photoPath,
    this.isFavorite = false,
    this.isSpecialty = false,
    this.scaScore,
    this.roastLevel,
    this.species,
    this.arabicaPercent,
    this.composition = Composition.singleOrigin,
    this.isDecaf = false,
    this.decafMethod,
    Set<BrewTarget>? bestFor,
    List<String>? roasterNotes,
    this.description,
    this.productUrl,
    this.importer,
    Set<Certification>? certifications,
    this.rating,
    List<String>? aromaTags,
    this.aromaNotes,
    List<String>? flavorTags,
    this.flavorNotes,
    this.acidity,
    this.body,
    this.sweetness,
    this.bitterness,
    this.aftertaste,
    this.personalNotes,
    this.wouldBuyAgain,
    this.sourceUrl,
    this.catalogId,
    this.catalogStatus = CatalogStatus.personal,
    this.catalogSnapshot,
    this.catalogUpdatedAt,
    this.catalogNoticeShown = false,
    List<Origin>? origins,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : uuid = uuid ?? newUuidV7(),
        packages = (packages == null || packages.isEmpty) ? [CoffeePackage()] : packages,
        bestFor = bestFor ?? {},
        roasterNotes = roasterNotes ?? [],
        certifications = certifications ?? {},
        aromaTags = aromaTags ?? [],
        flavorTags = flavorTags ?? [],
        origins = origins ?? [],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  int? id;

  /// Never changes; the same coffee has the same uuid on every device and in
  /// every backup.
  String uuid;
  String name;
  String? roaster;

  /// Lot or edition ("Lot 23", "Christmas 2026").
  String? edition;
  bool limitedEdition;

  /// The roaster does not sell it any more.
  bool discontinued;

  /// The formats it is sold in. Never empty: a coffee has at least one.
  List<CoffeePackage> packages;
  String? photoPath;
  bool isFavorite;

  // Specialty / origin profile
  bool isSpecialty;
  double? scaScore;
  RoastLevel? roastLevel;
  Species? species;
  int? arabicaPercent;
  Composition composition;
  bool isDecaf;
  DecafMethod? decafMethod;
  Set<BrewTarget> bestFor;
  List<String> roasterNotes;

  /// Text from the roaster's bag or website.
  String? description;

  /// The roaster's page for this coffee (https).
  String? productUrl;
  String? importer;
  Set<Certification> certifications;
  List<Origin> origins;

  // My tasting (1..5 scales)
  double? rating;
  List<String> aromaTags;
  String? aromaNotes;
  List<String> flavorTags;
  String? flavorNotes;
  int? acidity;
  int? body;
  int? sweetness;
  int? bitterness;
  int? aftertaste;
  String? personalNotes;
  bool? wouldBuyAgain;

  /// Link to the public record this coffee was imported from.
  String? sourceUrl;

  // Link to the shared catalog.
  String? catalogId;
  CatalogStatus catalogStatus;

  /// The catalog entry as last read, as JSON text.
  String? catalogSnapshot;
  DateTime? catalogUpdatedAt;

  /// Whether the notice about a rejected submission was already shown.
  bool catalogNoticeShown;
  DateTime createdAt;
  DateTime updatedAt;

  /// The form of the coffee (for freshness and the icon): that of its first
  /// format.
  CoffeeForm get form =>
      packages.isEmpty ? CoffeeForm.wholeBean : packages.first.form;

  /// The barcodes of its formats, without the empty ones.
  List<String> get barcodes => [
        for (final p in packages)
          if ((p.barcode ?? '').isNotEmpty) p.barcode!,
      ];

  /// Any personal tasting saved (rating, profile, aromas or flavours).
  bool get hasTasting =>
      rating != null ||
      [acidity, body, sweetness, bitterness, aftertaste].any((v) => v != null) ||
      aromaTags.isNotEmpty ||
      flavorTags.isNotEmpty ||
      wouldBuyAgain != null ||
      (aromaNotes ?? '').isNotEmpty ||
      (flavorNotes ?? '').isNotEmpty ||
      (personalNotes ?? '').isNotEmpty;

  /// Tasting written down beyond the stars and would-buy-again: the
  /// profile, aromas, flavours or notes. Without it the sheet keeps
  /// offering "Add tasting notes".
  bool get hasTastingNotes =>
      [acidity, body, sweetness, bitterness, aftertaste].any((v) => v != null) ||
      aromaTags.isNotEmpty ||
      flavorTags.isNotEmpty ||
      (aromaNotes ?? '').isNotEmpty ||
      (flavorNotes ?? '').isNotEmpty ||
      (personalNotes ?? '').isNotEmpty;

  bool get hasRoaster => roaster != null && roaster!.isNotEmpty;

  String get displayRoaster => hasRoaster ? roaster! : l10n.unknownRoaster;

  /// "100% Arabica", "70% Arabica" for a blend with robusta, or the species
  /// alone when no share is known. Null when nothing is known.
  String? get speciesLabel {
    final p = arabicaPercent;
    if (p != null && species != Species.robusta && species != Species.other) {
      if (p >= 100) return Species.arabica.label;
      if (p <= 0) return Species.robusta.label;
      return l10n.percentArabica(p);
    }
    return species?.label;
  }

  /// Altitude span of the whole coffee (lowest to highest component).
  String? get altitudeLabel {
    final values = [
      for (final o in origins) ...[o.altitudeMin, o.altitudeMax],
    ].whereType<int>().toList();
    if (values.isEmpty) return null;
    values.sort();
    return formatAltitude(values.first, values.last);
  }

  String? _joined(String? Function(Origin) of) {
    final seen = <String>{};
    for (final o in origins) {
      final v = of(o)?.trim();
      if (v != null && v.isNotEmpty) seen.add(v);
    }
    return seen.isEmpty ? null : seen.join(' · ');
  }

  String? get producerLabel => _joined((o) => o.producer);
  String? get harvestLabel => _joined((o) => o.harvest);
  String? get washingStationLabel => _joined((o) => o.washingStation);

  /// Every variety of every component, without repeats, joined with ", ".
  String? get varietiesLabel {
    final seen = <String>{};
    final list = <String>[];
    for (final o in origins) {
      for (final v in o.varieties) {
        if (seen.add(v.toLowerCase())) list.add(v);
      }
    }
    return list.isEmpty ? null : list.join(', ');
  }

  /// Processes of the coffee, without repeats: those of its components.
  List<ProcessMethod> get processes =>
      {for (final o in origins) ?o.process}.toList();

  /// "Natural · Washed", or null when no process is known.
  String? get processLabel {
    final p = processes;
    return p.isEmpty ? null : p.map((e) => e.label).join(' · ');
  }

  /// The row of the `coffees` table (components and formats have their own).
  Map<String, Object?> toRow() => {
        if (id != null) 'id': id,
        'uuid': uuid,
        'name': name.trim(),
        'roaster': roaster?.trim(),
        'edition': edition,
        'limited_edition': limitedEdition ? 1 : 0,
        'discontinued': discontinued ? 1 : 0,
        'photo_path': photoPath,
        'is_favorite': isFavorite ? 1 : 0,
        'is_specialty': isSpecialty ? 1 : 0,
        'sca_score': scaScore,
        'roast_level': roastLevel?.name,
        'species': species?.name,
        'arabica_percent': arabicaPercent,
        'composition': composition.name,
        'is_decaf': isDecaf ? 1 : 0,
        'decaf_method': decafMethod?.name,
        'best_for': bestFor.map((e) => e.name).join(','),
        'roaster_notes': jsonEncode(roasterNotes),
        'description': description,
        'product_url': productUrl,
        'importer': importer,
        'certifications': jsonEncode([
          for (final c in Certification.values)
            if (certifications.contains(c)) c.name,
        ]),
        'rating': rating,
        'aroma_tags': jsonEncode(aromaTags),
        'aroma_notes': aromaNotes,
        'flavor_tags': jsonEncode(flavorTags),
        'flavor_notes': flavorNotes,
        'acidity': acidity,
        'body': body,
        'sweetness': sweetness,
        'bitterness': bitterness,
        'aftertaste': aftertaste,
        'personal_notes': personalNotes,
        'would_buy_again': _fromNullableBool(wouldBuyAgain),
        'source_url': sourceUrl,
        'catalog_id': catalogId,
        'catalog_status': catalogStatus.name,
        'catalog_snapshot': catalogSnapshot,
        'catalog_updated_at': catalogUpdatedAt?.millisecondsSinceEpoch,
        'catalog_notice_shown': catalogNoticeShown ? 1 : 0,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory Coffee.fromRow(Map<String, Object?> r,
      {List<Origin>? origins, List<CoffeePackage>? packages}) {
    final bestForRaw = (r['best_for'] as String?) ?? '';
    final uuid = r['uuid'] as String?;
    return Coffee(
      id: _toInt(r['id']),
      uuid: (uuid == null || uuid.isEmpty) ? null : uuid,
      name: r['name'] as String? ?? '',
      roaster: r['roaster'] as String?,
      edition: r['edition'] as String?,
      limitedEdition: _toBool(r['limited_edition']),
      discontinued: _toBool(r['discontinued']),
      packages: packages,
      photoPath: r['photo_path'] as String?,
      isFavorite: _toBool(r['is_favorite']),
      isSpecialty: _toBool(r['is_specialty']),
      scaScore: _toDouble(r['sca_score']),
      roastLevel: r['roast_level'] == null
          ? null
          : enumByName(RoastLevel.values, r['roast_level'] as String?,
              RoastLevel.medium),
      species: r['species'] == null
          ? null
          : enumByName(
              Species.values, r['species'] as String?, Species.other),
      arabicaPercent: _toInt(r['arabica_percent']),
      composition: enumByName(Composition.values, r['composition'] as String?,
          Composition.singleOrigin),
      isDecaf: _toBool(r['is_decaf']),
      decafMethod: r['decaf_method'] == null
          ? null
          : enumByName(
              DecafMethod.values, r['decaf_method'] as String?, DecafMethod.other),
      bestFor: {
        for (final n in bestForRaw.split(','))
          if (n.isNotEmpty)
            enumByName(BrewTarget.values, n, BrewTarget.omni),
      },
      roasterNotes: _decodeList(r['roaster_notes']),
      description: r['description'] as String?,
      productUrl: r['product_url'] as String?,
      importer: r['importer'] as String?,
      certifications: {
        for (final n in _decodeList(r['certifications']))
          ...Certification.values.where((c) => c.name == n),
      },
      rating: _toDouble(r['rating']),
      aromaTags: _decodeList(r['aroma_tags']),
      aromaNotes: r['aroma_notes'] as String?,
      flavorTags: _decodeList(r['flavor_tags']),
      flavorNotes: r['flavor_notes'] as String?,
      acidity: _toInt(r['acidity']),
      body: _toInt(r['body']),
      sweetness: _toInt(r['sweetness']),
      bitterness: _toInt(r['bitterness']),
      aftertaste: _toInt(r['aftertaste']),
      personalNotes: r['personal_notes'] as String?,
      wouldBuyAgain: _toNullableBool(r['would_buy_again']),
      sourceUrl: r['source_url'] as String?,
      catalogId: r['catalog_id'] as String?,
      catalogStatus: enumByName(CatalogStatus.values,
          r['catalog_status'] as String?, CatalogStatus.personal),
      catalogSnapshot: r['catalog_snapshot'] as String?,
      catalogUpdatedAt: _toDate(r['catalog_updated_at']),
      catalogNoticeShown: _toBool(r['catalog_notice_shown']),
      origins: origins,
      createdAt: _toDate(r['created_at']),
      updatedAt: _toDate(r['updated_at']),
    );
  }

  /// Deep copy (used by the edit form so cancelling does not mutate state).
  Coffee copy() => Coffee.fromRow(
        toRow(),
        origins: [for (final o in origins) o.copy()],
        packages: [for (final p in packages) p.copy()],
      );

  /// The catalog sheet of this coffee: what is printed on the bag or comes
  /// from the Coffee DB, with nothing personal (no rating, tasting, notes,
  /// favourite or would-buy-again). The Wishlist only ever shows this.
  Coffee asCatalogEntry() => copy()
    ..isFavorite = false
    ..rating = null
    ..aromaTags = []
    ..aromaNotes = null
    ..flavorTags = []
    ..flavorNotes = null
    ..acidity = null
    ..body = null
    ..sweetness = null
    ..bitterness = null
    ..aftertaste = null
    ..personalNotes = null
    ..wouldBuyAgain = null;
}

class Purchase {
  Purchase({
    this.id,
    String? uuid,
    required this.coffeeId,
    DateTime? date,
    this.price,
    this.currency = 'EUR',
    this.weightG,
    this.shop,
    this.roastDate,
    this.openedDate,
    this.finishedDate,
    this.form,
    this.notes,
  })  : uuid = uuid ?? newUuidV7(),
        date = date ?? DateTime.now();

  int? id;
  String uuid;
  int coffeeId;
  DateTime date;
  double? price;
  String currency;
  int? weightG;
  String? shop;
  DateTime? roastDate;
  DateTime? openedDate;

  /// When the bag was used up. A finished bag leaves "At home" and is no
  /// longer tracked for freshness.
  DateTime? finishedDate;

  /// Whole bean or ground; null in the bags logged before v14, which count as
  /// the form of their coffee.
  CoffeeForm? form;
  String? notes;

  bool get isFinished => finishedDate != null;
  bool get isOpen => openedDate != null && finishedDate == null;

  /// Bought before [other] (by date, then by the order they were logged).
  bool boughtBefore(Purchase other) =>
      date.isBefore(other.date) ||
      (date == other.date && (id ?? 0) < (other.id ?? 0));

  /// Price per kilogram, when both price and weight are known.
  double? get pricePerKg =>
      (price != null && weightG != null && weightG! > 0)
          ? price! / weightG! * 1000
          : null;

  Map<String, Object?> toRow() => {
        if (id != null) 'id': id,
        'uuid': uuid,
        'coffee_id': coffeeId,
        'date': date.millisecondsSinceEpoch,
        'price': price,
        'currency': currency,
        'weight_g': weightG,
        'shop': shop,
        'roast_date': roastDate?.millisecondsSinceEpoch,
        'opened_date': openedDate?.millisecondsSinceEpoch,
        'finished_date': finishedDate?.millisecondsSinceEpoch,
        'form': form?.name,
        'notes': notes,
      };

  factory Purchase.fromRow(Map<String, Object?> r) => Purchase(
        id: _toInt(r['id']),
        uuid: _uuidOf(r),
        coffeeId: _toInt(r['coffee_id'])!,
        date: _toDate(r['date']),
        price: _toDouble(r['price']),
        currency: r['currency'] as String? ?? 'EUR',
        weightG: _toInt(r['weight_g']),
        shop: r['shop'] as String?,
        roastDate: _toDate(r['roast_date']),
        openedDate: _toDate(r['opened_date']),
        finishedDate: _toDate(r['finished_date']),
        form: CoffeeForm.values.asNameMap()[r['form']],
        notes: r['notes'] as String?,
      );
}

/// A coffee with everything attached, used by the detail screen.
class CoffeeDetail {
  CoffeeDetail(this.coffee, this.purchases, this.recipes, this.equipment);
  final Coffee coffee;
  final List<Purchase> purchases;
  final List<Recipe> recipes;

  /// Equipment referenced by [recipes], by id.
  final Map<int, Equipment> equipment;
}

/// A recipe with its coffee, for the Recipes tab.
class RecipeListItem {
  RecipeListItem(this.recipe, this.coffee);
  final Recipe recipe;

  /// Light coffee (no origins/tasting), enough for a list row.
  final Coffee coffee;
}

/// Where a coffee's bag is: open (the fridge), unopened (the pantry),
/// finished, or no bag logged at all.
enum BagState {
  open,
  unopened,
  finished,
  none;

  String get label => switch (this) {
        open => l10n.bagOpen,
        unopened => l10n.bagUnopened,
        finished => l10n.bagFinished,
        none => l10n.bagNone,
      };

  bool get atHome => this == open || this == unopened;
}

/// The bags of one coffee still at home: not finished, and not bought before
/// a bag that is (bags are used in the order they were bought, so an older
/// bag logged later only to keep the history does not come back home).
/// The same rule as `atHomeBag` in the repository's queries.
List<Purchase> bagsAtHome(List<Purchase> purchases) => [
      for (final p in purchases)
        if (!p.isFinished && !purchases.any((q) => q.isFinished && p.boughtBefore(q))) p,
    ];

/// The bag a coffee's freshness and actions are about: the open one (the last
/// opened, if several), else the first bought still sealed, else the last
/// finished. Null without purchases.
Purchase? currentBag(List<Purchase> purchases) {
  if (purchases.isEmpty) return null;
  final home = bagsAtHome(purchases);
  final open = home.where((p) => p.openedDate != null).toList()
    ..sort((a, b) => b.openedDate!.compareTo(a.openedDate!));
  if (open.isNotEmpty) return open.first;
  final sealed = [...home]..sort((a, b) => a.boughtBefore(b) ? -1 : 1);
  if (sealed.isNotEmpty) return sealed.first;
  return ([...purchases]..sort((a, b) => a.boughtBefore(b) ? 1 : -1)).first;
}

/// State of [bag], as returned by [currentBag] (it treats bags bought before a
/// finished one as finished too).
BagState bagStateOf(Purchase? bag, List<Purchase> purchases) {
  if (bag == null) return BagState.none;
  if (!bagsAtHome(purchases).contains(bag)) return BagState.finished;
  return bag.openedDate != null ? BagState.open : BagState.unopened;
}

/// A coffee as shown in the library list.
///
/// In "At home" there is one item per coffee and state: a coffee with an open
/// bag and a sealed one shows once under Open and once under Unopened, and
/// [bagCount] says how many bags of it are in that state.
class CoffeeListItem {
  CoffeeListItem(this.coffee, this.lastPurchase, this.purchaseCount,
      {this.favoriteRecipe,
      this.favoriteRecipeType,
      this.roastDate,
      this.openedDate,
      this.finishedDate,
      this.bagForm,
      this.state = BagState.none,
      this.bagCount = 0});
  final Coffee coffee;
  final DateTime? lastPurchase;
  final int purchaseCount;

  /// "Equipment · Drink" of the recipe marked as favourite, if any.
  final String? favoriteRecipe;

  /// [favoriteRecipe] with the drink in the language of the app.
  String? get favoriteRecipeTitle {
    final recipe = favoriteRecipe;
    if (recipe == null) return null;
    final at = recipe.lastIndexOf(' · ') + 3;
    return recipe.substring(0, at) + equipmentTerm(recipe.substring(at));
  }

  /// Equipment of that recipe, for its glyph on the card.
  final EquipmentType? favoriteRecipeType;

  /// Dates of the bag this item is about (see [currentBag]), for freshness.
  final DateTime? roastDate;
  final DateTime? openedDate;
  final DateTime? finishedDate;

  /// Form of that bag; null when it was not said.
  final CoffeeForm? bagForm;

  final BagState state;

  /// Bags of this coffee in [state] (0 for [BagState.none]).
  final int bagCount;

  /// The discreet tag of a Wishlist card: "At home" when a bag of it is at
  /// home now, "Bought before" when it was bought and finished, else null.
  String? get wishlistBadge => switch (state) {
        BagState.open || BagState.unopened => l10n.atHome,
        BagState.finished => l10n.boughtBefore,
        BagState.none => null,
      };
}
