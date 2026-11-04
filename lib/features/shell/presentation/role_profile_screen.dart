import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/role_chip.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/providers/auth_actions_provider.dart';
import '../../auth/providers/auth_state_provider.dart';
import '../widgets/shell_widgets.dart';

/// Minimal role profile placeholder (UI-SPEC 5.2 — Treatment B · Warm Depth).
///
/// Shared by every role shell's Profile tab. Phase-1 scope is deliberately
/// minimal: an identity summary card (display name + email + role chip), link
/// rows to Security (placeholder) and Appearance (the user-facing theme picker is
/// QUAL-04, a later phase — shown as "Coming soon" here), and a "Log out" action
/// that runs the real D-40 purge via [AuthActions.signOut] behind a confirm
/// dialog (UI-SPEC 2.2). The full profile editor is a later phase.
class RoleProfileScreen extends ConsumerWidget {
  const RoleProfileScreen({
    super.key,
    required this.roleLabel,
    this.showProviderBadge = false,
  });

  /// The localized role noun for the identity chip (e.g. "Doctor").
  final String roleLabel;

  /// When true (the clinician shells — doctor/nurse), the Profile links include
  /// a "My provider badge" row to `RouteNames.clinicianBadge` (DF-45 / D4-06 —
  /// the patient-scans-provider-badge grantee path). Off for non-clinical roles.
  final bool showProviderBadge;

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.authLogOut),
        content: Text(l10n.authLogOutConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.authLogOut),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(authActionsProvider.notifier).signOut();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    final email = ref.watch(authStateProvider).value?.email ?? '';
    final displayName = shellDisplayNameFromEmail(email, fallback: roleLabel);
    final busy = ref.watch(authActionsProvider).isLoading;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.profileTitle)),
      body: ListView(
        padding: EdgeInsetsDirectional.all(dimens.lg),
        children: [
          // Identity summary card.
          Card(
            margin: EdgeInsetsDirectional.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(dimens.radiusLg),
              side: BorderSide(color: colors.border),
            ),
            child: Padding(
              padding: EdgeInsetsDirectional.all(dimens.md),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: colors.accentSoft,
                    child: Icon(
                      Symbols.person,
                      color: colors.primary,
                      size: 32,
                    ),
                  ),
                  SizedBox(width: dimens.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (email.isNotEmpty) ...[
                          SizedBox(height: dimens.xs),
                          // The address WRAPS — it is never ellipsized. This is
                          // the ONLY surface in an active session that shows the
                          // signed-in user their own address, so a clipped value
                          // was unrecoverable in-app, not merely cosmetic. The
                          // column is ~208dp (360 − 48 list padding − 32 card
                          // padding − 56 avatar − 16 gap), which holds ~33
                          // characters at bodySmall and only ~22 at the 1.5x
                          // text scale this app's demographic uses. The Card has
                          // no fixed height, so a second line moves nothing.
                          // `displayName` above keeps its single line on
                          // purpose: it is shellDisplayNameFromEmail's one short
                          // token, not a stored name.
                          Text(
                            email,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.textSecondary),
                          ),
                        ],
                        SizedBox(height: dimens.sm),
                        RoleChip(label: roleLabel),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: dimens.lg),

          // Link rows (Security / Appearance) — placeholders for Phase 1.
          Card(
            margin: EdgeInsetsDirectional.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(dimens.radiusLg),
              side: BorderSide(color: colors.border),
            ),
            child: Column(
              children: [
                // Clinician-only (doctor/nurse): the provider badge a patient
                // scans to share their record (DF-45 / D4-06). Above Security so
                // it is the first clinical affordance in the Profile links.
                if (showProviderBadge) ...[
                  ListTile(
                    leading: Icon(Symbols.qr_code_2, color: colors.primary),
                    title: Text(l10n.providerBadgeTitle),
                    trailing: Icon(
                      Symbols.chevron_right,
                      color: colors.textSecondary,
                    ),
                    onTap: () => context.push(RouteNames.clinicianBadge),
                  ),
                  Divider(height: 1, color: colors.border),
                ],
                ListTile(
                  leading: Icon(Symbols.shield, color: colors.primary),
                  title: Text(l10n.profileLinkSecurity),
                  trailing: Icon(
                    Symbols.chevron_right,
                    color: colors.textSecondary,
                  ),
                  // 01-10: the Security link now opens the real Security Settings
                  // screen (D-55) instead of a "coming soon" snackbar.
                  onTap: () => context.push(RouteNames.accountSecurity),
                ),
                Divider(height: 1, color: colors.border),
                ListTile(
                  leading: Icon(Symbols.palette, color: colors.primary),
                  title: Text(l10n.profileLinkAppearance),
                  trailing: Icon(
                    Symbols.chevron_right,
                    color: colors.textSecondary,
                  ),
                  // DF-134 — opens the Appearance picker directly, on the
                  // ACCOUNT-shared alias.
                  //
                  // This row used to push `RouteNames.patientSettings`, and the
                  // comment here claimed "every role's Profile reaches it".
                  // That was never true in a running app: this screen is the
                  // profile for the eight NON-patient roles, and `_redirect`
                  // case (f) bounces every one of them off `/patient/*` to
                  // their own home — so the tap silently threw the user back to
                  // Home and no staff role could change the theme at all.
                  // The picker really is role-agnostic; only its PATH was not.
                  //
                  // It goes to the picker rather than the settings hub because
                  // the hub's other rows (Record sharing, Reminder preferences)
                  // are patient-specific, and because this row is LABELLED
                  // "Appearance" — label and destination now agree.
                  onTap: () => context.push(RouteNames.accountAppearance),
                ),
              ],
            ),
          ),
          SizedBox(height: dimens.xl),

          // Log out (full-width, ≥52dp via the themed OutlinedButton contract).
          OutlinedButton.icon(
            onPressed: busy ? null : () => _confirmLogout(context, ref),
            icon: const Icon(Symbols.logout),
            label: Text(l10n.authLogOut),
          ),
        ],
      ),
    );
  }
}
