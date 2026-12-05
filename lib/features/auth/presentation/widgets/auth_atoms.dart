import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme_extension.dart';

/// Shared Treatment-A auth atoms reused across the auth funnel screens, so the
/// error/status presentation is consistent and never color-only (WCAG 1.4.1).

/// An announced, icon + text ERROR region (errorRed). Use for failed sign-in,
/// expired-link, etc. Always pairs the color with an icon and text.
class AuthErrorRegion extends StatelessWidget {
  const AuthErrorRegion({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 20, color: colors.labCritical),
          SizedBox(width: dimens.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: colors.labCritical),
            ),
          ),
        ],
      ),
    );
  }
}

/// An announced, icon + text NEUTRAL/INFO status region (used for the
/// enumeration-safe "reset sent" confirmation and other non-error states).
class AuthInfoRegion extends StatelessWidget {
  const AuthInfoRegion({
    super.key,
    required this.message,
    this.icon = Icons.info_outline,
    this.success = false,
  });

  final String message;
  final IconData icon;

  /// When true, renders with the success hue (e.g. "Password updated").
  final bool success;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final color = success ? colors.consentGranted : colors.primary;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: EdgeInsetsDirectional.all(dimens.md),
        decoration: BoxDecoration(
          color: colors.accentSoft,
          borderRadius: BorderRadius.circular(dimens.radiusMd),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(success ? Icons.check_circle_outline : icon,
                size: 20, color: color),
            SizedBox(width: dimens.sm),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A spinner sized for the 52 dp primary [ElevatedButton] busy state.
class AuthButtonSpinner extends StatelessWidget {
  const AuthButtonSpinner({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 22,
      height: 22,
      child: CircularProgressIndicator(
        strokeWidth: 2.5,
        color: DefaultTextStyle.of(context).style.color ??
            Theme.of(context).colorScheme.onPrimary,
      ),
    );
  }
}

/// Lightweight email format validator (the server is the authority). Returns a
/// localized message or null. Callers pass their own localized strings.
String? validateEmailFormat(
  String? value, {
  required String requiredMessage,
  required String invalidMessage,
}) {
  final v = value?.trim() ?? '';
  if (v.isEmpty) return requiredMessage;
  final ok = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v);
  return ok ? null : invalidMessage;
}

/// Masks an email for display ("alice@example.com" → "a•••@example.com"),
/// used on the verify-email screen so the full address isn't echoed.
String maskEmail(String email) {
  final at = email.indexOf('@');
  if (at <= 0) return email;
  final name = email.substring(0, at);
  final domain = email.substring(at);
  final head = name.characters.first;
  return '$head•••$domain';
}
