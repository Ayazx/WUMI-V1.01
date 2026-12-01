import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../analytics/widgets/role_analytics_panel.dart';
import '../../auth/providers/auth_state_provider.dart';
import '../../shell/widgets/shell_widgets.dart';
import 'widgets/admin_governance_panels.dart';

/// Admin (clinic/hospital) home dashboard (UI-SPEC 6.1 — staff density).
///
/// FIXED glass header over a SCROLLABLE body of honest "0" stat tiles + a
/// placeholder card + a "Quick actions" grid. NOTE: the **Manage users** card is
/// a REAL action — it navigates to the Plan 06 admin Users list ([adminUsers],
/// the Authz branch), so it carries no "Soon" pill. "Settings" remains a
/// placeholder this phase.
class AdminHomeScreen extends ConsumerWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final email = ref.watch(authStateProvider).value?.email ?? '';
    final name = shellDisplayNameFromEmail(email, fallback: l10n.roleAdmin);

    return Column(
      children: [
        ShellGlassHeader(
          greeting: l10n.shellGreeting(name),
          roleLabel: l10n.roleAdmin,
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsetsDirectional.all(dimens.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ShellStatRow(
                  tiles: [
                    ShellStatTile(label: l10n.adminStatStaff),
                    ShellStatTile(label: l10n.adminStatPending),
                  ],
                ),
                SizedBox(height: dimens.md),
                ShellPrimaryCard(
                  title: l10n.adminPrimaryCardTitle,
                  helper: l10n.adminPrimaryCardHelper,
                ),
                SizedBox(height: dimens.md),
                const RoleAnalyticsPanel(
                  roleView: 'clinic',
                  silentOnError: true,
                ),
                SizedBox(height: dimens.md),
                const BreakGlassAuditPanel(silentOnError: true),
                SizedBox(height: dimens.sm),
                const SettlementBatchesSummaryCard(silentOnError: true),
                SizedBox(height: dimens.md),
                Text(
                  l10n.shellQuickActions,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                SizedBox(height: dimens.sm),
                ShellQuickActionGrid(
                  cards: [
                    // REAL action — opens the Plan 06 RLS-scoped users list.
                    ShellQuickActionCard(
                      icon: Symbols.group,
                      label: l10n.adminActionUsers,
                      onTap: () => context.go(RouteNames.adminUsers),
                    ),
                    ShellQuickActionCard(
                      icon: Symbols.settings,
                      label: l10n.adminActionSettings,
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
