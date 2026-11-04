import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/app_localizations.dart';
import 'widgets/shell_widgets.dart';

/// Nurse navigation shell (UI-SPEC 6.1, P1) — **4** tabs: **Home · Schedule ·
/// Tasks · Profile**. Seniority (head nurse) is a permission override on the
/// `nurse` role (D-42), not a separate shell.
///
/// Plan 07-13 (D7-30) inserted **Schedule at index 1**, mirroring the doctor
/// shell exactly — the two roles share the worklist body, and D7-07 gives a
/// nurse `appointment.write` at their facility, so the same tab is the same
/// capability for both.
class NurseShell extends StatelessWidget {
  const NurseShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return RoleNavScaffold(
      shell: shell,
      destinations: [
        ShellDestination(icon: Symbols.home, label: l10n.navHome),
        ShellDestination(icon: Symbols.today, label: l10n.navSchedule),
        ShellDestination(icon: Symbols.fact_check, label: l10n.navTasks),
        ShellDestination(icon: Symbols.person, label: l10n.navProfile),
      ],
    );
  }
}
