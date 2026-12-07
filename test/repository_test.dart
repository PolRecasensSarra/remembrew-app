import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:remembrew/data/backup_service.dart';
import 'package:remembrew/data/coffee_catalog.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/photo_storage.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/equipment.dart';
import 'package:remembrew/domain/flavor_wheel.dart';
import 'package:remembrew/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> _seed(CoffeeRepository repo) async {
  await repo.saveCoffee(Coffee(
    name: 'Kieni AA',
    roaster: 'Nomad',
    isSpecialty: true,
    scaScore: 88.5,
    roastLevel: RoastLevel.light,
    process: ProcessMethod.washed,
    acidity: 5,
    body: 2,
    altitudeMin: 1700,
    altitudeMax: 1900,
    bestFor: {BrewTarget.filter},
    roasterNotes: ['Blackcurrant', 'Grapefruit'],
    origins: [Origin(countryCode: 'KE', region: 'Nyeri')],
    rating: 4.5,
  ));
  await repo.saveCoffee(Coffee(
    name: 'Santos Espresso',
    roaster: 'Supermarket',
    form: CoffeeForm.ground,
    roastLevel: RoastLevel.dark,
    process: ProcessMethod.natural,
    acidity: 1,
    body: 5,
    bestFor: {BrewTarget.espresso},
    flavorTags: ['Dark chocolate', 'Toasted'],
    origins: [Origin(countryCode: 'BR')],
    rating: 3,
  ));
  await repo.saveCoffee(Coffee(
    name: 'House Blend',
    roaster: 'Nomad',
    isSpecialty: true,
    scaScore: 84,
    roastLevel: RoastLevel.medium,
    composition: Composition.blend,
    acidity: 3,
    bestFor: {BrewTarget.omni},
    aromaTags: ['Caramel'],
    origins: [Origin(countryCode: 'CO'), Origin(countryCode: 'ET', region: 'Guji')],
    isDecaf: true,
  ));
}

List<String> _names(List<CoffeeListItem> items) =>
    items.map((e) => e.coffee.name).toList()..sort();

