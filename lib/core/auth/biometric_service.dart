import 'package:flutter/services.dart' show PlatformException;
import 'package:local_auth/local_auth.dart';

/// The outcome of a biometric `authenticate()` call (AUTH-11 / D-52).
///
/// Three outcomes, no others — the distinction drives the lockout protocol in
/// [BiometricNotifier] (T-01-42 / T-01-46):
///   * [success]   — the user authenticated; clear the lock.
///   * [cancelled] — the user dismissed the OS dialog (local_auth returns
///                   `false` with NO exception). This is NOT a failure — it must
///                   NOT increment the failure count and must NOT sign the user
///                   out. The lock screen simply stays visible.
///   * [failed]    — a `PlatformException` (hardware error, not enrolled,
///                   lockout, timeout). Only this increments the failure count;
///                   3 cumulative failures trigger a full sign-out.
enum BiometricResult {
  /// Authenticated successfully.
  success,

  /// User dismissed the prompt (no penalty — do not increment failCount).
  cancelled,

  /// Hardware/platform failure (PlatformException) — increments failCount.
  failed,
}

/// Wraps `local_auth` for biometric unlock + step-up re-auth (AUTH-11 / D-52).
///
/// HARD CONTRACT: every method is total — it **never throws**. `local_auth`
/// surfaces problems as `PlatformException`; this service maps those to a
/// [BiometricResult] (or a safe default for the capability checks) so callers
/// never have to wrap calls in try/catch and an unexpected platform error can
/// never crash the unlock flow.
///
/// The biometric prompt itself is OS-enforced; this app only ever sees the
/// boolean/enum result — it never handles the actual fingerprint/face data
/// (threat-model trust boundary).
class BiometricService {
  BiometricService([LocalAuthentication? auth])
      : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  /// Whether the device can perform biometric (or device-credential) auth.
  ///
  /// True only when the device both *supports* auth and *can* currently check
  /// biometrics. Returns `false` on any [PlatformException] (fail-safe: when in
  /// doubt, treat biometrics as unavailable and let the password fallback run).
  Future<bool> isAvailable() async {
    try {
      final canCheck = await _auth.canCheckBiometrics;
      final isSupported = await _auth.isDeviceSupported();
      return canCheck && isSupported;
    } on PlatformException {
      return false;
    }
  }

  /// Prompts for biometric authentication.
  ///
  /// [reason] is the localized string the OS shows in its prompt. When
  /// [biometricOnly] is false (the default for the main app unlock) the OS may
  /// offer its device PIN/passcode as a fallback; the Vault step-up passes
  /// `true` to force a true biometric (no PIN escape — D-53).
  ///
  /// Returns:
  ///   * [BiometricResult.success]   when `authenticate()` returns `true`;
  ///   * [BiometricResult.cancelled] when it returns `false` (user dismissal —
  ///     local_auth does NOT throw on cancel);
  ///   * [BiometricResult.failed]    on any [PlatformException] (hardware error,
  ///     not enrolled, lockout, timeout).
  Future<BiometricResult> authenticate(
    String reason, {
    bool biometricOnly = false,
  }) async {
    try {
      final didAuthenticate = await _auth.authenticate(
        localizedReason: reason,
        options: AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: biometricOnly,
        ),
      );
      // local_auth returns false when the user cancels (no exception thrown); a
      // PlatformException below is a genuine hardware/availability failure.
      return didAuthenticate
          ? BiometricResult.success
          : BiometricResult.cancelled;
    } on PlatformException {
      return BiometricResult.failed;
    }
  }

  /// The biometric modalities the device currently offers (face / fingerprint /
  /// iris / strong / weak). Used by the lock screen to pick the adaptive icon
  /// (face vs fingerprint). Returns `[]` on any [PlatformException].
  Future<List<BiometricType>> supportedTypes() async {
    try {
      return await _auth.getAvailableBiometrics();
    } on PlatformException {
      return const <BiometricType>[];
    }
  }
}
