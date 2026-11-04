import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/net/offline_detection.dart';
import '../domain/provider_badge.dart';

/// A typed failure for the provider-badge slice (DF-45). Carries a user-safe,
/// already-localized message; mirrors [ClinicianLookupException]'s shape.
///
/// [isRateLimited] is `true` iff `api_regenerate_provider_badge_token` RAISEd the
/// distinct `rate_limited` (P0001) — the 10/rolling-hour rotation cap (T-04-52).
/// The badge screen surfaces THIS variant with the calm cooldown copy instead of
/// the generic rotate-failed message.
class ProviderBadgeException implements Exception {
  const ProviderBadgeException(this.message, {this.isRateLimited = false});

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  /// True iff the server raised `rate_limited` on a rotation.
  final bool isRateLimited;

  @override
  String toString() => 'ProviderBadgeException: $message';
}

/// Thin Supabase wrapper for the provider-badge RPCs (…0066). NO business logic,
/// NO Riverpod — every ACTION method wraps `_supabase.rpc(...)` in the shared
/// WR-03 offline boundary (a `PostgrestException` → a localized
/// [ProviderBadgeException]; a connectivity failure detected via `looksOffline`;
/// non-network unknowns rethrow). Mirrors [ClinicianLookupRepository].
///
/// The GRANT that follows a scan-resolve is NOT issued here — it reuses the
/// Phase-2 `api_grant_consent` via `ConsentListNotifier.grant` (no forked grant
/// path, T-04-37); this repository only RESOLVES the scanned token to the
/// grantee id that flow consumes.
class ProviderBadgeRepository {
  ProviderBadgeRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The RAISE message `api_regenerate_provider_badge_token` forwards when the
  /// caller trips the rotation rate limit (PostgREST returns the RAISE text
  /// verbatim in `PostgrestException.message`).
  static const String _rateLimitedSignal = 'rate_limited';

  /// Loads (issuing on first call) the caller's OWN provider badge. A LOAD, so
  /// it takes no localized message — a failure propagates to the notifier's
  /// `AsyncError` and the screen renders the generic error via `.when`.
  Future<ProviderBadge> getMyBadge() async {
    final res = await _supabase.rpc('api_get_my_provider_badge')
        as Map<String, dynamic>;
    return ProviderBadge.fromJson(res);
  }

  /// Rotates the caller's badge token (`api_regenerate_provider_badge_token`) and
  /// returns the NEW token. The OLD token stops resolving immediately (T-04-52).
  /// A `rate_limited` RAISE surfaces as [ProviderBadgeException.isRateLimited]
  /// with [rateLimitedMessage] (the distinct cooldown copy).
  Future<String> regenerateBadge({
    required String errorMessage,
    String? rateLimitedMessage,
  }) async {
    try {
      final res = await _supabase.rpc('api_regenerate_provider_badge_token');
      return res as String;
    } on PostgrestException catch (e) {
      if (e.message.contains(_rateLimitedSignal) && rateLimitedMessage != null) {
        throw ProviderBadgeException(rateLimitedMessage, isRateLimited: true);
      }
      throw ProviderBadgeException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) throw ProviderBadgeException(errorMessage);
      rethrow;
    }
  }

  /// Resolves a scanned badge token (`api_resolve_provider_badge`) → the
  /// provider's minimal identity + the `grantee_user_id` the standard grant
  /// consumes. A miss (unknown / rotated / non-clinical owner) returns a
  /// `found=false` [ProviderBadgeGrantee] — never a PHI leak, never an error.
  Future<ProviderBadgeGrantee> resolveBadge(
    String token, {
    required String errorMessage,
  }) async {
    try {
      final res = await _supabase.rpc('api_resolve_provider_badge', params: {
        'p_token': token,
      }) as Map<String, dynamic>;
      return ProviderBadgeGrantee.fromJson(res);
    } on PostgrestException {
      throw ProviderBadgeException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) throw ProviderBadgeException(errorMessage);
      rethrow;
    }
  }
}
