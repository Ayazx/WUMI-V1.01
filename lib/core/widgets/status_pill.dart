import 'package:flutter/material.dart';

import '../theme/app_theme_extension.dart';

/// Mode-adaptive background for a soft clinical-status surface (chip / badge /
/// banner).
///
/// - **Light:** the approved D3-33 light tint token ([lightTint], e.g.
///   `context.wumiColors.labCriticalBg`).
/// - **Dark:** a FAINT [fg] wash over the theme `surface` (default [alpha] 0.05).
///   The light-tint token itself must NEVER be painted as a dark-mode background
///   — it renders the [fg] label at ~1.3:1 (far below WCAG AA). Washing `surface`
///   toward [fg] keeps the [fg] label at its rated D3-33 ratio: at alpha 0.05 the
///   worst status (neutral / critical) is 4.67:1 across all three themes, still
///   ≥4.5:1 AA. (A 0.14 wash — fine for the `onSurface`-text "Needs attention"
///   strip — drops fg-text chips to ~4.2:1, so pills use the smaller alpha.)
///
/// Always pass the SAME [fg] the element uses for its label/icon. See DF-71 and
/// the 2026-07-13 dark-contrast incident notes.
Color statusTintBg(
  BuildContext context, {
  required Color fg,
  required Color lightTint,
  double alpha = 0.05,
}) {
  final theme = Theme.of(context);
  return theme.brightness == Brightness.dark
      ? Color.alphaBlend(
          fg.withValues(alpha: alpha), theme.colorScheme.surface)
      : lightTint;
}

/// A subtle [fg]-tinted edge for a status surface in DARK mode only (gives a
/// faint-fill pill a visible boundary when it sits near `surface`); `null` in
/// light, so light chips stay borderless exactly as before. The [fg] label +
/// icon carry the status meaning, so this border is decorative (WCAG 1.4.1 is
/// satisfied by the text/icon, not the edge).
BoxBorder? statusTintBorder(BuildContext context, Color fg) =>
    Theme.of(context).brightness == Brightness.dark
        ? Border.all(color: fg.withValues(alpha: 0.4))
        : null;

/// The shared clinical-status pill — an optional [icon] + [label] in the [fg]
/// register on a mode-adaptive tint (see [statusTintBg]).
///
/// This is the ONE widget the per-screen `_StatusChip` / `_FlagChip` /
/// `_PriorityChip` / `_StatusPill` duplicates collapse into (DF-71, founder rule
/// "reusable widgets must be shared"). Callers pass the D3-33 foreground +
/// light-tint pair (`fg: colors.labCritical, lightTint: colors.labCriticalBg`);
/// the mode-correct dark treatment is applied here so every status surface stays
/// WCAG-AA in both light and dark.
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.fg,
    required this.lightTint,
    this.icon,
  });

  /// The status text (rendered `labelSmall`, 600, in [fg]).
  final String label;

  /// The mode-correct status foreground (e.g. `context.wumiColors.labCritical`).
  /// Used for the label, the [icon], and the dark-mode tint + border.
  final Color fg;

  /// The light-mode tint token (e.g. `context.wumiColors.labCriticalBg`). In
  /// dark this is ignored in favour of the [statusTintBg] wash.
  final Color lightTint;

  /// Optional leading glyph. Omit for a text-only pill.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.sm,
        vertical: dimens.xs / 2,
      ),
      decoration: BoxDecoration(
        color: statusTintBg(context, fg: fg, lightTint: lightTint),
        borderRadius: BorderRadius.circular(dimens.radiusSm),
        border: statusTintBorder(context, fg),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            SizedBox(width: dimens.xs / 2),
          ],
          // Flexible + ellipsis, matching the sibling `PriorityChip` /
          // `AppointmentStatusChip` in priority_chip.dart, which already do
          // exactly this. Without it a `mainAxisSize.min` Row takes its
          // children's NATURAL width and simply overflows when the parent is
          // narrower — measured on the provider Schedule tab, where the row's
          // time gutter and LifecycleActions leave this pill ~55dp and every
          // status pill overflowed by 31px. An overflow is not cosmetic: the
          // clipped part of the label is content the clinician cannot read.
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
