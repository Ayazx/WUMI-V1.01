import 'package:supabase_flutter/supabase_flutter.dart';

import 'care_plan_models.dart';

/// Repository wrapping the 0217 chronic care plans RPCs:
/// - `api_create_care_plan`
/// - `api_list_patient_care_plans`
/// - `api_list_my_care_plans`
/// - `api_update_care_plan`
class CarePlanRepository {
  const CarePlanRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Creates a chronic care plan via `api_create_care_plan` and returns its UUID.
  Future<String> createCarePlan({
    required String patientId,
    required String facilityId,
    required String title,
    required CarePlanCategory category,
    required String targetMetric,
    required String targetValue,
    required String careInstructions,
    String? conditionCode,
    String? currentValue,
    int reviewIntervalDays = 30,
    DateTime? nextReviewDate,
  }) async {
    final trimmedCondition = conditionCode?.trim();
    final trimmedCurrent = currentValue?.trim();

    final raw = await _supabase.rpc(
      'api_create_care_plan',
      params: <String, dynamic>{
        'p_patient_id': patientId.trim(),
        'p_facility_id': facilityId.trim(),
        'p_title': title.trim(),
        'p_category': category.wireValue,
        'p_target_metric': targetMetric.trim(),
        'p_target_value': targetValue.trim(),
        'p_care_instructions': careInstructions.trim(),
        'p_condition_code':
            (trimmedCondition != null && trimmedCondition.isNotEmpty)
                ? trimmedCondition
                : null,
        'p_current_value':
            (trimmedCurrent != null && trimmedCurrent.isNotEmpty)
                ? trimmedCurrent
                : null,
        'p_review_interval_days': reviewIntervalDays,
        'p_next_review_date':
            nextReviewDate != null ? _formatIsoDate(nextReviewDate) : null,
      },
    );
    return raw?.toString() ?? '';
  }

  /// Lists chronic care plans for a patient via `api_list_patient_care_plans`.
  Future<List<ClinicalCarePlan>> listPatientCarePlans({
    required String patientId,
    String? facilityId,
  }) async {
    final trimmedFacility = facilityId?.trim();
    final raw = await _supabase.rpc(
      'api_list_patient_care_plans',
      params: <String, dynamic>{
        'p_patient_id': patientId.trim(),
        'p_facility_id':
            (trimmedFacility != null && trimmedFacility.isNotEmpty)
                ? trimmedFacility
                : null,
      },
    );
    return _parsePlanList(raw);
  }

  /// Lists the signed-in patient's own care plans across all facilities via
  /// `api_list_my_care_plans`.
  Future<List<ClinicalCarePlan>> listMyCarePlans() async {
    final raw = await _supabase.rpc('api_list_my_care_plans');
    return _parsePlanList(raw);
  }

  /// Updates mutable fields on an existing care plan via `api_update_care_plan`
  /// and returns the updated [ClinicalCarePlan].
  Future<ClinicalCarePlan> updateCarePlan({
    required String planId,
    required String facilityId,
    CarePlanStatus? status,
    String? currentValue,
    DateTime? nextReviewDate,
    String? careInstructions,
  }) async {
    final trimmedInstructions = careInstructions?.trim();
    final raw = await _supabase.rpc(
      'api_update_care_plan',
      params: <String, dynamic>{
        'p_plan_id': planId.trim(),
        'p_facility_id': facilityId.trim(),
        'p_status': status?.wireValue,
        'p_current_value': currentValue,
        'p_next_review_date':
            nextReviewDate != null ? _formatIsoDate(nextReviewDate) : null,
        'p_care_instructions':
            (trimmedInstructions != null && trimmedInstructions.isNotEmpty)
                ? trimmedInstructions
                : null,
      },
    );
    return ClinicalCarePlan.fromJson(_normalizeJsonMap(raw));
  }

  static List<ClinicalCarePlan> _parsePlanList(Object? raw) {
    if (raw is! List) return const <ClinicalCarePlan>[];
    return raw
        .whereType<Map>()
        .map((row) => ClinicalCarePlan.fromJson(_normalizeJsonMap(row)))
        .where((p) => p.id.isNotEmpty)
        .toList(growable: false);
  }

  static Map<String, dynamic> _normalizeJsonMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    return const <String, dynamic>{};
  }

  static String _formatIsoDate(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
}
