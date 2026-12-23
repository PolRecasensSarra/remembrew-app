import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/domain/equipment.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/detail/recipes_section.dart';
import 'package:remembrew/features/equipment/equipment_edit_screen.dart';

import 'library_harness.dart';

const _question = 'What kind of equipment?';
const _section = 'HOW I BREW IT';

late CoffeeRepository _repo;

/// The page of a coffee without recipes.
Future<void> _open(WidgetTester tester, {bool equipment = false}) async {
  late int id;
  _repo = await pumpLibrary(
    tester,
    // Wide, for the letters of the tests; high, to see the whole page.
    size: const Size(500, 2400),
    seed: (r) async {
      id = await r.saveCoffee(Coffee(name: 'C'));
      if (equipment) {
        await r.saveEquipment(Equipment.fromTemplate(EquipmentType.pourOver, name: 'My V60'));
      }
    },
  );
  appRouter.go('/coffee/$id');
  await settle(tester, 12);
}

Future<void> _tapAdd(WidgetTester tester) => tester.tap(
  find.descendant(
    of: find.ancestor(of: find.text(_section), matching: find.byType(Row)).first,
    matching: find.text('Add'),
  ),
);

Future<(int, int)> _saved(WidgetTester tester) async => (await tester.runAsync(
  () async => ((await _repo.listEquipment()).length, (await _repo.listAllRecipes()).length),
))!;

void main() {
  for (final (from, tap) in <(String, Future<void> Function(WidgetTester))>[
    ('the card', (t) => t.tap(find.text('Add your equipment first'))),
    ('Add', _tapAdd),
  ]) {
    testWidgets('without equipment, $from adds it and then opens the recipe', (tester) async {
      await _open(tester);
      await tap(tester);
      await settle(tester, 12);
      expect(find.text(_question), findsOneWidget);
      await tester.tap(find.text(EquipmentType.pourOver.label));
      await settle(tester, 12);
      expect(find.byType(EquipmentEditScreen), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'Kalita');
      await tester.tap(find.text('Save'));

      // Never the form without equipment, not even for a moment.
      for (var i = 0; i < 20; i++) {
        await settle(tester, 1);
        expect(
          find.descendant(
            of: find.byType(RecipeEditor),
            matching: find.text('Add your equipment first'),
          ),
          findsNothing,
        );
      }
      expect(find.byType(EquipmentEditScreen), findsNothing);
      expect(find.text('New recipe'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(RecipeEditor), matching: find.textContaining('Kalita')),
        findsWidgets,
      );
      expect(await _saved(tester), (1, 0));
    });
  }

  testWidgets('leaving halfway goes back to the coffee, with nothing added', (tester) async {
    await _open(tester);
    await _tapAdd(tester);
    await settle(tester, 12);
    await tester.binding.handlePopRoute();
    await settle(tester, 12);
    expect(find.text(_question), findsNothing);
    expect(find.text(_section), findsOneWidget);

    await _tapAdd(tester);
    await settle(tester, 12);
    await tester.tap(find.text(EquipmentType.pourOver.label));
    await settle(tester, 12);
    await tester.binding.handlePopRoute();
    await settle(tester, 12);
    expect(find.byType(EquipmentEditScreen), findsNothing);
    expect(find.byType(RecipeEditor), findsNothing);
    expect(find.text(_section), findsOneWidget);
    expect(await _saved(tester), (0, 0));
  });

  for (final (from, tap) in <(String, Future<void> Function(WidgetTester))>[
    ('the card', (t) => t.tap(find.text('No recipes yet'))),
    ('Add', _tapAdd),
  ]) {
    testWidgets('with equipment, $from opens the recipe', (tester) async {
      await _open(tester, equipment: true);
      await tap(tester);
      await settle(tester, 12);
      expect(find.text(_question), findsNothing);
      expect(find.byType(RecipeEditor), findsOneWidget);
    });
  }
}
