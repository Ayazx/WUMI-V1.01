import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/net/offline_detection.dart';
import '../domain/clinician_summary.dart';

/// A non-localized fallback used ONLY if a failure escapes the initial page load
/// (whose message is rendered by the screen's error state); every user-initiated
/// retry passes the localized string.
const String _fallbackMessage = 'Could not load this patient record.';

/// A typed failure for the ENC-03 point-of-care read. Carries a user-safe,
/// already-localized message; mirrors [ClinicianLookupException]'s shape.
class ClinicianRecordException implements Exception {
  const ClinicianRecordException(this.message);

  /// User-facing, localized message.
  final String message;

  @override
  String toString() => 'ClinicianRecordException: $message';
}

/// Thin wrapper over the ENC-03 read RPCs — the ONLY consent-scoped + AUDITED
/// cross-actor read path for a clinician viewing another patient (NO business
/// logic, NO Riverpod). Every read goes through the SECURITY DEFINER RPCs, NEVER a
/// direct `.select()` (a direct cross-actor select is self-or-bypass → 0 rows +
/// skips the audit, T-04-08). Mirrors [ClinicianLookupRepository]'s shape.
class ClinicianRecordRepository {
  ClinicianRecordRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Loads the point-of-care summary + timeline via `api_get_clinician_summary`
  /// (…0059). [correlationId] is the id the treatment bootstrap returned for THIS
  /// open — threading it makes the summary read REUSE the open's single audited
  /// READ instead of logging a duplicate (Review MEDIUM / D4-10). [errorMessage] is
  /// optional — the initial load surfaces through the notifier's [AsyncValue] and
  /// is rendered by the screen's error state; a retry passes the localized string.
  Future<ClinicianSummary> loadSummary(
    String patientId, {
    String? correlationId,
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_get_clinician_summary', params: {
        'p_patient_id': patientId,
        'p_correlation_id': correlationId,
      }) as Map<String, dynamic>;
      return ClinicianSummary.fromJson(result);
    } on PostgrestException {
      throw ClinicianRecordException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ClinicianRecordException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }

  /// Resolves the patient's identity (name / DoB / CNIC) via the audited
  /// `api_get_patient_record` (…0027) — used ONLY on a deep-link open (e.g. the
  /// debug jump-menu) where the bootstrap's identity projection was not passed via
  /// `extra`. In the real lookup→open flow the identity arrives with the bootstrap
  /// (so the open logs exactly one correlated READ — this second call is not made).
  Future<Map<String, dynamic>> getIdentity(
    String patientId, {
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_get_patient_record', params: {
        'p_patient_id': patientId,
      }) as Map<String, dynamic>;
      return result;
    } on PostgrestException {
      throw ClinicianRecordException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ClinicianRecordException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }
}
