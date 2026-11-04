import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/app_localizations.dart';
import 'widgets/shell_widgets.dart';

/// Doctor navigation shell (UI-SPEC 6.1, P1) — **4** tabs: **Home · Schedule ·
/// Patients · Profile**. Staff density (compact) per the spec.
///
/// Plan 07-13 (D7-30) inserted **Schedule at index 1**: the day's plan sits
/// beside the day's work, and Profile stays conventionally last. Patients and
/// Profile shift by one, which is invisible because every navigation in the app
/// is by PATH — no `goBranch(n)` literal exists outside [RoleNavScaffold]'s own
/// `onDestinationSelected`. Four is inside the Material 3 `NavigationBar`
/// maximum of five.
class DoctorShell extends StatelessWidget {
  const DoctorShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return RoleNavScaffold(
      shell: shell,
      destinations: [
        ShellDestination(icon: Symbols.home, label: l10n.navHome),
        ShellDestination(icon: Symbols.today, label: l10n.navSchedule),
        ShellDestination(icon: Symbols.group, label: l10n.navPatients),
        ShellDestination(icon: Symbols.person, label: l10n.navProfile),
      ],
    );
  }
}
