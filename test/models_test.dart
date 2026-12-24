import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/domain/uuid_v7.dart';

Coffee _full() => Coffee(
      id: 9,
      name: ' Kieni AA ',
      roaster: ' Nomad ',
      uuid: '01900000-0000-7000-8000-000000000001',
      edition: 'Lot 23',
      limitedEdition: true,
      discontinued: true,
      packages: [
        CoffeePackage(form: CoffeeForm.ground, weightG: 250, barcode: ' 123 '),
        CoffeePackage(weightG: 1000, barcode: '456'),
      ],
      photoPath: '/p.jpg',
      isFavorite: true,
      isSpecialty: true,
      scaScore: 88.5,
      roastLevel: RoastLevel.mediumLight,
      species: Species.arabica,
      arabicaPercent: 100,
      composition: Composition.blend,
      isDecaf: true,
      decafMethod: DecafMethod.swissWater,
      description: 'From the roaster',
      productUrl: 'https://example.org/p',
      importer: 'Covoya',
      certifications: {Certification.organic, Certification.fairTrade},
      bestFor: {BrewTarget.filter, BrewTarget.aeroPress},
      roasterNotes: ['Blackcurrant', 'Grapefruit'],
      rating: 4.5,
      aromaTags: ['Jasmine'],
      aromaNotes: 'floral',
      flavorTags: ['Lemon', 'Honey'],
      flavorNotes: 'juicy',
      acidity: 5,
      body: 2,
      sweetness: 4,
      bitterness: 1,
      aftertaste: 3,
      personalNotes: 'great',
      wouldBuyAgain: false,
      sourceUrl: 'https://example.org/x',
      catalogId: 'abc',
      catalogStatus: CatalogStatus.unverified,
      catalogSnapshot: '{"name":"x"}',
      catalogUpdatedAt: DateTime(2026, 3, 1),
      catalogNoticeShown: true,
      origins: [Origin(countryCode: 'KE', region: 'Nyeri')],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 2, 1),
    );

