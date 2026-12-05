import 'package:flutter/material.dart';

import 'app_color_tokens.dart';

/// Website headings and body use Geist. Inter, Noto Sans and the platform
/// supply missing glyphs. Saved alternate palettes retain their original type.
abstract class AppTypography {
  /// Returns the [TextTheme] bound to the active [variant] and [brightness]
  /// `textPrimary` token.
  static TextTheme textThemeFor(
    ThemeVariant variant, {
    Brightness brightness = Brightness.light,
  }) {
    final color = _textPrimaryFor(variant, brightness == Brightness.dark);
    return _buildTextTheme(color, website: variant == ThemeVariant.wumiHealth);
  }

  static Color _textPrimaryFor(ThemeVariant variant, bool isDark) =>
      switch (variant) {
        ThemeVariant.wumiHealth =>
          isDark ? AppColorTokens.lagoonInk : AppColorTokens.paperInk,
        ThemeVariant.skyClinical =>
          isDark
              ? AppColorTokens.skyDarkTextPrimary
              : AppColorTokens.skyTextPrimary,
        ThemeVariant.tealNavyGold =>
          isDark
              ? AppColorTokens.tngDarkTextPrimary
              : AppColorTokens.tngTextPrimary,
        ThemeVariant.cyanPeach =>
          isDark
              ? AppColorTokens.cpDarkTextPrimary
              : AppColorTokens.cpTextPrimary,
      };

  // ── Light Text Theme ────────────────────────────────────────
  static TextTheme get lightTextTheme =>
      textThemeFor(ThemeVariant.skyClinical, brightness: Brightness.light);

  // ── Dark Text Theme ─────────────────────────────────────────
  /// Dark-mode text uses [AppColorTokens.skyDarkTextPrimary] — high-contrast
  /// body text on the Sky Clinical dark surfaces (replaces the Phase-0 teal
  /// placeholder, which failed body-text contrast; D-57).
  static TextTheme get darkTextTheme =>
      textThemeFor(ThemeVariant.skyClinical, brightness: Brightness.dark);

  static TextTheme _buildTextTheme(Color color, {required bool website}) {
    TextStyle heading(double size, FontWeight weight) =>
        _style(website ? 'Geist' : 'Figtree', size, weight, color, website);
    TextStyle body(double size, FontWeight weight) =>
        _style(website ? 'Geist' : 'Noto Sans', size, weight, color, website);
    return TextTheme(
      // Display
      displayLarge: heading(57, FontWeight.w700),
      displayMedium: heading(45, FontWeight.w700),
      displaySmall: heading(36, FontWeight.w600),

      // Headline
      headlineLarge: heading(32, FontWeight.w700),
      headlineMedium: heading(28, FontWeight.w600),
      headlineSmall: heading(24, FontWeight.w600),

      // Title
      titleLarge: heading(22, FontWeight.w600),
      titleMedium: heading(16, FontWeight.w600),
      titleSmall: heading(14, FontWeight.w600),

      // Body
      bodyLarge: body(16, FontWeight.w400),
      bodyMedium: body(14, FontWeight.w400),
      bodySmall: body(12, FontWeight.w400),

      // Label
      labelLarge: body(14, FontWeight.w500),
      labelMedium: body(12, FontWeight.w500),
      labelSmall: body(11, FontWeight.w500),
    );
  }

  static TextStyle _style(
    String family,
    double size,
    FontWeight weight,
    Color color,
    bool website,
  ) => TextStyle(
    fontFamily: family,
    fontFamilyFallback: website ? const ['Inter', 'Noto Sans'] : null,
    fontVariations: [FontVariation('wght', weight.value.toDouble())],
    fontSize: size,
    fontWeight: weight,
    color: color,
  );
}
