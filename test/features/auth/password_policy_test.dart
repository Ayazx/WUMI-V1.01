import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/auth/domain/password_policy.dart';

// DF-30 / DC-3 — PasswordPolicy is the ONE canonical client-side gate that mirrors
// the GoTrue server policy EXACTLY (min 8 + lowercase + uppercase + digit + symbol,
// the `lower_upper_letters_digits_symbols` preset). Pure logic — no mocks. These
// tests pin the client == server contract so a future refactor can't silently
// weaken it back to the strength-score gate (the founder UAT #8 mismatch).
void main() {
  group('PasswordPolicy', () {
    test('minLength mirrors GoTrue minimum_password_length (8)', () {
      expect(PasswordPolicy.minLength, 8);
    });

    test('rejects a password missing ANY single rule', () {
      expect(PasswordPolicy.isSatisfied('Aa1!aaa'), isFalse, reason: '7 chars');
      expect(PasswordPolicy.isSatisfied('aaaaaa1!'), isFalse, reason: 'no upper');
      expect(PasswordPolicy.isSatisfied('AAAAAA1!'), isFalse, reason: 'no lower');
      expect(PasswordPolicy.isSatisfied('Aaaaaaa!'), isFalse, reason: 'no digit');
      expect(PasswordPolicy.isSatisfied('Aaaaaaa1'), isFalse, reason: 'no symbol');
    });

    test('accepts a password meeting all five rules', () {
      expect(PasswordPolicy.isSatisfied('Wumi@2026'), isTrue);
      expect(PasswordPolicy.isSatisfied('Abcdef1!'), isTrue);
    });

    test('accepts a composition-valid but WEAK password (client == server)', () {
      // "Password1!" scores low on the zxcvbn meter (common stem) but satisfies
      // the COMPOSITION policy, and the GoTrue server accepts it (it checks
      // composition, not commonness). The client MUST accept it too, else the
      // client is stricter than the server — the inverse of the DF-30 bug, but
      // still a client/server divergence.
      expect(PasswordPolicy.isSatisfied('Password1!'), isTrue);
    });

    test('individual predicates', () {
      expect(PasswordPolicy.hasMinLength('1234567'), isFalse);
      expect(PasswordPolicy.hasMinLength('12345678'), isTrue);
      expect(PasswordPolicy.hasLower('ABC123!'), isFalse);
      expect(PasswordPolicy.hasLower('aBC123!'), isTrue);
      expect(PasswordPolicy.hasUpper('abc123!'), isFalse);
      expect(PasswordPolicy.hasUpper('aBc123!'), isTrue);
      expect(PasswordPolicy.hasDigit('abcDEF!'), isFalse);
      expect(PasswordPolicy.hasDigit('abcDE9!'), isTrue);
      expect(PasswordPolicy.hasSpecial('abcDE12'), isFalse);
      expect(PasswordPolicy.hasSpecial('abcDE1!'), isTrue);
    });

    test('symbol parity: space and non-ASCII are NOT symbols (server-exact)', () {
      // GoTrue's symbol group is the 32 ASCII punctuation chars only (verified
      // against the live GOTRUE_PASSWORD_REQUIRED_CHARACTERS). A space or a
      // unicode char is NOT a symbol server-side, so the client must not count it
      // either — otherwise the client accepts a password the server rejects.
      expect(PasswordPolicy.hasSpecial('Abcdef1 '), isFalse, reason: 'space');
      expect(PasswordPolicy.hasSpecial('Abcdef1é'), isFalse, reason: 'non-ASCII');
      expect(PasswordPolicy.isSatisfied('Abcdef1 '), isFalse,
          reason: 'space cannot satisfy the symbol rule');
      // Every ASCII punctuation char DOES count — including the edge ones.
      expect(PasswordPolicy.hasSpecial('Abcdef1~'), isTrue, reason: 'tilde');
      expect(PasswordPolicy.hasSpecial('Abcdef1`'), isTrue, reason: 'backtick');
      expect(PasswordPolicy.hasSpecial(r'Abcdef1\'), isTrue, reason: 'backslash');
    });

    test('evaluate returns the five rules in display order', () {
      final rules = PasswordPolicy.evaluate('Wumi@2026');
      expect(rules.map((r) => r.rule).toList(), const [
        PasswordRule.minLength,
        PasswordRule.lower,
        PasswordRule.upper,
        PasswordRule.digit,
        PasswordRule.special,
      ]);
      expect(rules.every((r) => r.met), isTrue);
    });

    test('evaluate reflects partial completion live', () {
      final byRule = {
        for (final r in PasswordPolicy.evaluate('lowercase')) r.rule: r.met,
      };
      expect(byRule[PasswordRule.minLength], isTrue, reason: '9 chars');
      expect(byRule[PasswordRule.lower], isTrue);
      expect(byRule[PasswordRule.upper], isFalse);
      expect(byRule[PasswordRule.digit], isFalse);
      expect(byRule[PasswordRule.special], isFalse);
    });
  });
}
