import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:supabase_flutter/supabase_flutter.dart';

/// A typed failure for the MFA flows. Carries a user-safe, already-localized
/// message; the UI surfaces [message] verbatim (it never reveals timing or
/// which digit was wrong — T-01-39 / the enumeration-safety spirit of D-45).
class MfaException implements Exception {
  const MfaException(this.message);

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  @override
  String toString() => 'MfaException: $message';
}

/// The result of starting a TOTP enrollment ([MfaRepository.enrollTotp]).
///
/// SECURITY (T-01-38): [secret] and the derived `otpauth://` URI are sensitive
/// provisioning material. They are returned for the enrollment UI ONLY and must
/// NEVER be written to a log / `debugPrint` / analytics. The repository logs the
/// fact of enrollment, never the secret.
class MfaEnrollResult {
  const MfaEnrollResult({
    required this.factorId,
    required this.secret,
    required this.rawQrCode,
  });

  /// The unverified factor's id — passed to [MfaRepository.verifyEnrollment].
  final String factorId;

  /// The raw base32 TOTP secret, shown in a copyable field and fed (with the
  /// user's email) into [MfaRepository.buildOtpAuthUri] for the QR.
  final String secret;

  /// The GoTrue Data-URI image (`data:image/svg+xml;...`). KEPT FOR REFERENCE
  /// ONLY — the UI renders the QR from [MfaRepository.buildOtpAuthUri] via
  /// `qr_flutter`'s `QrImageView`, NOT from this image (QrImageView takes an
  /// otpauth:// string, not image bytes — the must_have fix vs. the prior plan).
  final String rawQrCode;
}

/// Thin wrapper over the Supabase GoTrue MFA API (supabase_flutter 2.14.1 /
/// gotrue 2.21.0) for AUTH-10 (TOTP MFA).
///
/// No UI, no Riverpod state — [MfaNotifier] / the screens build on it. The
/// authoritative AAL2 upgrade is server-side (GoTrue mints the aal2 JWT after a
/// successful `verify`); Flutter can neither mint nor fake it (T-01-37).
class MfaRepository {
  MfaRepository(this._supabase);

  final SupabaseClient _supabase;

  GoTrueMFAApi get _mfa => _supabase.auth.mfa;

  /// The issuer shown in authenticator apps (and embedded in the otpauth:// URI).
  static const String issuer = 'Wumi Health';

  /// Builds the standard `otpauth://totp/...` provisioning URI from the user's
  /// [email] and the enrollment [secret].
  ///
  /// This is the string fed to `QrImageView(data: ...)` — qr_flutter renders a
  /// scannable QR from THIS, never from the `mfa.enroll()` Data-URI image
  /// (TOTPEnrollment.qrCode). Format (the de-facto Key-Uri standard):
  ///   otpauth://totp/Wumi%20Health:user%40example.com?secret=ABC&issuer=Wumi%20Health
  ///
  /// SECURITY (T-01-38): the result embeds the TOTP secret — never log it.
  String buildOtpAuthUri(String email, String secret, {String? issuer}) {
    final iss = issuer ?? MfaRepository.issuer;
    final encodedIssuer = Uri.encodeComponent(iss);
    final encodedEmail = Uri.encodeComponent(email);
    return 'otpauth://totp/$encodedIssuer:$encodedEmail'
        '?secret=$secret&issuer=$encodedIssuer';
  }

  /// Starts TOTP enrollment — creates a new *unverified* factor and returns its
  /// id + secret (+ the reference Data-URI image).
  ///
  /// NOTE (API contract, gotrue 2.21.0): `enroll(totp)` REQUIRES an [issuer] or
  /// it throws an `ArgumentError`; we always pass [issuer]. On any GoTrue error
  /// we surface a typed [MfaException] with the caller-supplied [errorMessage].
  Future<MfaEnrollResult> enrollTotp({required String errorMessage}) async {
    try {
      final res = await _mfa.enroll(
        factorType: FactorType.totp,
        issuer: issuer,
        friendlyName: 'Wumi Health Authenticator',
      );
      final totp = res.totp;
      if (totp == null) {
        // Defensive: a totp enroll must return a totp block.
        throw MfaException(errorMessage);
      }
      // T-01-38: log the FACT of enrollment only — never the secret / URI / QR.
      if (kDebugMode) debugPrint('[mfa] TOTP enrollment initiated');
      return MfaEnrollResult(
        factorId: res.id,
        secret: totp.secret,
        rawQrCode: totp.qrCode,
      );
    } on AuthException {
      throw MfaException(errorMessage);
    }
  }

  /// Verifies the just-enrolled factor with the 6-digit [code] the user copied
  /// from their authenticator app (challenge → verify). On success GoTrue
  /// promotes the session to aal2 and marks the factor `verified`.
  ///
  /// On a wrong/expired code (an [AuthException]) throws a typed [MfaException]
  /// carrying [errorMessage] — the UI shows it without leaking which part failed.
  Future<void> verifyEnrollment(
    String factorId,
    String code, {
    required String errorMessage,
  }) async {
    try {
      final challenge = await _mfa.challenge(factorId: factorId);
      await _mfa.verify(
        factorId: factorId,
        challengeId: challenge.id,
        code: code,
      );
    } on AuthException {
      throw MfaException(errorMessage);
    }
  }

  /// Challenges an already-verified factor and verifies the [code] in one
  /// round-trip — the AAL2 login gate (UI-SPEC 3.2). On success the session is
  /// upgraded to aal2; on a wrong code throws a typed [MfaException].
  Future<void> challengeAndVerify(
    String factorId,
    String code, {
    required String errorMessage,
  }) async {
    try {
      await _mfa.challengeAndVerify(factorId: factorId, code: code);
    } on AuthException {
      throw MfaException(errorMessage);
    }
  }

  /// The user's VERIFIED TOTP factors (GoTrue filters unverified ones out of the
  /// `.totp` list). Used by the router redirect (factor present ⇒ challenge gate)
  /// and the challenge screen (to get the factor id).
  ///
  /// SIGNED-OUT GUARD (root-cause fix, 2026-06-25): gotrue's `listFactors()`
  /// ALWAYS calls `refreshSession()` first ("to get the latest list of factors").
  /// When signed OUT that refresh fails with "no refresh token found", and because
  /// `mfaFactorsProvider` re-runs on every auth-state change, an in-app sign-out
  /// (e.g. "Back to sign in" from MFA setup, or any Log out) spun an exponential
  /// `refreshSession` retry loop that saturated the GoTrue client — starving the
  /// NEXT authenticated operation (the post-sign-out MFA-enroll 30–45 s hang) and
  /// matching the "Can't refresh session, no refresh token found" loop reported
  /// with DF-25. There are no factors when signed out, so short-circuit BEFORE
  /// touching gotrue (no `refreshSession`, no loop).
  Future<List<Factor>> listTotpFactors() async {
    if (_supabase.auth.currentSession == null) return const [];
    final res = await _mfa.listFactors();
    return res.totp;
  }

  /// The id of the first verified TOTP factor, or null if none is enrolled.
  String? firstFactorId(List<Factor> factors) =>
      factors.isEmpty ? null : factors.first.id;

  /// Whether the active session has already reached AAL2 (MFA satisfied this
  /// session). Read live from GoTrue's assurance-level helper (synchronous).
  bool isAal2() {
    final aal = _mfa.getAuthenticatorAssuranceLevel();
    return aal.currentLevel == AuthenticatorAssuranceLevels.aal2;
  }
}
