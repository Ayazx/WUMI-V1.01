import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// AES-GCM-256 app-layer encryption for most-sensitive columns (D-04 / AUDIT-04).
///
/// Key stored in Android Keystore / iOS Keychain via [flutter_secure_storage].
/// Call [deleteKeyOnLogout] on user logout to make ciphertext permanently
/// unreadable (ENGINEERING.md §11).
///
/// Column wiring to actual PHI columns (patient.cnic, sensitive observations,
/// etc.) happens in Phase 2.
///
/// Key management:
/// 1. The AES-256 key is generated once per device install and stored in
///    [FlutterSecureStorage] (hardware-backed Keystore/Keychain).  It never
///    leaves the device in plaintext.
/// 2. On logout, [deleteKeyOnLogout] calls [FlutterSecureStorage.deleteAll],
///    which removes the key.  This makes old encrypted data permanently
///    unreadable — correct behavior for PHI (ENGINEERING.md §11 + AUDIT-04).
/// 3. Cross-device key sharing / KEK design is a Phase 2 decision (CONTEXT.md
///    D-04 note; T-00-13 accepted risk in Phase 0).
///
/// Wire-format (base64 of):
///   [ nonce (12 bytes) | cipherText (N bytes) | mac (16 bytes) ]
class ColumnCipher {
  // Private constructor — static-only class
  const ColumnCipher._();

  // ── Constants ──────────────────────────────────────────────────────────────

  static const String _keyName = 'wumi_column_aes_key';

  /// AES-GCM-256 algorithm instance.
  ///
  /// [cryptography_flutter] is a peer dependency that automatically registers
  /// a platform-native backend (Android Keystore JCA / iOS CommonCrypto) at
  /// app startup via [FlutterCryptography.enable()].  No import of
  /// [cryptography_flutter] is needed in this file; the override is
  /// transparent.
  ///
  /// Not a const field: [AesGcm.with256bits()] constructor is not const in
  /// cryptography 2.9.0.
  static final AesGcm _algo = AesGcm.with256bits();

  /// Secure storage backed by Android Keystore or iOS Keychain.
  ///
  /// Note: [AndroidOptions.encryptedSharedPreferences] was deprecated in
  /// flutter_secure_storage 10.x (the Jetpack Security library was deprecated
  /// by Google; data is automatically migrated to custom ciphers on first
  /// access).  The parameter is omitted here — T-00-10 is still mitigated by
  /// the underlying platform storage (Keystore / Keychain).
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  // ── Key management ─────────────────────────────────────────────────────────

  /// Lazily loads the AES-256 key from secure storage, generating it on first
  /// call.
  ///
  /// Accepts an optional [overrideKey] to allow unit-testing the
  /// encrypt/decrypt round-trip without requiring a real
  /// [flutter_secure_storage] platform channel.  Pass [null] (default) in
  /// production — the key is read from / written to Keystore/Keychain.
  static Future<SecretKey> getOrCreateKey({SecretKey? overrideKey}) {
    if (overrideKey != null) return Future.value(overrideKey);
    return _serializeKeyAccess(_readOrCreateKey);
  }

  static Future<void> _keyAccess = Future<void>.value();

