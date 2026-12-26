import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:brewari/features/common/form_scaffold.dart';

void main() {
  Future<void> openForm(WidgetTester tester, {required bool dirty}) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => pushFormPage<void>(
                context,
                (_) => FormScaffold(
                  title: 'Edit recipe',
                  onSave: () {},
                  isDirty: () => dirty,
                  body: const Text('form body'),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('form body'), findsOneWidget);
  }

  testWidgets('close without changes leaves directly', (tester) async {
    await openForm(tester, dirty: false);
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('form body'), findsNothing);
    expect(find.text('Discard changes?'), findsNothing);
  });

  testWidgets('close with changes asks before discarding', (tester) async {
    await openForm(tester, dirty: true);
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);

    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('form body'), findsOneWidget);

    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('form body'), findsNothing);
  });
}
