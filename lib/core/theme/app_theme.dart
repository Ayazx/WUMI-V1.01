import 'package:flutter/material.dart';

import 'app_color_scheme.dart';
import 'app_color_tokens.dart';
import 'app_theme_extension.dart';
import 'app_typography.dart';

/// Assembles [ThemeData] for any [ThemeVariant] at light or dark brightness.
///
/// One factory — [AppTheme.forVariant] — replaces the Phase-0 static
/// `light`/`dark` getters. It builds the variant's [ColorScheme] (via
/// [AppColorSchemes]) and [WumiColors] (via [WumiColors.fromVariant]), then
/// derives every component theme from those — so swapping the active variant or
/// brightness recolors the whole app with no per-widget changes (D-57).
///
/// All component colors flow from the resolved `ColorScheme` / `WumiColors` /
/// [AppColorTokens] semantic constants — no hex literals here.
///
/// There is NO import of `neumorphic_theme.dart` — that approach is banned
/// (D-21, ENGINEERING.md §6/§11).
///
/// [MaterialApp.themeMode] is still driven by the theme-mode provider (D-07);
/// this factory only produces the `theme`/`darkTheme` for the active variant.
///
/// Decisions: D-05, D-06, D-07, D-09, D-57.
abstract final class AppTheme {
  /// Builds the [ThemeData] for [variant] at [brightness] (default light).
  static ThemeData forVariant(
    ThemeVariant variant, {
    Brightness brightness = Brightness.light,
  }) {
    final bool isDark = brightness == Brightness.dark;
    final ColorScheme colorScheme = isDark
        ? AppColorSchemes.dark(variant)
        : AppColorSchemes.light(variant);
    final WumiColors wumiColors = WumiColors.fromVariant(variant, brightness);
    final TextTheme textTheme =
        AppTypography.textThemeFor(variant, brightness: brightness);

    // Scaffold background = the variant's `background` token (not a ColorScheme
    // role) per DESIGN-SYSTEM §2.4.
    final Color background = _backgroundFor(variant, isDark);
    final Color onPrimary = colorScheme.onPrimary;
    final Color primary = colorScheme.primary;

    final website = variant == ThemeVariant.wumiHealth;
    final appBarInk = website || isDark ? colorScheme.onSurface : onPrimary;
    final action = website ? AppColorTokens.lagoonAccent : primary;
    final onAction = website ? AppColorTokens.lagoonOnAccent : onPrimary;
    final disabled = isDark ? AppColorTokens.websiteDarkDisabled : AppColorTokens.websiteLightDisabled;
    final focus = website && !isDark ? AppColorTokens.websiteFocusLight : primary;

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[
        wumiColors,
        WumiDimens.defaults,
      ],

      // AppBar — branded deep-teal `primary` in LIGHT; a CALM deep-teal `surface`
      // in DARK (the dark `primary` is a bright cyan that reads too loud as a
      // full-width band — founder 2026-06-22). Flat (elevation 0), DESIGN-SYSTEM §5.
      appBarTheme: AppBarTheme(
        backgroundColor: website ? background : isDark ? colorScheme.surface : primary,
        foregroundColor: appBarInk,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: textTheme.titleLarge
            ?.copyWith(color: appBarInk),
      ),

      // ElevatedButton (primary) — primary bg, onPrimary fg, 52 dp, full-width.
      filledButtonTheme: website ? FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: action,
          foregroundColor: onAction,
          disabledBackgroundColor: disabled,
          disabledForegroundColor: wumiColors.textSecondary,
        ),
      ) : null,
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: action,
          foregroundColor: onAction,
          disabledBackgroundColor: website ? disabled : null,
          disabledForegroundColor: website ? wumiColors.textSecondary : null,
          minimumSize: const Size(double.infinity, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(WumiDimens.defaults.radiusMd),
          ),
          textStyle: textTheme.labelLarge?.copyWith(
            color: onAction,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      // OutlinedButton (secondary) — primary text + primary border.
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          minimumSize: const Size(double.infinity, 52),
          side: BorderSide(color: primary),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(WumiDimens.defaults.radiusMd),
          ),
        ),
      ),

      // TextButton (tertiary).
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: primary),
      ),

      // InputDecoration — filled surface; focused = primary width 2.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surface,
        contentPadding: EdgeInsetsDirectional.symmetric(
          horizontal: WumiDimens.defaults.md,
          vertical: WumiDimens.defaults.md,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(WumiDimens.defaults.radiusMd),
          borderSide: BorderSide(color: website ? colorScheme.outline : wumiColors.textSecondary.withAlpha(80)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(WumiDimens.defaults.radiusMd),
          borderSide: BorderSide(color: website ? colorScheme.outline : wumiColors.textSecondary.withAlpha(80)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(WumiDimens.defaults.radiusMd),
          borderSide: BorderSide(color: focus, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(WumiDimens.defaults.radiusMd),
          borderSide: BorderSide(color: colorScheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(WumiDimens.defaults.radiusMd),
          borderSide: BorderSide(color: colorScheme.error, width: 2),
        ),
        labelStyle: textTheme.bodyMedium,
        hintStyle: textTheme.bodyMedium?.copyWith(
          color: wumiColors.textSecondary,
        ),
        errorStyle: textTheme.bodySmall?.copyWith(
          color: colorScheme.error,
        ),
        errorMaxLines: 3,
      ),

      // Card — surface, flat (elevation 0), radiusMd.
      cardTheme: CardThemeData(
        color: colorScheme.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(WumiDimens.defaults.radiusMd),
        ),
      ),

      // Divider — textSecondary @ ~20%.
      dividerTheme: DividerThemeData(
        color: wumiColors.textSecondary.withAlpha(50),
        thickness: 1,
        space: WumiDimens.defaults.lg,
      ),

      // BottomNavigationBar — surface bg, selected primary, unselected secondary.
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        selectedItemColor: primary,
        unselectedItemColor: wumiColors.textSecondary,
        type: BottomNavigationBarType.fixed,
        elevation: 8,
      ),

      // NavigationBar (Material 3) — the role shells use NavigationBar /
      // NavigationDestination (Plan 01-07). Mapped to the same DESIGN-SYSTEM §5
      // bottom-nav tokens as BottomNavigationBar: `surface` bg, selected label +
      // icon = `primary`, unselected = `textSecondary`; the selection indicator
      // uses the soft accent. Dark mirrors via the variant's dark tokens. This
      // theming means shells use the bare themed widget — never an inline Theme.
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        indicatorColor: wumiColors.accentSoft,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelMedium?.copyWith(
            color: selected ? primary : wumiColors.textSecondary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: selected ? primary : wumiColors.textSecondary,
          );
        }),
      ),
    );
  }

  /// The legacy Sky Clinical light theme — backward-compat for any Phase-0
  /// code still referencing `AppTheme.light`.
  static ThemeData get light => forVariant(ThemeVariant.skyClinical);

  /// The legacy Sky Clinical dark theme — backward-compat for any Phase-0
  /// code still referencing `AppTheme.dark`.
  static ThemeData get dark =>
      forVariant(ThemeVariant.skyClinical, brightness: Brightness.dark);

  /// The scaffold `background` token for [variant] (not a `ColorScheme` role).
  static Color _backgroundFor(ThemeVariant variant, bool isDark) {
    switch (variant) {
      case ThemeVariant.wumiHealth:
        return isDark ? AppColorTokens.lagoonBackground : AppColorTokens.paperBackground;
      case ThemeVariant.skyClinical:
        return isDark
            ? AppColorTokens.skyDarkBackground
            : AppColorTokens.skyBackground;
      case ThemeVariant.tealNavyGold:
        return isDark
            ? AppColorTokens.tngDarkBackground
            : AppColorTokens.tngBackground;
      case ThemeVariant.cyanPeach:
        return isDark
            ? AppColorTokens.cpDarkBackground
            : AppColorTokens.cpBackground;
    }
  }
}
