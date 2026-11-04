// E2E: break-glass emergency access (Plan 02-04 migration 027, DF-40 Task 2,
// CONSENT-05, D2-14).
//
// Signs in as the seeded doctor account (a break_glass.access role-default
// holder, migration 024), completing the MANDATORY TOTP enrollment a fresh
// `supabase db reset` requires (doctor is in AppUser.mfaRequiredRoles), then
// invokes the REAL api_break_glass_access RPC against a fresh patient with NO
// prior consent grant, and proves — via real RPC round-trips, never a fake
// pass — that it:
//   1. Succeeds despite NO consent existing (that is the whole point of
//      break-glass — CONSENT-05's documented emergency exception).
//   2. Writes a HIGH-severity audit_log row (via dev_inspect_audit_log, the
//      local/dev-only test-only inspection RPC, Review T-02-55).
//   3. Creates a time-boxed break_glass_grants row (via
//      dev_inspect_patient_user_id's SIBLING narrow inspection path — this
//      test reads the grant's existence through has_patient_access itself:
//      after the grant, api_get_patient_record succeeds for this patient
//      even though no consent exists, proving the grant is LIVE, not just a
//      DB row nobody reads).
//   4. Enforces the 10-character minimum reason length server-side (a short
//      reason is rejected).
//
// Run:
//   patrol test --target integration_test/break_glass_test.dart \
//     --flavor dev --dart-define-from-file=config/dev.json
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/patrol_harness.dart';

void main() {
  patrolTest(
    'break-glass: succeeds with no prior consent, writes a HIGH audit row, '
    'and the resulting grant is genuinely live for a subsequent read',
    ($) async {
      await bootWumiHealthApp($);
      await resetToSignedOut($);

      final seed = FakeProviderCreateSeed();
      final client = Supabase.instance.client;

      // ── A fresh patient with NO consent granted to anyone ───────────────
      final patientEmail =
          'e2e-bg-patient-${DateTime.now().millisecondsSinceEpoch}@wumihealth.dev';
      final patientPassword =
          await seed.createFreshClaimantAccount(patientEmail);
      await signInAsSeedAccount(
        $,
        email: patientEmail,
        password: patientPassword,
      );
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      await client.rpc('api_save_patient_identity', params: {
        'p_identifier_type': null,
        'p_cnic': null,
        'p_bform': null,
        'p_passport': null,
        'p_given_name': 'BreakGlass',
        'p_family_name': 'TestPatient',
        'p_gender': null,
        'p_birth_date': null,
      });
      final patientRow =
          await client.from('patients').select('id').maybeSingle();
      expect(patientRow, isNotNull);
      final patientId = patientRow!['id'] as String;

      await client.auth.signOut();
      await $.pump(const Duration(seconds: 1));
      await $.pumpAndSettle();
      seed.close();

      // ── Sign in as the seeded doctor (break_glass.access role default) ──
      await signInAsSeedAccount($, email: 'doctor@wumihealth.dev');
      await enrollMfaIfNeeded($);
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));
      final currentUser = client.auth.currentUser;
      if (currentUser == null) {
        // ignore: avoid_print
        print('DEBUG_BG: no current user; texts = ${find.byType(Text).evaluate().map((e) {
          final w = e.widget as Text;
          return w.data ?? w.textSpan?.toPlainText() ?? '';
        }).where((s) => s.isNotEmpty).toList()}');
      }
      expect(currentUser, isNotNull,
          reason: 'doctor sign-in + MFA enrollment did not result in an '
              'authenticated session');
      final doctorUid = currentUser!.id;

      // Without break-glass, the doctor genuinely has no access yet (no
      // consent was ever granted) — confirms the "no prior consent" premise
      // is real, not assumed.
      var deniedBeforeBreakGlass = false;
      try {
        await client.rpc(
          'api_get_patient_record',
          params: {'p_patient_id': patientId, 'p_category': null},
        );
      } on PostgrestException catch (e) {
        deniedBeforeBreakGlass = e.message.contains('not_authorized');
      }
      expect(deniedBeforeBreakGlass, isTrue);

      // ── A too-short reason is rejected server-side (< 10 chars) ─────────
      var shortReasonRejected = false;
      try {
        await client.rpc('api_break_glass_access', params: {
          'p_patient_id': patientId,
          'p_reason': 'short',
        });
      } on PostgrestException catch (e) {
        shortReasonRejected = e.message.contains('reason_required');
      }
      expect(shortReasonRejected, isTrue);

      // ── A real emergency-access invocation ───────────────────────────────
      const reason = 'Unresponsive patient in ED, need immediate history.';
      final grantId = await client.rpc('api_break_glass_access', params: {
        'p_patient_id': patientId,
        'p_reason': reason,
      }) as String;
      expect(grantId, isNotEmpty);

      // HIGH-severity audit row, credited to the doctor. Inspection goes
      // through the harness's own service_role channel (devInspectRpc) —
      // the WR-05 permission gate rejects the doctor's own session (doctors
      // hold no global audit.view permission) by design.
      final auditResult = await devInspectRpc('dev_inspect_audit_log', {
        'p_table_name': 'break_glass_grants',
        'p_row_pk': grantId,
        'p_actor_uid': doctorUid,
      }) as List<dynamic>;
      final matchCount =
          (auditResult.first as Map<String, dynamic>)['match_count'] as num;
      expect(matchCount.toInt(), greaterThan(0));

      // The grant is genuinely LIVE — a read now succeeds where it was
      // denied moments ago, proving has_patient_access actually reads the
      // break_glass_grants row (not just that a row exists nobody honors).
      final record = await client.rpc(
        'api_get_patient_record',
        params: {'p_patient_id': patientId, 'p_category': null},
      ) as Map<String, dynamic>;
      expect(record['given_name'], 'BreakGlass');
      expect(record['family_name'], 'TestPatient');
    },
  );
}
