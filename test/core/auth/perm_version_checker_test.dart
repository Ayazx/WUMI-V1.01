import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/auth/perm_version_checker.dart';
import 'package:wumi_health/core/auth/supabase_provider.dart';
import 'package:wumi_health/features/auth/providers/perm_version_check_state_provider.dart';

// AUTHZ-07 (D-37/D-38) — PermVersionChecker compares the JWT's
// app_metadata.perm_version (cosmetic claim) to a cheap live read; on mismatch
// it calls refreshSession() exactly ONCE to re-run the custom access-token hook.
// The circuit-breaker (permVersionCheckStateProvider, a Riverpod provider, NOT a
// module-level bool — M-5) prevents a refresh loop / concurrent stacking.

class _MockSupabaseClient extends Mock implements SupabaseClient {}

class _MockGoTrueClient extends Mock implements GoTrueClient {}

class _FakeSession extends Fake implements Session {
  _FakeSession(this.accessToken);
  @override
  final String accessToken;
}

/// Builds a minimal unsigned JWT (header.payload.signature) whose
/// `app_metadata.perm_version` is [permVersion]. Signature is a dummy segment —
/// AppClaims.fromJwt never verifies it (the server already signed it; these are
/// cosmetic claims).
String _jwtWithPermVersion(int permVersion) {
  String seg(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final header = seg({'alg': 'HS256', 'typ': 'JWT'});
  final payload = seg({
    'sub': 'user-123',
    'app_metadata': {
      'role': 'doctor',
      'perm_version': permVersion,
      'status': 'active',
    },
  });
  return '$header.$payload.sig';
}

void main() {
  late _MockSupabaseClient client;
  late _MockGoTrueClient auth;

  setUp(() {
    client = _MockSupabaseClient();
    auth = _MockGoTrueClient();
    when(() => client.auth).thenReturn(auth);
  });

  /// Creates a container with the Supabase client overridden to [client].
  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [supabaseClientProvider.overrideWithValue(client)],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// Runs [checkAndRefreshPermVersion] with a real [Ref].
  ///
  /// The function is designed to be called from event handlers (router redirect,
  /// pre-mutation guards), NOT during a provider's build — so we expose the
  /// [Ref] via a trivial provider and invoke the checker AFTER the container is
  /// built (Riverpod forbids mutating one provider while another is building).
  /// [liveVersion] is the value the injected live reader returns (and records
  /// that it was invoked, via [onRead]).
  Future<void> runCheck(
    ProviderContainer container, {
    required int? liveVersion,
    void Function()? onRead,
  }) {
    final refProvider = Provider<Ref>((ref) => ref);
    final ref = container.read(refProvider);
    return checkAndRefreshPermVersion(
      ref,
      liveVersionReader: (_) async {
        onRead?.call();
        return liveVersion;
      },
    );
  }

  group('PermVersionChecker (AUTHZ-07)', () {
    test('does nothing when there is no session', () async {
      when(() => auth.currentSession).thenReturn(null);

      final container = makeContainer();
      var readCount = 0;
      await runCheck(container, liveVersion: 1, onRead: () => readCount++);

      expect(readCount, 0, reason: 'no session → live read must not run');
      verifyNever(() => auth.refreshSession());
    });

    test('does nothing when JWT perm_version matches live version', () async {
      when(() => auth.currentSession)
          .thenReturn(_FakeSession(_jwtWithPermVersion(3)));

      final container = makeContainer();
      var readCount = 0;
      await runCheck(container, liveVersion: 3, onRead: () => readCount++);

      expect(readCount, 1, reason: 'live read runs exactly once');
      verifyNever(() => auth.refreshSession());
    });

    test('calls refreshSession() ONCE on perm_version mismatch', () async {
      when(() => auth.currentSession)
          .thenReturn(_FakeSession(_jwtWithPermVersion(2)));
      when(() => auth.refreshSession())
          .thenAnswer((_) async => AuthResponse());

      final container = makeContainer();
      await runCheck(container, liveVersion: 5);

      verify(() => auth.refreshSession()).called(1);
    });

    test(
        'does not loop on repeated mismatch '
        '(circuit-breaker via permVersionCheckStateProvider)', () async {
      when(() => auth.currentSession)
          .thenReturn(_FakeSession(_jwtWithPermVersion(2)));
      when(() => auth.refreshSession())
          .thenAnswer((_) async => AuthResponse());

      final container = makeContainer();

      // Simulate a refresh already in flight: flip the breaker to true.
      container.read(permVersionCheckStateProvider.notifier).setChecking(true);

      var readCount = 0;
      await runCheck(container, liveVersion: 9, onRead: () => readCount++);

      // Breaker was set → the check short-circuits: no live read, no refresh.
      expect(readCount, 0, reason: 'circuit-breaker short-circuits the check');
      verifyNever(() => auth.refreshSession());
    });

    test('resets the circuit-breaker after a completed check', () async {
      when(() => auth.currentSession)
          .thenReturn(_FakeSession(_jwtWithPermVersion(4)));

      final container = makeContainer();
      await runCheck(container, liveVersion: 4);

      // After the check completes the breaker is back to false (ready for next).
      expect(container.read(permVersionCheckStateProvider), isFalse);
    });

    test('null live perm_version (no coarse-role row) does not refresh',
        () async {
      when(() => auth.currentSession)
          .thenReturn(_FakeSession(_jwtWithPermVersion(2)));
      when(() => auth.refreshSession())
          .thenAnswer((_) async => AuthResponse());

      final container = makeContainer();
      await runCheck(container, liveVersion: null);

      verifyNever(() => auth.refreshSession());
    });
  });

  // AUTHZ-07 (D-37/D-38) — the pure staleness predicate. [PermVersionChecker.isStale]
  // answers "does the JWT's cosmetic perm_version trail the server's?" without any
  // I/O, so the router/guard can decide whether to trigger the single
  // refreshSession(). Local-higher is treated as NOT stale: a local value above the
  // server's is an invalid/transient state (e.g. a stale cache after a downgrade) —
  // refreshing wouldn't help; the live RLS (and a 403 on the next protected call) is
  // the real backstop, never this cosmetic claim.
  group('PermVersionChecker.isStale (AUTHZ-07)', () {
    test('server ahead of local → stale (refresh needed)', () {
      expect(PermVersionChecker.isStale(1, 2), isTrue);
    });

    test('versions equal → not stale (no refresh)', () {
      expect(PermVersionChecker.isStale(2, 2), isFalse);
    });

    test('local ahead of server → not stale (invalid state; 403 is the backstop)',
        () {
      expect(PermVersionChecker.isStale(3, 2), isFalse);
    });
  });
}
