// AUTH-05 CNIC value object — real assertions (Plan 02-02).
//
// ENGINEERING.md §11 named defect: the prior build stored CNIC WITH dashes and never enforced
// uniqueness client+DB. This test proves the corrected behavior: the canonical stored/compared
// form is ALWAYS raw-13 (no dashes); [CnicValueObject.format] renders the dashed display form
// ONLY for showing to the user. DB-side uniqueness (the blind-index partial-unique constraint)
// is proven separately in `supabase/tests/identity_test.sql`, not here.

import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/patient/domain/cnic_value_object.dart';

void main() {
  group('CnicValueObject (AUTH-05)', () {
    test('accepts a valid raw 13-digit CNIC and stores it WITHOUT dashes', () {
      final cnic = CnicValueObject('1234512345671');
      expect(cnic.raw, '1234512345671');
      expect(cnic.raw.contains('-'), isFalse);
    });

    test('CnicValueObject.parse strips dashes from formatted input and stores raw-13', () {
      final cnic = CnicValueObject.parse('12345-1234567-1');
      expect(cnic.raw, '1234512345671');
      expect(cnic.raw.contains('-'), isFalse);
    });

    test('format() renders XXXXX-XXXXXXX-X from the raw-13 stored form', () {
      final cnic = CnicValueObject('1234512345671');
      expect(cnic.format(), '12345-1234567-1');
    });

    test('raw <-> formatted round-trip is lossless', () {
      const raw = '9876543210987';
      final cnic = CnicValueObject(raw);
      final reparsed = CnicValueObject.parse(cnic.format());
      expect(reparsed.raw, raw);
      expect(reparsed, cnic);
    });

    test('the constructor rejects a CNIC with dashes as direct input (must be pre-stripped '
        'via CnicValueObject.parse, never silently accepted as raw)', () {
      expect(
        () => CnicValueObject('12345-1234567-1'),
        throwsFormatException,
      );
    });

    test('rejects a CNIC that is not exactly 13 digits (too short)', () {
      expect(() => CnicValueObject('123451234567'), throwsFormatException);
    });

    test('rejects a CNIC that is not exactly 13 digits (too long)', () {
      expect(() => CnicValueObject('12345123456712'), throwsFormatException);
    });

    test('rejects a CNIC with non-numeric characters', () {
      expect(() => CnicValueObject('123451234567A'), throwsFormatException);
    });

    test('CnicValueObject.isValidRaw is a non-throwing pre-check matching the constructor', () {
      expect(CnicValueObject.isValidRaw('1234512345671'), isTrue);
      expect(CnicValueObject.isValidRaw('12345-1234567-1'), isFalse);
      expect(CnicValueObject.isValidRaw('123'), isFalse);
    });

    test('two CnicValueObject instances constructed from the same raw digits are equal '
        '(value-object equality, not identity)', () {
      final a = CnicValueObject('1234512345671');
      final b = CnicValueObject.parse('12345-1234567-1');
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(identical(a, b), isFalse);
    });

    // L4 — masked-CNIC rendering for the A4c claim probe (02-09). The locked UI-SPEC copy
    // writes `XXXXX-XXXXXX X-X`, an ambiguous space; this pins the unambiguous bullet form.
    test('maskedFormat() renders XXXXX-•••••••-• (first-5 shown, middle-7 + last-1 bulleted)',
        () {
      final cnic = CnicValueObject('1234512345671');
      expect(cnic.maskedFormat(), '12345-•••••••-•');
    });

    test('maskedFormat() never contains any of the middle-7 or last-1 raw digits', () {
      final cnic = CnicValueObject('9876543210987');
      final masked = cnic.maskedFormat();
      expect(masked.startsWith('98765-'), isTrue);
      expect(masked.contains('43210987'), isFalse);
    });
  });
}
