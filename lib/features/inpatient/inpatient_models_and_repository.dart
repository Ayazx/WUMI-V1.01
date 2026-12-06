/// Strongly typed models & repository for Inpatient Bed Operations
/// backed by migration `20261206000249_inpatient_bed_operations.sql`.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

class InpatientStaySummary {
  const InpatientStaySummary({
    required this.id,
    required this.patientId,
    required this.patientAppId,
    required this.encounterId,
    required this.admittedAt,
    required this.version,
    required this.encounterStatus,
  });

  final String id;
  final String patientId;
  final String patientAppId;
  final String encounterId;
  final DateTime admittedAt;
  final int version;
  final String encounterStatus;

  factory InpatientStaySummary.fromJson(Map<String, dynamic> json) {
    return InpatientStaySummary(
      id: json['id']?.toString() ?? '',
      patientId: json['patient_id']?.toString() ?? '',
      patientAppId: json['patient_app_id']?.toString() ?? '',
      encounterId: json['encounter_id']?.toString() ?? '',
      admittedAt: DateTime.tryParse(json['admitted_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      version: (json['version'] as num?)?.toInt() ?? 1,
      encounterStatus: json['encounter_status']?.toString() ?? 'in-progress',
    );
  }
}

class InpatientBedItem {
  const InpatientBedItem({
    required this.id,
    required this.ward,
    required this.label,
    required this.active,
    required this.occupied,
    this.stay,
  });

  final String id;
  final String ward;
  final String label;
  final bool active;
  final bool occupied;
  final InpatientStaySummary? stay;

  bool get isAvailable => active && !occupied;

  factory InpatientBedItem.fromJson(Map<String, dynamic> json) {
    final stayRaw = json['stay'];
    return InpatientBedItem(
      id: json['id']?.toString() ?? '',
      ward: json['ward']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      active: json['active'] == true,
      occupied: json['occupied'] == true,
      stay: stayRaw is Map
          ? InpatientStaySummary.fromJson(Map<String, dynamic>.from(stayRaw))
          : null,
    );
  }
}

class InpatientBoard {
  const InpatientBoard({
    required this.beds,
    required this.configure,
    required this.operate,
  });

  final List<InpatientBedItem> beds;
  final bool configure;
  final bool operate;

  int get availableCount => beds.where((b) => b.isAvailable).length;
  int get occupiedCount => beds.where((b) => b.occupied).length;

  factory InpatientBoard.fromJson(Map<String, dynamic> json) {
    final rawBeds = json['beds'] as List<dynamic>? ?? const <dynamic>[];
    return InpatientBoard(
      beds: rawBeds
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => InpatientBedItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false),
      configure: json['configure'] == true,
      operate: json['operate'] == true,
    );
  }
}

class InpatientRepository {
  const InpatientRepository(this._supabase);
  final SupabaseClient _supabase;

  Future<InpatientBoard> getBoard(String facilityId) async {
    final raw = await _supabase.rpc(
      'api_get_inpatient_board',
      params: <String, dynamic>{'p_facility_id': facilityId.trim()},
    );
    if (raw is Map) {
      return InpatientBoard.fromJson(Map<String, dynamic>.from(raw));
    }
    return const InpatientBoard(beds: <InpatientBedItem>[], configure: false, operate: false);
  }

  Future<Map<String, dynamic>> applyTransition({
    required String facilityId,
    required String operation,
    required String requestId,
    String? sourceEncounterId,
    String? stayId,
    String? bedId,
    int? expectedVersion,
    bool confirmed = false,
  }) async {
    if (!confirmed) {
      throw ArgumentError('Explicit confirmation is required for inpatient transitions.');
    }
    final raw = await _supabase.rpc(
      'api_apply_inpatient_transition',
      params: <String, dynamic>{
        'p_facility_id': facilityId.trim(),
        'p_operation': operation,
        'p_request_id': requestId.trim(),
        'p_source_encounter_id': sourceEncounterId,
        'p_stay_id': stayId,
        'p_bed_id': bedId,
        'p_expected_version': expectedVersion,
        'p_confirmed': confirmed,
      },
    );
    return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  }
}
