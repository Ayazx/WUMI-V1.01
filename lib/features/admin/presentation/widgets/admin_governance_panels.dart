import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/auth/active_facility_provider.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';
import '../../data/admin_governance_repository.dart';
import '../../../analytics/analytics_providers.dart';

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
      loading: () => silentOnError
          ? const SizedBox.shrink()
          : const LinearProgressIndicator(),
      error: (_, __) => silentOnError
          ? const SizedBox.shrink()
          : ListTile(
              title: Text(
                AppLocalizations.of(context)!.staffAuditEventsUnavailable,
              ),
              trailing: TextButton(
                onPressed: () =>
                    ref.invalidate(adminBreakGlassEventsProvider(resolvedId)),
                child: Text(AppLocalizations.of(context)!.worklistRetry),
              ),
            ),
      data: (page) {
        if (page.events.isEmpty) {
          return silentOnError
              ? const SizedBox.shrink()
              : Text(AppLocalizations.of(context)!.staffNoAuditEvents);
        }
        final pending = page.events.where((event) => event.isPendingReview);
        final history = page.events.where((event) => !event.isPendingReview);
        final visibleEvents = [...pending, ...history.take(3)];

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
                for (final ev in visibleEvents) ...[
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
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color:
                                        wumi?.textSecondary ??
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
                            facilityId: resolvedId,
                            event: ev,
                          ),
                          child: const Text('Review'),
                        )
                      else
                        Text(
                          ev.review!.outcome,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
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
    BuildContext context, {
    required String facilityId,
    required BreakGlassEventItem event,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ReviewEventDialog(event: event, facilityId: facilityId),
    );
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.staffAuditReviewSaved),
        ),
      );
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

class _ReviewEventDialog extends ConsumerStatefulWidget {
  const _ReviewEventDialog({required this.event, required this.facilityId});

  final BreakGlassEventItem event;
  final String facilityId;

  @override
  ConsumerState<_ReviewEventDialog> createState() => _ReviewEventDialogState();
}

class _ReviewEventDialogState extends ConsumerState<_ReviewEventDialog> {
  BreakGlassReviewOutcome? outcome;
  String note = '';
  bool saving = false;
  bool failed = false;

  Future<void> submit() async {
    final selected = outcome;
    if (saving || selected == null || note.trim().length < 10) return;
    setState(() {
      saving = true;
      failed = false;
    });
    try {
      await ref
          .read(adminGovernanceRepositoryProvider)
          .reviewBreakGlass(
            grantId: widget.event.grantId,
            facilityId: widget.facilityId,
            outcome: selected,
            note: note.trim(),
          );
      if (!mounted) return;
      ref.invalidate(adminBreakGlassEventsProvider(widget.facilityId));
      ref.invalidate(platformAnalyticsProvider);
      ref.invalidate(roleAnalyticsProvider);
      Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        title: Text(l10n.staffReviewAccessTitle),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${widget.event.actorName} · ${widget.event.patientAppId}'),
            Text(widget.event.reason),
            DropdownButtonFormField<BreakGlassReviewOutcome>(
              isExpanded: true,
              decoration: InputDecoration(labelText: l10n.staffReviewOutcome),
              items: [
                for (final item in BreakGlassReviewOutcome.values)
                  DropdownMenuItem(value: item, child: Text(item.label)),
              ],
              onChanged: saving ? null : (v) => setState(() => outcome = v),
            ),
            TextField(
              enabled: !saving,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(labelText: l10n.staffReviewNote),
              onChanged: (v) => setState(() => note = v),
            ),
            if (failed)
              Semantics(
                liveRegion: true,
                child: Text(l10n.staffAuditReviewError),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.of(context).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: !saving && outcome != null && note.trim().length >= 10
                ? submit
                : null,
            child: Text(l10n.staffReviewSubmit),
          ),
        ],
      ),
    );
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
      loading: () => silentOnError
          ? const SizedBox.shrink()
          : const LinearProgressIndicator(),
      error: (_, __) => silentOnError
          ? const SizedBox.shrink()
          : ListTile(
              title: Text(
                AppLocalizations.of(context)!.staffSettlementUnavailable,
              ),
              trailing: TextButton(
                onPressed: () =>
                    ref.invalidate(adminSettlementBatchesProvider(resolvedId)),
                child: Text(AppLocalizations.of(context)!.worklistRetry),
              ),
            ),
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
                        '${b.currency} ${b.netPayable.toStringAsFixed(2)} · ${b.status}',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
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
