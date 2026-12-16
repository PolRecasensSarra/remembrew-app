import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/catalog_submission.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/domain/uuid_v7.dart';

import 'submission_validator.dart';

void main() {
  Coffee coffee() => Coffee(name: ' Kiamabara ', roaster: ' Nomad ', catalogId: newUuidV7());

  Map<String, Object?> send(Coffee c, {String? roasterId, List<String> dismissed = const []}) {
    final body = submissionOf(c, roasterId: roasterId, dismissed: dismissed);
    expect(submissionErrors(jsonDecode(jsonEncode(body))), isEmpty);
    return body;
  }

  test('the smallest coffee', () {
    final c = coffee();
    final body = send(c);
    expect(body['id'], c.catalogId);
    expect(body['name'], 'Kiamabara');
    expect(body['roaster'], {'name': 'Nomad'});
    expect(body['packages'], [
      {'form': 'wholeBean'},
    ]);
    expect(body.keys, isNot(contains('description')));
    expect(body.keys, isNot(contains('species')));
  });

  test('everything filled in, and nothing personal', () {
    final c = coffee()
      ..edition = 'Lot 2'
      ..limitedEdition = true
      ..discontinued = true
      ..description = 'Juicy'
      ..productUrl = 'https://nomadcoffee.es/kiamabara'
      ..importer = 'Belco'
      ..composition = Composition.blend
      ..roastLevel = RoastLevel.values.first
      ..species = Species.arabica
      ..arabicaPercent = 100
      ..isDecaf = true
      ..decafMethod = DecafMethod.values.first
      ..isSpecialty = true
      ..scaScore = 86.5
      ..bestFor = {BrewTarget.values.first}
      ..roasterNotes = ['Berry', 'Berry', ' ']
      ..certifications = {Certification.values.first}
      ..packages = [CoffeePackage(weightG: 250, barcode: '8437000000009')]
      ..origins = [
        Origin(
          countryCode: 'KE',
          region: 'Nyeri',
          producer: 'Coop',
          washingStation: 'Kiamabara',
          altitudeMin: 1700,
          altitudeMax: 1900,
          varieties: ['SL28'],
          harvest: '2026',
          process: ProcessMethod.washed,
          processDetail: '72 h',
          percent: 60,
        ),
        Origin(countryCode: 'ET', percent: 40),
      ]
      ..rating = 4
      ..personalNotes = 'mine'
      ..isFavorite = true
      ..aromaTags = ['rose'];
    final body = send(c, roasterId: newUuidV7(), dismissed: [newUuidV7()]);
    expect(body['roasterNotes'], ['Berry']);
    expect(body['roaster'], contains('id'));
    expect((body['origins'] as List), hasLength(2));
    final text = jsonEncode(body);
    for (final personal in ['rating', 'mine', 'rose', 'Favorite']) {
      expect(text, isNot(contains(personal)));
    }
  });

  test('what the server would refuse is left out or cut', () {
    final c = coffee()
      ..name = 'x' * 200
      ..edition = '${'e' * 79}☕🌍'
      ..description = '   '
      ..productUrl = 'http://nomadcoffee.es'
      ..arabicaPercent = 0
      ..scaScore = 79
      ..decafMethod = DecafMethod.values.first
      ..packages = [
        CoffeePackage(weightG: 0, barcode: '2000000000008'),
        CoffeePackage(weightG: 500000, barcode: '123'),
      ]
      ..origins = [
        Origin(countryCode: 'KE', percent: 70, altitudeMin: 2000, altitudeMax: 1500),
        Origin(countryCode: 'CO', percent: 70, altitudeMin: 20000),
        Origin(region: 'No country', percent: 10),
      ];
    final body = send(c);
    expect((body['name'] as String).length, 120);
    expect(body['edition'], '${'e' * 79}☕');
    for (final key in ['description', 'productUrl', 'arabicaPercent', 'scaScore', 'decafMethod']) {
      expect(body.keys, isNot(contains(key)), reason: key);
    }
    expect(body['packages'], [
      {'form': 'wholeBean'},
      {'form': 'wholeBean'},
    ]);
    final origins = (body['origins'] as List).cast<Map<String, Object?>>();
    expect(origins, hasLength(2));
    expect(origins.first['altitudeMin'], 1500);
    expect(origins.first['altitudeMax'], 2000);
    expect(origins.last.keys, isNot(contains('altitudeMin')));
    // 140% once the one without a country is gone: no shares.
    expect(origins.any((o) => o.containsKey('percent')), isFalse);
  });

  test('the snapshot reads back as the coffee that was sent', () {
    final c = coffee()
      ..description = 'Juicy'
      ..origins = [Origin(countryCode: 'KE')];
    final snapshot = snapshotOfSubmission(submissionOf(c), ' Nomad ');
    final entry = CatalogEntry.fromSnapshot(snapshot)!;
    expect(entry.id, c.catalogId);
    expect(entry.roasterName, 'Nomad');
    expect(entry.coffee.verified, isFalse);
    expect(entry.coffee.origins.single.countryCode, 'KE');
    expect(jsonDecode(snapshot)['description'], 'Juicy');
    expect(jsonDecode(snapshot), isNot(contains('dismissedDuplicates')));
  });
}
