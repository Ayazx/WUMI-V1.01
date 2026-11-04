import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/coded_item.dart';

/// A typed failure for the coded-catalog search (D3-14/15). Carries a user-safe,
/// already-localized message; mirrors [ConsentException]'s shape
/// (`lib/features/consent/data/consent_repository.dart`).
class CodedCatalogException implements Exception {
  const CodedCatalogException(this.message);

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  @override
  String toString() => 'CodedCatalogException: $message';
}

/// The minimum query length before a search hits the network — typing 1
/// character returns nothing (no query spam). The server ALSO guards a blank
/// query, so this is a client-side courtesy, not the security boundary.
const int kCodedSearchMinChars = 2;

/// Thin wrapper over `public.api_search_codes` (migration …0051) — the "search,
/// not free-type" coded-catalog lookup (D3-14/15). NO business logic, NO
/// Riverpod — mirrors [ConsentRepository]'s shape.
///
/// The RPC returns ONLY seeded rows of the requested [system] (never leaks
/// another system's codes, never a fabricated SNOMED — DF-43); the medical-info
/// "other / not listed" free-note fallback covers any substance/condition the
/// curated catalog omits.
class CodedCatalogRepository {
  CodedCatalogRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Searches the [system] catalog for rows whose display matches [query]
  /// (substring, case-insensitive). Returns `const []` for a query shorter than
  /// [kCodedSearchMinChars] (no network call). [errorMessage] is the
  /// already-localized string wrapped into the thrown [CodedCatalogException] on
  /// a server rejection or a connectivity-level failure (the shared
  /// `looksOffline` boundary, WR-03). Non-network unknowns still rethrow.
  Future<List<CodedItem>> searchCodes({
    required String system,
    required String query,
    required String errorMessage,
    int limit = 20,
  }) async {
    final trimmed = query.trim();
    if (trimmed.length < kCodedSearchMinChars) return const [];

    try {
      final result = await _supabase.rpc('api_search_codes', params: {
        'p_system': system,
        'p_query': trimmed,
        'p_limit': limit,
      }) as List<dynamic>;
      return result
          .cast<Map<String, dynamic>>()
          .map(CodedItem.fromJson)
          .toList(growable: false);
    } on PostgrestException {
      throw CodedCatalogException(errorMessage);
    } catch (e) {
      // WR-03 — the shared connectivity-failure boundary (`looksOffline`): a bare
      // ClientException/SocketException (NOT a PostgrestException) must not
      // escape the repository uncaught (ENGINEERING.md §2 principle 8).
      if (looksOffline(e)) {
        throw CodedCatalogException(errorMessage);
      }
      rethrow;
    }
  }
}
