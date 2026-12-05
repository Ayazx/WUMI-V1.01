import 'package:flutter/material.dart';

/// Single source of truth for all `Color` hex literals.
///
/// Only this file may contain `Color(0xFF…)` literals (D-08). Theme tokens for the native variants and the website-aligned default.
///
/// DO NOT IMPORT `Color(0xFF…)` INTO ANY OTHER FILE — access tokens through
/// [AppTheme.forVariant] or `Theme.of(context)` extensions (`context.wumiColors`,
/// `colorScheme`). The Phase-0 Cyprus/Sand tokens are retired (DESIGN-SYSTEM §2.0).
///
/// Canonical values mirror `docs/DESIGN-SYSTEM.md` §2.1 (Sky
/// Clinical) and §2.7 (alternates) — the living design record is authoritative;
/// if this file and that doc disagree, the doc is corrected to match the code
/// in the same change (DESIGN-SYSTEM §0/§12).
///
/// Decisions: D-05, D-06, D-08, D-09, D-57 (theme foundation), DF-15.

/// The user-selectable app themes.
///
/// [wumiHealth] is the default for new preferences. Selected at runtime by
/// `themeVariantProvider` (persisted via WumiPrefs/SharedPreferences),
/// orthogonal to light/dark (`themeModeProvider`).
enum ThemeVariant {
  /// Sky-teal on pale sky-white + pastel-cyan accent.
  skyClinical,

  /// Navy chrome + teal actions + gold accent — institutional, authoritative.
  tealNavyGold,

  /// Cool cyan base + warm peach accent — fresh, modern, human.
  cyanPeach,

  /// Website Sky in light mode and Lagoon Ink in dark mode.
  wumiHealth,
}

/// Flat palette of `Color` constants for all three themes × {light, dark}.
///
/// Naming convention: prefixes `sky*` / `tng*` / `cp*` keep the three palettes
/// collision-free in one flat class (Dart has no meaningful nested
/// `abstract final class`; comment sections group them instead). Shared
/// semantic tokens (`errorRed`, `successGreen`, `white`) have no prefix.
abstract final class AppColorTokens {
  // Wumi website and workstation identity, paired by system brightness.
  static const paperBackground = Color(0xFFF2FAFC);
  static const paperSurface = Color(0xFFFFFFFF);
  static const paperInk = Color(0xFF12313A);
  static const paperMuted = Color(0xFF48656C);
  static const paperAccent = Color(0xFF0A6F6D);
  static const paperTint = Color(0xFFE7F1F0);
  static const paperBorder = Color(0x2B12313A);
  static const websiteFocusLight = Color(0xFF0D5C70);
  static const websiteFocusDark = Color(0xFF00CEC9);
  static const websiteLightControl = Color(0xFF71878C);
  static const websiteDarkControl = Color(0xFF778A86);
  static const websiteLightDisabled = Color(0xFFDFE9EB);
  static const websiteDarkDisabled = Color(0xFF263034);
  static const websiteDangerLight = Color(0xFFA5151D);
  static const websiteDangerDark = Color(0xFFFF8286);
  static const lagoonBackground = Color(0xFF0B0D0E);
  static const lagoonSurface = Color(0xFF121517);
  static const lagoonInk = Color(0xFFF4F8F5);
  static const lagoonMuted = Color(0xFF93A8A0);
  static const lagoonAccent = Color(0xFFC7FF2E);
  static const lagoonOnAccent = Color(0xFF0A0C05);
  static const lagoonTint = Color(0xFF102D2C);
  static const lagoonBorder = Color(0x2BD3EEEA);

  // ── Sky Clinical — light (DESIGN-SYSTEM §2.1) ────────────────────────
  /// Primary — CTAs, app bar, active nav, links, focus. White-on this ≈ 5:1.
  static const skyPrimary = Color(0xFF126E84);

  /// Pressed, health-card surface, hero gradient end.
  static const skyPrimaryDark = Color(0xFF0F5A6E);

  /// Scaffold / page background.
  static const skyBackground = Color(0xFFF2FAFC);

  /// Cards, input fills, bottom nav.
  static const skySurface = Color(0xFFFFFFFF);

  /// Body & headings.
  static const skyTextPrimary = Color(0xFF12313A);

  /// Hints, metadata, dividers, disabled.
  ///
  /// Darkened from `#5F7C83` at the Phase-6 UI Design Gate (2026-07-17): the
  /// original measured **4.47:1** on [skySurface] and **4.23:1** on
  /// [skyBackground] — both below the WCAG-AA 4.5 floor for text < 18pt, in the
  /// DEFAULT theme. `#5A767C` measures **4.86** / **4.60**. DESIGN-SYSTEM §9 had
  /// flagged `textSecondary` as the pairing to watch; nothing had measured it.
  /// Asserted by `test/core/theme/text_secondary_contrast_test.dart`.
  static const skyTextSecondary = Color(0xFF5A767C);

