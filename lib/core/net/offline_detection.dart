import 'package:http/http.dart' as http;

/// Returns `true` when [error] indicates the device could not reach the
/// server at all (a connectivity-level failure), as opposed to a server-side
/// rejection — which always arrives as a typed `PostgrestException` from the
/// Supabase client and is therefore never routed through this check.
///
/// Single source of truth for every repository's offline detection (WR-03 /
/// IN-02, 02-REVIEW.md) — `ClaimRepository`, `PatientRepository`, and
/// `ConsentRepository` all share this helper so a hardening change lands
/// everywhere at once (ENGINEERING.md §2 principle 8).
///
/// Detection is TYPED-first (the IN-02 hardening): Supabase's underlying
/// `package:http` client surfaces every network-level failure as an
/// [http.ClientException] on all platforms — on dart:io, `IOClient` wraps
/// `SocketException`/`HttpException` in a `ClientException` subclass
/// (`_ClientSocketException`, http ≥1.2), and the browser client throws
/// `ClientException` directly — so the `is` check survives `toString()`
/// formatting changes across SDK/package upgrades. The string heuristic
/// remains ONLY as a last-resort fallback for exception types thrown outside
/// the http client entirely (e.g. a raw `SocketException` escaping from a
/// lower layer such as the realtime socket), whose text is not contractual.
///
/// NOTE (IN-02): callers that want a first-class "you're offline" signal
/// BEFORE issuing the request can pair this with connectivity_plus's
/// `checkConnectivity()` pre-call check (see `OutboxReplayService._isOnline`);
/// this helper covers the "radio says online but the request still failed"
/// case that a pre-call check can never catch.
bool looksOffline(Object error) {
  if (error is http.ClientException) return true;
  final text = error.toString().toLowerCase();
  return text.contains('socketexception') ||
      text.contains('failed host lookup') ||
      text.contains('connection failed') ||
      text.contains('clientexception');
}
