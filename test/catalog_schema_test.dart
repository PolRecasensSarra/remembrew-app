import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/catalog/catalog_schema.g.dart' as gen;
import 'package:remembrew/domain/countries.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/flavor_wheel.dart';

import '../tool/sync_schema.dart';

/// Name and label of each value, to compare a generated enum with the app's.
List<(String, String)> _pairs<T extends Enum>(List<T> values, String Function(T) label) =>
    [for (final v in values) (v.name, label(v))];

String _catalog() => File(schemaPath).readAsStringSync();

/// A catalog.json reduced to what [renderDart] needs, with [patch] on top.
String _minimal([Map<String, Object?> patch = const {}]) => jsonEncode({
      'schemaVersion': 7,
      'enums': {
        'form': [
          {'value': 'wholeBean', 'label': "It's \$5 \\ bean"},
        ],
        'newList': [
          {'value': 'one', 'label': 'One'},
        ],
      },
      'countries': [
        {'code': 'BI', 'name': 'Burundi', 'continent': 'africa'},
      ],
      'varieties': ['Bourbon'],
      'flavorWheel': [
        {'value': 'fruity', 'label': 'Fruity', 'color': '#d9534f', 'descriptors': ['Berry']},
      ],
      'limits': {r'$comment': 'skipped', 'name': 120},
      ...patch,
    });

void main() {
  group('generated schema (tool/sync_schema.dart)', () {
    test('is up to date with schema/catalog.json '
        '(run `dart run tool/sync_schema.dart`)', () {
      final current = File(generatedPath).readAsStringSync().replaceAll('\r\n', '\n');
      expect(current, renderDart(_catalog().replaceAll('\r\n', '\n')));
    });

    test('the copy matches the version compiled into the app', () {
      final version = jsonDecode(_catalog())['schemaVersion'];
      expect(gen.catalogSchemaVersion, version);
      expect(tagOf(_catalog()), 'schema-v${gen.catalogSchemaVersion}');
    });
  });

  // Until the app switches to the generated lists (Coffee DB plan, block 15),
  // its own lists must say exactly the same as the catalog.
  group('the app lists match the catalog', () {
    test('enums: same values, same order, same labels', () {
      expect(_pairs(CoffeeForm.values, (v) => v.label), _pairs(gen.CoffeeForm.values, (v) => v.english));
      expect(_pairs(RoastLevel.values, (v) => v.label), _pairs(gen.RoastLevel.values, (v) => v.english));
      expect(_pairs(ProcessMethod.values, (v) => v.label), _pairs(gen.ProcessMethod.values, (v) => v.english));
      expect(_pairs(Species.values, (v) => v.label), _pairs(gen.Species.values, (v) => v.english));
      expect(_pairs(Composition.values, (v) => v.label), _pairs(gen.Composition.values, (v) => v.english));
      expect(_pairs(BrewTarget.values, (v) => v.label), _pairs(gen.BrewTarget.values, (v) => v.english));
    });

    test('countries: same codes, names and continents', () {
      expect(
        [for (final c in coffeeCountries) (c.code, c.name, c.continent.label)],
        [for (final c in gen.catalogCountries) (c.code, c.name, c.continent.english)],
      );
    });

    test('flavor wheel: same categories, colors and descriptors', () {
      expect(
        [for (final c in FlavorCategory.values) (c.name, c.label, c.color.toARGB32(), c.descriptors)],
        [for (final c in gen.catalogFlavorWheel) (c.value, c.label, c.color, c.descriptors)],
      );
    });

    test('the lists only the catalog has so far are filled in', () {
      expect(gen.Certification.values, isNotEmpty);
      expect(gen.DecafMethod.values.map((v) => v.name), contains('other'));
      expect(gen.catalogVarieties, contains('Gesha'));
      expect(gen.CatalogLimits.name, greaterThan(0));
    });
  });

  group('renderDart', () {
    test('escapes quotes, dollars and backslashes in labels', () {
      expect(renderDart(_minimal()), contains(r"wholeBean('It\'s \$5 \\ bean')"));
    });

    test('names known lists like the app and new ones in PascalCase', () {
      final dart = renderDart(_minimal());
      expect(dart, contains('enum CoffeeForm {'));
      expect(dart, contains('enum NewList {'));
      expect(dart, contains('const int catalogSchemaVersion = 7;'));
    });

    test('writes colors as ARGB and skips \$comment keys', () {
      final dart = renderDart(_minimal());
      expect(dart, contains('0xFFD9534F'));
      expect(dart, contains('static const int name = 120;'));
      expect(dart, isNot(contains('comment')));
    });

    test('refuses values that are not Dart identifiers', () {
      final bad = _minimal({
        'enums': {
          'form': [
            {'value': 'Whole bean', 'label': 'x'},
          ],
        },
      });
      expect(() => renderDart(bad), throwsFormatException);
    });

    test('refuses colors that are not #RRGGBB', () {
      final bad = _minimal({
        'flavorWheel': [
          {'value': 'fruity', 'label': 'Fruity', 'color': 'red', 'descriptors': <String>[]},
        ],
      });
      expect(() => renderDart(bad), throwsFormatException);
    });

    test('refuses a file without schemaVersion', () {
      expect(() => renderDart('{}'), throwsFormatException);
      expect(() => renderDart('[]'), throwsFormatException);
    });

    test('a tag must hold the version it is named after', () {
      expect(tagOf(_minimal()), 'schema-v7');
      checkTag(_minimal(), 'schema-v7');
      expect(() => checkTag(_minimal(), 'schema-v6'), throwsFormatException);
    });
  });
}
