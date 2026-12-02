/// Strongly typed, null-safe models for Patient <-> Clinic asynchronous care
/// messaging backed by migration
/// `20261202000218_care_messaging_and_immunizations.sql`.
library;

/// Clinical topic category for a care message.
enum CareMessageCategory {
  general('general', 'General'),
  followUp('follow_up', 'Follow-up'),
  labQuestion('lab_question', 'Lab question'),
  medication('medication', 'Medication'),
  appointment('appointment', 'Appointment');

  const CareMessageCategory(this.wireValue, this.label);

  /// Wire value expected by `0218` RPCs.
  final String wireValue;

  /// Human-readable label for chips and selectors.
  final String label;

  static CareMessageCategory fromWire(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'follow_up' => CareMessageCategory.followUp,
      'lab_question' => CareMessageCategory.labQuestion,
      'medication' => CareMessageCategory.medication,
      'appointment' => CareMessageCategory.appointment,
      _ => CareMessageCategory.general,
    };
  }
}

/// Sender role recorded on each care message.
enum CareMessageSenderRole {
  patient('patient', 'Patient'),
  clinician('clinician', 'Clinician'),
  nurse('nurse', 'Nurse'),
  pharmacist('pharmacist', 'Pharmacist'),
  lab('lab', 'Lab'),
  admin('admin', 'Admin');

  const CareMessageSenderRole(this.wireValue, this.label);

  /// Wire value stored in `public.care_messages.sender_role`.
  final String wireValue;

  /// Human-readable display label.
  final String label;

  bool get isPatient => this == CareMessageSenderRole.patient;

  bool get isStaff => !isPatient;

  static CareMessageSenderRole fromWire(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'patient' => CareMessageSenderRole.patient,
      'nurse' => CareMessageSenderRole.nurse,
      'pharmacist' => CareMessageSenderRole.pharmacist,
      'lab' => CareMessageSenderRole.lab,
      'admin' => CareMessageSenderRole.admin,
      _ => CareMessageSenderRole.clinician,
    };
  }
}

/// Immutable care message returned by `api_list_care_messages`.
class CareMessage {
  const CareMessage({
    required this.id,
    required this.patientId,
    required this.facilityId,
    this.facilityName,
    required this.senderUserId,
    this.senderName,
    required this.senderRole,
    required this.category,
    required this.body,
    this.replyToId,
    this.readByPatientAt,
    this.readByFacilityAt,
    required this.isMine,
    this.createdAt,
  });

  final String id;
  final String patientId;
  final String facilityId;
  final String? facilityName;
  final String senderUserId;
  final String? senderName;
  final CareMessageSenderRole senderRole;
  final CareMessageCategory category;
  final String body;
  final String? replyToId;
  final DateTime? readByPatientAt;
  final DateTime? readByFacilityAt;
  final bool isMine;
  final DateTime? createdAt;

  /// Display name fallback when `sender_name` is absent.
  String get displaySenderName {
    final trimmed = senderName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return senderRole.label;
  }

  /// Display facility name fallback when `facility_name` is absent.
  String get displayFacilityName {
    final trimmed = facilityName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return 'Care team';
  }

  /// True when the recipient side has read this message.
  bool get isReadByCounterpart {
    if (senderRole.isPatient) {
      return readByFacilityAt != null;
    }
    return readByPatientAt != null;
  }

  /// True when this message is unread for a viewer of the given side.
  bool isUnreadFor({required bool viewerIsPatient}) {
    if (isMine) return false;
    return viewerIsPatient
        ? readByPatientAt == null
        : readByFacilityAt == null;
  }

  factory CareMessage.fromJson(Map<String, dynamic> json) {
    return CareMessage(
      id: _string(json['id']),
      patientId: _string(json['patient_id']),
      facilityId: _string(json['facility_id']),
      facilityName: _nullableString(json['facility_name']),
      senderUserId: _string(json['sender_user_id']),
      senderName: _nullableString(json['sender_name']),
      senderRole: CareMessageSenderRole.fromWire(json['sender_role']),
      category: CareMessageCategory.fromWire(json['category']),
      body: _string(json['body']),
      replyToId: _nullableString(json['reply_to_id']),
      readByPatientAt: _dateTime(json['read_by_patient_at']),
      readByFacilityAt: _dateTime(json['read_by_facility_at']),
      isMine: _bool(json['is_mine']),
      createdAt: _dateTime(json['created_at']),
    );
  }
}

/// Payload used when sending a new care message.
class SendCareMessagePayload {
  const SendCareMessagePayload({
    required this.patientId,
    required this.facilityId,
    required this.body,
    this.category = CareMessageCategory.general,
    this.replyToId,
  });

  final String patientId;
  final String facilityId;
  final String body;
  final CareMessageCategory category;
  final String? replyToId;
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

bool _bool(Object? raw) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) return raw.trim().toLowerCase() == 'true';
  return false;
}

DateTime? _dateTime(Object? raw) {
  if (raw is DateTime) return raw;
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim());
  }
  return null;
}
