import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/app_localizations.dart';
import 'widgets/shell_widgets.dart';

/// Lab navigation shell (UI-SPEC 6.1, P1) — 3 tabs: **Home · Results ·
/// Profile**. Shared by `lab_technician` and `lab_admin` (the role's extra
/// authority is a permission difference, not a separate shell).
class LabShell extends StatelessWidget {
  const LabShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return RoleNavScaffold(
      shell: shell,
      destinations: [
        ShellDestination(icon: Symbols.home, label: l10n.navHome),
        ShellDestination(icon: Symbols.science, label: l10n.navResults),
        ShellDestination(icon: Symbols.person, label: l10n.navProfile),
      ],
    );
  }
}
