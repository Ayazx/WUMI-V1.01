import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/local_purge_service.dart';
import '../../../core/auth/supabase_provider.dart';
import '../../../core/outbox/outbox_provider.dart';
import '../../../core/notifications/notification_service.dart';

part 'auth_repository.g.dart';

/// The current PDPB-2023 privacy-notice version captured at signup (D-35).
///
/// Bump this whenever the privacy notice text materially changes — the value is
/// stored per-consent in `pdpb_consents.privacy_notice_version` so we always
/// know which notice a user agreed to.
const String kPrivacyNoticeVersion = '2026-06-01';

/// Outcome of [AuthRepository.signUp].
///
/// Distinguishes the two PDPB-consent timing cases (T-01-27): when a session
/// exists immediately the consent is recorded now; when email verification is
/// pending there is no session yet, so the consent must be captured on first
/// login instead. Both cases show the user the SAME message (enumeration-safe).
enum SignUpOutcome {
  /// Signup succeeded and PDPB consent was recorded (a session existed).
  consentRecorded,

  /// Signup succeeded but no session yet (email-verify pending). PDPB consent
  /// is deferred to first login. The UI shows "check your email" all the same.
  consentPending,
}

/// Thrown by [AuthRepository.signUp] when the email is already registered.
///
/// DF-29 (founder decision, 2026-06-23): on the SIGN-UP path we deliberately
/// REVEAL an already-registered email so the UI can show "This email is already
/// registered. Log in instead." This is an intentional departure from the M-4 /
/// D-45 enumeration-safe default — which still holds for forgot-password (that
/// flow stays generic).
class EmailAlreadyRegisteredException implements Exception {
  const EmailAlreadyRegisteredException();
}

/// Thrown by [AuthRepository.signUp] when a code-bearing signup reached the
/// server and the signup itself failed — i.e. the registration code was
/// rejected (bad / expired / already-used, or the wrong email/role).
///
/// DF-29 fix (2026-06-24, evidence-based on the wire): `consume_registration_code`
/// (migration 006) raises a specific `registration_code_*` reason, BUT under the
/// `2024-01-01` GoTrue API the app speaks, GoTrue MASKS every signup DB/trigger
/// error as one opaque HTTP 500 — `{"code":"unexpected_failure","message":
/// "Database error saving new user"}` — so the client can NEVER read the raw
/// reason. We therefore discriminate by REACHABILITY (see [AuthRepository.signUp]):
/// a clean 500 = server reached + signup failed (⇒ the code, for a code-bearing
/// signup); no status / gateway 5xx = unreachable ⇒ transient (generic "try
/// again"). The register screen maps this typed exception to the "code rejected"
/// copy, so a transient blip no longer masquerades as "expired/already used"
/// (the founder's UAT symptom).
class RegistrationCodeRejectedException implements Exception {
  const RegistrationCodeRejectedException();
}

/// Wraps `supabase.auth.*` with the project's auth rules: D-40 logout ordering,
/// enumeration-safe signup/reset (M-4 / D-45), and PDPB consent capture (D-35).
///
/// This is a thin data-layer wrapper — no UI, no Riverpod state. The actions
/// provider ([authActionsProvider]) and the auth-state provider build on it.
class AuthRepository {
  AuthRepository({
    required SupabaseClient supabase,
    required LocalPurgeService purgeService,
  })  : _supabase = supabase,
        _purgeService = purgeService;

  final SupabaseClient _supabase;
  final LocalPurgeService _purgeService;

  GoTrueClient get _auth => _supabase.auth;

  /// Current session (null when signed out).
  Session? get currentSession => _auth.currentSession;

  /// Stream of auth state changes (drives [authStateProvider]).
  Stream<AuthState> get onAuthStateChange => _auth.onAuthStateChange;

  // ── Sign in ────────────────────────────────────────────────────────────

