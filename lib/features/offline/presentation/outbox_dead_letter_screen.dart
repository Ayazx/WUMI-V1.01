import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/outbox/outbox_entries.dart';
import '../../../core/outbox/outbox_provider.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';

/// A5 · Offline / outbox dead-letter surface (D2-25, DF-02).
///
/// Treatment A · Calm Clinical (UI-SPEC §A5) — a flat, legible status list of
/// outbox entries that have exhausted [kOutboxMaxAttempts] retries and moved
/// to the terminal `failed` (dead-letter) state. Only the three
/// [OutboxEligibleOp] writes (identity edits, consent grant/revoke) can ever
/// reach the outbox, so this surface only ever shows those — reads and
/// multi-step clinical/claim writes are online-only and never appear here.
///
/// Each row offers:
/// - **Retry** — resets attemptCount, clears retry_at, and re-queues the
///   entry as 'pending' so the next drain pass picks it up immediately.
/// - **Discard** — permanently deletes the entry after an explicit confirm
///   (never automatic — UI-SPEC §A5 / T-02-... discard-is-deliberate).
///
/// Registered in the debug jump-menu (FND-06) seeded with a `failed` row so
/// it opens populated (UI-SPEC §305).
class OutboxDeadLetterScreen extends ConsumerWidget {
  const OutboxDeadLetterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    final deadLetterAsync = ref.watch(outboxDeadLetterProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.debugScreenOutboxDeadLetter)),
      body: SafeArea(
        child: deadLetterAsync.when(
          loading: () => const Center(child: CircularProgressIndicator.adaptive()),
          error: (err, _) => Center(
            child: Padding(
              padding: EdgeInsetsDirectional.all(dimens.lg),
              child: Text(
                l10n.commonGenericError,
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
            ),
          ),
          data: (items) {
            if (items.isEmpty) {
              return _EmptyState(l10n: l10n, dimens: dimens, colors: colors);
            }
            return ListView(
              padding: EdgeInsetsDirectional.all(dimens.lg),
              children: [
                // ── Dead-letter heading (UI-SPEC §A5 copy) ────────────────
                Row(
                  children: [
                    Icon(Symbols.error, color: colors.consentRevoked),
                    SizedBox(width: dimens.sm),
                    Expanded(
                      child: Text(
                        l10n.outboxDeadLetterTitle,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: dimens.xs),
                Text(
                  l10n.outboxDeadLetterBody,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                      ),
                ),
                SizedBox(height: dimens.lg),
                ...items.map(
                  (item) => _DeadLetterCard(
                    item: item,
                    l10n: l10n,
                    dimens: dimens,
                    colors: colors,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Empty state (UI-SPEC §A5) — shown when no entry has dead-lettered.
class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.l10n,
    required this.dimens,
    required this.colors,
  });

  final AppLocalizations l10n;
  final WumiDimens dimens;
  final WumiColors colors;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.inbox, size: 48, color: colors.textSecondary),
            SizedBox(height: dimens.md),
            Text(
              l10n.outboxDeadLetterEmpty,
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            SizedBox(height: dimens.xs),
            Text(
              l10n.outboxDeadLetterEmptyBody,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// One dead-letter row (UI-SPEC §A5): the op, attempt count, and the
/// Retry/Discard actions.
class _DeadLetterCard extends ConsumerWidget {
  const _DeadLetterCard({
    required this.item,
    required this.l10n,
    required this.dimens,
    required this.colors,
  });

  final OutboxDeadLetterItem item;
  final AppLocalizations l10n;
  final WumiDimens dimens;
  final WumiColors colors;

  Future<void> _confirmDiscard(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.outboxDiscardConfirmTitle),
        content: Text(l10n.outboxDiscardConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.outboxDiscard),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(outboxDatabaseProvider).discardDeadLetter(item.id);
    }
  }

  Future<void> _retry(WidgetRef ref) async {
    await ref.read(outboxDatabaseProvider).retryDeadLetter(item.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: colors.border),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Symbols.sync_problem, color: colors.consentRevoked, size: 20),
                SizedBox(width: dimens.sm),
                Expanded(
                  child: Text(
                    item.operation,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            SizedBox(height: dimens.xs),
            Text(
              l10n.outboxDeadLetterAttempts(item.attemptCount),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
            ),
            if (item.isConflict) ...[
              SizedBox(height: dimens.xs),
              Text(
                item.eligibleOp == OutboxEligibleOp.patientRegister.wireValue
                    ? 'Registration requires review (duplicate CNIC, already active, or invalid details) — not applied.'
                    : 'Sync conflict (outbox_conflict) — your change was not applied; '
                        'review it before retrying.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.consentRevoked,
                    ),
              ),
            ],
            SizedBox(height: dimens.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => _confirmDiscard(context, ref),
                  child: Text(l10n.outboxDiscard),
                ),
                SizedBox(width: dimens.xs),
                FilledButton(
                  onPressed: item.isConflict &&
                          item.eligibleOp ==
                              OutboxEligibleOp.patientRegister.wireValue
                      ? null
                      : () => _retry(ref),
                  child: Text(l10n.outboxRetry),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
