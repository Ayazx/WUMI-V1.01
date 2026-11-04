import 'package:freezed_annotation/freezed_annotation.dart';

part 'patient_identity.freezed.dart';

/// The type of a patient identifier — mirrors the `patient_identifiers.type` CHECK constraint
/// (migration …0021): `cnic | bform | passport`. A patient with none yet simply has an empty
/// [PatientIdentity.identifiers] list (D2-02 "none-yet" case) — there is no `none` variant here
/// because the ABSENCE of an entry already models it.
enum PatientIdentifierType { cnic, bform, passport }

/// A single identifier on a patient — mirrors ONE ROW of the `patient_identifiers` child table
/// (H5 — FHIR `Patient.identifier` is an ARRAY, so a patient can hold a CNIC AND a passport at
/// once). Deliberately carries NO raw/decrypted value: [displayValue] is whatever the caller
/// chose to show (e.g. the masked or fully-decrypted-via-audited-RPC CNIC, per Plan 03's
/// audited-read pattern) — this model never decrypts anything itself.
@freezed
abstract class PatientIdentifier with _$PatientIdentifier {
  const factory PatientIdentifier({
    required PatientIdentifierType type,

    /// The FHIR identifier system URI (e.g. the NADRA CNIC system for `cnic`).
    required String system,

    /// A caller-supplied display string (masked or fully decrypted, per the caller's audited
    /// read path) — never the raw ciphertext/blind-index bytes.
    required String displayValue,
  }) = _PatientIdentifier;
}

/// The app-side projection of a patient (FHIR Patient), assembled from `public.patients` +
/// `public.patient_identifiers`.
///
/// Carries a LIST of [identifiers] (not a single CNIC field) so a CNIC AND a passport can
/// coexist on one patient — mirroring the `patient_identifiers` child-table shape (H5,
/// founder-confirmed 2026-06-30) rather than the single-column design the plan's own
/// `<interfaces>` draft originally sketched.
@freezed
abstract class PatientIdentity with _$PatientIdentity {
  const factory PatientIdentity({
    /// `public.patients.id` (UUID).
    required String id,

    /// The Wumi Health App ID (D2-03), formatted `WMH-XXXXXXXX`.
    required String appId,

    /// The opaque, rotatable QR health-card token (D2-04) — never parsed/derived from [appId].
    required String cardToken,

    /// The zero-or-more identifiers this patient currently holds (CNIC/B-Form/Passport).
    required List<PatientIdentifier> identifiers,

    String? givenName,
    String? familyName,
    String? gender,
    DateTime? birthDate,
  }) = _PatientIdentity;
}
