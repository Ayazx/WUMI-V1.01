import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/providers/perm_version_check_state_provider.dart';
import 'auth_claims.dart';
import 'supabase_provider.dart';

/// Reads the caller's CURRENT server-side perm_version (or null when the caller
/// has no coarse-role row yet). Defaults to the `public.api_get_perm_version`
/// RPC; injectable so unit tests can supply the live value without mocking the
/// PostgREST builder chain.
typedef LivePermVersionReader = Future<int?> Function(SupabaseClient supabase);

/// The production live read: a single-integer RPC against the public wrapper
/// (migration 015). authz.user_coarse_roles is not PostgREST-exposed, so this
/// wrapper is the only client surface for the value.
Future<int?> _rpcPermVersionReader(SupabaseClient supabase) async {
  final result = await supabase.rpc('api_get_perm_version');
  return _asIntOrNull(result);
}

/// Compares the access-token JWT's `perm_version` against a cheap live read and,
/// on mismatch, calls `refreshSession()` exactly ONCE to re-mint the JWT with
/// fresh cosmetic claims (AUTHZ-07, D-37/D-38).
///
/// Flow:
///   1. If a refresh is already in flight (circuit-breaker
///      [permVersionCheckStateProvider] == true) → return immediately. This is
///      what prevents concurrent callers (GoRouter redirect + a protected
///      mutation firing together) from stacking multiple refresh calls.
///   2. Read the current session; if none → return (nothing to check).
///   3. Decode `app_metadata.perm_version` from the JWT ([AppClaims]).
///   4. Live read the server's current perm_version via the
///      `public.api_get_perm_version` RPC (authz is not PostgREST-exposed;
///      migration 015 is the only client surface for this integer).
///   5. If the live value is non-null and differs from the JWT value → call
///      `auth.refreshSession()` ONCE. The custom hook re-runs and re-stamps the
///      claim; RLS was already enforcing the new state, so this is purely to
///      update the cosmetic UI (AUTHZ-07 is satisfied by construction).
///   6. ALWAYS reset the circuit-breaker in `finally`.
///
/// Never throws — any error (offline, RPC failure) is caught and logged so a
/// staleness check can never break navigation or a mutation.
///
/// [liveVersionReader] is injectable for tests (defaults to the real RPC).
Future<void> checkAndRefreshPermVersion(
  Ref ref, {
  LivePermVersionReader liveVersionReader = _rpcPermVersionReader,
}) async {
  final breaker = ref.read(permVersionCheckStateProvider.notifier);

  // (1) Circuit-breaker: a refresh is already running — do not stack another.
  if (ref.read(permVersionCheckStateProvider)) return;

  final supabase = ref.read(supabaseClientProvider);
  final session = supabase.auth.currentSession;
  if (session == null) return; // (2) no session → nothing to reconcile

  breaker.setChecking(true);
  try {
    // (3) Cosmetic perm_version from the JWT.
    final jwtPermVersion = AppClaims.fromJwt(session.accessToken).permVersion;

    // (4) Cheap live read — a single integer via the public wrapper.
    final livePermVersion = await liveVersionReader(supabase);

    // (5) Reconcile. A null live value means "no coarse-role row yet"
    // (pre-signup-trigger); do nothing rather than spuriously refresh.
    if (livePermVersion != null && livePermVersion != jwtPermVersion) {
      await supabase.auth.refreshSession();
    }
  } catch (e) {
    // Offline / RPC error / transient auth error — never propagate.
    if (kDebugMode) {
      debugPrint('[perm_version] op=staleness_check refusal_code=${e.runtimeType}');
    }
  } finally {
    // (6) Always release the breaker so the next check can run.
    breaker.setChecking(false);
  }
}

int? _asIntOrNull(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

/// The pure staleness predicate behind [checkAndRefreshPermVersion] (AUTHZ-07,
/// D-37/D-38). Kept I/O-free and static so a router redirect / pre-mutation guard
/// can cheaply decide whether a single `refreshSession()` is warranted without
/// touching Supabase or Riverpod.
abstract final class PermVersionChecker {
  /// Whether the JWT's cosmetic [localVersion] trails the server's
  /// [serverVersion] and the access token should be refreshed.
  ///
  /// Returns true ONLY when the server is strictly ahead (`serverVersion >
  /// localVersion`). The local-higher case (`localVersion > serverVersion`) is an
  /// invalid/transient state — a stale local cache after a downgrade, or a race —
  /// and is treated as NOT stale: re-minting the JWT would not reconcile it, and
  /// the live RLS (plus a 403 on the next protected call) is the authoritative
  /// backstop, never this cosmetic claim. Equal versions are not stale.
  static bool isStale(int localVersion, int serverVersion) =>
      serverVersion > localVersion;
}
