/// Strongly typed models & repository for scoped delegated rooming vitals
/// backed by migration `20261206000244_appointment_rooming.sql`.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

enum RoomingMethod {
  manual('manual', 'Manual'),
  device('device', 'Device'),
  mixed('mixed', 'Mixed'),
  unspecified('unspecified', 'Unspecified');

  const RoomingMethod(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static RoomingMethod fromWire(Object? raw) {
    final v = raw?.toString().trim().toLowerCase();
    return switch (v) {
      'manual' => RoomingMethod.manual,
      'device' => RoomingMethod.device,
      'mixed' => RoomingMethod.mixed,
      _ => RoomingMethod.unspecified,
    };
  }
}

class RoomingMeasurements {
  const RoomingMeasurements({
    this.systolic,
    this.diastolic,
    this.pulse,
    this.temperature,
    this.weight,
    this.oxygenSaturation,
    this.respiratoryRate,
  });

  final double? systolic;
  final double? diastolic;
  final double? pulse;
  final double? temperature;
  final double? weight;
  final double? oxygenSaturation;
  final double? respiratoryRate;

  bool get isEmpty =>
      systolic == null &&
      diastolic == null &&
      pulse == null &&
      temperature == null &&
      weight == null &&
      oxygenSaturation == null &&
      respiratoryRate == null;

  /// Validates format bounds matching `0244_appointment_rooming.sql` before RPC call.
  String? validate() {
    if (isEmpty) return 'Enter at least one measurement.';
    if ((systolic != null) != (diastolic != null)) {
      return 'Both systolic and diastolic blood pressure are required.';
    }
    if (systolic != null && diastolic != null && systolic! < diastolic!) {
      return 'Systolic blood pressure must be greater than or equal to diastolic.';
    }
    final positiveFields = <double?>[
      systolic,
      diastolic,
      pulse,
      weight,
      oxygenSaturation,
      respiratoryRate,
    ];
    for (final v in positiveFields) {
      if (v != null && (v <= 0 || v > 1000)) {
        return 'Measurements must be within valid numeric bounds.';
      }
    }
    if (oxygenSaturation != null && oxygenSaturation! > 100) {
      return 'Oxygen saturation cannot exceed 100%.';
    }
    if (temperature != null && (temperature! < -100 || temperature! > 150)) {
      return 'Temperature is outside valid numeric bounds.';
    }
    return null;
  }

  Map<String, num> toWireJson() {
    final map = <String, num>{};
    if (systolic != null) map['systolic'] = systolic!;
    if (diastolic != null) map['diastolic'] = diastolic!;
    if (pulse != null) map['pulse'] = pulse!;
    if (temperature != null) map['temperature'] = temperature!;
    if (weight != null) map['weight'] = weight!;
    if (oxygenSaturation != null) map['oxygen_saturation'] = oxygenSaturation!;
    if (respiratoryRate != null) map['respiratory_rate'] = respiratoryRate!;
    return map;
  }

  factory RoomingMeasurements.fromJson(Map<String, dynamic> json) {
    double? numVal(String key) {
      final raw = json[key];
      if (raw is num) return raw.toDouble();
      return double.tryParse(raw?.toString() ?? '');
    }

    return RoomingMeasurements(
      systolic: numVal('systolic'),
      diastolic: numVal('diastolic'),
      pulse: numVal('pulse'),
      temperature: numVal('temperature'),
      weight: numVal('weight'),
      oxygenSaturation: numVal('oxygen_saturation'),
      respiratoryRate: numVal('respiratory_rate'),
    );
  }
}

class RoomingBatch {
  const RoomingBatch({
    required this.id,
    required this.measurements,
    required this.method,
    required this.measuredAt,
    required this.recordedAt,
    required this.actorRole,
    this.actorLabel,
  });

  final String id;
  final RoomingMeasurements measurements;
  final RoomingMethod method;
  final DateTime measuredAt;
  final DateTime recordedAt;
  final String actorRole;
  final String? actorLabel;

  factory RoomingBatch.fromJson(Map<String, dynamic> json) {
    final mRaw = json['measurements'];
    final mMap = mRaw is Map<String, dynamic>
        ? mRaw
        : (mRaw is Map ? Map<String, dynamic>.from(mRaw) : <String, dynamic>{});
    return RoomingBatch(
      id: json['id']?.toString() ?? '',
      measurements: RoomingMeasurements.fromJson(mMap),
      method: RoomingMethod.fromWire(json['method']),
      measuredAt: DateTime.tryParse(json['measured_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      recordedAt: DateTime.tryParse(json['recorded_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      actorRole: json['actor_role']?.toString() ?? 'staff',
      actorLabel: json['actor_label']?.toString(),
    );
  }
}

class AppointmentRoomingContext {
  const AppointmentRoomingContext({
    required this.found,
    this.patientId,
    this.patientLabel,
    this.appointmentId,
    this.canRecord = false,
    this.batches = const <RoomingBatch>[],
  });

  final bool found;
  final String? patientId;
  final String? patientLabel;
  final String? appointmentId;
  final bool canRecord;
  final List<RoomingBatch> batches;

  factory AppointmentRoomingContext.fromJson(Map<String, dynamic> json) {
    final found = json['found'] == true;
    if (!found) return const AppointmentRoomingContext(found: false);
    final rawBatches = json['batches'] as List<dynamic>? ?? const <dynamic>[];
    return AppointmentRoomingContext(
      found: true,
      patientId: json['patient_id']?.toString(),
      patientLabel: json['patient_label']?.toString(),
      appointmentId: json['appointment_id']?.toString(),
      canRecord: json['can_record'] == true,
      batches: rawBatches
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => RoomingBatch.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false),
    );
  }
}

class RoomingRepository {
  const RoomingRepository(this._supabase);
  final SupabaseClient _supabase;

  Future<bool> canRecordRooming(String organizationId) async {
    final raw = await _supabase.rpc(
      'api_can_record_appointment_rooming',
      params: <String, dynamic>{'p_organization_id': organizationId.trim()},
    );
    return raw == true;
  }

  Future<AppointmentRoomingContext> getAppointmentRooming({
    required String organizationId,
    required String appointmentId,
  }) async {
    final raw = await _supabase.rpc(
      'api_get_appointment_rooming',
      params: <String, dynamic>{
        'p_organization_id': organizationId.trim(),
        'p_appointment_id': appointmentId.trim(),
      },
    );
    if (raw is Map) {
      return AppointmentRoomingContext.fromJson(Map<String, dynamic>.from(raw));
    }
    return const AppointmentRoomingContext(found: false);
  }

  Future<Map<String, dynamic>> recordRooming({
    required String organizationId,
    required String appointmentId,
    required String patientId,
    required String requestId,
    required RoomingMeasurements measurements,
    required RoomingMethod method,
    DateTime? measuredAt,
  }) async {
    final err = measurements.validate();
    if (err != null) {
      throw ArgumentError(err);
    }
    final raw = await _supabase.rpc(
      'api_record_appointment_rooming',
      params: <String, dynamic>{
        'p_organization_id': organizationId.trim(),
        'p_appointment_id': appointmentId.trim(),
        'p_patient_id': patientId.trim(),
        'p_request_id': requestId.trim(),
        'p_measurements': measurements.toWireJson(),
        'p_method': method.wireValue,
        'p_measured_at': measuredAt?.toUtc().toIso8601String(),
      },
    );
    return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  }
}
