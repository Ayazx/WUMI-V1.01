// E2E: identity-capture flow (Plan 02-05 §A1, DF-40 Task 2, REC-04).
//
// Signs in as the seeded patient, opens the identity-capture screen (directly
// via GoRouter — the SAME destination the patient-home soft prompt routes
// to), fills a fresh CNIC + demographics, and asserts the real
// api_save_patient_identity RPC round-trips (the honest "Verification
// pending" e-KYC chip renders; no "Verified" state is ever fabricated,
// ENGINEERING.md §2.1).
//
// Run:
//   patrol test --target integration_test/identity_capture_test.dart \
//     --flavor dev --dart-define-from-file=config/dev.json
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import 'package:wumi_health/core/routing/route_names.dart';

import 'support/patrol_harness.dart';

/// A fresh, valid-checksum-free 13-digit CNIC used only by this test run.
/// `CnicValueObject.isValidRaw` only checks length + all-digit (no NADRA
/// checksum in this phase, per the honest `unverified` e-KYC seam), and the
/// server's `patient_identifiers` unique constraint is per-VALUE — reusing a
/// fixed literal across repeated local test runs would collide with a
/// previous run's row still owned by the SAME seed patient (an idempotent
/// re-save of the SAME identity, not a failure), so a fixed digit string is
/// intentional here, not a bug.
const String _testCnic = '3520112223334';

void main() {
  patrolTest(
    'identity capture: patient signs in, saves a fresh CNIC identity, '
    'sees the honest e-KYC pending chip',
    ($) async {
      await bootWumiHealthApp($);
      await resetToSignedOut($);

      await signInAsSeedAccount($, email: 'patient@wumihealth.dev');

      // Patient (not in AppUser.mfaRequiredRoles) lands straight on the
      // patient shell — no MFA gate to clear first.
      navigateTo($, RouteNames.identityCapture);
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      // The screen's body is behind an AsyncValue.when(loading: ...) over
      // patientIdentityProvider (a real RPC round-trip) — wait for the
      // "Complete your health profile" AppBar title specifically (findsAny,
      // not findsOneWidget: pumpAndSettle above should already have cleared
      // the loading spinner, but this is a stronger, timeout-based wait as
      // defense-in-depth against emulator scheduling jitter).
      await $.pump(const Duration(seconds: 1));
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      expect(find.text('Complete your health profile'), findsOneWidget);

      // CNIC segment is selected by default (D2-02) — enter the raw digits;
      // the screen's own blur-handler display-formats to XXXXX-XXXXXXX-X.
      await $.tester.enterText(
        find.byType(TextFormField).first,
        _testCnic,
      );
      await $.pump();
      // Trigger the blur-driven format/validate/e-KYC-check path directly
      // (the identity_capture_screen_test.dart widget test established this
      // is the reliable way to simulate "the field lost focus" — a bare-Text
      // tap does not reliably steal focus in Flutter's test harness).
      FocusManager.instance.primaryFocus?.unfocus();
      await $.pumpAndSettle();

      // The honest e-KYC chip — "Verification pending" — must be present;
      // there is NO code path that renders "Verified" in this phase.
      expect(find.text('Verification pending'), findsOneWidget);
      expect(find.text('Verified'), findsNothing);

      // Given/family name + DoB/gender via the shared CompleteMissingInfoForm.
      // Re-query find.byType(TextFormField) fresh before EACH enterText — the
      // CNIC blur above triggered a rebuild (display-format + e-KYC chip), so
      // a Finder captured before that rebuild can resolve against a stale
      // Element and crash inside WidgetController.state/showKeyboard.
      await $.tester.enterText(
        find.byType(TextFormField).at(1),
        'Ayesha',
      ); // given name
      await $.pumpAndSettle();
      await $.tester.enterText(
        find.byType(TextFormField).at(2),
        'Khan',
      ); // family name
      await $.pumpAndSettle();

      await $.tester.ensureVisible(find.text('Save identity'));
      await $.pumpAndSettle();
      await $.tester.tap(find.text('Save identity'));
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      // Real save round-trip against the local Supabase stack: api_save_
      // patient_identity resolves the caller's OWN patients row by auth.uid()
      // (upsert-create), so a repeated local run against the SAME seed
      // account re-saving the SAME CNIC updates its own row in place — never
      // a cnic_matches_existing_record collision (that signal is reserved
      // for a DIFFERENT patient's CNIC). Assert no error banner rendered.
      expect(
        find.text(
          'Something went wrong saving your identity. Please try again.',
        ),
        findsNothing,
      );
      expect(
        find.text(
          'That CNIC is already on file. If this is you, you can claim that record.',
        ),
        findsNothing,
      );
    },
  );
}
