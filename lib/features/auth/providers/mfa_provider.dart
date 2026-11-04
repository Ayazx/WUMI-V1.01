import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';
import '../data/mfa_repository.dart';
import 'auth_state_provider.dart';

part 'mfa_provider.g.dart';

/// The injectable [MfaRepository] (AUTH-10). keepAlive — MFA is account-global.
@Riverpod(keepAlive: true)
MfaRepository mfaRepository(Ref ref) =>
    MfaRepository(ref.watch(supabaseClientProvider));

/// The user's VERIFIED TOTP factors. Read by the GoRouter redirect to decide the
/// D-50 gate: a staff role with NO factor → /mfa-setup; a factor present while
/// the session is still aal1 → /mfa-challenge (app_router `_redirect`).
///
/// keepAlive so the redirect can read a cached value synchronously
/// (`.valueOrNull`) across navigations; [MfaSetup.verify] / [MfaChallenge]
/// invalidate it after a successful enrollment / challenge so the redirect
/// re-evaluates with fresh factor state.
@Riverpod(keepAlive: true)
Future<List<Factor>> mfaFactors(Ref ref) {
  // Re-fetch whenever auth state changes (sign-in / sign-out / token refresh) so
  // a new user never sees the previous user's factor list.
  ref.watch(authStateProvider);
  return ref.watch(mfaRepositoryProvider).listTotpFactors();
}

/// The immutable state of the stepped TOTP-enrollment flow (UI-SPEC 3.1).
///
/// [step] drives the 3-step UI; [factorId] / [secret] / [otpUri] are populated
/// once `enroll` returns and feed the QR + copyable key + verify call. A wrong
/// verification code does NOT collapse to an [AsyncError] (which would replace
/// the whole screen with the enroll-failure UI) — instead [verifying] +
/// [verifyError] are carried IN the data so the verify step shows an inline
/// error and the QR/secret survive (the enroll() failure is the only AsyncError).
class MfaSetupState {
  const MfaSetupState({
    this.step = MfaSetupStep.intro,
    this.factorId,
    this.secret,
    this.otpUri,
    this.verifying = false,
    this.verifyError,
  });

  /// Which step the enrollment UI is on.
  final MfaSetupStep step;

  /// The unverified factor id (set after `enroll`). Null before enrollment.
  final String? factorId;

  /// The base32 TOTP secret for the copyable "setup key" row. Null pre-enroll.
  final String? secret;

  /// The otpauth:// provisioning URI fed to `QrImageView`. Null pre-enroll.
  final String? otpUri;

  /// True while a verify call is in flight (disables the verify button/field).
  final bool verifying;

  /// The inline error for a wrong verification code (null when none).
  final String? verifyError;

  MfaSetupState copyWith({
    MfaSetupStep? step,
    String? factorId,
    String? secret,
    String? otpUri,
    bool? verifying,
    String? verifyError,
    bool clearError = false,
  }) {
    return MfaSetupState(
      step: step ?? this.step,
      factorId: factorId ?? this.factorId,
      secret: secret ?? this.secret,
      otpUri: otpUri ?? this.otpUri,
      verifying: verifying ?? this.verifying,
      verifyError: clearError ? null : (verifyError ?? this.verifyError),
    );
  }
}

/// The three steps of TOTP enrollment (Option A · stepped — founder-approved).
enum MfaSetupStep {
  /// Before `enroll` has returned (loading the QR/secret).
  intro,

  /// QR + "Open in authenticator app" + copyable setup key + Continue.
  scan,

  /// 6-digit code entry → verify enrollment.
  verify,

  /// "You're protected" success state.
  done,
}

/// Drives TOTP enrollment (UI-SPEC 3.1). [build] kicks off `enrollTotp` so the
/// QR is ready on step 1; [advanceToVerify] moves to the code step; [verify]
/// confirms the code (challenge→verify) and, on success, invalidates
/// [mfaFactorsProvider] + [authStateProvider] so the session's new aal2 state
/// flows into the router.
@riverpod
class MfaSetup extends _$MfaSetup {
  @override
  Future<MfaSetupState> build({
    required String email,
    required String enrollError,
  }) async {
    final repo = ref.watch(mfaRepositoryProvider);
    final res = await repo.enrollTotp(errorMessage: enrollError);
    return MfaSetupState(
      step: MfaSetupStep.scan,
      factorId: res.factorId,
      secret: res.secret,
      otpUri: repo.buildOtpAuthUri(email, res.secret),
    );
  }

