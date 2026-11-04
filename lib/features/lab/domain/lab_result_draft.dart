import '../../clinician/orders/domain/service_order.dart' show OrderPriority;

/// The FIVE FHIR value types a lab result line can carry (D5-07) — mirrors the
/// `observations.value_type` discriminator (…0033) + the `p_value_type` wire the
/// …0082 upsert accepts (`quantity | codeable | string | boolean | integer`).
enum LabValueType {
  quantity('quantity'),
  codeable('codeable'),
  string('string'),
  boolean('boolean'),
  integer('integer');

  const LabValueType(this.wire);

  /// The value passed to `api_upsert_result_observation(p_value_type => …)`.
  final String wire;

  static LabValueType fromWire(String? wire) => values.firstWhere(
        (t) => t.wire == wire,
        orElse: () => LabValueType.quantity,
      );
}

/// The auto-flag chip a result maps to (§2.6 clinical-status tokens) — the CLIENT
/// mirror of the server interpretation compute. `none` = not yet interpreted (the
/// `pending` chip). `low`/`high`/`abnormal` all render `labAbnormal`; `critical`
/// renders `labCritical`; `normal` renders `labNormal`.
enum LabFlag { none, normal, low, high, abnormal, critical }

/// Mirrors the SERVER auto-interpretation path (…0082/…0089 §Interpretation
/// compute): a `quantity` value with a numeric range (one- OR two-sided) and
/// MATCHING units → `'L'` / `'H'` / `'N'`. A **one-sided range is a COMPLETE
/// clinical range** — many analytes are upper-bound-only (triglycerides <150,
/// LDL <100, cholesterol <200, CRP <5) or lower-bound-only (HDL ≥40) — so only
/// AT LEAST ONE bound is required. A non-quantity type, NO bound at all, or a
/// **unit mismatch** (`rangeUnit != valueUnit`) SHORT-CIRCUITS to `null` (no
/// auto-flag) — the the footguns checklist unit guard (D5-11: one analyte, one unit
/// convention). The lab then flags manually. Pure function → directly testable.
String? autoInterpretation({
  required LabValueType valueType,
  num? value,
  num? rangeLow,
  num? rangeHigh,
  String? valueUnit,
  String? rangeUnit,
}) {
  final hasBound = rangeLow != null || rangeHigh != null;
  final unitOk = valueType == LabValueType.quantity &&
      value != null &&
      hasBound &&
      rangeUnit != null &&
      valueUnit != null &&
      rangeUnit == valueUnit;
  if (!unitOk) return null; // short-circuit — no auto-flag (unit mismatch / no bound / non-quantity)
  if (rangeHigh != null && value > rangeHigh) return 'H';
  if (rangeLow != null && value < rangeLow) return 'L';
  return 'N';
}

/// Maps a FHIR interpretation code → its [LabFlag] chip using the ONE canonical
/// critical marker (C11, identical to …0082/…0085): a result renders
/// [LabFlag.critical] ONLY when `interpretation IN ('LL','HH')` **OR**
/// (`overridden AND interpretation == 'A'`) — a bare, non-overridden `'A'` is
/// abnormal, NOT critical. `null` → [LabFlag.none] (pending).
LabFlag interpretationToFlag(String? interpretation, {required bool overridden}) {
  switch (interpretation) {
    case 'LL':
    case 'HH':
      return LabFlag.critical;
    case 'A':
      return overridden ? LabFlag.critical : LabFlag.abnormal; // C11 — bare 'A' is never critical
    case 'H':
      return LabFlag.high;
    case 'L':
      return LabFlag.low;
    case 'N':
      return LabFlag.normal;
    default:
      return LabFlag.none;
  }
}

/// A permissible coded answer for a `value_type='codeable'` analyte (C15) — queried
/// from `analyte_value_sets` for that analyte's LOINC (NEVER a hardcoded list). e.g.
/// HBsAg (5195-3) / HCV-Ab (16128-1) → Reactive / Non-reactive.
class CodedAnswer {
  const CodedAnswer({
    required this.system,
    required this.code,
    required this.display,
  });

