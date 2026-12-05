// Shared Patrol E2E bootstrap (DF-40 / D2-22/23, Plan 02-08).
//
// Every `integration_test/*.dart` flow file boots the REAL `WumiHealthApp`
// widget (lib/app.dart) against the LOCAL Supabase stack via this helper —
// never a mock client, never a fake widget tree. This is what makes a
// passing E2E an actual proof that RLS/consent/audit are enforced end to end.
//
// Run with (from the repo root, emulator booted, local stack running):
//   patrol test --target integration_test/<file>.dart \
//     --flavor dev --dart-define-from-file=config/dev.json
//
// The Android emulator reaches the host's local Supabase stack via the
// special NAT alias 10.0.2.2 (see config/dev.json's SUPABASE_URL) — the SAME
// alias `mailpit_client.dart` uses for the Mailpit REST API.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:patrol/patrol.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:wumi_health/app.dart';
import 'package:wumi_health/core/auth/secure_local_storage.dart';
import 'package:wumi_health/core/config/app_config.dart';
import 'package:wumi_health/features/auth/presentation/widgets/otp_code_field.dart';

/// Base REST URL for the local Supabase stack, reached from the emulator.
const String kLocalSupabaseUrl = 'http://10.0.2.2:64321';

/// The shared password every pre-seeded dev account uses (ENGINEERING.md §9 —
/// `supabase/seed.sql`). Single source for [signInAsSeedAccount] (UI login)
/// and [rpcAsSeedUser] (password-grant JWT) so they can never drift apart.
const String kSeedAccountPassword = 'Wumi@DevTest2026';

/// The local stack's `service_role` key (from `supabase status` on a fresh
/// `supabase db reset` — this is a well-known, non-secret LOCAL-ONLY demo JWT
/// baked into every Supabase CLI project via `supabase/config.toml`'s
/// `[auth] enable_signup`/JWT secret; it is NEVER the cloud service_role key
/// and must never be used against `wumi-health-dev`/prod). Used ONLY by the
/// fake-provider-create A4a seed helper below to call the GoTrue Admin API
/// directly (create-user-with-password, bypassing the real Phase-4
/// provider-create UI this plan does not build, H4).
const String kLocalServiceRoleKey =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImV4cCI6MTk4MzgxMjk5Nn0.EGIM96RAZx35lJzdJsyH-qQwv8Hdp7fsn3W0YpN81IU';

/// Boots the real [WumiHealthApp] against the local Supabase stack, exactly
/// like `main_dev.dart` (same `SecureLocalStorage`, same init order) but
/// without the CLI --dart-define wiring (Patrol's own `--dart-define-from-file`
/// flag already injects [AppConfig.supabaseUrl]/[AppConfig.supabasePublishableKey]
/// at compile time — this helper only performs the RUNTIME `Supabase.initialize`
/// + `runApp` that `main_dev.dart`'s `main()` does).
///
/// Call this FIRST in every `patrolTest(...)` body, before any `$.pump*`.
Future<void> bootWumiHealthApp(PatrolIntegrationTester $) async {
  final url = AppConfig.supabaseUrl.isNotEmpty
      ? AppConfig.supabaseUrl
      : kLocalSupabaseUrl;
  final target = Uri.tryParse(url);
  const allowedHosts = {'localhost', '127.0.0.1', '::1', '10.0.2.2'};
  if (target == null ||
      !{'http', 'https'}.contains(target.scheme) ||
      target.userInfo.isNotEmpty ||
      !allowedHosts.contains(target.host)) {
    throw StateError('Patrol account fixtures require a local Supabase URL.');
  }
  // Guard against Supabase.initialize being called twice if a future test
  // file imports this helper more than once in the same isolate (Patrol runs
  // each Dart test file in its own instrumentation, so this is normally a
  // no-op, but stay defensive).
  try {
    await Supabase.initialize(
      url: url,
      publishableKey: AppConfig.supabasePublishableKey,
      authOptions: FlutterAuthClientOptions(localStorage: SecureLocalStorage()),
    );
  } on StateError {
    // Already initialized in this isolate — fine, reuse it.
  }

  await $.pumpWidgetAndSettle(
    const ProviderScope(child: WumiHealthApp()),
  );
}

