import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/theme.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/common/widgets.dart';

void main() {
  final white = Colors.white.withValues(alpha: 0.85);

  Future<Color?> iconColor(WidgetTester tester, ThemeData theme, Coffee? coffee) async {
    await tester.pumpWidget(
      Theme(
        data: theme,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: CoffeeThumbDrawing(coffee: coffee),
        ),
      ),
    );
    return tester.widget<Icon>(find.byType(Icon)).color;
  }

  testWidgets('the drawing of a coffee without a photo shows over its background', (tester) async {
    final light = AppTheme.light(), dark = AppTheme.dark();
    final plain = Coffee(name: 'Kirinyaga');
    expect(await iconColor(tester, light, null), AppTheme.seed);
    expect(await iconColor(tester, light, plain), AppTheme.seed);
    expect(await iconColor(tester, dark, null), white);
    expect(await iconColor(tester, dark, plain), white);
    for (final roast in RoastLevel.values) {
      final coffee = Coffee(name: 'Kirinyaga', roastLevel: roast);
      expect(
        await iconColor(tester, light, coffee),
        roast == RoastLevel.light ? AppTheme.seed : white,
        reason: roast.name,
      );
      expect(await iconColor(tester, dark, coffee), white, reason: roast.name);
    }
  });
}
