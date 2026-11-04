import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../theme/app_theme_extension.dart';
import 'status_pill.dart';

/// The shared **realtime-inbox kit** — the pieces the lab inbox, the pharmacy
/// inbox and the provider schedule all render identically.
///
/// Phase 6 built the pharmacy inbox by copying the shipped Phase-5 lab-inbox
/// file, and Phase 7 copied one more piece into the schedule. The clones were
/// body-identical but only sometimes name-identical, so a name grep found some
/// and missed others — the `_PriorityPill` / `_PriorityChip` escape again
/// (ledger **M-041**: diff `build()` BODIES, never identifiers). What lives
/// here is what a body diff proved the same:
///
/// * [AcceptButton] — `_AcceptButton` × 2 (lab, pharmacist), byte-identical.
/// * [NewItemsPill] — `_NewOrdersPill` (lab), `_NewScriptsPill` (pharmacist)
///   and `_ChangesPill` (schedule): three names, one widget. The schedule copy
///   is the one a name grep could never reach.
/// * [InboxLane] — `_Lane` × 2, identical apart from the row-model type, which
///   is why it is generic over `T` here.
/// * [NeedsAttentionStrip] — `_NeedsAttention` × 2, likewise.
///
/// What deliberately did NOT move: each feature's `_InboxRow` (the lab row
/// carries a labs avatar and leads with the test name under D5-31; the pharmacy
/// row has no avatar and leads with the App-ID under D6-28 — two different
/// masking rules, not one widget), and each feature's stat tile (they differ in
/// the stat-callout weight, with a comment saying why).
///
/// Tokens only (`context.wumiColors` / `context.wumiDimens`), light + dark,
/// WCAG-AA — every tinted surface goes through [statusTintBg] so the
/// mode-adaptive treatment is applied in exactly one place (DF-71).

/// The inline **Accept** button — the atomic claim affordance on an inbox row.
///
/// Owns its own per-row busy state so a slow claim disables only the row that
/// was tapped, and re-enables it even when the claim fails.
///
/// **The density is horizontal-only, and that is load-bearing.** The two copies
/// this replaces both used `VisualDensity.compact` under a comment promising a
/// "≥48dp tap" — but `ButtonStyleButton` derives the padded tap target as
/// `kMinInteractiveDimension + densityAdjustment`, and compact's adjustment is
/// −8 on BOTH axes, so the real target measured **40dp**, under the QUAL-01
/// floor. Compacting only the horizontal axis keeps the narrow button the dense
/// inbox row needs while restoring the full 48dp vertical target; the visual box
/// is unchanged (its content already exceeded the minimum height).
class AcceptButton extends StatefulWidget {
  const AcceptButton({super.key, required this.label, required this.onAccept});

  /// The localized action label ("Accept").
  final String label;

  /// The claim itself. Awaited; the button is disabled for its duration.
  final Future<void> Function() onAccept;

  @override
  State<AcceptButton> createState() => _AcceptButtonState();
}

class _AcceptButtonState extends State<AcceptButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onAccept();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: _busy ? null : _run,
      style: FilledButton.styleFrom(
        visualDensity: const VisualDensity(horizontal: -2),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      child: _busy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(widget.label),
    );
  }
}

/// The buffered-arrivals pill — "N new orders" / "N new prescriptions" /
/// "N schedule changes".
///
/// Announced as a live region so a screen-reader user hears that the queue
/// moved, and a button so they know it can be flushed.
class NewItemsPill extends StatelessWidget {
  const NewItemsPill({super.key, required this.label, required this.onTap});

  /// The localized, already-pluralised line.
  final String label;

