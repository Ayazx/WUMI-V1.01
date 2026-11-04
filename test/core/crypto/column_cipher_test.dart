import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/crypto/column_cipher.dart';

// ColumnCipher testability strategy (from PATTERNS.md + 00-05-PLAN.md):
//
// flutter_secure_storage cannot be used in pure unit test environments
// (no Keystore/Keychain platform channel). ColumnCipher exposes an
// optional [overrideKey] parameter on encrypt() and decrypt() that bypasses
// secure storage for tests. We generate a fresh SecretKey here and pass it
// directly — this lets us test the AES-GCM-256 cryptographic logic without
// a platform channel.

/// Generates a fresh random 256-bit [SecretKey] for test isolation.
Future<SecretKey> _freshKey() => AesGcm.with256bits().newSecretKey();

void main() {
  group('ColumnCipher — encrypt/decrypt round-trip (FND-04)', () {
    test('encrypt(plaintext) returns a non-empty base64 string', () async {
      final key = await _freshKey();
      final ciphertext = await ColumnCipher.encrypt(
        'hello wumi',
        overrideKey: key,
      );
      expect(ciphertext, isNotEmpty,
          reason: 'Encrypted output must be a non-empty base64 string');
    });

    test('decrypt(encrypt(plaintext)) == plaintext (round-trip)', () async {
      final key = await _freshKey();
      const plaintext = 'sensitive PHI placeholder';

      final ciphertext = await ColumnCipher.encrypt(
        plaintext,
        overrideKey: key,
      );
      final decrypted = await ColumnCipher.decrypt(
        ciphertext,
        overrideKey: key,
      );

      expect(decrypted, equals(plaintext),
          reason: 'Decrypted text must equal original plaintext');
    });

    test(
        'encrypt(same plaintext) called twice returns DIFFERENT ciphertexts '
        '(nonce randomness — T-00-10)', () async {
      final key = await _freshKey();
      const plaintext = 'same input';

      final c1 = await ColumnCipher.encrypt(plaintext, overrideKey: key);
      final c2 = await ColumnCipher.encrypt(plaintext, overrideKey: key);

      expect(c1, isNot(equals(c2)),
          reason:
              'AES-GCM generates a fresh random nonce per call, so the same '
              'plaintext must produce different ciphertexts each time');
    });

    test(
        'decrypt(tampered ciphertext) throws (AES-GCM authentication tag fails)',
        () async {
      final key = await _freshKey();
      final ciphertext = await ColumnCipher.encrypt(
        'authentic data',
        overrideKey: key,
      );

      // Tamper: append a character to the base64 string to corrupt the MAC.
      // We flip the last character to force an authentication failure.
      final tampered = ciphertext.substring(0, ciphertext.length - 1) +
          (ciphertext.endsWith('A') ? 'B' : 'A');

      expect(
        () => ColumnCipher.decrypt(tampered, overrideKey: key),
        throwsA(isA<SecretBoxAuthenticationError>()),
        reason:
            'AES-GCM must throw SecretBoxAuthenticationError when the MAC '
            'does not match (tampered ciphertext)',
      );
    });

    test('encrypt/decrypt works with empty string', () async {
      final key = await _freshKey();
      const plaintext = '';

      final ciphertext = await ColumnCipher.encrypt(
        plaintext,
        overrideKey: key,
      );
      final decrypted = await ColumnCipher.decrypt(
        ciphertext,
        overrideKey: key,
      );

      expect(decrypted, equals(plaintext));
    });

    test('encrypt/decrypt works with unicode (Urdu text)', () async {
      final key = await _freshKey();
      const urdu = 'مریض کا نام';

      final ciphertext = await ColumnCipher.encrypt(urdu, overrideKey: key);
      final decrypted = await ColumnCipher.decrypt(
        ciphertext,
        overrideKey: key,
      );

      expect(decrypted, equals(urdu),
          reason: 'Round-trip must preserve multi-byte Unicode (Urdu) text');
    });

    test('getOrCreateKey() with overrideKey returns the override immediately',
        () async {
      final key = await _freshKey();
      final returned = await ColumnCipher.getOrCreateKey(overrideKey: key);
      // Should be the same object that was passed in.
      expect(returned, same(key),
          reason:
              'When overrideKey is provided, getOrCreateKey must return it '
              'without touching flutter_secure_storage');
    });
  });
}
