import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/features/common/widgets.dart';

void main() {
  Future<void> show(WidgetTester tester, {required bool offline}) => tester.pumpWidget(
    MaterialApp(
      home: Align(alignment: Alignment.bottomCenter, child: OfflineBanner(offline: offline)),
    ),
  );

  testWidgets('nothing while there is a connection', (tester) async {
    await show(tester, offline: false);
    await tester.pumpAndSettle();
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('slides up offline, says it is back and leaves', (tester) async {
    await show(tester, offline: false);
    await show(tester, offline: true);
    await tester.pumpAndSettle();
    expect(find.text('No connection'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_off), findsOneWidget);

    await show(tester, offline: false);
    await tester.pumpAndSettle();
    expect(find.text('Back online'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);

    await tester.pump(OfflineBanner.backFor);
    await tester.pumpAndSettle();
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('offline again before it left stays', (tester) async {
    await show(tester, offline: true);
    await show(tester, offline: false);
    await tester.pump(const Duration(seconds: 1));
    await show(tester, offline: true);
    await tester.pump(OfflineBanner.backFor);
    await tester.pumpAndSettle();
    expect(find.text('No connection'), findsOneWidget);
  });
}
