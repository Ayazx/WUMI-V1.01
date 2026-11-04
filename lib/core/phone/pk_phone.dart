/// The Pakistani mobile-phone value object (L7 — shared client/server algorithm).
///
/// Mirrors the SAME normalization rule as the server-side `authz.normalize_pk_phone`
/// helper (Plan 09, migration …0042): strip all non-digit characters, prefix a leading `0`
/// if the stripped value is missing it (a user may type `3001234567` instead of
/// `03001234567`), assert the result is exactly 11 digits, and format for display as
/// `03XX-XXXXXXX`. Client and server MUST compute the identical [normalized] output for
/// the same input — this value object exists specifically so that invariant cannot drift
/// (02-REVIEWS.md L7).
///
/// Mirrors [CnicValueObject]'s shape: a pure, l10n-free, unit-testable static-API class
/// with no Riverpod/Supabase/I-O.
class PkPhone {
  /// Constructs a [PkPhone] from any user-typed [input] (with or without the leading `0`,
  /// with or without dashes/spaces/a `+92`/`92` country-code prefix stripped by the caller).
  /// Throws [FormatException] if the normalized result is not exactly 11 digits starting
  /// with `03`.
  PkPhone(String input) : normalized = _normalize(input) {
    if (!isValidNormalized(normalized)) {
      throw const FormatException(
        'Phone must normalize to 11 digits starting with 03 (03XX-XXXXXXX)',
      );
    }
  }

  /// The canonical stored/compared form: exactly 11 digits, no dashes, always starting
  /// `03` (e.g. `03001234567`). This is what a caller passes to the server-side
  /// `authz.normalize_pk_phone` RPC for comparison/storage.
  final String normalized;

  /// Strips non-digits and prefixes a leading `0` if missing, WITHOUT validating —
  /// callers use [PkPhone.new] (which validates) or this static helper directly for a
  /// non-throwing pre-check.
  static String _normalize(String input) {
    var digits = input.replaceAll(RegExp(r'\D'), '');
    // A user may type the local 10-digit form (no leading 0) — e.g. "3001234567".
    if (digits.length == 10 && !digits.startsWith('0')) {
      digits = '0$digits';
    }
    return digits;
  }

  /// True iff [normalizedDigits] is exactly 11 numeric digits starting with `03` (the
  /// Pakistani mobile prefix). Single source of truth for "is this a well-formed
  /// normalized phone" — the constructor enforces it, and callers may use it as a
  /// non-throwing pre-check (e.g. a form-field validator).
  static bool isValidNormalized(String normalizedDigits) {
    return RegExp(r'^03\d{9}$').hasMatch(normalizedDigits);
  }

  /// Attempts to construct a [PkPhone] from [input], returning `null` instead of
  /// throwing if it does not validate. Useful for a non-throwing form-field check.
  static PkPhone? tryParse(String input) {
    try {
      return PkPhone(input);
    } on FormatException {
      return null;
    }
  }

  /// Renders the DISPLAY form `03XX-XXXXXXX` (4 digits, dash, 7 digits) — the standard
  /// Pakistani mobile-number printed format. [normalized] remains the stored/compared form.
  String get display => '${normalized.substring(0, 4)}-${normalized.substring(4)}';

  @override
  bool operator ==(Object other) => other is PkPhone && other.normalized == normalized;

  @override
  int get hashCode => normalized.hashCode;

  @override
  String toString() => display;
}
