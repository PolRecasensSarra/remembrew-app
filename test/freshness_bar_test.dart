import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/freshness.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/detail/freshness_bar.dart';

void main() {
  final roast = DateTime(2026, 9, 1);

  /// Rest 7 days, best until day 42.
  Future<void> pump(WidgetTester tester, int day) => tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              // The letters of the test font are twice as wide as the real ones.
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 0.5,
                child: FreshnessTimeline(
                  freshness: Freshness.of(Coffee(name: 'X'),
                      roastDate: roast, now: DateTime(2026, 9, 1 + day))!,
                ),
              ),
            ),
          ),
        ),
      ));

  Finder boxes(bool Function(BoxDecoration) test) => find.descendant(
        of: find.byType(FreshnessTimeline),
        matching: find.byWidgetPredicate((w) =>
            w is Container && w.decoration is BoxDecoration && test(w.decoration! as BoxDecoration)),
      );

  /// The segments of the bar: they have rounded ends and no border.
  Finder segments() => boxes((d) => d.borderRadius == BorderRadius.circular(4));
  Finder red() => boxes((d) =>
      d.borderRadius == BorderRadius.circular(4) &&
      d.color!.withValues(alpha: 1) == FreshnessStage.past.color);
  Finder marker() => boxes((d) => d.border != null);

  testWidgets('at its best, the bar ends on the best-until day', (tester) async {
    await pump(tester, 21);
    expect(segments(), findsNWidgets(3));
    expect(red(), findsNothing);
    expect(find.text('Best until Oct 13'), findsOneWidget);
    expect(find.text('Today'), findsNothing);
    final bar = tester.getRect(find.byType(FreshnessTimeline));
    expect(tester.getTopLeft(marker()).dx - bar.left, moreOrLessEquals(296 / 2));
  });

  testWidgets('9 days past, the bar ends today', (tester) async {
    await pump(tester, 51);
    expect(segments(), findsNWidgets(4));
    final bar = tester.getRect(find.byType(FreshnessTimeline));
    expect(tester.getTopRight(marker()).dx, moreOrLessEquals(bar.right));
    expect(find.text('Today'), findsOneWidget);
    expect(find.textContaining('Best until'), findsNothing);
  });

  testWidgets('200 days past, the red part is no longer than the others', (tester) async {
    await pump(tester, 242);
    final others = [
      for (final e in segments().evaluate())
        if (e != red().evaluate().single) e.size!.width,
    ];
    expect(others, hasLength(3));
    expect(tester.getSize(red()).width,
        lessThanOrEqualTo(others.reduce((a, b) => a + b) + 0.01));
  });

  testWidgets('the best-until day itself is already past', (tester) async {
    await pump(tester, 42);
    expect(red(), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
  });
}