/// Signs out any existing session and clears local secure storage, so each
/// test starts from a clean, signed-out `/login` state regardless of what
/// the PREVIOUS test in the same instrumented run left behind. `clearPackageData`
/// (wired in `android/app/build.gradle.kts`) already resets Android app state
/// BETWEEN separate `patrol test` invocations, but multiple `patrolTest`
/// blocks inside the SAME file share one process — this covers that case.
Future<void> resetToSignedOut(PatrolIntegrationTester $) async {
  final client = Supabase.instance.client;
  if (client.auth.currentSession != null) {
    try {
      await client.auth.signOut();
    } catch (_) {
      // Best-effort — a stale/expired session may already 401 on signOut.
    }
  }
  await $.pumpAndSettle();
}

/// Signs in as one of the 9 pre-seeded dev accounts (ENGINEERING.md §9 / D-18 —
/// the SAME accounts `SeedAccounts`/`supabase/seed.sql` provision). Drives the
/// REAL `/login` screen UI (not a bypass RPC call) so the harness proves the
/// real sign-in path, not just that a session token exists.
Future<void> signInAsSeedAccount(
  PatrolIntegrationTester $, {
  required String email,
  String password = kSeedAccountPassword,
}) async {
  await $(TextFormField).at(0).enterText(email);
  await $(TextFormField).at(1).enterText(password);
  await $.pump();
  // Tap the real "Sign in" ElevatedButton — the same CTA a user taps. An
  // earlier version of this helper drove TextInputAction.done on the
  // password field instead, which does NOT reliably invoke the form's
  // onFieldSubmitted callback chain under Patrol's native-injected text
  // entry (confirmed via a debug widget-tree dump: the login screen was
  // still showing after "signing in"), so submission never fired and every
  // downstream navigateTo() call ran against a still-signed-out router.
  await $(ElevatedButton).tap();
  // A staff-role login (any of the 8 AppUser.mfaRequiredRoles) with no
  // enrolled TOTP factor yet (every fresh `supabase db reset`) routes to
  // /mfa-setup, which renders an INDEFINITELY-spinning CircularProgressIndicator
  // while mfaSetupProvider's async enroll() call is in flight —
  // pumpAndSettle() can never converge against a perpetually-animating
  // widget and throws a timeout, even though the sign-in itself succeeded.
  // A bounded pump sequence + a final settle attempt (allowed to fail) is
  // the correct wait here, not a longer pumpAndSettle timeout.
  for (var i = 0; i < 20; i++) {
    await $.pump(const Duration(milliseconds: 500));
  }
  try {
    await $.pumpAndSettle(timeout: const Duration(seconds: 5));
  } catch (_) {
    // Expected on the MFA-setup landing (see above) — pumpAndSettle's own
    // timeout throws a FlutterError (an Error, not an Exception, so a bare
    // `on Exception` catch clause does NOT catch it), which is exactly what
    // happens here every time; a broad catch is intentional and safe since
    // the only failure mode is "still animating", never a real crash — the
    // caller (or enrollMfaIfNeeded) drives the rest of the flow from here.
  }
}

/// Navigates directly to [routeName] via the app's own [GoRouter] — the SAME
/// mechanism the in-app debug jump-menu uses (`context.go`), but driven
/// straight from the test without depending on localized ListTile text or
/// scroll position. This is deliberately more robust than tapping through
/// `DebugMenuScreen`'s (l10n-label, route) tuples: those labels can change
/// wording without changing behavior, which would silently break a
/// text-based `find.text(...)` a wumi_healths E2E test relies on, whereas
/// [RouteNames] constants are the stable, refactor-safe navigation contract.
///
/// Call after [bootWumiHealthApp] (or after a sign-in that leaves the app on
/// some other screen). `MaterialApp.router`'s OWN element is an ANCESTOR of
/// the `Router`/`InheritedGoRouter` scope it creates — `GoRouter.of()` needs
/// a context INSIDE that scope, not the MaterialApp element itself — so this
/// walks down to any currently-built [Scaffold] (every routed screen in this
/// app renders one) rather than the top-level MaterialApp element.
void navigateTo(PatrolIntegrationTester $, String routeName) {
  final context = $.tester.element(find.byType(Scaffold).first);
  GoRouter.of(context).go(routeName);
}

