import 'dart:ui';

import 'package:flutter/material.dart';

import 'app_color_tokens.dart';

/// Typed [ThemeExtension] for Wumi's semantic + clinical colors.
///
/// Registers on every [ThemeData] so widgets read `context.wumiColors.*`
/// without inline hex. Carries three groups:
/// - **Brand-semantic** (`primary`, `accent`, `accentSoft`, `border`,
///   `textSecondary`) — the per-variant accents screens need beyond the
///   Material `ColorScheme`.
/// - **Clinical-status** (`labNormal/labAbnormal/labCritical/pending/other`
///   foregrounds + their soft-tint chip backgrounds `*Bg`, and
///   `consentGranted/Revoked`) — D3-33 FINALIZED (DESIGN-SYSTEM §2.6). These are
///   THEME-NEUTRAL (identical across all three variants — a critical value is
///   never "gold") and vary ONLY by light vs dark surface. `labAbnormal` is now
///   a real amber (replacing the Phase-0 `textSecondary` placeholder). Clinical
///   status is NEVER color-only — always pair the hue with an icon + text label.
/// - **Chart-marker** (`chartMarkerNormal/Abnormal/Critical`) — the trend-graph
///   out-of-range marker hues (shape carries meaning; hue is AA-verified, ≥3:1).
///
/// Build per active [ThemeVariant] via [WumiColors.fromVariant]; this is the
/// ONLY place these tokens are assembled (never in a screen widget).
///
/// Decisions: D-07, D-08, D-09, D-57, D3-33.
@immutable
class WumiColors extends ThemeExtension<WumiColors> {
  const WumiColors({
    required this.primary,
    required this.accent,
    required this.accentSoft,
    required this.border,
    required this.textSecondary,
    required this.labNormal,
    required this.labNormalBg,
    required this.labAbnormal,
    required this.labAbnormalBg,
    required this.labCritical,
    required this.labCriticalBg,
    required this.pending,
    required this.pendingBg,
    required this.other,
    required this.otherBg,
    required this.consentGranted,
    required this.consentRevoked,
    required this.chartMarkerNormal,
    required this.chartMarkerAbnormal,
    required this.chartMarkerCritical,
  });

  // ── Brand-semantic (per variant) ─────────────────────────────────────
  final Color primary;
  final Color accent;
  final Color accentSoft;
  final Color border;
  final Color textSecondary;

  // ── Clinical-status — chip foreground (label/icon) + soft-tint bg ─────
  // D3-33 FINALIZED (DESIGN-SYSTEM §2.6): theme-neutral, mode-varying,
  // WCAG-AA. `*Bg` is the light-mode tint; in dark the chip sits on the
  // theme `surface` (see §2.6) so only the brighter `*` foreground varies.
  final Color labNormal;
  final Color labNormalBg;
  final Color labAbnormal; // 🆕 real amber (was the textSecondary placeholder)
  final Color labAbnormalBg;
  final Color labCritical;
  final Color labCriticalBg;
  final Color pending; // 🆕
  final Color pendingBg;
  final Color other; // 🆕 unclassified / no status
  final Color otherBg;
  final Color consentGranted;
  final Color consentRevoked;

  // ── Chart-marker hues (trend graphs — shape + AA hue, never color-only) ──
  final Color chartMarkerNormal;
  final Color chartMarkerAbnormal;
  final Color chartMarkerCritical;

