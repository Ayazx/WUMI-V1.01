/// Strongly typed, null-safe models for Medication Adherence Tracking &
/// Patient Prescription Refill Requests backed by migration
/// `20261202000221_prescription_refills_and_adherence.sql`.
library;

/// Lifecycle state of a prescription refill request.
enum RefillStatus {
  requested('requested', 'Requested'),
  approved('approved', 'Approved'),
  declined('declined', 'Declined'),
  cancelled('cancelled', 'Cancelled');

  const RefillStatus(this.wireValue, this.label);

  /// Wire value expected by `0221` RPCs.
  final String wireValue;

  /// Human-readable status pill label.
  final String label;

  bool get isOpen => this == RefillStatus.requested;

  bool get isTerminal => !isOpen;

  static RefillStatus fromWire(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'approved' => RefillStatus.approved,
      'declined' => RefillStatus.declined,
      'cancelled' => RefillStatus.cancelled,
      _ => RefillStatus.requested,
    };
  }
}

/// Dose check-in status for `public.medication_adherence_logs`.
enum AdherenceStatus {
  taken('taken', 'Taken'),
  delayed('delayed', 'Delayed'),
  skipped('skipped', 'Skipped');

  const AdherenceStatus(this.wireValue, this.label);

  /// Wire value expected by `api_log_medication_adherence`.
  final String wireValue;

  /// Human-readable chip/button label.
  final String label;

  static AdherenceStatus fromWire(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'skipped' => AdherenceStatus.skipped,
      'delayed' => AdherenceStatus.delayed,
      _ => AdherenceStatus.taken,
    };
  }
}

