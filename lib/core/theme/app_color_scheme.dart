import 'package:flutter/material.dart';

import 'app_color_tokens.dart';

/// Builds the Material 3 [ColorScheme] for each [ThemeVariant] × brightness.
///
/// Each scheme uses [ColorScheme.fromSeed] with the variant's primary as the
/// seed, PLUS explicit overrides — `fromSeed` does not preserve the seed as
/// `primary` (Flutter #98658), so `primary`/`onPrimary`/`surface`/`error` are
/// pinned to the locked tokens (DESIGN-SYSTEM §2.4). Scaffold background is set
/// separately on `ThemeData` from the variant's `background` token.
///
/// All color references go through [AppColorTokens] — no hex literals here.
///
/// Decisions: D-05, D-06, D-57.
abstract final class AppColorSchemes {
  /// Light [ColorScheme] for [variant].
  static ColorScheme light(ThemeVariant variant) {
    switch (variant) {
      case ThemeVariant.wumiHealth:
        return ColorScheme.fromSeed(
          seedColor: AppColorTokens.paperAccent,
          brightness: Brightness.light,
          primary: AppColorTokens.paperAccent,
          onPrimary: AppColorTokens.paperSurface,
          secondary: AppColorTokens.paperAccent,
          surface: AppColorTokens.paperSurface,
          onSurface: AppColorTokens.paperInk,
          onSurfaceVariant: AppColorTokens.paperMuted,
          surfaceContainerLowest: AppColorTokens.paperBackground,
          surfaceContainerLow: AppColorTokens.paperSurface,
          surfaceContainer: AppColorTokens.paperSurface,
          surfaceContainerHigh: AppColorTokens.paperTint,
          surfaceContainerHighest: AppColorTokens.paperTint,
          outline: AppColorTokens.websiteLightControl,
          outlineVariant: AppColorTokens.paperBorder,
          error: AppColorTokens.websiteDangerLight,
        );
      case ThemeVariant.skyClinical:
        return ColorScheme.fromSeed(
          seedColor: AppColorTokens.skyPrimary,
          brightness: Brightness.light,
          primary: AppColorTokens.skyPrimary,
          onPrimary: AppColorTokens.skyOnPrimary,
          secondary: AppColorTokens.skyAccent,
          surface: AppColorTokens.skySurface,
          error: AppColorTokens.errorRed,
        );
      case ThemeVariant.tealNavyGold:
        return ColorScheme.fromSeed(
          seedColor: AppColorTokens.tngPrimary,
          brightness: Brightness.light,
          primary: AppColorTokens.tngPrimary,
          onPrimary: AppColorTokens.tngOnPrimary,
          secondary: AppColorTokens.tngAccent,
          surface: AppColorTokens.tngSurface,
          error: AppColorTokens.errorRed,
        );
      case ThemeVariant.cyanPeach:
        return ColorScheme.fromSeed(
          seedColor: AppColorTokens.cpPrimary,
          brightness: Brightness.light,
          primary: AppColorTokens.cpPrimary,
          onPrimary: AppColorTokens.cpOnPrimary,
          secondary: AppColorTokens.cpAccent,
          surface: AppColorTokens.cpSurface,
          error: AppColorTokens.errorRed,
        );
    }
  }

  /// Dark [ColorScheme] for [variant].
  static ColorScheme dark(ThemeVariant variant) {
    switch (variant) {
      case ThemeVariant.wumiHealth:
        return ColorScheme.fromSeed(
          seedColor: AppColorTokens.lagoonAccent,
          brightness: Brightness.dark,
          primary: AppColorTokens.websiteFocusDark,
          onPrimary: AppColorTokens.lagoonOnAccent,
          secondary: AppColorTokens.websiteFocusDark,
          surface: AppColorTokens.lagoonSurface,
          onSurface: AppColorTokens.lagoonInk,
          onSurfaceVariant: AppColorTokens.lagoonMuted,
          surfaceContainerLowest: AppColorTokens.lagoonBackground,
          surfaceContainerLow: AppColorTokens.lagoonSurface,
          surfaceContainer: AppColorTokens.lagoonSurface,
          surfaceContainerHigh: AppColorTokens.lagoonTint,
          surfaceContainerHighest: AppColorTokens.lagoonTint,
          outline: AppColorTokens.websiteDarkControl,
          outlineVariant: AppColorTokens.lagoonBorder,
          error: AppColorTokens.websiteDangerDark,
        );
      case ThemeVariant.skyClinical:
        return ColorScheme.fromSeed(
          seedColor: AppColorTokens.skyPrimary,
          brightness: Brightness.dark,
          primary: AppColorTokens.skyDarkPrimary,
          onPrimary: AppColorTokens.skyDarkOnPrimary,
          secondary: AppColorTokens.skyDarkAccent,
          surface: AppColorTokens.skyDarkSurface,
          error: AppColorTokens.errorRed,
        );
      case ThemeVariant.tealNavyGold:
        return ColorScheme.fromSeed(
          seedColor: AppColorTokens.tngPrimary,
          brightness: Brightness.dark,
          primary: AppColorTokens.tngDarkPrimary,
          onPrimary: AppColorTokens.tngDarkOnPrimary,
          secondary: AppColorTokens.tngDarkAccent,
          surface: AppColorTokens.tngDarkSurface,
          error: AppColorTokens.errorRed,
        );
      case ThemeVariant.cyanPeach:
        return ColorScheme.fromSeed(
          seedColor: AppColorTokens.cpPrimary,
          brightness: Brightness.dark,
          primary: AppColorTokens.cpDarkPrimary,
          onPrimary: AppColorTokens.cpDarkOnPrimary,
          secondary: AppColorTokens.cpDarkAccent,
          surface: AppColorTokens.cpDarkSurface,
          error: AppColorTokens.errorRed,
        );
    }
  }
}
