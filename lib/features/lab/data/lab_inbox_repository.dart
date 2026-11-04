import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/lab_inbox.dart';

/// A non-localized fallback used ONLY if a failure escapes the initial page load
/// (whose message the screen's error state renders); every user-initiated
/// retry / action passes the localized string.
const String _fallbackMessage = 'Could not load the lab inbox.';

/// A typed failure for the LAB-02 inbox read + claim. Carries a user-safe,
/// already-localized message; mirrors [WorklistException]'s shape.
class LabInboxException implements Exception {
  const LabInboxException(this.message);

  /// User-facing, localized message.
  final String message;

  @override
  String toString() => 'LabInboxException: $message';
}

/// The outcome of an atomic claim (`api_accept_service_request`, …0079). A LOSING
/// claim (another lab got there first) is **NOT** an error — the RPC RETURNs
/// `{claimed:false, reason:'already_accepted'}` (it never RAISEs — the …0042
/// Rule-1 lesson), so it surfaces as [claimed]==false, not a thrown exception. The
/// caller shows "Another lab just accepted this order" and reconciles the row away.
class LabAcceptResult {
  const LabAcceptResult({required this.claimed, this.reason});

  final bool claimed;
  final String? reason;

  factory LabAcceptResult.fromJson(Map<String, dynamic> json) => LabAcceptResult(
        claimed: json['claimed'] == true,
        reason: json['reason'] as String?,
      );
}

/// Thin wrapper over the lab-inbox RPCs (…0076/…0079) — the ONLY inbox read/claim
/// path (NO business logic, NO Riverpod). Both calls go through the SECURITY
/// DEFINER RPCs, **NEVER a direct `.select()`** on `service_requests` (a direct
/// cross-actor select is self-or-bypass → 0 rows + skips the audit). This is also
/// the **keepAlive** surface the inline **Accept** routes through — never an
/// autoDispose notifier method from a transient row (the DF-56/DF-63 disposed-Ref
/// foot-gun, T-05-13). Mirrors [WorklistRepository].
class LabInboxRepository {
  LabInboxRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The reconcile-list read (`api_get_lab_inbox`, …0076) — a MINIMAL name-free
  /// projection (App-ID · test · priority · time · status · accepted, D5-31),
  /// sorted stat→urgent→routine then oldest-first server-side (D5-04). Returns a
  /// bare jsonb ARRAY (…0076 projects a top-level array).
  Future<LabInbox> load({String? errorMessage}) async {
    try {
      final result = await _supabase.rpc('api_get_lab_inbox');
      return LabInbox.fromRows(result);
    } on PostgrestException {
      throw LabInboxException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw LabInboxException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }

  /// Claims an order via the atomic idempotent `api_accept_service_request`
  /// (…0079). The acting lab org defaults to the caller's primary lab membership
  /// server-side (null arg). The LOSER RETURNs `{claimed:false}` (not an
  /// exception) — surfaced as [LabAcceptResult.claimed]==false, never thrown. A
  /// transport / permission failure throws the localized [LabInboxException].
  Future<LabAcceptResult> accept(
    String serviceRequestId, {
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_accept_service_request', params: {
        'p_service_request_id': serviceRequestId,
      }) as Map<String, dynamic>;
      return LabAcceptResult.fromJson(result);
    } on PostgrestException {
      throw LabInboxException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw LabInboxException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }
}