  /// Email/password sign-in. On any failure GoTrue throws an [AuthException];
  /// the caller maps it to the generic enumeration-safe message (D-45).
  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) {
    return _auth.signInWithPassword(email: email, password: password);
  }


  // ── Sign up (role-first + PDPB consent) ──────────────────────────────────

  /// Registers a new account (D-25 refinement, founder 2026-06-23).
  ///
  /// The user SELECTS a role at signup ([requestedRole]) — a request/claim only;
  /// the authority stays server-side. The trigger (migration 012) decides the
  /// outcome from `raw_user_meta_data`:
  ///   • [registrationCode] present → the trigger consumes it and verifies the
  ///     code's email-binding (Kind 1) + that the code's role matches
  ///     [requestedRole]; on success the account is active with the bound role.
  ///   • no code + a staff/"other" role → status `pending` (admin approves and
  ///     assigns the role); for "other", [roleRequestReason] is the (required)
  ///     explanation the admin reads.
  ///   • no code + patient → active patient.
  /// The client NEVER consumes the code itself (server-side, D-26).
  ///
  /// DF-29 (founder, 2026-06-23): if the email is ALREADY registered this throws
  /// [EmailAlreadyRegisteredException] — both the 422 `user_already_exists` path
  /// (confirmed email) AND the enumeration-obfuscated 200 + empty-`identities`
  /// path — so the UI can show "This email is already registered. Log in
  /// instead." (a deliberate departure from D-45 for sign-up only).
  ///
  /// PDPB CONSENT (D-35 / T-01-27): with email confirmation ON there is no
  /// session yet, so this returns [SignUpOutcome.consentPending]; the consent is
  /// recorded once a session first exists (post-verify). Consent capture
  /// failures never block signup.
  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
    required String requestedRole,
    String? registrationCode,
    String? roleRequestReason,
    List<String>? requestedSpecialties,
  }) async {
    final AuthResponse res;
    try {
      res = await _auth.signUp(
        email: email,
        password: password,
        data: _signUpMetadata(
          requestedRole: requestedRole,
          registrationCode: registrationCode,
          roleRequestReason: roleRequestReason,
          requestedSpecialties: requestedSpecialties,
        ),
      );
    } on AuthApiException catch (e) {
      // Confirmed existing email → GoTrue returns 422 user_already_exists.
      if (e.code == 'user_already_exists') {
        throw const EmailAlreadyRegisteredException();
      }
      // Any OTHER 4xx (e.g. 429 over_email_send_rate_limit) is NOT a code verdict
      // — let it propagate so the caller shows the generic "try again later".
      rethrow;
    } on AuthRetryableFetchException catch (e) {
      // DF-29 fix (2026-06-24, verified on the wire). Under the 2024-01-01 API the
      // app speaks, GoTrue MASKS a signup trigger RAISE (migration 006) as an
      // opaque HTTP 500 {"code":"unexpected_failure","message":"Database error
      // saving new user"} — the raw registration_code_* reason is NOT visible to
      // the client. gotrue-dart maps any status ≥ 500 to this exception and stores
      // the numeric status in `statusCode`. So we discriminate by REACHABILITY,
      // not by the (hidden) message:
      //   • statusCode '500'  → GoTrue was REACHED and the signup itself failed;
      //     for a code-bearing signup that is the code → typed rejection.
      //   • null statusCode (socket/timeout) or a gateway 5xx (502/503/504) → the
      //     stack is unreachable/restarting → genuinely TRANSIENT → propagate so
      //     the caller shows "try again later". THIS is the case that used to be
      //     mislabelled "code expired/already used" during the founder's UAT.
      final reached500 = e.statusCode == '500';
      final hasCode = registrationCode != null && registrationCode.isNotEmpty;
      if (reached500 && hasCode) {
        throw const RegistrationCodeRejectedException();
      }
      rethrow;
    }

    // Enumeration-obfuscated path: some GoTrue versions return 200 with an EMPTY
    // `identities` list for an already-registered email. Surface it too (DF-29).
    final identities = res.user?.identities;
    if (res.user != null && (identities == null || identities.isEmpty)) {
      throw const EmailAlreadyRegisteredException();
    }

    if (_auth.currentSession != null) {
      await _recordPdpbConsent(_auth.currentSession!.user.id);
      return SignUpOutcome.consentRecorded;
    }
    return SignUpOutcome.consentPending;
  }

  /// Builds the `raw_user_meta_data` the signup trigger reads. Always carries the
  /// selected [requestedRole]; adds the code / "Other" reason when present.
  Map<String, dynamic> _signUpMetadata({
    required String requestedRole,
    String? registrationCode,
    String? roleRequestReason,
    List<String>? requestedSpecialties,
  }) {
    final data = <String, dynamic>{'requested_role': requestedRole};
    if (registrationCode != null && registrationCode.isNotEmpty) {
      data['registration_code'] = registrationCode;
    }
    if (roleRequestReason != null && roleRequestReason.trim().isNotEmpty) {
      data['role_request_reason'] = roleRequestReason.trim();
    }
    // D7-10: the specialties a DOCTOR declares at sign-up. This rides the same
    // raw_user_meta_data envelope as `requested_role`, and carries exactly the
    // same weight: it is a CLAIM, never authority. At sign-up there is no
    // session and no practitioners row, so it cannot be written to
    // public.practitioner_specialties yet; the approving admin sees it on the
    // approval card (api_list_admin_users surfaces it) and commits it through
    // api_set_practitioner_specialties, which re-derives every rule server-side.
    if (requestedSpecialties != null && requestedSpecialties.isNotEmpty) {
      data['requested_specialties'] = requestedSpecialties;
    }
    return data;
  }

  /// Inserts the PDPB consent row for [userId] (best-effort).
  ///
  /// Called after a signup/login where a session exists. RLS (`pdpb_consents_insert`,
  /// granted to `authenticated`) restricts the insert to the caller's own row.
  Future<void> recordPdpbConsentForCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _recordPdpbConsent(user.id);
  }

  Future<void> _recordPdpbConsent(String userId) async {
    try {
      await _supabase.from('pdpb_consents').insert({
        'user_id': userId,
        'privacy_notice_version': kPrivacyNoticeVersion,
      });
    } catch (_) {
      // Never block auth on a consent-write hiccup; it can be retried on login.
      if (kDebugMode) debugPrint('[auth] PDPB consent insert deferred');
    }
  }

  // ── Password reset (enumeration-safe) ────────────────────────────────────

  /// Sends a password-reset email. ALWAYS returns normally regardless of
  /// whether the email exists — the caller shows one generic message (D-45).
  Future<void> resetPasswordForEmail(String email) async {
    try {
      await _auth.resetPasswordForEmail(email);
    } catch (_) {
      // Swallow so the response is indistinguishable for existent vs
      // non-existent emails (enumeration-safe). GoTrue's own per-IP throttle
      // is the hard limiter.
      if (kDebugMode) debugPrint('[auth] Reset request returned a generic response');
    }
  }

  /// Verifies a 6-digit email OTP (D-49).
  Future<AuthResponse> verifyEmailOtp({
    required String email,
    required String token,
  }) {
    return _auth.verifyOTP(
      email: email,
      token: token,
      type: OtpType.email,
    );
  }

  /// Verifies a 6-digit password-recovery OTP (DF-35 / D-49). Mints the recovery
  /// session the reset screen needs before it calls updateUser(password). The
  /// recovery email carries the 6-digit {{ .Token }} (templates/recovery.html), so
  /// no email LINK is followed on mobile — same link-independent pattern as
  /// verifyEmailOtp.
  Future<AuthResponse> verifyRecoveryOtp({
    required String email,
    required String token,
  }) {
    return _auth.verifyOTP(
      email: email,
      token: token,
      type: OtpType.recovery,
    );
  }

  /// Refreshes the session (re-runs the custom hook → fresh claims).
  Future<AuthResponse> refreshSession() => _auth.refreshSession();

  // ── Sign out (D-40 ordering) ─────────────────────────────────────────────

  /// Logs out in the mandated D-40 order:
  ///   1. [LocalPurgeService.purge] — AES key → Drift outbox → secure deleteAll
  ///   2. `supabase.auth.signOut()` LAST, guarded — an offline failure still
  ///      leaves the device fully scrubbed (no half-logged-out state).
  ///
  /// WumiPrefs (theme/session mode, SharedPreferences) are intentionally NOT
  /// cleared (DF-01) — they are not in secure storage.
  Future<void> signOut() async {
    try {
      await _purgeService.purge();
    } finally {
      try {
        await _auth.signOut();
      } catch (_) {
        // GoTrue drops the local session before attempting network revocation.
      }
    }
  }
}

/// Provides the [AuthRepository], wiring the Supabase client and a
/// [LocalPurgeService] backed by the app's outbox database.
@Riverpod(keepAlive: true)
AuthRepository authRepository(Ref ref) {
  final supabase = ref.watch(supabaseClientProvider);
  final outbox = ref.watch(outboxDatabaseProvider);
  return AuthRepository(
    supabase: supabase,
    purgeService: LocalPurgeService(
      outbox: outbox,
      closeForLogout: outbox.closeForLogout,
      clearNotifications: ref.read(notificationServiceProvider).clearForSignOut,
    ),
  );
}
