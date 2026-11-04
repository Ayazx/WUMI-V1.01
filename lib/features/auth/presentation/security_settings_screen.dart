import 'package:flutter/foundation.dart' show kDebugMode, kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../admin/presentation/widgets/step_up_dialog.dart';
import '../providers/auth_actions_provider.dart';
import '../providers/biometric_provider.dart';
import '../providers/mfa_provider.dart';
import '../providers/security_settings_provider.dart';

/// Per-user Security Settings (UI-SPEC §5.1, D-55 — Treatment B · Warm Depth).
///
/// FOUNDER-APPROVED DESIGN (2026-06-22, 01-10): **Option B · Grouped list** — a
/// small section label sits OUTSIDE each white grouped card (`labelMedium` /
/// `labelLarge` in `colorScheme.primary`); the card holds that section's rows
/// separated by hairline dividers. Every toggle / radio / input row stays
/// flat-legible (floor rule). Tokens only — never raw hex (D-08).
///
/// Sections (the LOCKED UI-SPEC §5.1 set):
///   1. Two-factor authentication (TOTP status + manage; SMS row inline-disabled
///      "Coming soon" until the gateway — DF-13)
///   2. Phone number (add+verify; the send action is inline-disabled in
///      production until the SMS gateway lands — DF-13)
///   3. Biometric unlock (toggle, D-52 — disabled if no hardware)
///   4. Session security (lock-on-close toggle + idle-timeout picker, D-54)
///   5. Vault unlock method (biometric / 6-digit code RADIO — the lock itself is
///      NOT toggleable, PDPB duty, D-53)
///   6. Log out (D-40 purge via authActionsProvider, behind a confirm dialog)
///
/// Also hosts DF-20 (this is the real Settings screen the admin/super-admin
/// shells route to, so every role has a reachable Log out) and DF-22 (a
/// kDebugMode-only "Developer / Debug menu" row → /debug, tree-shaken from
/// release).
class SecuritySettingsScreen extends ConsumerWidget {
  const SecuritySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    final settingsAsync = ref.watch(securitySettingsProvider);
    final biometric = ref.watch(biometricProvider).value;
    final biometricAvailable = biometric?.isAvailable ?? false;
    final factorsAsync = ref.watch(mfaFactorsProvider);
    final hasTotp = factorsAsync.value?.isNotEmpty ?? false;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.securityTitle)),
      body: SafeArea(
        child: settingsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(child: Text(l10n.commonGenericError)),
          data: (settings) => ListView(
            padding: EdgeInsetsDirectional.all(dimens.lg),
            children: [
              // ── Section 1: Two-factor authentication ────────────────────
              _SectionCard(
                label: l10n.security2faSection,
                children: [
                  ListTile(
                    leading: const Icon(Symbols.shield),
                    title: Text(l10n.security2faAuthApp),
                    subtitle: Text(
                      hasTotp
                          ? l10n.security2faActive
                          : l10n.security2faNotSetUp,
                    ),
                    trailing: hasTotp
                        ? _OnChip(label: l10n.statusOn)
                        : null,
                    onTap: () => context.push(RouteNames.mfaSetup),
                  ),
                  const _HairlineDivider(),
                  // SMS 2FA — inline-disabled + "Coming soon" (DF-13). Not
                  // tappable; honest built-then-stopped state (ENGINEERING.md §2.1).
                  ListTile(
                    enabled: false,
                    leading: const Icon(Symbols.sms),
                    title: Text(l10n.security2faSms),
                    // Bound the trailing chip: _RenderListTile lays `trailing`
                    // out FIRST at its intrinsic width and only then tightens
                    // the title column to what is left, so an unbounded chip
                    // starves the row's own title (at a 2x text scale the chip
                    // grows to ~179dp and clips "SMS verification" mid-word).
                    // See _ComingSoonChip for the matching Flexible label.
                    trailing: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 120),
                      child: _ComingSoonChip(label: l10n.statusComingSoon),
                    ),
                  ),
                ],
              ),

              // ── Section 2: Phone number ─────────────────────────────────
              _SectionCard(
                label: l10n.securityPhoneSection,
                children: [
                  ListTile(
                    // In production the send action is gated (DF-13), so the row
                    // is inline-disabled there; in debug it opens the real
                    // phone-add flow (test-OTP path).
                    enabled: !kReleaseMode,
                    leading: const Icon(Symbols.phone_iphone),
                    title: Text(l10n.securityPhoneAdd),
                    subtitle:
                        kReleaseMode ? Text(l10n.securityPhoneComingSoon) : null,
                    // Same trailing bound as the SMS-2FA row — the chip must not
                    // be allowed to take the title's width (ENGINEERING.md §2.8: the
                    // fix lands on every row sharing the root cause).
                    trailing: kReleaseMode
                        ? ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 120),
                            child: _ComingSoonChip(
                              label: l10n.statusComingSoon,
                            ),
                          )
                        : const Icon(Symbols.chevron_right),
                    onTap: kReleaseMode
                        ? null
                        : () => context.push(RouteNames.phoneAdd),
                  ),
                ],
              ),

              // ── Section 3: Biometric unlock ─────────────────────────────
              _SectionCard(
                label: l10n.securityBiometricSection,
                children: [
                  _BiometricToggleRow(
                    enabled: biometricAvailable,
                    value: settings.biometricEnabled && biometricAvailable,
                    // DF-34: step-up re-auth before changing the biometric toggle.
                    onChanged: biometricAvailable
                        ? (v) => _withStepUp(
                              context,
                              ref,
                              reason: l10n.securityStepUpReason,
                              apply: () => ref
                                  .read(securitySettingsProvider.notifier)
                                  .setBiometricEnabled(v),
                            )
                        : null,
                  ),
                ],
              ),

              // ── Section 4: Session security ─────────────────────────────
              _SectionCard(
                label: l10n.securitySessionSection,
                children: [
                  SwitchListTile.adaptive(
                    secondary: const Icon(Symbols.lock_clock),
                    title: Text(l10n.securitySessionLockTitle),
                    subtitle: Text(l10n.securitySessionLockSubtitle),
                    value: settings.sessionLockEnabled,
                    // DF-34: step-up re-auth before changing the lock-on-close policy.
                    onChanged: (v) => _withStepUp(
                      context,
                      ref,
                      reason: l10n.securityStepUpReason,
                      apply: () => ref
                          .read(securitySettingsProvider.notifier)
                          .setSessionLockEnabled(v),
                    ),
                  ),
                  // Idle-timeout picker — visible only when lock-on-close is on.
                  if (settings.sessionLockEnabled) ...[
                    const _HairlineDivider(),
                    Padding(
                      padding: EdgeInsetsDirectional.all(dimens.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.securityIdleTimeoutLabel,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          SizedBox(height: dimens.sm),
                          _IdleTimeoutPicker(
                            selectedMinutes: settings.idleTimeoutMinutes,
                            // DF-34: step-up re-auth before changing the idle timeout.
                            onSelected: (m) => _withStepUp(
                              context,
                              ref,
                              reason: l10n.securityStepUpReason,
                              apply: () => ref
                                  .read(securitySettingsProvider.notifier)
                                  .setIdleTimeout(m),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),

              // ── Section 5: Vault unlock method (lock NOT toggleable) ─────
              // RadioGroup is the non-deprecated API (post-Flutter-3.32): the
              // group's value + change handler live on the ancestor; each
              // RadioListTile only declares its own value.
              _SectionCard(
                label: l10n.securityVaultSection,
                children: [
                  Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: dimens.md,
                      end: dimens.md,
                      top: dimens.md,
                    ),
                    child: Text(
                      l10n.securityVaultHelper,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: context.wumiColors.textSecondary,
                          ),
                    ),
                  ),
                  RadioGroup<VaultUnlockMethod>(
                    groupValue: settings.vaultUnlockMethod,
                    onChanged: (m) => _setVaultMethod(context, ref, m),
                    child: Column(
                      children: [
                        RadioListTile<VaultUnlockMethod>(
                          value: VaultUnlockMethod.biometric,
                          title: Text(l10n.securityVaultMethodBiometric),
                          secondary: const Icon(Symbols.fingerprint),
                        ),
                      ],
                    ),
                  ),
                  const _HairlineDivider(),
                  // 6-digit code — inline-disabled "Coming soon" (DF-33), the
                  // SAME treatment as the SMS-2FA row. Full PIN capture/unlock
                  // is Phase 3 (DF-09); until then the method can only be
                  // biometric, so this row is non-selectable (never persists
                  // `.code`) rather than a silent no-op that reads as broken.
                  ListTile(
                    enabled: false,
                    leading: const Icon(Symbols.pin),
                    title: Text(l10n.securityVaultMethodCode),
                    // Same trailing bound as the SMS-2FA row (see there).
                    trailing: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 120),
                      child: _ComingSoonChip(label: l10n.statusComingSoon),
                    ),
                  ),
                ],
              ),

              SizedBox(height: dimens.sm),

              // ── Section 6: Log out (D-40) ───────────────────────────────
              _LogoutButton(),

              // ── DF-22: kDebugMode-only Developer / Debug menu entry ─────
              // Wrapped in if(kDebugMode) so release builds tree-shake it. This
              // is one of the two in-app entries that finally make the §9
              // jump-to-screen backdoor reachable on-device (the other is the
              // login-logo long-press).
              if (kDebugMode) ...[
                SizedBox(height: dimens.lg),
                _SectionCard(
                  label: l10n.securityDeveloperSection,
                  children: [
                    ListTile(
                      leading: const Icon(Symbols.bug_report),
                      title: Text(l10n.securityDeveloperMenu),
                      trailing: const Icon(Symbols.chevron_right),
                      onTap: () => context.push(RouteNames.debugMenu),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _setVaultMethod(
    BuildContext context,
    WidgetRef ref,
    VaultUnlockMethod? method,
  ) {
    if (method == null) return;
    // Re-selecting the already-active method is a no-op (don't prompt step-up).
    // In Phase 1 only biometric is selectable (DF-33), so this guard means the
    // vault-method step-up never fires spuriously; the gate is here for
    // consistency and for Phase 3 (DF-09) when the code method returns.
    final current = ref.read(securitySettingsProvider).value?.vaultUnlockMethod;
    if (method == current) return;
    // DF-34: step-up re-auth before changing the vault unlock method.
    _withStepUp(
      context,
      ref,
      reason: AppLocalizations.of(context)!.securityStepUpReason,
      apply: () => ref
          .read(securitySettingsProvider.notifier)
          .setVaultUnlockMethod(method),
    );
  }

  /// DF-34: gate a sensitive security-settings change behind the AUTH-07 step-up
  /// re-auth (D-39). If a recent step-up is still fresh (~5 min) the change
  /// applies immediately; otherwise the password step-up is prompted and [apply]
  /// runs ONLY on [StepUpResult.verified] — on cancel it is a no-op, so the
  /// control does not flip. Mirrors the admin user-detail gate
  /// (admin_user_detail_screen.dart). Every sensitive toggle/radio/picker on this
  /// screen routes through here (fix-across-all-flows, ENGINEERING.md §2.8).
  Future<void> _withStepUp(
    BuildContext context,
    WidgetRef ref, {
    required String reason,
    required Future<void> Function() apply,
  }) async {
    if (!ref.read(recentStepUpProvider.notifier).isFresh) {
      final result = await showStepUpDialog(context, ref, reason: reason);
      if (!context.mounted || result != StepUpResult.verified) return;
    }
    await apply();
  }
}

/// A grouped-card section (Option B): the [label] sits OUTSIDE the white card in
/// `colorScheme.primary`; the card holds [children] (rows) with hairline
/// dividers between them. Treatment B Warm Depth.
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.label, required this.children});

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section label OUTSIDE the card (founder-approved Option B).
          Padding(
            padding: EdgeInsetsDirectional.only(
              start: dimens.sm,
              bottom: dimens.sm,
            ),
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          Card(
            margin: EdgeInsetsDirectional.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(dimens.radiusLg),
              side: BorderSide(color: colors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(children: children),
          ),
        ],
      ),
    );
  }
}

