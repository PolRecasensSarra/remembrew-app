import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/compare/compare_picker.dart';
import 'package:remembrew/features/compare/compare_screen.dart';

import 'library_harness.dart';

Future<void> _three(CoffeeRepository repo) async {
  for (final c in await repo.search(const CoffeeFilter())) {
    await repo.deleteCoffee(c.coffee.id!);
  }
  for (final (name, rating) in [('Alpha', 4.0), ('Bravo', 3.5), ('Charlie', 5.0)]) {
    await repo.saveCoffee(Coffee(name: name, roaster: 'Nomad')..rating = rating);
  }
}

void main() {
  testWidgets('from a sheet to the comparison, changing a side, and back', (tester) async {
    await pumpLibrary(
      tester,
      seed: _three,
      filter: const CoffeeFilter(shelf: ShelfView.library),
    );
    await tester.tap(find.text('Alpha'));
    await settle(tester);
    await tester.tap(find.text('Compare'));
    await settle(tester);
    final picker = find.byType(ComparePicker);
    Finder inPicker(String text) => find.descendant(of: picker, matching: find.text(text));
    expect(inPicker('Alpha'), findsNothing);
    expect(inPicker('Bravo'), findsOneWidget);

    await tester.tap(inPicker('Bravo'));
    await settle(tester, 12);
    final page = find.byType(CompareScreen);
    Finder onPage(String text) => find.descendant(of: page, matching: find.text(text));
    expect(picker, findsNothing);
    expect(onPage('3.5'), findsOneWidget);

    await tester.tap(onPage('Change').first);
    await settle(tester);
    expect(inPicker('Alpha'), findsNothing);
    expect(inPicker('Bravo'), findsNothing);
    await tester.enterText(find.byType(TextField), 'char');
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);
    await tester.tap(inPicker('Charlie'));
    await settle(tester, 12);
    expect(onPage('5.0'), findsOneWidget);
    expect(onPage('4.0'), findsNothing);

    await tester.tap(find.byTooltip('Back'));
    await settle(tester, 12);
    expect(page, findsNothing);
    expect(find.text('Compare'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
