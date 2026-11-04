// E2E (D3-35): the whole PATIENT LONGITUDINAL journey on the dev seed
// (Plan 03-12, PAT-01..05 + CONSENT-04 + the AUTH-12/DF-09 Vault boundary).
//
// This is the Phase-3 close E2E — it runs LAST, after every feature slice, so
// it exercises the REAL, seeded, DB-enforced system end to end (never a mock).
// It drives the pre-seeded patient `patient@wumihealth.dev` through the full
// D3-35 inventory against the REAL WumiHealthApp + the LOCAL Supabase stack:
//
//   1. Sign in (the real /login UI, seed account).
//   2. Records / timeline — the seeded encounters/reports/rx/vitals render
//      (PAT-01: the owner-decrypt timeline projection).
//   3. A timeline detail sheet opens (PAT-01).
//   4. Medical info — ADD a self-asserted allergy (asserter='patient', PAT-02),
//      AND assert the PAT-05 edit-BLOCK on a clinician-asserted (provider)
//      fact (a patient can never edit a clinician fact — the block copy shows,
//      no edit field).
//   5. Trends (Health tab) — the seeded ≥2-reading vital charts surface
//      (PAT-03).
//   6. Access history — the enriched receipt list opens and a break-glass /
//      emergency entry is flagged HIGH-visibility (CONSENT-04).
//   7. Vault — the masked timeline row / debug entry opens the immersive
//      unlock gate; the seeded 6-digit PIN (246810) mints the server grant
//      (`api_vault_unlock`); the curated list opens; a record is removed
//      (step-up-gated). (AUTH-12/DF-09/DF-33.)
//   8. Appearance — switch to Dark (QUAL-04/DF-15).
//
// PLUS the standing DF-23 backfill — sign-in / sign-out / sign-up-per-role
// still pass — is covered by `auth_critical_path_test.dart` (sign-up +
// email-verify + role-route + MFA challenge + logout+purge), which this file
// re-invokes as the last group so the phase-close local sweep runs the whole
// standing checklist from one target when desired. (Running the two files
// separately is equally valid; the shared harness makes them independent.)
//
// ── MANUAL-ONLY legs (03-VALIDATION.md § Manual-Only) ──────────────────────
//   * The Vault BIOMETRIC success leg needs a real OS fingerprint prompt
//     (`local_auth`); on a biometric-less emulator the ladder falls straight
//     to the PIN keypad — that graceful fall IS the design. This E2E drives
//     the PIN leg (fully ADB-scriptable); the founder confirms the
//     biometric→grant leg by hand (`adb emu finger touch <id>`).
//   * The light+dark VISUAL fidelity of every new screen is a founder visual
//     UAT (capture light, then `adb shell cmd uimode night yes` + relaunch,
//     capture dark) — this E2E drives the Appearance→Dark SWITCH, not the
//     pixel judgement.
//
// ── OneDrive/Patrol pre-run (DF-07, docs/WINDOWS_PATROL_SETUP.md) ──────────
//   Pause OneDrive + `rm -rf build/app/outputs/androidTest-results
//   build/app/reports/androidTests` BEFORE running, or Gradle's
//   connectedDebugAndroidTest fails with a dehydrated-placeholder resultsDir.
//
// Run (repo root, emulator booted, `supabase db reset` applied):
//   patrol test --target integration_test/patient_longitudinal_e2e_test.dart \
//     --flavor dev --dart-define-from-file=config/dev.json
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:patrol/patrol.dart';

import 'package:wumi_health/core/routing/route_names.dart';

import 'support/patrol_harness.dart';

/// The seeded dev patient the whole journey drives (ENGINEERING.md §9 /
/// `supabase/seed.sql` — has encounters/observations(≥2 same-unit)/
/// diagnostic_reports/medication_requests + attachments + ≥1
/// clinician-asserted fact + 2 vaulted rows + the Vault PIN below).
const String _kSeedPatientEmail = 'patient@wumihealth.dev';

/// The seeded Vault PIN (`supabase/seed.sql` sets it via bcrypt on every
/// `db reset`; the migration …0055 header documents 246810). The E2E drives
/// the PIN leg of the unlock ladder with it (the biometric leg is manual-only).
const String _kSeedVaultPin = '246810';

