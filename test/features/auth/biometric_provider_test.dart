import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/auth/biometric_service.dart';
import 'package:wumi_health/core/auth/supabase_provider.dart';
import 'package:wumi_health/features/auth/data/auth_repository.dart';
import 'package:wumi_health/features/auth/providers/biometric_provider.dart';

// AUTH-11 (D-52) — BiometricNotifier failure protocol. The security invariant of
// Plan 01-09 (T-01-42 / T-01-43 / T-01-46):
//   * success   → unlock + reset failCount + audit biometric_unlock
//   * cancelled → NO increment, NO signOut (lock screen stays)
//   * failed    → increment failCount + audit biometric_failure; 3rd → signOut
//   * re-entry guard: unlock() returns immediately if isUnlocking || !isLocked
//
// local_auth cannot run on CI without platform hardware (VALIDATION.md
// §Manual-Only AUTH-11), so we inject a mock BiometricService via a Riverpod
// override and script authenticate() → success/cancelled/failed.

class _MockBiometricService extends Mock implements BiometricService {}

class _MockSupabaseClient extends Mock implements SupabaseClient {}

class _MockGoTrueClient extends Mock implements GoTrueClient {}

class _MockAuthRepository extends Mock implements AuthRepository {}

/// `supabase.rpc(...)` returns a [PostgrestFilterBuilder], which implements
/// `Future<T>`. The provider does `await supabase.rpc(...)`, so the stub must
/// return something awaitable of the right type. This fake forwards every
/// Future method to an already-completed `Future<dynamic>(value)`.
class _FakeRpcBuilder extends Fake implements PostgrestFilterBuilder<dynamic> {
  _FakeRpcBuilder(this._value);
  final dynamic _value;

  @override
  Future<R> then<R>(FutureOr<R> Function(dynamic) onValue, {Function? onError}) =>
      Future<dynamic>.value(_value).then(onValue, onError: onError);