  final String system;
  final String code;
  final String display;

  /// Defensive parse of one `analyte_value_sets` row (an absent display falls back
  /// to the code so a dropdown option is never blank).
  factory CodedAnswer.fromValueSetRow(Map<String, dynamic> json) => CodedAnswer(
        system: json['answer_system'] as String? ?? '',
        code: json['answer_code'] as String? ?? '',
        display: (json['answer_display'] as String?)?.trim().isNotEmpty == true
            ? json['answer_display'] as String
            : (json['answer_code'] as String? ?? ''),
      );

  @override
  bool operator ==(Object other) =>
      other is CodedAnswer &&
      other.system == system &&
      other.code == code;

  @override
  int get hashCode => Object.hash(system, code);
}

/// One analyte result line in the dense grid — a plain-immutable DTO (NOT `@freezed`
/// — the Freezed-3 manual-fromJson delegation trap, RESEARCH L116; Shared Pattern J).
/// Carries the analyte LOINC + its typed value + confirmed unit + per-observation
/// reference range (D5-08) + the interpretation (+ overridden marker, D5-09) + the
/// per-analyte note (C12) + the coded-answer options (C15) + the server observation
/// id once first upserted (so a correction can [amend] it, D5-18).
///
/// Value updates go through the targeted `with*` methods (NOT a nullable `copyWith`)
/// so a field can be CLEARED unambiguously (an empty numeric field ⇒ `valueQuantity`
/// null), matching the draftable-form neighborhood.
class AnalyteRow {
  const AnalyteRow({
    required this.codeSystem,
    required this.codeCode,
    required this.display,
    this.valueType = LabValueType.quantity,
    this.valueQuantity,
    this.valueString,
    this.valueBoolean,
    this.valueInteger,
    this.valueCodeableSystem,
    this.valueCodeableCode,
    this.valueCodeableDisplay,
    this.unit,
    this.rangeLow,
    this.rangeHigh,
    this.rangeUnit,
    this.interpretation,
    this.interpretationOverridden = false,
    this.note,
    this.codedOptions = const [],
    this.observationId,
  });

  /// The analyte LOINC (system + code) — the upsert key with the report (…0082).
  final String codeSystem;
  final String codeCode;

  /// The human-readable analyte label (resolved from `public.codes`; falls back to
  /// the raw code — never blank, mirroring [testLabel] elsewhere).
  final String display;

  final LabValueType valueType;

  // ── The five typed value slots (only the [valueType]'s slot is meaningful) ──
  final num? valueQuantity;
  final String? valueString;
  final bool? valueBoolean;
  final int? valueInteger;
  final String? valueCodeableSystem;
  final String? valueCodeableCode;
  final String? valueCodeableDisplay;

  /// The confirmed unit stored per observation (D5-11); prefilled from the panel's
  /// `default_unit`, editable.
  final String? unit;

  /// The lab-confirmed reference band stored per observation (D5-08); prefilled from
  /// `analyte_reference_catalog`, editable.
  final num? rangeLow;
  final num? rangeHigh;
  final String? rangeUnit;

  /// The FHIR interpretation code (N/L/H/LL/HH/A) — auto-computed for a unit-matched
  /// quantity, or a manual override; null until interpreted.
  final String? interpretation;

  /// True iff the lab manually overrode the interpretation (D5-09) — feeds the C11
  /// canonical critical marker (`overridden AND 'A'` ⇒ critical).
  final bool interpretationOverridden;

  /// The optional per-analyte note (C12), written through `p_note`.
  final String? note;

  /// The permissible coded answers (C15) — non-empty only for a `codeable` analyte.
  final List<CodedAnswer> codedOptions;

  /// The server observation id, set after the first upsert (enables [amend], D5-18).
  final String? observationId;

  /// True iff this row carries a real value for its [valueType] — the SAME predicate
  /// the server publish gate uses (…0085 C8: `boolean=false` IS a value; a blank
  /// string is not). Drives the "N of M values" count + the publish gate.
  bool get hasValue => switch (valueType) {
        LabValueType.quantity => valueQuantity != null,
        LabValueType.integer => valueInteger != null,
        LabValueType.boolean => valueBoolean != null,
        LabValueType.codeable =>
          valueCodeableCode != null && valueCodeableCode!.isNotEmpty,
        LabValueType.string =>
          valueString != null && valueString!.trim().isNotEmpty,
      };

