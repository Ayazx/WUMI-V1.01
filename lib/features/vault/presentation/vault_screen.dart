import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/inline_banner.dart';
import '../../../l10n/app_localizations.dart';
import '../../timeline/domain/timeline_entry.dart';
import '../../timeline/presentation/timeline_detail_sheet.dart';
import '../../timeline/providers/timeline_provider.dart';
import '../domain/vault_item.dart';
import '../providers/vault_provider.dart';

/// The **unlocked** curated Vault list (UI-SPEC §9) — Treatment **B · Warm
/// Depth**. Shown by [VaultUnlockGate] once a live server grant is held.
///
/// Renders the `vault_items` membership (each row = the record's type + when it
/// was added — the membership row carries no clinical title, and the title lives
/// on the source row behind the same RLS deny, so we never fabricate one,
/// ENGINEERING.md §2). Each row's **Remove from Vault** action is step-up-gated: it
/// calls `api_remove_from_vault`, which re-verifies a live grant server-side
/// (raising `vault_locked` if the grant expired → we surface it + the gate
/// re-shows on the next build).
///
/// States (UI-SPEC §9): unlocked list · empty ("Your Vault is empty…") · loading
/// · error/offline ("Vault needs a connection to unlock"). The "Add to Vault"
/// action lives on the timeline record detail (Plan 03 rows) — this screen owns
/// the manage/remove half.
class VaultScreen extends ConsumerWidget {
  const VaultScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final asyncState = ref.watch(vaultProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.vaultListTitle)),
      body: SafeArea(
        child: asyncState.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => _VaultError(l10n: l10n, ref: ref),
          data: (state) {
            if (state.loadingItems && state.items.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (state.items.isEmpty) {
              return _VaultEmpty(l10n: l10n);
            }
            return _VaultList(state: state);
          },
        ),
      ),
    );
  }
}

/// The error/offline state — the specific load-error copy + a Retry.
class _VaultError extends StatelessWidget {
  const _VaultError({required this.l10n, required this.ref});

  final AppLocalizations l10n;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.cloud_off, size: 64, color: colors.textSecondary),
            SizedBox(height: dimens.lg),
            Text(
              l10n.vaultListLoadError,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            SizedBox(height: dimens.lg),
            FilledButton.icon(
              onPressed: () => ref.read(vaultProvider.notifier).loadItems(
                    errorMessage: l10n.vaultListLoadError,
                    offlineMessage: l10n.vaultOffline,
                  ),
              icon: const Icon(Symbols.refresh),
              label: Text(l10n.vaultListRetry),
            ),
          ],
        ),
      ),
    );
  }
}

/// The empty state (verbatim UI-SPEC §9 copy).
class _VaultEmpty extends StatelessWidget {
  const _VaultEmpty({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.encrypted, size: 64, color: colors.primary),
            SizedBox(height: dimens.lg),
            Text(
              l10n.vaultListEmptyTitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.sm),
            Text(
              l10n.vaultListEmptyBody,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The populated Vault list — Warm-Depth cards with a step-up-gated Remove.
class _VaultList extends ConsumerWidget {
  const _VaultList({required this.state});

  final VaultState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dimens = context.wumiDimens;

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        if (state.error != null) ...[
          InlineBanner(message: state.error!, isError: true),
          SizedBox(height: dimens.md),
        ],
        for (final item in state.items)
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
            child: _VaultRow(item: item),
          ),
      ],
    );
  }
}

/// One Vault list row (Warm-Depth card): a lock-type icon tile · the type title
/// + added-on caption · a Remove-from-Vault action (step-up-gated).
class _VaultRow extends ConsumerWidget {
  const _VaultRow({required this.item});

  final VaultItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    // The owner PIN'd into the Vault, so show the REAL record title and open the
    // record's detail on tap — like Records (founder issues 1 & 2, 2026-07-10).
    // Title + detail come from the timeline projection (a live grant → real
    // content, refetched by the unlock). A vault item with no matching, un-masked
    // timeline row (a non-timeline type, or a not-yet-refetched row) falls back to
    // the generic type label + stays non-tappable — never fabricating a title
    // (ENGINEERING §2).
    final entries =
        ref.watch(timelineProvider).value?.entries ?? const <TimelineEntry>[];
    TimelineEntry? match;
    for (final row in entries) {
      if (row.resourceId == item.resourceId) {
        match = row;
        break;
      }
    }
    final e = match;
    final canOpen = e != null && e.title.isNotEmpty && !e.isVaulted;
    final title = canOpen ? e.title : _typeTitle(l10n, item.resourceType);

