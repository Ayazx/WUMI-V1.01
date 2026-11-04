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
import '../../patient/presentation/widgets/patient_photo_manager.dart';
import '../../shell/widgets/shell_widgets.dart';
import '../providers/profile_provider.dart';

/// The patient **Profile hub** (UI-SPEC §5 — Treatment **B · Warm Depth**).
///
/// Replaces the minimal shared [RoleProfileScreen] for the PATIENT role: an
/// identity summary card (avatar + name + email + role chip, resolved over
/// `api_get_my_record` via [profileProvider]) sits above a Warm-Depth list of
/// link rows to every Phase-3 surface — Medical info (Plan 04) · Profile edit
/// (Plan 08 §7) · Consent / Manage access (existing) · Access history (Plan 07) ·
/// Vault (behind step-up, a `lock` affordance — Plan 11) · Settings (Plan 09) —
/// plus Log out (the existing confirm + D-40 purge). This is the navigation
/// backbone of the phase.
///
/// The other roles keep the shared [RoleProfileScreen] until their own phases.
class ProfileHubScreen extends ConsumerWidget {
  const ProfileHubScreen({super.key});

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
    final profileAsync = ref.watch(profileProvider);
    // Prefer the decrypted record name; fall back to the email-derived name
    // while the profile resolves (or if the identity read is unavailable).
    final resolvedName = profileAsync.value?.profile.displayName;
    final displayName = (resolvedName != null && resolvedName.isNotEmpty)
        ? resolvedName
        : shellDisplayNameFromEmail(email, fallback: l10n.rolePatient);
    final busy = ref.watch(authActionsProvider).isLoading;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.profileTitle)),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsetsDirectional.all(dimens.lg),
          children: [
            // ── Identity summary card (photo + name + email + role chip) ─────
            _IdentityCard(
              displayName: displayName,
              email: email,
              roleLabel: l10n.rolePatient,
              loading: profileAsync.isLoading,
              patientId: profileAsync.value?.profile.patientId,
              photoPath: profileAsync.value?.profile.photoPath,
            ),
            SizedBox(height: dimens.lg),

            // ── Link rows to every Phase-3 surface ───────────────────────────
            Card(
              margin: EdgeInsetsDirectional.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(dimens.radiusLg),
                side: BorderSide(color: colors.border),
              ),
              child: Column(
                children: [
                  _HubRow(
                    icon: Symbols.medical_information,
                    label: l10n.profileHubMedicalInfo,
                    onTap: () => context.push(RouteNames.patientMedicalInfo),
                  ),
                  _HubDivider(),
                  _HubRow(
                    icon: Symbols.edit,
                    label: l10n.profileHubEditProfile,
                    onTap: () => context.push(RouteNames.patientProfileEdit),
                  ),
                  _HubDivider(),
                  _HubRow(
                    icon: Symbols.shield_person,
                    label: l10n.profileHubManageAccess,
                    onTap: () => context.push(RouteNames.consentList),
                  ),
                  _HubDivider(),
                  _HubRow(
                    icon: Symbols.history,
                    label: l10n.profileHubAccessHistory,
                    onTap: () => context.push(RouteNames.patientAccessHistory),
                  ),
                  _HubDivider(),
                  // Vault — behind the step-up gate (Plan 11); shown with a
                  // "protected" lock affordance per UI-SPEC §5.
                  _HubRow(
                    icon: Symbols.lock,
                    label: l10n.profileHubVault,
                    trailingLabel: l10n.profileHubVaultProtected,
                    onTap: () => context.push(RouteNames.vaultGate),
                  ),
                  _HubDivider(),
                  _HubRow(
                    icon: Symbols.settings,
                    label: l10n.profileHubSettings,
                    // Plan 03-09: the Settings hub is now real (Appearance +
                    // Security). Points at the hub, not straight at Security.
                    onTap: () => context.push(RouteNames.patientSettings),
                  ),
                ],
              ),
            ),
            SizedBox(height: dimens.xl),

            // ── Log out (full-width; the existing confirm + D-40 purge) ──────
            OutlinedButton.icon(
              onPressed: busy ? null : () => _confirmLogout(context, ref),
              icon: const Icon(Symbols.logout),
              label: Text(l10n.authLogOut),
            ),
          ],
        ),
      ),
    );
  }
}

