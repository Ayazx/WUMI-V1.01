import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';

/// The **Settings hub** (UI-SPEC §10, QUAL-04/DF-15 — Treatment **B · Warm
/// Depth**). Reached from the Profile hub's "Settings" row.
///
/// Hosts two link rows — **Appearance** (the user-facing 3-theme × light/dark
/// picker, [RouteNames.patientAppearance]) and the existing **Security
/// Settings** ([RouteNames.securitySettings], built in Phase 1). It does NOT
/// duplicate the Security screen — it links to it, so there is one source of
/// truth (ENGINEERING.md fix-everywhere). Every string is from `app_en.arb`; all
/// color/spacing via `context.wumiColors.*`/`.wumiDimens.*` (no raw hex).
class SettingsHubScreen extends StatelessWidget {
  const SettingsHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsetsDirectional.all(dimens.lg),
          children: [
            Card(
              margin: EdgeInsetsDirectional.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(dimens.radiusLg),
                side: BorderSide(color: colors.border),
              ),
              child: Column(
                children: [
                  _SettingsRow(
                    icon: Symbols.palette,
                    label: l10n.settingsSectionAppearance,
                    subtitle: l10n.settingsAppearanceSubtitle,
                    onTap: () => context.push(RouteNames.patientAppearance),
                  ),
                  Divider(height: 1, color: colors.border),
                  // Record sharing (Plan 04-09, D4-13, UI-SPEC §10): the Private/Open
                  // posture control (step-up-gated) + per-item hide/reveal.
                  _SettingsRow(
                    icon: Symbols.visibility_lock,
                    label: l10n.recordSharingSectionTitle,
                    subtitle: l10n.recordSharingSettingsSubtitle,
                    onTap: () => context.push(RouteNames.patientRecordSharing),
                  ),
                  Divider(height: 1, color: colors.border),
                  // Appointment reminders (Plan 07-15, D7-23 / D7-39, UI-SPEC
                  // surface 9): lead times + the notification permission
                  // ladder. Linked HERE and not only in the debug menu — a
                  // screen the patient cannot reach from the app is an unbuilt
                  // feature that reads as done (M-045).
                  _SettingsRow(
                    icon: Symbols.notifications_active,
                    label: l10n.reminderPrefsTitle,
                    subtitle: l10n.settingsRemindersSubtitle,
                    onTap: () =>
                        context.push(RouteNames.patientReminderPreferences),
                  ),
                  Divider(height: 1, color: colors.border),
                  _SettingsRow(
                    icon: Symbols.shield,
                    label: l10n.settingsSectionSecurity,
                    subtitle: l10n.settingsSecuritySubtitle,
                    // Link (do NOT duplicate) the built Phase-1 Security screen.
                    onTap: () => context.push(RouteNames.securitySettings),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One Warm-Depth settings row: leading icon · label + subtitle · chevron.
/// Touch target ≥ 48dp via the [ListTile] contract.
class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    return ListTile(
      leading: Icon(icon, color: colors.primary),
      title: Text(label),
      subtitle: Text(
        subtitle,
        style: Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(color: colors.textSecondary),
      ),
      trailing: Icon(Symbols.chevron_right, color: colors.textSecondary),
      onTap: onTap,
    );
  }
}
