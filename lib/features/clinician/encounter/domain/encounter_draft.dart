import 'consultation_document.dart';

// The in-memory + serializable state of the encounter documentation form
// (ENC-02). Plain immutable DTOs with copyWith/toJson/fromJson — the established
// codebase precedent for typed models that also serialize (04-03 `clinician_summary`,
// `patient_lookup_result`), chosen over @freezed because the encrypted local draft
// store (Task 3) round-trips these through JSON and Freezed 3.x's json delegation is
// fragile without a .g.dart part (04-03 decision #3).

/// The encounter lifecycle chip state (04-UI-SPEC §Color): draft (in-progress,
/// editable) → finalized (finished, read-only) → amended (post-finalize addendum).
enum EncounterLifecycle { draft, finalized, amended }

/// The four coded encounter classes (D4-14, HL7 v3 ActEncounterCode subset).
/// The wire value is what `api_save_encounter` stores; the display label is
/// resolved from l10n in the UI (never hard-coded there).
abstract final class EncounterClassCodes {
  static const String outpatient = 'AMB';
  static const String emergency = 'EMER';
  static const String inpatient = 'IMP';
  static const String telehealth = 'VR';

  /// The ordered set the visit-type chips render.
  static const List<String> all = [
    outpatient,
    emergency,
    inpatient,
    telehealth,
  ];
}

/// One diagnosis on the encounter — either a fully-coded ICD-10 pick
/// ([codeSystem] + [codeCode] both set) or the free-text fallback ([codeCode]
/// null + a [note]). Mirrors the server `encounter_diagnoses` coded-XOR-free CHECK.
class EncounterDiagnosis {
  const EncounterDiagnosis({
    this.codeSystem,
    this.codeCode,
    required this.display,
    this.note,
  });

  /// The FHIR CodeSystem URI (e.g. ICD-10) — null for the free-text fallback.
  final String? codeSystem;

  /// The code within [codeSystem] — null for the free-text fallback.
  final String? codeCode;

  /// The human-readable label shown on the removable chip (the code display for
  /// a coded pick, or the typed text for a free-text fallback).
  final String display;

  /// Free-text note (carried for the fallback; the substance of an uncatalogued dx).
  final String? note;

  /// True iff this is a validated coded pick (both code columns present).
  bool get isCoded => codeSystem != null && codeCode != null;

  Map<String, dynamic> toJson() => {
    'code_system': codeSystem,
    'code_code': codeCode,
    'display': display,
    'note': note,
  };

  factory EncounterDiagnosis.fromJson(Map<String, dynamic> json) =>
      EncounterDiagnosis(
        codeSystem: json['code_system'] as String?,
        codeCode: json['code_code'] as String?,
        display: (json['display'] as String?) ?? '',
        note: json['note'] as String?,
      );
}

/// One vital-sign entry — a LOINC-coded numeric observation with an optional
/// normal band (from `public.reference_ranges`) for the out-of-range chip.
class VitalEntry {
  const VitalEntry({
    required this.loincCode,
    required this.label,
    required this.unit,
    this.value,
    this.normalLow,
    this.normalHigh,
  });

  final String loincCode;
  final String label;
  final String unit;
  final double? value;

  /// Inclusive normal-band bounds (null when the metric is trend-only, e.g.
  /// weight/height, or the band is unknown).
  final double? normalLow;
  final double? normalHigh;

  /// True when a value is entered and falls outside a known normal band — drives
  /// the D3-33 status chip (color + icon + text).
  bool get isOutOfRange =>
      value != null &&
      ((normalLow != null && value! < normalLow!) ||
          (normalHigh != null && value! > normalHigh!));

  VitalEntry copyWith({double? value, double? normalLow, double? normalHigh}) =>
      VitalEntry(
        loincCode: loincCode,
        label: label,
        unit: unit,
        value: value ?? this.value,
        normalLow: normalLow ?? this.normalLow,
        normalHigh: normalHigh ?? this.normalHigh,
      );

  /// Clears the entered value (a copyWith cannot set value back to null).
  VitalEntry cleared() => VitalEntry(
    loincCode: loincCode,
    label: label,
    unit: unit,
    normalLow: normalLow,
    normalHigh: normalHigh,
  );

  Map<String, dynamic> toJson() => {
    'loinc_code': loincCode,
    'label': label,
    'unit': unit,
    'value': value,
    'normal_low': normalLow,
    'normal_high': normalHigh,
  };

  factory VitalEntry.fromJson(Map<String, dynamic> json) => VitalEntry(
    loincCode: (json['loinc_code'] as String?) ?? '',
    label: (json['label'] as String?) ?? '',
    unit: (json['unit'] as String?) ?? '',
    value: (json['value'] as num?)?.toDouble(),
    normalLow: (json['normal_low'] as num?)?.toDouble(),
    normalHigh: (json['normal_high'] as num?)?.toDouble(),
  );
}

