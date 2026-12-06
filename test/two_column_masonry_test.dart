import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/features/common/two_column_masonry.dart';

void main() {
  Future<void> pump(WidgetTester tester, List<double> heights) async {
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 212,
          child: TwoColumnMasonry(spacing: 12, children: [
            for (var i = 0; i < heights.length; i++)
              SizedBox(key: ValueKey(i), height: heights[i]),
          ]),
        ),
      ),
    ));
  }

  Rect box(WidgetTester tester, int i) => tester.getRect(find.byKey(ValueKey(i)));

  testWidgets('each child goes under the shorter column and keeps its height',
      (tester) async {
    await pump(tester, [50, 100, 40, 30, 60]);
    // Columns are 100 wide: 212 minus a 12 gap, split in two.
    expect(box(tester, 0), const Rect.fromLTWH(0, 0, 100, 50));
    expect(box(tester, 1), const Rect.fromLTWH(112, 0, 100, 100));
    // Left is shorter (50 < 100), so 2 goes left; then left is 102.
    expect(box(tester, 2), const Rect.fromLTWH(0, 62, 100, 40));
    // Right (100) is now shorter than left (102).
    expect(box(tester, 3), const Rect.fromLTWH(112, 112, 100, 30));
    expect(box(tester, 4), const Rect.fromLTWH(0, 114, 100, 60));
    // As tall as the taller column.
    expect(tester.getSize(find.byType(TwoColumnMasonry)), const Size(212, 174));
  });

  testWidgets('a single child sits on the left; no children take no height',
      (tester) async {
    await pump(tester, [40]);
    expect(box(tester, 0), const Rect.fromLTWH(0, 0, 100, 40));
    expect(tester.getSize(find.byType(TwoColumnMasonry)), const Size(212, 40));

    await pump(tester, []);
    expect(tester.getSize(find.byType(TwoColumnMasonry)), const Size(212, 0));
  });

  testWidgets('measures the same without laying out (dry layout)', (tester) async {
    await pump(tester, [50, 100, 40]);
    final render = tester.renderObject<RenderBox>(find.byType(TwoColumnMasonry));
    expect(render.getDryLayout(const BoxConstraints(maxWidth: 212)), const Size(212, 102));
    expect(render.getMinIntrinsicHeight(212), 102);
  });
}
