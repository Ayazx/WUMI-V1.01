import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/inline_banner.dart';
import '../../../l10n/app_localizations.dart';
import '../../consent/domain/record_sharing.dart';
import '../../consent/presentation/widgets/per_item_share_action.dart';
import '../../consent/providers/record_sharing_provider.dart';
import '../../vault/data/vault_repository.dart';
import '../../vault/domain/vault_item.dart';
import '../../vault/presentation/vault_step_up_sheet.dart';
import '../../vault/providers/revealed_vault_provider.dart';
import '../../vault/providers/vault_provider.dart';
import '../domain/timeline_entry.dart';
import '../providers/timeline_provider.dart';

/// A lightweight per-type **detail sheet** for a timeline row (UI-SPEC §2 /
/// D3-06) — a `radiusLg` bottom sheet showing the entry's title, type, facility,
/// date, and the server-decrypted narrative.
///
/// Integrity (PAT-05, UI-SPEC §2): a **provider-authored** row shows the inline
/// edit-block copy ("… Only they can change it. You can add your own note about
/// it instead.") and NO delete affordance. A **self-authored** row (asserter=
/// self) instead offers a Delete action behind the "Delete this note?" confirm.
/// The timeline's four source tables are clinician-authored today (every row
/// emits `is_self_authored=false` — the Phase-4 authoring seam), so the delete
/// path surfaces the honest "coming in a later update" outcome rather than
/// fabricating a write (ENGINEERING.md §2 — no fake writes).
class TimelineDetailSheet extends StatelessWidget {
  const TimelineDetailSheet._({required this.entry});

  final TimelineEntry entry;

  static Future<void> show(BuildContext context, TimelineEntry entry) {
    final dimens = context.wumiDimens;
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(dimens.radiusXl),
        ),
      ),
      builder: (_) => TimelineDetailSheet._(entry: entry),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return SafeArea(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: colors.accentSoft,
                    borderRadius: BorderRadius.circular(dimens.radiusMd),
                  ),
                  child: Icon(
                    _typeIcon(entry.entryType),
                    color: colors.primary,
                  ),
                ),
                SizedBox(width: dimens.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      SizedBox(height: dimens.xs / 2),
                      Text(
                        _metaLine(l10n, entry),
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: colors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: dimens.lg),
            Text(
              l10n.timelineDetailNarrativeLabel,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.xs),
            Text(
              (entry.narrative == null || entry.narrative!.isEmpty)
                  ? l10n.timelineDetailNoNarrative
                  : entry.narrative!,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            SizedBox(height: dimens.lg),
            // Vault curation (UI-SPEC §9) — only for a vaultable clinical record
            // (encounter/report/vital/prescription; a self-reported row has no
            // clinical source row to protect). A MEMBER row (is_vault_member,
            // …0073) offers "Remove from Vault"; a non-member offers "Add to
            // Vault". Both are step-up-gated: if no live grant is held they step
            // up INLINE first (DF-63/DF-64) — never a dead-end that only opens the
            // gate. Keyed on membership, NOT the masking flag `is_vaulted` (which
            // flips false while a grant is live).
            if (_vaultResourceType(entry.entryType) != null) ...[
              if (entry.isVaultMember) ...[
                // Per-record "Lock" (re-mask just this one) shows only when it is
                // currently revealed in Records (issue 3, founder 2026-07-10); it
                // self-hides in the Vault screen. Remove drops it from the Vault.
                _LockRecordAction(entry: entry),
                _RemoveFromVaultAction(entry: entry),
              ] else
                _AddToVaultAction(entry: entry),
              SizedBox(height: dimens.md),
            ],
            // Per-item record sharing (Plan 04-09, D4-13): a VAULTED row offers
            // "Share with my provider" (reveal); a non-vaulted shareable row
            // offers "Hide from providers" ONLY under the Open posture.
            _PerItemShareBlock(entry: entry),
            if (entry.isSelfAuthored)
              _SelfAuthoredActions(entry: entry)
            else
              _Pat05Block(l10n: l10n),
            SizedBox(height: dimens.sm),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.timelineDetailClose),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _metaLine(AppLocalizations l10n, TimelineEntry entry) {
    final facility = entry.facilityId == null
        ? l10n.timelineUnknownFacility
        : l10n.timelineFacilityGeneric;
    final date = entry.occurredAt == null
        ? l10n.timelineNoDate
        : AppDateFormat.of('d MMM yyyy').format(entry.occurredAt!);
    return '$facility · $date';
  }
}

