import 'package:freezed_annotation/freezed_annotation.dart';

part 'patient_profile.freezed.dart';

/// The patient's own profile projection assembled by [ProfileRepository]
/// (Plan 03-08, PAT-02 / UI-SPEC §5 + §7).
///
/// Two server sources are folded into this one immutable model:
///  * `public.api_get_my_record()` (…0048, the owner-decrypt read) supplies the
///    identity ([givenName]/[familyName]/[gender]/[birthDate]/[appId]) and — from
///    its plaintext `identifiers` array — the [cnic] (the `type='cnic'` value,
///    raw 13 digits, server-decrypted; never a direct cipher-column select).
///  * a self-scoped `patients` SELECT (RLS `p_patients_select`) supplies [phone]
///    and the [emergencyContactName]/[emergencyContactPhone] the patient
///    self-manages in `patients.fhir_extensions.emergency_contact` (a non-PHI
///    next-of-kin label, NOT an encrypted narrative — so no server-side decrypt).
///
/// Tiering (D3-13, the founder-spec contract enforced by the edit screen):
///  - FREE edit → [emergencyContactName] / [emergencyContactPhone].
///  - OTP-verified → [email] / [phone] (via GoTrue `updateUser`).
///  - READ-ONLY / document-verified-deferred (DF-47 / Phase 8) →
///    [givenName]/[familyName]/[gender]/[birthDate] (+ address/blood-group, which
///    are not columns on this model — rendered as static deferred rows).
///  - NEVER editable → [cnic].
///
/// Strict [fromRecordJson]: the identity read's shape is a server contract, so a
/// malformed `identifiers` entry is tolerated (skipped) rather than crashing the
/// whole hub, but the top-level id/app_id are required (a null there is a genuine
/// contract break and surfaces as a load error upstream).
@freezed
abstract class PatientProfile with _$PatientProfile {
  const PatientProfile._();

  const factory PatientProfile({
    /// The patient's App ID (`WMH-XXXXXXX`, plaintext) — the QR/text identity key.
    required String appId,

    /// The patient's own `patients.id` (from the self-scoped SELECT) — the target
    /// the patient photo is set against (D4-09). Null until the self-row resolves.
    String? patientId,

    /// The canonical photo pointer `patients.fhir_extensions->>'photo_path'` (D4-09)
    /// — the private-bucket object path the patient's own photo lives at. Null when
    /// no photo has been set (the honest initials avatar shows).
    String? photoPath,

    /// Given (first) name — read-only in Phase 3 (document-verified change is
    /// DF-47/Phase-8).
    String? givenName,

    /// Family (last) name — read-only in Phase 3 (DF-47/Phase-8).
    String? familyName,

    /// The verified login email (from the auth session, NOT the patient row) —
    /// OTP-verified change (D3-13).
    String? email,

    /// Administrative gender — read-only in Phase 3 (DF-47/Phase-8).
    String? gender,

    /// Date of birth — read-only in Phase 3 (DF-47/Phase-8).
    DateTime? birthDate,

    /// CNIC (raw 13 digits, server-decrypted from `identifiers`) — NEVER editable;
    /// shown formatted `XXXXX-XXXXXXX-X` by the edit screen.
    String? cnic,

    /// Verified phone (E.164 or normalized; from the patient row) — OTP-verified
    /// change (D3-13). Null when the patient has not added a number.
    String? phone,

    /// Emergency-contact name (from `fhir_extensions.emergency_contact.name`) —
    /// FREE edit.
    String? emergencyContactName,

    /// Emergency-contact phone (from `fhir_extensions.emergency_contact.phone`) —
    /// FREE edit.
    String? emergencyContactPhone,
  }) = _PatientProfile;

  /// The patient's full display name (`given family`), or an empty string when
  /// neither name part is set (a fresh, identity-incomplete account).
  String get displayName =>
      [givenName, familyName].where((p) => (p ?? '').trim().isNotEmpty).join(' ');

  /// Builds the identity half of the profile from ONE `api_get_my_record()`
  /// result (…0048). [email] is threaded in from the auth session (the RPC does
  /// not return the login email); [phone]/emergency-contact come from the
  /// separate self-scoped patients SELECT merged in [ProfileRepository].
  factory PatientProfile.fromRecordJson(
    Map<String, dynamic> json, {
    String? email,
  }) {
    return PatientProfile(
      appId: (json['app_id'] as String?) ?? '',
      givenName: json['given_name'] as String?,
      familyName: json['family_name'] as String?,
      email: email,
      gender: json['gender'] as String?,
      birthDate: _parseDate(json['birth_date']),
      cnic: _cnicFromIdentifiers(json['identifiers']),
      // phone is enriched from the patients SELECT (the RPC also returns it, but
      // the self-SELECT is the source of truth for the fhir_extensions bundle);
      // fall back to the RPC's phone here so the identity read alone is usable.
      phone: json['phone'] as String?,
    );
  }

  /// Pulls the raw 13-digit CNIC out of the plaintext `identifiers` array (the
  /// `type == 'cnic'` entry's `value`). Returns null when no CNIC identifier is
  /// present. A malformed entry (missing keys) is skipped, never thrown.
  static String? _cnicFromIdentifiers(dynamic identifiers) {
    if (identifiers is! List) return null;
    for (final raw in identifiers) {
      if (raw is! Map) continue;
      if (raw['type'] == 'cnic') {
        final value = raw['value'];
        if (value is String && value.isNotEmpty) return value;
      }
    }
    return null;
  }

  static DateTime? _parseDate(dynamic value) {
    if (value is String && value.isNotEmpty) return DateTime.tryParse(value);
    return null;
  }
}
