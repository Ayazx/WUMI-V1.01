import 'package:flutter/material.dart';

import '../theme/app_theme_extension.dart';

/// The ONE role badge — the localized role noun (`roleLabel(l10n, role)` /
/// `l10n.rolePatient`) on the brand `accentSoft` tint.
///
/// Before this file the same badge existed at four sites in two different
/// bodies: two Material `Chip`s (the admin users list + the admin user detail)
/// and two byte-identical private `Container`s (the patient Profile hub + the
/// shared role Profile). A `clinic_admin` therefore saw two different renderings
/// of their own role in one session — the `Chip` default `onSurface` register on
/// `/admin/users`, the `primary`/w600 register on their profile. All four are
/// deleted; this is the only copy. Founder rule: a widget used in more than one
/// place MUST be ONE shared widget (ENGINEERING.md §2 principle 8, memory
/// `reusable-widgets-shared`, DF-71/DF-90) — the same collapse
/// `status_pill.dart` and `priority_chip.dart` already did for status/priority.
///
/// Contrast: the default [fg]/[tint] pair is `primary` on an OPAQUE `accentSoft`
/// fill, measured (2026-07-29) at 5.22 / 4.66 / 4.69 in light and 6.17 / 7.77 /
/// 6.72 in dark across Sky Clinical · Teal·Navy·Gold · Cyan·Peach — every one
/// above the WCAG-AA 4.5 floor for this 12sp/600 label. `accentSoft` is a real
/// per-mode token, never a translucent wash, so the ratio does not depend on
/// whatever happens to sit behind the chip.
class RoleChip extends StatelessWidget {
  const RoleChip({super.key, required this.label, this.fg, this.tint});

  /// The already-localized role noun (e.g. "Lab Technician").
  final String label;

  /// Label colour. Defaults to `context.wumiColors.primary` — pass a pair only
  /// for a surface the brand tint cannot sit on (e.g. an on-gradient header,
  /// which needs white-on-frosted-white).
  final Color? fg;

  /// Fill colour. Defaults to `context.wumiColors.accentSoft`. Always pass it
  /// TOGETHER with a matching [fg] — the two are one contrast pair.
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.sm,
        vertical: dimens.xs,
      ),
      decoration: BoxDecoration(
        color: tint ?? colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Flexible + ellipsis, exactly as `StatusPill` does. A
          // `mainAxisSize.min` Row takes its children's NATURAL width, so
          // without this the chip simply overflows (a red-striped
          // `RenderFlex overflowed by N pixels`) the moment a parent is
          // narrower than the label — which the longest role nouns
          // ("Lab Technician", "Hospital Admin") reach on a 320dp device at a
          // raised text scale. Every real role label fits at 1.0x, so this is
          // an overflow guard, not a truncation of the identity itself.
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: fg ?? colors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
