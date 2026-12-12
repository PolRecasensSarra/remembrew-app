import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/catalog_files.dart';
import 'package:remembrew/domain/enums.dart';

import 'fake_content.dart';

/// Every field the format has.
final _full = coffeeJson(
  'c1',
  barcodes: ['4006381333931', '2000000000008'],
  extra: {
    'edition': 'Lot 3',
    'limitedEdition': true,
    'discontinued': true,
    'composition': 'blend',
    'importer': 'Nordic',
    'roastLevel': 'light',
    'bestFor': ['filter', 'espresso'],
    'species': 'arabica',
    'arabicaPercent': 100,
    'isDecaf': true,
    'decafMethod': 'swissWater',
    'scaScore': 87,
    'roasterNotes': ['Jam', 'Tea'],
    'certifications': ['organic'],
    'origins': [
      {
        'countryCode': 'KE',
        'region': 'Nyeri',
        'producer': 'Coop',
        'washingStation': 'Kiamabara',
        'altitudeMin': 1700,
        'altitudeMax': 1900,
        'varieties': ['SL28'],
        'harvest': '2025/26',
        'process': 'washed',
        'processDetail': '48 h',
        'percent': 60,
      },
      {'countryCode': 'ET', 'varieties': <String>[]},
    ],
    'description': 'Bright.',
    'productUrl': 'https://nomad.example.com/kiamabara',
    'photo': {'front': '/img/c1-ab12/front.webp', 'thumb': '/img/c1-ab12/thumb.webp'},
  },
);

