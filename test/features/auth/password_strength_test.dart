import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/auth/domain/password_strength.dart';

// AUTH-04 (D-46) — PasswordStrength is a pure-Dart, zxcvbn-style scorer
// returning 0–4 (NIST length-forward). Pure logic — no platform channel — so
// these tests need no mocks. The expected scores below encode the intended
// scoring contract from 01-05-PLAN.md.

void main() {
  group('PasswordStrength scorer (AUTH-04)', () {
    test('empty string scores 0', () {
      expect(PasswordStrength.score(''), 0);
    });

    test('"a" scores 0 (too short)', () {
      expect(PasswordStrength.score('a'), 0);
    });

    test('"password" scores 1 (common word)', () {
      expect(PasswordStrength.score('password'), 1);
    });

    test('"Tr0ub4dor&3" scores 3 (fair)', () {
      expect(PasswordStrength.score('Tr0ub4dor&3'), 3);
    });

    test('"correcthorsebatterystaple1!" scores 4 (strong, length-forward)', () {
      expect(PasswordStrength.score('correcthorsebatterystaple1!'), 4);
    });

    // ── Additional guards on the contract boundaries ─────────────────────────

    test('a password shorter than the 8-char floor always scores 0', () {
      expect(PasswordStrength.score('Ab1!'), 0);
      expect(PasswordStrength.score('1234567'), 0); // 7 chars
    });

    test('common password with a trivial suffix is still capped at 1', () {
      expect(PasswordStrength.score('password1'), 1);
      expect(PasswordStrength.score('qwerty123'), 1);
    });

    test('score is always within the 0..4 band', () {
      for (final pw in <String>[
        '',
        'a',
        'abcdefgh',
        'Abcdefg1',
        'Tr0ub4dor&3',
        'correcthorsebatterystaple1!',
        'A1!aaaaaaaaaaaaaaaaaaaaaaaaaa',
      ]) {
        final s = PasswordStrength.score(pw);
        expect(s, inInclusiveRange(0, 4), reason: 'score("$pw") out of range');
      }
    });
  });
}
