/// Strongly typed, null-safe models for cross-facility clinical referrals
/// backed by migration `20261202000216_clinical_referrals.sql`.
library;

/// Clinical urgency level for a referral (`routine` | `urgent` | `stat`).
enum ReferralPriority {
  routine('routine', 'ROUTINE', 'Routine'),
  urgent('urgent', 'URGENT', 'Urgent'),
  stat('stat', 'STAT', 'STAT');

  const ReferralPriority(this.wireValue, this.chipLabel, this.displayLabel);

  /// Wire value expected by `0216` RPCs.
  final String wireValue;

  /// Short high-contrast badge text (`STAT`, `URGENT`, `ROUTINE`).
  final String chipLabel;

  /// Human-readable label for form controls.
  final String displayLabel;

  static ReferralPriority fromWire(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'stat' => ReferralPriority.stat,
      'urgent' => ReferralPriority.urgent,
      _ => ReferralPriority.routine,
    };
  }
}

/// Lifecycle state of a referral (`pending` | `accepted` | `completed` |
/// `declined` | `cancelled`).
enum ReferralStatus {
  pending('pending', 'Pending'),
  accepted('accepted', 'Accepted'),
  completed('completed', 'Completed'),
  declined('declined', 'Declined'),
  cancelled('cancelled', 'Cancelled');

  const ReferralStatus(this.wireValue, this.label);

  /// Wire value expected by `0216` RPCs.
  final String wireValue;

  /// Human-readable label for status pills.
  final String label;

  /// Active referrals awaiting response or specialist completion.
  bool get isActive =>
      this == ReferralStatus.pending || this == ReferralStatus.accepted;

  /// Terminal referrals that cannot transition further on the server.
  bool get isTerminal =>
      this == ReferralStatus.completed ||
      this == ReferralStatus.declined ||
      this == ReferralStatus.cancelled;

  static ReferralStatus fromWire(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'accepted' => ReferralStatus.accepted,
      'completed' => ReferralStatus.completed,
      'declined' => ReferralStatus.declined,
      'cancelled' => ReferralStatus.cancelled,
      _ => ReferralStatus.pending,
    };
  }
}

/// Curated target clinical specialties offered in `CreateReferralSheet`.
const List<String> kReferralSpecialties = <String>[
  'Cardiology',
  'Dermatology',
  'Endocrinology',
  'ENT',
  'Gastroenterology',
  'General Surgery',
  'Gynecology & Obstetrics',
  'Internal Medicine',
  'Nephrology',
  'Neurology',
  'Oncology',
  'Ophthalmology',
  'Orthopedics',
  'Pediatrics',
  'Psychiatry',
  'Pulmonology',
  'Urology',
  'Other',
];

/// Immutable cross-facility clinical referral returned by
/// `api_list_facility_referrals`, `api_list_my_referrals`, and
/// `api_update_referral_status`.
class ClinicalReferral {
  const ClinicalReferral({
    required this.id,
    required this.patientId,
    this.encounterId,
    this.patientAppId,
    this.patientName,
    required this.fromFacilityId,
    this.fromFacilityName,
    this.toFacilityId,
    this.toFacilityName,
    this.referringUserId,
    this.referringClinicianName,
    required this.targetSpecialty,
    required this.priority,
    required this.status,
    required this.reasonText,
    this.clinicalNotes,
    this.responseNote,
    this.respondedBy,
    this.direction,
    this.createdAt,
    this.respondedAt,
    this.updatedAt,
  });

  final String id;
  final String patientId;
  final String? encounterId;
  final String? patientAppId;
  final String? patientName;
  final String fromFacilityId;
  final String? fromFacilityName;
  final String? toFacilityId;
  final String? toFacilityName;
  final String? referringUserId;
  final String? referringClinicianName;
  final String targetSpecialty;
  final ReferralPriority priority;
  final ReferralStatus status;
  final String reasonText;
  final String? clinicalNotes;
  final String? responseNote;
  final String? respondedBy;
  final String? direction;
  final DateTime? createdAt;
  final DateTime? respondedAt;
  final DateTime? updatedAt;

