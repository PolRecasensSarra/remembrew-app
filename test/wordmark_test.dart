import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:brewari/core/theme.dart';
import 'package:brewari/features/common/wordmark.dart';

void main() {
  for (final theme in [AppTheme.light(), AppTheme.dark()]) {
    testWidgets('"Brew" in the accent colour, "ari" in the text one (${theme.brightness.name})', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(theme: theme, home: const Scaffold(body: Wordmark(size: 24))),
      );
      final text = tester.widget<Text>(find.byType(Text));
      final spans = (text.textSpan! as TextSpan).children!.cast<TextSpan>();
      expect(spans.first.text, 'Brew');
      expect(spans.first.style!.color, theme.colorScheme.primary);
      expect(spans.last.text, 'ari');
      expect(spans.last.style, isNull);
      expect(text.style!.color, theme.colorScheme.onSurface);
    });
  }
}
