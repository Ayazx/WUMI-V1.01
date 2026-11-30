import '../../../timeline/domain/timeline_entry.dart';

/// The full ENC-03 point-of-care projection returned by
/// `public.api_get_clinician_summary` (migration …0059) — the audited cross-actor
/// read a clinician opens after the treatment bootstrap.
///
/// It carries the FOUR safety-summary groups the header flags (allergies HIGHEST,
/// then active problems / current meds / recent results), the denser
/// cross-facility [timeline] feed (REUSING the Phase-3 [TimelineEntry] model, not a
/// duplicate), and the [access] flags that drive the quiet "Restricted — request
/// access" state for a non-consented category. Every group is already
/// consent-scoped, Private-facility-scoped, and vault-excluded server-side.
///
/// Plain immutable classes with defensive `fromJson` (mirrors [TreatmentOpen] /
/// [RegisterResult] in `patient_lookup_result.dart`) — an absent group is an empty
/// list (never a crash) so a partial projection renders gracefully.
class ClinicianSummary {
  const ClinicianSummary({
    this.allergies = const [],
    this.activeProblems = const [],
    this.currentMedications = const [],
    this.recentResults = const [],
    this.timeline = const [],
    required this.access,
  });

  final List<SummaryCodedFact> allergies;
  final List<SummaryCodedFact> activeProblems;
  final List<SummaryMedication> currentMedications;
  final List<SummaryResult> recentResults;
  final List<TimelineEntry> timeline;
  final SummaryAccess access;

  /// True iff nothing at all is visible (all four groups + the timeline empty) —
  /// drives the timeline empty state ("No records at any facility yet …").
  bool get isEmpty =>
      allergies.isEmpty &&
      activeProblems.isEmpty &&
      currentMedications.isEmpty &&
      recentResults.isEmpty &&
      timeline.isEmpty;

  factory ClinicianSummary.fromJson(Map<String, dynamic> json) {
    final summary =
        (json['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ClinicianSummary(
      allergies: _facts(summary['allergies']),
      activeProblems: _facts(summary['active_problems']),
      currentMedications: _meds(summary['current_medications']),
      recentResults: _results(summary['recent_results']),
      timeline: _timeline(json['timeline']),
      access: SummaryAccess.fromJson(
          (json['access'] as Map?)?.cast<String, dynamic>() ?? const {}),
    );
  }

  static List<SummaryCodedFact> _facts(dynamic v) => v is! List
      ? const []
      : v
          .map((e) => SummaryCodedFact.fromJson((e as Map).cast<String, dynamic>()))
          .toList(growable: false);

  static List<SummaryMedication> _meds(dynamic v) => v is! List
      ? const []
      : v
          .map((e) => SummaryMedication.fromJson((e as Map).cast<String, dynamic>()))
          .toList(growable: false);

  static List<SummaryResult> _results(dynamic v) => v is! List
      ? const []
      : v
          .map((e) => SummaryResult.fromJson((e as Map).cast<String, dynamic>()))
          .toList(growable: false);

  static List<TimelineEntry> _timeline(dynamic v) => v is! List
      ? const []
      : v
          .map((e) => TimelineEntry.fromJson((e as Map).cast<String, dynamic>()))
          .toList(growable: false);
}

/// A coded clinical fact — an ALLERGY or an ACTIVE PROBLEM (condition) — as
/// projected by the summary. The free-text note is NOT decrypted by the summary
/// (the substance of a CODED fact is [codeDisplay]; the full note lives behind the
/// per-item detail in a later plan), so a rare "other / not listed" free-note fact
/// carries a null [codeDisplay] and the UI shows an honest fallback label.
class SummaryCodedFact {
  const SummaryCodedFact({
    required this.id,
    this.codeSystem,
    this.codeCode,
    this.codeDisplay,
    this.clinicalStatus,
    this.verificationStatus,
    this.asserter,
    this.recordedDate,
  });

  final String id;
  final String? codeSystem;
  final String? codeCode;
  final String? codeDisplay;
  final String? clinicalStatus;
  final String? verificationStatus;
  final String? asserter;
  final DateTime? recordedDate;

  /// Provider-confirmed (vs a patient-asserted / provisional fact) — the
  /// `verified`/`help` chip discriminator (never color-only).
  bool get isConfirmed => verificationStatus == 'confirmed';

  /// Patient-asserted (the patient's own declaration) vs practitioner-recorded.
  bool get isPatientAsserted => asserter == 'patient';