/// Computes a TOTP code for the given base32 [secret] at the current time —
/// the in-test MFA-challenge leg (RFC 6238, 30s step, 6 digits, SHA1), used by
/// `auth_critical_path_test.dart`'s MFA backfill leg. Mirrors the standard
/// TOTP algorithm any authenticator app implements; GoTrue's `mfa.enroll()`
/// issues a standard RFC-6238 secret.
String computeTotp(String base32Secret, {DateTime? at}) {
  final key = _base32Decode(base32Secret);
  final timeStep = ((at ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000) ~/ 30;
  final msg = ByteData(8)..setUint64(0, timeStep, Endian.big);
  final hmac = crypto.Hmac(crypto.sha1, key);
  final hash = hmac.convert(msg.buffer.asUint8List()).bytes;
  final offset = hash[hash.length - 1] & 0x0f;
  final binary = ((hash[offset] & 0x7f) << 24) |
      ((hash[offset + 1] & 0xff) << 16) |
      ((hash[offset + 2] & 0xff) << 8) |
      (hash[offset + 3] & 0xff);
  final otp = binary % 1000000;
  return otp.toString().padLeft(6, '0');
}

/// Completes the MANDATORY TOTP enrollment flow (`/mfa-setup`, UI-SPEC 3.1
/// Option A stepped) if the app's own router lands the current session
/// there — the 8 staff roles in `AppUser.mfaRequiredRoles` (doctor, nurse,
/// lab_technician, lab_admin, pharmacist, clinic_admin, hospital_admin,
/// super_admin) are routed here on EVERY sign-in until a verified TOTP
/// factor exists, which a fresh `supabase db reset` never seeds (MFA
/// factors are real GoTrue rows, not something `seed.sql` can pre-populate
/// without knowing a real secret in advance). No-ops if the app is already
/// past the MFA gate (a patient login, or a staff account with a factor
/// already enrolled earlier in the SAME test run).
///
/// Reads the real base32 secret from the screen's own `SelectableText` (the
/// SAME value a human would type from an authenticator app) and computes a
/// real RFC-6238 code via [computeTotp] — never a bypass RPC call, so this
/// proves the actual enroll->verify round-trip GoTrue enforces.
Future<void> enrollMfaIfNeeded(PatrolIntegrationTester $) async {
  // Poll for the scan step to actually render (the enroll() network call —
  // triggered by mfaSetupProvider's own build() — needs time to complete;
  // a single pumpAndSettle can both time out on the interim spinner AND
  // return too early relative to the async work finishing).
  var onScanStep = false;
  for (var i = 0; i < 20 && !onScanStep; i++) {
    await $.pump(const Duration(milliseconds: 500));
    onScanStep = find.text('Continue').evaluate().isNotEmpty;
  }
  try {
    await $.pumpAndSettle(timeout: const Duration(seconds: 5));
  } catch (_) {
    // Tolerate a still-settling widget tree, same rationale as
    // signInAsSeedAccount's own perpetual-spinner tolerance.
  }
  if (!onScanStep) {
    return; // Not on the MFA scan step — nothing to do (already enrolled).
  }

  // Step 1 (scan): read the copyable setup key (a SelectableText rendering
  // the raw base32 secret — mfa_setup_screen.dart's _ScanStep).
  final secretFinder = find.byType(SelectableText);
  if (secretFinder.evaluate().isEmpty) {
    return; // Defensive — not actually the scan step.
  }
  final secretWidget = $.tester.widget<SelectableText>(secretFinder);
  final secret = secretWidget.data ?? '';
  if (secret.isEmpty) {
    throw StateError('enrollMfaIfNeeded: MFA setup secret was empty');
  }

  await $.tester.ensureVisible(find.text('Continue'));
  await $.pumpAndSettle();
  await $.tester.tap(find.text('Continue'));
  await $.pumpAndSettle(timeout: const Duration(seconds: 10));

  // Step 2 (verify): enter the real TOTP code computed from the secret just
  // read, via the SAME OtpCodeField driving convention used elsewhere in
  // this harness (find.byType, not a raw TextField lookup). Guard against
  // the step not actually having advanced (defensive — throws a clear error
  // instead of the confusing "No element" StateError a bare enterText would
  // produce deep inside WidgetTester internals).
  if (find.byType(OtpCodeField).evaluate().isEmpty) {
    throw StateError(
      'enrollMfaIfNeeded: OtpCodeField not found after tapping Continue — '
      'did not advance to the verify step',
    );
  }
  // DF-21: OtpCodeField backs its cells with a single hidden 1x1/opacity-0
  // TextField that owns the IME. Immediately after the Continue transition its
  // EditableText can be one frame behind, so enterText's showKeyboard fails to
  // attach with a bare "No element". Focus the hidden field via the field's own
  // tap handler (GestureDetector -> requestFocus) and settle so the EditableText
  // is reliably present/attached before the code is entered below.
  await $.tester.tap(find.byType(OtpCodeField));
  await $.pumpAndSettle();
  // A 30-second RFC-6238 TOTP window can expire between computeTotp() and
  // the server actually verifying it (network latency + widget settle time
  // near a window boundary) — retry with a FRESH code if the first attempt's
  // verify doesn't advance past the OtpCodeField step, rather than assuming a
  // single computeTotp() call is always still valid by the time the server
  // sees it. The extra attempts + the try/catch below also absorb the DF-21
  // "hidden EditableText one frame behind" blip (a bare enterText would throw
  // StateError "No element" from showKeyboard and fail the whole enrollment).
  for (var attempt = 0; attempt < 3; attempt++) {
    // Enrollment already advanced past the verify step (a prior attempt's code
    // was accepted, or the 6th digit auto-submitted straight to "Done") → the
    // OtpCodeField is gone; stop rather than tapping a widget that no longer
    // exists (a bare tap on 0 matches throws and fails the whole enrollment).
    if (find.byType(OtpCodeField).evaluate().isEmpty) break;
    // DF-21: re-focus the hidden 1x1/opacity-0 TextField at the START of every
    // attempt (not just once before the loop) so a transient detach right after
    // the Continue transition is re-attached before enterText runs.
    await $.tester.tap(find.byType(OtpCodeField));
    await $.pumpAndSettle();
    final code = computeTotp(secret);
    try {
      await $.tester.enterText(find.byType(OtpCodeField), code);
    } on StateError {
      // The hidden EditableText was not attached yet (DF-21) — settle a few
      // frames and retry the whole attempt with a fresh code rather than
      // letting "No element" propagate and fail the E2E.
      for (var j = 0; j < 8; j++) {
        await $.pump(const Duration(milliseconds: 250));
      }
      continue;
    }
    await $.pumpAndSettle();

    if (find.text('Turn on 2FA').evaluate().isEmpty) {
      // Off-screen/IME-covered — the same class of hit-test miss found
      // elsewhere in this harness; ensureVisible before tapping.
      continue;
    }
    await $.tester.ensureVisible(find.text('Turn on 2FA'));
    await $.pumpAndSettle();
    await $.tester.tap(find.text('Turn on 2FA'));
    await $.pumpAndSettle(timeout: const Duration(seconds: 10));

    // Success (Step 3, "Done") or already past the verify step -> stop.
    if (find.byType(OtpCodeField).evaluate().isEmpty) break;
    // Still on the verify step (a stale/expired code was rejected) -> the
    // loop's next iteration recomputes a fresh code and retries.
  }

  // Step 3 (success): "Done" routes to the role home.
  if (find.text('Done').evaluate().isNotEmpty) {
    await $.tester.tap(find.text('Done'));
    await $.pumpAndSettle(timeout: const Duration(seconds: 10));
  }
}

List<int> _base32Decode(String input) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  final cleaned = input.toUpperCase().replaceAll('=', '');
  final bits = StringBuffer();
  for (final char in cleaned.split('')) {
    final idx = alphabet.indexOf(char);
    if (idx == -1) continue;
    bits.write(idx.toRadixString(2).padLeft(5, '0'));
  }
  final bytes = <int>[];
  for (var i = 0; i + 8 <= bits.length; i += 8) {
    bytes.add(int.parse(bits.toString().substring(i, i + 8), radix: 2));
  }
  return bytes;
}

