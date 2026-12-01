import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/net/offline_detection.dart';

class LabCriticalSafetyException implements Exception {
  const LabCriticalSafetyException(this.message);

  final String message;

  @override
  String toString() => 'LabCriticalSafetyException: $message';
}

class LabCriticalAlertItem {
  const LabCriticalAlertItem({
    required this.alertId,
    required this.diagnosticReportId,
    required this.patientAppId,
    required this.status,
    required this.escalationLevel,
    this.flaggedAt,
    this.acknowledgedAt,
    this.actionTaken,
  });

  final String alertId;
  final String diagnosticReportId;
  final String patientAppId;
  final String status;
  final int escalationLevel;
  final DateTime? flaggedAt;
  final DateTime? acknowledgedAt;
  final String? actionTaken;

  factory LabCriticalAlertItem.fromJson(Map<String, dynamic> json) =>
      LabCriticalAlertItem(
        alertId: (json['alert_id'] as String?) ?? (json['id'] as String?) ?? '',
        diagnosticReportId: (json['diagnostic_report_id'] as String?) ?? '',
        patientAppId: (json['patient_app_id'] as String?) ?? '',
        status: (json['status'] as String?) ?? 'open',
        escalationLevel: (json['escalation_level'] as num?)?.toInt() ?? 0,
        flaggedAt: json['flagged_at'] is String
            ? DateTime.tryParse(json['flagged_at'] as String)
            : null,
        acknowledgedAt: json['acknowledged_at'] is String
            ? DateTime.tryParse(json['acknowledged_at'] as String)
            : null,
        actionTaken: json['action_taken'] as String?,
      );
}

class LabCriticalAckResult {
  const LabCriticalAckResult({
    required this.alertId,
    required this.status,
    this.alreadyAcknowledged = false,
  });

  final String alertId;
  final String status;
  final bool alreadyAcknowledged;

  factory LabCriticalAckResult.fromJson(Map<String, dynamic> json) =>
      LabCriticalAckResult(
        alertId: (json['alert_id'] as String?) ?? '',
        status: (json['status'] as String?) ?? 'acknowledged',
        alreadyAcknowledged: json['already_acknowledged'] == true,
      );
}

/// Repository for migration 0211 (`api_acknowledge_critical_result`,
/// `api_list_critical_results`, `api_get_lab_tat_report`).
class LabCriticalSafetyRepository {
  const LabCriticalSafetyRepository(this._supabase);

  final SupabaseClient _supabase;

  Future<LabCriticalAckResult> acknowledgeCriticalResult({
    required String alertId,
    required String organizationId,
    required String actionTaken,
    String errorMessage = 'Could not acknowledge critical result.',
  }) async {
    final trimmed = actionTaken.trim();
    if (trimmed.length < 10) {
      throw const LabCriticalSafetyException(
        'Documented clinical action must be at least 10 characters.',
      );
    }
    try {
      final raw = await _supabase.rpc(
        'api_acknowledge_critical_result',
        params: {
          'p_alert_id': alertId,
          'p_organization_id': organizationId,
          'p_action_taken': trimmed,
        },
      );
      return LabCriticalAckResult.fromJson(_asMap(raw));
    } on PostgrestException {
      throw LabCriticalSafetyException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw LabCriticalSafetyException(errorMessage);
      }
      rethrow;
    }
  }

  Future<List<LabCriticalAlertItem>> listCriticalResults({
    required String organizationId,
    String status = 'pending',
    int limit = 50,
    String errorMessage = 'Could not load critical results.',
  }) async {
    try {
      final raw = await _supabase.rpc(
        'api_list_critical_results',
        params: {
          'p_organization_id': organizationId,
          'p_status': status,
          'p_limit': limit,
        },
      );
      final map = _asMap(raw);
      final items = map['items'];
      if (items is! List) return const [];
      return items
          .whereType<Map>()
          .map((m) => LabCriticalAlertItem.fromJson(_asMap(m)))
          .toList(growable: false);
    } on PostgrestException {
      throw LabCriticalSafetyException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw LabCriticalSafetyException(errorMessage);
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> getLabTatReport({
    required String organizationId,
    int days = 14,
    String errorMessage = 'Could not load lab TAT report.',
  }) async {
    try {
      final raw = await _supabase.rpc(
        'api_get_lab_tat_report',
        params: {
          'p_organization_id': organizationId,
          'p_days': days,
        },
      );
      return _asMap(raw);
    } on PostgrestException {
      throw LabCriticalSafetyException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw LabCriticalSafetyException(errorMessage);
      }
      rethrow;
    }
  }

  static Map<String, dynamic> _asMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return raw.map((k, v) => MapEntry(k.toString(), v));
    return const <String, dynamic>{};
  }
}

final labCriticalSafetyRepositoryProvider =
    Provider<LabCriticalSafetyRepository>((ref) {
  return LabCriticalSafetyRepository(ref.watch(supabaseClientProvider));
});
