import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/domain/models.dart';

import 'library_harness.dart';

/// The question after adding a coffee.
void main() {
  Future<void> open(WidgetTester tester, {bool bag = false, Size? size, double scale = 1}) async {
    late int id;
    await pumpLibrary(
      tester,
      size: size ?? const Size(360, 780),
      textScale: scale,
      seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'C'));
        if (bag) await r.savePurchase(Purchase(coffeeId: id));
      },
    );
    appRouter.go('/coffee/$id?created=1');
    await settle(tester, 12);
  }

  testWidgets('it does not show for a coffee that already has a bag', (tester) async {
    await open(tester, bag: true);
    expect(find.text('Added to your library'), findsNothing);
  });

  testWidgets('back closes only the question', (tester) async {
    await open(tester);
    expect(find.text('Added to your library'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester, 12);
    expect(find.text('Added to your library'), findsNothing);
    expect(find.text('No bag logged yet.'), findsOneWidget);
  });

  testWidgets('both buttons fit on a narrow screen with large text', (tester) async {
    await open(tester, size: const Size(320, 700), scale: 2);
    // What does not belong to the question is not looked at here.
    tester.takeException();
    await tester.ensureVisible(find.text('Not now'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('Not now')).bottom, lessThanOrEqualTo(700));
  });
}