/// Immutable prescription refill request returned by
/// `api_request_prescription_refill`, `api_list_prescription_refills`,
/// `api_review_prescription_refill`, and `api_cancel_prescription_refill`.
class PrescriptionRefill {
  const PrescriptionRefill({
    required this.id,
    required this.medicationRequestId,
    required this.patientId,
    this.patientName,
    required this.facilityId,
    this.facilityName,
    required this.medicationName,
    this.doseSummary,
    this.refillsAllowed,
    required this.status,
    this.patientNote,
    this.decisionNote,
    this.requestedBy,
    this.requestedByName,
    this.reviewedBy,
    this.reviewedByName,
    this.reviewedAt,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String medicationRequestId;
  final String patientId;
  final String? patientName;
  final String facilityId;
  final String? facilityName;
  final String medicationName;
  final String? doseSummary;
  final int? refillsAllowed;
  final RefillStatus status;
  final String? patientNote;
  final String? decisionNote;
  final String? requestedBy;
  final String? requestedByName;
  final String? reviewedBy;
  final String? reviewedByName;
  final DateTime? reviewedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// True when the refill is still open and can be cancelled by the patient or
  /// reviewed by a clinician/pharmacist.
  bool get canCancel => status.isOpen;

  /// Human-readable facility fallback.
  String get displayFacilityName {
    final trimmed = facilityName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return 'Prescribing clinic';
  }

  factory PrescriptionRefill.fromJson(Map<String, dynamic> json) {
    return PrescriptionRefill(
      id: _string(json['id']),
      medicationRequestId: _string(json['medication_request_id']),
      patientId: _string(json['patient_id']),
      patientName: _nullableString(json['patient_name']),
      facilityId: _string(json['facility_id']),
      facilityName: _nullableString(json['facility_name']),
      medicationName: _string(
        json['medication_name'],
        fallback: 'Medication',
      ),
      doseSummary: _nullableString(json['dose_summary']),
      refillsAllowed: _nullableInt(json['refills_allowed']),
      status: RefillStatus.fromWire(json['status']),
      patientNote: _nullableString(json['patient_note']),
      decisionNote: _nullableString(json['decision_note']),
      requestedBy: _nullableString(json['requested_by']),
      requestedByName: _nullableString(json['requested_by_name']),
      reviewedBy: _nullableString(json['reviewed_by']),
      reviewedByName: _nullableString(json['reviewed_by_name']),
      reviewedAt: _dateTime(json['reviewed_at']),
      createdAt: _dateTime(json['created_at']),
      updatedAt: _dateTime(json['updated_at']),
    );
  }
}

/// Per-medication adherence breakdown entry inside
/// `MedicationAdherenceSummary.perMedication`.
class MedicationAdherenceBreakdown {
  const MedicationAdherenceBreakdown({
    required this.medicationRequestId,
    required this.medicationName,
    required this.totalLogs,
    required this.takenCount,
    required this.skippedCount,
    required this.delayedCount,
    required this.adherenceRatePct,
    this.lastLoggedAt,
    this.lastStatus,
  });

  final String medicationRequestId;
  final String medicationName;
  final int totalLogs;
  final int takenCount;
  final int skippedCount;
  final int delayedCount;
  final int adherenceRatePct;
  final DateTime? lastLoggedAt;
  final AdherenceStatus? lastStatus;

  factory MedicationAdherenceBreakdown.fromJson(Map<String, dynamic> json) {
    return MedicationAdherenceBreakdown(
      medicationRequestId: _string(json['medication_request_id']),
      medicationName: _string(
        json['medication_name'],
        fallback: 'Medication',
      ),
      totalLogs: _int(json['total_logs']),
      takenCount: _int(json['taken_count']),
      skippedCount: _int(json['skipped_count']),
      delayedCount: _int(json['delayed_count']),
      adherenceRatePct: _int(json['adherence_rate_pct']).clamp(0, 100),
      lastLoggedAt: _dateTime(json['last_logged_at']),
      lastStatus: json['last_status'] != null
          ? AdherenceStatus.fromWire(json['last_status'])
          : null,
    );
  }
}

/// Individual adherence check-in entry returned by
/// `api_log_medication_adherence` and `recent_logs` in
/// `api_get_medication_adherence_summary`.
class AdherenceLogEntry {
  const AdherenceLogEntry({
    required this.id,
    required this.medicationRequestId,
    this.patientId,
    this.medicationName,
    required this.status,
    required this.takenAt,
    this.note,
    this.createdAt,
  });

  final String id;
  final String medicationRequestId;
  final String? patientId;
  final String? medicationName;
  final AdherenceStatus status;
  final DateTime takenAt;
  final String? note;
  final DateTime? createdAt;

  factory AdherenceLogEntry.fromJson(Map<String, dynamic> json) {
    return AdherenceLogEntry(
      id: _string(json['id']),
      medicationRequestId: _string(json['medication_request_id']),
      patientId: _nullableString(json['patient_id']),
      medicationName: _nullableString(json['medication_name']),
      status: AdherenceStatus.fromWire(json['status']),
      takenAt: _dateTime(json['taken_at']) ?? DateTime.now().toUtc(),
      note: _nullableString(json['note']),
      createdAt: _dateTime(json['created_at']),
    );
  }
}

/// Aggregate medication adherence summary returned by
/// `api_get_medication_adherence_summary`.
class MedicationAdherenceSummary {
  const MedicationAdherenceSummary({
    required this.patientId,
    required this.windowDays,
    required this.totalLogs,
    required this.takenCount,
    required this.skippedCount,
    required this.delayedCount,
    required this.adherenceRatePct,
    required this.currentStreakDays,
    this.perMedication = const <MedicationAdherenceBreakdown>[],
    this.recentLogs = const <AdherenceLogEntry>[],
  });

  final String patientId;
  final int windowDays;
  final int totalLogs;
  final int takenCount;
  final int skippedCount;
  final int delayedCount;
  final int adherenceRatePct;
  final int currentStreakDays;
  final List<MedicationAdherenceBreakdown> perMedication;
  final List<AdherenceLogEntry> recentLogs;

  bool get hasActivity =>
      totalLogs > 0 || perMedication.isNotEmpty || recentLogs.isNotEmpty;

  /// Formatted adherence percentage string (e.g. `83%`).
  String get adherenceLabel => '$adherenceRatePct%';

  /// Formatted streak badge string (e.g. `3-day streak` / `1-day streak`).
  String get streakLabel => currentStreakDays == 1
      ? '1-day streak'
      : '$currentStreakDays-day streak';

  factory MedicationAdherenceSummary.fromJson(Map<String, dynamic> json) {
    final rawPerMed = json['per_medication'];
    final rawRecent = json['recent_logs'];

    final perMed = rawPerMed is List
        ? rawPerMed
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => MedicationAdherenceBreakdown.fromJson(_normalizeMap(m)))
            .where((m) => m.medicationRequestId.isNotEmpty)
            .toList(growable: false)
        : const <MedicationAdherenceBreakdown>[];

    final recent = rawRecent is List
        ? rawRecent
            .whereType<Map<dynamic, dynamic>>()
            .map((l) => AdherenceLogEntry.fromJson(_normalizeMap(l)))
            .where((l) => l.id.isNotEmpty)
            .toList(growable: false)
        : const <AdherenceLogEntry>[];

    return MedicationAdherenceSummary(
      patientId: _string(json['patient_id']),
      windowDays: _int(json['window_days'], fallback: 30),
      totalLogs: _int(json['total_logs']),
      takenCount: _int(json['taken_count']),
      skippedCount: _int(json['skipped_count']),
      delayedCount: _int(json['delayed_count']),
      adherenceRatePct: _int(json['adherence_rate_pct']).clamp(0, 100),
      currentStreakDays: _int(json['current_streak_days']).clamp(0, 3650),
      perMedication: perMed,
      recentLogs: recent,
    );
  }
}

/// Payload emitted by `RequestRefillSheet` when requesting a prescription
/// refill.
class RequestRefillPayload {
  const RequestRefillPayload({
    required this.medicationRequestId,
    this.patientNote,
  });

  final String medicationRequestId;
  final String? patientNote;
}

/// Lightweight option item for selecting a medication in `RequestRefillSheet`.
class RefillableMedicationOption {
  const RefillableMedicationOption({
    required this.medicationRequestId,
    required this.medicationName,
    this.doseSummary,
  });

  final String medicationRequestId;
  final String medicationName;
  final String? doseSummary;
}

Map<String, dynamic> _normalizeMap(Map<dynamic, dynamic> raw) {
  if (raw is Map<String, dynamic>) return raw;
  return raw.map((k, v) => MapEntry(k.toString(), v));
}

String _string(Object? raw, {String fallback = ''}) {
  if (raw is String) return raw.isNotEmpty ? raw : fallback;
  return raw?.toString() ?? fallback;
}

String? _nullableString(Object? raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  return s.isEmpty ? null : s;
}

int _int(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse(raw?.toString() ?? '') ?? fallback;
}

int? _nullableInt(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse(raw.toString());
}

DateTime? _dateTime(Object? raw) {
  if (raw is DateTime) return raw;
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim());
  }
  return null;
}
