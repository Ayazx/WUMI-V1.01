// E2E: claim / reconciliation flow (Plan 02-09 §A4, DF-40 Task 2, AUTH-05/06).
//
// Drives the REAL Plan-09 A4 surface — never a fake pass:
//   1. A4c masked probe against a FRESH claimant account with no patients
//      row of its own (patients.user_id is UNIQUE, so the already-identity-
//      captured patient@wumihealth.dev account cannot be reused here — it
//      already owns its own row from identity_capture_test.dart).
//   2. Asserts the probe NEVER shows the full CNIC (only the masked
//      XXXXX-•••••••-• form) — T-02-38.
//   3. Enters a WRONG code twice against the DEDICATED admin-review-target
//      seed row (c9…02 — a code's status is PERMANENTLY consumed once it
//      flips to admin_review, so this leg needs its own row, separate from
//      the happy-path c9…01 row the debug menu also depends on) and asserts
//      the SECOND wrong attempt routes to the audited ADMIN-REVIEW terminal,
//      with patients.user_id STILL NULL afterward (verified directly against
//      the local Postgres instance) — never a silent merge (T-02-40/41).
//   4. A separate fresh claimant + the CORRECT code against the c9…01 row
//      succeeds (advances past the probe/code screens).
//   5. A4a via the fake-provider-create seed (H4): creates a brand-new
//      unclaimed record with a temp password via the GoTrue Admin API
//      (standing in for the Phase-4 provider-create flow), signs in with the
//      temp password, lands on the forced-change-password screen, asserts
//      there is no back-escape (system back does not leave the screen), and
//      changes the password.
//
// Run:
//   patrol test --target integration_test/claim_flow_test.dart \
//     --flavor dev --dart-define-from-file=config/dev.json
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/features/auth/presentation/widgets/otp_code_field.dart';

import 'support/patrol_harness.dart';

/// Types [code] into the claim-probe's [OtpCodeField] (per the widget's own
/// documented driving convention — `tester.enterText(find.byType(
/// OtpCodeField), code)` targets its single hidden backing [TextField]
/// deterministically) and taps Submit, POLLING for the button to actually
/// report `onPressed != null` before tapping: the CTA is disabled until
/// `_code.length == 6`, and the PREVIOUS attempt's `_codeCtrl.clear()`
/// (fired after every submit — `claim_probe_screen.dart`'s `_submitCode`)
/// resets that length to 0 for a moment, so entering the NEXT code and
/// tapping Submit on a single `pumpAndSettle()` observed to be flaky in
/// practice (an early run measurably left the RPC's own attempt_count
/// un-incremented on a "submitted" wrong code — proof the tap silently
/// no-op'd on a still-disabled button, not a caught error, since Flutter
/// never throws on tapping a `null`-onPressed button). Polling the actual
/// widget's `onPressed` state directly is the only fully deterministic wait.
Future<void> _enterCodeAndSubmit(PatrolIntegrationTester $, String code) async {
  var enabled = false;
  String? lastFieldText;
  for (var attempt = 0; attempt < 5 && !enabled; attempt++) {
    // Re-enter on each attempt (defensive against the hidden TextField not
    // having fully settled from the PREVIOUS submit's `_codeCtrl.clear()` —
    // observed intermittently on this machine's emulator under back-to-back
    // sign-in/sign-out cycles later in this same test). ensureVisible FIRST
    // so the hidden TextField (and the visible cells reflecting it) are
    // actually in the viewport before the platform text-input channel is
    // asked to update it.
    await $.tester.ensureVisible(find.byType(OtpCodeField));
    await $.pumpAndSettle();
    await $.tester.enterText(find.byType(OtpCodeField), code);
    await $.pumpAndSettle();

    for (var i = 0; i < 30 && !enabled; i++) {
      final btn = $.tester.widget<ElevatedButton>(
          find.byKey(const Key('claimProbe_claimSubmit')));
      enabled = btn.onPressed != null;
      if (!enabled) await $.pump(const Duration(milliseconds: 200));
    }

    if (!enabled) {
      // Diagnostic: read the hidden TextField's actual current text so a
      // failure (if it still happens) reports WHAT the field held, not just
      // that the button never enabled.
      final hiddenField = $.tester.widget<TextField>(find.descendant(
        of: find.byType(OtpCodeField),
        matching: find.byType(TextField),
      ));
      lastFieldText = hiddenField.controller?.text;
    }
  }
  if (!enabled) {
    throw StateError(
      'claimProbe_claimSubmit never became enabled after entering "$code" '
      '(5 attempts) — hidden field last held "$lastFieldText"',
    );
  }

  // The on-screen keyboard (still showing from the OtpCodeField's hidden
  // TextField) covers this CTA — a bare tap() derives an offset that fails
  // to hit-test (root-caused via logcat for forcedChangePassword_submit;
  // see that call site's comment for the full story). Unfocus to collapse
  // the IME first, THEN ensureVisible + tap.
  FocusManager.instance.primaryFocus?.unfocus();
  await $.pumpAndSettle();
  await $.tester.ensureVisible(find.byKey(const Key('claimProbe_claimSubmit')));
  await $.pumpAndSettle();
  await $.tester.tap(find.byKey(const Key('claimProbe_claimSubmit')));
  await $.pumpAndSettle(timeout: const Duration(seconds: 10));
}

