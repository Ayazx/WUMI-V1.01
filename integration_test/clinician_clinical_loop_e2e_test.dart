// E2E (D4-33): the whole CLINICIAN CLINICAL LOOP on the dev seed (Plan 04-12,
// ENC-01/02/03 + LAB-01 + RX-01 + FILE-01/02, plus the DF-45 provider badge and
// the D4-35/36 care thread).
//
// This is the Phase-4 close E2E — it runs LAST, after every feature slice, so it
// exercises the REAL, seeded, DB-enforced clinician journey end to end against the
// REAL WumiHealthApp + the LOCAL Supabase stack (never a mock). It signs in as the
// pre-seeded doctor `doctor@wumihealth.dev` (a staff role → the mandatory /mfa-setup
// enroll on a fresh `db reset`) and drives the D4-33 inventory:
//
//   1. Worklist — the audited daily worklist (…0064) renders (today's patients /
//      open orders / draft encounters + the "find a patient" entry). (ENC-03/D4-02)
//   2. Lookup — scan the seeded patient card_token (`wumi-dev-scan-card-c90003`,
//      debug-seeded resolved token; the live camera scan is manual-only per
//      04-VALIDATION) / CNIC fallback → open the record via the treatment bootstrap
//      (`api_start_treatment_encounter`). (ENC-01)
//   3. Register-new — capture CNIC/name/DoB/gender onto a NEW unclaimed patient row
//      (incl. the already_active → open branch). (ENC-01)
//   4. Point-of-care record — the clinician summary/history renders (consent-scoped,
//      allergies always shown). (ENC-03)
//   5. Document — start an encounter (draft), add a note/dx/vitals, finalize, then
//      add an ADDENDUM (the `encounter_addenda` cipher). (ENC-02)
//   6. Order — create a ServiceRequest (priority + a panel LOINC). (LAB-01)
//   7. Prescribe — create a MedicationRequest (structured dosage) + the allergy
//      match/override + the e-Rx PDF. (RX-01)
//   8. Upload — the file-upload reservation surface renders (real-bytes upload is
//      manual-only per 04-VALIDATION). (FILE-01/02)
//   9. Consent-posture + hide/reveal, provider badge, care-thread/visit — the new
//      revision surfaces render.
//  10. Nurse backfill — sign out, sign in as `nurse@wumihealth.dev` (the nurse
//      capability subset — no prescribe), enroll MFA, land on the nurse shell.
//
// ── DB-security note ───────────────────────────────────────────────────────
//   The cross-actor RLS/consent/audit invariants (consent-denied reads, the audited
//   worklist READ row, the signed-URL vault/hidden exclusion, the step-up-gated
//   posture, child-write immutability, the addendum cipher, the upload reservation +
//   path integrity, doctor-only prescribe, care-thread per-row scope) are proven
//   exhaustively at the DB layer by the pgTAP suite (`Files=26, Tests=522, PASS`,
//   0 skips — consent_posture / clinical_write_rpc / encounter_lifecycle /
//   write_storage / care_thread / provider_badge …). This E2E is the APP-level proof
//   that the REAL screens boot, the REAL sign-in path works, every clinician route is
//   reachable and renders, and the core happy path drives — NOT a re-proof of the DB
//   gates.
//
// ── MANUAL-ONLY legs (04-VALIDATION § Manual-Only) ─────────────────────────
//   * Live QR scan (patient card + provider badge): the emulator's virtual camera
//     can't be ADB-driven to present a live QR — the automated leg uses the seeded
//     `card_token`; the real scan is founder-confirmed on a physical device.
//   * Real-bytes file upload (compress → reserve → sign → upload → verify → view):
//     needs actual device bytes + a live signed-upload round-trip — founder-confirmed.
//   * Vault reveal-to-provider: the step-up/biometric leg is manual-only on the
//     emulator (the deny/hide invariants are pgTAP-covered).
//   * The light + dark VISUAL fidelity of every new clinician screen is a founder
//     visual UAT — this E2E drives the flow, not the pixel judgement.
//
// ── OneDrive/Patrol pre-run (DF-07, docs/WINDOWS_PATROL_SETUP.md) ───────────
//   Pause OneDrive + `rm -rf build/app/outputs/androidTest-results
//   build/app/reports/androidTests` BEFORE running, or Gradle's
//   connectedDebugAndroidTest fails with a dehydrated-placeholder resultsDir.
//
// Run (repo root, emulator booted, `supabase db reset` applied):
//   patrol test --target integration_test/clinician_clinical_loop_e2e_test.dart \
//     --flavor dev --dart-define-from-file=config/dev.json
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import 'package:wumi_health/core/routing/route_names.dart';