  factory SummaryCodedFact.fromJson(Map<String, dynamic> json) => SummaryCodedFact(
        id: (json['id'] as String?) ?? '',
        codeSystem: json['code_system'] as String?,
        codeCode: json['code_code'] as String?,
        codeDisplay: json['code_display'] as String?,
        clinicalStatus: json['clinical_status'] as String?,
        verificationStatus: json['verification_status'] as String?,
        asserter: json['asserter'] as String?,
        recordedDate: _parseTs(json['recorded_date']),
      );
}

/// An active medication_request (current meds).
class SummaryMedication {
  const SummaryMedication({
    required this.id,
    this.codeSystem,
    this.codeCode,
    this.display,
    this.status,
    this.authoredOn,
  });

  final String id;
  final String? codeSystem;
  final String? codeCode;
  final String? display;
  final String? status;
  final DateTime? authoredOn;

  factory SummaryMedication.fromJson(Map<String, dynamic> json) => SummaryMedication(
        id: (json['id'] as String?) ?? '',
        codeSystem: json['medication_code_system'] as String?,
        codeCode: json['medication_code_code'] as String?,
        display: json['medication_code_display'] as String?,
        status: json['status'] as String?,
        authoredOn: _parseTs(json['authored_on']),
      );
}

/// A recent result — an observation (vital/lab) or a diagnostic report.
class SummaryResult {
  const SummaryResult({
    required this.id,
    this.kind,
    this.codeDisplay,
    this.valueType,
    this.valueQuantity,
    this.valueUnit,
    this.valueString,
    this.status,
    this.isProvisional = false,
    this.effectiveTime,
  });

  final String id;
  final String? kind;
  final String? codeDisplay;
  final String? valueType;
  final num? valueQuantity;
  final String? valueUnit;
  final String? valueString;
  final String? status;
  final bool isProvisional;
  final DateTime? effectiveTime;

  /// True when the result is preliminary / unreleased and must carry a
  /// PROVISIONAL indicator (BUG-12 / H-05).
  bool get isProvisionalResult =>
      isProvisional || (status != null && status != 'final');

  /// A compact value label — `"130 mmHg"` for a quantity, the raw string for a
  /// string result, else null (a report has no value — its title is the label).
  String? get valueLabel {
    if (valueType == 'quantity' && valueQuantity != null) {
      final q = valueQuantity!;
      final n = q == q.roundToDouble() ? q.toInt().toString() : q.toString();
      return (valueUnit != null && valueUnit!.isNotEmpty) ? '$n $valueUnit' : n;
    }
    final s = valueString;
    if (s != null && s.trim().isNotEmpty) return s;
    return null;
  }

  factory SummaryResult.fromJson(Map<String, dynamic> json) => SummaryResult(
        id: (json['id'] as String?) ?? '',
        kind: json['kind'] as String?,
        codeDisplay: json['code_display'] as String?,
        valueType: json['value_type'] as String?,
        valueQuantity: json['value_quantity'] as num?,
        valueUnit: json['value_unit'] as String?,
        valueString: json['value_string'] as String?,
        status: json['status'] as String?,
        isProvisional: (json['is_provisional'] as bool?) ?? false,
        effectiveTime: _parseTs(json['effective_time']),
      );
}

/// The per-category access flags (…0059 `access`). `consent_*` already fold in a
/// whole-scope consent server-side (`v_consent_x := whole OR category`), so a
/// `restricted*` getter is simply the negation: a NON-consented category is
/// facility-scoped under Private → the header shows the quiet "Restricted —
/// request access" affordance (there may be more at other facilities).
class SummaryAccess {
  const SummaryAccess({
    this.posture = 'private',
    this.activeFacility,
    this.consentWhole = false,
    this.consentEncounters = false,
    this.consentPrescriptions = false,
    this.consentLabs = false,
  });

  final String posture;
  final String? activeFacility;
  final bool consentWhole;
  final bool consentEncounters;
  final bool consentPrescriptions;
  final bool consentLabs;

  bool get restrictedProblems => !consentEncounters;
  bool get restrictedMedications => !consentPrescriptions;
  bool get restrictedResults => !consentLabs;

  factory SummaryAccess.fromJson(Map<String, dynamic> json) => SummaryAccess(
        posture: (json['posture'] as String?) ?? 'private',
        activeFacility: json['active_facility'] as String?,
        consentWhole: json['consent_whole'] as bool? ?? false,
        consentEncounters: json['consent_encounters'] as bool? ?? false,
        consentPrescriptions: json['consent_prescriptions'] as bool? ?? false,
        consentLabs: json['consent_labs'] as bool? ?? false,
      );
}

DateTime? _parseTs(dynamic v) => v is String ? DateTime.tryParse(v) : null;
