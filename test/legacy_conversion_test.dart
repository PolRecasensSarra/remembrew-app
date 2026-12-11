import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/legacy_migration.dart';
import 'package:remembrew/domain/uuid_v7.dart';
import 'package:remembrew/domain/varieties.dart';

void main() {
  group('splitVarieties', () {
    test('splits on every separator', () {
      expect(splitVarieties('Bourbon / Typica'), ['Bourbon', 'Typica']);
      expect(splitVarieties('SL28, SL34; Ruiru 11 | Batian + Catuai & Geisha'),
          ['SL28', 'SL34', 'Ruiru 11', 'Batian', 'Catuai', 'Geisha']);
      expect(splitVarieties('Caturra\nCastillo\r\nTypica'), ['Caturra', 'Castillo', 'Typica']);
    });

    test('splits on the loose words y / and, in any case', () {
      expect(splitVarieties('Caturra y Castillo'), ['Caturra', 'Castillo']);
      expect(splitVarieties('SL28 and SL34'), ['SL28', 'SL34']);
      expect(splitVarieties('SL28 AND SL34 Y Ruiru 11'), ['SL28', 'SL34', 'Ruiru 11']);
      // Only as whole words: a name that contains them stays whole.
      expect(splitVarieties('Sandy Yandex'), ['Sandy Yandex']);
    });

    test('trims, drops empty parts and repeats (ignoring case)', () {
      expect(splitVarieties('  Caturra ,, caturra , ; Castillo  '), ['Caturra', 'Castillo']);
    });

    test('nothing to split is one variety; empty is none', () {
      expect(splitVarieties('Heirloom'), ['Heirloom']);
      expect(splitVarieties('Some local mix'), ['Some local mix']);
      expect(splitVarieties(null), isEmpty);
      expect(splitVarieties('   '), isEmpty);
      // Only separators: the whole text is kept as one variety.
      expect(splitVarieties(' , ; '), [', ;']);
    });

    test('at most 10 varieties of 60 characters', () {
      expect(splitVarieties(List.generate(15, (i) => 'V$i').join(', ')), hasLength(10));
      final long = 'x' * 100;
      expect(splitVarieties(long).single, hasLength(60));
    });

    test('known varieties take the spelling of the list', () {
      expect(splitVarieties('bourbon, CATURRA, My own'), ['Bourbon', 'Caturra', 'My own']);
      expect(canonicalVariety('gesha'), 'Gesha');
      expect(canonicalVariety('Unlisted'), 'Unlisted');
    });

    test('mergeVarieties adds the missing ones after the first list', () {
      expect(mergeVarieties(['Caturra'], ['caturra', 'Bourbon']), ['Caturra', 'Bourbon']);
      expect(mergeVarieties([], ['A']), ['A']);
      expect(mergeVarieties(List.generate(10, (i) => 'V$i'), ['Z']), hasLength(10));
    });
  });

  group('convertV9Coffee', () {
    Map<String, Object?> coffee({Map<String, Object?> extra = const {}}) => {
          'id': 4,
          'name': 'Old',
          'form': 'ground',
          'barcode': ' 8410 ',
          'composition': 'singleOrigin',
          'created_at': 1700000000000,
          'updated_at': 1700000001000,
          ...extra,
        };

    List<String> varietiesOf(Map<String, Object?> origin) =>
        (jsonDecode(origin['varieties'] as String) as List).cast<String>();

    test('the format takes the form and barcode of the coffee', () {
      final c = convertV9Coffee(coffee(), [], []);
      expect(c.package, {'form': 'ground', 'weight_g': null, 'barcode': '8410', 'position': 0});
      expect(c.coffee['id'], 4);
      expect(c.coffee['name'], 'Old');
      expect(c.coffee.containsKey('barcode'), isFalse);
      expect(c.coffee.containsKey('form'), isFalse);
      expect(c.origins, isEmpty);
    });

    test('a new uuid v7 (or the one it has), personal status and the new flags', () {
      final c = convertV9Coffee(coffee(), [], []);
      expect(isUuidV7(c.coffee['uuid'] as String), isTrue);
      expect(c.coffee['catalog_status'], 'personal');
      expect([c.coffee['limited_edition'], c.coffee['discontinued'],
          c.coffee['catalog_notice_shown']], [0, 0, 0]);
      final kept = convertV9Coffee(
          coffee(extra: {'uuid': '01900000-0000-7000-8000-000000000001',
              'catalog_status': 'verified'}),
          [], []);
      expect(kept.coffee['uuid'], '01900000-0000-7000-8000-000000000001');
      expect(kept.coffee['catalog_status'], 'verified');
      // Two coffees never share one.
      expect(convertV9Coffee(coffee(), [], []).coffee['uuid'], isNot(c.coffee['uuid']));
    });

    test('the removed columns are gone, the others are kept', () {
      final c = convertV9Coffee(
          coffee(extra: {
            'process': 'washed', 'producer': 'X', 'harvest': '2025', 'altitude_min': 1,
            'altitude_max': 2, 'varieties': 'A', 'rating': 4.5, 'photo_path': '/p.jpg',
            'roaster': 'Nomad', 'not_a_column': 1,
          }),
          [{'id': 1, 'coffee_id': 4, 'country_code': 'CO', 'position': 0}], []);
      for (final gone in ['process', 'producer', 'harvest', 'altitude_min', 'altitude_max',
          'varieties', 'not_a_column']) {
        expect(c.coffee.containsKey(gone), isFalse, reason: gone);
      }
      expect([c.coffee['rating'], c.coffee['photo_path'], c.coffee['roaster']],
          [4.5, '/p.jpg', 'Nomad']);
    });

    test('the weight comes from the latest purchase that has one', () {
      int? weight(List<Map<String, Object?>> purchases) =>
          convertV9Coffee(coffee(), [], purchases).package['weight_g'] as int?;
      expect(weight([]), isNull);
      expect(weight([{'id': 1, 'date': 5, 'weight_g': null}]), isNull);
      expect(weight([
        {'id': 1, 'date': 10, 'weight_g': 250},
        {'id': 2, 'date': 30, 'weight_g': 1000},
        {'id': 3, 'date': 20, 'weight_g': 500},
        {'id': 4, 'date': 40, 'weight_g': null},
      ]), 1000);
      // Same date: the one logged last.
      expect(weight([
        {'id': 7, 'date': 10, 'weight_g': 250},
        {'id': 9, 'date': 10, 'weight_g': 500},
        {'id': 8, 'date': 10, 'weight_g': 750},
      ]), 500);
    });

    test('without components but with details: one component without a country', () {
      final c = convertV9Coffee(
          coffee(extra: {
            'process': 'natural', 'producer': 'Coop', 'harvest': '2025', 'altitude_min': 1700,
            'altitude_max': 1900, 'varieties': 'Bourbon y Caturra',
          }),
          [], []);
      final o = c.origins.single;
      expect(o['country_code'], isNull);
      expect([o['producer'], o['harvest'], o['altitude_min'], o['altitude_max'], o['process'],
          o['position']], ['Coop', '2025', 1700, 1900, 'natural', 0]);
      expect(varietiesOf(o), ['Bourbon', 'Caturra']);
    });

    test('without components and without details: nothing is invented', () {
      expect(convertV9Coffee(coffee(), [], []).origins, isEmpty);
      expect(
          convertV9Coffee(coffee(extra: {'producer': '  ', 'varieties': ''}), [], []).origins,
          isEmpty);
    });

    test('components without details take the values of the coffee, the first one the farm',
        () {
      final c = convertV9Coffee(
          coffee(extra: {
            'process': 'honey', 'producer': 'Coop', 'harvest': '2025', 'altitude_min': 1500,
            'altitude_max': 1600, 'varieties': 'SL28',
          }),
          [
            {'id': 2, 'coffee_id': 4, 'country_code': 'ET', 'position': 1},
            {'id': 1, 'coffee_id': 4, 'country_code': 'KE', 'position': 0},
          ],
          []);
      // In order of position.
      expect(c.origins.map((o) => o['country_code']), ['KE', 'ET']);
      final first = c.origins.first, last = c.origins.last;
      expect([first['producer'], first['harvest'], first['altitude_min'], first['altitude_max']],
          ['Coop', '2025', 1500, 1600]);
      expect(varietiesOf(first), ['SL28']);
      expect([last['producer'], last['harvest'], last['altitude_min']], [null, null, null]);
      expect(varietiesOf(last), isEmpty);
      // The process described the whole coffee: every component takes it.
      expect(c.origins.map((o) => o['process']), ['honey', 'honey']);
    });

    test('components that clash keep their own values; varieties are joined', () {
      final c = convertV9Coffee(
          coffee(extra: {
            'process': 'honey', 'producer': 'Coffee farm', 'harvest': '2020',
            'altitude_min': 1000, 'altitude_max': 1100, 'varieties': 'Caturra, Castillo',
          }),
          [
            {
              'id': 1, 'coffee_id': 4, 'country_code': 'CO', 'position': 0,
              'producer': 'Own farm', 'harvest': '2025', 'altitude_min': 1800,
              'altitude_max': 1900, 'varieties': 'Bourbon, caturra', 'process': 'washed',
            },
            {'id': 2, 'coffee_id': 4, 'country_code': 'BR', 'position': 1, 'process': 'natural'},
          ],
          []);
      final first = c.origins.first;
      expect([first['producer'], first['harvest'], first['altitude_min'], first['altitude_max'],
          first['process']], ['Own farm', '2025', 1800, 1900, 'washed']);
      expect(varietiesOf(first), ['Bourbon', 'Caturra', 'Castillo']);
      expect(c.origins.last['process'], 'natural');
      // No third component is invented to hold the clashing values.
      expect(c.origins, hasLength(2));
    });

    test('a component with its own details is kept and its varieties become a list', () {
      final c = convertV9Coffee(
          coffee(),
          [
            {
              'id': 1, 'coffee_id': 4, 'country_code': 'CO', 'region': 'Huila', 'percent': 60,
              'position': 0, 'varieties': 'bourbon / Typica',
            },
          ],
          []);
      final o = c.origins.single;
      expect([o['country_code'], o['region'], o['percent']], ['CO', 'Huila', 60]);
      expect(varietiesOf(o), ['Bourbon', 'Typica']);
    });

    test('components that are empty and a coffee that is too', () {
      final c = convertV9Coffee(
          coffee(), [{'id': 1, 'coffee_id': 4, 'country_code': 'CO', 'position': 0}], []);
      expect(c.origins.single['producer'], isNull);
      expect(varietiesOf(c.origins.single), isEmpty);
    });

    test('a backup row with little in it still converts', () {
      final c = convertV9Coffee({'id': 1, 'name': 'Bare'}, [], []);
      expect(c.package['form'], 'wholeBean');
      expect(c.coffee['composition'], 'singleOrigin');
      expect(c.coffee['created_at'], 0);
    });
  });
}
