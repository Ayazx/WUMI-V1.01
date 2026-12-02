import 'package:supabase_flutter/supabase_flutter.dart';

import 'immunization_models.dart';

/// Repository wrapping the 0218 WHO / EPI immunization RPCs:
/// - `api_record_immunization`
/// - `api_list_patient_immunizations`
class ImmunizationRepository {
  const ImmunizationRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Records a new administered vaccine dose via `api_record_immunization` and
  /// returns the created immunization UUID.
  Future<String> recordImmunization({
    required String patientId,
    required String facilityId,
    required String vaccineCode,
    required String vaccineName,
    required int doseNumber,
    required DateTime administeredOn,
    String? lotNumber,
    ImmunizationSite? site,
    DateTime? nextDueDate,
    String? notes,
  }) async {
    final trimmedLot = lotNumber?.trim();
    final trimmedNotes = notes?.trim();

    final raw = await _supabase.rpc(
      'api_record_immunization',
      params: <String, dynamic>{
        'p_patient_id': patientId.trim(),
        'p_facility_id': facilityId.trim(),
        'p_vaccine_code': vaccineCode.trim(),
        'p_vaccine_name': vaccineName.trim(),
        'p_dose_number': doseNumber,
        'p_administered_on': _isoDate(administeredOn),
        'p_lot_number':
            (trimmedLot != null && trimmedLot.isNotEmpty) ? trimmedLot : null,
        'p_site': site?.wireValue,
        'p_next_due_date': nextDueDate != null ? _isoDate(nextDueDate) : null,
        'p_notes': (trimmedNotes != null && trimmedNotes.isNotEmpty)
            ? trimmedNotes
            : null,
      },
    );
    return raw?.toString() ?? '';
  }

  /// Lists patient immunizations ordered by `administered_on DESC` via
  /// `api_list_patient_immunizations`.
  ///
  /// When [patientId] is `null`, the RPC resolves the signed-in patient's own
  /// record.
  Future<List<PatientImmunization>> listPatientImmunizations({
    String? patientId,
  }) async {
    final trimmedPatient = patientId?.trim();
    final raw = await _supabase.rpc(
      'api_list_patient_immunizations',
      params: <String, dynamic>{
        'p_patient_id': (trimmedPatient != null && trimmedPatient.isNotEmpty)
            ? trimmedPatient
            : null,
      },
    );
    return _parseList(raw);
  }

  static String _isoDate(DateTime dt) {
    final yyyy = dt.year.toString().padLeft(4, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    return '$yyyy-$mm-$dd';
  }

  static List<PatientImmunization> _parseList(Object? raw) {
    if (raw is! List) return const <PatientImmunization>[];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map((row) => PatientImmunization.fromJson(_normalizeMap(row)))
        .where((item) => item.id.isNotEmpty)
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