/// A minimal, deliberately-narrow REST wrapper over the LOCAL GoTrue Admin API
/// (`/auth/v1/admin/*`) using [kLocalServiceRoleKey]. This is the
/// **fake-provider-create A4a seed helper (H4)** — a local/test-only routine
/// that stands in for the Phase-4 provider-side record-creation flow (ENC-01,
/// not built in this plan) so `claim_flow_test.dart`'s A4a leg has a real
/// "provider created my record with a temp password" account to land on.
///
/// NEVER used against a cloud project — [kLocalServiceRoleKey] is the
/// well-known local-CLI demo secret (not a real credential), and this helper
/// lives only inside `integration_test/`, which is never shipped to a device
/// (it is a `dart test`-only tree, not part of `lib/`, so it is excluded from
/// every release/debug APK build by construction — no kDebugMode guard is
/// even needed here, unlike the in-app debug backdoor).
class FakeProviderCreateSeed {
  FakeProviderCreateSeed({HttpClient? httpClient})
      : _client = httpClient ?? HttpClient();

  final HttpClient _client;

  /// Creates a new GoTrue user with [email] + a random [tempPassword],
  /// pre-confirmed (`email_confirm: true`, mirroring a provider-created
  /// record where the provider already knows/verifies the patient's email),
  /// standing in for the Phase-4 "provider creates a record with an email +
  /// temp password" flow. Returns the generated temp password so the caller
  /// can sign in with it and land on the forced-change-password screen.
  Future<String> createUnclaimedAccountWithTempPassword(String email) async {
    final tempPassword = 'TempPw!${DateTime.now().millisecondsSinceEpoch}';

    final uri = Uri.parse('$kLocalSupabaseUrl/auth/v1/admin/users');
    final req = await _client.postUrl(uri);
    req.headers.set('Content-Type', 'application/json');
    req.headers.set('apikey', kLocalServiceRoleKey);
    req.headers.set('Authorization', 'Bearer $kLocalServiceRoleKey');
    req.write(jsonEncode({
      'email': email,
      'password': tempPassword,
      'email_confirm': true,
    }));
    final res = await req.close();
    await res.transform(utf8.decoder).join();
    if (res.statusCode >= 300) {
      throw StateError(
        'FakeProviderCreateSeed: GoTrue admin createUser failed '
        '(${res.statusCode}) for $email — is the local stack running?',
      );
    }
    return tempPassword;
  }

