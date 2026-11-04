import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/password_policy.dart';
import '../../domain/password_strength.dart';

/// Live password-strength meter used inside the register (1.3) and reset (1.7)
/// forms (UI-SPEC 1.5 / AUTH-04 / D-46).
///
/// Renders a graded 4-segment bar + a text label + an icon — strength is NEVER
/// color-only (WCAG 1.4.1 / DESIGN-SYSTEM §9). The bar is announced to screen
/// readers as text ("Password strength: Fair"). Scoring is delegated to the
/// pure-Dart [PasswordStrength.score] (0–4) so the UI carries no scoring logic.
///
/// Flat (Treatment A floor rule): no elevation, no glass — this sits under a
/// form field and must stay calm-clinical legible.
class PasswordStrengthIndicator extends StatelessWidget {
  const PasswordStrengthIndicator({super.key, required this.password});

  /// The current password text. Empty → the bar is hidden (UI-SPEC 1.5 "empty").
  final String password;

  /// The strength threshold a password must MEET to be accepted (score ≥ this).
  /// Mirrored by the screens that gate submit on the same value.
  static const int minAcceptableScore = 2;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    if (password.isEmpty) {
      // No bar before the user types (UI-SPEC 1.5 empty state); reserve no space.
      return const SizedBox.shrink();
    }

    // DF-30 (founder, 2026-06-25): keep the bar at "Weak" until EVERY requirement
    // is met — showing "Fair/Good" while a rule (e.g. a symbol) is still unticked
    // on the checklist below read as counter-intuitive. Once the password
    // satisfies the full policy, show its real zxcvbn strength (Fair/Good/Strong).
    final score = PasswordPolicy.isSatisfied(password)
        ? PasswordStrength.score(password)
        : PasswordStrength.score(password).clamp(0, 1);
    final label = _label(l10n, score);
    final color = _color(colors, score);
    final icon = _icon(score);

    // 4 segments; filled count = score clamped into 0..4 then mapped so a non-empty
    // password always shows at least one segment of feedback.
    final filled = score.clamp(0, 4);

    return Semantics(
      label: l10n.authStrengthAnnounce(label),
      value: label,
      child: Padding(
        padding: EdgeInsetsDirectional.only(top: dimens.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: List.generate(4, (i) {
                return Expanded(
                  child: Container(
                    height: dimens.xs,
                    margin: EdgeInsetsDirectional.only(
                      end: i < 3 ? dimens.xs : 0,
                    ),
                    decoration: BoxDecoration(
                      color: i < filled ? color : colors.border,
                      borderRadius: BorderRadius.circular(dimens.radiusSm),
                    ),
                  ),
                );
              }),
            ),
            SizedBox(height: dimens.xs),
            Row(
              children: [
                Icon(icon, size: 16, color: color),
                SizedBox(width: dimens.xs),
                Text(
                  label,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: color),
                ),
              ],
            ),
            SizedBox(height: dimens.xs),
            Text(
              l10n.authStrengthHelper,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  String _label(AppLocalizations l10n, int score) => switch (score) {
        0 => l10n.authStrengthTooWeak,
        1 => l10n.authStrengthWeak,
        2 => l10n.authStrengthFair,
        3 => l10n.authStrengthGood,
        _ => l10n.authStrengthStrong,
      };

  // Color is paired with the icon + label above (never color-only). Weak →
  // errorRed, fair → accent, good/strong → primary/successGreen.
  Color _color(WumiColors colors, int score) => switch (score) {
        0 || 1 => colors.labCritical, // errorRed
        2 => colors.accent,
        3 => colors.primary,
        _ => colors.consentGranted, // successGreen
      };

  IconData _icon(int score) => switch (score) {
        0 || 1 => Icons.warning_amber_rounded,
        2 => Icons.info_outline,
        3 => Icons.check_circle_outline,
        _ => Icons.verified_outlined,
      };
}
