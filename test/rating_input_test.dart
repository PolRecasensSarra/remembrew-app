import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/features/common/widgets.dart';

void main() {
  testWidgets('half and whole stars by tap position, and Clear', (tester) async {
    double? value;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => RatingInput(
            value: value,
            onChanged: (v) => setState(() => value = v),
          ),
        ),
      ),
    ));

    final stars = find.byType(GestureDetector);
    expect(stars, findsNWidgets(5));

    // Right half of the 4th star → 4.0
    final fourth = tester.getRect(stars.at(3));
    await tester.tapAt(Offset(fourth.right - 6, fourth.center.dy));
    await tester.pump();
    expect(value, 4);

    // Left half of the 3rd star → 2.5
    final third = tester.getRect(stars.at(2));
    await tester.tapAt(Offset(third.left + 6, third.center.dy));
    await tester.pump();
    expect(value, 2.5);
    expect(find.text('2.5'), findsOneWidget);

    await tester.tap(find.text('Clear'));
    await tester.pump();
    expect(value, isNull);
    expect(find.text('Clear'), findsNothing);
  });
}