  /// Creates a fresh, ordinary (non-temp-password) confirmed GoTrue user with
  /// no `patients` row of its own — the "a genuinely NEW person is trying to
  /// reconcile with an existing provider-created record" caller the A4c
  /// masked-probe/claim flow is FOR. Deliberately distinct from
  /// [createUnclaimedAccountWithTempPassword]: that helper creates the
  /// UNCLAIMED RECORD side of a claim (the target being linked); this helper
  /// creates the CLAIMANT side (the authenticated caller attempting the
  /// link). `patients.user_id` is UNIQUE, so `claim_flow_test.dart` cannot
  /// reuse the seeded `patient@wumihealth.dev` account for this (that
  /// account already owns its OWN `patients` row from
  /// `identity_capture_test.dart`, run earlier in the same suite — attempting
  /// to link a SECOND unclaimed row to the same `user_id` would violate the
  /// UNIQUE constraint, not exercise a genuine claim). The signup trigger
  /// (`authz.on_signup()`) never provisions a `patients` row for ANY new
  /// user (Plan 02's signup-deadlock fix), so this account starts with
  /// zero `patients` rows exactly like a real "I have no App yet, but a
  /// provider already has a record for me" claimant. Returns the password
  /// so the caller can sign in with it via the real `/login` UI.
  Future<String> createFreshClaimantAccount(String email) async {
    const password = 'ClaimantPw!2026Test';

    final uri = Uri.parse('$kLocalSupabaseUrl/auth/v1/admin/users');
    final req = await _client.postUrl(uri);
    req.headers.set('Content-Type', 'application/json');
    req.headers.set('apikey', kLocalServiceRoleKey);
    req.headers.set('Authorization', 'Bearer $kLocalServiceRoleKey');
    req.write(jsonEncode({
      'email': email,
      'password': password,
      'email_confirm': true,
    }));
    final res = await req.close();
    await res.transform(utf8.decoder).join();
    if (res.statusCode >= 300) {
      throw StateError(
        'FakeProviderCreateSeed: GoTrue admin createUser (claimant) failed '
        '(${res.statusCode}) for $email — is the local stack running?',
      );
    }
    return password;
  }