  /// Secondary highlight / status pill (on-accent text `#063C3C`).
  static const skyAccent = Color(0xFF8FE0E0);

  /// Icon-tile / chip background.
  static const skyAccentSoft = Color(0xFFE1F6F7);

  /// Hairline dividers, card borders.
  static const skyBorder = Color(0xFFE2EEF0);

  /// Text/icon on [skyPrimary].
  static const skyOnPrimary = Color(0xFFFFFFFF);

  // ── Sky Clinical — dark (DESIGN-SYSTEM §2.1, Dark column) ────────────
  static const skyDarkPrimary = Color(0xFF46C2D6);
  static const skyDarkPrimaryDark = Color(0xFF0B2A33);
  static const skyDarkBackground = Color(0xFF08222A);
  static const skyDarkSurface = Color(0xFF0F313B);
  static const skyDarkTextPrimary = Color(0xFFE7F4F7);
  static const skyDarkTextSecondary = Color(0xFF84A2A9);
  static const skyDarkAccent = Color(0xFF46C2D6);
  static const skyDarkAccentSoft = Color(0xFF143540);
  static const skyDarkBorder = Color(0xFF1B3B45);
  static const skyDarkOnPrimary = Color(0xFF04262E);

  // ── Teal · Navy · Gold — light (DESIGN-SYSTEM §2.7) ──────────────────
  /// Actions / CTA primary (teal).
  static const tngPrimary = Color(0xFF0F766E);

  /// App-bar chrome (navy) — the optional `chrome` slot; only this theme sets it.
  static const tngChrome = Color(0xFF1E3A5F);
  static const tngBackground = Color(0xFFEEF3F5);
  static const tngSurface = Color(0xFFFFFFFF);
  static const tngTextPrimary = Color(0xFF16252C);

  /// Darkened from `#5F727E` at the Phase-6 UI Design Gate (2026-07-17):
  /// **4.48:1** on [tngBackground] (below the AA 4.5 floor). `#5D707B` measures
  /// **5.16** on [tngSurface] / **4.61** on [tngBackground].
  static const tngTextSecondary = Color(0xFF5D707B);

  /// Gold accent (on-accent text `#3D2C06`).
  static const tngAccent = Color(0xFFC8962B);
  static const tngAccentSoft = Color(0xFFF6ECD6);
  static const tngBorder = Color(0xFFDDE6EA);
  static const tngOnPrimary = Color(0xFFFFFFFF);

  // ── Teal · Navy · Gold — dark (DESIGN-SYSTEM §2.7, Dark column) ──────
  static const tngDarkPrimary = Color(0xFF2DD4BF);
  static const tngDarkChrome = Color(0xFF122A3A);
  static const tngDarkBackground = Color(0xFF0A1822);
  static const tngDarkSurface = Color(0xFF122A3A);
  static const tngDarkTextPrimary = Color(0xFFE6EFF4);
  static const tngDarkTextSecondary = Color(0xFF84979F);
  static const tngDarkAccent = Color(0xFFD9A93A);
  static const tngDarkAccentSoft = Color(0xFF2C2A18);
  static const tngDarkBorder = Color(0xFF1E3346);
  static const tngDarkOnPrimary = Color(0xFF04302B);

  // ── Cyan · Peach — light (DESIGN-SYSTEM §2.7) ────────────────────────
  static const cpPrimary = Color(0xFF0E7490);
  static const cpPrimaryDark = Color(0xFF0B5A70);
  static const cpBackground = Color(0xFFF0FAFB);
  static const cpSurface = Color(0xFFFFFFFF);
  static const cpTextPrimary = Color(0xFF11313A);

  /// Darkened from `#5F7B82` at the Phase-6 UI Design Gate (2026-07-17):
  /// **4.26:1** on [cpBackground] (below the AA 4.5 floor). `#5B767D` measures
  /// **4.85** on [cpSurface] / **4.56** on [cpBackground].
  static const cpTextSecondary = Color(0xFF5B767D);

  /// Peach accent (on-accent text `#5A2410`).
  static const cpAccent = Color(0xFFF2A98C);
  static const cpAccentSoft = Color(0xFFFCEDE6);
  static const cpBorder = Color(0xFFE2EEF0);
  static const cpOnPrimary = Color(0xFFFFFFFF);

