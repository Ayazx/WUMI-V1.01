import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../theme/app_theme_extension.dart';
import 'status_pill.dart';

/// The quiet "Reconnecting…" realtime affordance — the ONE copy.
///
/// It replaces three body-identical private `_ReconnectingBanner` classes — lab
/// home, pharmacist home and the provider schedule — that shared a NAME but not
/// a definition, so every mode-contrast or shape fix had to be applied three
/// times and one of them could silently drift. Founder rule: a widget used in
/// more than one place MUST be ONE shared widget (ENGINEERING.md §2 principle 8,
/// memory `reusable-widgets-shared`).
///
/// It is deliberately quiet: a `pending`-tinted lozenge on the mode-adaptive
/// [statusTintBg] surface, never a red alarm. A realtime socket dropping is not
/// a clinical event — the screen keeps its last-good queue, and the banner only
/// says so.
///
/// The [Text] sits in a [Flexible] with an ellipsis, matching
/// `status_pill.dart`: a `mainAxisSize.min` [Row] lays its children out at
/// their NATURAL width and simply overflows a narrower parent (a raised text
/// scale, or a longer localized label) instead of shrinking. The label is a
/// transient connection caption, not clinical content, so an ellipsis here is
/// the correct last resort.
class ReconnectingBanner extends StatelessWidget {
  const ReconnectingBanner({super.key, required this.label});

  /// The localized "Reconnecting…" line for this surface.
  final String label;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: EdgeInsetsDirectional.symmetric(
          horizontal: dimens.md,
          vertical: dimens.xs,
        ),
        decoration: BoxDecoration(
          color: statusTintBg(
            context,
            fg: colors.pending,
            lightTint: colors.pendingBg,
          ),
          borderRadius: BorderRadius.circular(dimens.radiusLg),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.wifi_tethering, size: 14, color: colors.pending),
            SizedBox(width: dimens.xs),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.pending,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
