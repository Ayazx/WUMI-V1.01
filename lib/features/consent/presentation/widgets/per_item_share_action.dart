import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';
import '../../data/record_sharing_repository.dart';
import '../../providers/record_sharing_provider.dart';

/// A per-item record-sharing action (UI-SPEC §10, D4-13) — surfaced on a
/// timeline row / detail (patient side):
///
///  - [PerItemShareMode.hide] — "Hide from providers" (Open-posture per-item
///    revoke). DESTRUCTIVE: shows the care-safety confirm before hiding.
///  - [PerItemShareMode.reveal] — "Share with my provider" (expose a Vault item).
///    Non-destructive: applies directly.
///
/// [resourceType] is the wire discriminator the RPC expects
/// (`encounter`|`observation`|`diagnostic_report`|`medication_request`|`allergy`|
/// `condition`|`attachment`); [resourceId] is the source row's id. A stale /
/// not-owned resource surfaces the calm "no longer available" copy (`not_found`).
enum PerItemShareMode { hide, reveal }

class PerItemShareAction extends ConsumerStatefulWidget {
  const PerItemShareAction({
    required this.mode,
    required this.resourceType,
    required this.resourceId,
    super.key,
  });

  final PerItemShareMode mode;
  final String resourceType;
  final String resourceId;

  @override
  ConsumerState<PerItemShareAction> createState() => _PerItemShareActionState();
}

class _PerItemShareActionState extends ConsumerState<PerItemShareAction> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final isHide = widget.mode == PerItemShareMode.hide;

    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        icon: Icon(isHide ? Symbols.visibility_off : Symbols.visibility, size: 18),
        label: Text(isHide ? l10n.perItemHideCta : l10n.perItemRevealCta),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          foregroundColor: isHide ? colors.textSecondary : colors.primary,
        ),
        onPressed: _busy ? null : _run,
      ),
    );
  }

  Future<void> _run() async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final isHide = widget.mode == PerItemShareMode.hide;

    // Hiding is destructive (care-safety) → confirm first (comp ⑩ / §Destructive).
    if (isHide) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(l10n.perItemHideConfirmTitle),
          content: Text(l10n.perItemHideConfirmBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.perItemHideConfirmKeep),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.perItemHideConfirmAction),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    setState(() => _busy = true);
    final notifier = ref.read(recordSharingProvider.notifier);
    try {
      if (isHide) {
        await notifier.hideItem(
          resourceType: widget.resourceType,
          resourceId: widget.resourceId,
          errorMessage: l10n.perItemError,
          notFoundMessage: l10n.perItemNotFound,
          offlineMessage: l10n.recordSharingOffline,
        );
      } else {
        await notifier.revealItem(
          resourceType: widget.resourceType,
          resourceId: widget.resourceId,
          errorMessage: l10n.perItemError,
          notFoundMessage: l10n.perItemNotFound,
          offlineMessage: l10n.recordSharingOffline,
        );
      }
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(isHide ? l10n.perItemHiddenToast : l10n.perItemRevealedToast),
      ));
    } on RecordSharingException catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
