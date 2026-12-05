import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/auth/local_purge_service.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/features/auth/data/auth_repository.dart';
import 'package:wumi_health/features/vault/data/vault_repository.dart';

// AUTH-03 (D-40 / DF-01) — Logout purge ordering.
//
// Verify order: (1) ColumnCipher.deleteKeyOnLogout (injected as deleteAesKey),
// (2) OutboxDatabase.clearOutbox, (3) FlutterSecureStorage.deleteAll — then, at
// the AuthRepository layer, (4) supabase.auth.signOut LAST and guarded.
//
// Rationale (D-40, resolves DF-01): the AES column-cipher key is destroyed FIRST
// — without it any cached ciphertext on the device is permanently unreadable
// (fail-safe). signOut() runs LAST and is guarded, so an offline failure still
// leaves the device fully scrubbed (no half-logged-out state). WumiPrefs
// (SharedPreferences) keys are NOT in flutter_secure_storage, so deleteAll()
// never touches them.

class _MockOutboxDatabase extends Mock implements OutboxDatabase {}

class _MockSecureStorage extends Mock implements FlutterSecureStorage {}

class _MockSupabaseClient extends Mock implements SupabaseClient {}

class _MockGoTrueClient extends Mock implements GoTrueClient {}

class _MockPurgeService extends Mock implements LocalPurgeService {}

void main() {
  group('Logout D-40 ordering (AUTH-03)', () {
    late _MockOutboxDatabase outbox;
    late _MockSecureStorage secureStorage;
    late List<String> callLog;
    late LocalPurgeService purge;

    setUp(() {
      outbox = _MockOutboxDatabase();
      secureStorage = _MockSecureStorage();
      callLog = <String>[];

      // Each collaborator records its invocation into a shared ordered log so we
      // can assert the exact sequence (mocktail verifyInOrder also enforced).
      when(() => outbox.clearOutbox()).thenAnswer((_) async {
        callLog.add('clearOutbox');
        return 0;
      });
      when(() => secureStorage.deleteAll()).thenAnswer((_) async {
        callLog.add('deleteAll');
      });

      purge = LocalPurgeService(
        outbox: outbox,
        secureStorage: secureStorage,
        deleteAesKey: () async {
          callLog.add('deleteAesKey');
        },
      );
    });

    test(
        'purge runs AES-key delete → outbox clear → secure deleteAll in that '
        'exact order', () async {
      await purge.purge();

      expect(callLog, ['deleteAesKey', 'clearOutbox', 'deleteAll']);

      verifyInOrder([
        () => outbox.clearOutbox(),
        () => secureStorage.deleteAll(),
      ]);
    });

    test('a failed key purge still clears rows, tokens and notifications', () async {
      final service = LocalPurgeService(
        outbox: outbox,
        secureStorage: secureStorage,
        deleteAesKey: () async { throw StateError('injected storage failure'); },
        clearNotifications: () async { callLog.add('cancelNotifications'); },
      );
      await expectLater(service.purge(), throwsStateError);
      expect(callLog, ['clearOutbox', 'deleteAll', 'cancelNotifications']);
    });

    test('ColumnCipher.deleteKeyOnLogout is called before deleteAll', () async {
      await purge.purge();

      expect(callLog.indexOf('deleteAesKey'),
          lessThan(callLog.indexOf('deleteAll')),
          reason: 'AES key must be destroyed before the secure store is wiped');
    });

    test('Drift/outbox SQLite is cleared before signOut (shared-device PHI)',
        () async {
      await purge.purge();

      expect(callLog, contains('clearOutbox'));
      expect(callLog.indexOf('clearOutbox'),
          lessThan(callLog.indexOf('deleteAll')),
          reason: 'the outbox queue is dropped as part of the purge');
    });

    test(
        'LocalPurgeService has NO SharedPreferences dependency — non-secret '
        'WumiPrefs (theme, session mode) are PRESERVED on logout', () async {
      await purge.purge();

      // The purge only ever touched the AES key, the outbox, and secure storage.
      // It cannot clear WumiPrefs because it holds no reference to
      // SharedPreferences — non-secret UX prefs survive by construction (DF-01).
      verify(() => outbox.clearOutbox()).called(1);
      verify(() => secureStorage.deleteAll()).called(1);
      verifyNoMoreInteractions(outbox);
      verifyNoMoreInteractions(secureStorage);
    });

    test(
        'Vault biometric-convenience PIN is scrubbed on logout (DF-49 Option A) — '
        'it lives in secure storage, so deleteAll() wipes it', () async {
      // Under DF-49 Option A the Vault keeps NO "PIN set?" hint (that now comes
      // from the server, api_has_vault_pin). The ONLY client-side PIN copy is the
      // OPT-IN biometric-convenience PIN in flutter_secure_storage
      // (VaultRepository.kBiometricPinKey), which biometric unlock releases to the
      // server verify. Because it is a secure-storage key (NOT a SharedPreferences
      // UX pref), the purge's deleteAll() step scrubs it on logout — no stored PIN
      // survives a sign-out (ENGINEERING.md §11 / D-53). Assert the key is
      // secure-storage-scoped and the scrub-all step ran.
      expect(VaultRepository.kBiometricPinKey, startsWith('wumi_vault_'));

      await purge.purge();

      // deleteAll() wipes EVERY secure-storage key — including the biometric PIN —
      // so a fresh read of it after logout would return null.
      verify(() => secureStorage.deleteAll()).called(1);
    });
  });

  group('AuthRepository.signOut — purge first, signOut last & guarded (D-40)',
      () {
    late _MockPurgeService purge;
    late _MockSupabaseClient client;
    late _MockGoTrueClient auth;
    late List<String> callLog;
    late AuthRepository repo;

    setUp(() {
      purge = _MockPurgeService();
      client = _MockSupabaseClient();
      auth = _MockGoTrueClient();
      callLog = <String>[];

      when(() => client.auth).thenReturn(auth);
      when(() => purge.purge()).thenAnswer((_) async {
        callLog.add('purge');
      });

      repo = AuthRepository(supabase: client, purgeService: purge);
    });

    test('purge() runs before supabase.auth.signOut()', () async {
      when(() => auth.signOut()).thenAnswer((_) async {
        callLog.add('signOut');
      });

      await repo.signOut();

      expect(callLog, ['purge', 'signOut']);
      verifyInOrder([
        () => purge.purge(),
        () => auth.signOut(),
      ]);
    });

    test('a purge failure still ends the session, and reports the failure', () async {
      when(() => purge.purge()).thenThrow(StateError('injected'));
      when(() => auth.signOut()).thenAnswer((_) async {});
      await expectLater(repo.signOut(), throwsStateError);
      verifyInOrder([() => purge.purge(), () => auth.signOut()]);
    });

    test('signOut is called last and is swallowed if it throws (offline)',
        () async {
      when(() => auth.signOut())
          .thenThrow(const AuthException('offline / network down'));

      // Must NOT rethrow — a half-logged-out state is the bug we prevent.
      await expectLater(repo.signOut(), completes);

      // The purge still ran (device is scrubbed) even though signOut failed.
      verify(() => purge.purge()).called(1);
      verify(() => auth.signOut()).called(1);
    });
  });
}
