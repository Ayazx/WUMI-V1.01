import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/net/offline_detection.dart';

/// Coded override reasons enforced by migration 0212's CHECK constraint.
enum SafetyHoldOverrideCode {
  prescriberConfirmed('prescriber_confirmed', 'Prescriber confirmed'),
  allergyHistoryReviewed('allergy_history_reviewed', 'Allergy history reviewed'),
  benefitOutweighsRisk('benefit_outweighs_risk', 'Benefit outweighs risk'),
  monitoringPlanInPlace('monitoring_plan_in_place', 'Monitoring plan in place'),
  other('other', 'Other clinical rationale');

  const SafetyHoldOverrideCode(this.wire, this.label);

  final String wire;
  final String label;
}

class PharmacySafetyHoldException implements Exception {
  const PharmacySafetyHoldException(this.message);

  final String message;

  @override
  String toString() => 'PharmacySafetyHoldException: $message';
}

class MedicationSafetyHoldResult {
  const MedicationSafetyHoldResult({
    required this.hold,
    this.holdId,
    this.status,
    this.resultDigest,
    this.alreadyHeld = false,
  });

  final bool hold;
  final String? holdId;
  final String? status;
  final String? resultDigest;
  final bool alreadyHeld;

  factory MedicationSafetyHoldResult.fromJson(Map<String, dynamic> json) =>
      MedicationSafetyHoldResult(
        hold: json['hold'] == true,
        holdId: json['hold_id'] as String?,
        status: json['status'] as String?,
        resultDigest: json['result_digest'] as String?,
        alreadyHeld: json['already_held'] == true,
      );
}

class SafetyHoldOverrideResult {
  const SafetyHoldOverrideResult({
    required this.overridden,
    required this.holdId,
    this.resultDigest,
    this.overrideExpiresAt,
  });

  final bool overridden;
  final String holdId;
  final String? resultDigest;
  final DateTime? overrideExpiresAt;

  factory SafetyHoldOverrideResult.fromJson(Map<String, dynamic> json) =>
      SafetyHoldOverrideResult(
        overridden: json['overridden'] == true,
        holdId: (json['hold_id'] as String?) ?? '',
        resultDigest: json['result_digest'] as String?,
        overrideExpiresAt: json['override_expires_at'] is String
            ? DateTime.tryParse(json['override_expires_at'] as String)
            : null,
      );
}

/// Repository for migration 0212 (`api_place_medication_safety_hold`,
/// `api_override_medication_safety_hold`, `api_list_medication_safety_holds`).
class PharmacySafetyHoldRepository {
  const PharmacySafetyHoldRepository(this._supabase);

  final SupabaseClient _supabase;

  Future<MedicationSafetyHoldResult> placeSafetyHold({
    required String medicationRequestId,
    required String organizationId,
    List<String>? dispensedIngredientRxcuis,
    String errorMessage = 'Could not evaluate medication safety hold.',
  }) async {
    try {
      final raw = await _supabase.rpc(
        'api_place_medication_safety_hold',
        params: {
          'p_medication_request_id': medicationRequestId,
          'p_organization_id': organizationId,
          'p_dispensed_ingredient_rxcuis': dispensedIngredientRxcuis,
        },
      );
      return MedicationSafetyHoldResult.fromJson(_asMap(raw));
    } on PostgrestException {
      throw PharmacySafetyHoldException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw PharmacySafetyHoldException(errorMessage);
      }
      rethrow;
    }
  }

  /// Overrides an active safety hold with a coded reason, >=20-character
  /// clinical rationale, and step-up password verification (migration 0212).
  Future<SafetyHoldOverrideResult> overrideSafetyHold({
    required String holdId,
    required String organizationId,
    required SafetyHoldOverrideCode codedReason,
    required String overrideReason,
    required String stepupPassword,
    String errorMessage = 'Could not override medication safety hold.',
  }) async {
    final trimmed = overrideReason.trim();
    if (trimmed.length < 20) {
      throw const PharmacySafetyHoldException(
        'Clinical override rationale must be at least 20 characters.',
      );
    }
    if (stepupPassword.isEmpty) {
      throw const PharmacySafetyHoldException(
        'Step-up password verification is required.',
      );
    }
    try {
      final raw = await _supabase.rpc(
        'api_override_medication_safety_hold',
        params: {
          'p_hold_id': holdId,
          'p_organization_id': organizationId,
          'p_coded_reason': codedReason.wire,
          'p_override_reason': trimmed,
          'p_stepup_password': stepupPassword,
        },
      );
      return SafetyHoldOverrideResult.fromJson(_asMap(raw));
    } on PostgrestException {
      throw PharmacySafetyHoldException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw PharmacySafetyHoldException(errorMessage);
      }
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> listSafetyHolds({
    required String organizationId,
    String status = 'open',
    int limit = 50,
    String errorMessage = 'Could not load medication safety holds.',
  }) async {
    try {
      final raw = await _supabase.rpc(
        'api_list_medication_safety_holds',
        params: {
          'p_organization_id': organizationId,
          'p_status': status,
          'p_limit': limit,
        },
      );
      final map = _asMap(raw);
      final holds = map['holds'] ?? map['items'];
      if (holds is! List) return const [];
      return holds.whereType<Map>().map(_asMap).toList(growable: false);
    } on PostgrestException {
      throw PharmacySafetyHoldException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw PharmacySafetyHoldException(errorMessage);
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

final pharmacySafetyHoldRepositoryProvider =
    Provider<PharmacySafetyHoldRepository>((ref) {
  return PharmacySafetyHoldRepository(ref.watch(supabaseClientProvider));
});
