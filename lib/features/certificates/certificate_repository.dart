import 'package:supabase_flutter/supabase_flutter.dart';

import 'certificate_models.dart';

/// Repository wrapping the 0219 medical certificates RPCs:
/// - `api_issue_medical_certificate`
/// - `api_list_patient_certificates`
/// - `api_revoke_medical_certificate`
/// - `api_verify_medical_certificate`
class CertificateRepository {
  const CertificateRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Issues a tamper-evident digital medical certificate via
  /// `api_issue_medical_certificate`.
  Future<IssuedCertificateReceipt> issueCertificate({
    required String patientId,
    required String facilityId,
    required CertificateType certificateType,
    required String title,
    required String summaryText,
    required DateTime validFrom,
    DateTime? validUntil,
    String? encounterId,
    String? clinicalNotes,
  }) async {
    final trimmedEncounter = encounterId?.trim();
    final trimmedNotes = clinicalNotes?.trim();

    final raw = await _supabase.rpc(
      'api_issue_medical_certificate',
      params: <String, dynamic>{
        'p_patient_id': patientId.trim(),
        'p_facility_id': facilityId.trim(),
        'p_certificate_type': certificateType.wireValue,
        'p_title': title.trim(),
        'p_summary_text': summaryText.trim(),
        'p_valid_from': _isoDate(validFrom),
        'p_valid_until': validUntil != null ? _isoDate(validUntil) : null,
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
    return IssuedCertificateReceipt.fromJson(_normalizeMap(raw));
  }

  /// Lists medical certificates ordered by `issued_at DESC` via
  /// `api_list_patient_certificates`.
  ///
  /// When [patientId] is `null`, the RPC resolves the caller's own patient row.
  Future<List<MedicalCertificate>> listPatientCertificates({
    String? patientId,
    String? facilityId,
  }) async {
    final trimmedPatient = patientId?.trim();
    final trimmedFacility = facilityId?.trim();

    final raw = await _supabase.rpc(
      'api_list_patient_certificates',
      params: <String, dynamic>{
        'p_patient_id': (trimmedPatient != null && trimmedPatient.isNotEmpty)
            ? trimmedPatient
            : null,
        'p_facility_id':
            (trimmedFacility != null && trimmedFacility.isNotEmpty)
                ? trimmedFacility
                : null,
      },
    );
    return _parseList(raw);
  }

  /// Revokes an issued medical certificate via
  /// `api_revoke_medical_certificate` and returns the updated record.
  Future<MedicalCertificate> revokeCertificate({
    required String certificateId,
    required String facilityId,
    required String revocationReason,
  }) async {
    final raw = await _supabase.rpc(
      'api_revoke_medical_certificate',
      params: <String, dynamic>{
        'p_certificate_id': certificateId.trim(),
        'p_facility_id': facilityId.trim(),
        'p_revocation_reason': revocationReason.trim(),
      },
    );
    return MedicalCertificate.fromJson(_normalizeMap(raw));
  }

  /// Performs a zero-PHI authenticity check via
  /// `api_verify_medical_certificate`.
  Future<CertificateVerificationResult> verifyCertificate(
    String verificationCode,
  ) async {
    final raw = await _supabase.rpc(
      'api_verify_medical_certificate',
      params: <String, dynamic>{
        'p_verification_code': verificationCode.trim().toUpperCase(),
      },
    );
    return CertificateVerificationResult.fromJson(_normalizeMap(raw));
  }

  static String _isoDate(DateTime dt) {
    final yyyy = dt.year.toString().padLeft(4, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    return '$yyyy-$mm-$dd';
  }

  static List<MedicalCertificate> _parseList(Object? raw) {
    if (raw is! List) return const <MedicalCertificate>[];
    return raw
        .whereType<Map<Object?, Object?>>()
        .map((row) => MedicalCertificate.fromJson(_normalizeMap(row)))
        .where((c) => c.id.isNotEmpty)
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
