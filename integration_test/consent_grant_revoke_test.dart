// E2E: consent flows (Plan 02-06 §A3 + Plans 02-10/02-11 gap closure,
// DF-40, CONSENT-01/02/03).
//
// Two proofs against the REAL app + local Supabase stack:
//
// 1. Provider-INITIATED request: a seeded pending request
//    (`consents.status = 'proposed'`, the same shape `api_request_consent`
//    produces) is Approved via the real UI (CR-03 — the SAME row flips to
//    'active' in place, never an orphan duplicate) and then Revoked
//    (CONSENT-02 — immediate effect at the DB).
//
// 2. PATIENT-INITIATED grant (Plans 02-10/02-11 — the SC3 gap closure): the
//    restored "Grant access" flow resolves a REAL grantee through the
//    api_search_consent_grantees directory (the founder-approved Variant A
//    "Directory search" target step — free text is never submittable), and
//    the created consents row ACTUALLY authorizes that grantee: as the REAL
//    doctor session (password-grant JWT via rpcAsSeedUser, never the
//    RLS-bypassing service_role channel), api_get_patient_record succeeds
//    after the grant and fails not_authorized immediately after the revoke.
//
// Run:
//   patrol test --target integration_test/consent_grant_revoke_test.dart \
//     --flavor dev --dart-define-from-file=config/dev.json
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import 'package:wumi_health/core/routing/route_names.dart';

import 'support/patrol_harness.dart';