  /// Flush the buffer (refetch) and scroll the host list back to the top.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    // Read here rather than threaded in from each host: the three copies this
    // replaces disagreed about where reduced motion came from (two took it as a
    // parameter, the schedule's read MediaQuery itself). One source is what
    // stops them drifting apart again.
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final pill = Semantics(
      liveRegion: true,
      button: true,
      label: label,
      child: Material(
        color: colors.primary,
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        elevation: 2,
        child: InkWell(
          borderRadius: BorderRadius.circular(dimens.radiusLg),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsetsDirectional.symmetric(
              horizontal: dimens.md,
              vertical: dimens.sm,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Symbols.arrow_upward, size: 16, color: onPrimary),
                SizedBox(width: dimens.xs),
                // Flexible + ellipsis, the `status_pill.dart` shape: a
                // `mainAxisSize.min` Row takes its children's NATURAL width and
                // overflows a narrower parent rather than shrinking. The pill
                // is pinned between two `md` insets, so a raised text scale or
                // a longer localized count is a real narrowing.
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: onPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Reduced motion degrades the entrance to a STATIC pill — never to nothing
    // (D6-45: the signal survives, only the animation goes).
    if (reduceMotion) return pill;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * -8),
          child: child,
        ),
      ),
      child: pill,
    );
  }
}

/// A labeled inbox lane — "Available · 4" / "New · 4" / "In progress · 2" —
/// with its rows, or its own empty line when it has none and one was supplied.
///
/// Generic over the row model [T]: the two lanes it replaces differed ONLY in
/// whether that was a lab order or a pharmacy script. The host builds its own
/// row via [rowBuilder], because the two row anatomies are deliberately
/// different (D5-31 vs D6-28 masking) and must stay that way.
class InboxLane<T> extends StatelessWidget {
  const InboxLane({
    super.key,
    required this.label,
    required this.icon,
    required this.rows,
    required this.emptyText,
    required this.rowBuilder,
  });

  /// The localized lane name; the count is appended here.
  final String label;

  /// The lane glyph, drawn at 18 in `primary`.
  final IconData icon;

  final List<T> rows;

  /// Shown when [rows] is empty. Pass `''` for a lane that should simply
  /// disappear when empty (the host already gates on `isNotEmpty`).
  final String emptyText;

  /// Builds one row. The `bottom: sm` gap between rows is added here.
  final Widget Function(T row) rowBuilder;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: colors.primary),
            SizedBox(width: dimens.xs),
            // Expanded, not a bare Text: the lane name sits above a full-width
            // list and has the whole width available, so it wraps instead of
            // overflowing the Row at a raised text scale.
            Expanded(
              child: Text(
                '$label · ${rows.length}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: dimens.sm),
        if (rows.isEmpty && emptyText.isNotEmpty)
          Padding(
            padding: EdgeInsetsDirectional.symmetric(vertical: dimens.sm),
            child: Text(
              emptyText,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
          )
        else
          for (final row in rows)
            Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
              child: rowBuilder(row),
            ),
      ],
    );
  }
}

/// The pinned "Needs attention · N" strip that leads an inbox.
///
/// The host passes the already-built [rows]; the strip owns the framed
/// critical-tinted container, the header line and the dividers between rows.
///
/// **The 0.14 wash is correct here and only here.** This strip draws its title
/// in `onSurface`, not in the status foreground, and `status_pill.dart`
/// documents the measurement: a 0.14 wash is AA for `onSurface` text but drops
/// an `fg`-text pill to ~4.2:1, which is why [StatusPill] itself uses the
/// smaller 0.05 alpha. Routing it through [statusTintBg] rather than
/// hand-rolling `Color.alphaBlend` keeps that single decision in one place
/// (DF-71) — the two copies this replaces each carried their own copy of the
/// branch.
class NeedsAttentionStrip extends StatelessWidget {
  const NeedsAttentionStrip({
    super.key,
    required this.title,
    required this.rows,
  });

  /// The localized "Needs attention · N …" line, announced as a live region.
  final String title;

  /// The already-built attention rows, in order.
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: statusTintBg(
          context,
          fg: colors.labCritical,
          lightTint: colors.labCriticalBg,
          alpha: 0.14,
        ),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        border: Border.all(color: colors.labCritical.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Symbols.notification_important,
                size: 18,
                color: colors.labCritical,
              ),
              SizedBox(width: dimens.xs),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: dimens.sm),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: dimens.md, color: colors.border),
            rows[i],
          ],
        ],
      ),
    );
  }
}