  void close() => _client.close(force: true);
}

/// Calls a local-only `dev_inspect_*` RPC (`supabase/seed.sql`) through the
/// LOCAL `service_role` PostgREST channel — the SAME established side channel
/// [FakeProviderCreateSeed]/[ConsentRequestSeed] use — instead of the app's
/// own authenticated client session.
///
/// WR-05 (02-REVIEW.md): the dev inspection RPCs are no longer callable by
/// any merely-authenticated user (a plain patient seed account could probe
/// arbitrary patients' claim status / audit counts) — they now require either
/// the `service_role` channel or a global admin permission
/// (`audit.view`/`users.view`). The test harness is test infrastructure, so
/// it authenticates as itself (service_role) rather than borrowing the
/// app-under-test's session — which also means inspection can never disturb
/// the app's auth state mid-flow.
///
/// Returns the decoded JSON result (a List for table-returning RPCs like
/// `dev_inspect_audit_log`, a scalar/null for `dev_inspect_patient_user_id`).
Future<dynamic> devInspectRpc(
  String functionName,
  Map<String, dynamic> params,
) async {
  final client = HttpClient();
  try {
    final uri = Uri.parse('$kLocalSupabaseUrl/rest/v1/rpc/$functionName');
    final req = await client.postUrl(uri);
    req.headers.set('Content-Type', 'application/json');
    req.headers.set('apikey', kLocalServiceRoleKey);
    req.headers.set('Authorization', 'Bearer $kLocalServiceRoleKey');
    req.write(jsonEncode(params));
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 300) {
      throw StateError(
        'devInspectRpc: $functionName failed (${res.statusCode}): $body — '
        'is the local stack running with a fresh seed.sql applied?',
      );
    }
    if (body.isEmpty) return null;
    return jsonDecode(body);
  } finally {
    client.close(force: true);
  }
}

/// The decoded outcome of an [rpcAsSeedUser] call. Non-2xx responses are
/// RETURNED (never thrown) so an access-DENIED leg is an assertable result:
/// the Plan-11 consent E2E asserts BOTH the 2xx-with-record outcome after a
/// grant AND the `not_authorized` (P0001) failure after the revoke.
class SeedUserRpcResult {
  const SeedUserRpcResult({required this.statusCode, required this.body});

  final int statusCode;

  /// Decoded JSON body (Map/List/scalar/null) — or the raw response string
  /// when the body is not valid JSON.
  final dynamic body;

  bool get isSuccess => statusCode >= 200 && statusCode < 300;

  @override
  String toString() => 'SeedUserRpcResult($statusCode, $body)';
}

