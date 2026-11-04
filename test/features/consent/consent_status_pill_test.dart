import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart' show ThemeVariant;
import 'package:wumi_health/core/theme/app_theme_extension.dart';
import 'package:wumi_health/features/consent/domain/consent_grant.dart';
import 'package:wumi_health/features/consent/presentation/consent_list_screen.dart';

// C-2 regression (deep code review 2026-07-13). The consent "Pending" pill mapped to
// `colors.accent` — a pale BACKGROUND token — as its foreground, rendering the label +
// icon at ~1.4:1 on the near-white card (invisible in the default Sky theme). A patient
// could not see that a provider had a pending access request. Fixed by mapping pending
// to the neutral/slate status slot (pending/pendingBg). See 05-REVIEW.md (C-2).
//
// This measures a REAL WCAG contrast ratio (not a copy of any production formula) of the
// pending pill's foreground against the light-mode painted background (the opaque tint).

double _relativeLuminance(Color c) {
  double lin(double ch) => ch <= 0.03928
      ? ch / 12.92
      : math.pow((ch + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
}

double _contrast(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test('C-2: consent "Pending" pill is WCAG-AA in light across all three themes '
      '(was ~1.4:1 with the accent bg-token used as the fg)', () {
    for (final variant in ThemeVariant.values) {
      final colors = WumiColors.fromVariant(variant, Brightness.light);
      final style = consentStatusPillStyle(ConsentStatus.pending, colors);
      // In light mode StatusPill paints the (opaque) tint as the background and draws
      // the label/icon in fg — so this fg-vs-tint ratio is the ratio a patient sees.
      final ratio = _contrast(style.fg, style.tint);
      expect(
        ratio,
        greaterThanOrEqualTo(4.5),
        reason: '$variant pending: fg ${style.fg} on tint ${style.tint} = '
            '${ratio.toStringAsFixed(2)}:1 (must be ≥ 4.5)',
      );
    }
  });

  test('C-2: the pending pill no longer uses the pale accent token as its fg', () {
    for (final variant in ThemeVariant.values) {
      final colors = WumiColors.fromVariant(variant, Brightness.light);
      final style = consentStatusPillStyle(ConsentStatus.pending, colors);
      expect(style.fg, isNot(colors.accent),
          reason: '$variant pending fg must not be the accent background token');
      expect(style.fg, colors.pending);
      expect(style.tint, colors.pendingBg);
    }
  });
}
