import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/auth/secure_local_storage.dart';

// AUTH-02 — SecureLocalStorage is the flutter_secure_storage-backed
// LocalStorage adapter plugged into supabase_flutter via
// FlutterAuthClientOptions(localStorage: ...) (RESEARCH.md Pattern 5). The
// session token persists in the OS keystore (Android Keystore / iOS Keychain),
// NOT in SharedPreferences — a named prior-build defect (ENGINEERING.md §11
// plaintext-prefs PII).
//
// flutter_secure_storage needs a platform channel, so these tests inject an
// in-memory fake FlutterSecureStorage and assert the adapter routes every
// session read/write through it.

/// In-memory stand-in for [FlutterSecureStorage] (no platform channel).
///
/// Records every key it is asked to write so the test can prove the adapter
/// targets secure storage (Keystore) and never SharedPreferences.
class _FakeSecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> store = <String, String>{};

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      store.remove(key);
    } else {
      store[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      store[key];

  @override
  Future<bool> containsKey({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      store.containsKey(key);

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    store.remove(key);
  }
}

void main() {
  group('SecureLocalStorage (AUTH-02)', () {
    late _FakeSecureStorage fake;
    late SecureLocalStorage storage;

    setUp(() {
      fake = _FakeSecureStorage();
      storage = SecureLocalStorage(storage: fake);
    });

    test('stores and retrieves access token', () async {
      const session = '{"access_token":"abc","refresh_token":"def"}';

      await storage.persistSession(session);

      expect(await storage.accessToken(), session);
      expect(await storage.hasAccessToken(), isTrue);
    });

    test('does NOT store in SharedPreferences (routes through Keystore)',
        () async {
      const session = '{"access_token":"xyz"}';
      await storage.persistSession(session);

      // The adapter wrote into the injected flutter_secure_storage fake — the
      // value lives in the Keystore-backed store, never SharedPreferences.
      expect(fake.store.values, contains(session),
          reason:
              'Session must be persisted via flutter_secure_storage (Keystore), '
              'not SharedPreferences (ENGINEERING.md §11 plaintext-prefs defect).');
      // And the key is the namespaced secure-storage key, not a SharedPreferences key.
      expect(fake.store.keys.single, isNot(contains('flutter.')),
          reason:
              'SharedPreferences keys are prefixed "flutter." — the secure key '
              'must not be.');
    });

    test('removePersistedSession clears the token', () async {
      await storage.persistSession('{"access_token":"abc"}');
      expect(await storage.hasAccessToken(), isTrue);

      await storage.removePersistedSession();

      expect(await storage.hasAccessToken(), isFalse);
      expect(await storage.accessToken(), isNull);
    });

    test('initialize() is a no-op and does not throw', () async {
      await expectLater(storage.initialize(), completes);
    });
  });
}
