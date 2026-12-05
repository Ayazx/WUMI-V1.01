/// Strongly typed, null-safe models for tamper-evident Digital Medical
/// Certificates & Zero-PHI QR verification backed by migration
/// `20261202000219_medical_certificates.sql`.
library;

import '../appointments/domain/appointment_time_format.dart';

enum CertificateValidity { active, upcoming, expired, revoked }

/// Clinical category of an issued medical certificate.
enum CertificateType {
  sickLeave('sick_leave', 'Sick leave'),
  medicalFitness('medical_fitness', 'Medical fitness'),
  dischargeSummary('discharge_summary', 'Discharge summary'),
  vaccinationCertificate('vaccination_certificate', 'Vaccination certificate'),
  referralLetter('referral_letter', 'Referral letter');

  const CertificateType(this.wireValue, this.label);

  /// Wire value expected by `0219` RPCs.
  final String wireValue;

  /// Human-readable label for badges and form selectors.
  final String label;

  static CertificateType fromWire(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'sick_leave' => CertificateType.sickLeave,
      'medical_fitness' => CertificateType.medicalFitness,
      'discharge_summary' => CertificateType.dischargeSummary,
      'vaccination_certificate' => CertificateType.vaccinationCertificate,
      'referral_letter' => CertificateType.referralLetter,
      _ => CertificateType.medicalFitness,
    };
  }
}

/// Lifecycle state of a medical certificate (`issued` | `revoked`).
enum CertificateStatus {
  issued('issued', 'Issued'),
  revoked('revoked', 'Revoked');

  const CertificateStatus(this.wireValue, this.label);

  /// Wire value stored in `public.medical_certificates.status`.
  final String wireValue;

  /// Human-readable label.
  final String label;

  bool get isIssued => this == CertificateStatus.issued;

  bool get isRevoked => this == CertificateStatus.revoked;

  static CertificateStatus fromWire(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'revoked' => CertificateStatus.revoked,
      _ => CertificateStatus.issued,
    };
  }
}

/// Receipt returned by `api_issue_medical_certificate`.
class IssuedCertificateReceipt {
  const IssuedCertificateReceipt({
    required this.id,
    required this.verificationCode,
    required this.status,
    this.issuedAt,
  });

  final String id;
  final String verificationCode;
  final CertificateStatus status;
  final DateTime? issuedAt;

  factory IssuedCertificateReceipt.fromJson(Map<String, dynamic> json) {
    return IssuedCertificateReceipt(
      id: _string(json['id']),
      verificationCode: _string(json['verification_code']),
      status: CertificateStatus.fromWire(json['status']),
      issuedAt: _dateTime(json['issued_at']),
    );
  }
}

/// Immutable digital medical certificate returned by
/// `api_list_patient_certificates` and `api_revoke_medical_certificate`.
class MedicalCertificate {
  const MedicalCertificate({
    required this.id,
    required this.verificationCode,
    required this.patientId,
    required this.facilityId,
    this.facilityName,
    this.encounterId,
    this.issuedByName,
    required this.certificateType,
    required this.title,
    required this.summaryText,
    this.clinicalNotes,
    required this.validFrom,
    this.validUntil,
    required this.status,
    required this.issuedAt,
    this.revokedAt,
    this.revocationReason,
    this.isExpired = false,
  });

  final String id;
  final String verificationCode;
  final String patientId;
  final String facilityId;
  final String? facilityName;
  final String? encounterId;
  final String? issuedByName;
  final CertificateType certificateType;
  final String title;
  final String summaryText;
  final String? clinicalNotes;
  final DateTime validFrom;
  final DateTime? validUntil;
  final CertificateStatus status;
  final DateTime issuedAt;
  final DateTime? revokedAt;
  final String? revocationReason;
  final bool isExpired;

  /// Evaluates the inclusive SQL DATE window on the clinic calendar.
  CertificateValidity validityAt(DateTime instant) {
    if (isRevoked) return CertificateValidity.revoked;
    final day = AppointmentTimeFormat.dayKey(instant, 'Asia/Karachi');
    final end = validUntil;
    final endDate = end == null ? null : DateTime.utc(end.year, end.month, end.day);
    if (isExpired || (endDate != null && day.isAfter(endDate))) {
      return CertificateValidity.expired;
    }
    final start = DateTime.utc(validFrom.year, validFrom.month, validFrom.day);
    return day.isBefore(start)
        ? CertificateValidity.upcoming
        : CertificateValidity.active;
  }

