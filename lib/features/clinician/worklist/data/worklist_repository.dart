import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/net/offline_detection.dart';
import '../domain/worklist_summary.dart';

/// A non-localized fallback used ONLY if a failure escapes the initial page load
/// (whose message is rendered by the screen's error state); every user-initiated
/// retry / action passes the localized string.
const String _fallbackMessage = 'Could not load your worklist.';

/// A typed failure for the D4-02 worklist read + cancel. Carries a user-safe,
/// already-localized message; mirrors [ClinicianRecordException]'s shape.
class WorklistException implements Exception {
  const WorklistException(this.message);

  /// User-facing, localized message.
  final String message;

  @override
  String toString() => 'WorklistException: $message';
}

/// Thin wrapper over the D4-02 worklist RPCs — the ONLY audited read path for a
/// clinician's daily worklist (NO business logic, NO Riverpod). Both calls go
/// through the SECURITY DEFINER RPCs, NEVER a direct `.select()` (a direct
/// cross-actor select is self-or-bypass → 0 rows + skips the audit, T-04-29).
/// Mirrors [ClinicianRecordRepository]'s shape.
class WorklistRepository {
  WorklistRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Loads the worklist via `api_get_clinician_worklist` (…0064). [organizationId]
  /// scopes to a specific acting facility (D4-04 picker); null defaults to the
  /// clinician's primary membership server-side. The read is AUDITED
  /// (purpose-of-use='administrative') + posture/vault-scoped.
  Future<WorklistSummary> loadWorklist({
    String? organizationId,
    String? errorMessage,
  }) async {
    try {
      // MASTER-007: the RPC no longer picks a first membership on NULL. Resolve one valid facility
      // here instead; with several, fail with a sentence that asks for an explicit choice rather than
      // silently showing a different facility's work.
      var resolved = organizationId;
      if (resolved == null) {
        final rows = await _supabase.rpc('api_get_my_facilities') as List<dynamic>?;
        if (rows != null && rows.length > 1) {
          throw const WorklistException(
              'Select one facility before opening the worklist');
        }
        if (rows?.length == 1) {
          resolved = (rows!.first as Map<String, dynamic>)['organization_id'] as String?;
        }
      }
      final result = await _supabase.rpc('api_get_clinician_worklist', params: {
        'p_organization_id': resolved,
      }) as Map<String, dynamic>;
      return WorklistSummary.fromJson(result);
    } on PostgrestException {
      throw WorklistException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw WorklistException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }

  /// Cancels a placed order BEFORE a lab picks it up via
  /// `api_cancel_service_request` (…0064). Online-only (D4-32) — no outbox; the
  /// worklist is refreshed by the notifier on success. A server rejection (already
  /// picked up / not authorized) surfaces as the localized [errorMessage].
  Future<void> cancelOrder(
    String serviceRequestId, {
    String? errorMessage,
  }) async {
    try {
      await _supabase.rpc('api_cancel_service_request', params: {
        'p_service_request_id': serviceRequestId,
      });
    } on PostgrestException {
      throw WorklistException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw WorklistException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }
}
