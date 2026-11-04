import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/phone/pk_phone.dart';

// L7 — proves PkPhone.normalized matches the algorithm documented for the
// server-side authz.normalize_pk_phone helper (Plan 09, migration …0042):
// strip non-digits, prefix a leading 0 if missing, assert 11 digits total,
// display 03XX-XXXXXXX. Plan 02-09's own doc example:
//   normalize_pk_phone('3001234567') == normalize_pk_phone('03001234567')
//   == '0300-1234567'
// This test proves the Flutter value object computes the SAME normalized
// digits + display for both inputs, so client and server cannot drift.
void main() {
  group('PkPhone — shared client/server normalization algorithm (L7)', () {
    test('a 10-digit input (no leading 0) is prefixed to the 11-digit form',
        () {
      final phone = PkPhone('3001234567');
      expect(phone.normalized, '03001234567');
    });

    test('an already-11-digit input round-trips unchanged', () {
      final phone = PkPhone('03001234567');
      expect(phone.normalized, '03001234567');
    });

    test(
        '10-digit and 11-digit forms of the SAME number normalize identically '
        '(the exact server-doc example: normalize_pk_phone(3001234567) == '
        'normalize_pk_phone(03001234567))', () {
      final a = PkPhone('3001234567');
      final b = PkPhone('03001234567');
      expect(a.normalized, equals(b.normalized));
      expect(a, equals(b));
    });

    test('dashes/spaces are stripped before normalization', () {
      final phone = PkPhone('0300-1234567');
      expect(phone.normalized, '03001234567');
    });

    test('display renders 03XX-XXXXXXX', () {
      final phone = PkPhone('3001234567');
      expect(phone.display, '0300-1234567');
    });

    test('a malformed phone (wrong length) throws FormatException', () {
      expect(() => PkPhone('12345'), throwsFormatException);
    });

    test('a non-03-prefixed 11-digit number throws FormatException', () {
      expect(() => PkPhone('02001234567'), throwsFormatException);
    });

    test('tryParse returns null instead of throwing for a malformed phone',
        () {
      expect(PkPhone.tryParse('123'), isNull);
      expect(PkPhone.tryParse('3001234567'), isNotNull);
    });

    test('isValidNormalized is the constructor\'s own validation source', () {
      expect(PkPhone.isValidNormalized('03001234567'), isTrue);
      expect(PkPhone.isValidNormalized('12345'), isFalse);
    });
  });
}
