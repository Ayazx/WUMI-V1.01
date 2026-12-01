import 'package:supabase_flutter/supabase_flutter.dart';

import 'referral_models.dart';

/// Repository wrapping the 0216 clinical referrals RPCs:
/// - `api_create_clinical_referral`
/// - `api_list_facility_referrals`
/// - `api_list_my_referrals`
/// - `api_update_referral_status`
class ReferralRepository {
  const ReferralRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Creates a new clinical referral via `api_create_clinical_referral`
  /// and returns the created referral UUID.
  Future<String> createReferral({
    required String patientId,
    required String fromFacilityId,
    required String targetSpecialty,
    required String reasonText,
    ReferralPriority priority = ReferralPriority.routine,
    String? toFacilityId,
    String? encounterId,
    String? clinicalNotes,
  }) async {
    final trimmedToFacility = toFacilityId?.trim();
    final trimmedEncounter = encounterId?.trim();
    final trimmedNotes = clinicalNotes?.trim();

    final raw = await _supabase.rpc(
      'api_create_clinical_referral',
      params: <String, dynamic>{
        'p_patient_id': patientId.trim(),
        'p_from_facility_id': fromFacilityId.trim(),
        'p_target_specialty': targetSpecialty.trim(),
        'p_reason_text': reasonText.trim(),
        'p_priority': priority.wireValue,
        'p_to_facility_id':
            (trimmedToFacility != null && trimmedToFacility.isNotEmpty)
                ? trimmedToFacility
                : null,
        'p_encounter_id':
            (trimmedEncounter != null && trimmedEncounter.isNotEmpty)
                ? trimmedEncounter
                : null,
        'p_clinical_notes':
            (trimmedNotes != null && trimmedNotes.isNotEmpty)
                ? trimmedNotes
                : null,
      },
    );
    return raw?.toString() ?? '';
  }

  /// Lists facility referrals via `api_list_facility_referrals`.
  ///
  /// [direction] must be one of `'all'`, `'outgoing'`, or `'incoming'`.
  /// [status] may be `null` or one of the 5 lifecycle wire values.
  Future<List<ClinicalReferral>> listFacilityReferrals({
    required String facilityId,
    String direction = 'all',
    String? status,
  }) async {
    final raw = await _supabase.rpc(
      'api_list_facility_referrals',
      params: <String, dynamic>{
        'p_facility_id': facilityId,
        'p_direction': direction,
        'p_status': status,
      },
    );
    return _parseReferralList(raw);
  }

  /// Lists the signed-in patient's own referrals via `api_list_my_referrals`.
  Future<List<ClinicalReferral>> listMyReferrals() async {
    final raw = await _supabase.rpc('api_list_my_referrals');
    return _parseReferralList(raw);
  }

  /// Transitions a referral's status via `api_update_referral_status` and
  /// returns the updated [ClinicalReferral].
  Future<ClinicalReferral> updateReferralStatus({
    required String referralId,
    required String facilityId,
    required ReferralStatus status,
    String? responseNote,
  }) async {
    final trimmedNote = responseNote?.trim();
    final raw = await _supabase.rpc(
      'api_update_referral_status',
      params: <String, dynamic>{
        'p_referral_id': referralId,
        'p_facility_id': facilityId,
        'p_status': status.wireValue,
        'p_response_note':
            (trimmedNote != null && trimmedNote.isNotEmpty)
                ? trimmedNote
                : null,
      },
    );
    return ClinicalReferral.fromJson(_normalizeJsonMap(raw));
  }

  static List<ClinicalReferral> _parseReferralList(Object? raw) {
    if (raw is! List) return const <ClinicalReferral>[];
    return raw
        .whereType<Map>()
        .map((row) => ClinicalReferral.fromJson(_normalizeJsonMap(row)))
        .where((r) => r.id.isNotEmpty)
        .toList(growable: false);
  }

  static Map<String, dynamic> _normalizeJsonMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    return const <String, dynamic>{};
  }
}
