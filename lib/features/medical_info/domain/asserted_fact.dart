import 'package:freezed_annotation/freezed_annotation.dart';

part 'asserted_fact.freezed.dart';

/// Which of the two …0049 patient-asserted tables a fact lives in — the `kind`
/// discriminator emitted by `api_get_my_medical_info` (…0051). Drives the section
/// (allergy vs condition), the icon, and WHICH table the repository edits/deletes.
///
/// The blood-group fact is a [condition] row under `urn:wumi:clinical-fact`
/// (…0049), so it is an [AssertedFactKind.condition] with a `blood-group` code —
/// there is no separate blood-group kind.
enum AssertedFactKind { allergy, condition }

/// Who asserted the fact — mirrors the …0049 `asserter` CHECK
/// (`patient | practitioner`), the PAT-05 discriminator. A [practitioner] fact is
/// READ-ONLY to the patient (no edit/delete, only the provenance drill-down); a
/// [patient] fact is editable/deletable by the owner.
enum AsserterKind { patient, practitioner }

/// The fact's clinical lifecycle status — the UNION of the two …0049 tables'
/// `clinical_status` CHECK vocabularies (allergy: active/inactive/resolved;
/// condition: active/recurrence/relapse/inactive/remission/resolved). Closed
/// server vocabulary: an unrecognized non-null value throws in [fromWire].
enum ClinicalStatus {
  active,
  inactive,
  resolved,
  recurrence,
  relapse,
  remission,
}

/// The fact's verification status — the UNION of the two …0049 tables'
/// `verification_status` CHECK vocabularies. Closed server vocabulary: an
/// unrecognized non-null value throws in [fromWire].
enum VerificationStatus {
  unconfirmed,
  presumed,
  provisional,
  differential,
  confirmed,
  refuted,
  enteredInError,
}

/// The minimal provenance label carried on a PROVIDER-recorded fact (…0051) —
/// name/role/facility/visit-date ONLY, never the actor's contact info or PHI
/// (T-03-15). Any field may be null (e.g. a fact recorded outside a visit has no
/// facility/visit-date). Renders in the provider-fact drill-down (D3-16).
@freezed
abstract class FactProvenance with _$FactProvenance {
  const factory FactProvenance({
    String? recorderName,
    String? recorderRole,
    String? facilityName,
    DateTime? visitDate,
  }) = _FactProvenance;

  factory FactProvenance.fromJson(Map<String, dynamic> json) {
    return FactProvenance(
      recorderName: json['recorder_name'] as String?,
      recorderRole: json['recorder_role'] as String?,
      facilityName: json['facility_name'] as String?,
      visitDate: json['visit_date'] != null
          ? DateTime.parse(json['visit_date'] as String)
          : null,
    );
  }
}

/// A single allergy / condition / blood-group fact as returned by ONE element of
/// either layer of the `api_get_my_medical_info` jsonb object (…0051). Narratives
/// arrive PLAINTEXT (the RPC decrypts server-side via `authz.decrypt_phi`; the key
/// never leaves the Vault — T-03-13). The provider layer is READ-ONLY (PAT-05);
/// the added-by-you layer is editable by the owner.
@freezed
abstract class AssertedFact with _$AssertedFact {
  const AssertedFact._();

  const factory AssertedFact({
    /// Which …0049 table the fact lives in (`kind`).
    required AssertedFactKind kind,

    /// The source row's primary key (`id`) — the target of an edit/delete.
    required String id,

    /// The coded system|code|display of the fact (the FK-validated catalog pick).
    /// [codeSystem]/[codeCode] may be null for a legacy row that predates coding.
    String? codeSystem,
    String? codeCode,
    required String codeDisplay,

    /// The fact's clinical status (`clinical_status`). Null when the source row
    /// left it unset.
    ClinicalStatus? clinicalStatus,

    /// The fact's verification status (`verification_status`). Patient-asserted
    /// facts default `unconfirmed` (…0049); provider facts may be `confirmed`.
    VerificationStatus? verificationStatus,

    /// The server-decrypted free-text note (`note`), plaintext. Null when the
    /// source row carried no note.
    String? note,

    /// When the fact was recorded (`recorded_date`).
    DateTime? recordedDate,

    /// The visit the fact was recorded during (`source_encounter_id`), if any —
    /// the link-to-source-visit the provider drill-down surfaces (D3-16).
    String? sourceEncounterId,

    /// Who asserted the fact (`asserter`) — the PAT-05 discriminator.
    required AsserterKind asserter,

    /// The minimal provenance label — present ONLY on a provider-recorded fact
    /// (…0051 emits `provenance: null` for patient rows).
    FactProvenance? provenance,
  }) = _AssertedFact;

