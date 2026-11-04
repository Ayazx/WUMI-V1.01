import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/role_chip.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/admin_user.dart';
import '../providers/admin_authz_provider.dart';
import 'widgets/role_label.dart';

/// Admin Users-list (UI-SPEC 7.1 — Treatment A · Calm Clinical, dense rows).
///
/// RLS-scoped: the provider only ever receives users the caller may administer
/// (the DB enforces scope — D-47). Each row: name · email · a wrapping run of
/// role + status badges · chevron → detail. Filter by role + status; search by
/// name/email. An empty
/// result for a caller with no admin reach renders the neutral permission-denied
/// state (the cosmetic reflection of the RLS 0-row denial, D-33).
class AdminUsersListScreen extends ConsumerStatefulWidget {
  const AdminUsersListScreen({
    super.key,
    this.detailBasePath = RouteNames.adminUsers,
  });

  /// Base path for the user-detail route, so this same list works in BOTH the
  /// admin shell (`/admin/users`) and the super-admin shell (`/super-admin/users`)
  /// without a cross-role redirect bounce.
  final String detailBasePath;

  @override
  ConsumerState<AdminUsersListScreen> createState() =>
      _AdminUsersListScreenState();
}

class _AdminUsersListScreenState extends ConsumerState<AdminUsersListScreen> {
  final _searchCtrl = TextEditingController();
  String _search = '';
  String? _roleFilter; // null = All
  String? _statusFilter; // null = All

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<AdminUser> _applyFilters(List<AdminUser> users) {
    final q = _search.trim().toLowerCase();
    return users
        .where((u) {
          if (_roleFilter != null && u.role != _roleFilter) return false;
          if (_statusFilter != null && u.status != _statusFilter) return false;
          if (q.isEmpty) return true;
          final name = (u.displayName ?? '').toLowerCase();
          return name.contains(q) || u.email.toLowerCase().contains(q);
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final usersAsync = ref.watch(adminAuthzProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.adminUsersTitle)),
      body: usersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) =>
            _ErrorState(onRetry: () => ref.invalidate(adminAuthzProvider)),
        data: (allUsers) {
          // No reachable users at all → the caller has no admin reach (D-33);
          // render the neutral permission-denied state, not an empty list.
          if (allUsers.isEmpty) {
            return _CenteredMessage(
              icon: Icons.lock_outline,
              message: l10n.adminNoAccess,
            );
          }
          final users = _applyFilters(allUsers);
          return Column(
            children: [
              _FilterBar(
                searchCtrl: _searchCtrl,
                roleFilter: _roleFilter,
                statusFilter: _statusFilter,
                onSearch: (v) => setState(() => _search = v),
                onRole: (v) => setState(() => _roleFilter = v),
                onStatus: (v) => setState(() => _statusFilter = v),
              ),
              Expanded(
                child: users.isEmpty
                    ? _CenteredMessage(
                        icon: Icons.search_off,
                        message: l10n.adminUsersEmpty,
                      )
                    : Semantics(
                        label: l10n.adminUsersTitle,
                        container: true,
                        child: ListView.separated(
                          padding: EdgeInsetsDirectional.symmetric(
                            vertical: dimens.sm,
                          ),
                          itemCount: users.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) => _UserTile(
                            user: users[i],
                            detailBasePath: widget.detailBasePath,
                          ),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.searchCtrl,
    required this.roleFilter,
    required this.statusFilter,
    required this.onSearch,
    required this.onRole,
    required this.onStatus,
  });

  final TextEditingController searchCtrl;
  final String? roleFilter;
  final String? statusFilter;
  final ValueChanged<String> onSearch;
  final ValueChanged<String?> onRole;
  final ValueChanged<String?> onStatus;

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
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    return Padding(
      padding: EdgeInsetsDirectional.all(dimens.md),
      child: Column(
        children: [
          TextField(
            controller: searchCtrl,
            onChanged: onSearch,
            decoration: InputDecoration(
              labelText: l10n.adminUsersSearchHint,
              prefixIcon: const Icon(Icons.search),
            ),
          ),
          SizedBox(height: dimens.sm),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String?>(
                  initialValue: roleFilter,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: l10n.adminFilterRole),
                  items: [
                    DropdownMenuItem(
                      value: null,
                      child: Text(l10n.adminFilterAll),
                    ),
                    for (final r in _roles)
                      DropdownMenuItem(
                        value: r,
                        child: Text(roleLabel(l10n, r)),
                      ),
                  ],
                  onChanged: onRole,
                ),
              ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: DropdownButtonFormField<String?>(
                  initialValue: statusFilter,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: l10n.adminFilterStatus,
                  ),
                  items: [
                    DropdownMenuItem(
                      value: null,
                      child: Text(l10n.adminFilterAll),
                    ),
                    DropdownMenuItem(
                      value: 'active',
                      child: Text(l10n.adminStatusActive),
                    ),
                    DropdownMenuItem(
                      value: 'pending',
                      child: Text(l10n.adminStatusPending),
                    ),
                  ],
                  onChanged: onStatus,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _UserTile extends StatelessWidget {
  const _UserTile({required this.user, required this.detailBasePath});

  final AdminUser user;
  final String detailBasePath;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final title = user.displayName?.isNotEmpty == true
        ? user.displayName!
        : user.email;
    final isActive = user.status == 'active';
    return ListTile(
      title: Text(title),
      // The role + status badges live in the SUBTITLE, never in `trailing`.
      // ListTile measures `trailing` at its INTRINSIC width first and hands the
      // text column only what is left (`_computeSizes`: adjustedTrailingWidth =
      // trailing.width + gap, then textConstraints = tileWidth − titleStart −
      // that). With both chips in `trailing` the identity column collapsed to
      // ~88dp on a 360dp device and sheared `dev.labtechnician@wumihealth.test`
      // mid-word — on the one screen whose entire job is identifying a user. A
      // lone chevron costs 40dp, so ~200dp goes back to the name/email, and the
      // badges WRAP onto a second run instead of squeezing the identity.
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(user.email),
          SizedBox(height: dimens.xs),
          Wrap(
            spacing: dimens.xs,
            runSpacing: dimens.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              RoleChip(label: roleLabel(l10n, user.role)),
              // Status = color + icon + text (never color-only; WCAG 1.4.1),
              // through the ONE shared pill so the mode-adaptive dark treatment
              // is applied in a single place (DF-71). `consentGranted` mirrors
              // `labNormal` (DESIGN-SYSTEM §2.6), so its matching light tint is
              // `labNormalBg` — there is no `consentGrantedBg` token. Pending
              // now uses the D3-33 NEUTRAL pair: `accent` is the BRAND slot, not
              // a status colour, and it carried no light-tint partner at all.
              StatusPill(
                label: isActive
                    ? l10n.adminStatusActive
                    : l10n.adminStatusPending,
                fg: isActive ? colors.consentGranted : colors.pending,
                lightTint: isActive ? colors.labNormalBg : colors.pendingBg,
                icon: isActive ? Icons.check_circle_outline : Icons.schedule,
              ),
            ],
          ),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
      // Three-line tile: title + email + badge run. `titleAlignment.center`
      // keeps the chevron vertically centred (the three-line default would pin
      // it to the top of a now-taller row).
      isThreeLine: true,
      titleAlignment: ListTileTitleAlignment.center,
      onTap: () => context.go('$detailBasePath/${user.id}'),
      // Ensure a ≥48 dp row.
      visualDensity: VisualDensity.standard,
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Center(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: colors.textSecondary),
            SizedBox(height: dimens.md),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Center(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 40, color: colors.labCritical),
            SizedBox(height: dimens.md),
            Text(
              l10n.adminGenericError,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            SizedBox(height: dimens.md),
            OutlinedButton(onPressed: onRetry, child: Text(l10n.adminRetry)),
          ],
        ),
      ),
    );
  }
}
