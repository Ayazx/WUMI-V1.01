// ignore_for_file: avoid_print
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/theme/app_theme_extension.dart';

// NOTE: The "no hex literals outside the token file" check is a STRUCTURAL
// grep run in CI, NOT a flutter_test assertion. It runs as:
//   grep -rn "Color(0xFF" lib/ | grep -v app_color_tokens.dart
// and fails if any match is found. See .github/workflows/ci.yml
// (step: "Check: no hex literals outside app_color_tokens.dart").
// This test file instead asserts the token VALUES directly.
//
// Updated for D-57: the Cyprus/Sand palette is retired; the app ships the
// 3-theme system (Sky Clinical default + Teal·Navy·Gold + Cyan·Peach).

/// Relative luminance per WCAG 2.1 formula.
///
/// Uses the new Color API: `.r`, `.g`, `.b` return a double in [0.0, 1.0].
double _relativeLuminance(Color color) {
  double linearise(double c) {
    return c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * linearise(color.r) +
      0.7152 * linearise(color.g) +
      0.0722 * linearise(color.b);
}

double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  // ── Pure color-value tests (no flutter rendering required) ──────────────────

  group('AppColorTokens — Sky Clinical default palette (FND-02, D-57)', () {
    test('skyPrimary == Color(0xFF126E84)', () {
      expect(AppColorTokens.skyPrimary, equals(const Color(0xFF126E84)));
    });

    test('skyBackground == Color(0xFFF2FAFC)', () {
      expect(AppColorTokens.skyBackground, equals(const Color(0xFFF2FAFC)));
    });

    test('white-on-skyPrimary contrast >= 4.5:1 (WCAG AA)', () {
      // DESIGN-SYSTEM §2.1: white-on-#126E84 ≈ 5:1.
      final ratio =
          _contrastRatio(AppColorTokens.skyOnPrimary, AppColorTokens.skyPrimary);
      print('white/skyPrimary contrast ratio: ${ratio.toStringAsFixed(2)}:1');
      expect(ratio, greaterThanOrEqualTo(4.5),
          reason:
              'White-on-skyPrimary must be >= 4.5:1 (WCAG AA). '
              'Actual: ${ratio.toStringAsFixed(2)}:1');
    });
  });

  group('ThemeVariant enum (D-57)', () {
    test('keeps existing stored variant names and includes the website palette', () {
      expect(ThemeVariant.values, hasLength(4));
      expect(
        ThemeVariant.values.map((v) => v.name).toList(),
        equals(['skyClinical', 'tealNavyGold', 'cyanPeach', 'wumiHealth']),
      );
    });
  });

  // ── ThemeData tests — use testWidgets so AppBarTheme / google_fonts
  //    async errors are handled by the test binding rather than crashing.   ──
  //
  // google_fonts attempts to load Figtree/NotoSans from the network in tests;
  // the font-load failure is a non-fatal error that the test binding logs but
  // does NOT cause a test failure. ThemeData construction itself (useMaterial3,
  // extensions) is synchronous and always succeeds.
  // ─────────────────────────────────────────────────────────────────────────────

  group('AppTheme.forVariant — ThemeExtension registration (FND-02, D-57)', () {
    testWidgets('light theme registers WumiColors + WumiDimens',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forVariant(ThemeVariant.skyClinical),
          home: Builder(builder: (context) {
            expect(Theme.of(context).extension<WumiColors>(), isNotNull,
                reason: 'WumiColors must be registered');
            expect(Theme.of(context).extension<WumiDimens>(), isNotNull,
                reason: 'WumiDimens must be registered');
            return const SizedBox.shrink();
          }),
        ),
      );
    });

    testWidgets('dark theme registers WumiColors + WumiDimens', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          darkTheme: AppTheme.forVariant(
            ThemeVariant.skyClinical,
            brightness: Brightness.dark,
          ),
          themeMode: ThemeMode.dark,
          home: Builder(builder: (context) {
            expect(Theme.of(context).extension<WumiColors>(), isNotNull);
            expect(Theme.of(context).extension<WumiDimens>(), isNotNull);
            return const SizedBox.shrink();
          }),
        ),
      );
    });

    testWidgets('Sky Clinical light primary is #126E84', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forVariant(ThemeVariant.skyClinical),
          home: Builder(builder: (context) {
            expect(Theme.of(context).colorScheme.primary,
                equals(AppColorTokens.skyPrimary));
            return const SizedBox.shrink();
          }),
        ),
      );
    });

    testWidgets('switching variant changes the primary color', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forVariant(ThemeVariant.tealNavyGold),
          home: Builder(builder: (context) {
            // Teal·Navy·Gold primary (teal) differs from Sky Clinical's.
            final p = Theme.of(context).colorScheme.primary;
            expect(p, equals(AppColorTokens.tngPrimary));
            expect(p, isNot(equals(AppColorTokens.skyPrimary)));
            return const SizedBox.shrink();
          }),
        ),
      );
    });

    testWidgets('WumiColors clinical semantics are correct', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forVariant(ThemeVariant.skyClinical),
          home: Builder(builder: (context) {
            final ext = Theme.of(context).extension<WumiColors>()!;
            // D3-33 FINALIZED (DESIGN-SYSTEM §2.6): the clinical-status slots are
            // now AA-verified chip FOREGROUNDS (light mode here), not the raw
            // brand green/red — `labNormal` #166534 / `labCritical` #B91C1C, and
            // consent status mirrors them. See clinical_status_tokens_test.dart.
            expect(ext.labNormal, equals(AppColorTokens.statusNormalFgLight));
            expect(ext.labCritical, equals(AppColorTokens.statusCriticalFgLight));
            expect(ext.consentGranted, equals(ext.labNormal));
            expect(ext.consentRevoked, equals(ext.labCritical));
            // labAbnormal is now a real amber (was the textSecondary placeholder).
            expect(ext.labAbnormal, equals(AppColorTokens.statusAbnormalFgLight));
            expect(ext.labAbnormal, isNot(equals(ext.textSecondary)));
            // Brand-semantic primary is wired from the variant.
            expect(ext.primary, equals(AppColorTokens.skyPrimary));
            return const SizedBox.shrink();
          }),
        ),
      );
    });

    testWidgets('forVariant produces Material 3', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forVariant(ThemeVariant.skyClinical),
          home: Builder(builder: (context) {
            expect(Theme.of(context).useMaterial3, isTrue);
            return const SizedBox.shrink();
          }),
        ),
      );
    });

    test('WumiDimens defaults have expected spacing values', () {
      const d = WumiDimens.defaults;
      expect(d.xs, equals(4.0));
      expect(d.sm, equals(8.0));
      expect(d.md, equals(16.0));
      expect(d.lg, equals(24.0));
    });
  });
}