  @override
  Future<dynamic> catchError(Function onError,
          {bool Function(Object)? test}) =>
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

void main() {
  late _MockBiometricService biometric;
  late _MockSupabaseClient supabase;
  late _MockGoTrueClient gotrue;
  late _MockAuthRepository repo;

  setUp(() {
    biometric = _MockBiometricService();
    supabase = _MockSupabaseClient();
    gotrue = _MockGoTrueClient();
    repo = _MockAuthRepository();

    // isAvailable() is awaited in build(); default to available.
    when(() => biometric.isAvailable()).thenAnswer((_) async => true);

    // _recordSecurityEvent calls supabase.rpc(...) which returns a
    // PostgrestFilterBuilder (a Future). Return a fake that resolves to null.
    when(() => supabase.rpc(any(), params: any(named: 'params')))
        .thenAnswer((_) => _FakeRpcBuilder(null));

    // authStateProvider (rebuilt after signOut → ref.invalidate) reads the auth
    // client; give it a null session + an empty auth-change stream so it resolves
    // cleanly without a live backend.
    when(() => supabase.auth).thenReturn(gotrue);
    when(() => gotrue.currentSession).thenReturn(null);
    when(() => gotrue.onAuthStateChange)
        .thenAnswer((_) => const Stream<AuthState>.empty());

    // The 3-strike path delegates to authActionsProvider → repo.signOut().
    when(() => repo.signOut()).thenAnswer((_) async {});
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [
        biometricServiceProvider.overrideWithValue(biometric),
        supabaseClientProvider.overrideWithValue(supabase),
        authRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// Builds the notifier, awaits its async build, then engages the lock so
  /// unlock() has a locked state to act on.
  Future<Biometric> lockedNotifier(ProviderContainer c) async {
    await c.read(biometricProvider.future);
    final notifier = c.read(biometricProvider.notifier);
    notifier.lock();
    return notifier;
  }

  group('BiometricNotifier failure protocol (AUTH-11 / D-52)', () {
    test('build() resolves isAvailable from the service', () async {
      final c = makeContainer();
      final state = await c.read(biometricProvider.future);
      expect(state.isAvailable, isTrue);
      expect(state.isLocked, isFalse);
      verify(() => biometric.isAvailable()).called(1);
    });

    test('success → unlock, failCount reset, biometric_unlock audited',
        () async {
      final c = makeContainer();
      when(() => biometric.authenticate(any(),
              biometricOnly: any(named: 'biometricOnly')))
          .thenAnswer((_) async => BiometricResult.success);

      final notifier = await lockedNotifier(c);
      expect(c.read(biometricProvider).value?.isLocked, isTrue);

      await notifier.unlock();

      final state = c.read(biometricProvider).value!;
      expect(state.isLocked, isFalse);
      expect(state.isUnlocking, isFalse);
      expect(state.failCount, 0);
      // biometric_unlock event recorded with the prefixed param names.
      verify(() => supabase.rpc('api_record_security_event',
          params: {'p_event_type': 'biometric_unlock', 'p_metadata': {}})).called(1);
      // Success never signs out.
      verifyNever(() => repo.signOut());
    });

    test('cancelled → NO increment, NO signOut, lock stays visible', () async {
      final c = makeContainer();
      when(() => biometric.authenticate(any(),
              biometricOnly: any(named: 'biometricOnly')))
          .thenAnswer((_) async => BiometricResult.cancelled);

      final notifier = await lockedNotifier(c);
      await notifier.unlock();

      final state = c.read(biometricProvider).value!;
      expect(state.isLocked, isTrue, reason: 'cancel keeps the lock screen');
      expect(state.isUnlocking, isFalse);
      expect(state.failCount, 0, reason: 'cancel must NOT increment failCount');
      verifyNever(() => repo.signOut());
      // No security event for a cancel (neither unlock nor failure).
      verifyNever(() => supabase.rpc(any(), params: any(named: 'params')));
    });

    test('failed (x1) → failCount=1, biometric_failure audited, NO signOut',
        () async {
      final c = makeContainer();
      when(() => biometric.authenticate(any(),
              biometricOnly: any(named: 'biometricOnly')))
          .thenAnswer((_) async => BiometricResult.failed);

      final notifier = await lockedNotifier(c);
      await notifier.unlock();

      final state = c.read(biometricProvider).value!;
      expect(state.failCount, 1);
      expect(state.isLocked, isTrue);
      expect(state.isUnlocking, isFalse);
      verify(() => supabase.rpc('api_record_security_event',
          params: {'p_event_type': 'biometric_failure', 'p_metadata': {'attempt': 1}})).called(1);
      verifyNever(() => repo.signOut());
    });

    test('3 cumulative failures → signOut fires on the 3rd', () async {
      final c = makeContainer();
      when(() => biometric.authenticate(any(),
              biometricOnly: any(named: 'biometricOnly')))
          .thenAnswer((_) async => BiometricResult.failed);

      final notifier = await lockedNotifier(c);
      await notifier.unlock(); // 1
      verifyNever(() => repo.signOut());
      await notifier.unlock(); // 2
      verifyNever(() => repo.signOut());
      await notifier.unlock(); // 3 → signOut

      expect(c.read(biometricProvider).value?.failCount, 3);
      verify(() => repo.signOut()).called(1);
    });

    test('re-entry guard: unlock() is a no-op when not locked', () async {
      final c = makeContainer();
      when(() => biometric.authenticate(any(),
              biometricOnly: any(named: 'biometricOnly')))
          .thenAnswer((_) async => BiometricResult.success);

      // Build but DO NOT lock.
      await c.read(biometricProvider.future);
      final notifier = c.read(biometricProvider.notifier);
      expect(c.read(biometricProvider).value?.isLocked, isFalse);

      await notifier.unlock();

      // The guard returns before authenticate() is ever called.
      verifyNever(() => biometric.authenticate(any(),
          biometricOnly: any(named: 'biometricOnly')));
    });

    test('lock() is a no-op when biometrics are unavailable', () async {
      when(() => biometric.isAvailable()).thenAnswer((_) async => false);
      final c = makeContainer();

      await c.read(biometricProvider.future);
      final notifier = c.read(biometricProvider.notifier);
      notifier.lock();

      // No way to unlock without biometrics, so we never engage the lock.
      expect(c.read(biometricProvider).value?.isLocked, isFalse);
    });
  });
}
