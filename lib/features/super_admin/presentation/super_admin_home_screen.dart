import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../analytics/widgets/role_analytics_panel.dart';
import '../../auth/providers/auth_state_provider.dart';
import '../../shell/widgets/shell_widgets.dart';

/// Super-admin home dashboard (UI-SPEC 6.1 — staff density, platform scope).
/// FIXED glass header over a SCROLLABLE body of honest "0" stat tiles + a
/// placeholder card + "Quick actions" grid of "Soon" placeholders.
class SuperAdminHomeScreen extends ConsumerWidget {
  const SuperAdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final email = ref.watch(authStateProvider).value?.email ?? '';
    final name = shellDisplayNameFromEmail(email, fallback: l10n.roleSuperAdmin);

    return Column(
      children: [
        ShellGlassHeader(
          greeting: l10n.shellGreeting(name),
          roleLabel: l10n.roleSuperAdmin,
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsetsDirectional.all(dimens.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ShellStatRow(
                  tiles: [
                    ShellStatTile(label: l10n.superAdminStatUsers),
                    ShellStatTile(label: l10n.superAdminStatFacilities),
                  ],
                ),
                SizedBox(height: dimens.md),
                ShellPrimaryCard(
                  title: l10n.superAdminPrimaryCardTitle,
                  helper: l10n.superAdminPrimaryCardHelper,
                ),
                SizedBox(height: dimens.md),
                const PlatformAnalyticsPanel(silentOnError: true),
                SizedBox(height: dimens.md),
                Text(
                  l10n.shellQuickActions,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                SizedBox(height: dimens.sm),
                ShellQuickActionGrid(
                  cards: [
                    ShellQuickActionCard(
                      icon: Symbols.group,
                      label: l10n.superAdminActionUsers,
                    ),
                    ShellQuickActionCard(
                      icon: Symbols.history,
                      label: l10n.superAdminActionAudit,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
