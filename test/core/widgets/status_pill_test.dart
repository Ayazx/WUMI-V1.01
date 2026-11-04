import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/theme/app_theme_extension.dart';
import 'package:wumi_health/core/widgets/status_pill.dart';

/// DF-71 + W-14 regression guard: the shared [StatusPill] must keep every clinical
/// status foreground at WCAG AA (≥ 4.5:1) against its ACTUAL painted background in
/// both light and dark, across all three themes. In light the background is the given
/// light-tint token; in dark it washes the theme `surface` toward `fg` (never the light
/// tint — that renders the fg label ~1.3:1).
///
/// The core test MEASURES a real luminance-contrast ratio of the fg against the pill's
/// painted background (read back from the rendered widget). It does NOT assert the
/// production wash formula against a copy of itself — that lockstep test (the original
/// W-14 smell) moved with prod and let the C-2 sub-AA pill ship green.
void main() {
  // WCAG 2.x relative luminance + contrast ratio (sRGB, channels 0–1).
  double relativeLuminance(Color c) {
    double lin(double ch) => ch <= 0.03928
        ? ch / 12.92
        : math.pow((ch + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
  }

  double contrast(Color a, Color b) {
    final la = relativeLuminance(a);
    final lb = relativeLuminance(b);
    final hi = math.max(la, lb);
    final lo = math.min(la, lb);
    return (hi + 0.05) / (lo + 0.05);
  }

  const fg = Color(0xFFF87171); // statusCriticalFgDark
  const lightTint = Color(0xFFFEE2E2); // statusCriticalBgLight

  Widget host(ThemeData theme, {String label = 'Critical'}) => MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Center(
            child: StatusPill(
              label: label,
              fg: fg,
              lightTint: lightTint,
              icon: Icons.error,
            ),
          ),
        ),
      );

  BoxDecoration pillDecoration(WidgetTester tester, String label) {
    final container = tester.widget<Container>(
      find.ancestor(of: find.text(label), matching: find.byType(Container)),
    );
    return container.decoration! as BoxDecoration;
  }

  testWidgets('light: background is the light tint, no border', (tester) async {
    await tester.pumpWidget(host(AppTheme.light));
    final deco = pillDecoration(tester, 'Critical');
    expect(deco.color, lightTint);
    expect(deco.border, isNull);
  });

  testWidgets('dark: background washes surface (never the light tint) + has an edge',
      (tester) async {
    await tester.pumpWidget(host(AppTheme.dark));
    final deco = pillDecoration(tester, 'Critical');
    expect(deco.color, isNot(lightTint)); // the DF-71 regression
    expect(deco.border, isNotNull); // dark pills get a subtle fg edge
  });

  testWidgets('every clinical-status pair is ≥ 4.5:1 MEASURED against the painted '
      'background, both modes, all three themes', (tester) async {
    // The (fg, lightTint) pairs real StatusPill callers pass, resolved per theme.
    final slots = <String, ({Color fg, Color tint}) Function(WumiColors)>{
      'normal': (c) => (fg: c.labNormal, tint: c.labNormalBg),
      'abnormal': (c) => (fg: c.labAbnormal, tint: c.labAbnormalBg),
      'critical': (c) => (fg: c.labCritical, tint: c.labCriticalBg),
      'neutral/pending': (c) => (fg: c.pending, tint: c.pendingBg),
    };

    for (final variant in ThemeVariant.values) {
      for (final brightness in Brightness.values) {
        final colors = WumiColors.fromVariant(variant, brightness);
        for (final entry in slots.entries) {
          final p = entry.value(colors);
          await tester.pumpWidget(MaterialApp(
            // A bare Theme (not MaterialApp.theme) applies instantly — no AnimatedTheme
            // transition, so the painted background is the final resolved one.
            home: Theme(
              data: AppTheme.forVariant(variant, brightness: brightness),
              child: Scaffold(
                body: Center(
                  child: StatusPill(
                    label: 'x',
                    fg: p.fg,
                    lightTint: p.tint,
                    icon: Icons.circle,
                  ),
                ),
              ),
            ),
          ));
          final painted = pillDecoration(tester, 'x').color!;
          final ratio = contrast(p.fg, painted);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason: '$variant ${brightness.name} ${entry.key}: fg ${p.fg} on '
                'painted $painted = ${ratio.toStringAsFixed(2)}:1',
          );
        }
      }
    }
  });
}
