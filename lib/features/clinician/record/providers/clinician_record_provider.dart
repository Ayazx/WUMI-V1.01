import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/auth/supabase_provider.dart';
import '../data/clinician_record_repository.dart';
import '../domain/clinician_summary.dart';

part 'clinician_record_provider.g.dart';

/// The injectable [ClinicianRecordRepository] (ENC-03). keepAlive — mirrors
/// [clinicianLookupRepositoryProvider]'s convention.
@Riverpod(keepAlive: true)
ClinicianRecordRepository clinicianRecordRepository(Ref ref) =>
    ClinicianRecordRepository(ref.watch(supabaseClientProvider));

/// Loads the ENC-03 point-of-care summary + timeline for [patientId], THREADING
/// the open's [correlationId] so the summary read reuses the bootstrap's single
/// audited READ (D4-10). NO outbox — a cross-actor read is online-only (D4-32).
/// A failure surfaces as an [AsyncError] carrying [ClinicianRecordException] which
/// the screen renders as the specific error + Retry.
@riverpod
class ClinicianRecordNotifier extends _$ClinicianRecordNotifier {
  @override
  Future<ClinicianSummary> build(String patientId, String? correlationId) {
    return ref
        .watch(clinicianRecordRepositoryProvider)
        .loadSummary(patientId, correlationId: correlationId);
  }

  /// Retry after an error — re-runs [build] with the same args (the same
  /// correlation id → the RLS dedup skips a duplicate READ).
  void refresh() => ref.invalidateSelf();
}

/// Resolves the patient's identity (name / DoB / CNIC) for a DEEP-LINK open (the
/// debug jump-menu), where the bootstrap's identity projection was not passed via
/// GoRouter `extra`. In the real lookup→open flow the identity arrives with the
/// bootstrap so this provider is never read (keeping the open to one READ).
@riverpod
Future<Map<String, dynamic>> clinicianIdentity(Ref ref, String patientId) {
  return ref.watch(clinicianRecordRepositoryProvider).getIdentity(patientId);
}
