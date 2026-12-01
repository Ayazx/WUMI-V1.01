import 'package:supabase_flutter/supabase_flutter.dart';

import 'analytics_models.dart';

/// Repository wrapping the 0215 analytics RPCs:
/// - `api_get_role_analytics`
/// - `api_get_patient_health_analytics`
/// - `api_get_platform_analytics`
class AnalyticsRepository {
  const AnalyticsRepository(this._supabase);

  final SupabaseClient _supabase;

  Future<RoleAnalyticsData> getRoleAnalytics({
    required String facilityId,
    required String roleView,
    int days = 14,
  }) async {
    final raw = await _supabase.rpc(
      'api_get_role_analytics',
      params: {
        'p_organization_id': facilityId,
        'p_role_view': roleView,
        'p_days': days,
      },
    );
    return RoleAnalyticsData.fromJson(_normalizeJsonMap(raw));
  }

  Future<PatientHealthAnalyticsData> getPatientHealthAnalytics({
    String? patientId,
    int days = 90,
  }) async {
    final raw = await _supabase.rpc(
      'api_get_patient_health_analytics',
      params: {
        'p_patient_id': patientId,
        'p_days': days,
      },
    );
    return PatientHealthAnalyticsData.fromJson(_normalizeJsonMap(raw));
  }

  Future<PlatformAnalyticsData> getPlatformAnalytics({int days = 30}) async {
    final raw = await _supabase.rpc(
      'api_get_platform_analytics',
      params: {
        'p_days': days,
      },
    );
    return PlatformAnalyticsData.fromJson(_normalizeJsonMap(raw));
  }

  static Map<String, dynamic> _normalizeJsonMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    return const <String, dynamic>{};
  }
}
