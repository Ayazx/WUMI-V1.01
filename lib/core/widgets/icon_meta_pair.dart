import 'package:flutter/material.dart';

import '../theme/app_theme_extension.dart';

/// The shared inline **meta pair** — a `textSecondary` glyph, an `xs` gap, and a
/// `bodyMedium` value — used for the small identity/context facts that sit under
/// a clinical header (App-ID, "34 yrs · Female", …).
///
/// This is the ONE copy. It replaces two body-identical private helpers that a
/// name-based sweep could never pair: `_DraftHeader._metaPair` (labs result
/// entry) and `_PrescriptionHeader._meta` (pharmacy dispense). They were the
/// same eight lines under different identifiers, so `grep _meta` found one and
/// missed the other — exactly the `_PriorityPill` / `_PriorityChip` escape DF-90
/// was opened for (ledger **M-041**: a token needle cannot match a paraphrase;
/// diff `build()` BODIES, never identifiers). Founder rule: a widget used in
/// more than one place MUST be ONE shared widget (ENGINEERING.md §2 principle 8,
/// memory `reusable-widgets-shared`).
///
/// The [Text] sits in a [Flexible] so the shape is safe wherever it lands. A
/// bare `mainAxisSize.min` Row lays its children out at their NATURAL width and
/// overflows a narrower parent instead of wrapping; `Flexible` hands the text
/// the remaining width so a long value wraps at spaces. It deliberately carries
/// NO `maxLines` / `TextOverflow.ellipsis` — the values here are identity
/// content, which must wrap rather than truncate.
class IconMetaPair extends StatelessWidget {
  const IconMetaPair({super.key, required this.icon, required this.value});

  /// The leading glyph, drawn at 16 in `textSecondary`.
  final IconData icon;

  /// The fact itself, drawn `bodyMedium` in the default text colour — it is
  /// content, not a caption, so it is not dimmed.
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: colors.textSecondary),
        SizedBox(width: dimens.xs),
        Flexible(
          child: Text(value, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    );
  }
}