/// Calls [functionName] as the REAL, RLS-bound session of the seed account
/// [email]: password-grants against the local GoTrue
/// (`POST /auth/v1/token?grant_type=password`, anon publishable apikey) to
/// obtain that USER's access token, then invokes the PostgREST RPC
/// (`POST /rest/v1/rpc/{functionName}`) with `Authorization: Bearer <user
/// JWT>` + the anon apikey header.
///
/// Rationale (why NOT [devInspectRpc]'s channel): service_role BYPASSES RLS
/// and every authz gate, so it can never prove a grantee actually is — or is
/// no longer — authorized. Cross-actor authorization proofs (grant ->
/// grantee CAN read; revoke -> grantee DENIED, CONSENT-02 immediate) must
/// run as the grantee's own session, which is exactly what this helper
/// provides. It also never touches the app-under-test's own auth state (raw
/// HTTP, separate from the Supabase client the app holds).
Future<SeedUserRpcResult> rpcAsSeedUser(
  String email,
  String functionName, {
  Map<String, dynamic>? params,
  String password = kSeedAccountPassword,
}) async {
  const base = AppConfig.supabaseUrl != '' ? AppConfig.supabaseUrl : kLocalSupabaseUrl;
  const anonKey = AppConfig.supabasePublishableKey;
  final client = HttpClient();
  try {
    // 1. Password grant -> the seed USER's own JWT (aal1 is sufficient for
    // PostgREST RPCs; the app-side MFA gate is a routing concern, not a
    // GoTrue token-issuance one).
    final tokenReq = await client.postUrl(
      Uri.parse('$base/auth/v1/token?grant_type=password'),
    );
    tokenReq.headers.set('Content-Type', 'application/json');
    tokenReq.headers.set('apikey', anonKey);
    tokenReq.write(jsonEncode({'email': email, 'password': password}));
    final tokenRes = await tokenReq.close();
    final tokenBody = await tokenRes.transform(utf8.decoder).join();
    if (tokenRes.statusCode >= 300) {
      // An auth failure is test-INFRASTRUCTURE breakage (wrong seed, stack
      // down), never the outcome under test — throw loudly.
      throw StateError(
        'rpcAsSeedUser: password grant failed for $email '
        '(${tokenRes.statusCode}): $tokenBody — is the local stack running '
        'with a fresh seed.sql applied?',
      );
    }
    final accessToken = (jsonDecode(tokenBody)
        as Map<String, dynamic>)['access_token'] as String?;
    if (accessToken == null || accessToken.isEmpty) {
      throw StateError(
        'rpcAsSeedUser: no access_token in the password-grant response '
        'for $email',
      );
    }

    // 2. The RPC as that user. A 4xx here (e.g. P0001 not_authorized) IS an
    // assertable outcome — return it, never throw.
    final rpcReq = await client.postUrl(
      Uri.parse('$base/rest/v1/rpc/$functionName'),
    );
    rpcReq.headers.set('Content-Type', 'application/json');
    rpcReq.headers.set('apikey', anonKey);
    rpcReq.headers.set('Authorization', 'Bearer $accessToken');
    rpcReq.write(jsonEncode(params ?? <String, dynamic>{}));
    final rpcRes = await rpcReq.close();
    final rpcBody = await rpcRes.transform(utf8.decoder).join();
    dynamic decoded;
    if (rpcBody.isEmpty) {
      decoded = null;
    } else {
      try {
        decoded = jsonDecode(rpcBody);
      } on FormatException {
        decoded = rpcBody;
      }
    }
    return SeedUserRpcResult(statusCode: rpcRes.statusCode, body: decoded);
  } finally {
    client.close(force: true);
  }
}

/// Seeds a pending provider-initiated consent request (`consents.status =
/// 'proposed'`) targeting the seeded `patient@wumihealth.dev` account, so
/// `consent_grant_revoke_test.dart` can exercise Approve/Revoke against a
/// REAL row without depending on a patient-initiated "Grant access" UI flow
/// (CR-02, 02-REVIEW.md — that entry point was removed because it had no
/// real grantee-lookup mechanism and always produced an inert, untargeted
/// grant).
///
/// Uses the LOCAL-ONLY `service_role` key via raw PostgREST calls (same
/// established pattern as [FakeProviderCreateSeed]) — service_role bypasses
/// RLS entirely, so this can resolve both seed accounts' `auth.users.id` +
/// the patient's `public.patients.id` and INSERT the `consents` row directly,
/// without needing to actually sign in as the doctor account first.
class ConsentRequestSeed {
  ConsentRequestSeed({HttpClient? httpClient})
      : _client = httpClient ?? HttpClient();