  // ── Cyan · Peach — dark (DESIGN-SYSTEM §2.7, Dark column) ────────────
  static const cpDarkPrimary = Color(0xFF38BED4);
  static const cpDarkPrimaryDark = Color(0xFF0A2A33);
  static const cpDarkBackground = Color(0xFF07212A);
  static const cpDarkSurface = Color(0xFF0E2F3A);
  static const cpDarkTextPrimary = Color(0xFFE6F4F6);
  static const cpDarkTextSecondary = Color(0xFF82A1A8);
  static const cpDarkAccent = Color(0xFFF5C4B3);
  static const cpDarkAccentSoft = Color(0xFF33241E);
  static const cpDarkBorder = Color(0xFF1B3A44);
  static const cpDarkOnPrimary = Color(0xFF04222A);

  // ── Shared semantic (all themes — DESIGN-SYSTEM §2.2) ────────────────
  /// Error / danger / destructive.
  static const errorRed = Color(0xFFEF4444);

  /// Success / normal / confirmed.
  static const successGreen = Color(0xFF22C55E);

  /// Pure white — generic surface/contrast helper.
  static const white = Color(0xFFFFFFFF);

  // ── Clinical-status — D3-33 FINALIZATION (DESIGN-SYSTEM §2.6) ─────────
  //
  // THEME-NEUTRAL clinical hues, shared across all three variants (a critical
  // value is never "gold" in one theme) — they vary ONLY by light vs dark
  // surface. Each status renders as a soft-tinted CHIP (tint bg + AA-dark
  // label/icon foreground) or a chart MARKER (shape + AA hue), never color-only
  // (WCAG 1.4.1). The exact hex + AA ratios are the UI-SPEC § "Clinical-Status
  // Colors — D3-33 FINALIZATION" values (mirrored into DESIGN-SYSTEM §2.6).
  //
  // Naming: `status<Slot><Fg|Bg>` for chip foreground/tint-bg pairs;
  // `chartMarker<Kind>` / `chartBand<Mode>` for the trend-graph marker hues.
  // `Light`/`Dark` suffix = the surface mode. `WumiColors.fromVariant` selects
  // the mode-correct value into the `labNormal/labAbnormal/labCritical/pending/
  // other` slots + the chart-marker slots.

  // labNormal — In-range / normal result (`check_circle` + "Normal").
  /// Light: #166534 on #DCFCE7 (6.49:1).
  static const statusNormalFgLight = Color(0xFF166534);
  static const statusNormalBgLight = Color(0xFFDCFCE7);

  /// Dark: #4ADE80 on `surface` (7.91:1).
  static const statusNormalFgDark = Color(0xFF4ADE80);

  // labAbnormal 🆕 — Out-of-range, non-urgent (`warning` + "Out of range").
  /// Light: #92600A on #FEF3C7 (4.84:1).
  static const statusAbnormalFgLight = Color(0xFF92600A);
  static const statusAbnormalBgLight = Color(0xFFFEF3C7);

  /// Dark: #FBBF24 on `surface` (8.26:1).
  static const statusAbnormalFgDark = Color(0xFFFBBF24);

  // labCritical — Critical / panic value (`error` + "Critical").
  /// Light: #B91C1C on #FEE2E2 (5.30:1).
  static const statusCriticalFgLight = Color(0xFFB91C1C);
  static const statusCriticalBgLight = Color(0xFFFEE2E2);

  /// Dark: #F87171 on `surface` (4.99:1).
  static const statusCriticalFgDark = Color(0xFFF87171);

  // pending 🆕 / other 🆕 — Pending / unclassified (`schedule` / `help`). These
  // share the neutral slate pairing (a status with no clinical urgency).
  /// Light: #475569 on #EEF2F4 (6.73:1).
  static const statusNeutralFgLight = Color(0xFF475569);
  static const statusNeutralBgLight = Color(0xFFEEF2F4);

  /// Dark: #84A2A9 on `surface` (5.07:1).
  static const statusNeutralFgDark = Color(0xFF84A2A9);

  // ── Chart-marker hues (trend graphs — shape + hue, never color-only; P8) ──
  // On the plot background (#FFFFFF light / #0F313B dark), ≥3:1 for graphics.
  /// Normal point (filled circle). Light #15803D (5.02:1) / Dark #4ADE80 (7.91:1).
  static const chartMarkerNormalLight = Color(0xFF15803D);
  static const chartMarkerNormalDark = Color(0xFF4ADE80);

  /// Out-of-range point (filled triangle). Light #B45309 (5.02:1) / Dark #FBBF24.
  static const chartMarkerAbnormalLight = Color(0xFFB45309);
  static const chartMarkerAbnormalDark = Color(0xFFFBBF24);

  /// Critical point (filled diamond). Light #DC2626 (4.83:1) / Dark #F87171.
  static const chartMarkerCriticalLight = Color(0xFFDC2626);
  static const chartMarkerCriticalDark = Color(0xFFF87171);
}
