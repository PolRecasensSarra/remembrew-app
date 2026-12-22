import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/catalog_merge.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';

import 'fake_content.dart';

CatalogEntry entryOf(
  Map<String, Object?> extra, {
  String? roaster = 'Nomad',
  bool verified = true,
}) => CatalogEntry(
  CatalogCoffee.fromJson(coffeeJson('a', verified: verified, extra: extra))!,
  roasterName: roaster,
);

/// One unit of the merge: how the catalog says it, how the user changes it and
/// how to read it.
typedef Case = ({
  String name,
  Map<String, Object?> before,
  Map<String, Object?> after,
  Map<String, Object?>? gone,
  void Function(Coffee c) edit,
  Object? Function(Coffee c) read,
  String? roasterAfter,
});

/// [gone] is how the catalog says it has nothing; null when it always says.
Case unit(
  String name, {
  Map<String, Object?> before = const {},
  Map<String, Object?> after = const {},
  Map<String, Object?>? gone,
  required void Function(Coffee c) edit,
  required Object? Function(Coffee c) read,
  String? roasterAfter = 'Nomad',
}) => (
  name: name,
  before: before,
  after: after,
  gone: gone,
  edit: edit,
  read: read,
  roasterAfter: roasterAfter,
);

Map<String, Object?> origin(String country, {int? percent}) => {
  'countryCode': country,
  'percent': ?percent,
  'varieties': <String>[],
};

final cases = <Case>[
  unit(
    'name',
    before: {'name': 'Old'},
    after: {'name': 'New'},
    edit: (c) => c.name = 'Mine',
    read: (c) => c.name,
  ),
  unit(
    'roaster',
    roasterAfter: 'Nomad Coffee Lab',
    edit: (c) => c.roaster = 'Mine',
    read: (c) => c.roaster,
  ),
  unit(
    'edition',
    before: {'edition': 'Lot 1'},
    after: {'edition': 'Lot 2'},
    gone: {'edition': null},
    edit: (c) => c.edition = 'Mine',
    read: (c) => c.edition,
  ),
  unit(
    'limitedEdition',
    before: {'limitedEdition': false},
    after: {'limitedEdition': true},
    edit: (c) => c.limitedEdition = true,
    read: (c) => c.limitedEdition,
  ),
  unit(
    'discontinued',
    before: {'discontinued': false},
    after: {'discontinued': true},
    edit: (c) => c.discontinued = true,
    read: (c) => c.discontinued,
  ),
  unit(
    'isSpecialty',
    before: {'isSpecialty': true},
    after: {'isSpecialty': false},
    edit: (c) => c.isSpecialty = false,
    read: (c) => c.isSpecialty,
  ),
  unit(
    'scaScore',
    before: {'scaScore': 84},
    after: {'scaScore': 86.5},
    gone: {'scaScore': null},
    edit: (c) => c.scaScore = 90,
    read: (c) => c.scaScore,
  ),
  unit(
    'roastLevel',
    before: {'roastLevel': 'light'},
    after: {'roastLevel': 'medium'},
    gone: {'roastLevel': 'a level this app does not know'},
    edit: (c) => c.roastLevel = RoastLevel.dark,
    read: (c) => c.roastLevel,
  ),
  unit(
    'bestFor',
    before: {
      'bestFor': ['filter'],
    },
    after: {
      'bestFor': ['espresso'],
    },
    gone: {'bestFor': <String>[]},
    edit: (c) => c.bestFor = {BrewTarget.omni},
    read: (c) => c.bestFor.map((b) => b.name).join(),
  ),
  unit(
    'roasterNotes',
    before: {
      'roasterNotes': ['Cocoa'],
    },
    after: {
      'roasterNotes': ['Plum', 'Cocoa'],
    },
    gone: {'roasterNotes': <String>[]},
    edit: (c) => c.roasterNotes = ['Mine'],
    read: (c) => c.roasterNotes.join(','),
  ),
  unit(
    'description',
    before: {'description': 'Old text'},
    after: {'description': 'New text'},
    gone: {'description': null},
    edit: (c) => c.description = 'Mine',
    read: (c) => c.description,
  ),
  unit(
    'productUrl',
    before: {'productUrl': 'https://a.example/1'},
    after: {'productUrl': 'https://a.example/2'},
    gone: {'productUrl': null},
    edit: (c) => c.productUrl = 'https://mine.example',
    read: (c) => c.productUrl,
  ),
  unit(
    'importer',
    before: {'importer': 'Old'},
    after: {'importer': 'New'},
    gone: {'importer': null},
    edit: (c) => c.importer = 'Mine',
    read: (c) => c.importer,
  ),
  unit(
    'certifications',
    before: {
      'certifications': ['organic'],
    },
    after: {
      'certifications': ['demeter'],
    },
    gone: {'certifications': <String>[]},
    edit: (c) => c.certifications = {Certification.organic, Certification.demeter},
    read: (c) => c.certifications.map((x) => x.name).join(),
  ),
  unit(
    'composition',
    before: {
      'origins': [origin('KE')],
    },
    after: {
      'composition': 'blend',
      'origins': [origin('KE', percent: 60), origin('BR', percent: 40)],
    },
    gone: {'origins': <Object?>[]},
    edit: (c) => c.origins.single.region = 'Nyeri',
    read: (c) => '${c.composition.name} ${c.origins.map((o) => o.countryCode).join()}',
  ),
  unit(
    'packages',
    before: {
      'packages': [
        {'form': 'wholeBean', 'weightG': 250},
      ],
    },
    after: {
      'packages': [
        {'form': 'wholeBean', 'weightG': 250},
        {'form': 'ground', 'weightG': 1000},
      ],
    },
    gone: {'packages': <Object?>[]},
    edit: (c) => c.packages.single.weightG = 500,
    read: (c) => c.packages.map((p) => p.label).join(','),
  ),
  unit(
    'species',
    before: {'species': 'arabica', 'arabicaPercent': 100},
    after: {'species': 'blend', 'arabicaPercent': 80},
    gone: {'species': null, 'arabicaPercent': null},
    edit: (c) => c.arabicaPercent = 90,
    read: (c) => '${c.species?.name} ${c.arabicaPercent}',
  ),
  unit(
    'decaf',
    before: {'isDecaf': true, 'decafMethod': 'swissWater'},
    after: {'isDecaf': true, 'decafMethod': 'sugarcane'},
    edit: (c) => c.decafMethod = DecafMethod.other,
    read: (c) => '${c.isDecaf} ${c.decafMethod?.name}',
  ),
];