void main() {
  late CoffeeRepository repo;

  setUp(() async {
    repo = await openTestRepo();
    await _seed(repo);
  });

  test('search by name, roaster, country name and region', () async {
    expect(_names(await repo.search(const CoffeeFilter(query: 'kieni'))), ['Kieni AA']);
    expect(_names(await repo.search(const CoffeeFilter(query: 'nomad'))),
        ['House Blend', 'Kieni AA']);
    expect(_names(await repo.search(const CoffeeFilter(query: 'Brazil'))), ['Santos Espresso']);
    expect(_names(await repo.search(const CoffeeFilter(query: 'guji'))), ['House Blend']);
    expect(_names(await repo.search(const CoffeeFilter(query: 'grapefruit'))), ['Kieni AA']);
  });

  test('combined filters: country + roast + acidity', () async {
    final r = await repo.search(const CoffeeFilter(
      countries: {'KE', 'CO'},
      roastLevels: {RoastLevel.light, RoastLevel.medium},
      acidity: NumRange<int>(4),
    ));
    expect(_names(r), ['Kieni AA']);
  });

  test('specialty, form, decaf, composition filters', () async {
    expect(_names(await repo.search(const CoffeeFilter(specialty: false))), ['Santos Espresso']);
    expect(_names(await repo.search(const CoffeeFilter(forms: {CoffeeForm.ground}))),
        ['Santos Espresso']);
    expect(_names(await repo.search(const CoffeeFilter(decaf: true))), ['House Blend']);
    expect(_names(await repo.search(const CoffeeFilter(composition: Composition.blend))),
        ['House Blend']);
  });

  test('best-for includes omni coffees', () async {
    expect(_names(await repo.search(const CoffeeFilter(bestFor: {BrewTarget.espresso}))),
        ['House Blend', 'Santos Espresso']);
  });

  test('scores, altitude and flavour family', () async {
    expect(_names(await repo.search(const CoffeeFilter(minSca: 85))), ['Kieni AA']);
    expect(_names(await repo.search(const CoffeeFilter(minAltitude: 1800))), ['Kieni AA']);
    expect(_names(await repo.search(const CoffeeFilter(minRating: 3))),
        ['Kieni AA', 'Santos Espresso']);
    expect(
        _names(await repo.search(
            const CoffeeFilter(flavorCategories: {FlavorCategory.nuttyCocoa}))),
        ['Santos Espresso']);
    expect(
        _names(await repo.search(const CoffeeFilter(flavorCategories: {FlavorCategory.sweet}))),
        ['House Blend']);
  });

  test('sorting by SCA puts unscored coffees last', () async {
    final r = await repo.search(const CoffeeFilter(sort: SortOption.scaScore));
    expect(r.map((e) => e.coffee.name).toList(), ['Kieni AA', 'House Blend', 'Santos Espresso']);
  });

  test('sort direction can be reversed, unscored coffees stay last', () async {
    final az = await repo.search(const CoffeeFilter(sort: SortOption.name));
    final za = await repo.search(
        const CoffeeFilter(sort: SortOption.name, sortReversed: true));
    expect(az.map((e) => e.coffee.name).toList(),
        ['House Blend', 'Kieni AA', 'Santos Espresso']);
    expect(za.map((e) => e.coffee.name).toList(),
        ['Santos Espresso', 'Kieni AA', 'House Blend']);
    final lowestSca = await repo.search(
        const CoffeeFilter(sort: SortOption.scaScore, sortReversed: true));
    expect(lowestSca.map((e) => e.coffee.name).toList(),
        ['House Blend', 'Kieni AA', 'Santos Espresso']);
  });

  test('recipes per equipment: several per drink, favourite shows in list', () async {
    final id = (await repo.search(const CoffeeFilter(query: 'kieni'))).first.coffee.id!;
    final v60 = await repo.saveEquipment(Equipment.fromTemplate(EquipmentType.pourOver, name: 'V60'));
    final magnifica = await repo.saveEquipment(magnificaStartPreset());
    await repo.saveRecipe(Recipe(coffeeId: id, equipmentId: magnifica, drink: 'Espresso',
        values: {'grind': 4, 'temperature': 3}));
    await repo.saveRecipe(Recipe(coffeeId: id, equipmentId: magnifica, drink: 'Espresso',
        name: 'Short', values: {'grind': 3}));
    await repo.saveRecipe(Recipe(coffeeId: id, equipmentId: v60, drink: 'Filter',
        values: {'dose': 15.5, 'water': 250}, isFavorite: true));

    final d = (await repo.getDetail(id))!;
    expect(d.recipes.length, 3);
    expect(d.recipes.first.isFavorite, isTrue);
    expect(d.recipes.first.values['dose'], 15.5);
    expect(d.equipment[v60]!.param('dose')!.format(15.5), '15.5 g');

    final item = (await repo.search(const CoffeeFilter(query: 'kieni'))).first;
    expect(item.favoriteRecipe, 'V60 · Filter');
    // Its equipment, for the glyph on the card.
    expect(item.favoriteRecipeType, EquipmentType.pourOver);

    // "Brewed with" filter.
    expect(_names(await repo.search(CoffeeFilter(equipmentIds: {v60}))), ['Kieni AA']);

    // Deleting equipment removes its recipes only.
    expect(await repo.recipeCountFor(magnifica), 2);
    await repo.deleteEquipment(magnifica);
    expect((await repo.getDetail(id))!.recipes.single.drink, 'Filter');
  });

  test('equipment params survive a save/load round trip', () async {
    final e = Equipment.fromTemplate(EquipmentType.espressoMachine, name: 'Gaggia')
      ..grinder = 'Niche Zero'
      ..params.add(EquipmentParam(
          key: newParamKey(), label: 'Milk', kind: ParamKind.choice, options: ['Whole', 'Oat']));
    final id = await repo.saveEquipment(e);
    final loaded = (await repo.getEquipment(id))!;
    expect(loaded.grinder, 'Niche Zero');
    expect(loaded.params.map((p) => p.label), contains('Milk'));
    expect(loaded.params.last.options, ['Whole', 'Oat']);
    expect(loaded.drinks, ['Espresso', 'Ristretto', 'Lungo']);
  });

  test('deleting a coffee cascades to purchases and origins', () async {
    final id = (await repo.search(const CoffeeFilter(query: 'kieni'))).first.coffee.id!;
    await repo.savePurchase(Purchase(coffeeId: id, price: 14.5, weightG: 250));
    await repo.deleteCoffee(id);
    expect(await repo.getDetail(id), isNull);
    expect((await repo.stats()).purchaseCount, 0);
    expect(await repo.usedCountryCodes(), isNot(contains('KE')));
  });

  test('stats aggregate purchases and origins', () async {
    final id = (await repo.search(const CoffeeFilter(query: 'kieni'))).first.coffee.id!;
    await repo.savePurchase(Purchase(coffeeId: id, price: 14.5, weightG: 250));
    await repo.savePurchase(Purchase(coffeeId: id, price: 15.5, weightG: 250));
    final s = await repo.stats();
    expect(s.coffeeCount, 3);
    expect(s.specialtyCount, 2);
    expect(s.totalSpent, 30);
    expect(s.totalKg, 0.5);
    expect(s.byCountry.keys, containsAll(['KE', 'BR', 'CO', 'ET']));
    expect(s.topRated.first.name, 'Kieni AA');
  });

  test('a bag goes unopened → open → finished; a new bag brings the coffee back home', () async {
    final id = (await repo.search(const CoffeeFilter(query: 'kieni'))).first.coffee.id!;
    final bag = Purchase(coffeeId: id, date: DateTime(2026, 10, 1), roastDate: DateTime(2026, 9, 28));
    bag.id = await repo.savePurchase(bag);
    const home = CoffeeFilter(shelf: ShelfView.atHome);
    var item = (await repo.search(home)).single;
    expect([item.coffee.name, item.state, item.bagCount], ['Kieni AA', BagState.unopened, 1]);
    expect(item.roastDate, DateTime(2026, 9, 28));
    // Coffees with no bag logged are not at home, only in the library.
    expect(_names(await repo.search(home)), isNot(contains('House Blend')));
    expect((await repo.search(const CoffeeFilter(query: 'house'))).single.state, BagState.none);

    await repo.savePurchase(bag..openedDate = DateTime(2026, 10, 5));
    item = (await repo.search(home)).single;
    expect([item.state, item.openedDate], [BagState.open, DateTime(2026, 10, 5)]);

    await repo.savePurchase(bag..finishedDate = DateTime(2026, 10, 20));
    expect(await repo.search(home), isEmpty);
    item = (await repo.search(const CoffeeFilter(query: 'kieni'))).single;
    expect([item.state, item.finishedDate], [BagState.finished, DateTime(2026, 10, 20)]);

    await repo.savePurchase(Purchase(coffeeId: id, date: DateTime(2026, 11, 1)));
    expect(_names(await repo.search(home)), ['Kieni AA']);
    expect((await repo.search(const CoffeeFilter(query: 'kieni'))).single.state, BagState.unopened);
  });

  test('At home: one item per coffee and state, with the bags in it', () async {
    final id = (await repo.search(const CoffeeFilter(query: 'kieni'))).first.coffee.id!;
    await repo.savePurchase(Purchase(
        coffeeId: id, date: DateTime(2026, 9, 1), roastDate: DateTime(2026, 8, 30),
        openedDate: DateTime(2026, 9, 2)));
    await repo.savePurchase(
        Purchase(coffeeId: id, date: DateTime(2026, 9, 10), roastDate: DateTime(2026, 9, 8)));
    await repo.savePurchase(
        Purchase(coffeeId: id, date: DateTime(2026, 9, 20), roastDate: DateTime(2026, 9, 18)));

    final home = await repo.search(const CoffeeFilter(shelf: ShelfView.atHome));
    final open = home.singleWhere((i) => i.state == BagState.open);
    final sealed = home.singleWhere((i) => i.state == BagState.unopened);
    expect([open.bagCount, open.roastDate], [1, DateTime(2026, 8, 30)]);
    // The pantry shows the next bag to open: the first bought.
    expect([sealed.bagCount, sealed.roastDate], [2, DateTime(2026, 9, 8)]);

    // The library shows the coffee once, by its open bag; filters still apply.
    final lib = (await repo.search(const CoffeeFilter(query: 'kieni'))).single;
    expect([lib.state, lib.roastDate], [BagState.open, DateTime(2026, 8, 30)]);
    expect(await repo.search(const CoffeeFilter(shelf: ShelfView.atHome, decaf: true)), isEmpty);
  });

  test('spent only adds purchases in the selected currency', () async {
    final id = (await repo.search(const CoffeeFilter(query: 'kieni'))).first.coffee.id!;
    await repo.savePurchase(Purchase(coffeeId: id, price: 10, currency: 'EUR'));
    await repo.savePurchase(Purchase(coffeeId: id, price: 12, currency: 'USD'));
    expect((await repo.stats(currency: 'EUR')).totalSpent, 10);
    expect((await repo.stats(currency: 'USD')).totalSpent, 12);
    expect((await repo.stats(currency: 'GBP')).totalSpent, 0);
    expect((await repo.stats(currency: 'EUR')).purchaseCount, 2);
  });

  test('removing or retyping a setting clears its values on save', () async {
    final id = (await repo.search(const CoffeeFilter(query: 'kieni'))).first.coffee.id!;
    final eqId = await repo.saveEquipment(magnificaStartPreset());
    await repo.saveRecipe(Recipe(coffeeId: id, equipmentId: eqId, drink: 'Espresso',
        values: {'grind': 4, 'volume': 40, 'temperature': 3}));
    expect(await repo.recipesUsingParam(eqId, 'volume'), 1);
    expect(await repo.recipesUsingParam(eqId, 'dose'), 0);

    final e = (await repo.getEquipment(eqId))!;
    e.params.removeWhere((p) => p.key == 'volume');
    await repo.saveEquipment(e);
    final values = (await repo.getDetail(id))!.recipes.single.values;
    expect(values, {'grind': 4, 'temperature': 3});
  });

  test('merge import only stores photos of coffees it inserts', () async {
    final asked = <Object?>[];
    final n = await repo.restoreTables({
      'coffees': [
        // duplicate of an existing coffee: skipped, no photo written
        {'id': 1, 'name': 'Kieni AA', 'roaster': 'Nomad', 'form': 'wholeBean',
         'composition': 'singleOrigin', 'created_at': 0, 'updated_at': 0,
         'photo_base64': 'AAAA'},
        {'id': 2, 'name': 'New One', 'roaster': 'Z', 'form': 'wholeBean',
         'composition': 'singleOrigin', 'created_at': 0, 'updated_at': 0,
         'photo_base64': 'BBBB'},
      ],
    }, replace: false, photoFor: (row) async {
      asked.add(row['name']);
      return '/fake/${row['name']}.jpg';
    });
    expect(n, 1);
    expect(asked, ['New One']);
    final c = (await repo.search(const CoffeeFilter(query: 'new one'))).single.coffee;
    expect(c.photoPath, '/fake/New One.jpg');
  });

  test('backup round trip: merge skips duplicates, replace restores', () async {
    final id = (await repo.search(const CoffeeFilter(query: 'kieni'))).first.coffee.id!;
    final eq = await repo.saveEquipment(magnificaStartPreset());
    await repo.saveRecipe(Recipe(coffeeId: id, equipmentId: eq, drink: 'Long', values: {'grind': 7}));
    final backup = BackupService(repo);
    final json = await backup.buildBackup(includePhotos: false);
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(json)));

    expect(await backup.restore(bytes, replace: false), 0);

    final other = await openTestRepo(separate: true);
    final imported = await BackupService(other).restore(bytes, replace: true);
    expect(imported, 3);
    final restored = (await other.search(const CoffeeFilter(query: 'kieni'))).first.coffee;
    expect(restored.origins.single.region, 'Nyeri');
    expect(restored.roasterNotes, ['Blackcurrant', 'Grapefruit']);
    final detail = (await other.getDetail(restored.id!))!;
    expect(detail.recipes.single.drink, 'Long');
    expect(detail.recipes.single.values['grind'], 7);
    expect(detail.equipment[detail.recipes.single.equipmentId]!.name, 'Magnifica Start');
  });

  test('farm, variety and altitude of any blend component are searchable', () async {
    await repo.saveCoffee(Coffee(name: 'Two farms', composition: Composition.blend, origins: [
      Origin(countryCode: 'CO', region: 'Huila', producer: 'El Paraíso', altitudeMin: 1500),
      Origin(countryCode: 'CO', region: 'Nariño', producer: 'La Esperanza',
          varieties: 'Pink Bourbon', altitudeMin: 2100, altitudeMax: 2300),
    ]));
    expect(_names(await repo.search(const CoffeeFilter(query: 'esperanza'))), ['Two farms']);
    expect(_names(await repo.search(const CoffeeFilter(query: 'pink bourbon'))), ['Two farms']);
    expect(_names(await repo.search(const CoffeeFilter(minAltitude: 2200))), ['Two farms']);
    final saved = (await repo.search(const CoffeeFilter(query: 'two farms'))).single.coffee;
    expect(saved.origins.map((o) => o.producer), ['El Paraíso', 'La Esperanza']);
    expect(saved.altitudeLabel, '1500–2300 masl');
  });

  test('restoring a pre-v6 backup moves farm details onto the origin', () async {
    final json = await BackupService(repo).buildBackup(includePhotos: false);
    for (final c in json['coffees'] as List) {
      final row = c as Map<String, Object?>;
      if (row['name'] == 'Kieni AA') row['producer'] = 'Old coop';
    }
    // Origins as they were before v6.
    json['coffee_origins'] = [
      for (final o in json['coffee_origins'] as List)
        {
          for (final e in (o as Map<String, Object?>).entries)
            if (const ['id', 'coffee_id', 'country_code', 'region', 'position'].contains(e.key))
              e.key: e.value,
        },
    ];
    final other = await openTestRepo(separate: true);
    await BackupService(other)
        .restore(Uint8List.fromList(utf8.encode(jsonEncode(json))), replace: true);
    final kieni = (await other.search(const CoffeeFilter(query: 'kieni'))).first.coffee;
    expect(kieni.producer, isNull);
    expect(kieni.origins.single.producer, 'Old coop');
    expect(kieni.producerLabel, 'Old coop');
    // The coffee's process (washed) goes to its origin too.
    expect(kieni.process, isNull);
    expect(kieni.origins.single.process, ProcessMethod.washed);
  });

  test('a blend is found and counted by the process of any component', () async {
    await repo.saveCoffee(Coffee(name: 'Duo', composition: Composition.blend, origins: [
      Origin(countryCode: 'BR', process: ProcessMethod.honey),
      Origin(countryCode: 'CO', process: ProcessMethod.anaerobic),
    ]));
    expect(_names(await repo.search(const CoffeeFilter(processes: {ProcessMethod.anaerobic}))),
        ['Duo']);
    // Coffees without origin-level processes still match by their own.
    expect(_names(await repo.search(const CoffeeFilter(processes: {ProcessMethod.washed}))),
        contains('Kieni AA'));
    final stats = await repo.stats();
    expect(stats.byProcess[ProcessMethod.honey], 1);
    expect(stats.byProcess[ProcessMethod.anaerobic], 1);
  });

  test('a blend counts once per process, however many components share it', () async {
    final before = (await repo.stats()).byProcess[ProcessMethod.honey] ?? 0;
    await repo.saveCoffee(Coffee(name: 'Honey trio', composition: Composition.blend, origins: [
      Origin(countryCode: 'CR', process: ProcessMethod.honey),
      Origin(countryCode: 'CR', process: ProcessMethod.honey),
      Origin(countryCode: 'SV', process: ProcessMethod.honey),
    ]));
    expect((await repo.stats()).byProcess[ProcessMethod.honey], before + 1);
    expect(_names(await repo.search(const CoffeeFilter(processes: {ProcessMethod.honey}))),
        ['Honey trio']);
  });

  test('backup rejects foreign files', () async {
    final backup = BackupService(repo);
    expect(() => backup.restore(Uint8List.fromList(utf8.encode('{"a":1}')), replace: true),
        throwsFormatException);
  });

  test('a backup from a newer app is refused and changes nothing', () async {
    final before = (await repo.search(const CoffeeFilter())).length;
    final newer = {
      'format': BackupService.format,
      'version': BackupService.version + 1,
      'coffees': [
        {'id': 1, 'name': 'From the future', 'form': 'wholeBean', 'composition': 'singleOrigin',
          'created_at': 0, 'updated_at': 0, 'brand_new_column': 'x'},
      ],
    };
    expect(
        () => BackupService(repo)
            .restore(Uint8List.fromList(utf8.encode(jsonEncode(newer))), replace: true),
        throwsA(isA<FormatException>().having(
            (e) => e.message, 'message', contains('newer version of Remembrew'))));
    expect((await repo.search(const CoffeeFilter())).length, before);
  });

  test('a failed import leaves no photo files behind', () async {
    final docs = Directory.systemTemp.createTempSync('remembrew_import_');
    final original = PhotoStorage.documentsDirectory;
    PhotoStorage.documentsDirectory = () async => docs;
    addTearDown(() {
      PhotoStorage.documentsDirectory = original;
      docs.deleteSync(recursive: true);
    });
    final broken = {
      'format': BackupService.format,
      'version': BackupService.version,
      'coffees': [
        {'id': 1, 'name': 'With photo', 'form': 'wholeBean', 'composition': 'singleOrigin',
          'created_at': 0, 'updated_at': 0, 'photo_base64': base64Encode([1, 2, 3]),
          'photo_ext': '.jpg', 'no_such_column': 1},
      ],
    };
    await expectLater(
        BackupService(repo)
            .restore(Uint8List.fromList(utf8.encode(jsonEncode(broken))), replace: false),
        throwsA(anything));
    final photos = Directory(p.join(docs.path, 'photos'));
    expect(photos.existsSync() ? photos.listSync() : const [], isEmpty);
  });

  test('version 1 backups (Magnifica settings) import as recipes', () async {
    final legacy = {
      'format': 'coffee-beans-log-backup',
      'version': 1,
      'coffees': [
        {
          'id': 7, 'name': 'Old Bag', 'roaster': 'X', 'form': 'wholeBean',
          'composition': 'singleOrigin', 'is_favorite': 0, 'is_specialty': 0,
          'is_decaf': 0, 'created_at': 0, 'updated_at': 0,
        },
      ],
      'brew_settings': [
        {'coffee_id': 7, 'drink_type': 'coffeeWithMilk', 'temperature': 2,
         'coffee_amount': 3, 'grind_level': 5, 'volume_ml': 120, 'notes': 'Double'},
      ],
    };
    final n = await BackupService(repo)
        .restore(Uint8List.fromList(utf8.encode(jsonEncode(legacy))), replace: false);
    expect(n, 1);
    final c = (await repo.search(const CoffeeFilter(query: 'old bag'))).single.coffee;
    final r = (await repo.getDetail(c.id!))!.recipes.single;
    expect(r.drink, 'Coffee with milk');
    expect(r.values, {'temperature': 2, 'strength': 3, 'grind': 5, 'volume': 120});
    expect(r.notes, 'Double');
  });

  Future<int> idOf(String name) async =>
      (await repo.search(CoffeeFilter(query: name))).first.coffee.id!;

  group('search, more criteria', () {
    test('no filter lists every coffee with empty list details', () async {
      final r = await repo.search(const CoffeeFilter());
      expect(r, hasLength(3));
      for (final item in r) {
        expect(item.purchaseCount, 0);
        expect(item.lastPurchase, isNull);
        expect(item.favoriteRecipe, isNull);
        expect(item.favoriteRecipeType, isNull);
        expect(item.state, BagState.none);
      }
      expect(r.firstWhere((i) => i.coffee.name == 'House Blend').coffee.origins.length, 2);
    });

    test('a barcode finds its coffee, exactly and trimmed', () async {
      await repo.saveCoffee(Coffee(name: 'Scanned', barcode: '8410091000000'));
      expect(_names(await repo.search(const CoffeeFilter(query: ' 8410091000000 '))),
          ['Scanned']);
      expect((await repo.findByBarcode(' 8410091000000 ')).single.name, 'Scanned');
      expect(await repo.findByBarcode('0000'), isEmpty);
    });

    test('a partial country name finds its coffees', () async {
      expect(_names(await repo.search(const CoffeeFilter(query: 'ethiop'))), ['House Blend']);
    });

    test('body range, process and roaster', () async {
      expect(_names(await repo.search(const CoffeeFilter(body: NumRange<int>(4)))),
          ['Santos Espresso']);
      expect(_names(await repo.search(const CoffeeFilter(body: NumRange<int>(null, 2)))),
          ['Kieni AA']);
      expect(_names(await repo.search(const CoffeeFilter(acidity: NumRange<int>(2, 4)))),
          ['House Blend']);
      expect(
          _names(await repo.search(const CoffeeFilter(processes: {ProcessMethod.natural}))),
          ['Santos Espresso']);
      expect(_names(await repo.search(const CoffeeFilter(roasters: {'Nomad'}))),
          ['House Blend', 'Kieni AA']);
    });

    test('favourites and would-buy-again', () async {
      await repo.setFavorite(await idOf('santos'), true);
      expect(_names(await repo.search(const CoffeeFilter(favoritesOnly: true))),
          ['Santos Espresso']);
      await repo.setFavorite(await idOf('santos'), false);
      expect(await repo.search(const CoffeeFilter(favoritesOnly: true)), isEmpty);

      final house = (await repo.getCoffee(await idOf('house')))!..wouldBuyAgain = true;
      await repo.saveCoffee(house);
      expect(_names(await repo.search(const CoffeeFilter(wouldBuyAgainOnly: true))),
          ['House Blend']);
    });

    test('min altitude uses the lowest altitude when there is no range', () async {
      await repo.saveCoffee(Coffee(name: 'High', altitudeMin: 2000));
      expect(_names(await repo.search(const CoffeeFilter(minAltitude: 1950))), ['High']);
    });

    test('flavour families match whole tags, ignoring case', () async {
      await repo.saveCoffee(Coffee(name: 'Shake', flavorTags: ['Chocolate milkshake']));
      await repo.saveCoffee(Coffee(name: 'Loud', flavorTags: ['HONEY']));
      expect(
          _names(await repo.search(
              const CoffeeFilter(flavorCategories: {FlavorCategory.nuttyCocoa}))),
          ['Santos Espresso']);
      expect(
          _names(await repo.search(const CoffeeFilter(flavorCategories: {FlavorCategory.sweet}))),
          ['House Blend', 'Loud']);
      // Roaster notes count too.
      expect(
          _names(await repo.search(const CoffeeFilter(flavorCategories: {FlavorCategory.fruity}))),
          ['Kieni AA']);
    });

    test('sorting by rating keeps unrated coffees last in both directions', () async {
      final best = await repo.search(const CoffeeFilter(sort: SortOption.rating));
      expect(best.map((e) => e.coffee.name), ['Kieni AA', 'Santos Espresso', 'House Blend']);
      final worst =
          await repo.search(const CoffeeFilter(sort: SortOption.rating, sortReversed: true));
      expect(worst.map((e) => e.coffee.name), ['Santos Espresso', 'Kieni AA', 'House Blend']);
    });

    test('sorting by last purchase keeps never-bought coffees last', () async {
      await repo.savePurchase(Purchase(coffeeId: await idOf('santos'), date: DateTime(2026, 5)));
      await repo.savePurchase(Purchase(coffeeId: await idOf('kieni'), date: DateTime(2026, 6)));
      final recent = await repo.search(const CoffeeFilter(sort: SortOption.lastPurchase));
      expect(recent.map((e) => e.coffee.name), ['Kieni AA', 'Santos Espresso', 'House Blend']);
      expect(recent.first.lastPurchase, DateTime(2026, 6));
      final oldest = await repo
          .search(const CoffeeFilter(sort: SortOption.lastPurchase, sortReversed: true));
      expect(oldest.map((e) => e.coffee.name), ['Santos Espresso', 'Kieni AA', 'House Blend']);
    });

    test('sorting by date added', () async {
      final other = await openTestRepo(separate: true);
      await other.saveCoffee(Coffee(name: 'Old', createdAt: DateTime(2025)));
      await other.saveCoffee(Coffee(name: 'New', createdAt: DateTime(2026)));
      expect((await other.search(const CoffeeFilter())).map((e) => e.coffee.name),
          ['New', 'Old']);
      expect(
          (await other.search(const CoffeeFilter(sortReversed: true)))
              .map((e) => e.coffee.name),
          ['Old', 'New']);
    });

    test('bags go by date bought, not by the order they were logged', () async {
      final id = await idOf('kieni');
      await repo.savePurchase(Purchase(
          coffeeId: id, date: DateTime(2026, 6), finishedDate: DateTime(2026, 7)));
      // An older bag logged afterwards, to keep the history, was used up
      // before the finished one: it does not bring the coffee back home.
      await repo.savePurchase(Purchase(coffeeId: id, date: DateTime(2026, 1)));
      expect(await repo.search(const CoffeeFilter(shelf: ShelfView.atHome)), isEmpty);
      final item = (await repo.search(const CoffeeFilter(query: 'kieni'))).single;
      expect(item.purchaseCount, 2);
      expect(item.lastPurchase, DateTime(2026, 6));
      expect([item.state, item.finishedDate], [BagState.finished, DateTime(2026, 7)]);
    });
  });

  group('writes', () {
    test('saving an existing coffee updates it and replaces its origins', () async {
      final c = (await repo.getCoffee(await idOf('house')))!;
      final before = c.updatedAt;
      c
        ..name = 'House Blend v2'
        ..origins = [Origin(countryCode: 'PE', region: 'Cajamarca')];
      final id = await repo.saveCoffee(c);
      expect(id, c.id);
      final back = (await repo.getCoffee(id))!;
      expect(back.name, 'House Blend v2');
      expect(back.origins.single.countryCode, 'PE');
      expect(back.updatedAt.isBefore(before), isFalse);
      expect(await repo.usedCountryCodes(), isNot(contains('ET')));
      expect((await repo.search(const CoffeeFilter())), hasLength(3));
    });

    test('origins keep their order', () async {
      final c = (await repo.getCoffee(await idOf('house')))!;
      expect(c.origins.map((o) => o.countryCode), ['CO', 'ET']);
    });

    test('missing ids read as null', () async {
      expect(await repo.getCoffee(999), isNull);
      expect(await repo.getDetail(999), isNull);
      expect(await repo.getEquipment(999), isNull);
      expect(await repo.getRecipe(999), isNull);
    });

    test('every write notifies listeners with a growing revision', () async {
      final revisions = <int>[];
      final sub = repo.changes.listen(revisions.add);
      final id = await idOf('kieni');
      await repo.setFavorite(id, true);
      final pid = await repo.savePurchase(Purchase(coffeeId: id));
      await repo.deletePurchase(pid);
      final eq = await repo.saveEquipment(magnificaStartPreset());
      final rid = await repo.saveRecipe(Recipe(coffeeId: id, equipmentId: eq, drink: 'Long'));
      await repo.deleteRecipe(rid);
      await repo.deleteEquipment(eq);
      await repo.deleteCoffee(id);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(revisions, hasLength(8));
      for (var i = 1; i < revisions.length; i++) {
        expect(revisions[i], greaterThan(revisions[i - 1]));
      }
    });

    test('purchases: newest first in the detail, update and delete', () async {
      final id = await idOf('kieni');
      final old = Purchase(coffeeId: id, date: DateTime(2026, 1), shop: 'A');
      await repo.savePurchase(old);
      await repo.savePurchase(Purchase(coffeeId: id, date: DateTime(2026, 3), shop: 'B'));
      expect((await repo.getDetail(id))!.purchases.map((p) => p.shop), ['B', 'A']);

      await repo.savePurchase(old..shop = 'C');
      expect((await repo.getDetail(id))!.purchases.map((p) => p.shop), ['B', 'C']);

      await repo.deletePurchase(old.id!);
      expect((await repo.getDetail(id))!.purchases.single.shop, 'B');
    });

    test('recipes: update, read back and delete', () async {
      final id = await idOf('kieni');
      final eq = await repo.saveEquipment(magnificaStartPreset());
      final r = Recipe(coffeeId: id, equipmentId: eq, drink: 'Espresso', values: {'grind': 4});
      await repo.saveRecipe(r);
      await repo.saveRecipe(r..values['grind'] = 5);
      expect((await repo.getRecipe(r.id!))!.values['grind'], 5);
      await repo.deleteRecipe(r.id!);
      expect(await repo.getRecipe(r.id!), isNull);
    });

    test('deleting a coffee removes its recipes but keeps the equipment', () async {
      final id = await idOf('kieni');
      final eq = await repo.saveEquipment(magnificaStartPreset());
      await repo.saveRecipe(Recipe(coffeeId: id, equipmentId: eq, drink: 'Espresso'));
      await repo.deleteCoffee(id);
      expect(await repo.recipeCountFor(eq), 0);
      expect(await repo.getEquipment(eq), isNotNull);
    });
  });

  group('lists', () {
    test('roasters and shops are distinct, sorted and skip blanks', () async {
      await repo.saveCoffee(Coffee(name: 'X', roaster: ''));
      await repo.saveCoffee(Coffee(name: 'Y', roaster: 'artisan'));
      expect(await repo.roasters(), ['artisan', 'Nomad', 'Supermarket']);

      final id = await idOf('kieni');
      for (final shop in ['Zeta', 'alpha', 'Zeta', '', null]) {
        await repo.savePurchase(Purchase(coffeeId: id, shop: shop));
      }
      expect(await repo.shops(), ['alpha', 'Zeta']);
    });

    test('tasting notes merge roaster notes, flavour and aroma tags', () async {
      await repo.saveCoffee(Coffee(
          name: 'A',
          roasterNotes: ['grapefruit', 'Honey'],
          flavorTags: ['Honey', ' '],
          aromaTags: ['Nuts']));
      final notes = await repo.tastingNotes();
      // Grapefruit and honey are the most used, case-insensitively.
      expect(notes.take(2), ['Grapefruit', 'Honey']);
      expect(notes.where((n) => n.toLowerCase() == 'honey'), hasLength(1));
      expect(notes, isNot(contains('')));
      // Notes used once are all there, however many there are.
      expect(notes, containsAll(['Nuts', 'Blackcurrant', 'Dark chocolate', 'Toasted']));
    });

    test('used countries are distinct and sorted', () async {
      expect(await repo.usedCountryCodes(), ['BR', 'CO', 'ET', 'KE']);
    });

    test('equipment is listed by position, then name', () async {
      await repo.saveEquipment(Equipment(name: 'b', type: EquipmentType.other, position: 1));
      await repo.saveEquipment(Equipment(name: 'Z', type: EquipmentType.other));
      await repo.saveEquipment(Equipment(name: 'a', type: EquipmentType.other, position: 1));
      expect((await repo.listEquipment()).map((e) => e.name), ['Z', 'a', 'b']);
    });

    test('all recipes: favourites first, then by coffee name', () async {
      final eq = await repo.saveEquipment(magnificaStartPreset());
      await repo.saveRecipe(
          Recipe(coffeeId: await idOf('santos'), equipmentId: eq, drink: 'Espresso'));
      await repo.saveRecipe(
          Recipe(coffeeId: await idOf('kieni'), equipmentId: eq, drink: 'Long'));
      await repo.saveRecipe(Recipe(
          coffeeId: await idOf('house'), equipmentId: eq, drink: 'Long', isFavorite: true));
      final all = await repo.listAllRecipes();
      expect(all.map((r) => r.coffee.name), ['House Blend', 'Kieni AA', 'Santos Espresso']);
      final santos = all.last.coffee;
      expect(santos.roaster, 'Supermarket');
      expect(santos.form, CoffeeForm.ground);
      expect(santos.roastLevel, RoastLevel.dark);
    });

    test('the most recently updated favourite recipe shows in the list', () async {
      final id = await idOf('kieni');
      final v60 =
          await repo.saveEquipment(Equipment.fromTemplate(EquipmentType.pourOver, name: 'V60'));
      final first = Recipe(coffeeId: id, equipmentId: v60, drink: 'Filter', isFavorite: true);
      await repo.saveRecipe(first);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await repo.saveRecipe(
          Recipe(coffeeId: id, equipmentId: v60, drink: 'Iced', isFavorite: true));
      expect((await repo.search(const CoffeeFilter(query: 'kieni'))).single.favoriteRecipe,
          'V60 · Iced');
    });

    test('recipesUsingParam ignores empty values', () async {
      final id = await idOf('kieni');
      final eq = await repo.saveEquipment(magnificaStartPreset());
      await repo.saveRecipe(
          Recipe(coffeeId: id, equipmentId: eq, drink: 'Espresso', values: {'volume': ''}));
      expect(await repo.recipesUsingParam(eq, 'volume'), 0);
    });

    test('drink volumes survive save/load', () async {
      final e = Equipment.fromTemplate(EquipmentType.immersion, name: 'Press');
      e.drinkVolumes['Regular'] = 300;
      final id = await repo.saveEquipment(e);
      expect((await repo.getEquipment(id))!.drinkVolumes, {'Regular': 300});
    });

    test('restoring an old backup keeps only drink volumes', () async {
      final row = magnificaStartPreset().toRow()
        ..['id'] = 7
        ..['defaults_json'] = jsonEncode({'Espresso': {'temperature': 2, 'volume': 45}});
      await repo.restoreTables({'equipment': [row]}, replace: true);
      expect((await repo.listEquipment()).single.drinkVolumes, {'Espresso': 45});
    });

    test('photo paths only lists coffees with a photo', () async {
      await repo.saveCoffee(Coffee(name: 'Pic', photoPath: '/photos/a.jpg'));
      expect(await repo.photoPaths(), ['/photos/a.jpg']);
    });
  });

  group('stats', () {
    test('an empty library has zero everywhere', () async {
      final s = await (await openTestRepo(separate: true)).stats();
      expect(s.coffeeCount, 0);
      expect(s.purchaseCount, 0);
      expect(s.totalSpent, 0);
      expect(s.totalKg, 0);
      expect(s.averageRating, isNull);
      expect(s.byCountry, isEmpty);
      expect(s.topRated, isEmpty);
      expect(s.uncountedByCurrency, isEmpty);
    });

    test('purchases priced in other currencies are counted apart from Spent', () async {
      final id = await idOf('kieni');
      await repo.savePurchase(Purchase(coffeeId: id, price: 12, currency: 'EUR'));
      await repo.savePurchase(Purchase(coffeeId: id, price: 20, currency: 'USD'));
      await repo.savePurchase(Purchase(coffeeId: id, price: 18, currency: 'USD'));
      await repo.savePurchase(Purchase(coffeeId: id, price: 9, currency: 'GBP'));
      // No price: nothing is left out of Spent.
      await repo.savePurchase(Purchase(coffeeId: id, currency: 'JPY'));

      final eur = await repo.stats(currency: 'EUR');
      expect(eur.totalSpent, 12);
      expect(eur.uncountedByCurrency, {'GBP': 1, 'USD': 2});
      final usd = await repo.stats(currency: 'USD');
      expect(usd.totalSpent, 38);
      expect(usd.uncountedByCurrency, {'EUR': 1, 'GBP': 1});
    });

    test('average rating, processes, roasts and top rated', () async {
      final s = await repo.stats();
      expect(s.averageRating, 3.75);
      expect(s.byProcess, {ProcessMethod.washed: 1, ProcessMethod.natural: 1});
      expect(s.byRoast,
          {RoastLevel.light: 1, RoastLevel.dark: 1, RoastLevel.medium: 1});
      expect(s.topRated.map((c) => c.name), ['Kieni AA', 'Santos Espresso']);
      expect(s.topRated.first.origins.single.countryCode, 'KE');
    });

    test('a coffee from two countries counts once per country', () async {
      await repo.saveCoffee(Coffee(name: 'Duo', origins: [
        Origin(countryCode: 'KE', region: 'Nyeri'),
        Origin(countryCode: 'KE', region: 'Embu'),
      ]));
      expect((await repo.stats()).byCountry['KE'], 2);
    });
  });

  group('wishlist', () {
    List<String> inOrder(List<CoffeeListItem> items) => [for (final i in items) i.coffee.name];

    test('starts empty; adding is idempotent; the last added comes first', () async {
      expect(await repo.wishlist(), isEmpty);
      final kieni = await idOf('kieni');
      final santos = await idOf('santos');
      expect(await repo.isWishlisted(kieni), isFalse);
      expect(await repo.wishlistAddedAt(kieni), isNull);

      await repo.addToWishlist(kieni, addedAt: DateTime(2026, 1));
      await repo.addToWishlist(santos, addedAt: DateTime(2026, 2));
      await repo.addToWishlist(kieni); // already there: keeps its date
      expect(inOrder(await repo.wishlist()), ['Santos Espresso', 'Kieni AA']);
      expect(await repo.isWishlisted(kieni), isTrue);
      expect(await repo.wishlistAddedAt(kieni), DateTime(2026, 1));
    });

    test('lists only wishlisted coffees and leaves the library unchanged', () async {
      await repo.addToWishlist(await idOf('kieni'));
      await repo.addToWishlist(await idOf('santos'));
      expect(inOrder(await repo.wishlist()), unorderedEquals(['Kieni AA', 'Santos Espresso']));
      // The library and the shelf at home are unchanged by the wishlist.
      expect(await repo.search(const CoffeeFilter()), hasLength(3));
    });

    test('the tag says if a coffee is at home now or was bought before', () async {
      final kieni = await idOf('kieni');
      final santos = await idOf('santos');
      // Bags logged before putting them on the list (a new bag takes it off).
      await repo.savePurchase(Purchase(coffeeId: kieni));
      await repo.savePurchase(Purchase(
          coffeeId: santos, date: DateTime(2026, 6), finishedDate: DateTime(2026, 7)));
      final third = (await repo.search(const CoffeeFilter()))
          .map((i) => i.coffee.id!)
          .firstWhere((id) => id != kieni && id != santos);
      for (final id in [kieni, santos, third]) {
        await repo.addToWishlist(id);
      }
      final badges = {
        for (final i in await repo.wishlist()) i.coffee.id: i.wishlistBadge,
      };
      expect(badges, {kieni: 'At home', santos: 'Bought before', third: null});
    });

    test('sorts by date added, roaster or name', () async {
      final all = await repo.search(const CoffeeFilter());
      for (final (n, i) in all.indexed) {
        await repo.addToWishlist(i.coffee.id!, addedAt: DateTime(2026, 1, n + 1));
      }
      Future<List<CoffeeListItem>> by(WishlistSort s) => repo.wishlist(sort: s);

      final added = await by(WishlistSort.added);
      expect([for (final i in added) i.coffee.id],
          [for (final i in all.reversed) i.coffee.id]);

      final names = inOrder(await by(WishlistSort.name));
      expect(names, [...names]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())));

      final roasters = [
        for (final i in await by(WishlistSort.roaster))
          if ((i.coffee.roaster ?? '').isNotEmpty) i.coffee.roaster!.toLowerCase()
      ];
      expect(roasters, [...roasters]..sort());
    });

    test('the library catalog gives the sheet without anything personal', () async {
      final id = await repo.saveCoffee(Coffee(
        name: 'Huila',
        roaster: 'Right Side',
        isFavorite: true,
        rating: 4.5,
        acidity: 4,
        aromaTags: ['Jasmine'],
        flavorTags: ['Peach'],
        personalNotes: 'Lovely',
        wouldBuyAgain: true,
        roasterNotes: ['Peach'],
        origins: [Origin(countryCode: 'CO', region: 'Huila')],
      ));
      final c = (await LibraryCatalog(repo).entry(id))!;
      expect([c.name, c.roaster, c.roasterNotes, c.origins.single.region],
          ['Huila', 'Right Side', ['Peach'], 'Huila']);
      expect(c.hasTasting, isFalse);
      expect(c.isFavorite, isFalse);
      expect(await LibraryCatalog(repo).entry(-1), isNull);
      // The library keeps them.
      expect((await repo.getCoffee(id))!.rating, 4.5);
    });

    test('removing takes it off; undo restores the original date', () async {
      final kieni = await idOf('kieni');
      final santos = await idOf('santos');
      await repo.addToWishlist(kieni, addedAt: DateTime(2026, 1));
      await repo.addToWishlist(santos, addedAt: DateTime(2026, 2));
      final at = await repo.wishlistAddedAt(kieni);
      await repo.removeFromWishlist(kieni);
      expect(inOrder(await repo.wishlist()), ['Santos Espresso']);

      await repo.addToWishlist(kieni, addedAt: at);
      expect(inOrder(await repo.wishlist()), ['Santos Espresso', 'Kieni AA']);
    });

    test('a new bag takes the coffee off the wishlist; editing a bag does not', () async {
      final kieni = await idOf('kieni');
      final bag = Purchase(coffeeId: kieni);
      bag.id = await repo.savePurchase(bag);
      await repo.addToWishlist(kieni);

      await repo.savePurchase(bag..openedDate = DateTime(2026, 3));
      expect(await repo.isWishlisted(kieni), isTrue);

      await repo.savePurchase(Purchase(coffeeId: kieni));
      expect(await repo.isWishlisted(kieni), isFalse);
    });

    test('every write notifies listeners', () async {
      final kieni = await idOf('kieni');
      final events = <int>[];
      final sub = repo.changes.listen(events.add);
      await repo.addToWishlist(kieni);
      await repo.removeFromWishlist(kieni);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(events, hasLength(2));
    });

    test('deleting the coffee takes it off the wishlist', () async {
      final kieni = await idOf('kieni');
      await repo.addToWishlist(kieni);
      await repo.deleteCoffee(kieni);
      expect(await repo.wishlist(), isEmpty);
      expect(await repo.db.query('wishlist'), isEmpty);
    });

    test('backup round trip keeps the wishlist with remapped ids', () async {
      final kieni = await idOf('kieni');
      await repo.addToWishlist(kieni, addedAt: DateTime(2026, 4));
      // A future Coffee DB entry that is not in the library.
      await repo.db.insert('wishlist', {'catalog_id': 'cat-1', 'added_at': 0});
      final json = await BackupService(repo).buildBackup(includePhotos: false);
      expect(json['version'], 4);
      final bytes = Uint8List.fromList(utf8.encode(jsonEncode(json)));

      final other = await openTestRepo(separate: true);
      // An unrelated coffee first, so the ids do not line up.
      await other.saveCoffee(Coffee(name: 'Other'));
      await BackupService(other).restore(bytes, replace: false);
      final restored = await other.wishlist();
      expect(inOrder(restored), ['Kieni AA']);
      expect(await other.wishlistAddedAt(restored.single.coffee.id!), DateTime(2026, 4));
      expect((await other.db.query('wishlist', where: 'catalog_id IS NOT NULL')).single['catalog_id'],
          'cat-1');

      // Merging the same backup again adds nothing twice.
      await BackupService(other).restore(bytes, replace: false);
      expect(await other.db.query('wishlist'), hasLength(2));

      // Replace wipes the old wishlist, catalog entries included.
      await BackupService(other).restore(bytes, replace: true);
      expect(inOrder(await other.wishlist()), ['Kieni AA']);
      expect(await other.db.query('wishlist'), hasLength(2));
    });

    test('backups before version 4 restore without a wishlist', () async {
      final dump = await repo.dumpTables()
        ..remove('wishlist');
      final other = await openTestRepo(separate: true);
      expect(await other.restoreTables(dump, replace: true), 3);
      expect(await other.wishlist(), isEmpty);
    });

    test('rows that point to a coffee not in the backup are skipped', () async {
      final n = await repo.restoreTables({
        'wishlist': [
          {'id': 1, 'coffee_id': 99, 'catalog_id': null, 'added_at': 0},
        ],
      }, replace: false);
      expect(n, 0);
      expect(await repo.db.query('wishlist'), isEmpty);
    });
  });

  group('backup', () {
    test('merge reuses equipment with the same name and type', () async {
      final id = await idOf('kieni');
      final eq = await repo.saveEquipment(magnificaStartPreset());
      await repo.saveRecipe(Recipe(coffeeId: id, equipmentId: eq, drink: 'Long'));
      final dump = await repo.dumpTables();

      final other = await openTestRepo(separate: true);
      await other.saveEquipment(magnificaStartPreset());
      expect(await other.restoreTables(dump, replace: false), 3);
      expect(await other.listEquipment(), hasLength(1));
      final kieni = (await other.search(const CoffeeFilter(query: 'kieni'))).single;
      expect((await other.getDetail(kieni.coffee.id!))!.recipes.single.drink, 'Long');
    });

    test('merge skips recipes and purchases of duplicate coffees', () async {
      final id = await idOf('kieni');
      final eq = await repo.saveEquipment(magnificaStartPreset());
      await repo.saveRecipe(Recipe(coffeeId: id, equipmentId: eq, drink: 'Long'));
      await repo.savePurchase(Purchase(coffeeId: id, price: 10));
      final dump = await repo.dumpTables();

      expect(await repo.restoreTables(dump, replace: false), 0);
      expect((await repo.getDetail(id))!.recipes, hasLength(1));
      expect((await repo.stats()).purchaseCount, 1);
      expect(await repo.listEquipment(), hasLength(1));
    });

    test('duplicates are matched ignoring case and spaces', () async {
      final n = await repo.restoreTables({
        'coffees': [
          {'id': 1, 'name': ' kieni aa ', 'roaster': 'NOMAD', 'form': 'wholeBean',
           'composition': 'singleOrigin', 'created_at': 0, 'updated_at': 0},
        ],
      }, replace: false);
      expect(n, 0);
    });

    test('replace wipes coffees and equipment first', () async {
      await repo.saveEquipment(magnificaStartPreset());
      final n = await repo.restoreTables({
        'coffees': [
          {'id': 1, 'name': 'Only', 'form': 'wholeBean', 'composition': 'singleOrigin',
           'created_at': 0, 'updated_at': 0},
        ],
      }, replace: true);
      expect(n, 1);
      expect(_names(await repo.search(const CoffeeFilter())), ['Only']);
      expect(await repo.listEquipment(), isEmpty);
    });

    test('backups contain every table and no photo paths', () async {
      await repo.saveCoffee(Coffee(name: 'Pic', photoPath: '/nowhere/a.jpg'));
      final json = await BackupService(repo).buildBackup();
      expect(json['format'], BackupService.format);
      expect(json['version'], BackupService.version);
      expect(json.keys,
          containsAll(['coffees', 'coffee_origins', 'purchases', 'equipment', 'recipes']));
      final coffees = (json['coffees'] as List).cast<Map<String, Object?>>();
      expect(coffees, hasLength(4));
      expect(coffees.any((c) => c.containsKey('photo_path')), isFalse);
      // A missing photo file is skipped, not an error.
      expect(coffees.any((c) => c.containsKey('photo_base64')), isFalse);
    });

    test('restore rejects files that are not JSON', () async {
      expect(
          () => BackupService(repo)
              .restore(Uint8List.fromList(utf8.encode('not json')), replace: true),
          throwsA(isA<FormatException>()
              .having((e) => e.message, 'message', 'The file is not valid JSON.')));
      expect(
          () => BackupService(repo).restore(Uint8List.fromList(utf8.encode('[1]')), replace: true),
          throwsFormatException);
    });
  });
}
