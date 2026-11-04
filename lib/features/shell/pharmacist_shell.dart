import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/app_localizations.dart';
import 'widgets/shell_widgets.dart';

/// Pharmacist navigation shell (UI-SPEC 6.1, P1) — 3 tabs: **Home ·
/// Prescriptions · Profile**. Staff density (compact); home body is an honest
/// placeholder this phase.
class PharmacistShell extends StatelessWidget {
  const PharmacistShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return RoleNavScaffold(
      shell: shell,
      destinations: [
        ShellDestination(icon: Symbols.home, label: l10n.navHome),
        ShellDestination(
            icon: Symbols.medication, label: l10n.navPrescriptions),
        ShellDestination(icon: Symbols.person, label: l10n.navProfile),
      ],
    );
  }
}
