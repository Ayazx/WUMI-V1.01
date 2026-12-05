import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../../admin/presentation/widgets/step_up_dialog.dart'
    show recentStepUpProvider;
import '../data/record_sharing_repository.dart';
import '../domain/record_sharing.dart';
import '../providers/record_sharing_provider.dart';

/// The patient **Record-sharing** section (UI-SPEC §10, D4-13, approved
/// composition ⑩ — "two selectable option-cards: Private (recommended) / Open,
/// each full description visible; a Vault-hidden-in-both row").
///
/// Treatment **A · Calm Clinical** (patient-facing). Changing the posture is a
/// GLOBAL PHI-sharing change, so it is gated by an AUTH-07 password step-up BEFORE
/// the RPC is called (the server re-verifies the same proof — never a bare RPC
/// call). Selection is optimistic + reconciled ("Saved."); a wrong step-up reverts
/// the card and shows a calm error. Tokens via `context.wumiColors.*`; every string
/// from `app_en.arb`; light + dark, WCAG-AA.
class RecordSharingSection extends ConsumerWidget {
  const RecordSharingSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final async = ref.watch(recordSharingProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.recordSharingSectionTitle)),
      body: SafeArea(
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(
            child: Padding(
              padding: EdgeInsetsDirectional.all(dimens.lg),
              child: Text(
                l10n.recordSharingError,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
          ),
          data: (sharing) => ListView(
            padding: EdgeInsetsDirectional.all(dimens.lg),
            children: [
              Text(
                l10n.recordSharingIntro,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
              ),
              SizedBox(height: dimens.lg),
              _PostureCard(
                selected: sharing.posture == RecordSharingPosture.private,
                busy: sharing.saving,
                icon: Symbols.lock,
                title: l10n.recordSharingPrivateTitle,
                badge: l10n.recordSharingRecommendedBadge,
                description: l10n.recordSharingPrivateDescription,
                onTap: () =>
                    _change(context, ref, RecordSharingPosture.private),
              ),
              SizedBox(height: dimens.sm),
              _PostureCard(
                selected: sharing.posture == RecordSharingPosture.open,
                busy: sharing.saving,
                icon: Symbols.lock_open,
                title: l10n.recordSharingOpenTitle,
                badge: null,
                description: l10n.recordSharingOpenDescription,
                onTap: () => _change(context, ref, RecordSharingPosture.open),
              ),
              SizedBox(height: dimens.lg),
              _VaultRow(),
            ],
          ),
        ),
      ),
    );
  }

  /// The step-up-gated posture change. Prompts for the AUTH-07 password proof
  /// FIRST; on cancel, nothing happens. On confirm, the proof is threaded to the
  /// notifier (which passes it to the RPC — the server re-verifies). Success shows
  /// "Saved."; a wrong step-up (or error) reverts the card + shows the message.
  Future<void> _change(
    BuildContext context,
    WidgetRef ref,
    RecordSharingPosture posture,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final current = ref.read(recordSharingProvider).value?.posture;
    if (current == posture) return;

    final verified = ref.read(recentStepUpProvider.notifier).verificationReceipt();
    final password = await _promptStepUpPassword(context);
    if (!context.mounted) return;
    if (password == null || password.isEmpty) return; // cancelled — no change.

    try {
      await ref
          .read(recordSharingProvider.notifier)
          .setPosture(
            posture,
            stepUpPassword: password,
            errorMessage: l10n.recordSharingError,
            stepUpFailedMessage: l10n.recordSharingStepUpFailed,
            offlineMessage: l10n.recordSharingOffline,
          );
      if (!context.mounted) return;
      // A successful posture change satisfies the AUTH-07 recent-window too.
      if (!verified()) return;
      messenger.showSnackBar(SnackBar(content: Text(l10n.recordSharingSaved)));
    } catch (e) {
      if (!context.mounted) return;
      final message = e is RecordSharingException
          ? e.message
          : l10n.recordSharingError;
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  /// The AUTH-07 password step-up prompt for the record-sharing change (mirrors
  /// the [showStepUpDialog] password re-auth). Returns the entered password (which
  /// the RPC re-verifies server-side) or null on cancel.
  Future<String?> _promptStepUpPassword(BuildContext context) {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _RecordSharingStepUpDialog(),
    );
  }
}