  bool get isActive => validityAt(DateTime.now()) == CertificateValidity.active;

  /// True when the certificate has been revoked.
  bool get isRevoked => status.isRevoked;

  /// Human-readable facility attribution fallback.
  String get displayFacilityName {
    final trimmed = facilityName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return 'Verified facility';
  }

  /// Human-readable clinician attribution fallback.
  String get displayIssuedBy {
    final trimmed = issuedByName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return 'Attending clinician';
  }

  /// Canonical zero-PHI verification URL encoded inside the certificate QR.
  String get verificationQrPayload {
    final encoded = Uri.encodeQueryComponent(verificationCode.trim());
    return 'https://app.wumihealth.com/verify?code=$encoded';
  }

  factory MedicalCertificate.fromJson(Map<String, dynamic> json) {
    return MedicalCertificate(
      id: _string(json['id']),
      verificationCode: _string(json['verification_code']),
      patientId: _string(json['patient_id']),
      facilityId: _string(json['facility_id']),
      facilityName: _nullableString(json['facility_name']),
      encounterId: _nullableString(json['encounter_id']),
      issuedByName: _nullableString(json['issued_by_name']),
      certificateType: CertificateType.fromWire(json['certificate_type']),
      title: _string(json['title']),
      summaryText: _string(json['summary_text']),
      clinicalNotes: _nullableString(json['clinical_notes']),
      validFrom: _dateTime(json['valid_from']) ?? DateTime.utc(2026, 1, 1),
      validUntil: _dateTime(json['valid_until']),
      status: CertificateStatus.fromWire(json['status']),
      issuedAt: _dateTime(json['issued_at']) ?? DateTime.utc(2026, 1, 1),
      revokedAt: _dateTime(json['revoked_at']),
      revocationReason: _nullableString(json['revocation_reason']),
      isExpired: _bool(json['is_expired']),
    );
  }
}

/// Zero-PHI authenticity response returned by
/// `api_verify_medical_certificate`.
class CertificateVerificationResult {
  const CertificateVerificationResult({
    required this.found,
    required this.valid,
    this.verificationCode,
    this.status,
    this.certificateType,
    this.facilityName,
    this.issuedAt,
    this.validFrom,
    this.validUntil,
    this.isExpired = false,
  });

  final bool found;
  final bool valid;
  final String? verificationCode;
  final CertificateStatus? status;
  final CertificateType? certificateType;
  final String? facilityName;
  final DateTime? issuedAt;
  final DateTime? validFrom;
  final DateTime? validUntil;
  final bool isExpired;

  factory CertificateVerificationResult.fromJson(Map<String, dynamic> json) {
    final isFound = _bool(json['found']);
    if (!isFound) {
      return const CertificateVerificationResult(
        found: false,
        valid: false,
      );
    }
    return CertificateVerificationResult(
      found: true,
      valid: _bool(json['valid']),
      verificationCode: _nullableString(json['verification_code']),
      status: json['status'] != null
          ? CertificateStatus.fromWire(json['status'])
          : null,
      certificateType: json['certificate_type'] != null
          ? CertificateType.fromWire(json['certificate_type'])
          : null,
      facilityName: _nullableString(json['facility_name']),
      issuedAt: _dateTime(json['issued_at']),
      validFrom: _dateTime(json['valid_from']),
      validUntil: _dateTime(json['valid_until']),
      isExpired: _bool(json['is_expired']),
    );
  }
}

/// Payload emitted by `IssueCertificateSheet` when issuing a new certificate.
class IssueCertificatePayload {
  const IssueCertificatePayload({
    required this.patientId,
    required this.facilityId,
    required this.certificateType,
    required this.title,
    required this.summaryText,
    required this.validFrom,
    this.validUntil,
    this.encounterId,
    this.clinicalNotes,
  });

  final String patientId;
  final String facilityId;
  final CertificateType certificateType;
  final String title;
  final String summaryText;
  final DateTime validFrom;
  final DateTime? validUntil;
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
