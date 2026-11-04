import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/patient_profile.dart';

/// A non-localized fallback used ONLY when a failure escapes the initial page
/// load (whose message is rendered by the screen's `.when(error:)`); every
/// user-initiated call passes the localized string.
const String _fallbackMessage = 'Could not load your profile.';

/// The `fhir_extensions` key under which the patient's emergency contact
/// (next-of-kin name + phone) is self-managed. A NON-PHI label the patient
/// writes/edits themselves via the `p_patients_update_self_demographics` RLS
/// policy — NOT an encrypted narrative, so no server-side crypto (unlike the
/// medical-info notes). Documented for the founder in 03-08-SUMMARY.
///
/// Shape: `fhir_extensions -> 'emergency_contact' = {'name': text, 'phone': text}`.
const String kEmergencyContactKey = 'emergency_contact';

/// A typed failure for the patient profile read + the tiered edits (PAT-02).
/// Carries a user-safe, already-localized message; mirrors
/// [MedicalInfoException]'s shape.
class ProfileException implements Exception {
  const ProfileException(this.message);

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  @override
  String toString() => 'ProfileException: $message';
}

/// Thin wrapper over the patient-profile read/write surface (PAT-02 / D3-13):
///  * READ: `api_get_my_record()` (…0048, owner-decrypt identity) + a self-scoped
///    `patients` SELECT (phone + `fhir_extensions.emergency_contact`) merged into
///    one [PatientProfile]. The identity narratives/identifiers are already
///    plaintext (server-decrypted) — the repo never selects a cipher column.
///  * FREE edit: [updateEmergencyContact] self-UPDATEs `patients.fhir_extensions`
///    (the RLS policy scopes the write to the caller's own row; the emergency
///    contact is non-PHI, so it is written as plain jsonb).
///  * OTP-verified edit: [startEmailChange]/[startPhoneChange] +
///    [confirmEmailChange]/[confirmPhoneChange] route through GoTrue
///    `auth.updateUser` (verify old + new) — never a direct auth-identity write.
///
/// NO business logic, NO Riverpod — mirrors [MedicalInfoRepository]'s shape.
class ProfileRepository {
  ProfileRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Loads the caller's own profile: identity via `api_get_my_record()` +
  /// phone/emergency-contact via a self-scoped `patients` SELECT (RLS
  /// `p_patients_select`). The login email is read from the auth session (the
  /// RPC does not return it). [errorMessage] is OPTIONAL — the initial page load
  /// is surfaced through the notifier's [AsyncValue] and rendered by the screen's
  /// `.when(error:)`; a user-initiated refresh passes the localized string. Wraps
  /// a `PostgrestException` or a connectivity failure (the shared `looksOffline`
  /// boundary, WR-03); non-network unknowns rethrow.
  Future<PatientProfile> loadProfile({String? errorMessage}) async {
    try {
      final record =
          await _supabase.rpc('api_get_my_record') as Map<String, dynamic>;
      final email = _supabase.auth.currentUser?.email;
      var profile = PatientProfile.fromRecordJson(record, email: email);

      // Enrich phone + emergency contact + the patient id + canonical photo pointer
      // from the self-scoped patients row (none are part of the identity RPC's shape).
      final row = await _supabase
          .from('patients')
          .select('id, phone, fhir_extensions')
          .maybeSingle();
      if (row != null) {
        final ec = _emergencyContactFrom(row['fhir_extensions']);
        final ext = row['fhir_extensions'];
        final photoPath =
            ext is Map ? ext['photo_path'] as String? : null;
        profile = profile.copyWith(
          patientId: row['id'] as String?,
          photoPath: photoPath,
          phone: (row['phone'] as String?) ?? profile.phone,
          emergencyContactName: ec.$1,
          emergencyContactPhone: ec.$2,
        );
      }
      return profile;
    } on PostgrestException {
      throw ProfileException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ProfileException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }

  /// FREE edit (D3-13): writes the emergency contact into
  /// `patients.fhir_extensions.emergency_contact` via a self-scoped UPDATE. The
  /// `p_patients_update_self_demographics` RLS policy scopes the write to the
  /// caller's own row (`auth.uid() = user_id`) — the client can never touch
  /// another patient's row or repoint `user_id`. Both fields may be blank
  /// (clearing the contact); an empty pair removes the key.
  Future<void> updateEmergencyContact({
    required String name,
    required String phone,
    required String errorMessage,
  }) async {
    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) throw ProfileException(errorMessage);

      // Read-modify-write the jsonb so we never clobber other fhir_extensions
      // keys (the self-SELECT + self-UPDATE both run under the caller's RLS).
      final row = await _supabase
          .from('patients')
          .select('id, fhir_extensions')
          .maybeSingle();
      if (row == null) throw ProfileException(errorMessage);

      final ext = <String, dynamic>{
        ...?(row['fhir_extensions'] as Map<String, dynamic>?),
      };
      final trimmedName = name.trim();
      final trimmedPhone = phone.trim();
      if (trimmedName.isEmpty && trimmedPhone.isEmpty) {
        ext.remove(kEmergencyContactKey);
      } else {
        ext[kEmergencyContactKey] = {
          'name': trimmedName,
          'phone': trimmedPhone,
        };
      }

      await _supabase
          .from('patients')
          .update({'fhir_extensions': ext.isEmpty ? null : ext}).eq(
              'id', row['id'] as Object);
    } on ProfileException {
      rethrow;
    } on PostgrestException {
      throw ProfileException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ProfileException(errorMessage);
      }
      rethrow;
    }
  }

  /// The wire payload the offline outbox replays for an emergency-contact edit
  /// (so the queued path builds the same `patients` UPDATE the online path does
  /// without duplicating the shape). Kept static so the notifier can enqueue it.
  static Map<String, dynamic> emergencyContactPayload({
    required String name,
    required String phone,
  }) =>
      {'name': name.trim(), 'phone': phone.trim()};

  /// OTP-verified edit (D3-13) — STEP 1: request the email change. GoTrue sends a
  /// confirmation code to the NEW address (and, when "Secure email change" is on,
  /// also to the OLD address → verify old + new). Confirmed via
  /// [confirmEmailChange]. Email delivery is provisioned (Resend on cloud / local
  /// GoTrue on the emulator), so this genuinely works — no production gate.
  Future<void> startEmailChange({
    required String email,
    required String errorMessage,
  }) async {
    try {
      await _supabase.auth.updateUser(UserAttributes(email: email));
    } on AuthException {
      throw ProfileException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ProfileException(errorMessage);
      }
      rethrow;
    }
  }

  /// OTP-verified edit — STEP 2: verify the email-change code. A wrong code
  /// throws so the sheet can show the specific mismatch copy.
  Future<void> confirmEmailChange({
    required String email,
    required String code,
    required String errorMessage,
  }) async {
    try {
      await _supabase.auth.verifyOTP(
        email: email,
        token: code,
        type: OtpType.emailChange,
      );
    } on AuthException {
      throw ProfileException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ProfileException(errorMessage);
      }
      rethrow;
    }
  }

  /// OTP-verified edit — STEP 1 (phone): request the phone change via GoTrue
  /// `updateUser(phone:)`, which triggers a phone-change OTP.
  ///
  /// PRODUCTION GATE (D-29 / DF-13, matching the built-then-stopped
  /// `PhoneVerify` integration point): in [kReleaseMode] there is no SMS gateway,
  /// so this throws [ProfileException] and the UI shows the honest "SMS coming
  /// soon" notice + disables Send (NOT a fake-success stub — ENGINEERING.md §2.1). In
  /// kDebugMode a `[auth.sms.test_otp]` number is accepted with the fixed code
  /// and NO SMS sent, so the flow is fully exercisable locally.
  Future<void> startPhoneChange({
    required String phone,
    required String errorMessage,
  }) async {
    if (kReleaseMode) {
      throw ProfileException(errorMessage);
    }
    try {
      await _supabase.auth.updateUser(UserAttributes(phone: phone));
    } on AuthException {
      throw ProfileException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ProfileException(errorMessage);
      }
      rethrow;
    }
  }

  /// OTP-verified edit — STEP 2 (phone): verify the phone-change code.
  Future<void> confirmPhoneChange({
    required String phone,
    required String code,
    required String errorMessage,
  }) async {
    if (kReleaseMode) {
      throw ProfileException(errorMessage);
    }
    try {
      await _supabase.auth.verifyOTP(
        phone: phone,
        token: code,
        type: OtpType.phoneChange,
      );
    } on AuthException {
      throw ProfileException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ProfileException(errorMessage);
      }
      rethrow;
    }
  }

  /// Extracts `(name, phone)` from a `fhir_extensions.emergency_contact` bundle.
  /// Returns `(null, null)` when absent/malformed.
  static (String?, String?) _emergencyContactFrom(dynamic fhirExtensions) {
    if (fhirExtensions is! Map) return (null, null);
    final ec = fhirExtensions[kEmergencyContactKey];
    if (ec is! Map) return (null, null);
    final name = ec['name'];
    final phone = ec['phone'];
    return (
      name is String && name.isNotEmpty ? name : null,
      phone is String && phone.isNotEmpty ? phone : null,
    );
  }
}