void main() {
  group('Coffee', () {
    test('row round trip keeps every field (and trims text)', () {
      final c = _full();
      final back = Coffee.fromRow(c.toRow(),
          origins: [for (final o in c.origins) Origin.fromRow(o.toRow(9, 0))],
          packages: [for (final p in c.packages) CoffeePackage.fromRow(p.toRow(9, 0))]);
      expect(back.id, 9);
      expect(back.uuid, '01900000-0000-7000-8000-000000000001');
      expect(back.name, 'Kieni AA');
      expect(back.roaster, 'Nomad');
      expect(back.edition, 'Lot 23');
      expect([back.limitedEdition, back.discontinued], [true, true]);
      expect(back.barcodes, ['123', '456']);
      expect(back.form, CoffeeForm.ground);
      expect(back.decafMethod, DecafMethod.swissWater);
      expect(back.description, 'From the roaster');
      expect(back.productUrl, 'https://example.org/p');
      expect(back.importer, 'Covoya');
      expect(back.certifications, {Certification.organic, Certification.fairTrade});
      expect(back.catalogId, 'abc');
      expect(back.catalogStatus, CatalogStatus.unverified);
      expect(back.catalogSnapshot, '{"name":"x"}');
      expect(back.catalogUpdatedAt, DateTime(2026, 3, 1));
      expect(back.catalogNoticeShown, isTrue);
      expect(back.photoPath, '/p.jpg');
      expect(back.isFavorite, isTrue);
      expect(back.isSpecialty, isTrue);
      expect(back.scaScore, 88.5);
      expect(back.roastLevel, RoastLevel.mediumLight);
      expect(back.species, Species.arabica);
      expect(back.arabicaPercent, 100);
      expect(back.composition, Composition.blend);
      expect(back.isDecaf, isTrue);
      expect(back.bestFor, {BrewTarget.filter, BrewTarget.aeroPress});
      expect(back.roasterNotes, ['Blackcurrant', 'Grapefruit']);
      expect(back.rating, 4.5);
      expect(back.aromaTags, ['Jasmine']);
      expect(back.aromaNotes, 'floral');
      expect(back.flavorTags, ['Lemon', 'Honey']);
      expect(back.flavorNotes, 'juicy');
      expect([back.acidity, back.body, back.sweetness, back.bitterness, back.aftertaste],
          [5, 2, 4, 1, 3]);
      expect(back.personalNotes, 'great');
      expect(back.wouldBuyAgain, isFalse);
      expect(back.sourceUrl, 'https://example.org/x');
      expect(back.createdAt, DateTime(2026, 1, 1));
      expect(back.updatedAt, DateTime(2026, 2, 1));
    });

    test('a new coffee has no id in its row', () {
      expect(Coffee(name: 'X').toRow().containsKey('id'), isFalse);
    });

    test('a minimal row reads with safe defaults', () {
      final c = Coffee.fromRow({'name': null});
      expect(c.name, '');
      expect(c.form, CoffeeForm.wholeBean);
      expect(c.composition, Composition.singleOrigin);
      expect(c.roastLevel, isNull);
      expect(c.species, isNull);
      expect(c.catalogStatus, CatalogStatus.personal);
      expect(isUuidV7(c.uuid), isTrue);
      expect(c.packages.single.form, CoffeeForm.wholeBean);
      expect(c.bestFor, isEmpty);
      expect(c.roasterNotes, isEmpty);
      expect(c.wouldBuyAgain, isNull);
      expect(c.isFavorite, isFalse);
      expect(c.origins, isEmpty);
    });

    test('unknown enum names fall back instead of crashing', () {
      final c = Coffee.fromRow({
        'roast_level': 'blonde',
        'decaf_method': 'magic',
        'catalog_status': 'lost',
        'certifications': '["organic","gluten-free"]',
        'species': 'liberica',
        'composition': 'triple',
        'best_for': 'filter,,siphon',
      });
      expect(c.roastLevel, RoastLevel.medium);
      expect(c.decafMethod, DecafMethod.other);
      expect(c.catalogStatus, CatalogStatus.personal);
      expect(c.certifications, {Certification.organic});
      expect(c.species, Species.other);
      expect(c.composition, Composition.singleOrigin);
      expect(c.bestFor, {BrewTarget.filter, BrewTarget.omni});
    });

    test('broken tag lists read as empty', () {
      final c = Coffee.fromRow({
        'roaster_notes': 'not json',
        'aroma_tags': '',
        'flavor_tags': '{"a":1}',
      });
      expect(c.roasterNotes, isEmpty);
      expect(c.aromaTags, isEmpty);
      expect(c.flavorTags, isEmpty);
    });

    test('would-buy-again keeps its three states', () {
      for (final v in [true, false, null]) {
        expect(Coffee.fromRow(Coffee(wouldBuyAgain: v).toRow()).wouldBuyAgain, v);
      }
    });

    test('copy is deep: editing it leaves the original untouched', () {
      final a = _full();
      final b = a.copy();
      b.origins.first.region = 'Kirinyaga';
      b.origins.add(Origin(countryCode: 'ET'));
      b.flavorTags.add('Peach');
      b.bestFor.add(BrewTarget.espresso);
      b.name = 'Other';
      expect(a.origins.single.region, 'Nyeri');
      expect(a.flavorTags, ['Lemon', 'Honey']);
      expect(a.bestFor, {BrewTarget.filter, BrewTarget.aeroPress});
      expect(a.name, ' Kieni AA ');
      expect(b.id, a.id);
    });

    test('hasTasting notices any personal tasting', () {
      expect(Coffee().hasTasting, isFalse);
      expect(Coffee(personalNotes: '').hasTasting, isFalse);
      expect(Coffee(rating: 3).hasTasting, isTrue);
      expect(Coffee(body: 2).hasTasting, isTrue);
      expect(Coffee(aftertaste: 2).hasTasting, isTrue);
      expect(Coffee(aromaTags: ['Rose']).hasTasting, isTrue);
      expect(Coffee(flavorTags: ['Lime']).hasTasting, isTrue);
      expect(Coffee(wouldBuyAgain: false).hasTasting, isTrue);
      expect(Coffee(aromaNotes: 'x').hasTasting, isTrue);
      expect(Coffee(flavorNotes: 'x').hasTasting, isTrue);
      expect(Coffee(personalNotes: 'x').hasTasting, isTrue);
      // Roaster notes are not a personal tasting.
      expect(Coffee(roasterNotes: ['Cocoa']).hasTasting, isFalse);
    });

    test('hasTastingNotes ignores the stars and would-buy-again', () {
      expect(Coffee().hasTastingNotes, isFalse);
      expect(Coffee(rating: 4, wouldBuyAgain: true).hasTastingNotes, isFalse);
      expect(Coffee(personalNotes: '').hasTastingNotes, isFalse);
      expect(Coffee(acidity: 3).hasTastingNotes, isTrue);
      expect(Coffee(aftertaste: 2).hasTastingNotes, isTrue);
      expect(Coffee(aromaTags: ['Rose']).hasTastingNotes, isTrue);
      expect(Coffee(flavorTags: ['Lime']).hasTastingNotes, isTrue);
      expect(Coffee(aromaNotes: 'x').hasTastingNotes, isTrue);
      expect(Coffee(flavorNotes: 'x').hasTastingNotes, isTrue);
      expect(Coffee(personalNotes: 'x').hasTastingNotes, isTrue);
    });

    test('displayRoaster', () {
      expect(Coffee().displayRoaster, 'Unknown roaster');
      expect(Coffee(roaster: '').displayRoaster, 'Unknown roaster');
      expect(Coffee(roaster: 'Nomad').displayRoaster, 'Nomad');
    });

    test('speciesLabel gives the arabica share as roasters print it', () {
      String? of({Species? s, int? p}) =>
          Coffee(name: 'x', species: s, arabicaPercent: p).speciesLabel;
      expect(of(), isNull);
      expect(of(s: Species.arabica), '100% Arabica');
      expect(of(p: 100), '100% Arabica');
      expect(of(s: Species.arabicaRobusta, p: 70), '70% Arabica');
      expect(of(s: Species.arabicaRobusta, p: 0), '100% Robusta');
      expect(of(s: Species.arabicaRobusta), 'Arabica / Robusta');
      expect(of(s: Species.robusta), '100% Robusta');
      expect(of(s: Species.robusta, p: 100), '100% Robusta');
    });

    test('altitudeLabel', () {
      Coffee of(Origin o) => Coffee(origins: [o]);
      expect(Coffee().altitudeLabel, isNull);
      expect(of(Origin(altitudeMin: 1200)).altitudeLabel, '1200 masl');
      expect(of(Origin(altitudeMax: 1900)).altitudeLabel, '1900 masl');
      expect(of(Origin(altitudeMin: 1500, altitudeMax: 1500)).altitudeLabel, '1500 masl');
      expect(of(Origin(altitudeMin: 1700, altitudeMax: 1900)).altitudeLabel, '1700–1900 masl');
    });

    test('a new coffee gets a uuid v7 and one format; the form is the first format', () {
      final a = Coffee(), b = Coffee();
      expect(isUuidV7(a.uuid), isTrue);
      expect(a.uuid, isNot(b.uuid));
      expect(a.packages.single.form, CoffeeForm.wholeBean);
      expect(Coffee(packages: []).packages, hasLength(1));
      final c = Coffee(packages: [
        CoffeePackage(form: CoffeeForm.ground),
        CoffeePackage(),
      ]);
      expect(c.form, CoffeeForm.ground);
    });

    test('barcodes lists the codes of its formats, without the empty ones', () {
      final c = Coffee(packages: [
        CoffeePackage(barcode: '1'),
        CoffeePackage(barcode: ''),
        CoffeePackage(),
        CoffeePackage(barcode: '2'),
      ]);
      expect(c.barcodes, ['1', '2']);
    });

    test('copy keeps the uuid, the formats and the catalog link', () {
      final a = _full();
      final b = a.copy();
      expect(b.uuid, a.uuid);
      expect(b.toRow(), a.toRow());
      expect(b.packages.map((p) => p.toRow(1, 0)), a.packages.map((p) => p.toRow(1, 0)));
      b.packages.first.weightG = 1;
      expect(a.packages.first.weightG, 250);
      b.certifications.add(Certification.demeter);
      expect(a.certifications, hasLength(2));
    });
  });

  group('CoffeePackage', () {
    test('label: form and weight, in kg from 1000 g', () {
      String label(int? g, [CoffeeForm f = CoffeeForm.wholeBean]) =>
          CoffeePackage(form: f, weightG: g).label;
      expect(label(250), 'Whole bean · 250 g');
      expect(label(1000, CoffeeForm.ground), 'Ground · 1 kg');
      expect(label(1500), 'Whole bean · 1.5 kg');
      expect(label(1250), 'Whole bean · 1.25 kg');
      expect(label(999), 'Whole bean · 999 g');
      expect(label(100000), 'Whole bean · 100 kg');
      expect(label(null, CoffeeForm.ground), 'Ground');
    });

    test('row round trip; an empty barcode is stored as null', () {
      final row = CoffeePackage(form: CoffeeForm.ground, weightG: 500, barcode: ' 84 ')
          .toRow(3, 2);
      expect(row, {
        'coffee_id': 3, 'position': 2, 'form': 'ground', 'weight_g': 500, 'barcode': '84',
      });
      final p = CoffeePackage.fromRow(row);
      expect([p.form, p.weightG, p.barcode], [CoffeeForm.ground, 500, '84']);
      expect(CoffeePackage(barcode: '  ').toRow(1, 0)['barcode'], isNull);
      expect(CoffeePackage.fromRow({'form': 'capsule'}).form, CoffeeForm.wholeBean);
    });
  });

  group('Origin', () {
    test('row round trip', () {
      final row = Origin(
        countryCode: 'ET',
        region: 'Guji',
        producer: 'Hambela',
        washingStation: 'Kebado',
        altitudeMin: 1900,
        altitudeMax: 2200,
        varieties: ['Heirloom', 'Bourbon'],
        harvest: '2024/25',
        process: ProcessMethod.natural,
        processDetail: '72 h anaerobic',
        percent: 40,
      ).toRow(5, 1);
      expect(row, {
        'coffee_id': 5, 'country_code': 'ET', 'region': 'Guji', 'producer': 'Hambela',
        'washing_station': 'Kebado', 'altitude_min': 1900, 'altitude_max': 2200,
        'varieties': '["Heirloom","Bourbon"]', 'harvest': '2024/25',
        'process': 'natural', 'process_detail': '72 h anaerobic', 'percent': 40,
        'position': 1,
      });
      final o = Origin.fromRow(row);
      expect([o.countryCode, o.region, o.producer, o.washingStation, o.altitudeMin, o.altitudeMax,
          o.varieties, o.harvest, o.process, o.processDetail, o.percent],
          ['ET', 'Guji', 'Hambela', 'Kebado', 1900, 2200, ['Heirloom', 'Bourbon'], '2024/25',
           ProcessMethod.natural, '72 h anaerobic', 40]);
      expect(o.altitudeLabel, '1900–2200 masl');
    });

    test('a component can have no country, and broken varieties read as empty', () {
      final o = Origin.fromRow({'country_code': null, 'varieties': 'not json'});
      expect(o.countryCode, isNull);
      expect(o.varieties, isEmpty);
      expect(Origin(washingStation: 'X').hasDetails, isTrue);
      expect(Origin(processDetail: 'X').hasDetails, isTrue);
      expect(Origin(varieties: ['A']).hasDetails, isTrue);
      expect(Origin(countryCode: 'KE', region: 'Nyeri').hasDetails, isFalse);
    });

    test('a blend reads farm, altitude and variety from its components', () {
      final c = Coffee(origins: [
        Origin(countryCode: 'CO', producer: 'El Paraíso', altitudeMin: 1800,
            varieties: ['Caturra', 'Bourbon'], washingStation: 'Kebado', harvest: '2025'),
        Origin(countryCode: 'ET', producer: 'Hambela', altitudeMin: 2000, altitudeMax: 2200,
            varieties: ['bourbon', 'Heirloom'], harvest: '2024/25'),
        Origin(countryCode: 'ET', producer: 'Hambela'),
      ]);
      expect(c.producerLabel, 'El Paraíso · Hambela');
      expect(c.harvestLabel, '2025 · 2024/25');
      expect(c.washingStationLabel, 'Kebado');
      expect(c.varietiesLabel, 'Caturra, Bourbon, Heirloom');
      expect(c.altitudeLabel, '1800–2200 masl');
      expect(Coffee().varietiesLabel, isNull);
      expect(Coffee().washingStationLabel, isNull);
    });

    test('a blend lists the process of each component once', () {
      final c = Coffee(origins: [
        Origin(countryCode: 'BR', process: ProcessMethod.natural),
        Origin(countryCode: 'CO', process: ProcessMethod.washed),
        Origin(countryCode: 'CO', process: ProcessMethod.washed),
        Origin(countryCode: 'ET'),
      ]);
      expect(c.processes, [ProcessMethod.natural, ProcessMethod.washed]);
      expect(c.processLabel, 'Natural · Washed');
      expect(Coffee().processLabel, isNull);
    });

    test('copy keeps every origin field', () {
      final a = Coffee(origins: [
        Origin(countryCode: 'CO', region: 'Huila', producer: 'X', altitudeMin: 1700,
            altitudeMax: 1900, varieties: ['Caturra'], harvest: '2025',
            washingStation: 'Kebado', processDetail: 'Slow',
            process: ProcessMethod.washed, percent: 60),
      ]);
      final b = a.copy();
      expect(b.origins.single.toRow(1, 0), a.origins.single.toRow(1, 0));
      b.origins.single
        ..producer = 'Y'
        ..process = ProcessMethod.natural;
      expect(a.origins.single.producer, 'X');
      expect(a.origins.single.process, ProcessMethod.washed);
      b.origins.single.varieties.add('Bourbon');
      expect(a.origins.single.varieties, ['Caturra']);
    });
  });

  group('Purchase', () {
    test('row round trip', () {
      final p = Purchase(
        id: 2,
        coffeeId: 1,
        date: DateTime(2026, 3, 1),
        price: 14.5,
        currency: 'USD',
        weightG: 250,
        shop: 'Roastery',
        roastDate: DateTime(2026, 2, 25),
        openedDate: DateTime(2026, 3, 5),
        finishedDate: DateTime(2026, 3, 30),
        notes: 'Gift',
      );
      final back = Purchase.fromRow(p.toRow());
      expect(back.id, 2);
      expect(back.coffeeId, 1);
      expect(back.date, DateTime(2026, 3, 1));
      expect(back.price, 14.5);
      expect(back.currency, 'USD');
      expect(back.weightG, 250);
      expect(back.shop, 'Roastery');
      expect(back.roastDate, DateTime(2026, 2, 25));
      expect(back.openedDate, DateTime(2026, 3, 5));
      expect(back.finishedDate, DateTime(2026, 3, 30));
      expect(back.notes, 'Gift');
      expect(back.isFinished, isTrue);
    });

    test('currency defaults to EUR', () {
      expect(Purchase(coffeeId: 1).currency, 'EUR');
      expect(Purchase.fromRow({'coffee_id': 1, 'date': 0}).currency, 'EUR');
    });

    test('price per kg needs price and a positive weight', () {
      expect(Purchase(coffeeId: 1, price: 15, weightG: 250).pricePerKg, 60);
      expect(Purchase(coffeeId: 1, price: 15).pricePerKg, isNull);
      expect(Purchase(coffeeId: 1, weightG: 250).pricePerKg, isNull);
      expect(Purchase(coffeeId: 1, price: 15, weightG: 0).pricePerKg, isNull);
    });

    test('isFinished', () {
      expect(Purchase(coffeeId: 1).isFinished, isFalse);
      expect(Purchase(coffeeId: 1, finishedDate: DateTime(2026)).isFinished, isTrue);
    });
  });

  group('bags', () {
    Purchase bag(int id, DateTime date, {DateTime? opened, DateTime? finished}) =>
        Purchase(id: id, coffeeId: 1, date: date, openedDate: opened, finishedDate: finished);

    test('a CoffeeListItem without a bag has no state; only open and unopened are at home', () {
      final item = CoffeeListItem(Coffee(), null, 0);
      expect(item.state, BagState.none);
      expect(item.bagCount, 0);
      expect(BagState.values.where((s) => s.atHome), [BagState.open, BagState.unopened]);
    });

    test('isOpen: opened and not finished', () {
      expect(bag(1, DateTime(2026)).isOpen, isFalse);
      expect(bag(1, DateTime(2026), opened: DateTime(2026)).isOpen, isTrue);
      expect(bag(1, DateTime(2026), opened: DateTime(2026), finished: DateTime(2026)).isOpen,
          isFalse);
    });

    test('bagsAtHome leaves out finished bags and the ones bought before them', () {
      final old = bag(1, DateTime(2026, 1));
      final done = bag(2, DateTime(2026, 6), finished: DateTime(2026, 7));
      final fresh = bag(3, DateTime(2026, 8));
      expect(bagsAtHome([old, done, fresh]), [fresh]);
      expect(bagsAtHome([old]), [old]);
      expect(bagsAtHome([]), isEmpty);
    });

    test('currentBag: the open one, else the first bought sealed, else the last bought', () {
      final sealedOld = bag(1, DateTime(2026, 3));
      final sealedNew = bag(2, DateTime(2026, 4));
      final open = bag(3, DateTime(2026, 5), opened: DateTime(2026, 5, 2));
      expect(currentBag([]), isNull);
      expect(currentBag([sealedNew, open, sealedOld]), open);
      expect(currentBag([sealedNew, sealedOld]), sealedOld);

      final a = bag(1, DateTime(2026, 1), finished: DateTime(2026, 2));
      final b = bag(2, DateTime(2026, 3), finished: DateTime(2026, 4));
      expect(currentBag([a, b]), b);
    });

    test('bagStateOf', () {
      final done = bag(2, DateTime(2026, 6), finished: DateTime(2026, 7));
      final older = bag(1, DateTime(2026, 1));
      final open = bag(3, DateTime(2026, 8), opened: DateTime(2026, 8));
      final sealed = bag(4, DateTime(2026, 9));
      final all = [older, done, open, sealed];
      expect(bagStateOf(null, const []), BagState.none);
      expect(bagStateOf(done, all), BagState.finished);
      expect(bagStateOf(older, all), BagState.finished);
      expect(bagStateOf(open, all), BagState.open);
      expect(bagStateOf(sealed, all), BagState.unopened);
    });
  });

  group('enums', () {
    test('enumByName finds values and falls back', () {
      expect(enumByName(RoastLevel.values, 'dark', RoastLevel.medium), RoastLevel.dark);
      expect(enumByName(RoastLevel.values, 'Dark', RoastLevel.medium), RoastLevel.medium);
      expect(enumByName(RoastLevel.values, null, RoastLevel.light), RoastLevel.light);
    });

    test('sort options describe both directions', () {
      expect(SortOption.recent.describe(false), 'Date added · Newest first');
      expect(SortOption.recent.describe(true), 'Date added · Oldest first');
      expect(SortOption.name.directionLabel(true), 'Z → A');
      for (final s in SortOption.values) {
        expect(s.naturalOrder, isNot(s.reversedOrder), reason: s.name);
      }
    });

    test('every enum has a non-empty unique label', () {
      for (final labels in <List<String>>[
        [for (final v in CoffeeForm.values) v.label],
        [for (final v in RoastLevel.values) v.label],
        [for (final v in ProcessMethod.values) v.label],
        [for (final v in Species.values) v.label],
        [for (final v in Composition.values) v.label],
        [for (final v in BrewTarget.values) v.label],
        [for (final v in LegacyDrink.values) v.label],
        [for (final v in SortOption.values) v.label],
      ]) {
        expect(labels.every((l) => l.isNotEmpty), isTrue);
        expect(labels.toSet().length, labels.length, reason: '$labels');
      }
    });
  });
}
