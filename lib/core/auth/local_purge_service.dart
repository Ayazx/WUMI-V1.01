import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../crypto/column_cipher.dart';
import '../outbox/outbox_database.dart';

/// Signature for the AES column-cipher key deletion step (step 1 of the purge).
///
/// Defaults to [ColumnCipher.deleteKeyOnLogout]; injectable so the logout-order
/// test can supply a spy and assert it runs FIRST.
typedef DeleteAesKey = Future<void> Function();

/// Performs the SCOPED local data purge on logout, in the D-40 / DF-01 order.
///
/// ORDER (load-bearing — verified by `test/features/auth/logout_test.dart`):
///   1. **AES column-cipher key** — `ColumnCipher.deleteKeyOnLogout()`. Destroyed
///      FIRST so that any ciphertext still on the device becomes permanently
///      unreadable even if a later step fails (fail-safe for PHI).
///   2. **Drift / outbox SQLite** — `OutboxDatabase.clearOutbox()`. Drops every
///      queued action so nothing referencing another patient survives a user
///      switch on a shared device (T-01-22).
///   3. **flutter_secure_storage** — `deleteAll()`. Wipes the persisted Supabase
///      session (via [SecureLocalStorage]) and every other secret key.
///
/// Supabase `signOut()` is NOT called here — it runs LAST and guarded inside
/// [AuthRepository.signOut] (D-40), so an offline failure still leaves the device
/// fully scrubbed (no half-logged-out state).
///
/// SCOPE (DF-01): this purges secrets/PHI ONLY. It NEVER touches [WumiPrefs]
/// (theme variant, session mode, biometric toggle, …) because those live in
/// SharedPreferences, NOT in flutter_secure_storage — so `deleteAll()` cannot
/// affect them. Non-secret UX preferences correctly persist across re-login.
class LocalPurgeService {
  /// Creates a purge service with injectable collaborators (defaults wire the
  /// real implementations; tests inject mocks to verify ordering).
  LocalPurgeService({
    required OutboxDatabase outbox,
    FlutterSecureStorage? secureStorage,
    DeleteAesKey? deleteAesKey,
  })  : _outbox = outbox,
        _secureStorage = secureStorage ??
            const FlutterSecureStorage(aOptions: AndroidOptions()),
        _deleteAesKey = deleteAesKey ?? ColumnCipher.deleteKeyOnLogout;

  final OutboxDatabase _outbox;
  final FlutterSecureStorage _secureStorage;
  final DeleteAesKey _deleteAesKey;

  /// Runs the three purge steps in the mandated D-40 order.
  ///
  /// WumiPrefs (SharedPreferences) keys are NOT cleared here — they are not in
  /// flutter_secure_storage, so `deleteAll()` does not affect them; theme /
  /// session prefs persist across re-login by design.
  Future<void> purge() async {
    // 1. AES key first — makes any residual ciphertext permanently unreadable.
    await _deleteAesKey();

    // 2. Drift/outbox queue — shared-device PHI protection (T-01-22).
    await _outbox.clearOutbox();

    // 3. All secure storage (tokens + PHI + drafts). Idempotent w.r.t. step 1.
    await _secureStorage.deleteAll();

    // 4. Purge persisted outbox base_version tokens (G-26 / G-27).
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs
          .getKeys()
          .where((k) => k.startsWith('wumi.outbox.base_version.'))
          .toList();
      for (final k in keys) {
        await prefs.remove(k);
      }
    } catch (_) {
      // No platform channel in unit tests.
    }
  }
}
