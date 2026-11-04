/// A pure-Dart, zxcvbn-inspired password strength scorer returning an integer
/// **0–4** (D-46, AUTH-04). No external dependencies, no platform channel.
///
/// Scoring philosophy is NIST length-forward: length is the dominant signal,
/// character-class diversity is secondary, and a small dictionary of common
/// passwords / obvious patterns caps the score so a long-but-trivial password
/// cannot score high.
///
/// Score meaning (mirrors the conventional zxcvbn 0–4 bands):
///   0 — too short (< [minLength]) or empty: unusable
///   1 — very weak: meets minimum length but trivial (common word / single
///       character class)
///   2 — weak: minimum length with some diversity
///   3 — fair: good length + mixed character classes (≥ 3 classes) OR long
///   4 — strong: length-forward (≥ [strongLength]) or high diversity + length
///
/// The thresholds are tuned to the AUTH-04 contract encoded in
/// `test/features/auth/password_strength_test.dart`:
///   score('')                            == 0
///   score('a')                           == 0
///   score('password')                    == 1
///   score('Tr0ub4dor&3')                 == 3
///   score('correcthorsebatterystaple1!') == 4
abstract final class PasswordStrength {
  /// Minimum length below which a password always scores 0 (NIST floor).
  static const int minLength = 8;

  /// Length at or above which a non-trivial password reaches the top band.
  static const int strongLength = 16;

  /// A small set of well-known weak passwords / tokens. A password that IS one
  /// of these (or is one of these followed only by trivial trailing characters)
  /// is capped at score 1 no matter its length.
  static const Set<String> _commonPasswords = {
    'password',
    'passw0rd',
    '12345678',
    '123456789',
    'qwerty',
    'qwertyuiop',
    'letmein',
    'iloveyou',
    'admin',
    'welcome',
    'monkey',
    'abc123',
    'football',
    'dragon',
    'sunshine',
    'master',
    'superman',
  };

  /// Returns a strength score in the range 0–4 for [password].
  static int score(String password) {
    if (password.isEmpty) return 0;
    if (password.length < minLength) return 0;

    // Cap obvious dictionary passwords at 1 regardless of length/diversity.
    if (_isCommon(password)) return 1;

    final classes = _characterClassCount(password);
    final len = password.length;

    // Length-forward top band: a long passphrase is strong even with low
    // per-character diversity (the "correct horse battery staple" insight).
    if (len >= strongLength) return 4;

    // Single character class (e.g. all-lowercase) at minimum length: very weak.
    if (classes <= 1) return 1;

    // Build a length+diversity score for the 8–15 char middle band.
    //
    // Diversity is rewarded, but reaching the top band (4) below [strongLength]
    // requires real length as well — pure character-class diversity on a short
    // token is the classic zxcvbn trap (e.g. `Tr0ub4dor&3`: 11 chars, all four
    // classes, yet low real entropy because it is one leet-substituted word).
    // Such a token tops out at 3; a genuinely long passphrase hits 4 via the
    // length-forward branch above.
    var s = 1;
    if (len >= 10) s++; // 10+ chars
    if (classes >= 3) s++; // 3+ character classes (lower/upper/digit/symbol)
    if (len >= 12 && classes >= 4) s++; // full diversity AND meaningful length

    return s.clamp(1, 4);
  }

  /// True when [password] is a known-common token, or a known-common token
  /// followed only by a short trivial suffix (e.g. `password1`, `qwerty!`).
  static bool _isCommon(String password) {
    final lower = password.toLowerCase();
    if (_commonPasswords.contains(lower)) return true;

    // Strip a short trailing run of digits/symbols and re-check the stem, so
    // `password1`, `password!`, `qwerty123` are still recognized as trivial.
    final stem = lower.replaceFirst(RegExp(r'[0-9!@#\$%^&*._-]{1,3}$'), '');
    if (stem != lower && _commonPasswords.contains(stem)) return true;

    return false;
  }

  /// Counts how many of the four character classes (lowercase, uppercase,
  /// digit, symbol) appear in [password].
  static int _characterClassCount(String password) {
    var count = 0;
    if (RegExp(r'[a-z]').hasMatch(password)) count++;
    if (RegExp(r'[A-Z]').hasMatch(password)) count++;
    if (RegExp(r'[0-9]').hasMatch(password)) count++;
    if (RegExp(r'[^a-zA-Z0-9]').hasMatch(password)) count++;
    return count;
  }
}
