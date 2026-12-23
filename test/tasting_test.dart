import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/common/filter_menu.dart';
import 'package:remembrew/features/common/widgets.dart';
import 'package:remembrew/features/detail/tasting_screen.dart';

import 'library_harness.dart';

/// Opens "My tasting" of [coffee]; gives a function that saves and reads it.
Future<Future<Coffee> Function()> _open(
  WidgetTester tester,
  Coffee coffee, {
  Size size = const Size(360, 1400),
  double textScale = 1,
}) async {
  late int id;
  final CoffeeRepository repo = await pumpLibrary(
    tester,
    size: size,
    textScale: textScale,
    seed: (r) async => id = await r.saveCoffee(coffee),
  );
  final saved = (await tester.runAsync(() => repo.getCoffee(id)))!;
  unawaited(showTastingEditor(tester.element(find.byType(NavigationBar)), saved));
  await settle(tester);
  return () async {
    await tester.tap(find.text('Save'));
    await settle(tester, 15);
    expect(find.byType(TastingEditor), findsNothing);
    return (await tester.runAsync(() => repo.getCoffee(id)))!;
  };
}

Finder _pill(String label) => find.widgetWithText(FilterPill, label);
bool _marked(WidgetTester tester, String label) => tester.widget<FilterPill>(_pill(label)).selected;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump();
}

void main() {
  testWidgets('the notes of the roaster are offered unmarked; touching one keeps it', (
    tester,
  ) async {
    final save = await _open(
      tester,
      Coffee(name: 'C', roasterNotes: ['Caramel', 'Almond'], flavorTags: ['caramel', 'Berry']),
    );
    // One that is in both shows once, marked.
    expect(find.byType(FilterPill), findsNWidgets(3 + 2)); // and Yes, No
    expect(_marked(tester, 'Caramel'), isTrue);
    expect(_marked(tester, 'Berry'), isTrue);
    expect(_marked(tester, 'Almond'), isFalse);
    expect(find.text('Other flavours'), findsOneWidget);

    await _tap(tester, _pill('Almond'));
    await _tap(tester, _pill('Berry'));
    // Unmarked, it is still there to touch again.
    expect(_pill('Berry'), findsOneWidget);
    expect(_marked(tester, 'Berry'), isFalse);
    final c = await save();
    expect(c.flavorTags, ['caramel', 'Almond']);
    expect(c.roasterNotes, ['Caramel', 'Almond']);
  });

  testWidgets('without notes of the roaster, the button adds flavours; aromas have their own', (
    tester,
  ) async {
    final save = await _open(tester, Coffee(name: 'C', aromaTags: ['Rose']));
    expect(find.text('Add flavours'), findsOneWidget);
    expect(find.text('Other flavours'), findsNothing);
    expect(_marked(tester, 'Rose'), isTrue);

    await _tap(tester, find.text('Add flavours'));
    await settle(tester, 12);
    await _tap(tester, find.widgetWithText(FilterChip, 'Berry'));
    await tester.tap(find.text('Done (1)'));
    await settle(tester, 12);
    expect(_marked(tester, 'Berry'), isTrue);

    await _tap(tester, find.text('Add aromas'));
    await settle(tester, 12);
    expect(find.text('Aromas'), findsOneWidget);
    await _tap(tester, find.widgetWithText(FilterChip, 'Blackberry'));
    await tester.tap(find.text('Done (2)'));
    await settle(tester, 12);
    final c = await save();
    expect(c.flavorTags, ['Berry']);
    expect(c.aromaTags, ['Rose', 'Blackberry']);
  });

  testWidgets('the five steps: set, change and clear', (tester) async {
    final save = await _open(tester, Coffee(name: 'C', body: 4, sweetness: 2));
    Finder step(String name, int i) => find.byKey(ValueKey('$name-$i'));
    await _tap(tester, step('acidity', 3));
    await _tap(tester, step('body', 2));
    await _tap(tester, step('sweetness', 2));
    await _tap(tester, step('aftertaste', 5));
    final c = await save();
    expect([c.acidity, c.body, c.sweetness, c.bitterness, c.aftertaste], [3, 2, null, null, 5]);
  });

  testWidgets('a step is touched in all the height of its row', (tester) async {
    await _open(tester, Coffee(name: 'C'));
    for (final name in ['acidity', 'body', 'sweetness', 'bitterness', 'aftertaste']) {
      final area = tester.getRect(find.byKey(ValueKey('$name-3')));
      expect(area.height, greaterThanOrEqualTo(48), reason: name);
      expect(area.width, greaterThanOrEqualTo(40), reason: name);
    }
    // Near its bottom, under the text.
    final area = tester.getRect(find.byKey(const ValueKey('acidity-3')));
    await tester.tapAt(area.bottomCenter - const Offset(0, 2));
    await tester.pump();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Acidity')),
      matchesSemantics(
        label: 'Acidity',
        value: '3 of 5',
        increasedValue: '4 of 5',
        decreasedValue: '2 of 5',
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    expect(tester.getSemantics(find.bySemanticsLabel('Body')).value, 'Not set');
  });

  testWidgets('Clear shows with a rating, in 48 of height, and takes it away', (tester) async {
    final save = await _open(tester, Coffee(name: 'C', rating: 4));
    expect(tester.widget<RatingInput>(find.byType(RatingInput)).showValue, isFalse);
    final text = tester.getRect(find.text('Clear'));
    // 22 over the title and up to 26 from its top.
    for (final y in [text.top - 21, text.top + 25]) {
      await tester.tapAt(Offset(text.center.dx, y));
      await tester.pump();
      expect(find.text('Clear'), findsNothing, reason: '$y');
      tester.widget<RatingInput>(find.byType(RatingInput)).onChanged(4);
      await tester.pump();
    }
    await tester.tapAt(text.center);
    await tester.pump();
    expect(find.text('Clear'), findsNothing);
    expect((await save()).rating, isNull);
  });

  testWidgets('would buy again: Yes, No or no answer', (tester) async {
    final save = await _open(tester, Coffee(name: 'C', wouldBuyAgain: true));
    expect(_marked(tester, 'Yes'), isTrue);
    await _tap(tester, _pill('No'));
    expect([_marked(tester, 'Yes'), _marked(tester, 'No')], [false, true]);
    await _tap(tester, _pill('No'));
    expect([_marked(tester, 'Yes'), _marked(tester, 'No')], [false, false]);
    expect((await save()).wouldBuyAgain, isNull);
  });

  testWidgets('leaving with changes asks first; without them it does not', (tester) async {
    await _open(tester, Coffee(name: 'C', roasterNotes: ['Caramel']));
    await _tap(tester, _pill('Caramel'));
    await tester.binding.handlePopRoute();
    await settle(tester, 15);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(TastingEditor), findsOneWidget);
  });

  testWidgets('leaving untouched closes it', (tester) async {
    await _open(tester, Coffee(name: 'C', roasterNotes: ['Caramel']));
    await tester.binding.handlePopRoute();
    await settle(tester, 15);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(TastingEditor), findsNothing);
  });

  testWidgets('nothing is cut on a narrow screen with large text', (tester) async {
    await _open(
      tester,
      Coffee(name: 'C', rating: 4, roasterNotes: ['Dark chocolate with orange blossom']),
      size: const Size(320, 700),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    final list = find.descendant(of: find.byType(TastingEditor), matching: find.byType(ListView));
    for (var i = 0; i < 5; i++) {
      await tester.drag(list, const Offset(0, -500));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });
}
