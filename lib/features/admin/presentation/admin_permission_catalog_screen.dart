import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../providers/admin_authz_provider.dart';
import 'widgets/role_label.dart';

/// Read-only Role / Permission catalog (UI-SPEC 7.3 — Treatment A · Calm Clinical).
///
/// A grouped, scannable reference: each of the 9 roles and the seeded
/// `resource.action` permissions it holds by default (from authz.permissions /
/// role_permissions, via api_get_permission_catalog). No editing in Phase 1 —
/// custom-role / permission-set CRUD is Phase 8 (D-48). A role with no defaults
/// shows an explanatory line (deny-by-default).
class AdminPermissionCatalogScreen extends ConsumerWidget {
  const AdminPermissionCatalogScreen({super.key});

  // The 9-role model order (DESIGN-SYSTEM §10).
  static const List<String> _roles = [
    'patient',
    'doctor',
    'nurse',
    'lab_technician',
    'lab_admin',
    'pharmacist',
    'clinic_admin',
    'hospital_admin',
    'super_admin',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final catalogAsync = ref.watch(permissionCatalogProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.adminPermCatalogTitle)),
      body: catalogAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(child: Text(l10n.adminGenericError)),
        data: (catalog) {
          // Map permission → description for readable secondary text.
          final descriptions = {
            for (final p in catalog.permissions) p.permission: p.description,
          };
          return ListView(
            padding: EdgeInsetsDirectional.all(dimens.md),
            children: [
              Text(
                l10n.adminPermCatalogSubtitle,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              SizedBox(height: dimens.xs),
              Text(
                l10n.adminPermCatalogReadOnlyNote,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
              ),
              SizedBox(height: dimens.md),
              for (final role in _roles)
                _RoleGroup(
                  role: role,
                  permissions: catalog.rolePermissions[role] ?? const [],
                  descriptions: descriptions,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _RoleGroup extends StatelessWidget {
  const _RoleGroup({
    required this.role,
    required this.permissions,
    required this.descriptions,
  });

  final String role;
  final List<String> permissions;
  final Map<String, String?> descriptions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return Card(
      margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              roleLabel(l10n, role),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.sm),
            if (permissions.isEmpty)
              Text(
                l10n.adminPermCatalogNoneForRole,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
              )
            else
              for (final perm in permissions)
                Padding(
                  padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.check, size: 18, color: colors.consentGranted),
                      SizedBox(width: dimens.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              perm,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(fontFamily: 'monospace'),
                            ),
                            if (descriptions[perm]?.isNotEmpty == true)
                              Text(
                                descriptions[perm]!,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: colors.textSecondary),
                              ),
                          ],
                        ),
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
