/// Strongly typed, null-safe models for chronic care plans backed by
/// migration `20261202000217_chronic_care_plans.sql`.
library;

/// Clinical domain category for a chronic care plan (`0217` CHECK constraint).
enum CarePlanCategory {
  diabetes('diabetes', 'Diabetes'),
  hypertension('hypertension', 'Hypertension'),
  cardiac('cardiac', 'Cardiac'),
  respiratory('respiratory', 'Respiratory'),
  renal('renal', 'Renal'),
  maternal('maternal', 'Maternal'),
  general('general', 'General');

  const CarePlanCategory(this.wireValue, this.label);

  /// Wire value expected by `0217` RPCs.
  final String wireValue;

  /// Human-readable label for chips and form selectors.
  final String label;

  static CarePlanCategory fromWire(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'diabetes' => CarePlanCategory.diabetes,
      'hypertension' => CarePlanCategory.hypertension,
      'cardiac' => CarePlanCategory.cardiac,
      'respiratory' => CarePlanCategory.respiratory,
      'renal' => CarePlanCategory.renal,
      'maternal' => CarePlanCategory.maternal,
      _ => CarePlanCategory.general,
    };
  }
}

/// Lifecycle status of a chronic care plan (`0217` CHECK constraint).
enum CarePlanStatus {
  active('active', 'Active'),
  onHold('on_hold', 'On hold'),
  completed('completed', 'Completed'),
  cancelled('cancelled', 'Cancelled');

  const CarePlanStatus(this.wireValue, this.label);

  /// Wire value expected by `0217` RPCs.
  final String wireValue;

  /// Human-readable label for status pills.
  final String label;

  /// True while the care plan is actively monitored.
  bool get isActive => this == CarePlanStatus.active;

  /// True once the care plan has reached a terminal outcome.
  bool get isTerminal =>
      this == CarePlanStatus.completed || this == CarePlanStatus.cancelled;

  static CarePlanStatus fromWire(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'on_hold' => CarePlanStatus.onHold,
      'completed' => CarePlanStatus.completed,
      'cancelled' => CarePlanStatus.cancelled,
      _ => CarePlanStatus.active,
    };
  }
}

/// Immutable chronic care plan matching `authz.care_plan_json` in
/// `20261202000217_chronic_care_plans.sql`.
class ClinicalCarePlan {
  const ClinicalCarePlan({
    required this.id,
    required this.patientId,
    required this.facilityId,
    this.facilityName,
    this.authoredByName,
    required this.title,
    this.conditionCode,
    required this.category,
    required this.status,
    required this.targetMetric,
    required this.targetValue,
    this.currentValue,
    this.reviewIntervalDays = 30,
    this.nextReviewDate,
    required this.careInstructions,
    this.isOverdue = false,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String patientId;
  final String facilityId;
  final String? facilityName;
  final String? authoredByName;
  final String title;
  final String? conditionCode;
  final CarePlanCategory category;
  final CarePlanStatus status;
  final String targetMetric;
  final String targetValue;
  final String? currentValue;
  final int reviewIntervalDays;
  final DateTime? nextReviewDate;
  final String careInstructions;
  final bool isOverdue;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// True while the care plan status is `active`.
  bool get isActive => status.isActive;

  /// True once the care plan is `completed` or `cancelled`.
  bool get isTerminal => status.isTerminal;

  /// Human-readable facility attribution with safe fallback.
  String get facilityLabel {
    final name = facilityName?.trim();
    if (name != null && name.isNotEmpty) return name;
    return 'Care clinic';
  }

  /// Human-readable clinician attribution with safe fallback.
  String get authorLabel {
    final name = authoredByName?.trim();
    if (name != null && name.isNotEmpty) return name;
    return 'Clinician';
  }

  /// True when a current clinical measurement has been recorded.
  bool get hasCurrentValue =>
      currentValue != null && currentValue!.trim().isNotEmpty;

  factory ClinicalCarePlan.fromJson(Map<String, dynamic> json) {
    return ClinicalCarePlan(
      id: _string(json['id']),
      patientId: _string(json['patient_id']),
      facilityId: _string(json['facility_id']),
      facilityName: _nullableString(json['facility_name']),
      authoredByName: _nullableString(json['authored_by_name']),
      title: _string(json['title']),
      conditionCode: _nullableString(json['condition_code']),
      category: CarePlanCategory.fromWire(json['category']),
      status: CarePlanStatus.fromWire(json['status']),
      targetMetric: _string(json['target_metric']),
      targetValue: _string(json['target_value']),
      currentValue: _nullableString(json['current_value']),
      reviewIntervalDays: _int(json['review_interval_days'], fallback: 30),
      nextReviewDate: _date(json['next_review_date']),
      careInstructions: _string(json['care_instructions']),
      isOverdue: _bool(json['is_overdue']),
      createdAt: _dateTime(json['created_at']),
      updatedAt: _dateTime(json['updated_at']),
    );
  }
}

/// Payload emitted by `CreateCarePlanSheet` when authoring a new care plan.
class CreateCarePlanPayload {
  const CreateCarePlanPayload({
    required this.patientId,
    required this.facilityId,
    required this.title,
    required this.category,
    required this.targetMetric,
    required this.targetValue,
    required this.careInstructions,
    this.conditionCode,
    this.currentValue,
    this.reviewIntervalDays = 30,
    this.nextReviewDate,
  });

  final String patientId;
  final String facilityId;
  final String title;
  final CarePlanCategory category;
  final String targetMetric;
  final String targetValue;
  final String careInstructions;
  final String? conditionCode;
  final String? currentValue;
  final int reviewIntervalDays;
  final DateTime? nextReviewDate;
}

String _string(Object? raw, {String fallback = ''}) {
  if (raw is String) return raw;
  return raw?.toString() ?? fallback;
}

String? _nullableString(Object? raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  return s.isEmpty ? null : s;
}

int _int(Object? raw, {required int fallback}) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) {
    final parsed = int.tryParse(raw.trim());
    if (parsed != null) return parsed;
  }
  return fallback;
}

bool _bool(Object? raw) {
  if (raw is bool) return raw;
  if (raw is String) return raw.trim().toLowerCase() == 'true';
  return false;
}

DateTime? _date(Object? raw) {
  if (raw is DateTime) return DateTime(raw.year, raw.month, raw.day);
  if (raw is String && raw.trim().isNotEmpty) {
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed != null) {
      return DateTime(parsed.year, parsed.month, parsed.day);
    }
  }
  return null;
}

DateTime? _dateTime(Object? raw) {
  if (raw is DateTime) return raw;
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim());
  }
  return null;
}
