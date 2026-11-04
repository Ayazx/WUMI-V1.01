import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/lab_results_list.dart';

/// A non-localized fallback used ONLY if a failure escapes the initial load (whose
/// message the screen's error state renders); every retry passes the localized string.
const String _fallbackMessage = 'Could not load your results.';

/// A typed failure for the LAB-03 Results-tab read. Carries a user-safe, already
/// localized message; mirrors [LabInboxException].
class LabResultsException implements Exception {
  const LabResultsException(this.message);

  /// User-facing, localized message.
  final String message;

  @override
  String toString() => 'LabResultsException: $message';
}

/// Thin wrapper over the my-work read RPC `api_get_lab_results` (…0088) — the ONLY
/// Results-tab read path (NO business logic, NO Riverpod). RPC-only (SECURITY
/// DEFINER, accepted_by_org-scoped), **NEVER a direct `.select()`** on
/// `diagnostic_reports` (a direct cross-actor select is self-or-bypass → 0 rows).
/// Mirrors [LabInboxRepository]. NOT keepAlive-critical (no claim/write routes
/// through it — this is a read), but provided keepAlive by convention.
class LabResultsRepository {
  LabResultsRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The status-filtered my-work read (`api_get_lab_results`, …0088) — every
  /// diagnostic_report this lab HOLDS (accepted_by_org ∈ its memberships),
  /// App-ID only (D5-31). [statusFilter] is the GROUP key ('draft'|'preliminary'|
  /// 'final', null = all); server-side `p_search` is available but the UI searches
  /// the loaded page client-side (bounded "my work"). Returns a bare jsonb ARRAY.
  Future<LabResultsList> load({
    String? statusFilter,
    String? search,
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_get_lab_results', params: {
        'p_status_filter': statusFilter,
        'p_search': search,
      });
      return LabResultsList.fromRows(result);
    } on PostgrestException {
      throw LabResultsException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw LabResultsException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }
}
