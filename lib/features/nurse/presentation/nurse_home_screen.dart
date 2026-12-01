import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/routing/route_names.dart';
import '../../../l10n/app_localizations.dart';
import '../../clinician/worklist/presentation/clinician_worklist_screen.dart';

/// Nurse home = the real D4-02 clinician worklist (composition ①). REPLACES the
/// Phase-1 "glass header + 0 tiles + Soon placeholders" body with today's patients
/// / my open orders / draft encounters + a Find-patient CTA, wired to REAL counts
/// through the AUDITED read (`api_get_clinician_worklist`).
///
/// The body is the SHARED [ClinicianWorklistScreen] — IDENTICAL to the doctor home
/// (both roles document + order; nurse holds service_request.write). There is NO
/// hardcoded role fork: the prescribe-only difference lives on the record/prescribe
/// surfaces via a live permission check (DB-authoritative). Only the header role
/// chip differs.
class NurseHomeScreen extends ConsumerWidget {
  const NurseHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return ClinicianWorklistScreen(
      roleLabel: l10n.roleNurse,
      schedulePath: RouteNames.nurseSchedule,
      roleView: 'clinic',
    );
  }
}
