import 'package:freezed_annotation/freezed_annotation.dart';

part 'patient_lookup_result.freezed.dart';

/// The identity-only projection returned by `public.api_lookup_patient` (…0058) —
/// App ID, name, DoB, gender, an optional photo path, and a [claimState]
/// discriminator. This is NOT a clinical read: it carries no encounter/observation
/// data and its resolution writes NO audit row (the audited READ fires only when
/// the record is OPENED via the treatment bootstrap — D4-10).
///
/// [claimState] differentiates a claimable record from an active account (D4-07):
///   • `'unclaimed'`      → user_id IS NULL — a provider may register/claim it.
///   • `'already_active'` → user_id IS NOT NULL — a claimed account that can only
///                          be OPENED, never re-claimed.
///
/// Mirrors [CodedItem]'s Freezed + defensive-`fromJson` shape
/// (`lib/features/reference_data/domain/coded_item.dart`).
@freezed
abstract class PatientLookupResult with _$PatientLookupResult {
  const PatientLookupResult._();

  const factory PatientLookupResult({
    required bool found,
    String? patientId,
    String? appId,
    String? givenName,
    String? familyName,
    String? gender,
    DateTime? birthDate,
    String? photoPath,
    String? claimState,
  }) = _PatientLookupResult;

  /// True iff this record has no account yet (a provider may register/claim it).
  bool get isUnclaimed => claimState == 'unclaimed';

  /// True iff this record is already a claimed account (open it, never re-claim).
  bool get isAlreadyActive => claimState == 'already_active';

  /// The full name for the lookup-result card ("Given Family"), trimmed of any
  /// missing part.
  String get displayName =>
      [givenName, familyName].where((s) => s != null && s.trim().isNotEmpty).join(' ').trim();

  /// The 1–2 letter initials for the honest avatar (never a stock face — D4-09).
  /// Falls back to `?` when no name is known.
  String get initials {
    final g = (givenName ?? '').trim();
    final f = (familyName ?? '').trim();
    final buf = StringBuffer();
    if (g.isNotEmpty) buf.write(g[0].toUpperCase());
    if (f.isNotEmpty) buf.write(f[0].toUpperCase());
    final out = buf.toString();
    return out.isEmpty ? '?' : out;
  }

  /// Parses `api_lookup_patient`'s jsonb. Defensive on every field (a found=false
  /// row carries only `found`) so a missing field never crashes the caller.
  factory PatientLookupResult.fromJson(Map<String, dynamic> json) {
    final rawBirth = json['birth_date'];
    return PatientLookupResult(
      found: (json['found'] as bool?) ?? false,
      patientId: json['patient_id'] as String?,
      appId: json['app_id'] as String?,
      givenName: json['given_name'] as String?,
      familyName: json['family_name'] as String?,
      gender: json['gender'] as String?,
      birthDate: rawBirth is String ? DateTime.tryParse(rawBirth) : null,
      photoPath: json['photo_path'] as String?,
      claimState: json['claim_state'] as String?,
    );
  }
}

/// The return of `public.api_start_treatment_encounter` (…0058) — the non-circular
/// treatment bootstrap. [encounterId] is the freshly-minted in-progress encounter
/// (which minted the has_patient_access grant), [correlationId] ties the open's
/// single audited READ row, and [record] is the identity projection read UNDER the
/// fresh grant (so the record screen renders WITHOUT a second audited read).
class TreatmentOpen {
  const TreatmentOpen({
    required this.encounterId,
    required this.correlationId,
    required this.record,
  });

  final String encounterId;
  final String correlationId;
  final Map<String, dynamic> record;

  factory TreatmentOpen.fromJson(Map<String, dynamic> json) => TreatmentOpen(
        encounterId: json['encounter_id'] as String,
        correlationId: json['correlation_id'] as String,
        record: (json['record'] as Map?)?.cast<String, dynamic>() ?? const {},
      );
}

/// The status returned by `public.api_register_patient` (…0058).
///   • [registered]    — a new unclaimed row was created + a claim path selected.
///   • [alreadyActive] — a duplicate CLAIMED CNIC; the record can only be OPENED,
///                       never re-claimed (D4-07 / Review MEDIUM). NOTE: a duplicate
///                       UNCLAIMED CNIC never reaches here — it RAISEs
///                       `cnic_matches_existing_record`, surfaced as a typed
///                       [ClinicianLookupException.isCnicMatchesExistingRecord].
enum RegisterStatus { registered, alreadyActive }

/// The return of the explicit provider-registration RPC `api_register_patient`.
/// On [registered], [claimPath] is the auto-selected D2-05 path (`'email'` →
/// temp-password sign-in email; `'printed_code'` → a printed slip) and [claimCode]
/// is the real, redeemable code (shown ONCE to the registering provider).
class RegisterResult {
  const RegisterResult({
    required this.status,
    required this.patientId,
    this.appId,
    this.claimPath,
    this.claimCode,
  });

  final RegisterStatus status;
  final String patientId;
  final String? appId;
  final String? claimPath;
  final String? claimCode;

  /// True iff the auto-selected claim path is the email/temp-password path.
  bool get isEmailPath => claimPath == 'email';

  factory RegisterResult.fromJson(Map<String, dynamic> json) => RegisterResult(
        status: (json['status'] as String?) == 'already_active'
            ? RegisterStatus.alreadyActive
            : RegisterStatus.registered,
        patientId: json['patient_id'] as String,
        appId: json['app_id'] as String?,
        claimPath: json['claim_path'] as String?,
        claimCode: json['claim_code'] as String?,
      );
}
