import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/supabase_provider.dart';
import 'refill_models.dart';
import 'refill_repository.dart';

/// Query key for [prescriptionRefillsProvider].
typedef PrescriptionRefillsQuery = ({
  String? patientId,
  String? facilityId,
  RefillStatus? status,
});

/// Query key for [medicationAdherenceSummaryProvider].
typedef AdherenceSummaryQuery = ({
  String? patientId,
  int days,
});

/// Repository provider backed by the shared [supabaseClientProvider].
final refillRepositoryProvider = Provider<RefillRepository>((ref) {
  final supabase = ref.watch(supabaseClientProvider);
  return RefillRepository(supabase);
});

/// Prescription refill requests (`api_list_prescription_refills`).
final prescriptionRefillsProvider = FutureProvider.autoDispose
    .family<List<PrescriptionRefill>, PrescriptionRefillsQuery>(
        (ref, query) async {
  final repo = ref.watch(refillRepositoryProvider);
  return repo.listRefills(
    patientId: query.patientId,
    facilityId: query.facilityId,
    status: query.status,
  );
});

/// Signed-in patient's own prescription refills.
final myPrescriptionRefillsProvider =
    FutureProvider.autoDispose<List<PrescriptionRefill>>((ref) async {
  final repo = ref.watch(refillRepositoryProvider);
  return repo.listRefills();
});

/// Medication adherence summary (`api_get_medication_adherence_summary`).
final medicationAdherenceSummaryProvider = FutureProvider.autoDispose
    .family<MedicationAdherenceSummary, AdherenceSummaryQuery>(
        (ref, query) async {
  final repo = ref.watch(refillRepositoryProvider);
  return repo.getAdherenceSummary(
    patientId: query.patientId,
    days: query.days,
  );
});