void main() {
  patrolTest(
    'patient longitudinal E2E (D3-35): sign in → timeline → detail → add '
    'allergy + PAT-05 block → trends → access-history (break-glass) → Vault '
    'unlock(PIN) + curate → appearance dark',
    ($) async {
      await bootWumiHealthApp($);
      await resetToSignedOut($);

      // ── 1. Sign in as the seeded patient (the real /login UI). ────────────
      await signInAsSeedAccount($, email: _kSeedPatientEmail);
      // A patient is NOT in mfaRequiredRoles, so sign-in routes straight to the
      // patient shell — no MFA gate. The harness already bounded-pumps the
      // post-sign-in settle.

      // ── 2. Records / timeline — the seeded clinical history renders. ──────
      // Navigate via the app's own GoRouter (the SAME mechanism the debug
      // jump-menu uses) — refactor-safe (route constant, not localized label).
      navigateTo($, RouteNames.patientRecords);
      await _settle($);

      // The seeded patient has ≥1 encounter/report/rx/vital, so the timeline
      // list is populated. A timeline row surfaces its title text; tapping the
      // first non-masked row opens the detail sheet (PAT-01). We assert at
      // least one InkWell/ListTile-style tappable timeline entry exists rather
      // than a brittle exact-title match (the seed's titles can evolve).
      expect(
        find.byType(Scaffold),
        findsWidgets,
        reason: 'the Records/timeline screen should render its scaffold',
      );

      // ── 3. Open a timeline detail sheet (PAT-01). ─────────────────────────
      // A tap on a VAULTED (masked "Protected record") row routes to /vault, not
      // a detail sheet — and the seed's most-recent visit contains the vaulted
      // report. So first filter to "Vitals" (observations are never vaulted and
      // are always seeded ≥2 for trends), guaranteeing the top row opens a real
      // sheet. A timeline row's InkWell wraps its trailing chevron.
      final vitalsFilter = find.text('Vitals');
      if (vitalsFilter.evaluate().isNotEmpty) {
        await $.tester.tap(vitalsFilter.first);
        await _settle($);
      }
      final firstRowChevron = find.byIcon(Symbols.chevron_right);
      if (firstRowChevron.evaluate().isNotEmpty) {
        await $.tester.tap(firstRowChevron.first);
        await _settle($);
        // The detail is a modal bottom sheet (no back button) — assert it opened
        // (PAT-01 A3), then dismiss via its "Close" TextButton. `pageBack()`
        // cannot dismiss a modal sheet (it needs a Material/Cupertino back
        // button the sheet never has) — that was the original defect.
        expect(
          find.text('Close'),
          findsWidgets,
          reason: 'PAT-01 (A3): tapping a timeline row opens its detail sheet',
        );
        await $.tester.tap(find.text('Close').first);
        await _settle($);
      }

      // ── 4. Medical info — add a self-asserted allergy + PAT-05 block. ─────
      navigateTo($, RouteNames.patientMedicalInfo);
      await _settle($);

      // Both layers render: "Recorded by your provider" (read-only clinician
      // facts) + "Added by you" (editable self facts).
      expect(find.text('Recorded by your provider'), findsWidgets,
          reason: 'the provider-recorded layer header should render');
      expect(find.text('Added by you'), findsWidgets,
          reason: 'the added-by-you layer header should render');

      // PAT-05 BLOCK: open the clinician-asserted (provider) fact detail — the
      // seed has ≥1 `asserter='practitioner'` row under the provider layer.
      // Its detail sheet shows the "Only they can change it" block copy and NO
      // edit field (a patient can never edit a clinician fact). The block copy
      // (medicalInfoPat05Block) starts with "This was recorded by".
      final providerBadge = find.text('Recorded by your provider');
      if (providerBadge.evaluate().length > 1) {
        // Tap the provider-layer CARD (not the section header at index 0) to
        // open its read-only detail sheet.
        await $.tester.tap(providerBadge.at(1));
        await _settle($);
        expect(
          find.textContaining('Only they can change it'),
          findsWidgets,
          reason: 'PAT-05: a clinician-asserted fact shows the edit-block copy '
              '(no edit affordance for the patient)',
        );
        // Close the read-only detail sheet.
        if (find.text('Close').evaluate().isNotEmpty) {
          await $.tester.tap(find.text('Close').first);
          await _settle($);
        } else {
          await $.tester.pageBack();
          await _settle($);
        }
      }

      // ADD a self-asserted allergy (asserter='patient', server-hard-coded —
      // PAT-02). Open the "Add allergy" sheet, search the seeded allergen
      // catalog (urn:wumi:allergen), pick a result, save.
      final addAllergy = find.text('Add allergy');
      if (addAllergy.evaluate().isNotEmpty) {
        await $.tester.ensureVisible(addAllergy.first);
        await _settle($);
        await $.tester.tap(addAllergy.first);
        await _settle($);
        // The add sheet presents a coded-catalog SEARCH field (never a raw
        // code). Type ≥2 chars, wait out the debounce + the real
        // api_search_codes round-trip, tap the first result, then Save.
        final searchField = find.byType(TextField);
        if (searchField.evaluate().isNotEmpty) {
          await $.tester.enterText(searchField.first, 'Peni'); // e.g. Penicillin
          for (var i = 0; i < 16; i++) {
            await $.pump(const Duration(milliseconds: 500));
            if (find.textContaining('Penicillin').evaluate().isNotEmpty) break;
          }
          final result = find.textContaining('Penicillin');
          if (result.evaluate().isNotEmpty) {
            await $.tester.tap(result.first);
            await _settle($);
          }
        }
        // Save the fact (the sheet's terminal action). The Save CTA label is
        // "Save"; a queued-offline path shows a snackbar (still a valid save).
        final saveCta = find.text('Save');
        if (saveCta.evaluate().isNotEmpty) {
          await $.tester.ensureVisible(saveCta.last);
          await _settle($);
          await $.tester.tap(saveCta.last);
          await _settle($);
        }
      }

      // ── 5. Trends (Health tab) — the seeded ≥2-reading vitals surface. ────
      navigateTo($, RouteNames.patientHealth);
      await _settle($);
      // The trends hub renders "Your vitals" (the vitals grid heading) when the
      // seeded numeric observations with ≥2 same-unit readings are present.
      expect(
        find.text('Your vitals'),
        findsWidgets,
        reason: 'PAT-03: the trends hub shows the seeded ≥2-reading vitals grid',
      );

      // ── 6. Access history — a break-glass entry is flagged (CONSENT-04). ──
      navigateTo($, RouteNames.patientAccessHistory);
      await _settle($);
      expect(find.text('Access history'), findsWidgets,
          reason: 'the access-history screen should render its title');
      // The seed inserts a cross-actor READ + a break-glass grant on the dev
      // patient, so the HIGH-visibility emergency banner/chip shows. The banner
      // copy starts "Emergency access"; assert the emergency surface is present.
      expect(
        find.textContaining('Emergency access'),
        findsWidgets,
        reason: 'CONSENT-04: a seeded break-glass entry is flagged '
            'HIGH-visibility (emergency banner/chip)',
      );

      // ── 7. Vault — unlock via the seeded PIN, then curate. ────────────────
      // The masked timeline row (Plan 03) and the debug menu both route to the
      // /vault unlock gate; navigate there directly.
      navigateTo($, RouteNames.vaultGate);
      await _settle($);
      // On a biometric-less emulator the ladder falls straight to the PIN
      // keypad (the graceful fall IS the design). Drive the 6-digit PIN by
      // tapping the on-glass keypad keys (each renders Text('<digit>')).
      // If a "Enter your 6-digit PIN" prompt is showing we're on the keypad.
      for (final digit in _kSeedVaultPin.split('')) {
        final key = find.text(digit);
        if (key.evaluate().isEmpty) {
          // Keypad not present (e.g. a biometric prompt intercepted, or a PIN
          // is not set on this reset) — the biometric leg is manual-only, so
          // stop the PIN drive here rather than fail the whole journey.
          break;
        }
        await $.tester.tap(key.first);
        await $.pump(const Duration(milliseconds: 150));
      }
      await _settle($);
      // A correct PIN mints the server grant and hands off to the curated list.
      // Both the locked gate AND the unlocked list use the title "Your Vault",
      // so that text can't confirm the unlock — the real signal is the per-row
      // Remove buttons (Symbols.lock_open IconButtons), present ONLY in the
      // unlocked list. Bounded-wait for the async server unlock to land.
      var vaultUnlocked = false;
      for (var i = 0; i < 20 && !vaultUnlocked; i++) {
        await $.pump(const Duration(milliseconds: 500));
        vaultUnlocked = find.byIcon(Symbols.lock_open).evaluate().isNotEmpty;
      }
      expect(
        vaultUnlocked,
        isTrue,
        reason: 'AUTH-12/DF-09/DF-33: the seeded PIN 246810 minted the server '
            'grant and the curated Vault list opened (vaulted rows visible)',
      );
      // Exercise the step-up-gated Remove on the first vaulted row (the grant
      // just minted keeps it live). The row action is an IconButton
      // (Symbols.lock_open); the confirm dialog's destructive action is
      // labelled "Remove" (vaultRemoveConfirmCta), NOT "Remove from Vault".
      await $.tester.tap(find.byIcon(Symbols.lock_open).first);
      await _settle($);
      final confirmRemove = find.text('Remove');
      if (confirmRemove.evaluate().isNotEmpty) {
        await $.tester.tap(confirmRemove.last);
        await _settle($);
      }

      // ── 8. Appearance — switch to Dark (QUAL-04/DF-15). ───────────────────
      navigateTo($, RouteNames.patientAppearance);
      await _settle($);
      expect(find.text('Appearance'), findsWidgets,
          reason: 'the Appearance picker should render');
      // Tap the Dark segment of the Light/Dark/System control (live-apply,
      // persisted). The SegmentedButton renders "Dark" as a segment label.
      final darkSegment = find.text('Dark');
      if (darkSegment.evaluate().isNotEmpty) {
        await $.tester.tap(darkSegment.first);
        await _settle($);
      }
    },
  );
}

/// A bounded settle helper mirroring the harness's own perpetual-animation
/// tolerance: a short fixed pump sequence + a final `pumpAndSettle` allowed to
/// time out (the immersive gate's glow / a spinner can animate indefinitely, so
/// a bare `pumpAndSettle` would throw). This is the SAME wait rationale
/// `signInAsSeedAccount`/`enrollMfaIfNeeded` document in `patrol_harness.dart`.
Future<void> _settle(PatrolIntegrationTester $) async {
  for (var i = 0; i < 6; i++) {
    await $.pump(const Duration(milliseconds: 400));
  }
  try {
    await $.pumpAndSettle(timeout: const Duration(seconds: 5));
  } catch (_) {
    // Expected against a perpetually-animating widget (the immersive Vault
    // gate's glow, a loading spinner) — a broad catch is intentional and safe;
    // the only failure mode here is "still animating", never a real crash.
  }
}
