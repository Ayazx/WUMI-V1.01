import 'package:flutter/material.dart' show DateTimeRange;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/timeline_entry.dart';

/// A non-localized fallback used ONLY when a failure escapes the initial page
/// load (whose message is rendered by the screen's `.when(error:)`); every
/// user-initiated call passes the localized string.
const String _fallbackMessage = 'Could not load your timeline.';

/// A typed failure for the medical-timeline read (PAT-01). Carries a user-safe,
/// already-localized message; mirrors [ConsentException]'s shape
/// (`lib/features/consent/data/consent_repository.dart`).
class TimelineException implements Exception {
  const TimelineException(this.message);

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  @override
  String toString() => 'TimelineException: $message';
}

/// Thin wrapper over `public.api_get_my_timeline` (migration …0048) — the ONLY
/// plaintext timeline read path (T-03-09: the RPC decrypts narratives
/// server-side; a direct `encounters.select()` would return ciphertext under
/// caller RLS). NO business logic, NO Riverpod — mirrors [ConsentRepository]'s
/// shape.
class TimelineRepository {
  TimelineRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Loads the caller's own reverse-chronological medical timeline, optionally
  /// filtered by [types] / [range] / [facilityId], paginated by [limit]/[offset].
  ///
  /// [errorMessage] is the already-localized string wrapped into the thrown
  /// [TimelineException] on any failure — a server rejection (`PostgrestException`)
  /// or a connectivity-level failure (the shared `looksOffline` boundary, WR-03).
  /// It is OPTIONAL: the initial page load is surfaced through the notifier's
  /// [AsyncValue] and rendered with the localized string by the screen's
  /// `.when(error:)`, so `build()` need not thread a message through; the
  /// user-initiated filter re-query passes the localized string explicitly.
  /// Non-network unknowns still rethrow.
  Future<List<TimelineEntry>> loadTimeline({
    String? errorMessage,
    List<TimelineEntryType>? types,
    DateTimeRange? range,
    String? facilityId,
    int limit = 50,
    int offset = 0,
  }) async {
    try {
      final result = await _supabase.rpc('api_get_my_timeline', params: {
        'p_types': (types == null || types.isEmpty)
            ? null
            : types.map(TimelineEntry.entryTypeToWire).toList(growable: false),
        'p_from': range?.start.toIso8601String(),
        'p_to': range?.end.toIso8601String(),
        'p_facility_id': facilityId,
        'p_limit': limit,
        'p_offset': offset,
      }) as List<dynamic>;
      return result
          .cast<Map<String, dynamic>>()
          .map(TimelineEntry.fromJson)
          .toList(growable: false);
    } on PostgrestException {
      throw TimelineException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      // WR-03 — the shared connectivity-failure boundary (`looksOffline`):
      // a bare ClientException/SocketException (NOT a PostgrestException) must
      // not escape the repository uncaught (ENGINEERING.md §2 principle 8).
      if (looksOffline(e)) {
        throw TimelineException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }
}
