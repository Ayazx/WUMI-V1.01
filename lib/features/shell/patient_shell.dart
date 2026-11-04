import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/app_localizations.dart';
import 'widgets/shell_widgets.dart';

/// Patient navigation shell (UI-SPEC 6.1, P1) — **5 tabs** as of Plan 07-11
/// (D7-29): **Home · Appointments · Health · Records · Profile**. It was 4
/// (founder-approved 2026-06-22, superseding the plan's 3-tab
/// Home/HealthCard/Profile draft) until Appointments was inserted at index 1.
///
/// Why index 1: Profile is conventionally last and must not move, and
/// appointments are the second-highest-frequency patient destination after Home.
/// Five is the Material 3 `NavigationBar` maximum, so this shell is now full —
/// a sixth destination would need an overflow, not another slot.
///
/// The index shift for Health / Records / Profile is invisible to navigation:
/// every caller in the app moves by PATH (`context.go(RouteNames.…)`) and
/// [RoleNavScaffold] derives the selected index from `shell.currentIndex`, so no
/// hard-coded branch number exists to break (verified by grepping `goBranch`).
///
/// Wraps GoRouter's [StatefulNavigationShell] in a Material 3 NavigationBar
/// ([RoleNavScaffold]); each branch's state is preserved via `indexedStack`.
class PatientShell extends StatelessWidget {
  const PatientShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return RoleNavScaffold(
      shell: shell,
      destinations: [
        ShellDestination(icon: Symbols.home, label: l10n.navHome),
        // Plan 07-11 (D7-29, UI-SPEC surface 1): the Appointments tab. Inserted
        // HERE, at index 1 — see the class doc for why this position and not
        // index 3.
        ShellDestination(
          icon: Symbols.event_available,
          label: l10n.navAppointments,
        ),
        // Plan 03-09: the Health tab now renders the trends hub (UI-SPEC §4), so
        // the icon moves from qr_code_2 (QR = the health card) to monitoring
        // (trends). The QR card is relocated to the Home "Health card" quick
        // action + its standalone route (never orphaned). The "Health" label
        // still fits (vitals trends are the patient's health at a glance).
        ShellDestination(icon: Symbols.monitoring, label: l10n.navHealth),
        ShellDestination(icon: Symbols.folder_shared, label: l10n.navRecords),
        ShellDestination(icon: Symbols.person, label: l10n.navProfile),
      ],
    );
  }
}