  /// Builds the semantic set for [variant] at [brightness].
  ///
  /// Clinical-status + chart-marker slots are THEME-NEUTRAL (identical across
  /// all three variants) and resolve to the mode-correct AA-verified value
  /// (D3-33, UI-SPEC § "Clinical-Status Colors"). `labAbnormal` is a real amber
  /// (`#92600A` light / `#FBBF24` dark), no longer the `textSecondary`
  /// placeholder. `consentGranted/Revoked` mirror `labNormal/labCritical`.
  factory WumiColors.fromVariant(ThemeVariant variant, Brightness brightness) {
    final bool isDark = brightness == Brightness.dark;

    late final Color primary;
    late final Color accent;
    late final Color accentSoft;
    late final Color border;
    late final Color textSecondary;

    switch (variant) {
      case ThemeVariant.wumiHealth:
        primary = isDark ? AppColorTokens.websiteFocusDark : AppColorTokens.paperAccent;
        accent = isDark ? AppColorTokens.websiteFocusDark : AppColorTokens.paperAccent;
        accentSoft = isDark ? AppColorTokens.lagoonTint : AppColorTokens.paperTint;
        border = isDark ? AppColorTokens.lagoonBorder : AppColorTokens.paperBorder;
        textSecondary = isDark ? AppColorTokens.lagoonMuted : AppColorTokens.paperMuted;
      case ThemeVariant.skyClinical:
        primary = isDark
            ? AppColorTokens.skyDarkPrimary
            : AppColorTokens.skyPrimary;
        accent =
            isDark ? AppColorTokens.skyDarkAccent : AppColorTokens.skyAccent;
        accentSoft = isDark
            ? AppColorTokens.skyDarkAccentSoft
            : AppColorTokens.skyAccentSoft;
        border =
            isDark ? AppColorTokens.skyDarkBorder : AppColorTokens.skyBorder;
        textSecondary = isDark
            ? AppColorTokens.skyDarkTextSecondary
            : AppColorTokens.skyTextSecondary;
      case ThemeVariant.tealNavyGold:
        primary = isDark
            ? AppColorTokens.tngDarkPrimary
            : AppColorTokens.tngPrimary;
        accent =
            isDark ? AppColorTokens.tngDarkAccent : AppColorTokens.tngAccent;
        accentSoft = isDark
            ? AppColorTokens.tngDarkAccentSoft
            : AppColorTokens.tngAccentSoft;
        border =
            isDark ? AppColorTokens.tngDarkBorder : AppColorTokens.tngBorder;
        textSecondary = isDark
            ? AppColorTokens.tngDarkTextSecondary
            : AppColorTokens.tngTextSecondary;
      case ThemeVariant.cyanPeach:
        primary =
            isDark ? AppColorTokens.cpDarkPrimary : AppColorTokens.cpPrimary;
        accent = isDark ? AppColorTokens.cpDarkAccent : AppColorTokens.cpAccent;
        accentSoft = isDark
            ? AppColorTokens.cpDarkAccentSoft
            : AppColorTokens.cpAccentSoft;
        border =
            isDark ? AppColorTokens.cpDarkBorder : AppColorTokens.cpBorder;
        textSecondary = isDark
            ? AppColorTokens.cpDarkTextSecondary
            : AppColorTokens.cpTextSecondary;
    }

    // Clinical-status foregrounds — mode-correct, theme-neutral (D3-33). The
    // dark tint bg is the theme `surface`; the light tint is the token below.
    final Color labNormal = isDark
        ? AppColorTokens.statusNormalFgDark
        : AppColorTokens.statusNormalFgLight;
    final Color labAbnormal = isDark
        ? AppColorTokens.statusAbnormalFgDark
        : AppColorTokens.statusAbnormalFgLight;
    final Color labCritical = isDark
        ? AppColorTokens.statusCriticalFgDark
        : AppColorTokens.statusCriticalFgLight;
    final Color neutralFg = isDark
        ? AppColorTokens.statusNeutralFgDark
        : AppColorTokens.statusNeutralFgLight;

    return WumiColors(
      primary: primary,
      accent: accent,
      accentSoft: accentSoft,
      border: border,
      textSecondary: textSecondary,
      // Clinical-status chips (D3-33): fg + light-tint bg.
      labNormal: labNormal,
      labNormalBg: AppColorTokens.statusNormalBgLight,
      labAbnormal: labAbnormal,
      labAbnormalBg: AppColorTokens.statusAbnormalBgLight,
      labCritical: labCritical,
      labCriticalBg: AppColorTokens.statusCriticalBgLight,
      pending: neutralFg,
      pendingBg: AppColorTokens.statusNeutralBgLight,
      other: neutralFg,
      otherBg: AppColorTokens.statusNeutralBgLight,
      // Consent status mirrors normal / critical (DESIGN-SYSTEM §2.6).
      consentGranted: labNormal,
      consentRevoked: labCritical,
      // Chart markers (shape + AA hue).
      chartMarkerNormal: isDark
          ? AppColorTokens.chartMarkerNormalDark
          : AppColorTokens.chartMarkerNormalLight,
      chartMarkerAbnormal: isDark
          ? AppColorTokens.chartMarkerAbnormalDark
          : AppColorTokens.chartMarkerAbnormalLight,
      chartMarkerCritical: isDark
          ? AppColorTokens.chartMarkerCriticalDark
          : AppColorTokens.chartMarkerCriticalLight,
    );
  }