/// A hairline divider between rows within a grouped card.
class _HairlineDivider extends StatelessWidget {
  const _HairlineDivider();

  @override
  Widget build(BuildContext context) =>
      Divider(height: 1, color: context.wumiColors.border);
}

/// Biometric toggle row (D-52). Disabled with a tooltip when no biometric
/// hardware is present (UI-SPEC §5.1). Stays flat-legible (floor rule).
class _BiometricToggleRow extends StatelessWidget {
  const _BiometricToggleRow({
    required this.enabled,
    required this.value,
    required this.onChanged,
  });

  final bool enabled;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tile = SwitchListTile.adaptive(
      secondary: const Icon(Symbols.fingerprint),
      title: Text(l10n.securityBiometricTitle),
      subtitle: Text(
        enabled
            ? l10n.securityBiometricSubtitle
            : l10n.securityBiometricUnavailable,
      ),
      value: value,
      onChanged: onChanged,
    );
    // When unavailable, wrap in a Tooltip explaining why (a11y: not a dead
    // silent control).
    return enabled
        ? tile
        : Tooltip(message: l10n.securityBiometricUnavailable, child: tile);
  }
}

/// The idle-timeout ChoiceChip group (D-54): 5 / 15 / 30 / 60 min / Never.
class _IdleTimeoutPicker extends StatelessWidget {
  const _IdleTimeoutPicker({
    required this.selectedMinutes,
    required this.onSelected,
  });