  /// True iff the patient may edit/delete this fact — i.e. they asserted it
  /// (PAT-05: a provider-recorded fact is read-only, only a provenance drill-down).
  bool get isEditable => asserter == AsserterKind.patient;

  /// Parses ONE element of either `api_get_my_medical_info` layer (…0051).
  ///
  /// Tolerance policy (WR-07, mirrors `ConsentGrant.fromJson`): a legitimately
  /// ABSENT (null) field gets a safe default/null, but an unrecognized NON-NULL
  /// value in a CLOSED server vocabulary (`kind`, `asserter`, `clinical_status`,
  /// `verification_status`) throws a [StateError] — silently mis-classifying a
  /// clinician fact as patient-editable (or dropping a status behind the wrong
  /// chip) would mask a real server/client contract drift. It fails loudly.
  factory AssertedFact.fromJson(Map<String, dynamic> json) {
    return AssertedFact(
      kind: _kindFromWire(json['kind'] as String?),
      id: json['id'] as String,
      codeSystem: json['code_system'] as String?,
      codeCode: json['code_code'] as String?,
      codeDisplay: (json['code_display'] as String?) ?? '',
      clinicalStatus: _clinicalStatusFromWire(json['clinical_status'] as String?),
      verificationStatus:
          _verificationStatusFromWire(json['verification_status'] as String?),
      note: json['note'] as String?,
      recordedDate: json['recorded_date'] != null
          ? DateTime.parse(json['recorded_date'] as String)
          : null,
      sourceEncounterId: json['source_encounter_id'] as String?,
      asserter: _asserterFromWire(json['asserter'] as String?),
      provenance: json['provenance'] != null
          ? FactProvenance.fromJson(
              (json['provenance'] as Map).cast<String, dynamic>())
          : null,
    );
  }

  static AssertedFactKind _kindFromWire(String? wire) => switch (wire) {
        'allergy' => AssertedFactKind.allergy,
        'condition' => AssertedFactKind.condition,
        // Absent → allergy (the historical default); an unrecognized non-null
        // value is real contract drift → fail loudly.
        null => AssertedFactKind.allergy,
        _ => throw StateError(
            'Unrecognized api_get_my_medical_info kind wire value: "$wire"',
          ),
      };

  static AsserterKind _asserterFromWire(String? wire) => switch (wire) {
        'patient' => AsserterKind.patient,
        'practitioner' => AsserterKind.practitioner,
        // Absent → practitioner (the SAFE default: read-only, never accidentally
        // editable); an unrecognized non-null value fails loudly.
        null => AsserterKind.practitioner,
        _ => throw StateError(
            'Unrecognized allergy_intolerances.asserter wire value: "$wire"',
          ),
      };

  static ClinicalStatus? _clinicalStatusFromWire(String? wire) => switch (wire) {
        'active' => ClinicalStatus.active,
        'inactive' => ClinicalStatus.inactive,
        'resolved' => ClinicalStatus.resolved,
        'recurrence' => ClinicalStatus.recurrence,
        'relapse' => ClinicalStatus.relapse,
        'remission' => ClinicalStatus.remission,
        null => null,
        _ => throw StateError(
            'Unrecognized clinical_status wire value: "$wire"',
          ),
      };

  static VerificationStatus? _verificationStatusFromWire(String? wire) =>
      switch (wire) {
        'unconfirmed' => VerificationStatus.unconfirmed,
        'presumed' => VerificationStatus.presumed,
        'provisional' => VerificationStatus.provisional,
        'differential' => VerificationStatus.differential,
        'confirmed' => VerificationStatus.confirmed,
        'refuted' => VerificationStatus.refuted,
        'entered-in-error' => VerificationStatus.enteredInError,
        null => null,
        _ => throw StateError(
            'Unrecognized verification_status wire value: "$wire"',
          ),
      };

  /// The wire string for a [ClinicalStatus] (the value written back on an
  /// add/update). Kept beside [_clinicalStatusFromWire] so the round-trip never
  /// drifts.
  static String clinicalStatusToWire(ClinicalStatus status) => switch (status) {
        ClinicalStatus.active => 'active',
        ClinicalStatus.inactive => 'inactive',
        ClinicalStatus.resolved => 'resolved',
        ClinicalStatus.recurrence => 'recurrence',
        ClinicalStatus.relapse => 'relapse',
        ClinicalStatus.remission => 'remission',
      };
}
