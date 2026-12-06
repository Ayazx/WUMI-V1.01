/// Strongly typed models & repository for Atomic Consent Revocation,
/// Fail-Closed Symptom Navigation, and Patient Feedback backed by
/// migration `20261206000254_consent_revocation_and_patient_access.sql`.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

class AtomicConsentRevocationResult {
  const AtomicConsentRevocationResult({
    required this.ok,
    required this.consentId,
    required this.status,
    required this.fenced,
    required this.idempotent,
    this.revokedAt,
  });

  final bool ok;
  final String consentId;
  final String status;
  final bool fenced;
  final bool idempotent;
  final DateTime? revokedAt;

  factory AtomicConsentRevocationResult.fromJson(Map<String, dynamic> json) {
    return AtomicConsentRevocationResult(
      ok: json['ok'] == true,
      consentId: json['consent_id']?.toString() ?? '',
      status: json['status']?.toString() ?? 'revoked',
      fenced: json['fenced'] == true,
      idempotent: json['idempotent'] == true,
      revokedAt: DateTime.tryParse(json['revoked_at']?.toString() ?? ''),
    );
  }
}

class SymptomRoutingEvaluation {
  const SymptomRoutingEvaluation({
    required this.status,
    required this.staffedRouteAvailable,
    required this.redFlagDetected,
    required this.emergencyInstructions,
    this.recommendedSpecialty,
    this.emergencyRedFlags = const <String>[],
  });

  final String status;
  final bool staffedRouteAvailable;
  final bool redFlagDetected;
  final String emergencyInstructions;
  final String? recommendedSpecialty;
  final List<String> emergencyRedFlags;

  bool get isFailClosed => status == 'protocol_not_approved';

  factory SymptomRoutingEvaluation.fromJson(Map<String, dynamic> json) {
    final rawFlags =
        json['emergency_red_flags'] as List<dynamic>? ?? const <dynamic>[];
    return SymptomRoutingEvaluation(
      status: json['status']?.toString() ?? 'protocol_not_approved',
      staffedRouteAvailable: json['staffed_route_available'] == true,
      redFlagDetected: json['red_flag_detected'] == true,
      emergencyInstructions: json['emergency_instructions']?.toString() ??
          'If you have chest pain, severe shortness of breath, sudden weakness, uncontrolled bleeding, or altered consciousness, call emergency services or go to the nearest emergency department immediately.',
      recommendedSpecialty: json['recommended_specialty']?.toString(),
      emergencyRedFlags:
          rawFlags.map((e) => e.toString()).toList(growable: false),
    );
  }
}

class PatientFeedbackReceipt {
  const PatientFeedbackReceipt({
    required this.ok,
    required this.feedbackId,
    required this.assistedSupport,
    required this.status,
  });

  final bool ok;
  final String feedbackId;
  final bool assistedSupport;
  final String status;

  factory PatientFeedbackReceipt.fromJson(Map<String, dynamic> json) {
    return PatientFeedbackReceipt(
      ok: json['ok'] == true,
      feedbackId: json['feedback_id']?.toString() ?? '',
      assistedSupport: json['assisted_support'] == true,
      status: json['status']?.toString() ?? 'open',
    );
  }
}

class PatientAccessRepository {
  PatientAccessRepository(this._client);

  final SupabaseClient _client;

  Future<AtomicConsentRevocationResult> revokeConsentAtomic({
    required String consentId,
    String? reason,
    required String requestId,
  }) async {
    final dynamic res = await _client.rpc(
      'api_revoke_consent_atomic',
      params: <String, dynamic>{
        'p_consent_id': consentId,
        'p_reason': reason,
        'p_request_id': requestId,
      },
    );
    return AtomicConsentRevocationResult.fromJson(
      res is Map ? Map<String, dynamic>.from(res) : const <String, dynamic>{},
    );
  }

  Future<SymptomRoutingEvaluation> evaluateSymptomRouting({
    String? facilityId,
    required String symptomCategory,
    List<String> redFlagCodes = const <String>[],
  }) async {
    final dynamic res = await _client.rpc(
      'api_evaluate_symptom_routing',
      params: <String, dynamic>{
        'p_facility_id': facilityId,
        'p_symptom_category': symptomCategory,
        'p_red_flag_codes': redFlagCodes,
      },
    );
    return SymptomRoutingEvaluation.fromJson(
      res is Map ? Map<String, dynamic>.from(res) : const <String, dynamic>{},
    );
  }

  Future<PatientFeedbackReceipt> submitPatientFeedback({
    required String facilityId,
    required int rating,
    required String feedbackText,
    bool assistedSupport = false,
    String preferredLanguage = 'en',
    required String requestId,
  }) async {
    final dynamic res = await _client.rpc(
      'api_submit_patient_feedback',
      params: <String, dynamic>{
        'p_facility_id': facilityId,
        'p_rating': rating,
        'p_feedback_text': feedbackText,
        'p_assisted_support': assistedSupport,
        'p_preferred_language': preferredLanguage,
        'p_request_id': requestId,
      },
    );
    return PatientFeedbackReceipt.fromJson(
      res is Map ? Map<String, dynamic>.from(res) : const <String, dynamic>{},
    );
  }
}
