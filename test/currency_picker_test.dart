import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:brewari/features/settings/currency_picker.dart';

void main() {
  String? picked;

  Future<void> open(WidgetTester tester, {String selected = 'EUR'}) async {
    picked = null;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => picked = await pickCurrency(context, selected: selected),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows common currencies first and marks the selected one', (tester) async {
    await open(tester, selected: 'GBP');
    expect(find.text('COMMON'), findsOneWidget);
    final selected = tester.widget<ListTile>(find.ancestor(
        of: find.text('British pound').first, matching: find.byType(ListTile)));
    expect(selected.selected, isTrue);
  });

  testWidgets('search by name, code or symbol; tap picks the code', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'yen');
    await tester.pumpAndSettle();
    expect(find.text('COMMON'), findsNothing);
    expect(find.text('Japanese yen'), findsOneWidget);
    expect(find.byType(ListTile), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'chf');
    await tester.pumpAndSettle();
    expect(find.text('Swiss franc'), findsOneWidget);

    await tester.tap(find.text('Swiss franc'));
    await tester.pumpAndSettle();
    expect(picked, 'CHF');
  });

  testWidgets('no matches says so', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.text('No currency matches'), findsOneWidget);
  });
}
