import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../admin/presentation/widgets/admin_governance_panels.dart';
import '../../analytics/analytics_providers.dart';
import '../../shell/widgets/shell_widgets.dart';
import '../../shell/widgets/staff_facility_scope.dart';

/// Network-wide current counts, with event details scoped to a facility membership.
class PlatformAuditScreen extends ConsumerWidget {
  const PlatformAuditScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final query = platformAnalyticsProvider(30);
    final analytics = ref.watch(query);
    return Column(
      children: [
        ShellGlassHeader(
          greeting: l10n.superAdminActionAudit,
          roleLabel: l10n.roleSuperAdmin,
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsetsDirectional.all(dimens.md),
            children: [
              analytics.when(
                loading: () => const LinearProgressIndicator(),
                error: (_, __) => ListTile(
                  title: Text(l10n.staffAuditSummaryUnavailable),
                  trailing: TextButton(
                    onPressed: () => ref.invalidate(query),
                    child: Text(l10n.worklistRetry),
                  ),
                ),
                data: (data) => ShellStatRow(
                  tiles: [
                    ShellStatTile(
                      label: l10n.staffNetworkAccessReviews,
                      value:
                          data.unreviewedBreakGlass?.toString() ??
                          l10n.staffMetricUnavailable,
                    ),
                    ShellStatTile(
                      label: l10n.staffNetworkOpenIncidents,
                      value:
                          data.openIncidents?.toString() ??
                          l10n.staffMetricUnavailable,
                    ),
                  ],
                ),
              ),
              SizedBox(height: dimens.md),
              const StaffFacilityScope(),
              SizedBox(height: dimens.sm),
              const BreakGlassAuditPanel(),
            ],
          ),
        ),
      ],
    );
  }
}