  /// The client auto-flag chip (the canonical C11 marker over [interpretation]).
  LabFlag get flag =>
      interpretationToFlag(interpretation, overridden: interpretationOverridden);

  /// The stable identity of a row in the grid (the analyte LOINC).
  String get key => '$codeSystem|$codeCode';

  /// Recomputes the AUTO interpretation from the current value+range (unit-guarded,
  /// D5-11) — used for the live preview when a quantity value/range/unit changes. A
  /// MANUAL override is preserved (never silently recomputed). Non-quantity types
  /// and unit mismatches leave the flag as-is (null ⇒ pending).
  AnalyteRow withAutoInterpretation() {
    if (interpretationOverridden) return this; // a manual override wins (never auto-clobbered)
    final interp = autoInterpretation(
      valueType: valueType,
      value: valueQuantity,
      rangeLow: rangeLow,
      rangeHigh: rangeHigh,
      valueUnit: unit,
      rangeUnit: rangeUnit,
    );
    return _copy(interpretation: interp, clearInterpretation: interp == null);
  }

  AnalyteRow withValueType(LabValueType type) => AnalyteRow(
        // Switching the type CLEARS every value slot + interpretation (a fresh line).
        codeSystem: codeSystem,
        codeCode: codeCode,
        display: display,
        valueType: type,
        unit: unit,
        rangeLow: rangeLow,
        rangeHigh: rangeHigh,
        rangeUnit: rangeUnit,
        note: note,
        codedOptions: codedOptions,
        observationId: observationId,
      );

  AnalyteRow withQuantity(num? value) =>
      _copy(valueQuantity: value, clearValueQuantity: value == null)
          .withAutoInterpretation();

  AnalyteRow withInteger(int? value) =>
      _copy(valueInteger: value, clearValueInteger: value == null);

  AnalyteRow withStringValue(String? value) => _copy(
      valueString: value,
      clearValueString: value == null || value.trim().isEmpty);

  AnalyteRow withBoolean(bool? value) =>
      _copy(valueBoolean: value, clearValueBoolean: value == null);

  AnalyteRow withCoded(CodedAnswer? answer) => _copy(
        valueCodeableSystem: answer?.system,
        valueCodeableCode: answer?.code,
        valueCodeableDisplay: answer?.display,
        clearCoded: answer == null,
      );

  AnalyteRow withUnit(String? value) =>
      _copy(unit: value, clearUnit: value == null || value.isEmpty)
          .withAutoInterpretation();

  AnalyteRow withRange({num? low, num? high, String? unit}) => _copy(
        rangeLow: low,
        clearRangeLow: low == null,
        rangeHigh: high,
        clearRangeHigh: high == null,
        rangeUnit: unit,
        clearRangeUnit: unit == null || unit.isEmpty,
      ).withAutoInterpretation();

  /// Applies a MANUAL interpretation override (D5-09) — the chosen FHIR code with
  /// `overridden = true` (so the C11 marker treats an overridden `'A'` as critical).
  AnalyteRow withOverride(String? interpretation) => _copy(
        interpretation: interpretation,
        clearInterpretation: interpretation == null,
        interpretationOverridden: interpretation != null,
      );

  AnalyteRow withNote(String? value) =>
      _copy(note: value, clearNote: value == null || value.trim().isEmpty);

  AnalyteRow withObservationId(String? id) => _copy(observationId: id);

