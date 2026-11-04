import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/trend_series.dart';

/// A typed failure for the trends read flows (PAT-03). Carries a user-safe,
/// already-localized message; mirrors [ConsentException]'s shape
/// (`lib/features/consent/data/consent_repository.dart`).
class TrendsException implements Exception {
  const TrendsException(this.message);

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  @override
  String toString() => 'TrendsException: $message';
}

/// Thin wrapper over `public.api_get_my_trends` / `api_get_my_trend_series`
/// (migration …0052 — the ONLY trends read path; T-03-16). NO business logic,
/// NO Riverpod — mirrors [ConsentRepository]'s shape. The RPCs are owner-scoped
/// (they resolve the caller's own patient server-side), so there is no
/// patient-id parameter to pass or trust.
class TrendsRepository {
  TrendsRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Loads the caller's chartable metrics (each a distinct (code, unit) with ≥2
  /// same-unit readings) via `api_get_my_trends`. [errorMessage] is the
  /// localized string surfaced on a Postgrest/offline failure.
  Future<List<TrendSummary>> loadTrends({required String errorMessage}) async {
    try {
      final result = await _supabase.rpc('api_get_my_trends') as List<dynamic>;
      return result
          .cast<Map<String, dynamic>>()
          .map(TrendSummary.fromJson)
          .toList(growable: false);
    } on PostgrestException {
      throw TrendsException(errorMessage);
    } catch (e) {
      // WR-03: a connectivity failure mid-call (bare ClientException/
      // SocketException, NOT a PostgrestException) must not escape the
      // repository boundary uncaught — mirrors ConsentRepository's shared
      // offline branch (ENGINEERING.md §2 principle 8). Non-network unknowns rethrow.
      if (looksOffline(e)) {
        throw TrendsException(errorMessage);
      }
      rethrow;
    }
  }

  /// Loads the full ordered series + band + low/avg/high for ONE metric via
  /// `api_get_my_trend_series`. [code]/[unit] identify the metric (the RPC's
  /// `p_code`/`p_unit`); [errorMessage] is the localized failure string.
  Future<TrendSeries> loadSeries({
    required String code,
    required String unit,
    required String errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc(
        'api_get_my_trend_series',
        params: {'p_code': code, 'p_unit': unit},
      ) as Map<String, dynamic>;
      return TrendSeries.fromJson(result);
    } on PostgrestException {
      throw TrendsException(errorMessage);
    } catch (e) {
      // WR-03 — same connectivity-failure boundary as [loadTrends].
      if (looksOffline(e)) {
        throw TrendsException(errorMessage);
      }
      rethrow;
    }
  }
}
