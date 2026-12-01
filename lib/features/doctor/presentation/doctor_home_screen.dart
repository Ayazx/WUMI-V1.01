import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/routing/route_names.dart';
import '../../../l10n/app_localizations.dart';
import '../../clinician/worklist/presentation/clinician_worklist_screen.dart';

/// Doctor home = the real D4-02 clinician worklist (composition ①). REPLACES the
/// Phase-1 "glass header + 0 tiles + Soon placeholders" body with today's patients
/// / my open orders / draft encounters + a Find-patient CTA, wired to REAL counts
/// through the AUDITED read (`api_get_clinician_worklist`).
///
/// The body is the SHARED [ClinicianWorklistScreen] (identical for doctor + nurse —
/// no hardcoded role fork); only the header role chip differs. The prescribe-
/// capability difference is enforced live on the record/prescribe surfaces.
class DoctorHomeScreen extends ConsumerWidget {
  const DoctorHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return ClinicianWorklistScreen(
      roleLabel: l10n.roleDoctor,
      schedulePath: RouteNames.doctorSchedule,
      roleView: 'doctor',
    );
  }
}
