import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/detail/purchase_sheet.dart';

import 'library_harness.dart';

late CoffeeRepository _repo;
late int _id;

/// The bag form of a coffee sold in [weights], or of its bag of [bagWeight].
Future<void> _open(
  WidgetTester tester, {
  List<int?> weights = const [],
  int? bagWeight,
  bool edit = false,
  Size size = const Size(360, 1400),
  double textScale = 1,
}) async {
  Purchase? bag;
  _repo = await pumpLibrary(
    tester,
    size: size,
    textScale: textScale,
    seed: (r) async {
      _id = await r.saveCoffee(
        Coffee(
          name: 'C',
          packages: [
            for (final (i, w) in weights.indexed)
              CoffeePackage(form: CoffeeForm.values[i % 2], weightG: w),
          ],
        ),
      );
      if (bagWeight != null) await r.savePurchase(Purchase(coffeeId: _id, weightG: bagWeight));
      bag = (await r.getDetail(_id))!.purchases.firstOrNull;
    },
  );
  // Nothing has read the coffee yet, as when it is opened from the Wishlist.
  unawaited(
    showPurchaseSheet(
      tester.element(find.byType(NavigationBar)),
      coffeeId: _id,
      existing: edit ? bag : null,
    ),
  );
  await settle(tester, 12);
}

/// The sizes offered, in order; the marked one between brackets.
List<String> _sizes(WidgetTester tester) => [
  for (final chip in tester.widgetList<ChoiceChip>(find.byType(ChoiceChip)))
    if ((chip.label as Text).data! case final label
        when RegExp(r'^\d+ k?g$').hasMatch(label) || label == 'Other')
      chip.selected ? '[$label]' : label,
];

final _field = find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.suffixText == 'g',
);

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.widgetWithText(ChoiceChip, text));
  await tester.pump();
}

void main() {
  testWidgets('the sizes of the roaster, from all its formats, once and in order', (tester) async {
    await _open(tester, weights: [1000, 250, 250, null]);
    expect(_sizes(tester), ['250 g', '1 kg', 'Other']);
    await _tap(tester, '1 kg');
    expect(_sizes(tester), ['250 g', '[1 kg]', 'Other']);
    await tester.tap(find.text('Save bag'));
    await settle(tester, 12);
    final bag = (await tester.runAsync(() => _repo.getDetail(_id)))!.purchases.single;
    expect(bag.weightG, 1000);
  });

  testWidgets('the usual ones when the roaster does not say', (tester) async {
    await _open(tester, weights: [null]);
    expect(_sizes(tester), ['100 g', '250 g', '340 g', '500 g', '1 kg', 'Other']);
  });

  testWidgets('1,500 g is not 1 kg', (tester) async {
    await _open(tester, weights: [1500, 2000]);
    expect(_sizes(tester), ['1500 g', '2 kg', 'Other']);
  });

  testWidgets('an old bag of another weight shows in Other', (tester) async {
    await _open(tester, weights: [250], bagWeight: 340, edit: true);
    expect(find.text('Edit bag'), findsOneWidget);
    expect(_sizes(tester), ['250 g', '[Other]']);
    expect(tester.widget<TextField>(_field).controller!.text, '340');

    // Emptying it, or typing one of the sizes, does not take the field away.
    for (final text in ['', '250', '400']) {
      await tester.enterText(_field, text);
      await tester.pump();
      expect(_field, findsOneWidget, reason: text);
      expect(_sizes(tester), ['250 g', '[Other]'], reason: text);
    }
    await _tap(tester, '250 g');
    expect(_field, findsNothing);
    expect(_sizes(tester), ['[250 g]', 'Other']);
  });

  testWidgets('touching Other again leaves no weight', (tester) async {
    await _open(tester, weights: [250]);
    await _tap(tester, 'Other');
    await tester.enterText(_field, '300');
    await tester.pump();
    await _tap(tester, 'Other');
    expect(_sizes(tester), ['250 g', 'Other']);
    await tester.tap(find.text('Save bag'));
    await settle(tester, 12);
    expect((await tester.runAsync(() => _repo.getDetail(_id)))!.purchases.single.weightG, isNull);
  });
}
