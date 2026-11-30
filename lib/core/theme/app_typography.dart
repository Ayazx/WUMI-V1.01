import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_color_tokens.dart';

/// Typography system: Figtree (headings/titles) + Noto Sans (body/label).
///
/// All [Color] arguments reference [AppColorTokens] named constants — no hex
/// literals in this file (structural enforcement of the no-hex-in-widgets rule).
///
/// Fonts: Figtree (headings) + Noto Sans (body/labels), confirmed this phase
/// (D-24, UI-SPEC §Typography). Text colors use the Sky Clinical text-primary
/// tokens — the default variant; per-variant text overrides flow through the
/// `ColorScheme`/`WumiColors` when a non-default variant is active (D-57).
///
/// Decisions: D-05, D-09, D-24, D-57
abstract class AppTypography {
  /// Returns the [TextTheme] bound to the active [variant] and [brightness]
  /// `textPrimary` token.
  static TextTheme textThemeFor(
    ThemeVariant variant, {
    Brightness brightness = Brightness.light,
  }) {
    final color = _textPrimaryFor(variant, brightness == Brightness.dark);
    return _buildTextTheme(color);
  }

  static Color _textPrimaryFor(ThemeVariant variant, bool isDark) =>
      switch (variant) {
        ThemeVariant.skyClinical => isDark
            ? AppColorTokens.skyDarkTextPrimary
            : AppColorTokens.skyTextPrimary,
        ThemeVariant.tealNavyGold => isDark
            ? AppColorTokens.tngDarkTextPrimary
            : AppColorTokens.tngTextPrimary,
        ThemeVariant.cyanPeach => isDark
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

  static TextTheme _buildTextTheme(Color color) => TextTheme(
        // Display
        displayLarge: _figtree(57, FontWeight.w700, color),
        displayMedium: _figtree(45, FontWeight.w700, color),
        displaySmall: _figtree(36, FontWeight.w600, color),

        // Headline
        headlineLarge: _figtree(32, FontWeight.w700, color),
        headlineMedium: _figtree(28, FontWeight.w600, color),
        headlineSmall: _figtree(24, FontWeight.w600, color),

        // Title
        titleLarge: _figtree(22, FontWeight.w600, color),
        titleMedium: _figtree(16, FontWeight.w600, color),
        titleSmall: _figtree(14, FontWeight.w600, color),

        // Body
        bodyLarge: _notoSans(16, FontWeight.w400, color),
        bodyMedium: _notoSans(14, FontWeight.w400, color),
        bodySmall: _notoSans(12, FontWeight.w400, color),

        // Label
        labelLarge: _notoSans(14, FontWeight.w500, color),
        labelMedium: _notoSans(12, FontWeight.w500, color),
        labelSmall: _notoSans(11, FontWeight.w500, color),
      );

  // ── Helpers ─────────────────────────────────────────────────
  static TextStyle _figtree(double size, FontWeight weight, Color color) {
    return GoogleFonts.figtree(
      fontSize: size,
      fontWeight: weight,
      color: color,
    );
  }

  static TextStyle _notoSans(double size, FontWeight weight, Color color) {
    return GoogleFonts.notoSans(
      fontSize: size,
      fontWeight: weight,
      color: color,
    );
  }
}
