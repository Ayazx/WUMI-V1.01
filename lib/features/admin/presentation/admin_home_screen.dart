import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../analytics/widgets/role_analytics_panel.dart';
import '../../shell/widgets/staff_task_tile.dart';
import '../../shell/widgets/staff_facility_scope.dart';
import '../../shell/widgets/shell_widgets.dart';
import '../providers/admin_authz_provider.dart';
import 'widgets/admin_governance_panels.dart';

/// Active facility tasks, governance and activity.
class AdminHomeScreen extends ConsumerWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final canManageStaff = ref.watch(adminHasStaffManageProvider).value ?? false;

    return Column(
      children: [
        ShellGlassHeader(
          greeting: l10n.adminPrimaryCardTitle,
          roleLabel: l10n.roleAdmin,
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsetsDirectional.all(dimens.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const StaffFacilityScope(),
                SizedBox(height: dimens.md),
                if (canManageStaff) ...[
                  StaffTaskTile(
                    icon: Symbols.group,
                    label: l10n.adminActionUsers,
                    onTap: () => context.go(RouteNames.adminUsers),
                  ),
                  SizedBox(height: dimens.sm),
                  StaffTaskTile(
                    icon: Symbols.admin_panel_settings,
                    label: l10n.adminPermCatalogTitle,
                    onTap: () => context.go(RouteNames.adminPermCatalog),
                  ),
                  SizedBox(height: dimens.sm),
                ],
                StaffTaskTile(
                  icon: Symbols.security,
                  label: l10n.adminActionSettings,
                  onTap: () => context.go(RouteNames.adminSettings),
                ),
                SizedBox(height: dimens.md),
                const BreakGlassAuditPanel(),
                SizedBox(height: dimens.sm),
                const SettlementBatchesSummaryCard(),
                SizedBox(height: dimens.md),
                const RoleAnalyticsPanel(roleView: 'clinic'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