  @override
  WumiColors copyWith({
    Color? primary,
    Color? accent,
    Color? accentSoft,
    Color? border,
    Color? textSecondary,
    Color? labNormal,
    Color? labNormalBg,
    Color? labAbnormal,
    Color? labAbnormalBg,
    Color? labCritical,
    Color? labCriticalBg,
    Color? pending,
    Color? pendingBg,
    Color? other,
    Color? otherBg,
    Color? consentGranted,
    Color? consentRevoked,
    Color? chartMarkerNormal,
    Color? chartMarkerAbnormal,
    Color? chartMarkerCritical,
  }) {
    return WumiColors(
      primary: primary ?? this.primary,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      border: border ?? this.border,
      textSecondary: textSecondary ?? this.textSecondary,
      labNormal: labNormal ?? this.labNormal,
      labNormalBg: labNormalBg ?? this.labNormalBg,
      labAbnormal: labAbnormal ?? this.labAbnormal,
      labAbnormalBg: labAbnormalBg ?? this.labAbnormalBg,
      labCritical: labCritical ?? this.labCritical,
      labCriticalBg: labCriticalBg ?? this.labCriticalBg,
      pending: pending ?? this.pending,
      pendingBg: pendingBg ?? this.pendingBg,
      other: other ?? this.other,
      otherBg: otherBg ?? this.otherBg,
      consentGranted: consentGranted ?? this.consentGranted,
      consentRevoked: consentRevoked ?? this.consentRevoked,
      chartMarkerNormal: chartMarkerNormal ?? this.chartMarkerNormal,
      chartMarkerAbnormal: chartMarkerAbnormal ?? this.chartMarkerAbnormal,
      chartMarkerCritical: chartMarkerCritical ?? this.chartMarkerCritical,
    );
  }

  @override
  WumiColors lerp(WumiColors? other, double t) {
    if (other is! WumiColors) return this;
    return WumiColors(
      primary: Color.lerp(primary, other.primary, t) ?? other.primary,
      accent: Color.lerp(accent, other.accent, t) ?? other.accent,
      accentSoft:
          Color.lerp(accentSoft, other.accentSoft, t) ?? other.accentSoft,
      border: Color.lerp(border, other.border, t) ?? other.border,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t) ??
          other.textSecondary,
      labNormal: Color.lerp(labNormal, other.labNormal, t) ?? other.labNormal,
      labNormalBg:
          Color.lerp(labNormalBg, other.labNormalBg, t) ?? other.labNormalBg,
      labAbnormal:
          Color.lerp(labAbnormal, other.labAbnormal, t) ?? other.labAbnormal,
      labAbnormalBg: Color.lerp(labAbnormalBg, other.labAbnormalBg, t) ??
          other.labAbnormalBg,
      labCritical:
          Color.lerp(labCritical, other.labCritical, t) ?? other.labCritical,
      labCriticalBg: Color.lerp(labCriticalBg, other.labCriticalBg, t) ??
          other.labCriticalBg,
      pending: Color.lerp(pending, other.pending, t) ?? other.pending,
      pendingBg: Color.lerp(pendingBg, other.pendingBg, t) ?? other.pendingBg,
      other: Color.lerp(this.other, other.other, t) ?? other.other,
      otherBg: Color.lerp(otherBg, other.otherBg, t) ?? other.otherBg,
      consentGranted: Color.lerp(consentGranted, other.consentGranted, t) ??
          other.consentGranted,
      consentRevoked: Color.lerp(consentRevoked, other.consentRevoked, t) ??
          other.consentRevoked,
      chartMarkerNormal:
          Color.lerp(chartMarkerNormal, other.chartMarkerNormal, t) ??
              other.chartMarkerNormal,
      chartMarkerAbnormal:
          Color.lerp(chartMarkerAbnormal, other.chartMarkerAbnormal, t) ??
              other.chartMarkerAbnormal,
      chartMarkerCritical:
          Color.lerp(chartMarkerCritical, other.chartMarkerCritical, t) ??
              other.chartMarkerCritical,
    );
  }
}

