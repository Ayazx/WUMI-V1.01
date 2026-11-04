import 'package:flutter/material.dart';

import '../theme/app_theme_extension.dart';
import 'status_pill.dart';

/// The neutral "this is not built yet" pill — the ONE copy.
///
/// It replaces two byte-identical private widgets that a name-based sweep could
/// never pair: `_SoonPill` on the shell quick-action card ("Soon") and
/// `_ComingLaterChip` on the pharmacist inventory tile ("Coming later"). Same
/// container, same tokens, same text style, two identifiers — exactly the
/// `_PriorityPill` / `_PriorityChip` escape DF-90 was opened for (ledger
/// **M-041**: diff `build()` BODIES, never identifiers). Founder rule: a widget
/// used in more than one place MUST be ONE shared widget (ENGINEERING.md §2
/// principle 8, memory `reusable-widgets-shared`).
///
/// It stays the QUIET register — it labels an honest gap (ENGINEERING.md §2.1), not
/// a clinical status — but it is painted with the D3-33 **neutral** pair
/// (`pending` on `pendingBg`), NOT `textSecondary` on `accentSoft`.
///
/// **That distinction is a measured AA requirement, not a preference.** The two
/// private widgets this replaced both painted `textSecondary` directly on an
/// `accentSoft` fill, which `scripts/wcag_audit.py` measures at **4.34 / 4.40 /
/// 4.25** across the three light themes — below the 4.5 floor in every one.
/// Collapsing them into a shared widget initially carried that defect INTO the
/// shared layer, which is the worst place for it. The neutral pair measures
/// **6.73** and is the slot the design system already defines for exactly this
/// "no strong signal" register.
///
/// It renders through [StatusPill] rather than re-implementing the container,
/// so it also inherits the `Flexible` + ellipsis that stops a long label
/// overflowing a narrow parent, and the mode-adaptive dark treatment.
///
/// The caller supplies the localized [label] ("Soon" / "Coming later"), so the
/// wording stays the host surface's decision.
class SoonPill extends StatelessWidget {
  const SoonPill({super.key, required this.label});

  /// The localized "not yet" wording for this surface.
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    // No icon: this is a quiet label, not a status triple.
    return StatusPill(
      label: label,
      fg: colors.pending,
      lightTint: colors.pendingBg,
    );
  }
}