  final HttpClient _client;

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    final req = await _client.getUrl(uri);
    req.headers.set('apikey', kLocalServiceRoleKey);
    req.headers.set('Authorization', 'Bearer $kLocalServiceRoleKey');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 300) {
      throw StateError(
        'ConsentRequestSeed: GET $uri failed (${res.statusCode}): $body',
      );
    }
    return jsonDecode(body) as Map<String, dynamic>;
  }

  Future<List<dynamic>> _getList(Uri uri) async {
    final req = await _client.getUrl(uri);
    req.headers.set('apikey', kLocalServiceRoleKey);
    req.headers.set('Authorization', 'Bearer $kLocalServiceRoleKey');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 300) {
      throw StateError(
        'ConsentRequestSeed: GET $uri failed (${res.statusCode}): $body',
      );
    }
    return jsonDecode(body) as List<dynamic>;
  }

  /// Resolves the `auth.users.id` for a seed account by email via the GoTrue
  /// Admin API's user-list endpoint (filtered by email).
  Future<String> _resolveUserId(String email) async {
    final uri = Uri.parse(
      '$kLocalSupabaseUrl/auth/v1/admin/users?email=${Uri.encodeQueryComponent(email)}',
    );
    final result = await _getJson(uri);
    final users = result['users'] as List<dynamic>?;
    if (users == null || users.isEmpty) {
      throw StateError(
        'ConsentRequestSeed: no auth.users row found for $email — has '
        '`supabase db reset` seeded the accounts?',
      );
    }
    return (users.first as Map<String, dynamic>)['id'] as String;
  }

  /// Resolves the caller's own `public.patients.id`, creating the row via the
  /// REAL `api_save_patient_identity` RPC — called AS the patient (password
  /// grant, via [rpcAsSeedUser]) — if the patient hasn't saved an identity yet
  /// in this test run (a fresh `db reset` has none).
  ///
  /// A direct service_role INSERT was tried first and rejected: `app_id` is
  /// `NOT NULL` with no default — it is generated by `authz.issue_app_id()`,
  /// which only runs inside `api_save_patient_identity` (and is neither
  /// PostgREST-exposed on its own — `authz` is excluded from
  /// `config.toml`'s `[api].schemas` — nor callable meaningfully as
  /// service_role, since the function reads `auth.uid()` from the caller's
  /// own JWT). Going through the real RPC as the patient is also the more
  /// correct fix on its own terms: it exercises the SAME sanctioned
  /// write path production code uses, rather than hand-rolling a raw insert
  /// that skips app_id generation and any other invariants the RPC enforces.
  Future<String> _resolveOrCreatePatientId(String patientUserId) async {
    final existing = await _getList(Uri.parse(
      '$kLocalSupabaseUrl/rest/v1/patients?user_id=eq.$patientUserId&select=id',
    ));
    if (existing.isNotEmpty) {
      return (existing.first as Map<String, dynamic>)['id'] as String;
    }

    final result = await rpcAsSeedUser(
      'patient@wumihealth.dev',
      'api_save_patient_identity',
      params: {'p_given_name': 'Seeded', 'p_family_name': 'Patient'},
    );
    if (result.statusCode >= 300) {
      throw StateError(
        'ConsentRequestSeed: api_save_patient_identity failed '
        '(${result.statusCode}): ${result.body}',
      );
    }
    return result.body as String;
  }

  /// Ensures the seeded `patient@wumihealth.dev` account has a
  /// `public.patients` row and returns its id — the extracted patient-row
  /// resolution [seedPendingProviderRequest] uses, made public so the
  /// Plan-11 grant->access->revoke->denied E2E can target the SAME record
  /// via `api_get_patient_record(p_patient_id)` as the doctor session.
  Future<String> ensureSeedPatientRow() async {
    final patientUserId = await _resolveUserId('patient@wumihealth.dev');
    return _resolveOrCreatePatientId(patientUserId);
  }

  /// Seeds a `'proposed'` consent row from `doctor@wumihealth.dev` targeting
  /// `patient@wumihealth.dev`'s record — the SAME shape `api_request_consent`
  /// would produce, but written directly (service_role) so the test doesn't
  /// need to drive a separate provider-side sign-in/request UI (not built
  /// this phase). The `api_list_my_consents` join resolves the grantee label
  /// from `public.profiles.display_name` ("Dev Doctor" for the seed doctor).
  Future<void> seedPendingProviderRequest() async {
    final doctorUserId = await _resolveUserId('doctor@wumihealth.dev');
    final patientId = await ensureSeedPatientRow();

    final req = await _client.postUrl(
      Uri.parse('$kLocalSupabaseUrl/rest/v1/consents'),
    );
    req.headers.set('Content-Type', 'application/json');
    req.headers.set('apikey', kLocalServiceRoleKey);
    req.headers.set('Authorization', 'Bearer $kLocalServiceRoleKey');
    req.headers.set('Prefer', 'return=representation');
    req.write(jsonEncode({
      'patient_id': patientId,
      'grantee_type': 'provider',
      'grantee_user_id': doctorUserId,
      'scope': 'whole',
      'status': 'proposed',
      'granted_by': doctorUserId,
    }));
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 300) {
      throw StateError(
        'ConsentRequestSeed: consents insert failed (${res.statusCode}): $body',
      );
    }
  }

  void close() => _client.close(force: true);
}
