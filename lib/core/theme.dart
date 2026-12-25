import 'package:flutter/material.dart';

import '../domain/enums.dart';

class AppTheme {
  static const seed = Color(0xFF6F4E37); // coffee brown

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      fontFamilyFallback: const ['Emoji'], // NOMÉS MAQUETA
    );
    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        scrolledUnderElevation: 2,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(color: scheme.onInverseSurface),
        actionTextColor: scheme.inversePrimary,
        elevation: 3,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        hintStyle: TextStyle(color: scheme.outline.withValues(alpha: 0.75)),
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
      textTheme: base.textTheme.copyWith(
        headlineMedium: base.textTheme.headlineMedium
            ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5),
        titleLarge:
            base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
        labelSmall:
            base.textTheme.labelSmall?.copyWith(letterSpacing: 1.2),
      ),
    );
  }

  /// The heart of a favourite coffee or recipe, readable on both themes.
  static Color favoriteColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFFFF8A80)
          : const Color(0xFFD32F2F);

  /// The star of a rating, readable on both themes.
  static Color starColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFFFFB300)
          : const Color(0xFFC77700);

  /// Colour scale used for the roast level indicator (light → dark).
  static Color roastColor(RoastLevel level) => switch (level) {
        RoastLevel.light => const Color(0xFFC8A27A),
        RoastLevel.mediumLight => const Color(0xFFA9774B),
        RoastLevel.medium => const Color(0xFF86552F),
        RoastLevel.mediumDark => const Color(0xFF5E3920),
        RoastLevel.dark => const Color(0xFF3A2314),
      };
}
