import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';

Coffee _full() => Coffee(
      id: 9,
      name: ' Kieni AA ',
      roaster: ' Nomad ',
      barcode: ' 123 ',
      form: CoffeeForm.ground,
      photoPath: '/p.jpg',
      isFavorite: true,
      isSpecialty: true,
      scaScore: 88.5,
      roastLevel: RoastLevel.mediumLight,
      process: ProcessMethod.carbonicMaceration,
      altitudeMin: 1700,
      altitudeMax: 1900,
      varieties: 'SL28, SL34',
      species: Species.arabica,
      arabicaPercent: 100,
      composition: Composition.blend,
      isDecaf: true,
      producer: 'Coop',
      harvest: '2026',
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
      origins: [Origin(countryCode: 'KE', region: 'Nyeri')],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 2, 1),
    );

void main() {
  group('Coffee', () {
    test('row round trip keeps every field (and trims text)', () {
      final c = _full();
      final back = Coffee.fromRow(c.toRow(), origins: c.origins);
      expect(back.id, 9);
      expect(back.name, 'Kieni AA');
      expect(back.roaster, 'Nomad');
      expect(back.barcode, '123');
      expect(back.form, CoffeeForm.ground);
      expect(back.photoPath, '/p.jpg');
      expect(back.isFavorite, isTrue);
      expect(back.isSpecialty, isTrue);
      expect(back.scaScore, 88.5);
      expect(back.roastLevel, RoastLevel.mediumLight);
      expect(back.process, ProcessMethod.carbonicMaceration);
      expect([back.altitudeMin, back.altitudeMax], [1700, 1900]);
      expect(back.varieties, 'SL28, SL34');
      expect(back.species, Species.arabica);
      expect(back.arabicaPercent, 100);
      expect(back.composition, Composition.blend);
      expect(back.isDecaf, isTrue);
      expect(back.producer, 'Coop');
      expect(back.harvest, '2026');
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
      expect(c.process, isNull);
      expect(c.species, isNull);
      expect(c.bestFor, isEmpty);
      expect(c.roasterNotes, isEmpty);
      expect(c.wouldBuyAgain, isNull);
      expect(c.isFavorite, isFalse);
      expect(c.origins, isEmpty);
    });

    test('unknown enum names fall back instead of crashing', () {
      final c = Coffee.fromRow({
        'form': 'capsule',
        'roast_level': 'blonde',
        'process': 'mystery',
        'species': 'liberica',
        'composition': 'triple',
        'best_for': 'filter,,siphon',
      });
      expect(c.form, CoffeeForm.wholeBean);
      expect(c.roastLevel, RoastLevel.medium);
      expect(c.process, ProcessMethod.other);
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
      expect(Coffee().altitudeLabel, isNull);
      expect(Coffee(altitudeMin: 1200).altitudeLabel, '1200 masl');
      expect(Coffee(altitudeMax: 1900).altitudeLabel, '1900 masl');
      expect(Coffee(altitudeMin: 1500, altitudeMax: 1500).altitudeLabel, '1500 masl');
      expect(Coffee(altitudeMin: 1700, altitudeMax: 1900).altitudeLabel, '1700–1900 masl');
    });
  });

  group('Origin', () {
    test('row round trip', () {
      final row = Origin(
        countryCode: 'ET',
        region: 'Guji',
        producer: 'Hambela',
        altitudeMin: 1900,
        altitudeMax: 2200,
        varieties: 'Heirloom',
        harvest: '2024/25',
        process: ProcessMethod.natural,
        percent: 40,
      ).toRow(5, 1);
      expect(row, {
        'coffee_id': 5, 'country_code': 'ET', 'region': 'Guji', 'producer': 'Hambela',
        'altitude_min': 1900, 'altitude_max': 2200, 'varieties': 'Heirloom', 'harvest': '2024/25',
        'process': 'natural', 'percent': 40,
        'position': 1,
      });
      final o = Origin.fromRow(row);
      expect([o.countryCode, o.region, o.producer, o.altitudeMin, o.altitudeMax, o.varieties,
          o.harvest, o.process, o.percent],
          ['ET', 'Guji', 'Hambela', 1900, 2200, 'Heirloom', '2024/25', ProcessMethod.natural, 40]);
      expect(o.altitudeLabel, '1900–2200 masl');
    });

    test('a blend reads farm, altitude and variety from its components', () {
      final c = Coffee(origins: [
        Origin(countryCode: 'CO', producer: 'El Paraíso', altitudeMin: 1800, varieties: 'Caturra',
            harvest: '2025'),
        Origin(countryCode: 'ET', producer: 'Hambela', altitudeMin: 2000, altitudeMax: 2200,
            harvest: '2024/25'),
        Origin(countryCode: 'ET', producer: 'Hambela'),
      ]);
      expect(c.producerLabel, 'El Paraíso · Hambela');
      expect(c.harvestLabel, '2025 · 2024/25');
      expect(c.varietiesLabel, 'Caturra');
      expect(c.altitudeLabel, '1800–2200 masl');
    });

    test('without details on origins the coffee-level values are used', () {
      final c = Coffee(
          producer: 'Coop', varieties: 'SL28', altitudeMin: 1700,
          origins: [Origin(countryCode: 'KE')]);
      expect([c.producerLabel, c.varietiesLabel, c.altitudeLabel], ['Coop', 'SL28', '1700 masl']);
    });

    test('moveDetailsToOrigins puts coffee-level values on the first origin', () {
      final c = Coffee(
          producer: 'Coop', altitudeMin: 1700, altitudeMax: 1900, varieties: 'SL28',
          harvest: '2025',
          origins: [Origin(countryCode: 'KE'), Origin(countryCode: 'ET')]);
      c.moveDetailsToOrigins();
      expect([c.producer, c.altitudeMin, c.altitudeMax, c.varieties, c.harvest],
          [null, null, null, null, null]);
      final first = c.origins.first;
      expect([first.producer, first.altitudeMin, first.altitudeMax, first.varieties, first.harvest],
          ['Coop', 1700, 1900, 'SL28', '2025']);
      expect(c.origins.last.hasDetails, isFalse);

      // An origin's own values win; only the missing ones are filled.
      final mixed = Coffee(producer: 'Coop', harvest: '2025',
          origins: [Origin(countryCode: 'KE', producer: 'Own')])..moveDetailsToOrigins();
      expect([mixed.origins.single.producer, mixed.origins.single.harvest], ['Own', '2025']);

      final alone = Coffee(producer: 'Coop')..moveDetailsToOrigins();
      expect(alone.producer, 'Coop'); // no origin to move it to
    });

    test('a blend lists the process of each component once', () {
      final c = Coffee(process: ProcessMethod.honey, origins: [
        Origin(countryCode: 'BR', process: ProcessMethod.natural),
        Origin(countryCode: 'CO', process: ProcessMethod.washed),
        Origin(countryCode: 'CO', process: ProcessMethod.washed),
        Origin(countryCode: 'ET'),
      ]);
      expect(c.processes, [ProcessMethod.natural, ProcessMethod.washed]);
      expect(c.processLabel, 'Natural · Washed');
      // Without processes on its origins, the coffee's own is used.
      expect(Coffee(process: ProcessMethod.honey).processLabel, 'Honey');
      expect(Coffee().processLabel, isNull);
    });

    test('moveDetailsToOrigins gives the process to every origin without one', () {
      final c = Coffee(process: ProcessMethod.washed, origins: [
        Origin(countryCode: 'CO'),
        Origin(countryCode: 'BR', process: ProcessMethod.natural),
      ])..moveDetailsToOrigins();
      expect(c.process, isNull);
      expect(c.origins.map((o) => o.process), [ProcessMethod.washed, ProcessMethod.natural]);
    });

    test('copy keeps every origin field', () {
      final a = Coffee(origins: [
        Origin(countryCode: 'CO', region: 'Huila', producer: 'X', altitudeMin: 1700,
            altitudeMax: 1900, varieties: 'Caturra', harvest: '2025',
            process: ProcessMethod.washed, percent: 60),
      ]);
      final b = a.copy();
      expect(b.origins.single.toRow(1, 0), a.origins.single.toRow(1, 0));
      b.origins.single
        ..producer = 'Y'
        ..process = ProcessMethod.natural;
      expect(a.origins.single.producer, 'X');
      expect(a.origins.single.process, ProcessMethod.washed);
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
      for (final values in <List<dynamic>>[
        CoffeeForm.values,
        RoastLevel.values,
        ProcessMethod.values,
        Species.values,
        Composition.values,
        BrewTarget.values,
        LegacyDrink.values,
        SortOption.values,
      ]) {
        final labels = values.map((v) => v.label as String).toList();
        expect(labels.every((l) => l.isNotEmpty), isTrue);
        expect(labels.toSet().length, labels.length, reason: '$labels');
      }
    });
  });
}
