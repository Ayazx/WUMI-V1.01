import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme_extension.dart';
import '../../../../core/widgets/status_pill.dart';

/// **THE** advisory card of this phase — a plain `surface` card, a
/// status-coloured 1px border, a title, a [StatusPill] and a body.
///
/// ## Why it is this shape and not a tint wash (07-DESIGN-GATE, binding)
///
/// The gate's finding 3 measured the alternative: a `StatusPill` sitting on the
/// 0.14 tint wash used by the "Needs attention" strip reads at **4.19:1**, which
/// FAILS WCAG AA. The card therefore keeps the theme's own `surface` behind the
/// pill so the pill renders at its rated D3-33 ratio, and carries the status
/// colour on the BORDER instead. The border is decorative — the pill's label and
/// icon carry the meaning (WCAG 1.4.1) — so the treatment is legible in light
/// and dark without a second colour system.
///
/// ## Why it is shared
///
/// Three surfaces in this feature need exactly this card: the self-overlap
/// warning (07-12, UI-SPEC surface 6), the force-overbook card (07-14, surface
/// 12) and the "hours you just closed already contain bookings" notice (07-14,
/// surface 13). Each is *advisory, not destructive* — a state the user is
/// allowed to proceed from. Writing it three times is the `_StatusChip`-times-
/// eight lesson (DF-71 / M-006 / memory `reusable-widgets-shared`): a copy
/// drifts, and a contrast fix becomes a cross-file hunt.
///
/// It is deliberately NOT `_Notice` from the provider schedule: that one is a
/// quiet neutral-border info strip with no pill and no title, which is a
/// different component with a different job.
class AdvisoryNoticeCard extends StatelessWidget {
  const AdvisoryNoticeCard({
    super.key,
    required this.title,
    required this.body,
    required this.pillLabel,
    required this.pillIcon,
    this.fg,
    this.lightTint,
    this.action,
    this.footnote,
  });

  final String title;
  final String body;
  final String pillLabel;
  final IconData pillIcon;

  /// The status register. Defaults to the `labAbnormal` amber pair — the
  /// "attention, not alarm" slot every current caller wants. Passed explicitly
  /// rather than derived so a future caller can carry a different status
  /// without forking the card.
  final Color? fg;
  final Color? lightTint;

  /// An optional inline action under the body (e.g. "Review them").
  final Widget? action;

  /// An optional quiet line under everything (e.g. "Recorded in the audit log
  /// with your name.").
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final foreground = fg ?? colors.labAbnormal;
    final tint = lightTint ?? colors.labAbnormalBg;

    return Semantics(
      liveRegion: true,
      container: true,
      child: Card(
        margin: EdgeInsetsDirectional.zero,
        color: theme.colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(dimens.radiusMd),
          side: BorderSide(color: foreground),
        ),
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(title, style: theme.textTheme.titleMedium),
                  ),
                  SizedBox(width: dimens.sm),
                  // The shared pill, never a hand-rolled copy (DF-90 / M-006).
                  StatusPill(
                    label: pillLabel,
                    fg: foreground,
                    lightTint: tint,
                    icon: pillIcon,
                  ),
                ],
              ),
              SizedBox(height: dimens.sm),
              Text(body, style: theme.textTheme.bodyMedium),
              if (action != null) ...[
                SizedBox(height: dimens.xs),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: action,
                ),
              ],
              if (footnote != null) ...[
                SizedBox(height: dimens.sm),
                Text(
                  footnote!,
                  // NEVER `opacity` for a de-emphasised string: opacity
                  // multiplies against whatever is behind it and drifts per
                  // surface. `textSecondary` is the AA-guarded token
                  // (07-DESIGN-GATE finding 2 + the token-layer contrast test).
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: colors.textSecondary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
