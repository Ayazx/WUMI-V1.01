/// Strongly typed models & repository for Dental Staged Fitting & Patient Estimate
/// Acknowledgement backed by `20261206000242_dental_fitting_handoff.sql`.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

class PatientDentalStage {
  const PatientDentalStage({
    required this.id,
    required this.organizationId,
    required this.organizationName,
    required this.serviceName,
    this.toothCode,
    this.surface,
    required this.price,
    required this.currency,
    this.completedAt,
    required this.estimateCanAcknowledge,
    this.estimateAcknowledgedAt,
  });

  final String id;
  final String organizationId;
  final String organizationName;
  final String serviceName;
  final String? toothCode;
  final String? surface;
  final double price;
  final String currency;
  final DateTime? completedAt;
  final bool estimateCanAcknowledge;
  final DateTime? estimateAcknowledgedAt;

  bool get isCompleted => completedAt != null;
  bool get isEstimateAcknowledged => estimateAcknowledgedAt != null;

  factory PatientDentalStage.fromJson(Map<String, dynamic> json) {
    return PatientDentalStage(
      id: json['id']?.toString() ?? '',
      organizationId: json['organization_id']?.toString() ?? '',
      organizationName: json['organization_name']?.toString() ?? '',
      serviceName: json['service_name']?.toString() ?? json['label']?.toString() ?? 'Dental stage',
      toothCode: json['tooth_code']?.toString(),
      surface: json['surface']?.toString(),
      price: (json['price'] as num?)?.toDouble() ?? 0.0,
      currency: json['currency']?.toString() ?? 'PKR',
      completedAt: DateTime.tryParse(json['completed_at']?.toString() ?? ''),
      estimateCanAcknowledge: json['estimate_can_acknowledge'] == true,
      estimateAcknowledgedAt:
          DateTime.tryParse(json['estimate_acknowledged_at']?.toString() ?? ''),
    );
  }
}

class DentalLabCaseSummary {
  const DentalLabCaseSummary({
    required this.id,
    required this.version,
    required this.laboratory,
    required this.reference,
    required this.status,
    this.dueAt,
    this.acceptedAt,
    this.overdue = false,
    this.fittingAtRisk = false,
    this.needsFitting = false,
    this.patientName,
    this.chairName,
  });

  final String id;
  final int version;
  final String laboratory;
  final String reference;
  final String status;
  final DateTime? dueAt;
  final DateTime? acceptedAt;
  final bool overdue;
  final bool fittingAtRisk;
  final bool needsFitting;
  final String? patientName;
  final String? chairName;

  bool get isAccepted => acceptedAt != null;

  factory DentalLabCaseSummary.fromJson(Map<String, dynamic> json) {
    return DentalLabCaseSummary(
      id: json['id']?.toString() ?? '',
      version: (json['version'] as num?)?.toInt() ?? 1,
      laboratory: json['laboratory']?.toString() ?? '',
      reference: json['reference']?.toString() ?? '',
      status: json['status']?.toString() ?? 'due',
      dueAt: DateTime.tryParse(json['due_at']?.toString() ?? ''),
      acceptedAt: DateTime.tryParse(json['accepted_at']?.toString() ?? ''),
      overdue: json['overdue'] == true,
      fittingAtRisk: json['fitting_at_risk'] == true,
      needsFitting: json['needs_fitting'] == true,
      patientName: json['patient_name']?.toString(),
      chairName: json['chair_name']?.toString(),
    );
  }
}

class DentalParityRepository {
  const DentalParityRepository(this._supabase);
  final SupabaseClient _supabase;

  Future<List<PatientDentalStage>> listMyDentalStages() async {
    final raw = await _supabase.rpc('api_list_my_dental_stages');
    if (raw is Map && raw['stages'] is List) {
      return (raw['stages'] as List<dynamic>)
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => PatientDentalStage.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    }
    return const <PatientDentalStage>[];
  }

  Future<DateTime?> acknowledgeEstimate({
    required String organizationId,
    required String stageId,
    required double amount,
    required String currency,
  }) async {
    final raw = await _supabase.rpc(
      'api_acknowledge_dental_estimate',
      params: <String, dynamic>{
        'p_organization_id': organizationId.trim(),
        'p_stage_id': stageId.trim(),
        'p_amount': amount,
        'p_currency': currency.trim(),
      },
    );
    if (raw is Map) {
      return DateTime.tryParse(raw['acknowledged_at']?.toString() ?? '');
    }
    return null;
  }

  Future<List<DentalLabCaseSummary>> listFacilityLabCases(String organizationId) async {
    final raw = await _supabase.rpc(
      'api_list_dental_lab_cases',
      params: <String, dynamic>{'p_organization_id': organizationId.trim()},
    );
    if (raw is Map && raw['cases'] is List) {
      return (raw['cases'] as List<dynamic>)
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => DentalLabCaseSummary.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    }
    return const <DentalLabCaseSummary>[];
  }
}
