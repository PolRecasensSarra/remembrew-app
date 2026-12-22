import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/flavor_wheel.dart';
import 'package:remembrew/features/discover/active_filters.dart';

void main() {
  const names = {'r1': 'Nomad Coffee'};

  test('the pills come in the order of the table, whichever way they were set', () {
    final f = const CoffeeFilter().copyWith(
      minSca: 85.0,
      minAltitude: 200,
      maxAltitude: 1000,
      varieties: {'SL28', 'Bourbon'},
      decaf: false,
      specialty: true,
      composition: Composition.blend,
      bestFor: {BrewTarget.moka, BrewTarget.espresso},
      flavorCategories: {FlavorCategory.sweet, FlavorCategory.fruity},
      processes: {ProcessMethod.natural, ProcessMethod.washed},
      countries: {'KE', 'BR'},
      roasterIds: {'r1'},
    );
    expect(
      [for (final a in activeFilters(f, names)) '${a.group}:${a.label}'],
      [
        'roaster:Nomad Coffee',
        'origin:Brazil',
        'origin:Kenya',
        'process:Washed',
        'process:Natural',
        'flavour:Fruity',
        'flavour:Sweet',
        'method:Espresso',
        'method:Moka pot',
        'composition:Blend',
        'specialty:Specialty',
        'decaf:No decaf',
        'variety:Bourbon',
        'variety:SL28',
        'altitude:200 – 1,000 m',
        'sca:SCA 85+',
      ],
    );
  });

  test('varieties are ordered without caring about capitals', () {
    final pills = activeFilters(
      const CoffeeFilter(varieties: {'Bourbon Rojo', 'bourbon amarillo', 'Caturra'}),
      names,
    );
    expect([for (final a in pills) a.value], ['bourbon amarillo', 'Bourbon Rojo', 'Caturra']);
  });

  test('flags only on countries', () {
    final pills = activeFilters(const CoffeeFilter(countries: {'BR'}, decaf: true), names);
    expect(pills.first.flag, '🇧🇷');
    expect(pills.last.flag, isNull);
    expect(pills.last.label, 'Decaf');
  });

  test('the text of the altitude, with its three forms', () {
    String altitude(CoffeeFilter f) => activeFilters(f, names).single.label;
    expect(altitude(const CoffeeFilter(minAltitude: 200, maxAltitude: 1000)), '200 – 1,000 m');
    expect(altitude(const CoffeeFilter(minAltitude: 1500)), 'From 1,500 m');
    expect(altitude(const CoffeeFilter(maxAltitude: 800)), 'Up to 800 m');
    expect(altitudeText(null, null), isNull);
  });

  test('the single origin pill and the SCA with a number', () {
    final pills = activeFilters(
      const CoffeeFilter(composition: Composition.singleOrigin, minSca: 83),
      names,
    );
    expect([for (final a in pills) a.label], ['Single origin', 'SCA 83+']);
  });

  test('without takes away only that value', () {
    const f = CoffeeFilter(
      countries: {'BR', 'KE'},
      processes: {ProcessMethod.natural},
      minAltitude: 200,
      maxAltitude: 1000,
      roasterIds: {'r1'},
    );
    final pills = {for (final a in activeFilters(f, names)) '${a.group}-${a.value}': a};
    expect(pills['origin-BR']!.without.countries, {'KE'});
    expect(pills['origin-BR']!.without.processes, {ProcessMethod.natural});
    expect(pills['process-natural']!.without.processes, isEmpty);
    expect(pills['process-natural']!.without.countries, {'BR', 'KE'});
    final altitude = pills['altitude-altitude']!.without;
    expect([altitude.minAltitude, altitude.maxAltitude], [null, null]);
    expect(altitude.roasterIds, {'r1'});
    expect(pills['roaster-r1']!.without.roasterIds, isEmpty);
    expect(pills.length, 5);
  });
}