/// The PAT-05 inline integrity block shown on a provider-authored row (UI-SPEC
/// §2) — honest + clear; NO edit/delete affordance.
class _Pat05Block extends StatelessWidget {
  const _Pat05Block({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Symbols.verified_user, size: 20, color: colors.primary),
          SizedBox(width: dimens.sm),
          Expanded(
            child: Text(
              l10n.timelinePat05Block,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

/// The self-authored (asserter=self) actions — a Delete affordance behind the
/// "Delete this note?" confirm. The actual delete of the four clinician-authored
/// timeline tables is the Phase-4 authoring seam, so a confirmed delete surfaces
/// the honest "coming in a later update" outcome (never a fabricated write).
class _SelfAuthoredActions extends StatelessWidget {
  const _SelfAuthoredActions({required this.entry});

  final TimelineEntry entry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        style: TextButton.styleFrom(foregroundColor: colors.labCritical),
        icon: const Icon(Symbols.delete, size: 18),
        label: Text(l10n.timelineDeleteSelfAuthoredCta),
        onPressed: () => _confirmDelete(context),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.timelineDeleteConfirmTitle),
        content: Text(l10n.timelineDeleteConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.healthCardCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.timelineDeleteConfirmAction,
              style: TextStyle(color: colors.labCritical),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    // The four timeline source tables are clinician-authored today; patient
    // authoring/deletion is the Phase-4 seam (Plan 02 locked this). Surface the
    // honest outcome — never a fabricated success (ENGINEERING.md §2).
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.timelineAddSheetComingSoon)),
    );
    Navigator.of(context).pop();
  }
}

/// The step-up-gated "Add to Vault" action (UI-SPEC §9 curation, D3-11). Adding
/// requires a LIVE server grant (api_add_to_vault re-verifies one, raising
/// `vault_locked` without it); so if no grant is held it steps up INLINE via
/// [VaultStepUpSheet] first, then CONTINUES to the add on the same tap (DF-63).
/// The write goes through the KEEP-ALIVE [vaultRepositoryProvider] directly, NOT
/// the auto-dispose vaultProvider notifier — from the sheet nothing watches the
/// notifier, so its Ref is disposed by the time the RPC fires and the call threw
/// "Ref … after it has been disposed", silently doing nothing (DF-63 on-device).
class _AddToVaultAction extends ConsumerStatefulWidget {
  const _AddToVaultAction({required this.entry});

  final TimelineEntry entry;

  @override
  ConsumerState<_AddToVaultAction> createState() => _AddToVaultActionState();
}

class _AddToVaultActionState extends ConsumerState<_AddToVaultAction> {
  /// The Vault's REFUSAL of an add, said IN the sheet (the DF-137 pattern).
  ///
  /// This widget IS inside the detail sheet, and only SUCCESS pops that sheet —
  /// a [VaultException] leaves it standing — so a SnackBar rendered into the
  /// Scaffold BENEATH the modal and the patient saw nothing at all. The shared
  /// banner rather than a bare Text: its contrast is already measured AA in both
  /// modes across all three themes and it is a liveRegion, so the refusal is
  /// ANNOUNCED as well as shown. The sheet is opened from BOTH the timeline and
  /// the Vault screen, so this one place covers both surfaces.
  String? _refusal;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // DF-137. The refusal is said HERE, directly above the button that
        // caused it, because the sheet stays open on a refusal and a SnackBar
        // goes behind it.
        if (_refusal != null) ...[
          InlineBanner(message: _refusal!, isError: true),
          SizedBox(height: dimens.sm),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: colors.primary),
            icon: const Icon(Symbols.lock, size: 18),
            label: Text(l10n.vaultAddToVaultCta),
            onPressed: () => _addToVault(context, ref),
          ),
        ),
      ],
    );
  }

  /// DF-137. Say why the add was refused, IN the sheet.
  void _refuse(String message) {
    if (!mounted) return;
    setState(() => _refusal = message);
  }

  Future<void> _addToVault(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final entry = widget.entry;
    final resourceType = _vaultResourceType(entry.entryType);
    if (resourceType == null) return;

    // Any previous refusal belongs to the previous attempt.
    setState(() => _refusal = null);

    final held = ref.read(vaultProvider).value?.isUnlocked ?? false;

    // No live grant → step up INLINE, then CONTINUE to the add on the same tap
    // (DF-63). The step-up sheet mints the server grant; api_add_to_vault
    // re-verifies it server-side. Dismissing the sheet → no-op (unlocked != true).
    if (!held) {
      final unlocked = await VaultStepUpSheet.show(context);
      if (unlocked != true || !context.mounted) return;
    }

    // Capture STABLE handles (the container is keep-alive; the notifier's Ref is
    // disposed here — DF-63). Order matters: write → POP the sheet FIRST → THEN
    // refresh the timeline. Invalidating while the sheet is still open pops the
    // wrong route → "popped the last page" → black screen (founder on-device).
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);

    try {
      await container.read(vaultRepositoryProvider).addToVault(
            resourceType: resourceType,
            resourceId: entry.resourceId,
            lockedMessage: l10n.vaultLocked,
            errorMessage: l10n.vaultActionError,
            offlineMessage: l10n.vaultOffline,
          );
      if (navigator.canPop()) navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(l10n.vaultAddSuccess)));
      container.invalidate(timelineProvider);
    } on VaultException catch (e) {
      // The sheet is STILL standing — only success pops it — so a SnackBar here
      // drew under the modal and said nothing at all (DF-137).
      _refuse(e.message);
    }
  }
}