/// One selectable posture option-card (comp ⑩): radio + icon + title (+ optional
/// "Recommended" badge) + the full description always visible. ≥48dp target;
/// never color-only (radio + icon + text).
class _PostureCard extends StatelessWidget {
  const _PostureCard({
    required this.selected,
    required this.busy,
    required this.icon,
    required this.title,
    required this.badge,
    required this.description,
    required this.onTap,
  });

  final bool selected;
  final bool busy;
  final IconData icon;
  final String title;
  final String? badge;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      selected: selected,
      label: title,
      // A Material ink splash is painted in the nearest Material's ink layer,
      // which sits BELOW that Material's child — so the opaque `surface` fill
      // this card used to paint in a plain Container swallowed the ripple
      // entirely and the card read as inert on touch. `Ink` puts the fill INTO
      // the ink layer instead, so the splash (added later) lands on top of it.
      // The Material is LOCAL rather than the Scaffold's so the ink is confined
      // to this card instead of being painted across the scrolling ListView.
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(dimens.radiusMd),
          onTap: busy ? null : onTap,
          child: Ink(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(dimens.radiusMd),
              border: Border.all(
                color: selected ? colors.primary : colors.border,
                width: selected ? 2 : 1,
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: EdgeInsetsDirectional.all(dimens.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      selected
                          ? Symbols.radio_button_checked
                          : Symbols.radio_button_unchecked,
                      color: selected ? colors.primary : colors.textSecondary,
                      size: 22,
                    ),
                    SizedBox(width: dimens.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(icon, size: 18, color: colors.primary),
                              SizedBox(width: dimens.xs),
                              Flexible(
                                child: Text(
                                  title,
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (badge != null) ...[
                                SizedBox(width: dimens.xs),
                                _RecommendedBadge(label: badge!),
                              ],
                            ],
                          ),
                          SizedBox(height: dimens.xs),
                          Text(
                            description,
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RecommendedBadge extends StatelessWidget {
  const _RecommendedBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    return StatusPill(
      label: label,
      fg: colors.labNormal,
      lightTint: colors.labNormalBg,
    );
  }
}

/// The always-visible "Vault stays hidden in both" row (comp ⑩).
class _VaultRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.accentSoft,
              borderRadius: BorderRadius.circular(dimens.radiusSm),
            ),
            alignment: Alignment.center,
            child: Icon(Symbols.shield_lock, size: 20, color: colors.primary),
          ),
          SizedBox(width: dimens.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.recordSharingVaultRowTitle,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                SizedBox(height: dimens.xs / 2),
                Text(
                  l10n.recordSharingVaultRowSubtitle,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The record-sharing AUTH-07 password step-up (returns the password, or null on
/// cancel). The account password is re-verified SERVER-SIDE by the posture RPC;
/// this only captures it (mirrors the admin `showStepUpDialog` password re-auth).
class _RecordSharingStepUpDialog extends StatefulWidget {
  const _RecordSharingStepUpDialog();

  @override
  State<_RecordSharingStepUpDialog> createState() =>
      _RecordSharingStepUpDialogState();
}

class _RecordSharingStepUpDialogState
    extends State<_RecordSharingStepUpDialog> {
  final _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return AlertDialog(
      title: Text(l10n.recordSharingStepUpTitle),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.recordSharingStepUpReason,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            SizedBox(height: dimens.md),
            TextFormField(
              controller: _controller,
              obscureText: _obscure,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _confirm(),
              decoration: InputDecoration(
                labelText: l10n.authPasswordLabel,
                prefixIcon: const Icon(Symbols.lock),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscure ? Symbols.visibility : Symbols.visibility_off,
                  ),
                  tooltip: _obscure
                      ? l10n.authShowPassword
                      : l10n.authHidePassword,
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              validator: (v) =>
                  (v == null || v.isEmpty) ? l10n.authPasswordRequired : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.stepUpCancel),
        ),
        ElevatedButton(
          onPressed: _confirm,
          style: ElevatedButton.styleFrom(minimumSize: const Size(96, 48)),
          child: Text(l10n.stepUpConfirm),
        ),
      ],
    );
  }
}
