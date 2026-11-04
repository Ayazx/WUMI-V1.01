/// The Pakistani CNIC value object (AUTH-05).
///
/// ENGINEERING.md §11 named prior-build defect: "CNIC stored with dashes; uniqueness check never
/// invoked." This corrects both: the CANONICAL stored/compared form is ALWAYS the raw 13-digit
/// string (no dashes) — [raw] is what a caller sends to the server-side blind-index RPC
/// (`authz.cnic_blind_index`, migration …0017) for the uniqueness check. [format] renders the
/// dashed `XXXXX-XXXXXXX-X` form for DISPLAY ONLY; it is never what gets stored or compared.
///
/// Ported + corrected from `../medical_signup/lib/services/validation_service.dart`
/// (`CNICFormatter` / `CNICValidator`) and `../medical_signup/lib/models/cnic.dart` (`isValid`/
/// `cleanNumber`) per ENGINEERING.md §10 salvage guidance — that source stored+compared the DASHED
/// 15-character string (`XXXXX-XXXXXXX-X`), which is exactly the defect being corrected here.
///
/// Mirrors [PasswordPolicy]'s shape (`lib/features/auth/domain/password_policy.dart`): a pure,
/// l10n-free, unit-testable static-API class plus a small immutable value object — no Riverpod,
/// no Supabase, no I/O.
class CnicValueObject {
  /// Constructs a [CnicValueObject] from a RAW 13-digit string (no dashes). Throws
  /// [FormatException] if [rawDigits] is not exactly 13 numeric digits — callers normalize
  /// (strip dashes/whitespace) via [CnicValueObject.parse] before construction if the input may
  /// come formatted.
  CnicValueObject(String rawDigits) : raw = rawDigits {
    if (!isValidRaw(rawDigits)) {
      throw const FormatException(
        'CNIC must be exactly 13 numeric digits (raw, no dashes)',
      );
    }
  }

  /// The canonical stored/compared form: exactly 13 digits, NEVER dashed. This is what a
  /// caller passes to the server-side `authz.cnic_blind_index()` RPC (never the raw CNIC
  /// itself leaves the device unencrypted over the wire — see the migration header for the
  /// server-side blind-index lookup pattern) and what round-trips losslessly with [format].
  final String raw;

  /// Strips any non-digit characters (dashes, spaces) from [input] and constructs a
  /// [CnicValueObject] from the result. Throws [FormatException] if the stripped input is not
  /// exactly 13 digits. This is the normalizing entry point for user-typed/formatted input
  /// (e.g. `"12345-1234567-1"` or `"1234512345671"` both parse to the same raw value).
  factory CnicValueObject.parse(String input) {
    final stripped = input.replaceAll(RegExp(r'\D'), '');
    return CnicValueObject(stripped);
  }

  /// True iff [rawDigits] is exactly 13 numeric characters (no dashes, no whitespace, no
  /// letters). This is the single source of truth for "is this a well-formed raw CNIC" —
  /// [CnicValueObject]'s constructor enforces it, and callers may use it as a non-throwing
  /// pre-check (e.g. a form-field validator).
  static bool isValidRaw(String rawDigits) {
    return RegExp(r'^\d{13}$').hasMatch(rawDigits);
  }

  /// Renders the DISPLAY form `XXXXX-XXXXXXX-X` (5 digits, dash, 7 digits, dash, 1 digit) —
  /// the Pakistani CNIC's standard printed format. This is ONLY for showing the value to a
  /// user; [raw] remains the stored/compared form.
  String format() {
    return '${raw.substring(0, 5)}-${raw.substring(5, 12)}-${raw.substring(12, 13)}';
  }

  /// Renders the MASKED display form `XXXXX-•••••••-•` (first-5 shown, middle-7 bulleted,
  /// last-1 bulleted) — the L4-pinned disambiguation of 02-UI-SPEC §A4c's masked-CNIC copy
  /// (the spec's own `XXXXX-XXXXXX X-X` has an ambiguous space that renders inconsistently
  /// across platforms; this unambiguous bullet form is the execution-level fix). Used ONLY on
  /// the A4c claim-probe screen, which must NEVER render the full CNIC (T-02-38).
  String maskedFormat() {
    return '${raw.substring(0, 5)}-•••••••-•';
  }

  @override
  bool operator ==(Object other) => other is CnicValueObject && other.raw == raw;

  @override
  int get hashCode => raw.hashCode;

  @override
  String toString() => format();
}
