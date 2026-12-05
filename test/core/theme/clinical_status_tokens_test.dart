// ignore_for_file: avoid_print
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_color_scheme.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart';
import 'package:wumi_health/core/theme/app_theme_extension.dart';

/// D3-33 clinical-status + chart-marker token finalization (UI-SPEC §
/// "Clinical-Status Colors — D3-33 FINALIZATION"; DESIGN-SYSTEM §2.6).
///
/// The clinical hues are THEME-NEUTRAL (identical across all variants — a
/// critical value is never "gold") and vary ONLY by light vs dark surface. Each
/// status renders as a soft-tinted chip (fg + tint bg) or a chart marker
/// (shape + hue), never color-only (WCAG 1.4.1). `labAbnormal` is a REAL amber,
/// replacing the Phase-0 `textSecondary` placeholder — so the Plan-05 trends
/// markers/chip inherit the finalized amber with ZERO code change (they read the
/// `labAbnormal`/`labNormal` token by name).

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

void main() {
  const variants = ThemeVariant.values;

  // The dark tint bg is the theme `surface`; the sky-clinical dark surface is
  // the reference used for the UI-SPEC dark chip ratios (#0F313B).
  const darkSurface = AppColorTokens.skyDarkSurface;

  group('D3-33 — every clinical-status + chart-marker slot resolves (4×2)', () {
    for (final v in variants) {
      for (final b in Brightness.values) {
        test('WumiColors.fromVariant($v, $b) exposes the full status set', () {
          final c = WumiColors.fromVariant(v, b);
          // Chip foregrounds + tint backgrounds.
          expect(c.labNormal, isNotNull);
          expect(c.labNormalBg, isNotNull);
          expect(c.labAbnormal, isNotNull);
          expect(c.labAbnormalBg, isNotNull);
          expect(c.labCritical, isNotNull);
          expect(c.labCriticalBg, isNotNull);
          expect(c.pending, isNotNull);
          expect(c.pendingBg, isNotNull);
          expect(c.other, isNotNull);
          expect(c.otherBg, isNotNull);
          expect(c.consentGranted, isNotNull);
          expect(c.consentRevoked, isNotNull);
          // Chart markers.
          expect(c.chartMarkerNormal, isNotNull);
          expect(c.chartMarkerAbnormal, isNotNull);
          expect(c.chartMarkerCritical, isNotNull);
        });
      }
    }
  });

  group('D3-33 — clinical hues are THEME-NEUTRAL (identical across variants)',
      () {
    for (final b in Brightness.values) {
      test('$b: labNormal/labAbnormal/labCritical/pending equal across themes',
          () {
        final sky = WumiColors.fromVariant(ThemeVariant.skyClinical, b);
        final tng = WumiColors.fromVariant(ThemeVariant.tealNavyGold, b);
        final cp = WumiColors.fromVariant(ThemeVariant.cyanPeach, b);
        for (final Color Function(WumiColors) get in <Color Function(WumiColors)>[
          (c) => c.labNormal,
          (c) => c.labAbnormal,
          (c) => c.labCritical,
          (c) => c.pending,
          (c) => c.other,
          (c) => c.chartMarkerAbnormal,
          (c) => c.chartMarkerCritical,
        ]) {
          expect(get(sky), equals(get(tng)));
          expect(get(sky), equals(get(cp)));
        }
      });
    }
  });

  group('D3-33 — labAbnormal is a REAL amber, not the textSecondary placeholder',
      () {
    for (final v in variants) {
      test('$v light: labAbnormal == #92600A (≠ textSecondary)', () {
        final c = WumiColors.fromVariant(v, Brightness.light);
        expect(c.labAbnormal, equals(AppColorTokens.statusAbnormalFgLight));
        expect(c.labAbnormal, equals(const Color(0xFF92600A)));
        expect(c.labAbnormal, isNot(equals(c.textSecondary)));
      });
      test('$v dark: labAbnormal == #FBBF24 (≠ textSecondary)', () {
        final c = WumiColors.fromVariant(v, Brightness.dark);
        expect(c.labAbnormal, equals(AppColorTokens.statusAbnormalFgDark));
        expect(c.labAbnormal, equals(const Color(0xFFFBBF24)));
        expect(c.labAbnormal, isNot(equals(c.textSecondary)));
      });
    }
  });

  group('D3-33 — token values match the UI-SPEC hex (light + dark)', () {
    final c = WumiColors.fromVariant(ThemeVariant.skyClinical, Brightness.light);
    final d = WumiColors.fromVariant(ThemeVariant.skyClinical, Brightness.dark);

    test('labNormal #166534 on #DCFCE7 (light) / #4ADE80 (dark)', () {
      expect(c.labNormal, equals(const Color(0xFF166534)));
      expect(c.labNormalBg, equals(const Color(0xFFDCFCE7)));
      expect(d.labNormal, equals(const Color(0xFF4ADE80)));
    });
    test('labCritical #B91C1C on #FEE2E2 (light) / #F87171 (dark)', () {
      expect(c.labCritical, equals(const Color(0xFFB91C1C)));
      expect(c.labCriticalBg, equals(const Color(0xFFFEE2E2)));
      expect(d.labCritical, equals(const Color(0xFFF87171)));
    });
    test('pending/other neutral #475569 on #EEF2F4 (light) / #84A2A9 (dark)',
        () {
      expect(c.pending, equals(const Color(0xFF475569)));
      expect(c.pendingBg, equals(const Color(0xFFEEF2F4)));
      expect(c.other, equals(const Color(0xFF475569)));
      expect(d.pending, equals(const Color(0xFF84A2A9)));
    });
    test('chart markers: normal/abnormal/critical light + dark hex', () {
      expect(c.chartMarkerNormal, equals(const Color(0xFF15803D)));
      expect(c.chartMarkerAbnormal, equals(const Color(0xFFB45309)));
      expect(c.chartMarkerCritical, equals(const Color(0xFFDC2626)));
      expect(d.chartMarkerNormal, equals(const Color(0xFF4ADE80)));
      expect(d.chartMarkerAbnormal, equals(const Color(0xFFFBBF24)));
      expect(d.chartMarkerCritical, equals(const Color(0xFFF87171)));
    });
  });

  group('D3-33 — chip foregrounds meet WCAG AA on their tint bg (≥4.5:1)', () {
    final c = WumiColors.fromVariant(ThemeVariant.skyClinical, Brightness.light);
    final d = WumiColors.fromVariant(ThemeVariant.skyClinical, Brightness.dark);

    test('light chips: normal/abnormal/critical/neutral fg-on-tint ≥ 4.5:1', () {
      for (final pair in <(String, Color, Color)>[
        ('normal', c.labNormal, c.labNormalBg),
        ('abnormal', c.labAbnormal, c.labAbnormalBg),
        ('critical', c.labCritical, c.labCriticalBg),
        ('pending', c.pending, c.pendingBg),
      ]) {
        final ratio = _contrast(pair.$2, pair.$3);
        print('light ${pair.$1}: ${ratio.toStringAsFixed(2)}:1');
        expect(ratio, greaterThanOrEqualTo(4.5),
            reason: 'light ${pair.$1} chip must be ≥ 4.5:1');
      }
    });

    test('dark chips: fg-on-surface (#0F313B) ≥ 4.5:1', () {
      for (final pair in <(String, Color)>[
        ('normal', d.labNormal),
        ('abnormal', d.labAbnormal),
        ('critical', d.labCritical),
        ('pending', d.pending),
      ]) {
        final ratio = _contrast(pair.$2, darkSurface);
        print('dark ${pair.$1}: ${ratio.toStringAsFixed(2)}:1');
        expect(ratio, greaterThanOrEqualTo(4.5),
            reason: 'dark ${pair.$1} chip must be ≥ 4.5:1 on surface');
      }
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // D7-17 appointment statuses (07-UI-SPEC § Color). Phase 7 adds NO new hue:
  // six of the seven statuses reuse the clinical slots measured above.
  //
  // `booked` is the ONE brand-semantic pairing in the set — `primary` as a pill
  // FOREGROUND over `accentSoft`. Unlike the clinical hues it is PER-THEME, so
  // it MUST be measured in all variants × light+dark; the clinical groups
  // above legitimately measure Sky Clinical only because those hues are
  // theme-neutral. This is the M-042 family — the brand-semantic slots beside
  // the clinical ones are exactly what rotted undetected through three gates.
  // ─────────────────────────────────────────────────────────────────────────
  group('D7-17 — appointment status hues are AA in ALL 4 themes × light+dark',
      () {
    /// What `statusTintBg` paints in dark: the `fg` washed over the theme
    /// `surface` at alpha 0.05 (lib/core/widgets/status_pill.dart).
    Color darkPillBg(Color fg, Color surface) =>
        Color.alphaBlend(fg.withValues(alpha: 0.05), surface);

    /// The REAL resolved `surface` — read from the production scheme builder,
    /// not a hand-copied variant→token map that could drift from it. Deliberately
    /// `AppColorSchemes` and NOT `AppTheme.forVariant`: the latter builds the
    /// typography via `google_fonts`, which attempts a runtime font FETCH and
    /// throws in a pure (non-widget) test.
    Color surfaceOf(ThemeVariant v, Brightness b) => (b == Brightness.dark
            ? AppColorSchemes.dark(v)
            : AppColorSchemes.light(v))
        .surface;

    test('booked (primary on accentSoft) ≥ 4.5:1 in every palette and brightness', () {
      var worst = 99.0;
      var measured = 0;
      for (final v in variants) {
        for (final b in Brightness.values) {
          final c = WumiColors.fromVariant(v, b);
          final bg = b == Brightness.dark
              ? darkPillBg(c.primary, surfaceOf(v, b))
              : c.accentSoft;
          final ratio = _contrast(c.primary, bg);
          measured++;
          worst = math.min(worst, ratio);
          print('booked $v ${b.name}: ${ratio.toStringAsFixed(2)}:1');
          expect(ratio, greaterThanOrEqualTo(4.5),
              reason: 'booked chip ($v ${b.name}): primary ${c.primary} on '
                  '$bg = ${ratio.toStringAsFixed(2)}:1. If this ever goes red, '
                  'apply the 07-UI-SPEC fallback — booked → labNormal + '
                  'event_available + "Booked" — do NOT invent a hue '
                  '(DESIGN-SYSTEM §12).');
        }
      }
      // A 0-item pass is an UNRUN check (M-025).
      expect(measured, variants.length * Brightness.values.length);
      print('booked worst across palettes: ${worst.toStringAsFixed(2)}:1');
    });

    test('the other six statuses ride clinical slots that are already AA', () {
      // booked→primary, arrived→labAbnormal, fulfilled→labNormal,
      // cancelled→other, noshow→labCritical, pending/waitlist→pending.
      for (final v in variants) {
        for (final b in Brightness.values) {
          final c = WumiColors.fromVariant(v, b);
          final surface = surfaceOf(v, b);
          for (final pair in <(String, Color, Color)>[
            ('arrived', c.labAbnormal, c.labAbnormalBg),
            ('fulfilled', c.labNormal, c.labNormalBg),
            ('cancelled', c.other, c.otherBg),
            ('noshow', c.labCritical, c.labCriticalBg),
            ('pending/waitlist', c.pending, c.pendingBg),
          ]) {
            final bg = b == Brightness.dark
                ? darkPillBg(pair.$2, surface)
                : pair.$3;
            final ratio = _contrast(pair.$2, bg);
            expect(ratio, greaterThanOrEqualTo(4.5),
                reason: '${pair.$1} ($v ${b.name}) = '
                    '${ratio.toStringAsFixed(2)}:1');
          }
        }
      }
    });

    test(
        'the inline-marker register is AA — and the TINTED alternative is NOT '
        '(which is WHY the register exists)', () {
      // `forDependent` / `movedFrom` / `movedTo` carry a `textSecondary`
      // foreground. AppointmentMarker.register puts them INLINE: the label sits
      // on `surface` (AA), and `accentSoft` is only behind the ICON (a graphic,
      // 3.0 floor). Turning them into tinted pills would put the LABEL on
      // `accentSoft` — measured sub-AA in light in the three legacy palettes. This test
      // asserts BOTH halves, so if a token change ever makes the tinted form
      // AA-clean, this guard says so instead of silently keeping a stale
      // rationale.
      for (final v in variants) {
        for (final b in Brightness.values) {
          final c = WumiColors.fromVariant(v, b);
          final surface = surfaceOf(v, b);

          final shipped = _contrast(c.textSecondary, surface);
          expect(shipped, greaterThanOrEqualTo(4.5),
              reason: 'inline marker label ($v ${b.name}): textSecondary '
                  '${c.textSecondary} on surface $surface = '
                  '${shipped.toStringAsFixed(2)}:1');

          final tintedBg = b == Brightness.dark
              ? darkPillBg(c.textSecondary, surface)
              : c.accentSoft;
          final tinted = _contrast(c.textSecondary, tintedBg);
          // The glyph on the accentSoft tile is a meaningful graphic → 3.0.
          expect(tinted, greaterThanOrEqualTo(3.0),
              reason: 'inline marker ICON tile ($v ${b.name}) = '
                  '${tinted.toStringAsFixed(2)}:1 (WCAG 1.4.11 floor 3.0)');
          print('inline marker $v ${b.name}: label-on-surface '
              '${shipped.toStringAsFixed(2)} / icon-on-tile '
              '${tinted.toStringAsFixed(2)}');
          if (v == ThemeVariant.wumiHealth) {
            expect(tinted, greaterThanOrEqualTo(4.5),
                reason: 'The website palette supports readable text on its subtle accent surface.');
          } else if (b == Brightness.light) {
            expect(tinted, lessThan(4.5),
                reason: '$v light: textSecondary on accentSoft is now '
                    '${tinted.toStringAsFixed(2)}:1 — it used to be sub-AA, '
                    'which is the whole reason AppointmentMarker.register '
                    'exists. Re-open that decision deliberately; do not let '
                    'this rationale silently rot.');
          }
        }
      }
    });
  });
}
