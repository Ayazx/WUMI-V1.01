import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/pharmacy_prescriptions_list.dart';

/// A non-localized fallback used ONLY if a failure escapes the initial load (whose
/// message the screen's error state renders); every retry passes the localized string.
const String _fallbackMessage = 'Could not load your prescriptions.';

/// A typed failure for the RX-04 Prescriptions-tab read. Carries a user-safe, already
/// localized message; mirrors [LabResultsException].
class PharmacyPrescriptionsException implements Exception {
  const PharmacyPrescriptionsException(this.message);

  /// User-facing, localized message.
  final String message;

  @override
  String toString() => 'PharmacyPrescriptionsException: $message';
}

/// Thin wrapper over the my-work read RPC `api_get_pharmacy_prescriptions` (…0106) —
/// the ONLY Prescriptions-tab read path (NO business logic, NO Riverpod). RPC-only
/// (SECURITY DEFINER, accepted_by_org-scoped — the WHERE IS the D6-28 boundary),
/// **NEVER a direct `.select()`** on `medication_requests` (a direct pharmacy select
/// hits the masked feed / patient-self RLS → wrong rows). Mirrors
/// [LabResultsRepository]. Provided keepAlive by convention (no claim/write routes
/// through it — this is a read).
class PharmacyPrescriptionsRepository {
  PharmacyPrescriptionsRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The lane-filtered my-work read (`api_get_pharmacy_prescriptions`, …0106) — every
  /// claimed script this pharmacy holds, laned [laneFilter]
  /// (`pending`|`partially_filled`|`dispensed`|`declined`). The server-side `p_search`
  /// is available but the UI searches the loaded page client-side (bounded "my work").
  /// Returns a bare jsonb ARRAY.
  Future<PharmacyPrescriptionsList> load({
    required String laneFilter,
    String? search,
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_get_pharmacy_prescriptions', params: {
        'p_filter': laneFilter,
        'p_search': search,
      });
      return PharmacyPrescriptionsList.fromRows(result);
    } on PostgrestException {
      throw PharmacyPrescriptionsException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw PharmacyPrescriptionsException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }
}
