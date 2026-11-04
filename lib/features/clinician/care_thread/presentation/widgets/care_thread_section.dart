import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../../core/l10n/app_date_format.dart';
import '../../../../../core/theme/app_theme_extension.dart';
import '../../../../../core/widgets/status_pill.dart';
import '../../../../../l10n/app_localizations.dart';
import '../../../../timeline/domain/timeline_entry.dart';
import '../../domain/care_thread.dart';

/// The D4-35/36 care-thread **connected vertical spine** (approved composition ⑪,
/// Treatment **B · Warm Depth**): later ↑ items above, the current visit highlighted
/// in the middle, earlier ↓ items below — each its OWN tappable card (its own id).
///
/// Tokens-only via `context.wumiColors.*` / `context.wumiDimens.*` (light + dark AA);
/// `onTapItem` navigates a card through to its detail, `onRefill` (doctor-only, on a
/// prescription card) starts a refill FROM this visit.
class CareThreadSection extends StatelessWidget {
  const CareThreadSection({
    super.key,
    required this.thread,
    required this.onTapItem,
    this.onRefill,
  });

  final CareThread thread;
  final void Function(CareThreadItem item) onTapItem;
  final void Function(CareThreadItem item)? onRefill;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    final later = thread.laterItems;
    final current = thread.currentItem;
    final earlier = thread.earlierItems;

    // The ordered spine: later (after ↑) → current → earlier (before ↓). The first
    // node draws no rail above; the last draws none below (a clean, connected spine).
    final nodes = <CareThreadItem>[
      ...later,
      if (current != null) current,
      ...earlier,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (later.isNotEmpty) ...[
          _DirectionLabel(
            icon: Symbols.arrow_upward,
            label: l10n.careThreadLaterHeader,
          ),
          SizedBox(height: dimens.xs),
        ],
        for (var i = 0; i < nodes.length; i++) ...[
          // The "Before" divider is inserted right before the first earlier item.
          if (current != null &&
              earlier.isNotEmpty &&
              nodes[i] == earlier.first) ...[
            SizedBox(height: dimens.xs),
            _DirectionLabel(
              icon: Symbols.arrow_downward,
              label: l10n.careThreadEarlierHeader,
            ),
            SizedBox(height: dimens.xs),
          ],
          _ThreadNode(
            item: nodes[i],
            isFirst: i == 0,
            isLast: i == nodes.length - 1,
            onTap: () => onTapItem(nodes[i]),
            onRefill: onRefill,
          ),
        ],
      ],
    );
  }
}

