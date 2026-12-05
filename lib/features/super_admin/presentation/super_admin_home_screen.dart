import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/route_names.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../analytics/widgets/role_analytics_panel.dart';
import '../../shell/widgets/staff_task_tile.dart';
import '../../shell/widgets/shell_widgets.dart';

/// Platform-wide account administration and measured network activity.
class SuperAdminHomeScreen extends ConsumerWidget {
  const SuperAdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    return Column(
      children: [
        ShellGlassHeader(
          greeting: l10n.superAdminPrimaryCardTitle,
          roleLabel: l10n.roleSuperAdmin,
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsetsDirectional.all(dimens.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StaffTaskTile(
                  icon: Symbols.group,
                  label: l10n.superAdminActionUsers,
                  onTap: () => context.go(RouteNames.superAdminUsers),
                ),
                SizedBox(height: dimens.sm),
                StaffTaskTile(
                  icon: Symbols.security,
                  label: l10n.navSettings,
                  onTap: () => context.go(RouteNames.superAdminSettings),
                ),
                SizedBox(height: dimens.md),
                StaffTaskTile(
                  icon: Symbols.history,
                  label: l10n.superAdminActionAudit,
                  onTap: () => context.go(RouteNames.superAdminAudit),
                ),
                SizedBox(height: dimens.md),
                const PlatformAnalyticsPanel(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
