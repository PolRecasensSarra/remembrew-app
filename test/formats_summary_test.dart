import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/detail/coffee_sheet_sections.dart';

void main() {
  CoffeePackage bean(int? g) => CoffeePackage(weightG: g);
  CoffeePackage ground(int? g) => CoffeePackage(form: CoffeeForm.ground, weightG: g);

  test('one form: only the weights, or the form without them', () {
    expect(formatsSummary([bean(250), bean(1000), bean(3000)]), ['250 g · 1 kg · 3 kg']);
    expect(formatsSummary([ground(250)]), ['250 g']);
    expect(formatsSummary([bean(null)]), ['Whole bean']);
    expect(formatsSummary([bean(null), bean(250)]), ['250 g']);
  });

  test('two forms: one line each, in the order they appear', () {
    expect(formatsSummary([bean(250), ground(250), bean(1000)]),
        ['Whole bean · 250 g, 1 kg', 'Ground · 250 g']);
    expect(formatsSummary([ground(null), bean(250)]), ['Ground', 'Whole bean · 250 g']);
  });

  testWidgets('neither formats nor website: no Information section', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CoffeeDetailsSection(coffee: Coffee(name: 'Bare')..packages = []),
    ));
    expect(find.byType(Card), findsNothing);
    expect(find.text('INFORMATION'), findsNothing);
  });

  test('repeated weights are said once', () {
    expect(formatsSummary([bean(250), bean(250), bean(1000)]), ['250 g · 1 kg']);
  });
}
