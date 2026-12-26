import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:brewari/domain/equipment.dart';
import 'package:brewari/features/equipment/equipment_edit_screen.dart';

void main() {
  group('EquipmentParam.format', () {
    test('empty values show a dash', () {
      final p = EquipmentParam(key: 'k', label: 'L', kind: ParamKind.text);
      expect(p.format(null), '–');
      expect(p.format(''), '–');
    });

    test('levels show value over max', () {
      final p = EquipmentParam(key: 't', label: 'T', kind: ParamKind.level, max: 3);
      expect(p.format(2), '2/3');
      expect(p.format(2.0), '2/3');
      // Max falls back to 3 for levels.
      expect(EquipmentParam(key: 'x', label: 'X', kind: ParamKind.level).format(1), '1/3');
    });

    test('numbers carry their unit and drop trailing zeros', () {
      final p = EquipmentParam(key: 'd', label: 'Dose', kind: ParamKind.number, unit: 'g');
      expect(p.format(18), '18 g');
      expect(p.format(18.0), '18 g');
      expect(p.format(15.5), '15.5 g');
      expect(EquipmentParam(key: 'n', label: 'N', kind: ParamKind.number).format(4), '4');
      expect(EquipmentParam(key: 'n', label: 'N', kind: ParamKind.number, unit: '').format(4),
          '4');
    });

    test('grind keeps one decimal and formats without trailing zeros', () {
      final p = magnificaStartPreset().param('grind')!..step = 0.5;
      expect(p.format(2.5), '2.5');
      expect(p.format(3), '3');
      expect(p.format(3.0), '3');
      expect(p.format('fine'), 'fine');
    });

    test('text and choices are shown as is', () {
      expect(EquipmentParam(key: 'c', label: 'C', kind: ParamKind.choice).format('Oat'), 'Oat');
      expect(EquipmentParam(key: 't', label: 'T', kind: ParamKind.text).format('Swirl'), 'Swirl');
    });
  });

  group('EquipmentParam', () {
    test('effective range falls back per kind', () {
      expect(EquipmentParam(key: 'a', label: 'A', kind: ParamKind.level).effectiveMax, 3);
      expect(EquipmentParam(key: 'a', label: 'A', kind: ParamKind.grind).effectiveMax, 10);
      expect(EquipmentParam(key: 'a', label: 'A', kind: ParamKind.grind).effectiveMin, 1);
      expect(EquipmentParam(key: 'a', label: 'A', kind: ParamKind.grind, min: 0).effectiveMin, 0);
    });

    test('JSON round trip keeps every field', () {
      final p = EquipmentParam(
          key: 'milk', label: 'Milk', kind: ParamKind.choice, min: 1, max: 5, step: 0.5,
          unit: 'ml', options: ['Whole', 'Oat']);
      final back = EquipmentParam.fromJson(p.toJson());
      expect(back.key, 'milk');
      expect(back.label, 'Milk');
      expect(back.kind, ParamKind.choice);
      expect([back.min, back.max, back.step, back.unit], [1, 5, 0.5, 'ml']);
      expect(back.options, ['Whole', 'Oat']);
    });

    test('unknown kinds read as text; missing label is empty', () {
      final p = EquipmentParam.fromJson({'key': 'x', 'kind': 'hologram'});
      expect(p.kind, ParamKind.text);
      expect(p.label, '');
      expect(p.options, isEmpty);
    });

    test('copy is independent', () {
      final p = EquipmentParam(key: 'c', label: 'C', kind: ParamKind.choice, options: ['A']);
      final c = p.copy()..options.add('B');
      expect(p.options, ['A']);
      expect(c.options, ['A', 'B']);
    });
  });

  group('Equipment', () {
    test('row round trip keeps params, drinks and defaults', () {
      final e = Equipment.fromTemplate(EquipmentType.pourOver, name: ' V60 ')
        ..id = 4
        ..grinder = 'Comandante'
        ..notes = 'Paper filter'
        ..position = 2;
      final back = Equipment.fromRow(e.toRow());
      expect(back.id, 4);
      expect(back.name, 'V60');
      expect(back.type, EquipmentType.pourOver);
      expect(back.grinder, 'Comandante');
      expect(back.notes, 'Paper filter');
      expect(back.position, 2);
      expect(back.params.map((p) => p.key), e.params.map((p) => p.key));
      expect(back.drinks, ['Filter']);
      expect(back.drinkVolumes, e.drinkVolumes);
    });

    test('unknown type and missing JSON read safely', () {
      final e = Equipment.fromRow({'name': 'Mystery', 'type': 'siphon'});
      expect(e.type, EquipmentType.other);
      expect(e.params, isEmpty);
      expect(e.drinks, isEmpty);
      expect(e.drinkVolumes, isEmpty);
      expect(e.position, 0);
    });

    test('drink volumes survive a row round trip', () {
      final e = magnificaStartPreset()..drinkVolumes = {'Espresso': 37.5};
      expect(Equipment.fromRow(e.toRow()).drinkVolumes, {'Espresso': 37.5});
    });

    test('old rows with every default per drink keep only the volume', () {
      final row = magnificaStartPreset().toRow()
        ..['defaults_json'] = jsonEncode({
          'Espresso': {'temperature': 2, 'volume': 45},
          'Long': {'temperature': 2},
          'Bad': {'volume': 'x'},
        });
      expect(Equipment.fromRow(row).drinkVolumes, {'Espresso': 45});
      final noVolume = Equipment.fromTemplate(EquipmentType.espressoMachine).toRow()
        ..['defaults_json'] = jsonEncode({'Espresso': {'dose': 18}});
      expect(Equipment.fromRow(noVolume).drinkVolumes, isEmpty);
    });

    test('volumeParam: the volume setting, else a number in ml', () {
      expect(magnificaStartPreset().volumeParam!.key, 'volume');
      final e = Equipment.fromTemplate(EquipmentType.espressoMachine);
      expect(e.volumeParam, isNull);
      e.params.add(EquipmentParam(key: 'p1', label: 'Cup', kind: ParamKind.number, unit: 'ml'));
      expect(e.volumeParam!.key, 'p1');
    });

    test('param looks up by key', () {
      final e = magnificaStartPreset(grindMax: 7);
      expect(e.param('grind')!.max, 7);
      expect(e.param('nope'), isNull);
    });

    test('templates are not shared between pieces of equipment', () {
      final a = Equipment.fromTemplate(EquipmentType.espressoMachine);
      final b = Equipment.fromTemplate(EquipmentType.espressoMachine);
      a.params.first.label = 'Changed';
      a.drinkVolumes['Espresso'] = 20;
      a.drinks.add('Cortado');
      expect(b.params.first.label, 'Dose');
      expect(b.drinkVolumes, isEmpty);
      expect(b.drinks, ['Espresso', 'Ristretto', 'Lungo']);
      expect(a.name, '');
    });

    test('copy is deep', () {
      final a = magnificaStartPreset();
      final b = a.copy()..drinks.clear();
      b.params.first.label = 'X';
      expect(a.drinks, isNotEmpty);
      expect(a.params.first.label, 'Temperature');
    });

    test('only super-automatics have a built-in grinder', () {
      for (final t in EquipmentType.values) {
        expect(t.usesExternalGrinder, t != EquipmentType.superAutomatic);
      }
    });
  });

  group('templates and defaults', () {
    test('templates carry standard starting values; grind is never prefilled', () {
      final e = Equipment.fromTemplate(EquipmentType.espressoMachine, name: 'Gaggia');
      expect(recipeStartValues(e, 'Espresso'),
          {'dose': 18, 'yield': 36, 'time': 28, 'water_temp': 93});
      final v60 = Equipment.fromTemplate(EquipmentType.pourOver, name: 'V60');
      expect(recipeStartValues(v60, 'Filter')['water'], 250);
      for (final t in EquipmentType.values) {
        for (final d in templateFor(t).defaults.values) {
          expect(d.containsKey('grind'), isFalse);
        }
      }
      expect(magnificaStartPreset().drinkVolumes['Espresso'], 40);
    });

    test('every template is consistent: unique keys, defaults only for its drinks and params',
        () {
      for (final t in EquipmentType.values) {
        final tpl = templateFor(t);
        final keys = tpl.params.map((p) => p.key).toList();
        expect(keys.toSet().length, keys.length, reason: '$t has duplicate keys');
        expect(tpl.drinks, containsAll(tpl.defaults.keys), reason: '$t');
        for (final d in tpl.defaults.values) {
          expect(keys, containsAll(d.keys), reason: '$t');
        }
      }
    });

    test('magnifica defaults match its drinks and params', () {
      final m = magnificaStartPreset();
      expect(m.drinks.toSet(), magnificaDefaults.keys.toSet());
      for (final d in magnificaDefaults.values) {
        for (final k in d.keys) {
          expect(m.param(k), isNotNull, reason: k);
        }
      }
    });

    test('standardDefaultsFor: Magnifica values for the Magnifica', () {
      final m = magnificaStartPreset()..drinkVolumes = {};
      expect(standardDefaultsFor(m), magnificaDefaults);
    });

    test('standardDefaultsFor: template values only for drinks and params it has', () {
      final e = Equipment.fromTemplate(EquipmentType.espressoMachine)
        ..drinks = ['Espresso', 'Cortado'];
      e.params.removeWhere((p) => p.key == 'time');
      expect(standardDefaultsFor(e), {
        'Espresso': {'dose': 18, 'yield': 36, 'water_temp': 93},
      });
    });

    test('standardDefaultsFor: a super-automatic with other drinks uses its template', () {
      final e = Equipment.fromTemplate(EquipmentType.superAutomatic);
      expect(standardDefaultsFor(e)['Lungo'], {'temperature': 2, 'strength': 2, 'volume': 90});
    });

    test('recipeStartValues: standard values with the drink volume of this equipment', () {
      final m = magnificaStartPreset()..drinkVolumes['Long'] = 110;
      expect(recipeStartValues(m, 'Long'), {'temperature': 2, 'strength': 2, 'volume': 110});
      m.drinkVolumes.remove('Long');
      expect(recipeStartValues(m, 'Long'), {'temperature': 2, 'strength': 2, 'volume': 90});
      m
        ..drinks.add('Cortado')
        ..drinkVolumes['Cortado'] = 60;
      expect(recipeStartValues(m, 'Cortado'), {'volume': 60});
      expect(recipeStartValues(m, 'Unknown'), isEmpty);
      final press = Equipment.fromTemplate(EquipmentType.immersion)..drinkVolumes['Regular'] = 300;
      expect(recipeStartValues(press, 'Regular'),
          {'dose': 20, 'water': 300, 'water_temp': 94, 'steep_time': 240});
    });

    test('"other" equipment has no defaults', () {
      expect(standardDefaultsFor(Equipment.fromTemplate(EquipmentType.other)), isEmpty);
    });

    test('new param keys are unique', () async {
      final a = newParamKey();
      await Future<void>.delayed(const Duration(milliseconds: 1));
      final b = newParamKey();
      expect(a, isNot(b));
      expect(a, startsWith('p'));
    });
  });

  group('Recipe', () {
    test('title adds the variant name when there is one', () {
      expect(Recipe(coffeeId: 1, equipmentId: 1, drink: 'Espresso').title, 'Espresso');
      expect(Recipe(coffeeId: 1, equipmentId: 1, drink: 'Espresso', name: '  ').title,
          'Espresso');
      expect(Recipe(coffeeId: 1, equipmentId: 1, drink: 'Espresso', name: ' Short ').title,
          'Espresso · Short');
    });

    test('row round trip', () {
      final r = Recipe(
        id: 3,
        coffeeId: 1,
        equipmentId: 2,
        drink: 'Filter',
        name: 'Iced',
        values: {'dose': 15.5, 'water': 250, 'note': 'x'},
        notes: 'Over ice',
        rating: 4.5,
        isFavorite: true,
        updatedAt: DateTime(2026, 1, 2),
      );
      final back = Recipe.fromRow(r.toRow());
      expect(back.id, 3);
      expect([back.coffeeId, back.equipmentId], [1, 2]);
      expect(back.drink, 'Filter');
      expect(back.name, 'Iced');
      expect(back.values, {'dose': 15.5, 'water': 250, 'note': 'x'});
      expect(back.notes, 'Over ice');
      expect(back.rating, 4.5);
      expect(back.isFavorite, isTrue);
      expect(back.updatedAt, DateTime(2026, 1, 2));
    });

    test('copy is independent', () {
      final r = Recipe(coffeeId: 1, equipmentId: 1, drink: 'E', values: {'grind': 4});
      final c = r.copy()..values['grind'] = 5;
      expect(r.values['grind'], 4);
      expect(c.values['grind'], 5);
    });
  });

  group('describeParam', () {
    test('describes every kind', () {
      expect(describeParam(EquipmentParam(key: 'a', label: 'A', kind: ParamKind.level, max: 5)),
          'Level 1–5');
      expect(
          describeParam(
              EquipmentParam(key: 'a', label: 'A', kind: ParamKind.grind, min: 0, max: 40)),
          'Grind 0–40');
      expect(
          describeParam(EquipmentParam(key: 'a', label: 'A', kind: ParamKind.number, unit: 'g')),
          'Number in g');
      expect(describeParam(EquipmentParam(key: 'a', label: 'A', kind: ParamKind.number)),
          'Number');
      expect(describeParam(EquipmentParam(key: 'a', label: 'A', kind: ParamKind.text)), 'Text');
      expect(describeParam(EquipmentParam(key: 'a', label: 'A', kind: ParamKind.choice)),
          'Options (none yet)');
      expect(
          describeParam(EquipmentParam(
              key: 'a', label: 'A', kind: ParamKind.choice, options: ['Whole', 'Oat'])),
          'Options: Whole, Oat');
    });
  });
}
