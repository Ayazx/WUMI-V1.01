import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/app_localizations.dart';
import '../admin/providers/admin_authz_provider.dart';
import 'widgets/shell_widgets.dart';

/// Admin navigation shell (clinic/hospital admin) — UI-SPEC 6.1, P1, AUTHZ-06.
///
/// Branches (FIXED in the router, indexed-stack order): **0 Home · 1 Authz ·
/// 2 Settings**. The **Authz** destination is shown ONLY when the LIVE
/// `api_has_permission('staff.manage')` check passes ([adminHasStaffManageProvider]
/// — a live DB read, NOT a JWT claim. The JWT carries no fine-grained permission
/// set, so gating hits the database every render (D-37 / threat T-01-34). Because
/// the router's branch count is fixed but
/// the visible destinations vary, this shell maps the NavigationBar's visible
/// index ↔ the shell branch index.
///
/// The gate is COSMETIC (hides a tab); the real boundary is the DB (RLS +
/// `can_admin_user`) — a hidden tab is the UI mirror of the 0-row denial. Even if
/// the tab were reached by URL, the admin screens re-enforce authorization.
class AdminShell extends ConsumerWidget {
  const AdminShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  // Stable branch indices (must match the router's StatefulShellBranch order).
  static const int _branchHome = 0;
  static const int _branchAuthz = 1;
  static const int _branchSettings = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    // Live permission read; default false while loading / on error (fail-safe).
    final hasStaffManage =
        ref.watch(adminHasStaffManageProvider).value ?? false;

    // Visible destinations → their branch index. Authz only when permitted.
    final visible = <(ShellDestination, int)>[
      (ShellDestination(icon: Symbols.home, label: l10n.navHome), _branchHome),
      if (hasStaffManage)
        (
          ShellDestination(
              icon: Symbols.admin_panel_settings, label: l10n.navAuthz),
          _branchAuthz,
        ),
      (
        ShellDestination(icon: Symbols.settings, label: l10n.navSettings),
        _branchSettings,
      ),
    ];

    // Map the shell's current BRANCH index → the VISIBLE nav index. If the
    // current branch isn't visible (e.g. Authz lost mid-session), fall back to
    // Home so the bar always has a valid selection.
    final currentBranch = shell.currentIndex;
    var selectedVisible =
        visible.indexWhere((entry) => entry.$2 == currentBranch);
    if (selectedVisible < 0) selectedVisible = 0;

    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedVisible,
        onDestinationSelected: (visibleIndex) {
          final branch = visible[visibleIndex].$2;
          shell.goBranch(branch, initialLocation: branch == shell.currentIndex);
        },
        destinations: [
          for (final entry in visible)
            NavigationDestination(
              icon: Icon(entry.$1.icon),
              label: entry.$1.label,
            ),
        ],
      ),
    );
  }
}
