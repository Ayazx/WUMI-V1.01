/// The Wumi Health App ID value object (AUTH-06, D2-03).
///
/// Format: `WMH-` + 7 Crockford base32 symbols + 1 mod-37 check symbol (RESEARCH.md "App ID
/// generation", verified against the Crockford spec + Baeldung "Crockford's Base32").
/// Generation is SERVER-SIDE ONLY (`authz.issue_app_id()`, migration …0022) so the uniqueness
/// check against `public.patients.app_id` is atomic. THIS class only VALIDATES and FORMATS a
/// candidate string for display/input — it never generates one.
///
/// Mirrors [PasswordPolicy]'s shape (`lib/features/auth/domain/password_policy.dart`): a pure,
/// l10n-free, unit-testable static-API class plus a small immutable value object.
class AppId {
  /// Constructs an [AppId] from a full `WMH-XXXXXXXX` string (case-insensitive; ambiguous
  /// characters `I`/`L`→`1` and `O`→`0` are normalized on parse — see [AppId.parse]). Throws
  /// [FormatException] if the prefix, length, alphabet, or check digit do not validate.
  AppId(String value) : normalized = _normalize(value) {
    if (!_hasValidPrefixAndLength(normalized)) {
      throw const FormatException(
        'App ID must be "WMH-" followed by exactly 8 characters '
        '(7 body symbols + 1 check symbol)',
      );
    }
    if (!_hasValidAlphabet(normalized)) {
      throw const FormatException(
        'App ID body must use only the Crockford base32 alphabet '
        '(0-9, A-H, J, K, M, N, P-T, V-Z) plus the check-symbol extension (*~\$=U)',
      );
    }
    if (!_checkDigitMatches(normalized)) {
      throw const FormatException('App ID check digit does not match');
    }
  }

  /// The normalized, upper-case, dash-included form (`WMH-XXXXXXXX`) — always upper-case on
  /// output regardless of the case of the input passed to the constructor/[parse].
  final String normalized;

  /// The Crockford base32 alphabet — 32 symbols, deliberately excluding `I`, `L`, `O`, `U`
  /// (visually ambiguous with `1`, `1`, `0`, and easily mistaken for `V`) to make a human-typed
  /// ID robust against transcription errors.
  static const String _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// The 5 check-symbol-extension characters for mod-37 residues 32..36 (37 is the smallest
  /// prime greater than 32 — the standard Crockford check-symbol extension).
  static const String _checkExtension = '*~\$=U';

  /// Attempts to construct an [AppId] from [input], returning `null` instead of throwing if
  /// [input] does not validate. Useful for a non-throwing form-field check.
  static AppId? tryParse(String input) {
    try {
      return AppId(input);
    } on FormatException {
      return null;
    }
  }

  /// Normalizes user-typed input before validation: upper-cases, strips a leading `WMH-` (in
  /// any case) and any internal dashes/whitespace, then maps ambiguous characters a user might
  /// type for a visually-similar Crockford symbol (`I`/`L` → `1`, `O` → `0`) per the Crockford
  /// decode-tolerance convention (RESEARCH.md "Decode tolerance: accept lower/upper; map
  /// I/L→1, O→0 on input; display always upper"). Returns the canonical `WMH-XXXXXXXX` form
  /// (re-inserting the single dash) WITHOUT validating it — validation happens in the
  /// constructor.
  static String _normalize(String input) {
    var s = input.toUpperCase().replaceAll(RegExp(r'\s'), '');
    if (s.startsWith('WMH-')) {
      s = s.substring(4);
    } else if (s.startsWith('WMH')) {
      s = s.substring(3);
    }
    s = s.replaceAll('-', '');
    // ORDER IS LOAD-BEARING (IN-01, 02-REVIEW.md): the I/L→1, O→0
    // substitution MUST run AFTER the prefix/dash stripping above. Running it
    // first would corrupt the prefix detection for input typed with confusable
    // letters (e.g. a user-typed `WMH-O123...` where `O` stands for the digit
    // 0) — stripping never removes anything the substitution needs (a dash is
    // not itself confusable with I/L/O), so strip-then-substitute is the one
    // safe ordering. Do not reorder these steps.
    s = s.replaceAll('I', '1').replaceAll('L', '1').replaceAll('O', '0');
    return 'WMH-$s';
  }

  static bool _hasValidPrefixAndLength(String normalized) {
    if (!normalized.startsWith('WMH-')) return false;
    final body = normalized.substring(4);
    return body.length == 8;
  }

  static bool _hasValidAlphabet(String normalized) {
    final body = normalized.substring(4, normalized.length - 1);
    for (final ch in body.split('')) {
      if (!_alphabet.contains(ch)) return false;
    }
    final checkChar = normalized.substring(normalized.length - 1);
    return _alphabet.contains(checkChar) || _checkExtension.contains(checkChar);
  }

  static bool _checkDigitMatches(String normalized) {
    final body = normalized.substring(4, normalized.length - 1);
    final checkChar = normalized.substring(normalized.length - 1);

    var value = 0;
    for (final ch in body.split('')) {
      final idx = _alphabet.indexOf(ch);
      if (idx < 0) return false;
      value = (value * 32 + idx) % 37;
    }

    final expectedChar = value < 32 ? _alphabet[value] : _checkExtension[value - 32];
    return expectedChar == checkChar;
  }

  /// Renders the canonical upper-case `WMH-XXXXXXXX` display form.
  String format() => normalized;

  @override
  bool operator ==(Object other) => other is AppId && other.normalized == normalized;

  @override
  int get hashCode => normalized.hashCode;

  @override
  String toString() => format();
}