void main() {
  for (final c in cases) {
    group(c.name, () {
      final before = entryOf(c.before);
      final after = entryOf(c.after, roaster: c.roasterAfter);

      test('untouched, it takes the correction', () {
        final merged = mergeFromCatalog(before.toCoffee(), after);
        expect(c.read(merged), c.read(after.toCoffee()));
        expect(c.read(merged), isNot(c.read(before.toCoffee())));
      });

      test('touched, it keeps mine', () {
        final mine = before.toCoffee();
        c.edit(mine);
        final value = c.read(mine);
        final merged = mergeFromCatalog(mine, after);
        expect(c.read(merged), value);
        expect(c.read(mergeFromCatalog(merged, after)), value);
      });

      final gone = c.gone;
      if (gone != null) {
        test('missing in the catalog, it stays and still counts as untouched', () {
          final merged = mergeFromCatalog(before.toCoffee(), entryOf(gone));
          expect(c.read(merged), c.read(before.toCoffee()));
          // A later correction still arrives: the snapshot kept the old value.
          expect(c.read(mergeFromCatalog(merged, after)), c.read(after.toCoffee()));
        });
      }
    });
  }

  test('a roaster missing in the catalog stays', () {
    final merged = mergeFromCatalog(entryOf({}).toCoffee(), entryOf({}, roaster: null));
    expect(merged.roaster, 'Nomad');
    expect(mergeFromCatalog(merged, entryOf({}, roaster: 'New')).roaster, 'New');
  });

  test('verified, unverified and verified again', () {
    final full = entryOf({'description': 'Text', 'productUrl': 'https://a.example/1'});
    final unverified = entryOf({}, verified: false);
    var mine = full.toCoffee();
    mine = mergeFromCatalog(mine, unverified);
    expect(mine.catalogStatus, CatalogStatus.unverified);
    expect(mine.description, 'Text');
    // Twice, so that the kept value is read back from an unverified snapshot.
    mine = mergeFromCatalog(mine, unverified);
    mine = mergeFromCatalog(mine, entryOf({'description': 'Better'}));
    expect(mine.catalogStatus, CatalogStatus.verified);
    expect(mine.description, 'Better');
    expect(mine.productUrl, 'https://a.example/1');
  });

  test('two corrections in a row, and repeating one changes nothing', () {
    var mine = entryOf({'edition': 'A'}).toCoffee()..name = 'My name';
    mine = mergeFromCatalog(mine, entryOf({'edition': 'B', 'name': 'Two', 'updatedAt': 2000}));
    final last = entryOf({'edition': 'C', 'name': 'Three', 'updatedAt': 3000});
    mine = mergeFromCatalog(mine, last);
    expect((mine.edition, mine.name), ('C', 'My name'));
    expect(mine.catalogUpdatedAt, DateTime.fromMillisecondsSinceEpoch(3000));
    final again = mergeFromCatalog(mine, last);
    expect(again.toRow(), mine.toRow());
  });

  test('the first link only fills what is empty, and never anything personal', () {
    final mine = Coffee(
      name: 'Mine',
      roaster: 'Nomad',
      roastLevel: RoastLevel.dark,
      rating: 4,
      personalNotes: 'Good',
      isFavorite: true,
      photoPath: 'photo.jpg',
      packages: [CoffeePackage(form: CoffeeForm.ground, weightG: 500)],
    );
    final entry = entryOf({
      'edition': 'Lot 1',
      'roastLevel': 'light',
      'limitedEdition': true,
      'species': 'arabica',
    });
    final merged = mergeFromCatalog(mine, entry);
    expect(merged.name, 'Mine');
    expect(merged.roastLevel, RoastLevel.dark);
    expect(merged.packages.single.weightG, 500);
    expect(merged.edition, 'Lot 1');
    expect(merged.limitedEdition, isTrue);
    expect(merged.species, Species.arabica);
    expect(merged.origins.single.countryCode, 'KE');
    expect(
      (merged.rating, merged.personalNotes, merged.isFavorite, merged.photoPath, merged.uuid),
      (4, 'Good', true, 'photo.jpg', mine.uuid),
    );
    expect(merged.catalogId, 'a');
    expect(merged.catalogSnapshot, entry.snapshot);
    // The given coffee is left alone.
    expect(mine.catalogId, isNull);
  });

  test('the one the user said it is replaces what was typed, not what is theirs', () {
    final mine = Coffee(
      name: 'mine',
      roaster: 'nomad',
      edition: 'Kept',
      roastLevel: RoastLevel.dark,
      rating: 4,
      personalNotes: 'Good',
      isFavorite: true,
      photoPath: 'photo.jpg',
      packages: [CoffeePackage(form: CoffeeForm.ground, weightG: 500)],
    );
    final entry = entryOf({
      'roastLevel': 'light',
      'packages': [
        {'form': 'wholeBean', 'weightG': 250},
      ],
    });
    final used = useCatalogEntry(mine, entry);
    final theirs = entry.toCoffee();
    expect((used.name, used.roaster), (theirs.name, 'Nomad'));
    expect(used.roastLevel, RoastLevel.light);
    expect(used.packages.single.weightG, 250);
    expect(used.origins.single.countryCode, theirs.origins.single.countryCode);
    // Where the catalog says nothing, what was typed stays.
    expect(used.edition, 'Kept');
    expect(
      (used.rating, used.personalNotes, used.isFavorite, used.photoPath, used.uuid),
      (4, 'Good', true, 'photo.jpg', mine.uuid),
    );
    expect((used.catalogId, used.catalogSnapshot), ('a', entry.snapshot));
    expect(mine.name, 'mine');
  });

  test('the barcode scanned stays, and is proposed to the catalog', () {
    final entry = entryOf({
      'packages': [
        {'form': 'wholeBean', 'weightG': 250},
      ],
    });
    final mine = Coffee(name: 'x', packages: [CoffeePackage(barcode: '8412345678905')]);
    final used = useCatalogEntry(mine, entry);
    expect((used.packages.single.weightG, used.packages.single.barcode), (250, '8412345678905'));
    expect(catalogChangesOf(used).keys, ['packages']);
    // The catalog coming again does not take it away.
    expect(mergeFromCatalog(used, entry).packages.single.barcode, '8412345678905');
  });

  test('what the edit form tidies up does not count as touched', () {
    final before = entryOf({
      'origins': [
        {'countryCode': 'KE', 'altitudeMin': 1800, 'percent': 100, 'varieties': <String>[]},
      ],
      'roasterNotes': ['Cocoa', 'Plum'],
    });
    final mine = before.toCoffee()..roasterNotes = ['Plum ', 'Cocoa'];
    mine.origins.single
      ..percent = null
      ..altitudeMax = 1800;
    final after = entryOf({
      'origins': [
        {'countryCode': 'ET', 'varieties': <String>[]},
      ],
      'roasterNotes': ['Jasmine'],
    });
    final merged = mergeFromCatalog(mine, after);
    expect(merged.origins.single.countryCode, 'ET');
    expect(merged.roasterNotes, ['Jasmine']);
  });

  test('a snapshot that cannot be read is like none', () {
    for (final snapshot in ['{', '[1]', '{"id":"a"}']) {
      final mine = Coffee(name: 'Mine', catalogSnapshot: snapshot);
      final merged = mergeFromCatalog(mine, entryOf({'edition': 'Lot 1'}));
      expect((merged.name, merged.edition), ('Mine', 'Lot 1'), reason: snapshot);
    }
  });

  group('what the user changed', () {
    Coffee linked(Map<String, Object?> extra) =>
        mergeFromCatalog(Coffee(), entryOf(extra));

    test('nothing without a change, or without a snapshot', () {
      expect(catalogChangesOf(linked({'edition': 'Lot 1'})), isEmpty);
      expect(catalogChangesOf(Coffee(name: 'Mine')), isEmpty);
    });

    test('whole units, without the roaster or what was left empty', () {
      final mine = linked({
        'edition': 'Lot 1',
        'limitedEdition': true,
        'origins': [origin('ET')],
      })
        ..roaster = 'Other'
        ..edition = null
        ..limitedEdition = false
        ..isDecaf = true
        ..rating = 5;
      mine.origins.single.region = 'Guji';
      final changes = catalogChangesOf(mine);
      expect(changes.keys, unorderedEquals(['composition', 'origins', 'isDecaf']));
      expect((changes['origins'] as List).single, containsPair('region', 'Guji'));
    });
  });
}