  /// The internal nullable copy (with explicit clear flags so a field can be reset).
  AnalyteRow _copy({
    LabValueType? valueType,
    num? valueQuantity,
    bool clearValueQuantity = false,
    String? valueString,
    bool clearValueString = false,
    bool? valueBoolean,
    bool clearValueBoolean = false,
    int? valueInteger,
    bool clearValueInteger = false,
    String? valueCodeableSystem,
    String? valueCodeableCode,
    String? valueCodeableDisplay,
    bool clearCoded = false,
    String? unit,
    bool clearUnit = false,
    num? rangeLow,
    bool clearRangeLow = false,
    num? rangeHigh,
    bool clearRangeHigh = false,
    String? rangeUnit,
    bool clearRangeUnit = false,
    String? interpretation,
    bool clearInterpretation = false,
    bool? interpretationOverridden,
    String? note,
    bool clearNote = false,
    String? observationId,
  }) =>
      AnalyteRow(
        codeSystem: codeSystem,
        codeCode: codeCode,
        display: display,
        valueType: valueType ?? this.valueType,
        valueQuantity:
            clearValueQuantity ? null : (valueQuantity ?? this.valueQuantity),
        valueString:
            clearValueString ? null : (valueString ?? this.valueString),
        valueBoolean:
            clearValueBoolean ? null : (valueBoolean ?? this.valueBoolean),
        valueInteger:
            clearValueInteger ? null : (valueInteger ?? this.valueInteger),
        valueCodeableSystem: clearCoded
            ? null
            : (valueCodeableSystem ?? this.valueCodeableSystem),
        valueCodeableCode:
            clearCoded ? null : (valueCodeableCode ?? this.valueCodeableCode),
        valueCodeableDisplay: clearCoded
            ? null
            : (valueCodeableDisplay ?? this.valueCodeableDisplay),
        unit: clearUnit ? null : (unit ?? this.unit),
        rangeLow: clearRangeLow ? null : (rangeLow ?? this.rangeLow),
        rangeHigh: clearRangeHigh ? null : (rangeHigh ?? this.rangeHigh),
        rangeUnit: clearRangeUnit ? null : (rangeUnit ?? this.rangeUnit),
        interpretation:
            clearInterpretation ? null : (interpretation ?? this.interpretation),
        interpretationOverridden:
            interpretationOverridden ?? this.interpretationOverridden,
        note: clearNote ? null : (note ?? this.note),
        codedOptions: codedOptions,
        observationId: observationId ?? this.observationId,
      );

  /// Seeds a fresh row from a `panel_components` component (+ its resolved display +
  /// prefilled range + coded options). The default value type is `codeable` when the
  /// analyte has coded answers (C15), else `quantity` (D5-07 default).
  factory AnalyteRow.seed({
    required String system,
    required String code,
    required String display,
    String? defaultUnit,
    num? rangeLow,
    num? rangeHigh,
    String? rangeUnit,
    List<CodedAnswer> codedOptions = const [],
  }) =>
      AnalyteRow(
        codeSystem: system,
        codeCode: code,
        display: display,
        valueType:
            codedOptions.isNotEmpty ? LabValueType.codeable : LabValueType.quantity,
        unit: defaultUnit,
        rangeLow: rangeLow,
        rangeHigh: rangeHigh,
        rangeUnit: rangeUnit ?? defaultUnit,
        codedOptions: codedOptions,
      );
}

/// The minimal specimen metadata (D5-12) — collected date/time · type · optional
/// note. Written through `api_get_or_create_lab_diagnostic_report` (the note is
/// encrypted server-side to `specimen_note_cipher`, C12).
class LabSpecimen {
  const LabSpecimen({this.collectedAt, this.specimenType, this.note});

  final DateTime? collectedAt;
  final String? specimenType;
  final String? note;

  LabSpecimen copyWith({
    DateTime? collectedAt,
    bool clearCollectedAt = false,
    String? specimenType,
    bool clearSpecimenType = false,
    String? note,
    bool clearNote = false,
  }) =>
      LabSpecimen(
        collectedAt: clearCollectedAt ? null : (collectedAt ?? this.collectedAt),
        specimenType:
            clearSpecimenType ? null : (specimenType ?? this.specimenType),
        note: clearNote ? null : (note ?? this.note),
      );
}

/// One attached report file (dual-linked report+encounter server-side, D5-22). A
/// plain-immutable DTO with a defensive [fromSaved] factory.
class LabAttachment {
  const LabAttachment({
    required this.id,
    required this.fileName,
    this.mime,
    this.sizeBytes,
  });