void main() {
  test('every field reaches the library coffee', () {
    final c = CatalogCoffee.fromJson(_full)!;
    final coffee = c.toCoffee('Nomad');
    expect(coffee.name, 'Kiamabara');
    expect(coffee.roaster, 'Nomad');
    expect(coffee.edition, 'Lot 3');
    expect(coffee.limitedEdition, isTrue);
    expect(coffee.discontinued, isTrue);
    expect(coffee.composition, Composition.blend);
    expect(coffee.importer, 'Nordic');
    expect(coffee.roastLevel, RoastLevel.light);
    expect(coffee.bestFor, {BrewTarget.filter, BrewTarget.espresso});
    expect(coffee.species, Species.arabica);
    expect(coffee.arabicaPercent, 100);
    expect(coffee.isDecaf, isTrue);
    expect(coffee.decafMethod, DecafMethod.swissWater);
    expect(coffee.isSpecialty, isTrue);
    expect(coffee.scaScore, 87);
    expect(coffee.roasterNotes, ['Jam', 'Tea']);
    expect(coffee.certifications, {Certification.organic});
    expect(coffee.description, 'Bright.');
    expect(coffee.productUrl, 'https://nomad.example.com/kiamabara');
    expect(coffee.barcodes, ['4006381333931', '2000000000008']);
    final o = coffee.origins.first;
    expect(
      [o.countryCode, o.region, o.producer, o.washingStation, o.harvest, o.processDetail],
      ['KE', 'Nyeri', 'Coop', 'Kiamabara', '2025/26', '48 h'],
    );
    expect([o.altitudeMin, o.altitudeMax, o.percent], [1700, 1900, 60]);
    expect(o.varieties, ['SL28']);
    expect(o.process, ProcessMethod.washed);
    expect(coffee.catalogId, 'c1');
    expect(coffee.catalogStatus, CatalogStatus.verified);
    expect(coffee.catalogUpdatedAt, DateTime.fromMillisecondsSinceEpoch(1000));
    expect(coffee.catalogSnapshot, c.snapshot('Nomad'));
    expect(coffee.rating, isNull);
    expect(coffee.photoPath, isNull);
    // Shop codes stay on the package but do not identify the coffee.
    expect(c.barcodes, {'4006381333931'});
    expect(c.photo!.thumb, '/img/c1-ab12/thumb.webp');
    // The copy is independent.
    coffee.origins.first.region = 'x';
    coffee.packages.first.barcode = 'x';
    expect(c.origins.first.region, 'Nyeri');
    expect(c.packages.first.barcode, '4006381333931');
  });

  test('unknown values become other where there is one, else nothing', () {
    final c = CatalogCoffee.fromJson(
      coffeeJson(
        'c1',
        extra: {
          'composition': 'mystery',
          'roastLevel': 'burnt',
          'species': 'liberica',
          'decafMethod': 'magic',
          'bestFor': ['filter', 'siphon', 3],
          'certifications': ['organic', 'shade'],
          'origins': [
            {'countryCode': 'KE', 'varieties': <String>[], 'process': 'koji'},
            'junk',
          ],
          'packages': [
            {'form': 'capsule', 'weightG': -1},
            7,
          ],
          'newField': 42,
        },
      ),
    )!;
    expect(c.composition, Composition.singleOrigin);
    expect(c.roastLevel, isNull);
    expect(c.species, Species.other);
    expect(c.decafMethod, DecafMethod.other);
    expect(c.bestFor, {BrewTarget.filter});
    expect(c.certifications, {Certification.organic});
    expect(c.origins.single.process, ProcessMethod.other);
    expect(c.packages.single.form, CoffeeForm.wholeBean);
    expect(c.packages.single.weightG, isNull);
    // What this app does not know is kept.
    expect(c.json['newField'], 42);
    expect(jsonDecode(c.snapshot(null)), c.json);
  });

  test('a bad mandatory field makes the coffee unusable', () {
    for (final key in coffeeJson('c1').keys) {
      expect(
        CatalogCoffee.fromJson(coffeeJson('c1', extra: {key: null})),
        isNull,
        reason: 'without $key',
      );
    }
    expect(CatalogCoffee.fromJson(coffeeJson('c1', extra: {'name': '  '})), isNull);
    expect(CatalogCoffee.fromJson(coffeeJson('c1', extra: {'verified': 1})), isNull);
    expect(CatalogCoffee.fromJson(coffeeJson('c1', extra: {'updatedAt': 1 << 60})), isNull);
    expect(CatalogCoffee.fromJson('coffee'), isNull);
  });

  test('only https links and photo paths of the catalog are kept', () {
    for (final url in ['http://a.example.com', 'javascript:alert(1)', 'https://localhost']) {
      expect(
        CatalogCoffee.fromJson(coffeeJson('c', extra: {'productUrl': url}))!.productUrl,
        isNull,
      );
    }
    for (final front in ['https://evil.example/x.webp', '/img/../front.webp', '/img/a/back.webp']) {
      final c = CatalogCoffee.fromJson(
        coffeeJson(
          'c',
          extra: {
            'photo': {'front': front, 'thumb': '/img/a/thumb.webp'},
          },
        ),
      )!;
      expect(c.photo, isNull, reason: front);
    }
    expect(CatalogCoffee.fromJson(coffeeJson('c', extra: {'photo': 'x'}))!.photo, isNull);
  });

  test('an unverified coffee has no description, link or photo', () {
    final c = CatalogCoffee.fromJson({..._full, 'verified': false})!;
    expect([c.description, c.productUrl, c.photo], [null, null, null]);
    expect(c.toCoffee(null).catalogStatus, CatalogStatus.unverified);
  });

  test('a snapshot reads back with its roaster', () {
    final snapshot = CatalogCoffee.fromJson(_full)!.snapshot('Nomad');
    expect((jsonDecode(snapshot) as Map)['roasterName'], 'Nomad');
    final entry = CatalogEntry.fromSnapshot(snapshot)!;
    expect(entry.id, 'c1');
    expect(entry.roasterName, 'Nomad');
    expect(entry.snapshot, snapshot);
    expect(entry.toCoffee().roaster, 'Nomad');
    for (final bad in [null, 'x', '[]', '{}']) {
      expect(CatalogEntry.fromSnapshot(bad), isNull);
    }
  });

  test('roasters: mandatory fields, and a website only when verified', () {
    final json = {...roasterJson('r', 'Nomad'), 'website': 'https://nomad.example.com'};
    final r = CatalogRoaster.fromJson(json)!;
    expect(
      [r.name, r.countryCode, r.website, r.verified],
      ['Nomad', 'ES', 'https://nomad.example.com', true],
    );
    expect(CatalogRoaster.fromJson({...json, 'verified': false})!.website, isNull);
    expect(CatalogRoaster.fromJson({...json, 'name': ''}), isNull);
    expect(CatalogRoaster.fromJson(null), isNull);
  });

  test('version.json and patches are checked', () {
    final file = {'file': 'coffees-3.json.gz', 'bytes': 1, 'sha256': 'a' * 64};
    final json = {
      'version': 3,
      'full': file,
      'roasters': file,
      'patches': [
        {'from': 1, 'to': 2, 'file': 'a'},
        {'from': 2, 'to': 3, 'file': 'b'},
        {'from': 1, 'to': 9, 'file': 'c'},
        {'from': 'x'},
      ],
    };
    final v = CatalogVersion.fromJson(json)!;
    expect(v.patches, hasLength(3));
    expect(v.chainFrom(1)!.map((p) => p.file), ['a', 'b']);
    expect(v.chainFrom(2)!.map((p) => p.file), ['b']);
    expect(v.chainFrom(0), isNull);
    expect(v.chainFrom(3), isNull);
    expect(v.chainFrom(4), isNull);
    expect(CatalogVersion.fromJson({...json, 'version': '3'}), isNull);
    expect(
      CatalogVersion.fromJson({
        ...json,
        'full': {...file, 'sha256': 'no'},
      }),
      isNull,
    );
    expect(CatalogVersion.fromJson(null), isNull);

    expect(CatalogPatch.fromJson({'from': 1, 'to': 2}), isNull);
    final patch = CatalogPatch.fromJson(
      patchJson(
        1,
        2,
        upserts: [
          coffeeJson('c'),
          {'id': 'bad'},
        ],
        merges: {'a': 'b'},
        removals: ['z'],
      ),
    )!;
    expect(patch.upserts.map((c) => c.id), ['c']);
    expect(patch.merges, {'a': 'b'});
    expect(patch.removals, ['z']);
  });
}