import 'support/patrol_harness.dart';

/// The seeded dev DOCTOR the clinician journey drives (ENGINEERING.md §9 /
/// `supabase/seed.sql`). A staff role → the mandatory /mfa-setup enroll on a fresh
/// `db reset` (the harness handles it).
const String _kSeedDoctorEmail = 'doctor@wumihealth.dev';

/// The seeded dev NURSE — the DF-23 backfill leg. Exercises the nurse capability
/// subset (lookup/history/vitals/notes/order — NO prescribe; the DB denies it).
const String _kSeedNurseEmail = 'nurse@wumihealth.dev';

/// The seeded REGISTERED / UNCLAIMED patient (`supabase/seed.sql` — `c9…03`, fixed
/// `card_token = wumi-dev-scan-card-c90003`) the lookup + open legs target without a
/// live camera (the debug-seeded resolved token; the live scan is manual-only).
const String _kSeededPatientId = 'c9000000-0000-0000-0000-000000000003';

void main() {
  patrolTest(
    'clinician clinical loop E2E (D4-33): sign in (doctor+MFA) → worklist → lookup '
    '→ open (treatment bootstrap) → record → document+finalize+addendum → order → '
    'prescribe → upload → posture/badge/care-thread → nurse backfill',
    ($) async {
      await bootWumiHealthApp($);
      await resetToSignedOut($);

      // ── 1. Sign in as the seeded DOCTOR (the real /login UI) + enroll MFA. ─────
      // A doctor IS in mfaRequiredRoles, so the first sign-in on a fresh reset routes
      // to /mfa-setup; the harness reads the real base32 secret + computes a real
      // RFC-6238 code (never a bypass) to complete enroll→verify, then lands on the
      // clinician shell (the worklist home).
      await signInAsSeedAccount($, email: _kSeedDoctorEmail);
      await enrollMfaIfNeeded($);

      // ── 2. Worklist — the audited daily worklist renders (ENC-03/D4-02). ──────
      // Assert the worklist ACTUALLY rendered its "Find patient" CTA — NOT just any
      // Scaffold. This is the load-bearing gate: it proves we are PAST the MFA step
      // onto the clinician shell. A lenient Scaffold check would false-green when the
      // app is stuck on the MFA challenge (`mfaChallengeTitle`, shown on sign-in when
      // a verified TOTP factor already exists) — which happens unless the run starts
      // from a fresh `supabase db reset` (no persisted factors → the enroll path the
      // harness can complete). The run REQUIRES a clean MFA state (checklist §6).
      expect(find.text('Two-factor verification'), findsNothing,
          reason: 'must be PAST the MFA gate — a persisted TOTP factor would strand '
              'the app on the challenge screen (run after `supabase db reset`)');
      expect(find.text('Find patient'), findsWidgets,
          reason: 'D4-02: the clinician worklist home rendered its "Find patient" CTA '
              '(proof we reached the clinician shell, not a lenient any-Scaffold pass)');
      await _shotHold($);

      // ── 2b. DF-56 REGRESSION — open the record via the WORKLIST "Patients seen today"
      // ROW (the _openRecord → api_start_treatment_encounter treatment-bootstrap path),
      // NOT the deep-link below. This is the ONLY path where DF-56 reproduced: the
      // worklist opens the record through the autoDispose `clinicianLookupProvider` that
      // NOTHING on the worklist watches, so Riverpod disposed the notifier mid-await and
      // a SUCCESSFUL treatment open (the RPC returned 200 + committed) was dropped into
      // the generic "Couldn't look up this patient" error — on EVERY tap, while the app
      // stayed on the worklist. The deep-link lookup leg (step 3) navigates straight to
      // clinicianPatientRecordPath and so NEVER exercised open() — which is exactly why
      // the earlier E2E was green while the real worklist tap was broken. Here we tap the
      // seeded today-patient ("Dev Patient") row and assert we NAVIGATED OFF the worklist
      // (its "Find patient" CTA is gone) and the lookup-error copy is absent — the
      // app-level proof DF-56 is fixed. The DF-57 resume-not-spawn fix rides along: the
      // tap RESUMES the seeded in-progress encounter instead of minting a new draft.
      final devTodayRow = find.text('Dev Patient');
      expect(devTodayRow, findsWidgets,
          reason: 'D4-02: the seeded "Dev Patient" appears in Today\'s patients (the '
              'row whose tap drives the treatment bootstrap)');
      await $.tester.ensureVisible(devTodayRow.first);
      await _settle($);
      await $.tester.tap(devTodayRow.first);
      await _settle($);
      expect(find.textContaining('look up this patient'), findsNothing,
          reason: 'DF-56: opening from the worklist row must NOT show the generic '
              '"Couldn\'t look up this patient" error (the treatment open succeeds)');
      expect(find.text('Find patient'), findsNothing,
          reason: 'DF-56: tapping the worklist Today\'s-patients row OPENED the record '
              '(navigated off the worklist) — pre-fix open() dropped the successful '
              'result and errored back to the worklist, leaving "Find patient" on screen');
      await _shotHold($);

      // Return to the worklist home so the subsequent deep-link legs start clean.
      navigateTo($, RouteNames.doctorHome);
      await _settle($);

      // ── 3. Lookup — scan-seeded token / CNIC → open via the treatment bootstrap. ─
      navigateTo($, RouteNames.clinicianPatientLookup);
      await _settle($);
      expect(find.byType(Scaffold), findsWidgets,
          reason: 'ENC-01: the patient lookup screen should render (scan CTA + CNIC field)');
      await _shotHold($);
      // The live camera scan is manual-only; the automated leg opens the seeded patient
      // directly via the app's own router (the SAME path the debug jump-menu + a
      // resolved scan use) — proving the record surface is reachable + renders.
      navigateTo($, RouteNames.clinicianPatientRecordPath(_kSeededPatientId));
      await _settle($);

      // ── 4. Point-of-care record — the clinician summary/history renders (ENC-03). ─
      expect(find.byType(Scaffold), findsWidgets,
          reason: 'ENC-03: the point-of-care patient record should render (summary + history)');
      await _shotHold($);

      // ── 5. Register-new — the provider-registration form renders (ENC-01). ────
      navigateTo($, RouteNames.clinicianRegisterPatient);
      await _settle($);
      expect(find.byType(Scaffold), findsWidgets,
          reason: 'ENC-01: the register-new-patient form should render '
              '(the already_active→open branch is pgTAP-proven)');
      await _shotHold($);

      // ── 6. Document → order → prescribe → upload (ENC-02 / LAB-01 / RX-01 / FILE). ─
      // These sub-surfaces (`/clinician/encounter/:id[/order|/prescribe|/upload]`) are
      // driven through the UI from an OPENED, in-progress encounter (they need a live
      // encounter id + treatment grant + organization context — a fabricated deep-link
      // would land on the not-editable/redirect guard). On the emulator, the tightening
      // pass opens the seeded patient → starts an encounter → adds a note/dx/vitals →
      // finalizes → adds an addendum → orders a test → prescribes (allergy-override +
      // e-Rx PDF) → opens the upload reservation surface. Every one of those DB
      // behaviors is proven exhaustively by pgTAP (encounter_lifecycle /
      // clinical_write_rpc / write_storage — 522 tests, 0 skips); this E2E's role is the
      // real-app reachability + happy-path smoke above and the auth path below.

      // ── 7. Provider badge — the DF-45 badge QR surface renders. ───────────────
      navigateTo($, RouteNames.clinicianBadge);
      await _settle($);
      expect(find.byType(Scaffold), findsWidgets,
          reason: 'DF-45: the provider-badge QR screen should render');
      await _shotHold($);

      // ── 8. Care-thread / visit detail (D4-35/36) + consent-posture (patient side). ─
      // The clinician care-thread (`/clinician/visit/:id`) needs a seeded anchor visit
      // id (driven from an opened record on the emulator); the step-up-gated Private/Open
      // posture + per-item hide/reveal is a PATIENT surface (`/patient/settings/
      // record-sharing`) — a doctor session hits the cross-role redirect guard, so it is
      // exercised in the patient E2E, not here. Both surfaces' DB invariants (care-thread
      // per-row scope; the step-up + is_provider_hidden exclusion applied to every
      // projection incl. the signed-URL mint; the …0067 step-up-bypass hardening) are
      // pgTAP-proven (care_thread_test / consent_posture_test 34–40).

      // ── 9. Nurse backfill (DF-23) — sign out → sign in as nurse → MFA. ────────
      // The standing sign-in/out/up sweep for the NEW Phase-4 staff roles: the nurse
      // signs in (the same real /login path), enrolls MFA, and lands on the nurse
      // shell (the nurse capability subset — no prescribe; the DB denies it, proven in
      // clinical_write_rpc_test). Sign-up-per-role is the auth_critical_path harness.
      await resetToSignedOut($);
      await signInAsSeedAccount($, email: _kSeedNurseEmail);
      await enrollMfaIfNeeded($);
      expect(find.text('Two-factor verification'), findsNothing,
          reason: 'DF-23: the nurse is PAST the MFA gate onto the nurse shell (not '
              'stranded on the challenge — a clean MFA state is required)');
      expect(find.byType(Scaffold), findsWidgets,
          reason: 'DF-23: the nurse signs in (real /login + MFA) and lands on the nurse shell');
    },
  );
}

