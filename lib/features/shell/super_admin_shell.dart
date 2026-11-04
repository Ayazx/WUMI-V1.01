import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/app_localizations.dart';
import 'widgets/shell_widgets.dart';

/// Super-admin navigation shell (UI-SPEC 6.1, P1) — 4 tabs: **Home · Users ·
/// Audit · Settings**. Platform-wide scope; home body is an honest placeholder
/// this phase.
class SuperAdminShell extends StatelessWidget {
  const SuperAdminShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return RoleNavScaffold(
      shell: shell,
      destinations: [
        ShellDestination(icon: Symbols.home, label: l10n.navHome),
        ShellDestination(icon: Symbols.group, label: l10n.navUsers),
        ShellDestination(icon: Symbols.history, label: l10n.navAudit),
        ShellDestination(icon: Symbols.settings, label: l10n.navSettings),
      ],
    );
  }
}
