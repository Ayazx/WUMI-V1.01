/// The ONE canonical password policy (DF-30 / DC-3), enforced IDENTICALLY on the
/// CLIENT (this class + the live [PasswordRequirementsChecklist]) and the GoTrue
/// SERVER.
///
/// Server side (config.toml `[auth]`, mirrored on `wumi-health-dev` via the
/// dashboard — DF-19): `minimum_password_length = 8` +
/// `password_requirements = "lower_upper_letters_digits_symbols"`. That preset
/// requires at least one of each of the four character groups — lowercase,
/// uppercase, digit, symbol — plus the length floor. This class encodes EXACTLY
/// those five rules, so a password the client accepts is NEVER rejected by the
/// server (the founder's UAT #8 symptom — an opaque client gate weaker/stronger
/// than the server's).
///
/// SCORING vs POLICY: [PasswordStrength] (the 0–4 zxcvbn meter, D-46) stays as the
/// advisory strength HINT shown alongside; THIS class is the authoritative GATE.
/// A composition-valid but weak password (e.g. "Password1!") satisfies the policy
/// AND is accepted by the server, so the client accepts it too (meter shows
/// "Weak" but does not block) — keeping client == server by construction.
abstract final class PasswordPolicy {
  /// Minimum length (mirrors GoTrue `minimum_password_length`).
  static const int minLength = 8;

  static bool hasMinLength(String password) => password.length >= minLength;

  static bool hasLower(String password) => RegExp('[a-z]').hasMatch(password);

  static bool hasUpper(String password) => RegExp('[A-Z]').hasMatch(password);

  static bool hasDigit(String password) => RegExp('[0-9]').hasMatch(password);

  /// The server's exact symbol group. VERIFIED (2026-06-25) against the live
  /// `GOTRUE_PASSWORD_REQUIRED_CHARACTERS` (the `lower_upper_letters_digits_symbols`
  /// preset expands its 4th group to) — it is EXACTLY the 32 ASCII punctuation
  /// characters below. Deliberately NOT a space and NOT any non-ASCII character:
  /// the server does not count those as symbols, so neither may the client, else
  /// the client would accept a password the server rejects (the inverse of the
  /// DF-30 bug). This string is byte-for-byte the server set (DC-3 exact parity).
  static const String symbols = r"""!"#$%&'()*+,-./:;<=>?@[\]^_`{|}~""";

  /// Whether [password] contains at least one symbol from the server's [symbols]
  /// set (the `..._symbols` group).
  static bool hasSpecial(String password) =>
      password.split('').any((ch) => symbols.contains(ch));

  /// Whether [password] satisfies ALL five rules — the single submit gate shared
  /// by every password-entry screen (sign-up, reset, future change-password).
  static bool isSatisfied(String password) =>
      hasMinLength(password) &&
      hasLower(password) &&
      hasUpper(password) &&
      hasDigit(password) &&
      hasSpecial(password);

  /// The ordered rule set as (kind, met) pairs — the live checklist renders one
  /// row per entry, mapping [PasswordRule] to a localized label. Kept l10n-free
  /// so the policy stays a pure, unit-testable domain object.
  static List<({PasswordRule rule, bool met})> evaluate(String password) => [
        (rule: PasswordRule.minLength, met: hasMinLength(password)),
        (rule: PasswordRule.lower, met: hasLower(password)),
        (rule: PasswordRule.upper, met: hasUpper(password)),
        (rule: PasswordRule.digit, met: hasDigit(password)),
        (rule: PasswordRule.special, met: hasSpecial(password)),
      ];
}

/// The five canonical password rules (DF-30). The UI maps each to a localized
/// checklist label; the order here is the display order.
enum PasswordRule { minLength, lower, upper, digit, special }
