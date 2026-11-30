import 'dart:convert';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/outbox/outbox_database.dart';
import '../../../../core/outbox/outbox_entries.dart';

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
    this.isOffline = false,
  });

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  /// True iff the server raised `cnic_matches_existing_record` (unclaimed dup).
  final bool isCnicMatchesExistingRecord;

  /// True iff the failure is a connectivity/offline error (P-12: durable offline retry is safe
  /// because registration is request-idempotent + server-authoritative).
  final bool isOffline;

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
    String? requestId,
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
        // P-12: request idempotency; same key + same payload replays original outcome, no duplicate.
        'p_request_id': requestId,
      }) as Map<String, dynamic>;
      return RegisterResult.fromJson(result);
    } on PostgrestException catch (e) {
      final m = e.message;
      if (m.contains(_cnicMatchesExistingRecordSignal)) {
        throw ClinicianLookupException(
          cnicMatchesExistingRecordMessage ?? errorMessage,
          isCnicMatchesExistingRecord: true,
        );
      }
      if (m.contains('invalid_cnic')) {
        throw const ClinicianLookupException(
          'Invalid CNIC format. Please check and try again.',
        );
      }
      if (m.contains('invalid_phone')) {
        throw const ClinicianLookupException(
          'Invalid phone number format. Please check and try again.',
        );
      }
      if (m.contains('invalid_request_id') || m.contains('invalid_argument')) {
        throw const ClinicianLookupException(
          'Invalid registration details. Please check your entries.',
        );
      }
      if (m.contains('idempotency_conflict')) {
        throw const ClinicianLookupException(
          'A different registration was already submitted with this request ID.',
        );
      }
      if (m.contains('not_authorized') || m.contains('not_authenticated')) {
        throw const ClinicianLookupException(
          'You are not authorized to register patients.',
        );
      }
      throw ClinicianLookupException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) throw ClinicianLookupException(errorMessage, isOffline: true);
      rethrow;
    }
  }

    /// P-12 offline patient registration: durable, encrypted, request-idempotent.
  /// Captures a NEW registration while offline onto the existing outbox; replay calls
  /// authoritative `api_register_patient` with the ORIGINAL client key (p_request_id).
  /// Pending != server-confirmed; no auto-merge; no PHI in logs; no second identity system.
  /// Returns the stable request key. Reuses `OutboxEligibleOp.patientRegister`.
  static String _uuidV4() {
    final rnd = Random.secure();
    final b = List<int>.generate(16, (_) => rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40; // version 4
    b[8] = (b[8] & 0x3f) | 0x80; // variant
    String hex(int i) => b[i].toRadixString(16).padLeft(2, '0');
    return '${hex(0)}${hex(1)}${hex(2)}${hex(3)}-${hex(4)}${hex(5)}-${hex(6)}${hex(7)}-${hex(8)}${hex(9)}-${hex(10)}${hex(11)}${hex(12)}${hex(13)}${hex(14)}${hex(15)}';
  }
  Future<String> registerPatientOffline(
    OutboxDatabase outbox, {
    required String cnic,
    required String givenName,
    required String familyName,
    required DateTime birthDate,
    required String gender,
    required String phone,
    String? email,
    String? requestId,
  }) async {
    final key = requestId ?? _uuidV4();
    final payload = jsonEncode(<String, dynamic>{
      'p_cnic': cnic,
      'p_given_name': givenName,
      'p_family_name': familyName,
      'p_birth_date': birthDate.toIso8601String().split('T').first,
      'p_gender': gender,
      'p_phone': phone,
      'p_email': email,
      'p_request_id': key,
    });
    await outbox.enqueue(
      op: OutboxEligibleOp.patientRegister,
      idempotencyKey: key,
      operation: 'api_register_patient',
      payload: payload,
    );
    return key; // caller shows Pending sync until server confirms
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
      if (looksOffline(e)) throw ClinicianLookupException(errorMessage, isOffline: true);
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
      if (looksOffline(e)) throw ClinicianLookupException(errorMessage, isOffline: true);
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
      if (looksOffline(e)) throw ClinicianLookupException(errorMessage, isOffline: true);
      rethrow;
    }
  }

  // NOTE: the deep-link record read now lives in the Plan-04-03 clinician/record
  // slice (ClinicianRecordRepository.getIdentity + loadSummary → the audited
  // api_get_patient_record / api_get_clinician_summary). The Plan-02 placeholder
  // record screen that used a lookup-repo getPatientRecord was replaced there.
}