/// Typed [ThemeExtension] for spacing and border-radius tokens.
///
/// Values migrated from the sehatnaama `AppSpacing` static class into a
/// context-accessible extension so all spacing is retrieved via
/// `context.wumiDimens.*` with theme-override support. Shared across all three
/// theme variants (only the color set swaps — DESIGN-SYSTEM §2.7).
///
/// Decision: D-09 / PATTERNS.md § Spacing / Dimensions Pattern
@immutable
class WumiDimens extends ThemeExtension<WumiDimens> {
  const WumiDimens({
    required this.xs,
    required this.sm,
    required this.md,
    required this.lg,
    required this.xl,
    required this.xxl,
    required this.radiusSm,
    required this.radiusMd,
    required this.radiusLg,
    required this.radiusXl,
  });

  // ── Spacing (4-pt base grid) ─────────────────────────────────
  final double xs;
  final double sm;
  final double md;
  final double lg;
  final double xl;
  final double xxl;

  // ── Border radius ────────────────────────────────────────────
  final double radiusSm;
  final double radiusMd;
  final double radiusLg;
  final double radiusXl;

  /// Default dimensions — matches sehatnaama AppSpacing values.
  static const WumiDimens defaults = WumiDimens(
    xs: 4.0,
    sm: 8.0,
    md: 16.0,
    lg: 24.0,
    xl: 32.0,
    xxl: 48.0,
    radiusSm: 8.0,
    radiusMd: 12.0,
    radiusLg: 16.0,
    radiusXl: 24.0,
  );

  @override
  WumiDimens copyWith({
    double? xs,
    double? sm,
    double? md,
    double? lg,
    double? xl,
    double? xxl,
    double? radiusSm,
    double? radiusMd,
    double? radiusLg,
    double? radiusXl,
  }) {
    return WumiDimens(
      xs: xs ?? this.xs,
      sm: sm ?? this.sm,
      md: md ?? this.md,
      lg: lg ?? this.lg,
      xl: xl ?? this.xl,
      xxl: xxl ?? this.xxl,
      radiusSm: radiusSm ?? this.radiusSm,
      radiusMd: radiusMd ?? this.radiusMd,
      radiusLg: radiusLg ?? this.radiusLg,
      radiusXl: radiusXl ?? this.radiusXl,
    );
  }

  @override
  WumiDimens lerp(WumiDimens? other, double t) {
    if (other is! WumiDimens) return this;
    return WumiDimens(
      xs: lerpDouble(xs, other.xs, t) ?? other.xs,
      sm: lerpDouble(sm, other.sm, t) ?? other.sm,
      md: lerpDouble(md, other.md, t) ?? other.md,
      lg: lerpDouble(lg, other.lg, t) ?? other.lg,
      xl: lerpDouble(xl, other.xl, t) ?? other.xl,
      xxl: lerpDouble(xxl, other.xxl, t) ?? other.xxl,
      radiusSm: lerpDouble(radiusSm, other.radiusSm, t) ?? other.radiusSm,
      radiusMd: lerpDouble(radiusMd, other.radiusMd, t) ?? other.radiusMd,
      radiusLg: lerpDouble(radiusLg, other.radiusLg, t) ?? other.radiusLg,
      radiusXl: lerpDouble(radiusXl, other.radiusXl, t) ?? other.radiusXl,
    );
  }
}

/// Convenience accessors on [BuildContext] for the Wumi theme extensions.
///
/// Usage: `context.wumiColors.labCritical` (fg) + `context.wumiColors.labCriticalBg`
/// (light tint) and `context.wumiDimens.md`.
/// The `!` assertions are intentional — if the extensions are not registered
/// on the ancestor ThemeData the app has a configuration error, not a runtime
/// error, and should fail loudly in development.
extension WumiThemeX on BuildContext {
  /// Access [WumiColors] from the nearest [Theme].
  WumiColors get wumiColors => Theme.of(this).extension<WumiColors>()!;

  /// Access [WumiDimens] from the nearest [Theme].
  WumiDimens get wumiDimens => Theme.of(this).extension<WumiDimens>()!;
}
