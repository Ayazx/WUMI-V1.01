// E2E: audited cross-actor read (Plan 02-04 migration 027, DF-40 Task 2, AUDIT-02).
//
// Postgres has no SELECT triggers, so a plain RLS-gated SELECT can never be
// logged — public.api_get_patient_record is the ONLY way a cross-actor read
// gets audited (it checks authz.has_patient_access, INSERTs a 'READ' row into
// authz.audit_log, THEN sets a transaction-local bypass flag to build the
// projection). This test proves that chain end to end via the REAL RPCs
// (never a fake pass):
//   1. A fresh patient claimant sets an identity (so they have a real
//      patients.id) and grants consent to a SECOND fresh account (the
//      "provider" — any authenticated caller works for has_patient_access's
//      consent check; it is UID-based, not role-gated).
//   2. The "provider" account calls api_get_patient_record — a genuine
//      cross-actor read — and the returned projection round-trips the
//      patient's given/family name (proving the READ actually happened, not
//      just that the RPC didn't throw).
//   3. dev_inspect_audit_log (a local/dev-only test-only inspection RPC —
//      NEVER shipped to wumi-health-dev/prod, Review T-02-55) confirms a
//      'READ' audit_log row was written for THIS actor against THIS patient.
//   4. A SELF-read by the patient's own account does NOT produce a spurious
//      'READ' row credited to the provider (the audit row is scoped to the
//      actor who actually called the RPC).
//
// Run:
//   patrol test --target integration_test/audited_cross_actor_read_test.dart \
//     --flavor dev --dart-define-from-file=config/dev.json
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/patrol_harness.dart';

void main() {
  patrolTest(
    'audited cross-actor read: api_get_patient_record writes a READ audit '
    'row for the reading actor, proven via the local-dev-only inspection RPC',
    ($) async {
      await bootWumiHealthApp($);
      await resetToSignedOut($);

      final seed = FakeProviderCreateSeed();
      final client = Supabase.instance.client;

      // ── Set up the patient: fresh account, real identity ────────────────
      final patientEmail =
          'e2e-audit-patient-${DateTime.now().millisecondsSinceEpoch}@wumihealth.dev';
      final patientPassword =
          await seed.createFreshClaimantAccount(patientEmail);
      await signInAsSeedAccount(
        $,
        email: patientEmail,
        password: patientPassword,
      );
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      // A real identity save via the RPC directly (this test drives the
      // BACKEND chain, not the identity-capture UI — identity_capture_test.dart
      // already proves that screen's own real save round-trip).
      await client.rpc('api_save_patient_identity', params: {
        'p_identifier_type': null,
        'p_cnic': null,
        'p_bform': null,
        'p_passport': null,
        'p_given_name': 'Audit',
        'p_family_name': 'TestPatient',
        'p_gender': null,
        'p_birth_date': null,
      });

      final patientRow = await client
          .from('patients')
          .select('id')
          .maybeSingle();
      expect(patientRow, isNotNull);
      final patientId = patientRow!['id'] as String;

      await client.auth.signOut();
      await $.pump(const Duration(seconds: 1));
      await $.pumpAndSettle();

      // ── Set up the "provider": a second fresh account ───────────────────
      final providerEmail =
          'e2e-audit-provider-${DateTime.now().millisecondsSinceEpoch}@wumihealth.dev';
      final providerPassword =
          await seed.createFreshClaimantAccount(providerEmail);

      // Sign in as the provider FIRST to learn their auth.uid() (needed as
      // the consent grantee) — supabase_flutter exposes the current user id
      // via the client's own session.
      await signInAsSeedAccount(
        $,
        email: providerEmail,
        password: providerPassword,
      );
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));
      final providerUid = client.auth.currentUser!.id;
      await client.auth.signOut();
      await $.pump(const Duration(seconds: 1));
      await $.pumpAndSettle();

      // ── Patient grants consent to the provider (real API_grant_consent) ──
      await signInAsSeedAccount(
        $,
        email: patientEmail,
        password: patientPassword,
      );
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));
      await client.rpc('api_grant_consent', params: {
        'p_patient_id': patientId,
        'p_grantee_type': 'provider',
        'p_grantee_user_id': providerUid,
        'p_grantee_facility_id': null,
        'p_scope': 'whole',
        'p_category': null,
        'p_expires_at': null,
      });
      await client.auth.signOut();
      await $.pump(const Duration(seconds: 1));
      await $.pumpAndSettle();

      // ── The provider performs a genuine cross-actor audited read ────────
      await signInAsSeedAccount(
        $,
        email: providerEmail,
        password: providerPassword,
      );
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      final record = await client.rpc(
        'api_get_patient_record',
        params: {'p_patient_id': patientId, 'p_category': null},
      ) as Map<String, dynamic>;

      // The projection genuinely round-trips the patient's real data — this
      // is NOT a fake pass; the RPC actually returned the patient's row.
      expect(record['given_name'], 'Audit');
      expect(record['family_name'], 'TestPatient');

      // AUDIT-02: a READ row was written, credited to the PROVIDER's uid.
      // Inspection goes through the harness's own service_role channel
      // (devInspectRpc) — the WR-05 permission gate rejects the app's
      // patient-role session by design.
      final auditResult = await devInspectRpc('dev_inspect_audit_log', {
        'p_table_name': 'patients',
        'p_row_pk': patientId,
        'p_actor_uid': providerUid,
        'p_action': 'READ',
      }) as List<dynamic>;
      expect(auditResult, isNotEmpty);
      final matchCount = (auditResult.first as Map<String, dynamic>)['match_count'];
      expect((matchCount as num).toInt(), greaterThan(0));

      await client.auth.signOut();
      await $.pump(const Duration(seconds: 1));
      await $.pumpAndSettle();

      // ── A self-read by the PATIENT does not credit the PROVIDER's uid ───
      await signInAsSeedAccount(
        $,
        email: patientEmail,
        password: patientPassword,
      );
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      await client.rpc(
        'api_get_patient_record',
        params: {'p_patient_id': patientId, 'p_category': null},
      );

      // The provider's own READ-row count for this patient is UNCHANGED by
      // the patient's self-read (still exactly the count from the provider's
      // one real cross-actor read above, not incremented by someone else's
      // self-read).
      final auditResultAfterSelfRead =
          await devInspectRpc('dev_inspect_audit_log', {
        'p_table_name': 'patients',
        'p_row_pk': patientId,
        'p_actor_uid': providerUid,
        'p_action': 'READ',
      }) as List<dynamic>;
      final matchCountAfterSelfRead =
          (auditResultAfterSelfRead.first as Map<String, dynamic>)['match_count'];
      expect(
        (matchCountAfterSelfRead as num).toInt(),
        (matchCount).toInt(),
      );

      seed.close();
    },
  );
}
