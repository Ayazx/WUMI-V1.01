import 'package:flutter/material.dart';

/// Which canonical Wumi brand lockup to render (DESIGN-SYSTEM §1.2).
///
/// The mark is a FIXED asset — never recolored, redrawn, re-typeset, or
/// substituted. Both files live in `assets/brand/` (declared in pubspec.yaml).
enum WumiLogoVariant {
  /// The primary lockup (cursive "Wumi" + arc & dot over "HEALTH"). The app's
  /// default logo everywhere: splash, login/onboarding, app-bar brand, empty
  /// states. File: `assets/brand/wumi-health-primary.png`.
  primary,

  /// The compact square Wumi brand mark (icon only) for health cards, compact
  /// nav/shell headers, and tight surfaces. File: `assets/brand/wumi-mark.png`.
  mark,

  /// The primary lockup PLUS "Private Limited" — LEGAL/CORPORATE surfaces only
  /// (letterhead, invoices, consent/PDF exports). NOT the in-app brand.
  /// File: `assets/brand/wumi-health-corporate.png`.
  corporate,
}

/// Renders the official Wumi Health brand mark from the canonical
/// `assets/brand/` files — the ONLY sanctioned way to show the logo in-app
/// (ENGINEERING.md §6 / UI-CONVENTIONS §3.1 / DESIGN-SYSTEM §1.2).
///
/// HARD RULE: never recolor, stretch, skew, add shadows/effects, or substitute
/// an AI-generated / text-only wordmark. This widget always loads the real PNG;
/// it only sizes it (preserving aspect ratio via `BoxFit.contain`) and attaches
/// an accessible label.
///
/// Phase 1 scope: the auth screens use the [WumiLogoVariant.primary] mark.
///
/// DF-16 (founder-approved 2026-06-22 — PATH B, §6-safe fallback): a dedicated
/// dark/reversed lockup `assets/brand/wumi-health-dark.png` does NOT yet exist
/// (only `wumi-health-primary.png` + `wumi-health-corporate.png` ship in
/// `assets/brand/`, confirmed against the original brand source). So in dark
/// mode this widget keeps rendering the PRIMARY mark unchanged — NO colour-filter,
/// NO image-filter, NO colour-matrix inversion, NO redraw of the brand mark
/// (ENGINEERING.md §6 absolute prohibition). On a teal/gradient dark surface the primary PNG is acceptable as
/// a Phase-1 placeholder. This widget is the seam the real dark variant slots into:
// TODO(DF-16): when the founder provides assets/brand/wumi-health-dark.png, add a
// WumiLogoVariant.dark (or brightness branch) returning that asset in dark mode —
// never a runtime colour transform of the primary mark.
class WumiLogo extends StatelessWidget {
  const WumiLogo({
    super.key,
    this.height = 72,
    this.variant = WumiLogoVariant.primary,
    this.semanticLabel = 'Wumi Health',
  });

  /// Compact icon-only brand mark for health cards and compact shell/nav headers.
  const WumiLogo.mark({
    super.key,
    this.height = 28,
    this.semanticLabel = 'Wumi Health',
  }) : variant = WumiLogoVariant.mark;

  /// Rendered height in logical pixels. Width is derived from the asset's aspect
  /// ratio (`BoxFit.contain`), so the mark is never distorted.
  final double height;

  /// Which canonical lockup to show (default: the primary in-app mark).
  final WumiLogoVariant variant;

  /// Accessible label announced by screen readers (WCAG — DESIGN-SYSTEM §9).
  final String semanticLabel;

  String get _assetPath => switch (variant) {
        WumiLogoVariant.primary => 'assets/brand/wumi-health-primary.png',
        WumiLogoVariant.mark => 'assets/brand/wumi-mark.png',
        WumiLogoVariant.corporate => 'assets/brand/wumi-health-corporate.png',
      };

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      _assetPath,
      width: height,
      height: height,
      fit: BoxFit.contain,
      semanticLabel: semanticLabel,
      // Downsample to roughly the rendered height (the source PNG is 4500px) so
      // low-end Android doesn't decode a huge bitmap for a small logo
      // (QUAL-02 / DESIGN-SYSTEM §6). devicePixelRatio-aware.
      cacheHeight:
          (height * MediaQuery.devicePixelRatioOf(context)).round(),
    );
  }
}