/// A tiny "After ↑" / "Before ↓" direction marker (icon + text — never color-only).
class _DirectionLabel extends StatelessWidget {
  const _DirectionLabel({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: dimens.lg),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: colors.textSecondary),
          SizedBox(width: dimens.xs),
          Text(
            label.toUpperCase(),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colors.textSecondary,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// One spine node — a left rail (a continuous vertical line + a dot) beside a
/// tappable card. The current visit's card is highlighted (primary border + soft
/// fill); every other card is a solid Warm-Depth surface.
class _ThreadNode extends StatelessWidget {
  const _ThreadNode({
    required this.item,
    required this.isFirst,
    required this.isLast,
    required this.onTap,
    this.onRefill,
  });

  final CareThreadItem item;
  final bool isFirst;
  final bool isLast;
  final VoidCallback onTap;
  final void Function(CareThreadItem item)? onRefill;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final l10n = AppLocalizations.of(context)!;

    final canRefill =
        onRefill != null && item.entryType == TimelineEntryType.prescription;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── The rail (line + dot) ───────────────────────────────────────────
          SizedBox(
            width: 24,
            child: Column(
              children: [
                // Line above the dot (hidden on the first node).
                Expanded(
                  child: Center(
                    child: Container(
                      width: 2,
                      color: isFirst ? Colors.transparent : colors.border,
                    ),
                  ),
                ),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: item.isCurrent ? colors.primary : colors.accentSoft,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.primary, width: 2),
                  ),
                ),
                // Line below the dot (hidden on the last node).
                Expanded(
                  child: Center(
                    child: Container(
                      width: 2,
                      color: isLast ? Colors.transparent : colors.border,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: dimens.sm),
          // ── The card ────────────────────────────────────────────────────────
          Expanded(
            child: Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
              child: Material(
                color: item.isCurrent
                    ? colors.accentSoft
                    : Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(dimens.radiusLg),
                child: InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(dimens.radiusLg),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(dimens.radiusLg),
                      border: Border.all(
                        color: item.isCurrent ? colors.primary : colors.border,
                        width: item.isCurrent ? 2 : 1,
                      ),
                    ),
                    padding: EdgeInsetsDirectional.all(dimens.md),
                    child: Row(
                      children: [
                        Container(
                          padding: EdgeInsetsDirectional.all(dimens.xs),
                          decoration: BoxDecoration(
                            color: colors.accentSoft,
                            borderRadius: BorderRadius.circular(
                              dimens.radiusSm,
                            ),
                          ),
                          child: Icon(
                            _iconFor(item),
                            size: 18,
                            color: colors.primary,
                          ),
                        ),
                        SizedBox(width: dimens.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _typeLabel(l10n, item).toUpperCase(),
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.3,
                                    ),
                              ),
                              SizedBox(height: dimens.xs),
                              Text(
                                item.title.isEmpty ? '—' : item.title,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              if (_meta(item) != null) ...[
                                SizedBox(height: dimens.xs),
                                Text(
                                  _meta(item)!,
                                  // The CURRENT node's card is filled with
                                  // `accentSoft` (the Material above), and
                                  // `textSecondary` on that measures 4.34 /
                                  // 4.40 / 4.25 across the three light themes
                                  // — under the 4.5 floor. Every other node
                                  // sits on `cardColor`, where `textSecondary`
                                  // is the audited "CAPTION on surface" pair
                                  // (4.85) and stays correct. So the muted ink
                                  // is dropped for the current node ONLY,
                                  // rather than flattening every meta line.
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                    color:
                                        item.isCurrent ? null : colors.textSecondary,
                                  ),
                                ),
                              ],
                              if (canRefill) ...[
                                SizedBox(height: dimens.xs),
                                Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: TextButton.icon(
                                    onPressed: () => onRefill!(item),
                                    style: TextButton.styleFrom(
                                      padding: EdgeInsetsDirectional.symmetric(
                                        horizontal: dimens.sm,
                                      ),
                                      // 48dp, not 40 — and NO
                                      // `tapTargetSize: shrinkWrap`, which
                                      // removes the padded 48x48 hit region
                                      // ButtonStyleButton adds by default. This
                                      // is the only refill path from the care
                                      // thread, so it has to clear the QUAL-01
                                      // floor (ENGINEERING.md §6 "≥48dp targets").
                                      // The node is sized by its card content,
                                      // so the extra 8dp costs nothing.
                                      minimumSize: const Size(0, 48),
                                    ),
                                    icon: const Icon(Symbols.refresh, size: 18),
                                    label: Text(l10n.careThreadRefill),
                                  ),
                                ),
                              ],
                              // THE STATUS PILL LIVES IN THE CONTENT COLUMN,
                              // bottom-right — the same place `AppointmentActionRow`
                              // puts its tags, and for the same reason. As a
                              // non-flex SIBLING of this `Expanded` it was laid
                              // out FIRST at its intrinsic width, so on a 360dp
                              // phone the clinical title was left ~98-132dp:
                              // `item.status` is the RAW FHIR status (…0068
                              // selects `status` verbatim), and 'entered-in-error'
                              // alone measures ~110dp. Inside the column it
                              // competes with nothing and the title keeps the
                              // full width.
                              if (item.status != null &&
                                  item.status!.isNotEmpty) ...[
                                SizedBox(height: dimens.xs),
                                Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: _StatusPill(status: item.status!),
                                ),
                              ],
                            ],
                          ),
                        ),
                        SizedBox(width: dimens.xs),
                        Icon(
                          Symbols.chevron_right,
                          size: 18,
                          color: colors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String? _meta(CareThreadItem item) {
    if (item.occurredAt == null) return null;
    return AppDateFormat.of('d MMM yyyy').format(item.occurredAt!);
  }

  String _typeLabel(AppLocalizations l10n, CareThreadItem item) {
    if (item.isCurrent) return l10n.careThreadCurrentLabel;
    return switch (item.entryType) {
      TimelineEntryType.encounter => l10n.careThreadTypeFollowUp,
      TimelineEntryType.prescription => l10n.careThreadTypePrescription,
      TimelineEntryType.orderRequest => l10n.careThreadTypeOrder,
      TimelineEntryType.report => l10n.careThreadTypeResult,
      _ => l10n.careThreadTypeVisit,
    };
  }

  static IconData _iconFor(CareThreadItem item) => switch (item.entryType) {
    TimelineEntryType.encounter => Symbols.stethoscope,
    TimelineEntryType.prescription => Symbols.medication,
    TimelineEntryType.orderRequest => Symbols.labs,
    TimelineEntryType.report => Symbols.description,
    _ => Symbols.stethoscope,
  };
}

/// A neutral status pill (resource lifecycle — icon-less text on a soft neutral
/// tint; the clinical-severity hues are reserved for the trends/summary).
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    return StatusPill(
      label: status,
      fg: colors.pending,
      lightTint: colors.pendingBg,
    );
  }
}
