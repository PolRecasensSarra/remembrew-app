import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/detail/coffee_sheet_sections.dart';

void main() {
  CoffeePackage bean(int? g) => CoffeePackage(weightG: g);
  CoffeePackage ground(int? g) => CoffeePackage(form: CoffeeForm.ground, weightG: g);

  Future<void> pump(WidgetTester tester, List<CoffeePackage> packages) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: CoffeeDetailsSection(coffee: Coffee(name: 'A', packages: packages)),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
  }

  Finder text(String t) => find.text(t.replaceAll(' g', '\u00a0g').replaceAll(' kg', '\u00a0kg')
      .replaceAll(' ·', '\u00a0·'));

  testWidgets('one form that fits: only the weights, on the right of the label', (tester) async {
    await pump(tester, [bean(250), bean(250), bean(null)]);
    expect(text('250 g'), findsOneWidget);
    expect(find.text('Whole bean'), findsNothing);
    expect(tester.getTopLeft(text('250 g')).dx,
        greaterThan(tester.getTopRight(find.text('Formats')).dx));
  });

  testWidgets('one form that does not fit: below the label', (tester) async {
    await pump(tester, [for (final g in [100, 200, 250, 340, 500, 1000, 2000]) bean(g)]);
    final weights = text('100 g · 200 g · 250 g · 340 g · 500 g · 1 kg · 2 kg');
    expect(tester.getTopLeft(weights).dy,
        greaterThan(tester.getBottomLeft(find.text('Formats')).dy));
    expect(tester.getTopLeft(weights).dx, tester.getTopLeft(find.text('Formats')).dx);
  });

  testWidgets('one form without weights: the form', (tester) async {
    await pump(tester, [ground(null)]);
    expect(find.text('Ground'), findsOneWidget);
  });

  testWidgets('two forms: each under its name, in the order they appear', (tester) async {
    await pump(tester, [ground(null), bean(250), bean(1000)]);
    expect(text('250 g · 1 kg'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Ground')).dy,
        lessThan(tester.getTopLeft(find.text('Whole bean')).dy));
  });

  testWidgets('neither formats nor website: no Information section', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CoffeeDetailsSection(coffee: Coffee(name: 'Bare')..packages = []),
    ));
    expect(find.byType(Card), findsNothing);
    expect(find.text('INFORMATION'), findsNothing);
  });

  testWidgets('many formats do not overflow', (tester) async {
    const weights = [100, 200, 250, 340, 500, 1000, 2000, 3000];
    await pump(tester, [for (final g in weights) bean(g), for (final g in weights) ground(g)]);
  });
}
