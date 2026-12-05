// ignore_for_file: avoid_print
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart';
import 'package:wumi_health/core/theme/app_theme_extension.dart';

/// `textSecondary` — the caption / metadata register — must meet WCAG AA on
/// BOTH light surfaces it is painted on, in EVERY theme (QUAL-01;
/// DESIGN-SYSTEM §9, which explicitly names `textSecondary` as the pairing to
/// watch).
///
/// **Why this file exists.** The Phase-6 UI Design Gate (2026-07-17) MEASURED
/// the shipped tokens for the first time and found the caption register below
/// the AA 4.5 floor for text < 18pt, in light mode, in ALL THREE themes:
///
/// | theme          | was       | on surface | on background |
/// |----------------|-----------|-----------:|--------------:|
/// | Sky Clinical   | `#5F7C83` |     4.47 ✗ |        4.23 ✗ |
/// | Teal·Navy·Gold | `#5F727E` |     5.01 ✓ |        4.48 ✗ |
/// | Cyan·Peach     | `#5F7B82` |     4.52 ✓ |        4.26 ✗ |
///
/// The tokens were darkened the minimum that clears AA with margin on the worst
/// surface. This test is the guard that stops them drifting back.
///
/// **This test MEASURES a real luminance-contrast ratio against the RESOLVED
/// surface** — it never asserts a production formula against a re-implementation
/// of itself (incident M-025: a lockstep test moves with prod and
/// proves nothing). Lighten any `*TextSecondary` token and this goes red.

/// Relative luminance per WCAG 2.1 (Color `.r/.g/.b` are doubles in [0,1]).
double _relativeLuminance(Color color) {
  double linearise(double c) =>
      c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * linearise(color.r) +
      0.7152 * linearise(color.g) +
      0.0722 * linearise(color.b);
}

double _contrast(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

/// WCAG AA floor for normal text (< 18pt / < 14pt bold). The caption register is
/// `bodySmall` 12 / `labelMedium` 12 — never large text, so 3:1 never applies.
const _aaText = 4.5;

/// Each theme's two light surfaces: cards (`surface`) and the scaffold
/// (`background`). A caption sits on both, so both must clear the floor.
const _lightSurfaces = <ThemeVariant, (Color, Color)>{
  ThemeVariant.skyClinical: (AppColorTokens.skySurface, AppColorTokens.skyBackground),
  ThemeVariant.tealNavyGold: (AppColorTokens.tngSurface, AppColorTokens.tngBackground),
  ThemeVariant.wumiHealth: (AppColorTokens.paperSurface, AppColorTokens.paperBackground),
  ThemeVariant.cyanPeach: (AppColorTokens.cpSurface, AppColorTokens.cpBackground),
};

const _darkSurfaces = <ThemeVariant, (Color, Color)>{
  ThemeVariant.skyClinical: (AppColorTokens.skyDarkSurface, AppColorTokens.skyDarkBackground),
  ThemeVariant.tealNavyGold: (AppColorTokens.tngDarkSurface, AppColorTokens.tngDarkBackground),
  ThemeVariant.wumiHealth: (AppColorTokens.lagoonSurface, AppColorTokens.lagoonBackground),
  ThemeVariant.cyanPeach: (AppColorTokens.cpDarkSurface, AppColorTokens.cpDarkBackground),
};

void main() {
  group('textSecondary meets WCAG AA on every surface it is painted on', () {
    for (final v in ThemeVariant.values) {
      test('$v light: caption ≥ 4.5:1 on BOTH surface and background', () {
        // The RESOLVED colour a screen actually receives via
        // `context.wumiColors.textSecondary` — not the raw constant.
        final fg = WumiColors.fromVariant(v, Brightness.light).textSecondary;
        final (surface, background) = _lightSurfaces[v]!;

        final onSurface = _contrast(fg, surface);
        final onBackground = _contrast(fg, background);
        print('$v light: surface ${onSurface.toStringAsFixed(2)}:1 · '
            'background ${onBackground.toStringAsFixed(2)}:1');

        expect(onSurface, greaterThanOrEqualTo(_aaText),
            reason: '$v light caption on surface must be ≥ 4.5:1');
        expect(onBackground, greaterThanOrEqualTo(_aaText),
            reason: '$v light caption on background must be ≥ 4.5:1 — this is '
                'the pairing that failed at 4.23–4.48 before 2026-07-17');
      });

      test('$v dark: caption ≥ 4.5:1 on BOTH surface and background', () {
        final fg = WumiColors.fromVariant(v, Brightness.dark).textSecondary;
        final (surface, background) = _darkSurfaces[v]!;

        final onSurface = _contrast(fg, surface);
        final onBackground = _contrast(fg, background);
        print('$v dark: surface ${onSurface.toStringAsFixed(2)}:1 · '
            'background ${onBackground.toStringAsFixed(2)}:1');

        expect(onSurface, greaterThanOrEqualTo(_aaText),
            reason: '$v dark caption on surface must be ≥ 4.5:1');
        expect(onBackground, greaterThanOrEqualTo(_aaText),
            reason: '$v dark caption on background must be ≥ 4.5:1');
      });
    }
  });

  group('the 2026-07-17 gate fix is pinned (regression guard)', () {
    test('light tokens are the measured post-fix values, not the failing ones',
        () {
      // Pin the exact hexes so a "tidy-up" that reverts them fails loudly here
      // as well as in the ratio assertions above.
      expect(AppColorTokens.skyTextSecondary, equals(const Color(0xFF5A767C)),
          reason: 'Sky Clinical caption — #5F7C83 measured 4.23 on background');
      expect(AppColorTokens.tngTextSecondary, equals(const Color(0xFF5D707B)),
          reason: 'Teal·Navy·Gold caption — #5F727E measured 4.48 on background');
      expect(AppColorTokens.cpTextSecondary, equals(const Color(0xFF5B767D)),
          reason: 'Cyan·Peach caption — #5F7B82 measured 4.26 on background');
    });

    test('every light caption clears the floor WITH margin (≥ 4.55)', () {
      // The pre-fix values failed by hundredths. Require real headroom so the
      // token cannot sit on a knife-edge again.
      for (final v in ThemeVariant.values) {
        final fg = WumiColors.fromVariant(v, Brightness.light).textSecondary;
        final (surface, background) = _lightSurfaces[v]!;
        expect(_contrast(fg, surface), greaterThanOrEqualTo(4.55));
        expect(_contrast(fg, background), greaterThanOrEqualTo(4.55));
      }
    });
  });
}
