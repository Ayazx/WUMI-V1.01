import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/supabase_provider.dart';
import 'immunization_models.dart';
import 'immunization_repository.dart';

/// Repository provider backed by the shared [supabaseClientProvider].
final immunizationRepositoryProvider = Provider<ImmunizationRepository>((ref) {
  final supabase = ref.watch(supabaseClientProvider);
  return ImmunizationRepository(supabase);
});

/// Signed-in patient's own Immunization Passport
/// (`api_list_patient_immunizations(NULL)`).
final myImmunizationsProvider =
    FutureProvider.autoDispose<List<PatientImmunization>>((ref) async {
  final repo = ref.watch(immunizationRepositoryProvider);
  return repo.listPatientImmunizations();
});

/// Clinician-viewed immunization history for a specific patient
/// (`api_list_patient_immunizations(p_patient_id)`).
final patientImmunizationsProvider = FutureProvider.autoDispose
    .family<List<PatientImmunization>, String>((ref, patientId) async {
  final repo = ref.watch(immunizationRepositoryProvider);
  return repo.listPatientImmunizations(patientId: patientId);
});
