import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

/// The outcome of a step-up / assurance check (AUTH-07 / D-39 / D-50).
enum StepUpResult {
  /// The session already satisfies the required assurance — proceed.
  allowed,

  /// MFA is required and not yet satisfied this session — route to the MFA
  /// challenge (a verified factor exists) or enrollment (none yet).
  mfaRequired,

  /// A biometric step-up is required. Reserved for Plan 09 (biometric / Vault
  /// step-up, D-52/D-53); this phase never returns it from the default path —
  /// it exists so the Plan-09 test can turn green without reshaping the enum.
  biometricRequired,
}

/// A PURE assurance-level gate (no I/O) used by the router redirect + future
/// sensitive-action gates (AUTH-07 / D-39).
///
/// It reads the `aal` claim from the session's access-token JWT (GoTrue mints
/// `aal2` after a successful MFA verify — Flutter cannot fake it, T-01-37) and
/// combines it with the verified-factor list to decide whether a step-up is
/// owed. Pure ⇒ unit-testable without a live backend.
class StepUpGate {
  const StepUpGate._();

  /// Decides the step-up outcome for [session] given the user's verified
  /// [factors].
  ///
  /// 5-case logic (the interfaces' contract):
  ///   1. no session            → mfaRequired (nothing is assured yet);
  ///   2. already aal2          → allowed (MFA satisfied this session);
  ///   3. factor enrolled, aal1 → mfaRequired (must pass the challenge);
  ///   4. [biometricAvailable] && a biometric step-up is owed
  ///                            → biometricRequired (Plan 09 turns this on);
  ///   5. otherwise             → allowed.
  ///
  /// [biometricAvailable] defaults false; the biometric branch is dormant this
  /// phase (Plan 09 wires the real biometric step-up, D-52).
  static StepUpResult check(
    Session? session,
    List<Factor> factors, {
    bool biometricAvailable = false,
  }) {
    // (1) No session → nothing is assured.
    if (session == null) return StepUpResult.mfaRequired;

    final aal = _aalFromAccessToken(session.accessToken);

    // (2) Already AAL2 → MFA satisfied this session.
    if (aal == 'aal2') return StepUpResult.allowed;

    // (3) A verified factor exists but the session is still aal1 → challenge.
    if (factors.isNotEmpty) return StepUpResult.mfaRequired;

    // (4) Biometric step-up owed (Plan 09 — dormant this phase). The flag is
    // false everywhere in Phase 1, so this never fires until Plan 09 supplies a
    // true biometricAvailable + the biometric requirement is modelled here.
    if (biometricAvailable) return StepUpResult.biometricRequired;

    // (5) Nothing owed → allow.
    return StepUpResult.allowed;
  }

  /// Extracts the `aal` claim from a JWT's payload (middle segment), or null on a
  /// malformed token. We do NOT verify the signature — GoTrue minted it and the
  /// value is used only for cosmetic routing; the server re-checks AAL on every
  /// privileged call. Mirrors the safe-default decoding in [AppClaims.fromJwt].
  static String? _aalFromAccessToken(String accessToken) {
    final parts = accessToken.split('.');
    if (parts.length != 3) return null;
    try {
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final json = jsonDecode(decoded);
      if (json is Map<String, dynamic>) return json['aal'] as String?;
      return null;
    } catch (_) {
      return null;
    }
  }
}
