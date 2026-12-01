import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/supabase_provider.dart';
import 'care_plan_models.dart';
import 'care_plan_repository.dart';

/// Query key for [patientCarePlansProvider].
typedef PatientCarePlansQuery = ({
  String patientId,
  String? facilityId,
});

/// Repository provider backed by the shared [supabaseClientProvider].
final carePlanRepositoryProvider = Provider<CarePlanRepository>((ref) {
  final supabase = ref.watch(supabaseClientProvider);
  return CarePlanRepository(supabase);
});

/// Signed-in patient's chronic care plans across all facilities
/// (`api_list_my_care_plans`).
final myCarePlansProvider =
    FutureProvider.autoDispose<List<ClinicalCarePlan>>((ref) async {
  final repo = ref.watch(carePlanRepositoryProvider);
  return repo.listMyCarePlans();
});

/// Clinician/patient care plan list scoped by patient (and optional facility)
/// (`api_list_patient_care_plans`).
final patientCarePlansProvider = FutureProvider.autoDispose
    .family<List<ClinicalCarePlan>, PatientCarePlansQuery>((ref, query) async {
  final repo = ref.watch(carePlanRepositoryProvider);
  return repo.listPatientCarePlans(
    patientId: query.patientId,
    facilityId: query.facilityId,
  );
});