/// The identity summary card (UI-SPEC §5) — photo + name + email + role chip.
/// The avatar is the D4-09 patient-photo manager: the patient sets/changes their
/// own photo here (self grant), rendered over the canonical `photo_path` or an
/// honest initials avatar. A skeleton shimmer line replaces the name while the
/// record read resolves.
class _IdentityCard extends StatelessWidget {
  const _IdentityCard({
    required this.displayName,
    required this.email,
    required this.roleLabel,
    required this.loading,
    required this.patientId,
    required this.photoPath,
  });

  final String displayName;
  final String email;
  final String roleLabel;
  final bool loading;
  final String? patientId;
  final String? photoPath;

  String get _initials {
    final parts = displayName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty);
    final buf = StringBuffer();
    for (final p in parts.take(2)) {
      buf.write(p[0].toUpperCase());
    }
    return buf.isEmpty ? '?' : buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final theme = Theme.of(context);
    final id = patientId;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: colors.border),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Row(
          children: [
            if (id != null)
              PatientPhotoManager(
                patientId: id,
                initials: _initials,
                photoPath: photoPath,
                canEdit: true,
                radius: 28,
              )
            else
              CircleAvatar(
                radius: 28,
                backgroundColor: colors.accentSoft,
                child: Icon(Symbols.person, color: colors.primary, size: 32),
              ),
            SizedBox(width: dimens.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (loading)
                    _SkeletonLine(width: 140, colors: colors, dimens: dimens)
                  else
                    // The patient's own name WRAPS — it is never ellipsized.
                    // The identity column here is 208dp (312 list − 32 card
                    // padding − 56 avatar − 16 gap), and a normal three/four-part
                    // Pakistani name such as "Ahmed Abdul Rehman Khan"
                    // measures ~230dp at titleMedium, so the previous
                    // `maxLines: 1` clipped the patient's own name on the screen
                    // that exists to show it. The Card has no fixed height, so
                    // the extra line moves nothing else.
                    Text(displayName, style: theme.textTheme.titleMedium),
                  if (email.isNotEmpty) ...[
                    SizedBox(height: dimens.xs),
                    // Same treatment for the address: this is the signed-in
                    // user's own identity and the same 208dp column holds only
                    // ~34 characters at 1.0x — ~22 at the 1.5x scale this app's
                    // demographic uses. Fixed with the identical clip on the
                    // shared RoleProfileScreen card (ENGINEERING.md §2.8: fix a
                    // defect everywhere it occurs).
                    Text(
                      email,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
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
    );
  }
}

/// One Warm-Depth link row: leading icon tile · label · optional trailing status
/// label · chevron. Touch target ≥ 48dp via ListTile's contract.
class _HubRow extends StatelessWidget {
  const _HubRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailingLabel,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? trailingLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return ListTile(
      leading: Icon(icon, color: colors.primary),
      title: Text(label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailingLabel != null) ...[
            Text(
              trailingLabel!,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: colors.textSecondary),
            ),
            SizedBox(width: dimens.sm),
          ],
          Icon(Symbols.chevron_right, color: colors.textSecondary),
        ],
      ),
      onTap: onTap,
    );
  }
}

class _HubDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      Divider(height: 1, color: context.wumiColors.border);
}

class _SkeletonLine extends StatelessWidget {
  const _SkeletonLine({
    required this.width,
    required this.colors,
    required this.dimens,
  });

  final double width;
  final WumiColors colors;
  final WumiDimens dimens;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: 16,
      decoration: BoxDecoration(
        color: colors.border,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
    );
  }
}
