import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/patient_identity.dart';

/// A typed failure for the patient-identity save flow (AUTH-05). Carries a
/// user-safe, already-localized message; the UI surfaces [message] verbatim.
///
/// [isCnicMatchesExistingRecord] distinguishes the Review-M duplicate-CNIC signal
/// (`cnic_matches_existing_record`, raised by `api_save_patient_identity` when the
/// CNIC belongs to a DIFFERENT, unclaimed patient row) from every other failure —
/// the UI routes THIS variant toward the Plan-09 A4c claim probe instead of
/// showing a generic error.
class PatientIdentityException implements Exception {
  const PatientIdentityException(
    this.message, {
    this.isCnicMatchesExistingRecord = false,
  });

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  /// True iff the server raised `cnic_matches_existing_record` (P0001) — a CNIC
  /// that matches an EXISTING, unclaimed patient row. The screen routes this to
  /// the "is this your record?" claim-probe affordance rather than a dead-end
  /// error (T-02-50 — never a silent merge).
  final bool isCnicMatchesExistingRecord;

  @override
  String toString() => 'PatientIdentityException: $message';
}

/// Thin wrapper over `public.api_save_patient_identity` + a self-scoped read of
/// `patients`/`patient_identifiers` (RLS-gated). NO business logic, NO Riverpod —
/// mirrors [MfaRepository]'s shape (`lib/features/auth/data/mfa_repository.dart`).
class PatientRepository {
  PatientRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The Postgres error code Supabase/PostgREST surfaces for a `RAISE EXCEPTION
  /// ... USING ERRCODE='P0001'` (a plain `raise_exception` in PostgREST's error
  /// mapping — both the generic `P0001` and PostgREST's own `PGRST` wrapping are
  /// tolerated by matching on the message text, since PostgREST always forwards
  /// the RAISE message verbatim in `PostgrestException.message`).
  static const String _cnicMatchesExistingRecordSignal =
      'cnic_matches_existing_record';

  /// Calls `api_save_patient_identity` (upsert-create + duplicate-CNIC→claim
  /// signal, Plan 05 Task 1). Returns the resolved `patients.id` (uuid string)
  /// on success.
  ///
  /// [identifierType] is one of `'cnic' | 'bform' | 'passport'`, or `null` for
  /// the D2-02 "None yet" case (identity capture is never blocked by its
  /// absence). Throws [PatientIdentityException] on any server-side failure;
  /// [PatientIdentityException.isCnicMatchesExistingRecord] is `true` iff the
  /// server raised the Review-M duplicate-CNIC signal.
  Future<String> saveIdentity({
    String? identifierType,
    String? cnic,
    String? bform,
    String? passport,
    String? givenName,
    String? familyName,
    String? gender,
    DateTime? birthDate,
    required String errorMessage,
    required String cnicMatchesExistingRecordMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_save_patient_identity', params: {
        'p_identifier_type': identifierType,
        'p_cnic': cnic,
        'p_bform': bform,
        'p_passport': passport,
        'p_given_name': givenName,
        'p_family_name': familyName,
        'p_gender': gender,
        'p_birth_date': birthDate?.toIso8601String().split('T').first,
      });
      return result as String;
    } on PostgrestException catch (e) {
      if (e.message.contains(_cnicMatchesExistingRecordSignal)) {
        throw PatientIdentityException(
          cnicMatchesExistingRecordMessage,
          isCnicMatchesExistingRecord: true,
        );
      }
      throw PatientIdentityException(errorMessage);
    } catch (e) {
      // WR-03 (02-REVIEW.md): a genuine connectivity failure mid-call throws
      // a bare ClientException/SocketException — NOT a PostgrestException —
      // which previously escaped this boundary uncaught and surfaced as an
      // unhandled AsyncError instead of the inline save error. Mirrors
      // ClaimRepository's offline branch (ENGINEERING.md §2 principle 8); a
      // non-network unknown still rethrows loudly (a programming error must
      // never be masked as a friendly save failure).
      if (looksOffline(e)) {
        throw PatientIdentityException(errorMessage);
      }
      rethrow;
    }
  }

  /// Reads the caller's own identity (self-scoped RLS — `patients.user_id =
  /// auth.uid()`), assembling a [PatientIdentity] from `patients` +
  /// `patient_identifiers`. Returns `null` if the caller has no `patients` row
  /// yet (has never saved an identity).
  ///
  /// NOTE: [PatientIdentifier.displayValue] is intentionally left as a masked
  /// placeholder here (`'••••••••••••'` for a present identifier) — decrypting
  /// the raw CNIC client-side would require shipping the DEK to the client,
  /// which never happens (the crypto helpers are REVOKEd from every client
  /// role). A future audited-read RPC (mirroring `api_get_patient_record`)
  /// would be required to show the plaintext value; this repository only
  /// needs to know WHICH identifier types are already on file, not their value.
  Future<PatientIdentity?> getMyIdentity() async {
    final patientRows = await _supabase
        .from('patients')
        .select('id, app_id, card_token, given_name, family_name, gender, birth_date')
        .maybeSingle();

    if (patientRows == null) return null;

    final patientId = patientRows['id'] as String;

    final identifierRows = await _supabase
        .from('patient_identifiers')
        .select('type, system')
        .eq('patient_id', patientId);

    final identifiers = (identifierRows as List)
        .map((row) => PatientIdentifier(
              type: _typeFromWire(row['type'] as String),
              system: row['system'] as String,
              displayValue: '••••••••••••',
            ))
        .toList();

    return PatientIdentity(
      id: patientId,
      appId: patientRows['app_id'] as String,
      cardToken: patientRows['card_token'] as String,
      identifiers: identifiers,
      givenName: patientRows['given_name'] as String?,
      familyName: patientRows['family_name'] as String?,
      gender: patientRows['gender'] as String?,
      birthDate: patientRows['birth_date'] != null
          ? DateTime.parse(patientRows['birth_date'] as String)
          : null,
    );
  }

  PatientIdentifierType _typeFromWire(String wire) => switch (wire) {
        'cnic' => PatientIdentifierType.cnic,
        'bform' => PatientIdentifierType.bform,
        'passport' => PatientIdentifierType.passport,
        _ => throw StateError('Unknown patient_identifiers.type: $wire'),
      };

  /// Calls `api_regenerate_card_token` (Plan 06 Task 1, D2-04) — rotates the
  /// caller's own `card_token` so a lost/compromised printed card stops
  /// resolving. Returns the new opaque token on success.
  Future<String> regenerateCardToken({required String errorMessage}) async {
    try {
      final result =
          await _supabase.rpc('api_regenerate_card_token') as String;
      return result;
    } on PostgrestException {
      throw PatientIdentityException(errorMessage);
    } catch (e) {
      // WR-03 (02-REVIEW.md) — same connectivity-failure boundary as
      // [saveIdentity]; see the comment there.
      if (looksOffline(e)) {
        throw PatientIdentityException(errorMessage);
      }
      rethrow;
    }
  }
}