/// Probes [cnic] via the real A4c UI and taps "Yes, this is me" to reveal the
/// code-entry field. Call after landing on [RouteNames.claimProbe].
Future<void> _probeAndConfirmMatch(PatrolIntegrationTester $, String cnic) async {
  await $.tester.enterText(
    find.byKey(const Key('claimProbe_cnicField')),
    cnic,
  );
  await $.pump();
  await $.tester.tap(find.byKey(const Key('claimProbe_probeSubmit')));
  await $.pumpAndSettle(timeout: const Duration(seconds: 10));
  await $.tester.tap(find.byKey(const Key('claimProbe_yesThisIsMe')));
  await $.pumpAndSettle();
}

/// The Plan-09 seeded happy-path unclaimed record (supabase/seed.sql) — a
/// fixed, local-only row that never applies on cloud (db push never runs
/// seed.sql). Reserved for the CORRECT-code leg; never consumed by the
/// wrong-code/admin-review leg (see [_adminReviewTargetCnic] below).
const String _happyPathCnic = '1111100000999';
const String _happyPathCorrectCode = '654321';
const String _happyPathPatientId = 'c9000000-0000-0000-0000-000000000001';

/// The Plan-02-08 seeded admin-review-target unclaimed record
/// (supabase/seed.sql) — a SEPARATE row dedicated to this test's own
/// 2nd-wrong-code escalation, since a claim code's status is PERMANENTLY
/// unselectable once it flips to 'admin_review' (api_claim_with_code only
/// SELECTs WHERE status = 'active') — reusing the happy-path row here would
/// poison it for every later run/manual walkthrough.
const String _adminReviewTargetCnic = '2222200000998';
const String _adminReviewTargetPatientId =
    'c9000000-0000-0000-0000-000000000002';

/// Reads `patients.user_id` for [patientId] via the test-only
/// `dev_inspect_patient_user_id` RPC (`supabase/seed.sql` — local-only,
/// excluded from `db push`/cloud by construction, mirrors
/// `dev_inspect_audit_log`'s gate). `public.patients` SELECT RLS is
/// self-only, so the caller under test (a claimant probing a DIFFERENT,
/// still-unclaimed row) has no RLS-safe path to see this fact directly —
/// this is exactly the E2E-level proof that a 2nd-wrong-code admin-review
/// escalation truly never links the row, not just that the UI shows a
/// terminal.
///
/// Called through the harness's own service_role channel ([devInspectRpc]),
/// NOT the app's session: the WR-05 gate (02-REVIEW.md) rejects any signed-in
/// caller without the global `users.view` permission — including the very
/// patient-role claimant this test drives — so the inspection authenticates
/// as the test harness itself.
Future<String?> _readPatientUserId(String patientId) async {
  final result = await devInspectRpc(
    'dev_inspect_patient_user_id',
    {'p_patient_id': patientId},
  );
  return result as String?;
}

