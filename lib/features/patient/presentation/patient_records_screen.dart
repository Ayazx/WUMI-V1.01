import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../l10n/app_localizations.dart';
import '../../timeline/presentation/timeline_screen.dart';

/// The patient **Records** tab (patient shell tab 3, founder-approved 4-tab nav
/// 2026-06-22). As of Plan 03-03 this hosts the REAL medical timeline (PAT-01) —
/// a read-only, layout-switchable, filterable projection over the patient's
/// consent-scoped core record (`api_get_my_timeline`), replacing the Phase-1
/// honest empty placeholder.
///
/// As of Plan 03-06 (PAT-04, UI-SPEC §3) the Records tab ALSO hosts the Reports
/// section: this delegates the body to the timeline and injects a "Reports"
/// app-bar action that pushes [RouteNames.patientReports] (the report-file list
/// + OS-viewer open + PDF exports). The timeline itself is untouched.
class PatientRecordsScreen extends ConsumerWidget {
  const PatientRecordsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return TimelineScreen(
      extraActions: [
        IconButton(
          icon: const Icon(Symbols.lab_panel),
          tooltip: l10n.reportsTitle,
          onPressed: () => context.push(RouteNames.patientReports),
        ),
      ],
    );
  }
}
