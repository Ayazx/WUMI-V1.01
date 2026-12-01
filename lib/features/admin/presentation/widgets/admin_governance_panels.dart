import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/auth/active_facility_provider.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../data/admin_governance_repository.dart';

/// Compact break-glass governance panel for facility admins (migration 0210).
class BreakGlassAuditPanel extends ConsumerWidget {
  const BreakGlassAuditPanel({
    super.key,
    this.facilityId,
    this.silentOnError = false,
  });

  final String? facilityId;
  final bool silentOnError;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resolvedId = facilityId ?? _tryFacilityId(ref);
    if (resolvedId == null || resolvedId.isEmpty) {
      return const SizedBox.shrink();
    }
    final async = ref.watch(adminBreakGlassEventsProvider(resolvedId));

    return async.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (page) {
        if (page.events.isEmpty) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        final wumi = Theme.of(context).extension<WumiColors>();
        final dimens =
            Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
        final border = wumi?.border ?? scheme.outlineVariant;
        final warn = wumi?.labAbnormal ?? scheme.tertiary;

        return Card(
          margin: EdgeInsetsDirectional.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(dimens.radiusLg),
            side: BorderSide(color: border),
          ),
          child: Padding(
            padding: EdgeInsetsDirectional.all(dimens.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(Symbols.gpp_maybe, size: 20, color: warn),
                    SizedBox(width: dimens.xs),
                    Expanded(
                      child: Text(
                        'Break-glass audit (${page.pendingReview} pending)',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: dimens.sm),
                for (final ev in page.events.take(3)) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${ev.actorName} · ${ev.patientAppId}',
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                            Text(
                              ev.reason,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: wumi?.textSecondary ??
                                        scheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      if (ev.isPendingReview)
                        TextButton(
                          onPressed: () => _openReviewDialog(
                            context,
                            ref,
                            facilityId: resolvedId,
                            event: ev,
                          ),
                          child: const Text('Review'),
                        )
                      else
                        Text(
                          ev.review!.outcome,
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: wumi?.labNormal ?? scheme.primary,
                                  ),
                        ),
                    ],
                  ),
                  SizedBox(height: dimens.xs),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openReviewDialog(
    BuildContext context,
    WidgetRef ref, {
    required String facilityId,
    required BreakGlassEventItem event,
  }) async {
    final noteCtrl = TextEditingController();
    var outcome = BreakGlassReviewOutcome.justified;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Review break-glass event'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<BreakGlassReviewOutcome>(
                initialValue: outcome,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Outcome'),
                items: [
                  for (final o in BreakGlassReviewOutcome.values)
                    DropdownMenuItem(value: o, child: Text(o.label)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => outcome = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Audit note (min 10 chars)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) {
      noteCtrl.dispose();
      return;
    }
    try {
      await ref.read(adminGovernanceRepositoryProvider).reviewBreakGlass(
            grantId: event.grantId,
            facilityId: facilityId,
            outcome: outcome,
            note: noteCtrl.text,
          );
      ref.invalidate(adminBreakGlassEventsProvider(facilityId));
    } catch (_) {
      // Handled calmly by repository validation.
    } finally {
      noteCtrl.dispose();
    }
  }

  String? _tryFacilityId(WidgetRef ref) {
    try {
      return ref.watch(activeFacilityProvider)?.organizationId;
    } catch (_) {
      return null;
    }
  }
}

/// Compact settlement batches summary card for facility admins (migration 0213).
class SettlementBatchesSummaryCard extends ConsumerWidget {
  const SettlementBatchesSummaryCard({
    super.key,
    this.organizationId,
    this.silentOnError = false,
  });

  final String? organizationId;
  final bool silentOnError;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resolvedId = organizationId ?? _tryFacilityId(ref);
    if (resolvedId == null || resolvedId.isEmpty) {
      return const SizedBox.shrink();
    }
    final async = ref.watch(adminSettlementBatchesProvider(resolvedId));

    return async.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (page) {
        if (page.batches.isEmpty) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        final wumi = Theme.of(context).extension<WumiColors>();
        final dimens =
            Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
        final border = wumi?.border ?? scheme.outlineVariant;
        final primary = wumi?.primary ?? scheme.primary;

        return Card(
          margin: EdgeInsetsDirectional.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(dimens.radiusLg),
            side: BorderSide(color: border),
          ),
          child: Padding(
            padding: EdgeInsetsDirectional.all(dimens.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(Symbols.account_balance, size: 20, color: primary),
                    SizedBox(width: dimens.xs),
                    Expanded(
                      child: Text(
                        'Settlement batches (${page.batches.length})',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: dimens.sm),
                for (final b in page.batches.take(3)) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          '${b.periodStart} (${b.periodKind})',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Text(
                        '${b.currency} ${b.netPayable.toStringAsFixed(0)} · ${b.status}',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: primary,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                    ],
                  ),
                  SizedBox(height: dimens.xs),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  String? _tryFacilityId(WidgetRef ref) {
    try {
      return ref.watch(activeFacilityProvider)?.organizationId;
    } catch (_) {
      return null;
    }
  }
}
