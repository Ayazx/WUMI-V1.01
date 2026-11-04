import 'package:flutter/material.dart';

import '../theme/app_theme_extension.dart';

/// The shared inline status banner — an announced (`liveRegion`) icon + message
/// strip on the `accentSoft` tint, used above a list for a screen-level
/// offline/queued notice or a failed-action error.
///
/// This is the ONE widget four private `_InlineBanner` copies collapsed into
/// (timeline · medical info · vault · consent — ENGINEERING.md §2 principle 8 /
/// memory `reusable-widgets-shared`). They had already drifted in two ways a
/// name-based sweep could not see: two spelled the error glyph `Symbols.error`
/// and two `Icons.error_outline`, and all four tinted the NON-error message
/// `primary` while `AuthInfoRegion` — the same banner, rendered on
/// identity-capture — leaves it at the body colour. So one offline event looked
/// like two different things depending on which screen the patient was on.
///
/// The message WRAPS. A banner exists to deliver exactly this sentence, so it is
/// never truncated (founder rule); the icon top-aligns so it sits on the first
/// line of a message that runs to several.
///
/// Contrast measured against `accentSoft` in BOTH modes across all three themes
/// (WCAG-AA floor 4.5:1): the error message (`labCritical`) is 5.51–5.77:1 light
/// and 4.71–5.38:1 dark; the neutral message keeps the default body colour,
/// which is each theme's highest-contrast text pairing.
class InlineBanner extends StatelessWidget {
  const InlineBanner({
    super.key,
    required this.message,
    this.icon,
    this.isError = false,
  });

  /// The announced message. Wraps to as many lines as it needs.
  final String message;

  /// Overrides the default glyph — `error_outline` when [isError], `cloud_off`
  /// otherwise. The glyph always accompanies the text; the banner is never
  /// colour-only (WCAG 1.4.1).
  final IconData? icon;

  /// Renders the error register (`labCritical` icon + message) rather than the
  /// neutral one (`primary` icon + default body message).
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: EdgeInsetsDirectional.all(dimens.md),
        decoration: BoxDecoration(
          color: colors.accentSoft,
          borderRadius: BorderRadius.circular(dimens.radiusMd),
        ),
        child: Row(
          // `start`, so the glyph lands on the FIRST line of a wrapped message
          // instead of floating at its vertical centre.
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon ?? (isError ? Icons.error_outline : Icons.cloud_off),
              size: 20,
              color: isError ? colors.labCritical : colors.primary,
            ),
            SizedBox(width: dimens.sm),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  // Only the ERROR register tints the message. A neutral banner
                  // keeps the body colour so it reads identically here and in
                  // AuthInfoRegion on identity-capture — the drift this widget
                  // exists to end. (`copyWith(color: null)` is a no-op, which is
                  // exactly the "leave the default" this needs.)
                  color: isError ? colors.labCritical : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