/// A per-record "Lock" action (founder issue 3, 2026-07-10): re-masks THIS record
/// in the timeline WITHOUT removing it from the Vault — so the owner can re-lock a
/// record they revealed without waiting for the 5-minute auto-relock. Self-hides
/// unless the record is currently revealed in Records (its id is in
/// [revealedVaultProvider]); in the Vault management screen items are entered via
/// the gate (not per-item-revealed), so this never shows there. Client-only: it
/// clears the reveal (the row re-masks on the watch); the server grant is untouched
/// so the next tap re-asks for the PIN.
class _LockRecordAction extends ConsumerWidget {
  const _LockRecordAction({required this.entry});

  final TimelineEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final revealed =
        ref.watch(revealedVaultProvider).contains(entry.resourceId);
    if (!revealed) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        style: TextButton.styleFrom(foregroundColor: colors.primary),
        icon: const Icon(Symbols.lock, size: 18),
        label: Text(l10n.vaultLockRecordCta),
        onPressed: () {
          // Re-mask (synchronous, no invalidate) THEN pop — no async gap, so both
          // ref and context stay valid and there is no route-pop race.
          ref.read(revealedVaultProvider.notifier).unreveal(entry.resourceId);
          Navigator.of(context).pop();
        },
      ),
    );
  }
}

/// The step-up-gated "Remove from Vault" action (DF-64) — shown when the record
/// is a Vault MEMBER (`entry.isVaultMember`, …0073). Confirms first (removing
/// drops the Vault lock; the record itself stays in the timeline), then, if no
/// live grant is held, steps up INLINE (mirrors [_AddToVaultAction]) before
/// calling the keep-alive repository directly. The row returns to a normal
/// (non-member) card on the next timeline load.
class _RemoveFromVaultAction extends ConsumerStatefulWidget {
  const _RemoveFromVaultAction({required this.entry});

  final TimelineEntry entry;

  @override
  ConsumerState<_RemoveFromVaultAction> createState() =>
      _RemoveFromVaultActionState();
}

class _RemoveFromVaultActionState
    extends ConsumerState<_RemoveFromVaultAction> {
  /// The Vault's REFUSAL of a remove, said IN the sheet — the same DF-137
  /// reasoning as [_AddToVaultActionState._refusal]: only success pops the sheet,
  /// so a SnackBar rendered behind the modal and showed the patient nothing.
  String? _refusal;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_refusal != null) ...[
          InlineBanner(message: _refusal!, isError: true),
          SizedBox(height: dimens.sm),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: colors.primary),
            icon: const Icon(Symbols.lock_open, size: 18),
            label: Text(l10n.vaultRemoveCta),
            onPressed: () => _removeFromVault(context, ref),
          ),
        ),
      ],
    );
  }

  /// DF-137. Say why the remove was refused, IN the sheet.
  void _refuse(String message) {
    if (!mounted) return;
    setState(() => _refusal = message);
  }

  Future<void> _removeFromVault(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final entry = widget.entry;
    final resourceType = _vaultResourceType(entry.entryType);
    if (resourceType == null) return;

    // Any previous refusal belongs to the previous attempt.
    setState(() => _refusal = null);

    // Confirm — removing drops only the extra Vault lock; the record stays.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.vaultRemoveConfirmTitle),
        content: Text(l10n.vaultRemoveConfirmBody(entry.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.healthCardCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.vaultRemoveConfirmCta,
              style: TextStyle(color: colors.primary),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final held = ref.read(vaultProvider).value?.isUnlocked ?? false;

    // Removing is step-up-gated server-side (…0056) — if no live grant, step up
    // INLINE first, then continue on the same tap (mirrors _AddToVaultAction).
    if (!held) {
      final unlocked = await VaultStepUpSheet.show(context);
      if (unlocked != true || !context.mounted) return;
    }

    // Capture STABLE handles; write → POP the sheet FIRST → THEN refresh (see
    // _addToVault — invalidating before the pop black-screened on-device, founder
    // 2026-07-10). Also drop the id from the reveal set (it is no longer a member).
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);

    try {
      await container.read(vaultRepositoryProvider).removeFromVault(
            resourceType: resourceType,
            resourceId: entry.resourceId,
            lockedMessage: l10n.vaultLocked,
            errorMessage: l10n.vaultActionError,
            offlineMessage: l10n.vaultOffline,
          );
      if (navigator.canPop()) navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(l10n.vaultRemoveSuccess)));
      container.read(revealedVaultProvider.notifier).unreveal(entry.resourceId);
      container.invalidate(timelineProvider);
    } on VaultException catch (e) {
      // The sheet is STILL standing — only success pops it — so a SnackBar here
      // drew under the modal and said nothing at all (DF-137).
      _refuse(e.message);
    }
  }
}