  final String id;
  final String fileName;
  final String? mime;
  final int? sizeBytes;

  factory LabAttachment.fromSaved({
    required String id,
    required String fileName,
    String? mime,
    int? sizeBytes,
  }) =>
      LabAttachment(
          id: id, fileName: fileName, mime: mime, sizeBytes: sizeBytes);
}

/// The draftable result-entry model (LAB-03, Locked Composition ③) — a plain
/// immutable class assembled by [LabResultRepository.loadDraft] from the audited
/// order-detail read + the get-or-create draft report (C4) + the panel component
/// seed + the coded value sets (C15). Holds the order/demographics header, the
/// analyte grid, the specimen, and the attachment list. `saveError` carries the last
/// transient autosave failure the screen surfaces (the entered values are kept).
class LabResultDraft {
  const LabResultDraft({
    required this.orderId,
    required this.diagnosticReportId,
    required this.serviceRequestId,
    required this.testLabel,
    this.panelSystem,
    this.panelCode,
    this.priority = OrderPriority.routine,
    this.patientAppId,
    this.patientAge,
    this.patientSex,
    this.reason,
    this.rows = const [],
    this.attachments = const [],
    this.specimen = const LabSpecimen(),
    this.saveError,
  });

  /// The order (`service_requests.id`) this report resolves — the route `:id`.
  final String orderId;

  /// The lab-owned draft report id resolved FIRST via
  /// `api_get_or_create_lab_diagnostic_report` (C4) — every upsert/attach/publish
  /// keys off it.
  final String diagnosticReportId;

  /// The order id passed to the write RPCs (identical to [orderId]; kept explicit so
  /// the repository never re-derives it).
  final String serviceRequestId;

  /// The panel/test label for the header (LOINC display, else the raw code).
  final String testLabel;

  /// The ordered panel LOINC (drives the `panel_components` seed).
  final String? panelSystem;
  final String? panelCode;

  final OrderPriority priority;
  final String? patientAppId;
  final int? patientAge;
  final String? patientSex;

  /// The decrypted clinical reason (🔓, from the audited order-detail read).
  final String? reason;

  final List<AnalyteRow> rows;
  final List<LabAttachment> attachments;
  final LabSpecimen specimen;

  /// The last transient autosave error (null on success) — surfaced as a SnackBar;
  /// the entered draft is always kept.
  final String? saveError;

  /// The number of analyte rows carrying a real value (the "N of M values" count).
  int get valuedCount => rows.where((r) => r.hasValue).length;

  /// True iff the publish gate is satisfied client-side — ≥1 typed value OR ≥1
  /// current attachment (mirrors the server C8 gate, …0085; the DB re-checks).
  bool get canPublish => valuedCount > 0 || attachments.isNotEmpty;

  LabResultDraft copyWith({
    List<AnalyteRow>? rows,
    List<LabAttachment>? attachments,
    LabSpecimen? specimen,
    String? saveError,
    bool clearSaveError = false,
  }) =>
      LabResultDraft(
        orderId: orderId,
        diagnosticReportId: diagnosticReportId,
        serviceRequestId: serviceRequestId,
        testLabel: testLabel,
        panelSystem: panelSystem,
        panelCode: panelCode,
        priority: priority,
        patientAppId: patientAppId,
        patientAge: patientAge,
        patientSex: patientSex,
        reason: reason,
        rows: rows ?? this.rows,
        attachments: attachments ?? this.attachments,
        specimen: specimen ?? this.specimen,
        saveError: clearSaveError ? null : (saveError ?? this.saveError),
      );

  /// Replaces the row with [row]'s key (identity-stable in-place update).
  LabResultDraft replaceRow(AnalyteRow row) => copyWith(
        rows: rows.map((r) => r.key == row.key ? row : r).toList(growable: false),
        clearSaveError: true,
      );

  /// The row for [key], or null.
  AnalyteRow? rowFor(String key) {
    for (final r in rows) {
      if (r.key == key) return r;
    }
    return null;
  }
}
