import 'dart:convert';

import 'enums.dart';
import 'equipment.dart';

List<String> _decodeList(Object? raw) {
  if (raw == null || raw is! String || raw.isEmpty) return [];
  try {
    return (jsonDecode(raw) as List).map((e) => e.toString()).toList();
  } catch (_) {
    return [];
  }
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
class Origin {
  Origin({
    required this.countryCode,
    this.region,
    this.producer,
    this.altitudeMin,
    this.altitudeMax,
    this.varieties,
    this.harvest,
    this.process,
    this.percent,
  });

  String countryCode;
  String? region;
  String? producer;
  int? altitudeMin;
  int? altitudeMax;
  String? varieties;

  /// Harvest or crop year of this part, as the roaster gives it ("2024/25").
  String? harvest;

  /// How this part was processed. In a blend each part can differ
  /// (a natural Brazil with a washed Colombia).
  ProcessMethod? process;

  /// Share of the blend, 1..100. Optional.
  int? percent;

  bool get hasDetails =>
      producer != null ||
      altitudeMin != null ||
      altitudeMax != null ||
      varieties != null ||
      harvest != null ||
      process != null;

  String? get altitudeLabel => formatAltitude(altitudeMin, altitudeMax);

  Origin copy() => Origin(
        countryCode: countryCode,
        region: region,
        producer: producer,
        altitudeMin: altitudeMin,
        altitudeMax: altitudeMax,
        varieties: varieties,
        harvest: harvest,
        process: process,
        percent: percent,
      );

  Map<String, Object?> toRow(int coffeeId, int position) => {
        'coffee_id': coffeeId,
        'country_code': countryCode,
        'region': region,
        'producer': producer,
        'altitude_min': altitudeMin,
        'altitude_max': altitudeMax,
        'varieties': varieties,
        'harvest': harvest,
        'process': process?.name,
        'percent': percent,
        'position': position,
      };

  factory Origin.fromRow(Map<String, Object?> r) => Origin(
        countryCode: r['country_code'] as String,
        region: r['region'] as String?,
        producer: r['producer'] as String?,
        altitudeMin: _toInt(r['altitude_min']),
        altitudeMax: _toInt(r['altitude_max']),
        varieties: r['varieties'] as String?,
        harvest: r['harvest'] as String?,
        process: r['process'] == null
            ? null
            : enumByName(ProcessMethod.values, r['process'] as String?, ProcessMethod.other),
        percent: _toInt(r['percent']),
      );
}

/// "1700–1900 masl", "1500 masl" or null.
String? formatAltitude(int? min, int? max) {
  if (min == null && max == null) return null;
  if (min != null && max != null && min != max) return '$min–$max masl';
  return '${min ?? max} masl';
}

/// A coffee (one product / bag reference) in the personal library.
class Coffee {
  Coffee({
    this.id,
    this.name = '',
    this.roaster,
    this.barcode,
    this.form = CoffeeForm.wholeBean,
    this.photoPath,
    this.isFavorite = false,
    this.isSpecialty = false,
    this.scaScore,
    this.roastLevel,
    this.process,
    this.altitudeMin,
    this.altitudeMax,
    this.varieties,
    this.species,
    this.arabicaPercent,
    this.composition = Composition.singleOrigin,
    this.isDecaf = false,
    this.producer,
    this.harvest,
    Set<BrewTarget>? bestFor,
    List<String>? roasterNotes,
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
    List<Origin>? origins,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : bestFor = bestFor ?? {},
        roasterNotes = roasterNotes ?? [],
        aromaTags = aromaTags ?? [],
        flavorTags = flavorTags ?? [],
        origins = origins ?? [],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  int? id;
  String name;
  String? roaster;
  String? barcode;
  CoffeeForm form;
  String? photoPath;
  bool isFavorite;

  // Specialty / origin profile
  bool isSpecialty;
  double? scaScore;
  RoastLevel? roastLevel;
  ProcessMethod? process;
  int? altitudeMin;
  int? altitudeMax;
  String? varieties;
  Species? species;
  int? arabicaPercent;
  Composition composition;
  bool isDecaf;
  String? producer;
  String? harvest;
  Set<BrewTarget> bestFor;
  List<String> roasterNotes;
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
  DateTime createdAt;
  DateTime updatedAt;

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

  String get displayRoaster => (roaster == null || roaster!.isEmpty)
      ? 'Unknown roaster'
      : roaster!;

  /// "100% Arabica", "70% Arabica" for a blend with robusta, or the species
  /// alone when no share is known. Null when nothing is known.
  String? get speciesLabel {
    final p = arabicaPercent;
    if (p != null && species != Species.robusta && species != Species.other) {
      if (p >= 100) return Species.arabica.label;
      if (p <= 0) return Species.robusta.label;
      return '$p% Arabica';
    }
    return species?.label;
  }

  /// Farm, altitude and varieties live on each origin. The coffee-level
  /// fields only hold them for a coffee without any origin (or data saved
  /// before v6); these getters read whichever applies.
  bool get _detailsOnOrigins => origins.any((o) => o.hasDetails);

  /// Altitude span of the whole coffee (lowest to highest component).
  String? get altitudeLabel {
    if (!_detailsOnOrigins) return formatAltitude(altitudeMin, altitudeMax);
    final values = [
      for (final o in origins) ...[o.altitudeMin, o.altitudeMax],
    ].whereType<int>().toList();
    if (values.isEmpty) return null;
    values.sort();
    return formatAltitude(values.first, values.last);
  }

  String? _joined(String? Function(Origin) of, String? fallback) {
    if (!_detailsOnOrigins) return fallback;
    final seen = <String>{};
    for (final o in origins) {
      final v = of(o)?.trim();
      if (v != null && v.isNotEmpty) seen.add(v);
    }
    return seen.isEmpty ? null : seen.join(' · ');
  }

  String? get producerLabel => _joined((o) => o.producer, producer);
  String? get varietiesLabel => _joined((o) => o.varieties, varieties);
  String? get harvestLabel => _joined((o) => o.harvest, harvest);

  /// Processes of the coffee, without repeats: those of its origins, or the
  /// coffee's own when no origin has one (no origins, or older data).
  List<ProcessMethod> get processes {
    final fromOrigins = {for (final o in origins) ?o.process}.toList();
    if (fromOrigins.isNotEmpty) return fromOrigins;
    return [?process];
  }

  /// "Natural · Washed", or null when no process is known.
  String? get processLabel {
    final p = processes;
    return p.isEmpty ? null : p.map((e) => e.label).join(' · ');
  }

  /// Moves coffee-level farm/altitude/varieties/harvest onto the first
  /// origin, where it has none of its own, and clears them on the coffee.
  /// The process described the whole coffee, so every origin without one
  /// takes it. Used by the edit form so the values end up on the origin
  /// they belong to.
  void moveDetailsToOrigins() {
    if (origins.isEmpty) return;
    for (final o in origins) {
      o.process ??= process;
    }
    process = null;
    final first = origins.first;
    first
      ..producer ??= producer
      ..varieties ??= varieties
      ..harvest ??= harvest;
    if (first.altitudeMin == null && first.altitudeMax == null) {
      first
        ..altitudeMin = altitudeMin
        ..altitudeMax = altitudeMax;
    }
    producer = null;
    altitudeMin = null;
    altitudeMax = null;
    varieties = null;
    harvest = null;
  }

  Map<String, Object?> toRow() => {
        if (id != null) 'id': id,
        'name': name.trim(),
        'roaster': roaster?.trim(),
        'barcode': barcode?.trim(),
        'form': form.name,
        'photo_path': photoPath,
        'is_favorite': isFavorite ? 1 : 0,
        'is_specialty': isSpecialty ? 1 : 0,
        'sca_score': scaScore,
        'roast_level': roastLevel?.name,
        'process': process?.name,
        'altitude_min': altitudeMin,
        'altitude_max': altitudeMax,
        'varieties': varieties,
        'species': species?.name,
        'arabica_percent': arabicaPercent,
        'composition': composition.name,
        'is_decaf': isDecaf ? 1 : 0,
        'producer': producer,
        'harvest': harvest,
        'best_for': bestFor.map((e) => e.name).join(','),
        'roaster_notes': jsonEncode(roasterNotes),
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
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory Coffee.fromRow(Map<String, Object?> r, {List<Origin>? origins}) {
    final bestForRaw = (r['best_for'] as String?) ?? '';
    return Coffee(
      id: _toInt(r['id']),
      name: r['name'] as String? ?? '',
      roaster: r['roaster'] as String?,
      barcode: r['barcode'] as String?,
      form: enumByName(
          CoffeeForm.values, r['form'] as String?, CoffeeForm.wholeBean),
      photoPath: r['photo_path'] as String?,
      isFavorite: _toBool(r['is_favorite']),
      isSpecialty: _toBool(r['is_specialty']),
      scaScore: _toDouble(r['sca_score']),
      roastLevel: r['roast_level'] == null
          ? null
          : enumByName(RoastLevel.values, r['roast_level'] as String?,
              RoastLevel.medium),
      process: r['process'] == null
          ? null
          : enumByName(ProcessMethod.values, r['process'] as String?,
              ProcessMethod.other),
      altitudeMin: _toInt(r['altitude_min']),
      altitudeMax: _toInt(r['altitude_max']),
      varieties: r['varieties'] as String?,
      species: r['species'] == null
          ? null
          : enumByName(
              Species.values, r['species'] as String?, Species.other),
      arabicaPercent: _toInt(r['arabica_percent']),
      composition: enumByName(Composition.values, r['composition'] as String?,
          Composition.singleOrigin),
      isDecaf: _toBool(r['is_decaf']),
      producer: r['producer'] as String?,
      harvest: r['harvest'] as String?,
      bestFor: {
        for (final n in bestForRaw.split(','))
          if (n.isNotEmpty)
            enumByName(BrewTarget.values, n, BrewTarget.omni),
      },
      roasterNotes: _decodeList(r['roaster_notes']),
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
      origins: origins,
      createdAt: _toDate(r['created_at']),
      updatedAt: _toDate(r['updated_at']),
    );
  }

  /// Deep copy (used by the edit form so cancelling does not mutate state).
  Coffee copy() => Coffee.fromRow(
        toRow(),
        origins: [for (final o in origins) o.copy()],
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
    required this.coffeeId,
    DateTime? date,
    this.price,
    this.currency = 'EUR',
    this.weightG,
    this.shop,
    this.roastDate,
    this.openedDate,
    this.finishedDate,
    this.notes,
  }) : date = date ?? DateTime.now();

  int? id;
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
        'coffee_id': coffeeId,
        'date': date.millisecondsSinceEpoch,
        'price': price,
        'currency': currency,
        'weight_g': weightG,
        'shop': shop,
        'roast_date': roastDate?.millisecondsSinceEpoch,
        'opened_date': openedDate?.millisecondsSinceEpoch,
        'finished_date': finishedDate?.millisecondsSinceEpoch,
        'notes': notes,
      };

  factory Purchase.fromRow(Map<String, Object?> r) => Purchase(
        id: _toInt(r['id']),
        coffeeId: _toInt(r['coffee_id'])!,
        date: _toDate(r['date']),
        price: _toDouble(r['price']),
        currency: r['currency'] as String? ?? 'EUR',
        weightG: _toInt(r['weight_g']),
        shop: r['shop'] as String?,
        roastDate: _toDate(r['roast_date']),
        openedDate: _toDate(r['opened_date']),
        finishedDate: _toDate(r['finished_date']),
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
  open('Open'),
  unopened('Unopened'),
  finished('Finished'),
  none('No bag logged');

  const BagState(this.label);
  final String label;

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
      this.state = BagState.none,
      this.bagCount = 0});
  final Coffee coffee;
  final DateTime? lastPurchase;
  final int purchaseCount;

  /// "Equipment · Drink" of the recipe marked as favourite, if any.
  final String? favoriteRecipe;

  /// Equipment of that recipe, for its glyph on the card.
  final EquipmentType? favoriteRecipeType;

  /// Dates of the bag this item is about (see [currentBag]), for freshness.
  final DateTime? roastDate;
  final DateTime? openedDate;
  final DateTime? finishedDate;

  final BagState state;

  /// Bags of this coffee in [state] (0 for [BagState.none]).
  final int bagCount;

  /// The discreet tag of a Wishlist card: "At home" when a bag of it is at
  /// home now, "Bought before" when it was bought and finished, else null.
  String? get wishlistBadge => switch (state) {
        BagState.open || BagState.unopened => 'At home',
        BagState.finished => 'Bought before',
        BagState.none => null,
      };
}