  final int selectedMinutes;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    // (minutes, label). 0 = "Never".
    final options = <(int, String)>[
      (5, l10n.securityTimeout5),
      (15, l10n.securityTimeout15),
      (30, l10n.securityTimeout30),
      (60, l10n.securityTimeout60),
      (0, l10n.securityTimeoutNever),
    ];
    return Wrap(
      spacing: dimens.sm,
      runSpacing: dimens.sm,
      children: [
        for (final (minutes, label) in options)
          ChoiceChip(
            label: Text(label),
            selected: selectedMinutes == minutes,
            onSelected: (_) => onSelected(minutes),
          ),
      ],
    );
  }
}

/// An "On" status pill (accent + check icon + text — never color-only).
class _OnChip extends StatelessWidget {
  const _OnChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.sm,
        vertical: dimens.xs,
      ),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Symbols.check_circle, size: 16, color: colors.consentGranted),
          SizedBox(width: dimens.xs),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}

/// A neutral "Coming soon" chip for inline-disabled credential-gated rows
/// (icon + text — never color-only, per the founder's inline-disabled choice).
class _ComingSoonChip extends StatelessWidget {
  const _ComingSoonChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.sm,
        vertical: dimens.xs,
      ),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Symbols.schedule, size: 16, color: colors.textSecondary),
          SizedBox(width: dimens.xs),
          // Flexible so the label can actually USE the caller's maxWidth bound:
          // a `mainAxisSize.min` Row hands its non-flex children unbounded
          // constraints, so a bare Text here would take its natural width and
          // overflow the ConstrainedBox instead of fitting inside it. No
          // ellipsis — this is a status label, so it WRAPS (founder rule:
          // status text is never truncated).
          Flexible(
            child: Text(
              label,
              // The theme default (`onSurface`), NOT `textSecondary`: this
              // label is painted directly on the chip's `accentSoft` fill, and
              // that pair measures 4.34 / 4.40 / 4.25 across the three LIGHT
              // themes — below the 4.5 floor in all of them. `onSurface` on the
              // same fill is 11.58 at worst. The ICON above may stay
              // `textSecondary`: it is decorative, the label carries the
              // meaning, so it answers to the 3.0 graphics floor.
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        ],
      ),
    );
  }
}

/// The Log out action (UI-SPEC §2.2 / D-40). Full-width OutlinedButton behind a
/// confirm dialog; runs the D-40 purge via [AuthActions.signOut].
class _LogoutButton extends ConsumerWidget {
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
    final busy = ref.watch(authActionsProvider).isLoading;
    return OutlinedButton.icon(
      onPressed: busy ? null : () => _confirmLogout(context, ref),
      icon: const Icon(Symbols.logout),
      label: Text(l10n.authLogOut),
    );
  }
}