/// The full editable state of one encounter form + everything the encrypted
/// local draft store persists (Task 3).
class EncounterDraft {
  const EncounterDraft({
    this.encounterId,
    required this.patientId,
    required this.organizationId,
    this.patientName,
    this.classCode = EncounterClassCodes.outpatient,
    this.reason,
    this.note,
    this.assessment,
    this.consultation,
    this.submissionKey,
    this.diagnoses = const [],
    this.vitals = const [],
    this.lifecycle = EncounterLifecycle.draft,
    this.lastSavedAt,
    this.updatedAt,
  });

  /// The server encounter id — null until the first save creates the row.
  final String? encounterId;
  final String patientId;
  final String organizationId;
  final String? patientName;

  /// The coded class wire value (AMB/EMER/IMP/VR).
  final String classCode;

  final String? reason;
  final String? note;
  final String? assessment;
  final ConsultationDocument? consultation;

  /// Stable across retries of a structured signing request.
  final String? submissionKey;

  final List<EncounterDiagnosis> diagnoses;
  final List<VitalEntry> vitals;

  final EncounterLifecycle lifecycle;

  /// When the last successful local auto-save happened (for the "Draft saved"
  /// line). Null before the first save.
  final DateTime? lastSavedAt;

  /// Server `encounters.updated_at` ISO timestamp for G-65 optimistic locking.
  final String? updatedAt;

  bool get isReadOnly => lifecycle != EncounterLifecycle.draft;

  EncounterDraft copyWith({
    String? encounterId,
    String? patientName,
    String? classCode,
    String? reason,
    String? note,
    String? assessment,
    ConsultationDocument? consultation,
    String? submissionKey,
    List<EncounterDiagnosis>? diagnoses,
    List<VitalEntry>? vitals,
    EncounterLifecycle? lifecycle,
    DateTime? lastSavedAt,
    String? updatedAt,
  }) => EncounterDraft(
    encounterId: encounterId ?? this.encounterId,
    patientId: patientId,
    organizationId: organizationId,
    patientName: patientName ?? this.patientName,
    classCode: classCode ?? this.classCode,
    reason: reason ?? this.reason,
    note: note ?? this.note,
    assessment: assessment ?? this.assessment,
    consultation: consultation ?? this.consultation,
    submissionKey: submissionKey ?? this.submissionKey,
    diagnoses: diagnoses ?? this.diagnoses,
    vitals: vitals ?? this.vitals,
    lifecycle: lifecycle ?? this.lifecycle,
    lastSavedAt: lastSavedAt ?? this.lastSavedAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, dynamic> toJson() => {
    'encounter_id': encounterId,
    'patient_id': patientId,
    'organization_id': organizationId,
    'patient_name': patientName,
    'class_code': classCode,
    'reason': reason,
    'note': note,
    'assessment': assessment,
    if (consultation != null) 'consultation': consultation!.toJson(),
    if (submissionKey != null) 'submission_key': submissionKey,
    'diagnoses': diagnoses.map((d) => d.toJson()).toList(),
    'vitals': vitals.map((v) => v.toJson()).toList(),
    'lifecycle': lifecycle.name,
    'last_saved_at': lastSavedAt?.toIso8601String(),
    'updated_at': updatedAt,
  };

  factory EncounterDraft.fromJson(Map<String, dynamic> json) => EncounterDraft(
    encounterId: json['encounter_id'] as String?,
    patientId: (json['patient_id'] as String?) ?? '',
    organizationId: (json['organization_id'] as String?) ?? '',
    patientName: json['patient_name'] as String?,
    classCode:
        (json['class_code'] as String?) ?? EncounterClassCodes.outpatient,
    reason: json['reason'] as String?,
    note: json['note'] as String?,
    assessment: json['assessment'] as String?,
    consultation: json['consultation'] == null
        ? null
        : ConsultationDocument.fromJson(
            json['consultation'] as Map<String, dynamic>,
          ),
    submissionKey: json['submission_key'] as String?,
    diagnoses: (json['diagnoses'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>()
        .map(EncounterDiagnosis.fromJson)
        .toList(),
    vitals: (json['vitals'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>()
        .map(VitalEntry.fromJson)
        .toList(),
    lifecycle: EncounterLifecycle.values.firstWhere(
      (e) => e.name == json['lifecycle'],
      orElse: () => EncounterLifecycle.draft,
    ),
    lastSavedAt: json['last_saved_at'] == null
        ? null
        : DateTime.tryParse(json['last_saved_at'] as String),
    updatedAt: json['updated_at'] as String?,
  );
}
