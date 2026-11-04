import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/password_policy.dart';

/// Live password-requirements checklist (DF-30) shown under the password field on
/// the register (1.3) and reset (1.7) forms, beneath the strength meter.
///
/// Renders one row per [PasswordRule] with a live ✓ (met) / ○ (not yet) — the
/// authoritative CLIENT view of the ONE canonical policy that mirrors the GoTrue
/// SERVER (client == server, so a password the user is allowed to submit is never
/// rejected by the server — the founder UAT #8 fix). State is conveyed by an ICON
/// + text + a screen-reader status, NEVER color alone (WCAG 1.4.1 / DESIGN-SYSTEM
/// §9). Flat (Treatment A floor rule): no elevation/glass — it sits under a field.
///
/// Always visible (even empty → all rows pending) so the rules are never opaque —
/// the founder's complaint was that the policy was hidden until a server reject.
class PasswordRequirementsChecklist extends StatelessWidget {
  const PasswordRequirementsChecklist({super.key, required this.password});

  /// The current password text; each rule re-evaluates live as the user types.
  final String password;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final rules = PasswordPolicy.evaluate(password);

    return Padding(
      padding: EdgeInsetsDirectional.only(top: dimens.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.authPwRequirementsTitle,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textSecondary),
          ),
          SizedBox(height: dimens.xs),
          for (final entry in rules)
            _RequirementRow(label: _label(l10n, entry.rule), met: entry.met),
        ],
      ),
    );
  }

  String _label(AppLocalizations l10n, PasswordRule rule) => switch (rule) {
        PasswordRule.minLength => l10n.authPwReqMinLength,
        PasswordRule.lower => l10n.authPwReqLower,
        PasswordRule.upper => l10n.authPwReqUpper,
        PasswordRule.digit => l10n.authPwReqDigit,
        PasswordRule.special => l10n.authPwReqSpecial,
      };
}

class _RequirementRow extends StatelessWidget {
  const _RequirementRow({required this.label, required this.met});

  final String label;
  final bool met;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    // Met → green check; not-yet → muted neutral ring (NOT red — a pending rule
    // is not an error; red is reserved for genuine error states).
    final color = met ? colors.consentGranted : colors.textSecondary;
    final icon = met ? Icons.check_circle : Icons.radio_button_unchecked;
    final textStyle = met
        ? Theme.of(context).textTheme.bodySmall
        : Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(color: colors.textSecondary);

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
      child: Semantics(
        // Status is spoken, not implied by hue (WCAG 1.4.1).
        label: '$label — ${met ? l10n.authPwReqMet : l10n.authPwReqUnmet}',
        excludeSemantics: true,
        child: Row(
          children: [
            Icon(icon, size: 16, color: color),
            SizedBox(width: dimens.xs),
            Expanded(child: Text(label, style: textStyle)),
          ],
        ),
      ),
    );
  }
}
