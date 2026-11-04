import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A [LocalStorage] adapter that persists the Supabase session inside
/// [FlutterSecureStorage] (Android Keystore / iOS Keychain) instead of the
/// default `SharedPreferences`-backed store (RESEARCH.md Pattern 5, AUTH-02).
///
/// WHY THIS EXISTS (ENGINEERING.md §11 named defect): the prior build persisted the
/// Supabase session in plaintext `SharedPreferences`. supabase_flutter's default
/// [SharedPreferencesLocalStorage] does the same. Plugging this adapter in via
/// `FlutterAuthClientOptions(localStorage: SecureLocalStorage())` routes EVERY
/// session read/write through the OS keystore, so the access/refresh tokens are
/// encrypted at rest and hardware-backed on supported devices (T-01-21).
///
/// The persisted blob is whatever GoTrue hands [persistSession] (the JSON
/// session). supabase_flutter never touches the underlying store directly when a
/// custom adapter is supplied — it always calls these five methods — so a single
/// fixed [_sessionKey] inside this adapter is correct and self-consistent. We do
/// NOT reuse the (unused-for-persistence) `supabasePersistSessionKey` migration
/// constant; we own our key namespace here.
///
/// On logout, [LocalPurgeService.purge] calls `FlutterSecureStorage.deleteAll()`,
/// which removes this key along with the AES column-cipher key (D-40).
class SecureLocalStorage extends LocalStorage {
  /// Creates a secure-storage-backed [LocalStorage].
  ///
  /// [storage] is injectable so unit tests can pass a fake/in-memory
  /// [FlutterSecureStorage] (the real one needs a platform channel).
  SecureLocalStorage({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              // Keystore-backed encryption on Android. (encryptedSharedPreferences
              // was deprecated in flutter_secure_storage 10.x — the plugin now
              // migrates to custom ciphers automatically; the platform Keystore
              // still mitigates plaintext-at-rest. Mirrors ColumnCipher's choice.)
              aOptions: AndroidOptions(),
            );

  final FlutterSecureStorage _storage;

  /// Namespaced key under which the serialized Supabase session is stored.
  ///
  /// App-owned (not the supabase_flutter default) because this adapter is the
  /// sole reader/writer; consistency between the five methods is all that
  /// matters. Distinct from [ColumnCipher]'s `wumi_column_aes_key`.
  static const String _sessionKey = 'wumi_supabase_session';

  @override
  Future<void> initialize() async {
    // No-op: FlutterSecureStorage needs no async initialization.
  }

  @override
  Future<bool> hasAccessToken() => _storage.containsKey(key: _sessionKey);

  @override
  Future<String?> accessToken() => _storage.read(key: _sessionKey);

  @override
  Future<void> removePersistedSession() => _storage.delete(key: _sessionKey);

  @override
  Future<void> persistSession(String persistSessionString) =>
      _storage.write(key: _sessionKey, value: persistSessionString);
}
