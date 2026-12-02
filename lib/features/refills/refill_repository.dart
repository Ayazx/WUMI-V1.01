import 'package:supabase_flutter/supabase_flutter.dart';

import 'refill_models.dart';

/// Repository wrapping the 0221 Medication Adherence & Prescription Refills
/// RPCs:
/// - `api_request_prescription_refill`
/// - `api_list_prescription_refills`
/// - `api_review_prescription_refill`
/// - `api_cancel_prescription_refill`
/// - `api_log_medication_adherence`
/// - `api_get_medication_adherence_summary`
class RefillRepository {
  const RefillRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Submits a patient/proxy prescription refill request via
  /// `api_request_prescription_refill`.
  Future<PrescriptionRefill> requestRefill({
    required String medicationRequestId,
    String? patientNote,
  }) async {
    final trimmedNote = patientNote?.trim();
    final raw = await _supabase.rpc(
      'api_request_prescription_refill',
      params: <String, dynamic>{
        'p_medication_request_id': medicationRequestId.trim(),
        'p_patient_note':
            (trimmedNote != null && trimmedNote.isNotEmpty)
                ? trimmedNote
                : null,
      },
    );
    return PrescriptionRefill.fromJson(_normalizeMap(raw));
  }

  /// Lists prescription refill requests via `api_list_prescription_refills`.
  Future<List<PrescriptionRefill>> listRefills({
    String? patientId,
    String? facilityId,
    RefillStatus? status,
  }) async {
    final trimmedPatient = patientId?.trim();
    final trimmedFacility = facilityId?.trim();

    final raw = await _supabase.rpc(
      'api_list_prescription_refills',
      params: <String, dynamic>{
        'p_patient_id':
            (trimmedPatient != null && trimmedPatient.isNotEmpty)
                ? trimmedPatient
                : null,
        'p_facility_id':
            (trimmedFacility != null && trimmedFacility.isNotEmpty)
                ? trimmedFacility
                : null,
        'p_status': status?.wireValue,
      },
    );
    return _parseRefillList(raw);
  }

  /// Approves or declines a refill request as a clinician/pharmacist via
  /// `api_review_prescription_refill`.
  Future<PrescriptionRefill> reviewRefill({
    required String refillRequestId,
    required String facilityId,
    required String decision,
    String? decisionNote,
  }) async {
    final trimmedNote = decisionNote?.trim();
    final raw = await _supabase.rpc(
      'api_review_prescription_refill',
      params: <String, dynamic>{
        'p_refill_request_id': refillRequestId.trim(),
        'p_facility_id': facilityId.trim(),
        'p_decision': decision.trim().toLowerCase(),
        'p_decision_note':
            (trimmedNote != null && trimmedNote.isNotEmpty)
                ? trimmedNote
                : null,
      },
    );
    return PrescriptionRefill.fromJson(_normalizeMap(raw));
  }

  /// Cancels an open `'requested'` refill request via
  /// `api_cancel_prescription_refill`.
  Future<PrescriptionRefill> cancelRefill(String refillRequestId) async {
    final raw = await _supabase.rpc(
      'api_cancel_prescription_refill',
      params: <String, dynamic>{
        'p_refill_request_id': refillRequestId.trim(),
      },
    );
    return PrescriptionRefill.fromJson(_normalizeMap(raw));
  }

  /// Logs a medication adherence check-in (`taken` | `delayed` | `skipped`)
  /// via `api_log_medication_adherence`.
  Future<AdherenceLogEntry> logAdherence({
    required String medicationRequestId,
    required AdherenceStatus status,
    DateTime? takenAt,
    String? note,
  }) async {
    final trimmedNote = note?.trim();
    final raw = await _supabase.rpc(
      'api_log_medication_adherence',
      params: <String, dynamic>{
        'p_medication_request_id': medicationRequestId.trim(),
        'p_status': status.wireValue,
        'p_taken_at': (takenAt ?? DateTime.now()).toUtc().toIso8601String(),
        'p_note':
            (trimmedNote != null && trimmedNote.isNotEmpty)
                ? trimmedNote
                : null,
      },
    );
    return AdherenceLogEntry.fromJson(_normalizeMap(raw));
  }

  /// Fetches the adherence percentage, streak, per-medication breakdown, and
  /// recent logs via `api_get_medication_adherence_summary`.
  Future<MedicationAdherenceSummary> getAdherenceSummary({
    String? patientId,
    int days = 30,
  }) async {
    final trimmedPatient = patientId?.trim();
    final clampedDays = days.clamp(7, 90);
    final raw = await _supabase.rpc(
      'api_get_medication_adherence_summary',
      params: <String, dynamic>{
        'p_patient_id':
            (trimmedPatient != null && trimmedPatient.isNotEmpty)
                ? trimmedPatient
                : null,
        'p_days': clampedDays,
      },
    );
    return MedicationAdherenceSummary.fromJson(_normalizeMap(raw));
  }

  static List<PrescriptionRefill> _parseRefillList(Object? raw) {
    if (raw is! List) return const <PrescriptionRefill>[];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map((row) => PrescriptionRefill.fromJson(_normalizeMap(row)))
        .where((r) => r.id.isNotEmpty)
        .toList(growable: false);
  }

  static Map<String, dynamic> _normalizeMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    return const <String, dynamic>{};
  }
}