  /// Step 1 → Step 2: reveal the 6-digit code field.
  void advanceToVerify() {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(step: MfaSetupStep.verify, clearError: true),
    );
  }

  /// Step 2 → Step 1: let the user go back to the QR / key.
  void backToScan() {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(step: MfaSetupStep.scan, clearError: true),
    );
  }

  /// Verify the entered [code] against the unverified factor. On success advance
  /// to the success step and refresh factor + auth state (the session is now
  /// aal2). On a wrong code, set an INLINE [MfaSetupState.verifyError] and keep
  /// the verify step (the QR/secret survive — no AsyncError, which would replace
  /// the whole screen).
  Future<void> verify(String code, {required String verifyError}) async {
    final current = state.value;
    final factorId = current?.factorId;
    if (current == null || factorId == null) return;

    state = AsyncData(current.copyWith(verifying: true, clearError: true));
    try {
      await ref
          .read(mfaRepositoryProvider)
          .verifyEnrollment(factorId, code, errorMessage: verifyError);
      // Refresh the gate inputs: the factor is now verified and the session aal2.
      ref.invalidate(mfaFactorsProvider);
      ref.invalidate(authStateProvider);
      state = AsyncData(
        current.copyWith(step: MfaSetupStep.done, verifying: false),
      );
    } on MfaException catch (e) {
      state = AsyncData(
        current.copyWith(verifying: false, verifyError: e.message),
      );
    }
  }
}

/// The state of the AAL2 login challenge (UI-SPEC 3.2).
class MfaChallengeState {
  const MfaChallengeState({
    this.factorId,
    this.verifying = false,
    this.error,
  });

  /// The verified factor id to challenge (null = none enrolled).
  final String? factorId;

  /// True while a verify call is in flight.
  final bool verifying;

  /// Inline error for a wrong code (null when none).
  final String? error;

  MfaChallengeState copyWith({
    String? factorId,
    bool? verifying,
    String? error,
    bool clearError = false,
  }) {
    return MfaChallengeState(
      factorId: factorId ?? this.factorId,
      verifying: verifying ?? this.verifying,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Drives the AAL2 login challenge (UI-SPEC 3.2). [build] loads the verified
/// factor id; [challenge] verifies the 6-digit code and, on success, invalidates
/// [authStateProvider] so the now-aal2 session drives the router to the role
/// shell. A wrong code is an INLINE error (the factor id survives for retry).
@riverpod
class MfaChallenge extends _$MfaChallenge {
  @override
  Future<MfaChallengeState> build() async {
    final repo = ref.watch(mfaRepositoryProvider);
    final factors = await repo.listTotpFactors();
    return MfaChallengeState(factorId: repo.firstFactorId(factors));
  }

  /// Verify [code] against the loaded factor. Returns true on success (session
  /// upgraded to aal2). On a wrong code sets an inline [MfaChallengeState.error]
  /// and returns false; the factor id is preserved for retry.
  Future<bool> challenge(String code, {required String challengeError}) async {
    final current = state.value;
    final factorId = current?.factorId;
    if (current == null || factorId == null) return false;

    state = AsyncData(current.copyWith(verifying: true, clearError: true));
    try {
      await ref
          .read(mfaRepositoryProvider)
          .challengeAndVerify(factorId, code, errorMessage: challengeError);
      // The session is now aal2 — let the router move the user to their shell.
      ref.invalidate(mfaFactorsProvider);
      ref.invalidate(authStateProvider);
      state = AsyncData(current.copyWith(verifying: false));
      return true;
    } on MfaException catch (e) {
      state = AsyncData(current.copyWith(verifying: false, error: e.message));
      return false;
    }
  }
}