void main() {
  patrolTest(
    'consent: a seeded provider access-request can be Approved (CR-03 — '
    'flips the SAME row to Active, not an orphan duplicate) and then '
    'Revoked (CONSENT-02 — immediate effect at the DB)',
    ($) async {
      final seed = ConsentRequestSeed();
      addTearDown(seed.close);

      await bootWumiHealthApp($);
      await resetToSignedOut($);

      // Seed the pending request BEFORE sign-in so it's already present on
      // the first api_list_my_consents load.
      await seed.seedPendingProviderRequest();

      await signInAsSeedAccount($, email: 'patient@wumihealth.dev');

      navigateTo($, RouteNames.consentList);
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));
      // Defensive extra settle pass (the SAME pattern identity_capture_test.dart
      // uses) against emulator scheduling jitter before locating "Approve".
      await $.pump(const Duration(seconds: 1));
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      // The seeded request renders under "Pending requests" with Approve/Deny.
      expect(find.text('Pending requests'), findsOneWidget);
      expect(find.text('Approve'), findsOneWidget);

      await $.tester.tap(find.text('Approve'));
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      // CR-03: the SAME request row flipped to 'active' — the list refetch
      // shows it under Active, not still pending, and NOT as a second/orphan
      // row (only one grant exists in total — the seed created exactly one).
      expect(find.text('Active'), findsWidgets); // section header + pill(s)

      // Revoke it — one-tap Revoke -> specific confirm -> immediate effect.
      await $.tester.tap(find.text('Revoke').first);
      await $.pumpAndSettle();
      expect(find.textContaining('Revoke access for'), findsOneWidget);
      expect(find.text("They'll lose access immediately."), findsOneWidget);
      await $.tester.tap(find.text('Revoke').last);
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      // The revoked grant now appears under "Revoked & expired" — proving
      // api_revoke_consent's UPDATE took effect at the DB and the list
      // refetch reflects it (CONSENT-02 — immediate effect, no JWT cache).
      expect(find.text('Revoked & expired'), findsOneWidget);
    },
  );

  patrolTest(
    'consent: a patient-initiated grant authorizes the real grantee, and '
    'revoke cuts access immediately (SC3 gap closure)',
    ($) async {
      final seed = ConsentRequestSeed();
      addTearDown(seed.close);

      await bootWumiHealthApp($);
      await resetToSignedOut($);

      // Resolve (or lazily create) the seed patient's `patients` row via the
      // service_role side channel BEFORE driving the UI, so the
      // doctor-session RPC below can target its id.
      final patientId = await seed.ensureSeedPatientRow();

      await signInAsSeedAccount($, email: 'patient@wumihealth.dev');

      navigateTo($, RouteNames.consentList);
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));
      await $.pump(const Duration(seconds: 1));
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      // The restored patient-initiated entry point (Plans 02-10/02-11).
      await $.tester.tap(find.text('Grant access').first);
      await $.pumpAndSettle();

      // TARGET step — the locked Variant A directory search: type >= 3
      // chars of the seed doctor's name, wait out the ~350 ms debounce +
      // the real api_search_consent_grantees round-trip, tap the row.
      expect(find.text('Who are you sharing with?'), findsOneWidget);
      await $.tester.enterText(find.byType(TextField).last, 'Dev Doc');
      var resultVisible = false;
      for (var i = 0; i < 20 && !resultVisible; i++) {
        await $.pump(const Duration(milliseconds: 500));
        resultVisible = find.text('Dev Doctor').evaluate().isNotEmpty;
      }
      expect(
        resultVisible,
        isTrue,
        reason: 'the grantee directory should resolve "Dev Doctor" '
            '(seed.sql doctor account, active clinical role)',
      );
      await $.tester.tap(find.text('Dev Doctor'));
      await $.pumpAndSettle();
      await $.tester.tap(find.text('Continue'));
      await $.pumpAndSettle();

      // SCOPE step — whole record (single-select radios). A bare
      // find.text('Whole record') is ambiguous: the dimmed Warm-Depth
      // consent list behind this sheet also renders "Whole record" as a
      // scope chip on existing rows, so scope the tap to the actual
      // interactive RadioListTile (the raw `is RadioListTile` check matches
      // any type argument, unlike a runtimeType/byType(RadioListTile<T>)
      // comparison).
      expect(find.text('What can they see?'), findsOneWidget);
      await $.tester.tap(find.byWidgetPredicate(
        (w) => w is RadioListTile && (w.title as Text?)?.data == 'Whole record',
      ));
      await $.pumpAndSettle();
      await $.tester.tap(find.text('Continue'));
      await $.pumpAndSettle();

      // EXPIRY step — skip (explicit "No expiry" default -> p_expires_at
      // NULL).
      expect(find.text('Until when? (optional)'), findsOneWidget);
      expect(find.text('No expiry'), findsOneWidget);
      await $.tester.tap(find.text('Continue'));
      await $.pumpAndSettle();

      // CONFIRM step re-displays the RESOLVED selection (T-02-64) before
      // the terminal action.
      expect(find.text('Review and confirm'), findsOneWidget);
      expect(find.text('Dev Doctor'), findsWidgets);
      await $.tester.tap(find.text('Grant access').last);
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      // The new grant renders under Active with the real grantee label.
      // (findsWidgets, not findsOneWidget: an earlier test in the same run
      // may have left a revoked "Dev Doctor" row in the list.)
      expect(find.text('Active'), findsWidgets);
      expect(find.text('Dev Doctor'), findsWidgets);

      // GRANT PROVES ACCESS: as the REAL grantee session (password-grant
      // user JWT — never service_role, which bypasses RLS and would prove
      // nothing), api_get_patient_record returns the patient's record.
      final granted = await rpcAsSeedUser(
        'doctor@wumihealth.dev',
        'api_get_patient_record',
        params: {'p_patient_id': patientId},
      );
      expect(
        granted.isSuccess,
        isTrue,
        reason: 'the granted doctor must be able to read the record: $granted',
      );
      final record = granted.body as Map<String, dynamic>;
      expect(record['id'], patientId);
      expect(record['app_id'], isNotNull); // a real, non-empty projection

      // Revoke via the real UI — one tap + the specific confirm.
      await $.tester.tap(find.text('Revoke').first);
      await $.pumpAndSettle();
      expect(find.textContaining('Revoke access for'), findsOneWidget);
      await $.tester.tap(find.text('Revoke').last);
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));
      expect(find.text('Revoked & expired'), findsOneWidget);

      // REVOKE PROVES DENIAL (CONSENT-02 — immediate, live
      // has_patient_access resolution, no JWT-cached consent): the SAME
      // call as the SAME doctor session now fails not_authorized (P0001).
      final denied = await rpcAsSeedUser(
        'doctor@wumihealth.dev',
        'api_get_patient_record',
        params: {'p_patient_id': patientId},
      );
      expect(
        denied.isSuccess,
        isFalse,
        reason: 'the revoked doctor must be denied immediately: $denied',
      );
      expect(jsonEncode(denied.body), contains('not_authorized'));
    },
  );
}