/// The per-item record-sharing block (Plan 04-09, D4-13): a VAULTED row offers
/// "Share with my provider" (reveal); a non-vaulted shareable row offers "Hide
/// from providers" ONLY under the Open posture (Private hides nothing per-item,
/// so the action would be a no-op there). Renders nothing when neither applies.
class _PerItemShareBlock extends ConsumerWidget {
  const _PerItemShareBlock({required this.entry});

  final TimelineEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = _vaultResourceType(entry.entryType);
    if (type == null) return const SizedBox.shrink();
    final wire = VaultItem.resourceTypeToWire(type);
    final dimens = context.wumiDimens;

    // A Vault-MEMBER row → reveal it to the treating provider (no posture
    // dependency). Keyed on membership, not the masking flag `is_vaulted` — once
    // a live grant is held `is_vaulted` flips false but the row is still a member
    // and must still offer "reveal", never "hide" (DF-64).
    if (entry.isVaultMember) {
      return Padding(
        padding: EdgeInsetsDirectional.only(bottom: dimens.md),
        child: PerItemShareAction(
          mode: PerItemShareMode.reveal,
          resourceType: wire,
          resourceId: entry.resourceId,
        ),
      );
    }

    // A non-vaulted shareable row → "Hide from providers", but only meaningful
    // under Open (valueOrNull null while loading/error → nothing, so this never
    // forces a load-blocking state on the sheet).
    final posture = ref.watch(recordSharingProvider).value?.posture;
    if (posture == RecordSharingPosture.open) {
      return Padding(
        padding: EdgeInsetsDirectional.only(bottom: dimens.md),
        child: PerItemShareAction(
          mode: PerItemShareMode.hide,
          resourceType: wire,
          resourceId: entry.resourceId,
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

/// Maps a timeline entry type to its vaultable resource type, or null when the
/// row has no protectable clinical source row (a self-reported entry).
VaultResourceType? _vaultResourceType(TimelineEntryType type) => switch (type) {
      TimelineEntryType.encounter => VaultResourceType.encounter,
      TimelineEntryType.report => VaultResourceType.diagnosticReport,
      TimelineEntryType.vital => VaultResourceType.observation,
      TimelineEntryType.prescription => VaultResourceType.medicationRequest,
      TimelineEntryType.selfReported => null,
      // A pending order request has no protectable clinical source row (it is not
      // one of the 7 vaultable tables) → no "Add to Vault".
      TimelineEntryType.orderRequest => null,
      // Likewise a dispense (D6-21): medication_dispenses is not one of the 7
      // vaultable tables, so there is nothing to add. It is not unprotected —
      // …0108 masks it server-side on its PARENT prescription's vault state, so
      // vaulting the script hides the fill too. Offering "Add to Vault" here would
      // promise a per-fill protection that does not exist.
      TimelineEntryType.medicationDispense => null,
    };

IconData _typeIcon(TimelineEntryType type) => switch (type) {
      TimelineEntryType.encounter => Symbols.stethoscope,
      TimelineEntryType.report => Symbols.lab_panel,
      TimelineEntryType.prescription => Symbols.medication,
      TimelineEntryType.vital => Symbols.monitor_heart,
      TimelineEntryType.selfReported => Symbols.person_edit,
      TimelineEntryType.orderRequest => Symbols.science,
      TimelineEntryType.medicationDispense => Symbols.pill,
    };
