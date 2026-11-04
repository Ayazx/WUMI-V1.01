import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/access_receipt.dart';

/// A non-localized fallback used ONLY when a failure escapes the initial page
/// load (whose message is rendered by the screen's `.when(error:)`); every
/// user-initiated call (filter re-query / load-more) passes the localized string.
const String _fallbackMessage = 'Could not load your access history.';

/// A typed failure for the access-history read flow (CONSENT-04). Carries a
/// user-safe, already-localized message; mirrors [TimelineException]'s shape
/// (`lib/features/timeline/data/timeline_repository.dart`).
class AccessHistoryException implements Exception {
  const AccessHistoryException(this.message);

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  @override
  String toString() => 'AccessHistoryException: $message';
}

/// Thin wrapper over `public.api_get_my_access_history` (…0054) — the patient's
/// OWN, enriched, owner-scoped access-history receipts ("who accessed / changed
/// MY record, and when", CONSENT-04). NO patient-id parameter to trust (the RPC
/// resolves the caller's own record server-side); NO business logic, NO Riverpod
/// — mirrors [ReportsRepository]'s shape. The audit log stays REVOKE'd; this RPC
/// is the only patient-facing window into it.
class AccessHistoryRepository {
  AccessHistoryRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The page size requested per [loadHistory] call (matches the RPC's
  /// `p_limit` default). A page smaller than this signals the end of the feed.
  static const int pageSize = 50;

  /// Loads one page of the caller's access-history receipts, newest first.
  ///
  /// [filter] maps to the RPC's `p_type` category (all/views/changes/emergency);
  /// [limit]/[offset] paginate (`ORDER BY ts DESC`, the …0018 BRIN index). A
  /// server-side rejection arrives as a [PostgrestException] and is wrapped in a
  /// localized [AccessHistoryException]; a connectivity failure (WR-03) is
  /// wrapped the same way so a raw error never escapes the repository boundary
  /// (the notifier decides whether to show the cached last page or the message).
  Future<List<AccessReceipt>> loadHistory({
    required String? errorMessage,
    AccessFilter filter = AccessFilter.all,
    int limit = pageSize,
    int offset = 0,
  }) async {
    try {
      final result = await _supabase.rpc(
        'api_get_my_access_history',
        params: {
          'p_limit': limit,
          'p_offset': offset,
          'p_type': filter.wire,
        },
      ) as List<dynamic>;
      return result
          .cast<Map<String, dynamic>>()
          .map(AccessReceipt.fromJson)
          .toList(growable: false);
    } on PostgrestException {
      throw AccessHistoryException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      // WR-03 (02-REVIEW.md): a connectivity failure mid-call (a bare
      // ClientException/SocketException, NOT a PostgrestException) must not
      // escape uncaught — mirrors every other repository's shared offline
      // branch (ENGINEERING.md §2 principle 8). Non-network unknowns still rethrow.
      if (looksOffline(e)) {
        throw AccessHistoryException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }
}