void main() {
  patrolTest(
    'claim flow: A4c masked probe never shows the full CNIC, a 2nd wrong '
    'code escalates to the audited ADMIN-REVIEW terminal with NO link, a '
    'correct code from a fresh claimant succeeds, and A4a (fake-provider-'
    'create) forces a password change with no back-escape',
    ($) async {
      await bootWumiHealthApp($);
      await resetToSignedOut($);

      final seed = FakeProviderCreateSeed();

      // ── Leg 1: 2nd-wrong-code -> ADMIN-REVIEW (dedicated c9…02 row) ─────
      final wrongCodeEmail =
          'e2e-claimant-wrong-${DateTime.now().millisecondsSinceEpoch}@wumihealth.dev';
      final wrongCodePassword =
          await seed.createFreshClaimantAccount(wrongCodeEmail);
      await signInAsSeedAccount(
        $,
        email: wrongCodeEmail,
        password: wrongCodePassword,
      );

      navigateTo($, RouteNames.claimProbe);
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      await _probeAndConfirmMatch($, _adminReviewTargetCnic);

      // T-02-38: the masked match card renders — NEVER the full CNIC.
      expect(find.textContaining(_adminReviewTargetCnic), findsNothing);
      expect(find.textContaining('•'), findsWidgets);

      // 1st WRONG code.
      await _enterCodeAndSubmit($, '000000');
      expect(
        find.byKey(const Key('claimProbe_adminReviewTerminal')),
        findsNothing,
      ); // still inline-retry, not yet escalated.

      // 2ND WRONG code -> escalates to the audited ADMIN-REVIEW terminal.
      await _enterCodeAndSubmit($, '111111');
      expect(
        find.byKey(const Key('claimProbe_adminReviewTerminal')),
        findsOneWidget,
      );

      // The target record's user_id is STILL NULL — never a silent merge,
      // proven directly against the DB (T-02-40/41), not just via the UI.
      final userIdAfterAdminReview =
          await _readPatientUserId(_adminReviewTargetPatientId);
      expect(userIdAfterAdminReview, isNull);

      await Supabase.instance.client.auth.signOut();
      await $.pump(const Duration(seconds: 1));
      await $.pumpAndSettle();

      // ── Leg 2: correct code succeeds (SEPARATE c9…01 row + claimant) ───
      final correctCodeEmail =
          'e2e-claimant-correct-${DateTime.now().millisecondsSinceEpoch}@wumihealth.dev';
      final correctCodePassword =
          await seed.createFreshClaimantAccount(correctCodeEmail);
      await signInAsSeedAccount(
        $,
        email: correctCodeEmail,
        password: correctCodePassword,
      );

      navigateTo($, RouteNames.claimProbe);
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      await _probeAndConfirmMatch($, _happyPathCnic);
      await _enterCodeAndSubmit($, _happyPathCorrectCode);

      // Claim succeeded — the flow advances OFF the probe/code screen
      // entirely (to the complete-missing-info step); the admin-review
      // terminal and the code submit CTA are both gone.
      expect(
        find.byKey(const Key('claimProbe_adminReviewTerminal')),
        findsNothing,
      );
      expect(find.byKey(const Key('claimProbe_claimSubmit')), findsNothing);

      // The happy-path record is now genuinely linked to THIS caller.
      final userIdAfterClaim = await _readPatientUserId(_happyPathPatientId);
      expect(userIdAfterClaim, isNotNull);

      await Supabase.instance.client.auth.signOut();
      await $.pumpAndSettle();

      // ── Leg 3: A4a via the fake-provider-create seed (H4) ──────────────
      final a4aEmail =
          'e2e-a4a-${DateTime.now().millisecondsSinceEpoch}@wumihealth.dev';
      final tempPassword =
          await seed.createUnclaimedAccountWithTempPassword(a4aEmail);
      seed.close();

      await signInAsSeedAccount($, email: a4aEmail, password: tempPassword);
      // This fresh account (created via the GoTrue Admin API with no
      // registration_code/requested_role metadata) resolves to
      // role=patient/status=active via the signup trigger's Path 3 (plain
      // self-serve patient), so it routes to the patient shell like any
      // patient login — from there, drive straight to the forced-change-
      // password screen (the real target of an A4a landing, reached in
      // production via a dedicated Phase-4 router redirect not built in
      // this plan, H4).
      navigateTo($, RouteNames.forcedChangePassword);
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      expect(find.text('Set your password'), findsWidgets);

      // No back-escape (T-02-53): PopScope.canPop is false on this screen —
      // assert the Navigator genuinely cannot pop (the system-back gesture
      // has nowhere to go), not merely that no back button is drawn.
      final context = $.tester.element(find.byType(Scaffold).first);
      expect(Navigator.of(context).canPop(), isFalse);

      await $.tester.enterText(
        find.byKey(const Key('forcedChangePassword_newPassword')),
        'NewSecurePw!2026',
      );
      await $.pump();
      await $.tester.enterText(
        find.byKey(const Key('forcedChangePassword_confirmPassword')),
        'NewSecurePw!2026',
      );
      await $.pumpAndSettle();

      // Poll for the submit CTA to actually report enabled before tapping —
      // the same proven pattern as _enterCodeAndSubmit (a disabled-button tap
      // silently no-ops rather than throwing).
      var submitEnabled = false;
      for (var i = 0; i < 20 && !submitEnabled; i++) {
        final btn = $.tester.widget<ElevatedButton>(
            find.byKey(const Key('forcedChangePassword_submit')));
        submitEnabled = btn.onPressed != null;
        if (!submitEnabled) await $.pump(const Duration(milliseconds: 100));
      }
      if (!submitEnabled) {
        throw StateError('forcedChangePassword_submit never became enabled');
      }

      // The password-requirements checklist + on-screen keyboard push this
      // CTA below the fold on the emulator's viewport — a bare tap() derives
      // an offset that fails to hit-test (root-caused via logcat: "Maybe the
      // widget is actually off-screen"), silently no-op-ing exactly like the
      // disabled-button case above but for a geometric reason instead of a
      // widget-state reason. ensureVisible ALONE was not sufficient in
      // practice (the IME overlay itself, not scroll position, was covering
      // the button) — unfocus first to collapse the keyboard (reclaiming the
      // full viewport height, the SAME technique identity_capture_test.dart
      // uses for its own blur-triggering need), THEN ensureVisible + tap.
      FocusManager.instance.primaryFocus?.unfocus();
      await $.pumpAndSettle();
      await $.tester.ensureVisible(
        find.byKey(const Key('forcedChangePassword_submit')),
      );
      await $.pumpAndSettle();
      await $.tester.tap(find.byKey(const Key('forcedChangePassword_submit')));

      // Poll for the identity-capture AppBar title to actually appear rather
      // than trusting a single pumpAndSettle — this leg's real work is (1)
      // updateUser(password:) (a real GoTrue network round-trip), (2) a
      // GoRouter redirect, (3) patientIdentityProvider's own AsyncValue.
      // when(loading: ...) round-trip, all chained after the tap — kept as
      // defense-in-depth even after root-causing the earlier flake to the
      // off-screen-button hit-test miss above (ensureVisible).
      var landed = false;
      for (var i = 0; i < 30 && !landed; i++) {
        await $.pump(const Duration(milliseconds: 500));
        landed = find
            .text('Complete your health profile')
            .evaluate()
            .isNotEmpty;
      }
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      // Success routes to identity completion (§A1) per the A4a contract.
      expect(find.text('Complete your health profile'), findsOneWidget);
    },
  );
}
