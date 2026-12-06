/// Strongly typed models & repository for ED Triage, Inpatient MAR,
/// and Shift Handover backed by migrations 0250 and 0251.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

class EdTriageCaseItem {
  const EdTriageCaseItem({
    required this.id,
    required this.patientId,
    required this.patientAppId,
    required this.acuityLevel,
    required this.status,
    required this.chiefComplaint,
    required this.arrivedAt,
  });

  final String id;
  final String patientId;
  final String patientAppId;
  final String acuityLevel;
  final String status;
  final String chiefComplaint;
  final DateTime? arrivedAt;

  factory EdTriageCaseItem.fromJson(Map<String, dynamic> json) {
    return EdTriageCaseItem(
      id: json['id']?.toString() ?? '',
      patientId: json['patient_id']?.toString() ?? '',
      patientAppId: json['patient_app_id']?.toString() ?? '',
      acuityLevel: json['acuity_level']?.toString() ?? 'unknown',
      status: json['status']?.toString() ?? 'waiting',
      chiefComplaint: json['chief_complaint']?.toString() ?? '',
      arrivedAt: DateTime.tryParse(json['arrived_at']?.toString() ?? ''),
    );
  }
}

class EdTriageBoard {
  const EdTriageBoard({
    required this.canTransfer,
    required this.cases,
  });

  final bool canTransfer;
  final List<EdTriageCaseItem> cases;

  factory EdTriageBoard.fromJson(Map<String, dynamic> json) {
    final rawCases = json['cases'] as List<dynamic>? ?? const <dynamic>[];
    return EdTriageBoard(
      canTransfer: json['can_transfer'] == true,
      cases: rawCases
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => EdTriageCaseItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false),
    );
  }
}

class MarSlotItem {
  const MarSlotItem({
    required this.id,
    required this.medicationName,
    required this.doseLabel,
    required this.route,
    required this.status,
    required this.scheduledAt,
  });

  final String id;
  final String medicationName;
  final String doseLabel;
  final String route;
  final String status;
  final DateTime? scheduledAt;

  factory MarSlotItem.fromJson(Map<String, dynamic> json) {
    return MarSlotItem(
      id: json['id']?.toString() ?? '',
      medicationName: json['medication_name']?.toString() ??
          json['medication']?.toString() ??
          'Medication',
      doseLabel: json['dose_label']?.toString() ??
          json['dose']?.toString() ??
          '',
      route: json['route']?.toString() ?? '',
      status: json['status']?.toString() ?? 'due',
      scheduledAt: DateTime.tryParse(json['scheduled_at']?.toString() ?? ''),
    );
  }
}

class StayMarBoard {
  const StayMarBoard({
    required this.canMar,
    required this.operate,
    required this.canTransfer,
    required this.slots,
  });

  final bool canMar;
  final bool operate;
  final bool canTransfer;
  final List<MarSlotItem> slots;

  factory StayMarBoard.fromJson(Map<String, dynamic> json) {
    final rawSlots = json['slots'] as List<dynamic>? ?? const <dynamic>[];
    return StayMarBoard(
      canMar: json['can_mar'] == true,
      operate: json['operate'] == true,
      canTransfer: json['can_transfer'] == true,
      slots: rawSlots
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => MarSlotItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false),
    );
  }
}

class EdMarRepository {
  EdMarRepository(this._client);

  final SupabaseClient _client;

  Future<EdTriageBoard> fetchEdTriageBoard(String facilityId) async {
    final dynamic res = await _client.rpc(
      'api_get_ed_triage_board',
      params: <String, dynamic>{'p_facility_id': facilityId},
    );
    return EdTriageBoard.fromJson(
      res is Map ? Map<String, dynamic>.from(res) : const <String, dynamic>{},
    );
  }

  Future<StayMarBoard> fetchStayMar({
    required String facilityId,
    required String stayId,
  }) async {
    final dynamic res = await _client.rpc(
      'api_list_stay_mar',
      params: <String, dynamic>{
        'p_facility_id': facilityId,
        'p_stay_id': stayId,
      },
    );
    return StayMarBoard.fromJson(
      res is Map ? Map<String, dynamic>.from(res) : const <String, dynamic>{},
    );
  }

  Future<Map<String, dynamic>> recordMarAdministration({
    required String facilityId,
    required String stayId,
    required String slotId,
    required String requestId,
    required String outcome,
    required bool patientVerified,
    required bool productVerified,
    required bool doseVerified,
    required bool routeVerified,
    required bool timeVerified,
    num? doseGiven,
    String? doseUnit,
    String? routeGiven,
    String? reason,
    String? overrideOf,
  }) async {
    final dynamic res = await _client.rpc(
      'api_record_mar_administration',
      params: <String, dynamic>{
        'p_facility_id': facilityId,
        'p_stay_id': stayId,
        'p_slot_id': slotId,
        'p_request_id': requestId,
        'p_outcome': outcome,
        'p_patient_verified': patientVerified,
        'p_product_verified': productVerified,
        'p_dose_verified': doseVerified,
        'p_route_verified': routeVerified,
        'p_time_verified': timeVerified,
        'p_dose_given': doseGiven,
        'p_dose_unit': doseUnit,
        'p_route_given': routeGiven,
        'p_reason': reason,
        if (overrideOf != null) 'p_override_of': overrideOf,
      },
    );
    return res is Map
        ? Map<String, dynamic>.from(res)
        : const <String, dynamic>{};
  }

  Future<Map<String, dynamic>> acknowledgeShiftHandover({
    required String facilityId,
    required String stayId,
    required String handoverId,
    required String status,
    String? disputeReason,
    required String requestId,
  }) async {
    final dynamic res = await _client.rpc(
      'api_acknowledge_shift_handover',
      params: <String, dynamic>{
        'p_facility_id': facilityId,
        'p_stay_id': stayId,
        'p_handover_id': handoverId,
        'p_status': status,
        'p_dispute_reason': disputeReason,
        'p_request_id': requestId,
      },
    );
    return res is Map
        ? Map<String, dynamic>.from(res)
        : const <String, dynamic>{};
  }
}
