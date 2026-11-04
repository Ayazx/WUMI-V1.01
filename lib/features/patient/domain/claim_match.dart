import 'package:freezed_annotation/freezed_annotation.dart';

part 'claim_match.freezed.dart';

/// The masked, non-sensitive fields `public.api_probe_unclaimed_record` returns for an
/// UNCLAIMED patient match (A4c, D2-05). NEVER carries the full CNIC — [cnicMasked] is
/// already the server-side-computed `XXXXX-•••••••-•` form (L4); this model never re-derives
/// or reveals more than the server projected.
@freezed
abstract class ClaimMatch with _$ClaimMatch {
  const factory ClaimMatch({
    required String patientId,
    String? givenNameInitial,
    String? familyNameInitial,
    int? birthYear,
    String? cnicMasked,
  }) = _ClaimMatch;

  /// Maps the `api_probe_unclaimed_record` RPC's raw jsonb result to a [ClaimMatch]. Named
  /// distinctly from `fromJson` (freezed auto-wires a `fromJson` factory to
  /// json_serializable's generated `_$ClaimMatchFromJson`, which this class does not use — the
  /// RPC's snake_case keys are mapped by hand below, with no codegen dependency).
  factory ClaimMatch.fromRpcJson(Map<String, dynamic> json) => ClaimMatch(
        patientId: json['patient_id'] as String,
        givenNameInitial: json['given_name_initial'] as String?,
        familyNameInitial: json['family_name_initial'] as String?,
        birthYear: json['birth_year'] as int?,
        cnicMasked: json['cnic_masked'] as String?,
      );
}

/// Which A4 leg / step the claim flow is currently on (drives the probe/redeem screens'
/// internal state machine).
enum ClaimStep {
  /// A4c: entering the CNIC to probe.
  probeEntry,

  /// A4c: showing the masked match + "Yes, this is me" / "No, not mine".
  probeMatch,

  /// A4c/A4b: the claim-code entry field is visible.
  codeEntry,

  /// A4b/A4c: the shared complete-missing-info step (post-correct-code).
  completeInfo,

  /// A4c: the audited ADMIN-REVIEW terminal (2nd wrong code / declined match).
  adminReview,

  /// A4d: the locked DF-29 "already registered" branch — no code field.
  alreadyClaimed,

  /// Terminal success (claimed + info completed).
  done,
}
