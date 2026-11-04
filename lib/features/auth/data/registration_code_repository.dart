/// Client-side helper for staff registration codes (D-25/D-26).
///
/// IMPORTANT BOUNDARY — this repository does CLIENT-SIDE PRE-VALIDATION ONLY:
///
///   * The authoritative validation + ATOMIC single-use CONSUME happens
///     SERVER-SIDE. At signup the code travels in `raw_user_meta_data`
///     (`AuthRepository.signUp(registrationCode: …)`); the signup trigger
///     (migration 012) calls `authz.consume_registration_code()` under
///     `FOR UPDATE`, which is the ONLY path that marks a code used and assigns
///     the bound role. The client can NEVER consume a code or learn a code's
///     role — that would be an enumeration / race vector (D-26/D-45).
///
///   * [validateCodeFormat] is a cheap shape check to give immediate UX
///     feedback ("that doesn't look like a code") before a network round-trip.
///     A `true` result means only "well-formed", never "valid" or "unused".
///
/// There is deliberately NO method here that calls `consume_registration_code`
/// or otherwise reaches into the `authz` schema — that schema is not exposed to
/// PostgREST, and the consume is the trigger's job alone.
class RegistrationCodeRepository {
  const RegistrationCodeRepository();

  /// Registration codes are admin-issued, URL-safe alphanumeric strings. Their
  /// length is NOT fixed — the seed alone ships 9-char (DOCTOR123) and 10-char
  /// (CLINICDOCS) codes, and admins may issue others — and the server
  /// (`consume_registration_code`) enforces no length at all (it just looks the
  /// code up). So this client check only rejects obvious garbage, accepting any
  /// alphanumeric code within a sane length range. (Previously hard-coded to
  /// EXACTLY 9, which wrongly rejected the valid 10-char CLINICDOCS before it ever
  /// reached the server.)
  static const int codeMinLength = 6;
  static const int codeMaxLength = 32;

  static final RegExp _codePattern = RegExp(r'^[A-Za-z0-9]{6,32}$');

  /// Returns true when [code] is well-formed: [codeMinLength]–[codeMaxLength]
  /// alphanumeric characters. This is a FORMAT check only — it does NOT verify the
  /// code exists, is unused, or is unexpired (that is the server trigger's job).
  bool validateCodeFormat(String code) => _codePattern.hasMatch(code.trim());
}