  /// True while the referral is `pending` or `accepted`.
  bool get isActive => status.isActive;

  /// True once the referral is `completed`, `declined`, or `cancelled`.
  bool get isTerminal => status.isTerminal;

  /// True when returned with `direction == 'incoming'`.
  bool get isIncoming => direction == 'incoming';

  /// True when returned with `direction == 'outgoing'`.
  bool get isOutgoing => direction == 'outgoing';

  /// Human-readable destination facility or open-specialty fallback.
  String get destinationLabel {
    final name = toFacilityName?.trim();
    if (name != null && name.isNotEmpty) return name;
    return 'Open specialty referral';
  }

  /// Human-readable originating facility fallback.
  String get originLabel {
    final name = fromFacilityName?.trim();
    if (name != null && name.isNotEmpty) return name;
    return 'Referring clinic';
  }

  /// Matches `api_update_referral_status` authority rules:
  /// receiving facility may accept/complete/decline, or originating facility
  /// may respond when `to_facility_id IS NULL` (open specialty referral).
  bool canRespondFrom(String facilityId) {
    if (isTerminal || facilityId.isEmpty) return false;
    if (toFacilityId != null && toFacilityId == facilityId) return true;
    if (toFacilityId == null && fromFacilityId == facilityId) return true;
    return false;
  }

  /// Matches `api_update_referral_status` authority rules:
  /// only originating facility may cancel a non-terminal referral.
  bool canCancelFrom(String facilityId) {
    if (isTerminal || facilityId.isEmpty) return false;
    return fromFacilityId == facilityId;
  }

  factory ClinicalReferral.fromJson(Map<String, dynamic> json) {
    return ClinicalReferral(
      id: _string(json['id']),
      patientId: _string(json['patient_id']),
      encounterId: _nullableString(json['encounter_id']),
      patientAppId: _nullableString(json['app_id']) ??
          _nullableString(json['patient_app_id']),
      patientName: _nullableString(json['full_name']) ??
          _nullableString(json['patient_name']),
      fromFacilityId: _string(json['from_facility_id']),
      fromFacilityName: _nullableString(json['from_facility_name']),
      toFacilityId: _nullableString(json['to_facility_id']),
      toFacilityName: _nullableString(json['to_facility_name']),
      referringUserId: _nullableString(json['referring_user_id']),
      referringClinicianName: _nullableString(json['referring_clinician_name']),
      targetSpecialty: _string(json['target_specialty']),
      priority: ReferralPriority.fromWire(json['priority']),
      status: ReferralStatus.fromWire(json['status']),
      reasonText: _string(json['reason_text']),
      clinicalNotes: _nullableString(json['clinical_notes']),
      responseNote: _nullableString(json['response_note']),
      respondedBy: _nullableString(json['responded_by']),
      direction: _nullableString(json['direction']),
      createdAt: _dateTime(json['created_at']),
      respondedAt: _dateTime(json['responded_at']),
      updatedAt: _dateTime(json['updated_at']),
    );
  }
}

/// Payload emitted by `CreateReferralSheet` when submitting a new referral.
class CreateReferralPayload {
  const CreateReferralPayload({
    required this.patientId,
    required this.fromFacilityId,
    required this.targetSpecialty,
    required this.reasonText,
    this.priority = ReferralPriority.routine,
    this.toFacilityId,
    this.encounterId,
    this.clinicalNotes,
  });

  final String patientId;
  final String fromFacilityId;
  final String targetSpecialty;
  final String reasonText;
  final ReferralPriority priority;
  final String? toFacilityId;
  final String? encounterId;
  final String? clinicalNotes;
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

DateTime? _dateTime(Object? raw) {
  if (raw is DateTime) return raw;
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim());
  }
  return null;
}
