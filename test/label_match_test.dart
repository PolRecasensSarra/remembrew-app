import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/countries.dart';
import 'package:remembrew/domain/label_match.dart';

void main() {
  final data =
      jsonDecode(File('test/fixtures/label_match.json').readAsStringSync())
          as Map<String, Object?>;
  final roasters = {
    for (final r in data['roasters']! as List)
      (r as Map)['id'] as String: r['name'] as String,
  };
  final catalog = [
    for (final c in data['coffees']! as List)
      CatalogEntry(
        CatalogCoffee.fromJson((c as Map).cast<String, Object?>())!,
        roasterName: roasters[c['roasterId']],
      ),
  ];

  group('the coffee a label says', () {
    for (final label in data['labels']! as List) {
      label as Map;
      test(label['what'] as String, () {
        expect([
          for (final e in matchLabel(label['text'] as String, catalog)) e.id,
        ], (label['expected'] as List).cast<String>());
      });
    }
  });

  test('every country of the app is known to the reader', () {
    for (final c in coffeeCountries) {
      expect(countryNames, contains(c.code), reason: c.name);
    }
  });

  test(
    'a wrong letter: allowed in long words, not in short ones nor when exact',
    () {
      final text = LabelText('Finca Santa Isabela');
      expect(text.has('isabel'), 1);
      expect(text.has('santaisabella'), greaterThan(0));
      expect(text.has('sant'), 1);
      expect(text.has('sent'), 0);
      expect(text.has('santaisabella', exact: true), 0);
    },
  );
}
