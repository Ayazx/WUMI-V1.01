import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/auth/supabase_provider.dart';
import 'package:wumi_health/features/auth/providers/perm_version_check_state_provider.dart';
import 'package:wumi_health/features/auth/providers/perm_version_refresher_provider.dart';

// DC-2 / AUTHZ-07 (E6) — the NEW PermVersionRefresher wires the previously
// call-site-less checkAndRefreshPermVersion into production. run() delegates to
// the checker using the Notifier's own Ref, so the WidgetRef-only awaiting-
// approval screen + the app.dart resumed hook can fire it.
//
// These tests drive run() END-TO-END through the real (default RPC) live reader:
// the live perm_version is supplied by stubbing supabase.rpc('api_get_perm_version'),
// exactly as the production _rpcPermVersionReader reads it. No real-time Timer is
// used anywhere — the 15s poll just re-invokes this same run(), proven safe to fire
// repeatedly by the breaker-release assertion below.

class _MockSupabaseClient extends Mock implements SupabaseClient {}

class _MockGoTrueClient extends Mock implements GoTrueClient {}

class _FakeSession extends Fake implements Session {
  _FakeSession(this.accessToken);
  @override
  final String accessToken;
}

/// `supabase.rpc(...)` returns a [PostgrestFilterBuilder], which is awaitable.
/// The checker does `await supabase.rpc('api_get_perm_version')`, so the stub
/// must return something awaitable that resolves to the live integer. Mirrors
/// the `_FakeRpcBuilder` pattern in biometric_provider_test.dart.
class _FakeRpcBuilder extends Fake implements PostgrestFilterBuilder<dynamic> {
  _FakeRpcBuilder(this._value);
  final dynamic _value;

  @override
  Future<R> then<R>(FutureOr<R> Function(dynamic) onValue,
          {Function? onError}) =>
      Future<dynamic>.value(_value).then(onValue, onError: onError);

  @override
  Future<dynamic> catchError(Function onError, {bool Function(Object)? test}) =>
      Future<dynamic>.value(_value).catchError(onError, test: test);

  @override
  Stream<dynamic> asStream() => Future<dynamic>.value(_value).asStream();

  @override
  Future<dynamic> whenComplete(FutureOr<void> Function() action) =>
      Future<dynamic>.value(_value).whenComplete(action);

  @override
  Future<dynamic> timeout(Duration timeLimit,
          {FutureOr<dynamic> Function()? onTimeout}) =>
      Future<dynamic>.value(_value).timeout(timeLimit, onTimeout: onTimeout);
}

/// Builds a minimal unsigned JWT whose `app_metadata.perm_version` is
/// [permVersion]. AppClaims.fromJwt never verifies the signature (cosmetic
/// claims) — copied from perm_version_checker_test.dart.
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

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [supabaseClientProvider.overrideWithValue(client)],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// Stub the production live read: `supabase.rpc('api_get_perm_version')`
  /// resolves to [liveVersion] (the checker coerces it to int?).
  void stubLiveVersion(int? liveVersion) {
    when(() => client.rpc('api_get_perm_version'))
        .thenAnswer((_) => _FakeRpcBuilder(liveVersion));
  }

  group('PermVersionRefresher (DC-2 / AUTHZ-07)', () {
    test('run() refreshes the session ONCE on a perm_version mismatch',
        () async {
      // JWT says perm_version 2; the server (live read) says 5 → stale → refresh.
      when(() => auth.currentSession)
          .thenReturn(_FakeSession(_jwtWithPermVersion(2)));
      when(() => auth.refreshSession())
          .thenAnswer((_) async => AuthResponse());
      stubLiveVersion(5);

      final container = makeContainer();
      await container.read(permVersionRefresherProvider.notifier).run();

      verify(() => auth.refreshSession()).called(1);
    });

    test('run() does NOT refresh when the JWT matches the live version',
        () async {
      // JWT 3 vs live 3 → in sync → the live read runs but no refresh fires.
      when(() => auth.currentSession)
          .thenReturn(_FakeSession(_jwtWithPermVersion(3)));
      when(() => auth.refreshSession())
          .thenAnswer((_) async => AuthResponse());
      stubLiveVersion(3);

      final container = makeContainer();
      await container.read(permVersionRefresherProvider.notifier).run();

      verify(() => client.rpc('api_get_perm_version')).called(1);
      verifyNever(() => auth.refreshSession());
    });

    test('run() releases the circuit-breaker after completing (safe to re-fire)',
        () async {
      // The 15s awaiting-approval poll fires run() repeatedly; the breaker MUST
      // be back to false after each completed run or the next poll short-circuits.
      when(() => auth.currentSession)
          .thenReturn(_FakeSession(_jwtWithPermVersion(4)));
      stubLiveVersion(4);

      final container = makeContainer();
      await container.read(permVersionRefresherProvider.notifier).run();

      expect(container.read(permVersionCheckStateProvider), isFalse);
    });
  });
}