  static Future<T> _serializeKeyAccess<T>(Future<T> Function() work) {
    final result = _keyAccess.then((_) => work());
    _keyAccess = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  static Future<SecretKey> _readOrCreateKey() async {

    final stored = await _storage.read(key: _keyName);
    if (stored != null) {
      final bytes = base64Decode(stored);
      return SecretKey(bytes);
    }

    // First call — generate a fresh random 256-bit key.
    final key = await _algo.newSecretKey();
    final bytes = await key.extractBytes();
    await _storage.write(key: _keyName, value: base64Encode(bytes));
    return key;
  }

  // ── Encrypt ────────────────────────────────────────────────────────────────

  /// Encrypts [plaintext] with AES-GCM-256.
  ///
  /// Returns a base64-encoded string containing:
  ///   [nonce (12 bytes)] + [cipherText (N bytes)] + [mac (16 bytes)]
  ///
  /// A fresh random nonce is generated internally by [AesGcm.encryptString]
  /// for every call — two encryptions of the same plaintext produce different
  /// ciphertexts (T-00-10 / plan must-have: nonce randomness).
  ///
  /// [overrideKey] is used in unit tests to bypass [flutter_secure_storage];
  /// omit (or pass [null]) in production code.
  static Future<String> encrypt(
    String plaintext, {
    SecretKey? overrideKey,
  }) async {
    final key = await getOrCreateKey(overrideKey: overrideKey);
    final secretBox = await _algo.encryptString(plaintext, secretKey: key);

    // Combine nonce + cipherText + mac into a single byte array then base64.
    final combined = Uint8List.fromList([
      ...secretBox.nonce,
      ...secretBox.cipherText,
      ...secretBox.mac.bytes,
    ]);

    return base64Encode(combined);
  }

  // ── Decrypt ────────────────────────────────────────────────────────────────

  /// Decrypts a base64-encoded ciphertext produced by [encrypt].
  ///
  /// Layout expected:
  ///   combined[0..11]    → nonce (12 bytes)
  ///   combined[12..n-17] → cipherText
  ///   combined[n-16..n-1]→ mac (16 bytes)
  ///
  /// Throws [SecretBoxAuthenticationError] if the ciphertext has been tampered
  /// with (authentication tag mismatch).
  ///
  /// [overrideKey] is used in unit tests to bypass [flutter_secure_storage];
  /// omit (or pass [null]) in production code.
  static Future<String> decrypt(
    String encoded, {
    SecretKey? overrideKey,
  }) async {
    final key = await getOrCreateKey(overrideKey: overrideKey);
    final combined = base64Decode(encoded);

    // AES-GCM envelope is nonce(12) + cipherText(>=0) + mac(16) = min 28 bytes.
    // Guard before sublist so a truncated/corrupt value throws a catchable
    // ArgumentError instead of an opaque RangeError (CR-03).
    if (combined.length < 28) {
      throw ArgumentError.value(
        encoded,
        'encoded',
        'ciphertext too short: expected >= 28 bytes (nonce+mac), got ${combined.length}',
      );
    }

    final nonce = combined.sublist(0, 12);
    final mac = Mac(combined.sublist(combined.length - 16));
    final cipherText = combined.sublist(12, combined.length - 16);

    final secretBox = SecretBox(cipherText, nonce: nonce, mac: mac);
    return _algo.decryptString(secretBox, secretKey: key);
  }

  /// Encrypts [plaintext] bound to [table], [rowId], and [column] via UTF-8 AAD
  /// (`"$table:$rowId:$column"`) so ciphertext cannot be swapped across rows or columns.
  static Future<String> encryptField(
    String table,
    String rowId,
    String column,
    String plaintext, {
    SecretKey? overrideKey,
  }) async {
    final key = await getOrCreateKey(overrideKey: overrideKey);
    final aad = utf8.encode('$table:$rowId:$column');
    final secretBox = await _algo.encrypt(
      utf8.encode(plaintext),
      secretKey: key,
      aad: aad,
    );
    final combined = Uint8List.fromList([
      ...secretBox.nonce,
      ...secretBox.cipherText,
      ...secretBox.mac.bytes,
    ]);
    return base64Encode(combined);
  }

  /// Decrypts ciphertext produced by [encryptField] using the exact same
  /// `"$table:$rowId:$column"` AAD.
  static Future<String> decryptField(
    String table,
    String rowId,
    String column,
    String encoded, {
    SecretKey? overrideKey,
  }) async {
    final key = await getOrCreateKey(overrideKey: overrideKey);
    final combined = base64Decode(encoded);
    if (combined.length < 28) {
      throw ArgumentError.value(
        encoded,
        'encoded',
        'ciphertext too short: expected >= 28 bytes (nonce+mac), got ${combined.length}',
      );
    }
    final nonce = combined.sublist(0, 12);
    final mac = Mac(combined.sublist(combined.length - 16));
    final cipherText = combined.sublist(12, combined.length - 16);
    final secretBox = SecretBox(cipherText, nonce: nonce, mac: mac);
    final aad = utf8.encode('$table:$rowId:$column');
    final clearBytes = await _algo.decrypt(
      secretBox,
      secretKey: key,
      aad: aad,
    );
    return utf8.decode(clearBytes);
  }

  // ── Logout ─────────────────────────────────────────────────────────────────

  /// Purges the AES key from Keystore/Keychain on logout.
  ///
  /// After this call, any ciphertext encrypted with the old key is permanently
  /// unreadable — this is the correct behavior for PHI:
  ///   "Logout not clearing secure storage" — ENGINEERING.md §11 named defect fix.
  ///   AUDIT-04: data purge on logout.
  ///
  static Future<void> deleteKeyOnLogout() => _serializeKeyAccess(() => _storage.delete(key: _keyName));
}