    final content = Padding(
      padding: EdgeInsetsDirectional.all(dimens.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.accentSoft,
              borderRadius: BorderRadius.circular(dimens.radiusMd),
            ),
            child: Icon(_typeIcon(item.resourceType), color: colors.primary),
          ),
          SizedBox(width: dimens.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        // When the row cannot be opened, `title` is the GENERIC
                        // type label ("Protected allergy"), never a real record
                        // title — so greying it says "placeholder, nothing more
                        // here" rather than dimming clinical identity.
                        color: canOpen ? null : colors.textSecondary,
                      ),
                ),
                SizedBox(height: dimens.xs / 2),
                Text(
                  l10n.vaultItemAddedOn(
                    AppDateFormat.of('d MMM yyyy').format(item.addedAt),
                  ),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Symbols.lock_open, color: colors.labCritical),
            tooltip: l10n.vaultRemoveCta,
            onPressed: () => _confirmRemove(context, ref),
          ),
        ],
      ),
    );

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: colors.border),
      ),
      // A row with no record to open is NOT wrapped in an InkWell. It used to be
      // — with `onTap: null` — so it rendered byte-identically to a tappable
      // sibling and the ONLY signal was a missing ripple. That is not a race
      // that resolves on the next fetch: `allergy`, `condition` and `attachment`
      // are VaultResourceTypes with no TimelineEntryType counterpart, so no
      // timeline row can ever match them and `canOpen` is false for 100% of
      // those items — a patient who vaulted an allergy tapped it forever. The
      // Remove action stays live either way, and we still never fabricate a
      // title for a record we cannot read (ENGINEERING.md §2).
      child: canOpen
          ? InkWell(
              borderRadius: BorderRadius.circular(dimens.radiusLg),
              onTap: () => TimelineDetailSheet.show(context, e),
              child: content,
            )
          : content,
    );
  }

  Future<void> _confirmRemove(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.vaultRemoveConfirmTitle),
        content: Text(
          l10n.vaultRemoveConfirmBody(_typeTitle(l10n, item.resourceType)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.healthCardCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.vaultRemoveConfirmCta,
              style: TextStyle(color: colors.labCritical),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    await ref.read(vaultProvider.notifier).removeItem(
          item,
          // If the grant expired the RPC raises vault_locked — surface it.
          lockedMessage: l10n.vaultLocked,
          errorMessage: l10n.vaultActionError,
          offlineMessage: l10n.vaultOffline,
        );
    if (!context.mounted) return;
    // Only announce success if no error landed in state.
    final err = ref.read(vaultProvider).value?.error;
    if (err == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.vaultRemoveSuccess)),
      );
    }
  }
}

IconData _typeIcon(VaultResourceType type) => switch (type) {
      VaultResourceType.encounter => Symbols.stethoscope,
      VaultResourceType.diagnosticReport => Symbols.lab_panel,
      VaultResourceType.observation => Symbols.monitor_heart,
      VaultResourceType.medicationRequest => Symbols.medication,
      VaultResourceType.allergy => Symbols.allergy,
      VaultResourceType.condition => Symbols.clinical_notes,
      VaultResourceType.attachment => Symbols.description,
    };

String _typeTitle(AppLocalizations l10n, VaultResourceType type) =>
    switch (type) {
      VaultResourceType.encounter => l10n.vaultItemEncounter,
      VaultResourceType.diagnosticReport => l10n.vaultItemReport,
      VaultResourceType.observation => l10n.vaultItemObservation,
      VaultResourceType.medicationRequest => l10n.vaultItemMedication,
      VaultResourceType.allergy => l10n.vaultItemAllergy,
      VaultResourceType.condition => l10n.vaultItemCondition,
      VaultResourceType.attachment => l10n.vaultItemAttachment,
    };
