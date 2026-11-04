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
  // ── Light Text Theme ────────────────────────────────────────
  static TextTheme get lightTextTheme => TextTheme(
        // Display
        displayLarge:
            _figtree(57, FontWeight.w700, AppColorTokens.skyTextPrimary),
        displayMedium:
            _figtree(45, FontWeight.w700, AppColorTokens.skyTextPrimary),
        displaySmall:
            _figtree(36, FontWeight.w600, AppColorTokens.skyTextPrimary),

        // Headline
        headlineLarge:
            _figtree(32, FontWeight.w700, AppColorTokens.skyTextPrimary),
        headlineMedium:
            _figtree(28, FontWeight.w600, AppColorTokens.skyTextPrimary),
        headlineSmall:
            _figtree(24, FontWeight.w600, AppColorTokens.skyTextPrimary),

        // Title
        titleLarge:
            _figtree(22, FontWeight.w600, AppColorTokens.skyTextPrimary),
        titleMedium:
            _figtree(16, FontWeight.w600, AppColorTokens.skyTextPrimary),
        titleSmall:
            _figtree(14, FontWeight.w600, AppColorTokens.skyTextPrimary),

        // Body
        bodyLarge:
            _notoSans(16, FontWeight.w400, AppColorTokens.skyTextPrimary),
        bodyMedium:
            _notoSans(14, FontWeight.w400, AppColorTokens.skyTextPrimary),
        bodySmall:
            _notoSans(12, FontWeight.w400, AppColorTokens.skyTextPrimary),

        // Label
        labelLarge:
            _notoSans(14, FontWeight.w500, AppColorTokens.skyTextPrimary),
        labelMedium:
            _notoSans(12, FontWeight.w500, AppColorTokens.skyTextPrimary),
        labelSmall:
            _notoSans(11, FontWeight.w500, AppColorTokens.skyTextPrimary),
      );

  // ── Dark Text Theme ─────────────────────────────────────────
  /// Dark-mode text uses [AppColorTokens.skyDarkTextPrimary] — high-contrast
  /// body text on the Sky Clinical dark surfaces (replaces the Phase-0 teal
  /// placeholder, which failed body-text contrast; D-57).
  static TextTheme get darkTextTheme => TextTheme(
        displayLarge:
            _figtree(57, FontWeight.w700, AppColorTokens.skyDarkTextPrimary),
        displayMedium:
            _figtree(45, FontWeight.w700, AppColorTokens.skyDarkTextPrimary),
        displaySmall:
            _figtree(36, FontWeight.w600, AppColorTokens.skyDarkTextPrimary),

        headlineLarge:
            _figtree(32, FontWeight.w700, AppColorTokens.skyDarkTextPrimary),
        headlineMedium:
            _figtree(28, FontWeight.w600, AppColorTokens.skyDarkTextPrimary),
        headlineSmall:
            _figtree(24, FontWeight.w600, AppColorTokens.skyDarkTextPrimary),

        titleLarge:
            _figtree(22, FontWeight.w600, AppColorTokens.skyDarkTextPrimary),
        titleMedium:
            _figtree(16, FontWeight.w600, AppColorTokens.skyDarkTextPrimary),
        titleSmall:
            _figtree(14, FontWeight.w600, AppColorTokens.skyDarkTextPrimary),

        bodyLarge:
            _notoSans(16, FontWeight.w400, AppColorTokens.skyDarkTextPrimary),
        bodyMedium:
            _notoSans(14, FontWeight.w400, AppColorTokens.skyDarkTextPrimary),
        bodySmall:
            _notoSans(12, FontWeight.w400, AppColorTokens.skyDarkTextPrimary),

        labelLarge:
            _notoSans(14, FontWeight.w500, AppColorTokens.skyDarkTextPrimary),
        labelMedium:
            _notoSans(12, FontWeight.w500, AppColorTokens.skyDarkTextPrimary),
        labelSmall:
            _notoSans(11, FontWeight.w500, AppColorTokens.skyDarkTextPrimary),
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