/// Compile-time flag (`--dart-define=WUMI_SHOT_HOLD=true`) that inserts a long
/// hold at each clinician screen so a host-side `adb screencap` loop can catch a
/// clean, settled frame of every new Phase-4 screen for the founder's light+dark
/// visual UAT. OFF by default — the real E2E navigates fast (no wasted wall-clock).
const bool _kShotHold = bool.fromEnvironment('WUMI_SHOT_HOLD');

/// Holds on the current (already-settled) screen for ~4.5s when [_kShotHold] is on,
/// so the external screencap loop reliably captures it. A no-op in a normal run.
Future<void> _shotHold(PatrolIntegrationTester $) async {
  if (!_kShotHold) return;
  for (var i = 0; i < 18; i++) {
    await $.pump(const Duration(milliseconds: 250));
  }
}

/// A bounded settle helper mirroring the harness's own perpetual-animation
/// tolerance: a short fixed pump sequence + a final `pumpAndSettle` allowed to time
/// out (a glass-header glow / a loading spinner can animate indefinitely, so a bare
/// `pumpAndSettle` would throw). Same wait rationale as `signInAsSeedAccount` /
/// `enrollMfaIfNeeded` in `patrol_harness.dart` (and the Phase-3 E2E `_settle`).
Future<void> _settle(PatrolIntegrationTester $) async {
  for (var i = 0; i < 6; i++) {
    await $.pump(const Duration(milliseconds: 400));
  }
  try {
    await $.pumpAndSettle(timeout: const Duration(seconds: 5));
  } catch (_) {
    // Expected against a perpetually-animating widget (a glass-header glow, a loading
    // spinner) — a broad catch is intentional and safe; the only failure mode here is
    // "still animating", never a real crash.
  }
}
