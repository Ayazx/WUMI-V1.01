import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/net/offline_detection.dart';
import '../domain/patient_lookup_result.dart';

/// A typed failure for the clinician lookup / register / open spine (ENC-01).
/// Carries a user-safe, already-localized message; mirrors
/// [PatientIdentityException]'s shape (`lib/features/patient/data/`) so the
/// duplicate-CNIC signal is handled identically across every registration path
/// (ENGINEERING.md §2 principle 8 — fix-across-all-flows).
///
/// [isCnicMatchesExistingRecord] is `true` iff `api_register_patient` RAISEd the
/// distinct `cnic_matches_existing_record` (P0001) — a CNIC that matches an
/// EXISTING, still-UNCLAIMED patient row. The register screen routes THIS variant
/// to clinician patient LOOKUP rather than a generic error (D4-07 / Review
/// MEDIUM). It used to aim at the patient's claim probe, which no clinician can
/// reach or complete (S3). A duplicate CLAIMED CNIC is NOT an exception — it returns a
/// [RegisterResult] with status [RegisterStatus.alreadyActive].
class ClinicianLookupException implements Exception {
  const ClinicianLookupException(
    this.message, {
    this.isCnicMatchesExistingRecord = false,
  });

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  /// True iff the server raised `cnic_matches_existing_record` (unclaimed dup).
  final bool isCnicMatchesExistingRecord;

  @override
  String toString() => 'ClinicianLookupException: $message';
}

/// Thin Supabase wrapper for the ENC-01 lookup / register / treatment-open spine
/// (…0058). NO business logic, NO Riverpod — every method wraps `_supabase.rpc(...)`
/// in the shared WR-03 offline boundary (a `PostgrestException` → a localized
/// [ClinicianLookupException]; a connectivity failure detected via `looksOffline`;
/// non-network unknowns rethrow). Mirrors [MedicalInfoRepository].
///
/// A cross-actor record is NEVER read via a direct `.select()` (which is
/// self-or-bypass → 0 rows + no audit): the OPEN goes through
/// `api_start_treatment_encounter` (which mints the grant, audits the READ, and
/// projects the record under the fresh grant), and any later history read goes
/// through `api_get_patient_record`.
class ClinicianLookupRepository {
  ClinicianLookupRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The RAISE message `api_register_patient` forwards for an UNCLAIMED duplicate
  /// (PostgREST returns the RAISE text verbatim in `PostgrestException.message`).
  static const String _cnicMatchesExistingRecordSignal =
      'cnic_matches_existing_record';

  /// Registers a NEW patient via the EXPLICIT provider-registration RPC
  /// (`api_register_patient`, …0058) — creates the unclaimed row + the
  /// auto-selected D2-05 claim path. Returns a [RegisterResult] (`registered` with
  /// the claim path/code, or `alreadyActive` for a duplicate CLAIMED CNIC). Throws
  /// [ClinicianLookupException] with [ClinicianLookupException.isCnicMatchesExistingRecord]
  /// set when the CNIC matches an existing UNCLAIMED row (→ open existing).
  Future<RegisterResult> registerPatient({
    required String cnic,
    required String givenName,
    required String familyName,
    required DateTime birthDate,
    required String gender,
    required String phone,
    String? email,
    required String errorMessage,
    String? cnicMatchesExistingRecordMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_register_patient', params: {
        'p_cnic': cnic,
        'p_given_name': givenName,
        'p_family_name': familyName,
        'p_birth_date': birthDate.toIso8601String().split('T').first,
        'p_gender': gender,
        'p_phone': phone,
        'p_email': email,
      }) as Map<String, dynamic>;
      return RegisterResult.fromJson(result);
    } on PostgrestException catch (e) {
      if (e.message.contains(_cnicMatchesExistingRecordSignal)) {
        throw ClinicianLookupException(
          cnicMatchesExistingRecordMessage ?? errorMessage,
          isCnicMatchesExistingRecord: true,
        );
      }
      throw ClinicianLookupException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) throw ClinicianLookupException(errorMessage);
      rethrow;
    }
  }

  /// Identity-only lookup by raw-13 CNIC (`api_lookup_patient`). Returns
  /// `found=false` for a bare not-found (no audit row); a non-provider caller is
  /// rejected server-side (mapped to [ClinicianLookupException]).
  Future<PatientLookupResult> lookupByCnic(
    String rawCnic, {
    required String errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_lookup_patient', params: {
        'p_cnic': rawCnic,
        'p_card_token': null,
      }) as Map<String, dynamic>;
      return PatientLookupResult.fromJson(result);
    } on PostgrestException {
      throw ClinicianLookupException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) throw ClinicianLookupException(errorMessage);
      rethrow;
    }
  }

  /// Identity-only lookup by the opaque QR card_token (`api_lookup_patient`) — the
  /// scan seam. Same identity-only projection + `found` discriminator as the CNIC
  /// path (never the circular audited `api_resolve_card_token`, which requires a
  /// grant that does not exist until the OPEN).
  Future<PatientLookupResult> lookupByCardToken(
    String cardToken, {
    required String errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_lookup_patient', params: {
        'p_cnic': null,
        'p_card_token': cardToken,
      }) as Map<String, dynamic>;
      return PatientLookupResult.fromJson(result);
    } on PostgrestException {
      throw ClinicianLookupException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) throw ClinicianLookupException(errorMessage);
      rethrow;
    }
  }

  /// The non-circular treatment bootstrap (`api_start_treatment_encounter`): mints
  /// the grant by creating the first in-progress encounter, writes ONE audited READ
  /// carrying [purpose], and returns the record projected under the fresh grant.
  Future<TreatmentOpen> startTreatmentEncounter({
    required String patientId,
    String? organizationId,
    required String purpose,
    required String errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_start_treatment_encounter', params: {
        'p_patient_id': patientId,
        'p_organization_id': organizationId,
        'p_purpose': purpose,
      }) as Map<String, dynamic>;
      return TreatmentOpen.fromJson(result);
    } on PostgrestException {
      throw ClinicianLookupException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) throw ClinicianLookupException(errorMessage);
      rethrow;
    }
  }

  // NOTE: the deep-link record read now lives in the Plan-04-03 clinician/record
  // slice (ClinicianRecordRepository.getIdentity + loadSummary → the audited
  // api_get_patient_record / api_get_clinician_summary). The Plan-02 placeholder
  // record screen that used a lookup-repo getPatientRecord was replaced there.
}
