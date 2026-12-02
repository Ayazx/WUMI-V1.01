/// Strongly typed, null-safe models for the WHO / EPI Immunization Registry
/// backed by migration `20261202000218_care_messaging_and_immunizations.sql`.
library;

/// Anatomical administration site allowed by `public.patient_immunizations`.
enum ImmunizationSite {
  leftDeltoid('left_deltoid', 'Left deltoid'),
  rightDeltoid('right_deltoid', 'Right deltoid'),
  leftThigh('left_thigh', 'Left thigh'),
  rightThigh('right_thigh', 'Right thigh'),
  oral('oral', 'Oral'),
  other('other', 'Other');

  const ImmunizationSite(this.wireValue, this.label);

  /// Wire value expected by `api_record_immunization`.
  final String wireValue;

  /// Human-readable label.
  final String label;

  static ImmunizationSite? fromWire(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    return switch (normalized) {
      'left_deltoid' => ImmunizationSite.leftDeltoid,
      'right_deltoid' => ImmunizationSite.rightDeltoid,
      'left_thigh' => ImmunizationSite.leftThigh,
      'right_thigh' => ImmunizationSite.rightThigh,
      'oral' => ImmunizationSite.oral,
      'other' => ImmunizationSite.other,
      _ => null,
    };
  }
}

/// Curated WHO / EPI vaccine preset for quick-pick clinician recording.
class VaccinePreset {
  const VaccinePreset({
    required this.code,
    required this.name,
  });

  final String code;
  final String name;
}

/// Locked WHO / EPI CVX vaccine presets matching the Wave 6 contract.
const List<VaccinePreset> kWhoEpiVaccinePresets = [
  VaccinePreset(code: 'CVX-08', name: 'Hepatitis B'),
  VaccinePreset(code: 'CVX-19', name: 'BCG'),
  VaccinePreset(code: 'CVX-03', name: 'MMR'),
  VaccinePreset(code: 'CVX-190', name: 'Typhoid TCV'),
  VaccinePreset(code: 'CVX-141', name: 'Seasonal Influenza'),
  VaccinePreset(code: 'CVX-115', name: 'Tdap'),
  VaccinePreset(code: 'CVX-208', name: 'COVID-19'),
];

/// Immutable patient immunization record returned by
/// `api_list_patient_immunizations`.
class PatientImmunization {
  const PatientImmunization({
    required this.id,
    required this.patientId,
    required this.facilityId,
    this.facilityName,
    this.recordedByName,
    required this.vaccineCode,
    required this.vaccineName,
    required this.doseNumber,
    required this.administeredOn,
    this.lotNumber,
    this.site,
    this.nextDueDate,
    this.notes,
    this.status = 'completed',
    this.isDueSoon = false,
    this.isOverdue = false,
    this.createdAt,
  });

  final String id;
  final String patientId;
  final String facilityId;
  final String? facilityName;
  final String? recordedByName;
  final String vaccineCode;
  final String vaccineName;
  final int doseNumber;
  final DateTime administeredOn;
  final String? lotNumber;
  final ImmunizationSite? site;
  final DateTime? nextDueDate;
  final String? notes;
  final String status;
  final bool isDueSoon;
  final bool isOverdue;
  final DateTime? createdAt;

  /// Human-readable facility attribution fallback.
  String get displayFacilityName {
    final trimmed = facilityName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return 'Verified facility';
  }

  /// Human-readable recorder attribution fallback.
  String get displayRecordedBy {
    final trimmed = recordedByName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return 'Clinician';
  }

  factory PatientImmunization.fromJson(Map<String, dynamic> json) {
    return PatientImmunization(
      id: _string(json['id']),
      patientId: _string(json['patient_id']),
      facilityId: _string(json['facility_id']),
      facilityName: _nullableString(json['facility_name']),
      recordedByName: _nullableString(json['recorded_by_name']),
      vaccineCode: _string(json['vaccine_code']),
      vaccineName: _string(json['vaccine_name']),
      doseNumber: _int(json['dose_number'], fallback: 1),
      administeredOn:
          _dateTime(json['administered_on']) ?? DateTime.utc(2000, 1, 1),
      lotNumber: _nullableString(json['lot_number']),
      site: ImmunizationSite.fromWire(json['site']),
      nextDueDate: _dateTime(json['next_due_date']),
      notes: _nullableString(json['notes']),
      status: _nullableString(json['status']) ?? 'completed',
      isDueSoon: _bool(json['is_due_soon']),
      isOverdue: _bool(json['is_overdue']),
      createdAt: _dateTime(json['created_at']),
    );
  }
}

/// Payload emitted by `RecordImmunizationSheet` when recording a new vaccine
/// dose.
class RecordImmunizationPayload {
  const RecordImmunizationPayload({
    required this.patientId,
    required this.facilityId,
    required this.vaccineCode,
    required this.vaccineName,
    required this.doseNumber,
    required this.administeredOn,
    this.lotNumber,
    this.site,
    this.nextDueDate,
    this.notes,
  });

  final String patientId;
  final String facilityId;
  final String vaccineCode;
  final String vaccineName;
  final int doseNumber;
  final DateTime administeredOn;
  final String? lotNumber;
  final ImmunizationSite? site;
  final DateTime? nextDueDate;
  final String? notes;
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

int _int(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse(raw?.toString() ?? '') ?? fallback;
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
