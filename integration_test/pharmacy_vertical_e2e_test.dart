// E2E (06-13, Task 1): the PHARMACY VERTICAL — the whole prescribe→claim→check→
// dispense→record loop on the dev seed (Plans 06-03..06-08 + 06-10/06-11; RX-03
// realtime inbox/claim + RX-02 tiered safety + RX-04 dispense + NOTIF-01 fan-out).
// The Phase-6 close E2E — the exact analog of `lab_vertical_e2e_test.dart`.
//
// It runs LAST, after every pharmacy slice, exercising the REAL, seeded, DB-enforced
// pharmacy journey end to end against the REAL WumiHealthApp + the LOCAL Supabase
// stack (never a mock). It signs in as the pre-seeded pharmacist
// `pharmacist@wumihealth.dev` (a staff role → the mandatory /mfa-setup enroll on a
// fresh `db reset`, the harness completes it with a real RFC-6238 code) and then
// proves every Phase-6 boundary SERVER-SIDE, through the REAL `api_*` RPCs, as the
// scoped user:
//
//   1. Inbox (RX-03) — `api_get_pharmacy_inbox` as the signed-in pharmacist returns
//      the seeded masked feed rows (the …0100 masked projection the pharmacy reads —
//      NEVER the base medication_requests row).
//   2. Targeting boundary (RX-03 / D6-01) — a NAMED script addressed to a DIFFERENT
//      pharmacy is ABSENT from this pharmacist's inbox (non-targeted → 0) and its
//      detail read RAISEs not_authorized.
//   3. C2 / D6-39 direct-read DENY — a RAW PostgREST `select=medication_code_display`
//      on an UNCLAIMED medication_requests row, as the pharmacist, returns 0 rows
//      (RLS is row-level; the base table carries no pharmacy SELECT branch — M-016).
//   4. Claim → audited reveal (RX-03 / D6-28/29) — the masked pre-claim detail (NO
//      drug) → `api_accept_medication_request` → the post-claim detail reveals the
//      full drug name + decrypted instructions (the audited un-masking).
//   5. Safety check (RX-02) — `api_check_medication_safety` on the pharmacy's HELD
//      script fires a real CONTRAINDICATED finding (simvastatin × clarithromycin),
//      excludes the VAULTED med (D6-11), and reports the D6-37/D6-49/D6-50 coverage
//      markers (record_access granted via the narrow claim gate; allergy_access).
//   6. Dispense (RX-04) — a fresh clean script is created (2nd actor: the doctor),
//      claimed, then dispensed PARTIALLY via `api_dispense_medication` (the C10/
//      AUTH-07 server-verified re-auth): the record write, the fill-episode partial
//      (script stays `active`), and the fan-out (patient + prescriber, NO drug name).
//   7. C1 / D6-38 direct-DML DENY — a RAW PostgREST INSERT on medication_dispenses,
//      as a fully-privileged pharmacist, is REFUSED (writes are RPC-only, …0109).
//   8. Record reflection (RX-04 SC3 / D6-21) — the partial dispense AUTO-FLOWS into
//      the patient's own `api_get_my_timeline`.
//   9. Correction (D6-17) — `api_mark_dispense_entered_in_error` soft-flips the
//      dispense to entered-in-error (never DELETE).
//
// ── DB-security note ────────────────────────────────────────────────────────
//   The cross-actor pharmacy invariants (the RX-03 masked-feed inbox boundary +
//   pharmacy-scoped visibility, the C2 direct-read DENY, the atomic first-writer-wins
//   claim, the accepted-branch-only audited decrypt, the RX-02 fail-CLOSED tiered
//   safety gate, the C1 RPC-only dispense-write boundary, the C10/AUTH-07 re-auth,
//   the no-drug-name notifications, the dispense auto-flow into the record) are proven
//   EXHAUSTIVELY at the DB layer by the Phase-6 pgTAP suite (pharmacy_inbox_rls /
//   pharmacy_claim / medication_safety / dispense / dispense_write_boundary /
//   notifications / audit_trigger_gate). This E2E is the APP-level proof that the REAL
//   app boots, the REAL pharmacist sign-in + MFA path works, and the whole
//   prescribe→claim→check→dispense→record loop drives through the REAL server RPCs —
//   NOT a re-proof of the DB gates (exactly like the Phase-5 lab-loop E2E).
//
// ── MANUAL-ONLY legs (06-VALIDATION § Manual-Only / the Task-2 on-device UAT) ─
//   * The realtime LIVE-PUSH *timing* (a second-actor prescription surfacing in the
//     inbox WITHOUT a manual refresh): not deterministically assertable under
//     flutter_test's pump clock vs real WebSocket I/O — Task 2 watches a second
//     session push a prescription live (M-029: two failed patrol runs happened last
//     phase before pivoting to a server-side proof; a short inbox needs
//     AlwaysScrollableScrollPhysics to even fire pull-to-refresh, which the pharmacy
//     home already sets). The realtime RLS boundary (the socket honours the masked
//     pharmacy feed) is pgTAP-proven; the pure live-PUSH is a founder on-device leg.
//   * The tiered RX-02 safety PANEL tap-drive (Contraindicated hard-stop / Major coded
//     picker + optional note / Moderate renders-but-never-gates / all-clear / coverage
//     warning / fail-closed CTA-disable + Retry / partial-fill / open-ended counter /
//     re-auth submit): the panel carries data-gated branches (M-007), so the automated
//     leg SERVER-DRIVES the compute + dispense and asserts the OUTCOME; the on-device
//     UAT (Task 2) taps every affordance in BOTH light and dark.
//   * The light + dark VISUAL fidelity of every pharmacy screen is the founder visual
//     UAT — this E2E drives the flow, not the pixel judgement.
//
// ── OneDrive/Patrol pre-run (DF-07, docs/WINDOWS_PATROL_SETUP.md) ────────────
//   Pause OneDrive + `rm -rf build/app/outputs/androidTest-results
//   build/app/reports/androidTests` BEFORE running, or Gradle's
//   connectedDebugAndroidTest fails with a dehydrated-placeholder resultsDir.
//
// Run (repo root, emulator booted, `supabase db reset` applied):
//   patrol test --target integration_test/pharmacy_vertical_e2e_test.dart \
//     --flavor dev --dart-define-from-file=config/dev.json
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import 'support/patrol_harness.dart';

/// The seeded dev PHARMACIST the pharmacy journey drives (ENGINEERING.md §9 /
/// `supabase/seed.sql`, uid d0…0006, member of the Dev Pharmacy …fb). A staff role →
/// the mandatory /mfa-setup enroll on a fresh `db reset` (the harness handles it).
const String _kPharmacistEmail = 'pharmacist@wumihealth.dev';

/// The seeded dev DOCTOR (uid d0…0002) — the SECOND actor who authors the fresh
/// prescriptions. It is the `recorded_by` of the seeded in-progress encounter, so the
/// dispense fan-out resolves them as the prescriber to notify (D6-19).
const String _kDoctorEmail = 'doctor@wumihealth.dev';

/// The seeded dev PATIENT (uid d0…0001; patients row e0…d1) — the record owner; the
/// dispense auto-flows into THEIR timeline + notifies them (D6-19/D6-21).
const String _kPatientEmail = 'patient@wumihealth.dev';

/// The seeded Dev Pharmacy facility (…fb, type='pharmacy') — the pharmacist is a member.
const String _kDevPharmacyId = '00000000-0000-0000-0000-0000000000fb';

/// The seeded LIVE **in-progress** doctor-authored encounter for the dev patient
/// (`supabase/seed.sql` ec…d4, recorded_by = the doctor, org = the Dev Clinic …c1).
/// `api_create_medication_request` RAISEs `linked_encounter_locked_or_invalid` on any
/// non-in-progress encounter, so the seeded FINISHED ec…f6 would FAIL — ec…d4 is the
/// correct FK for a second-actor prescription, and its patient (e0…d1) owns a login so
/// the dispense → notify → timeline chain is fully assertable.
const String _kInProgressEncounterId = 'ec000000-0000-0000-0000-0000000000d4';

/// A seeded UNCLAIMED global script (Amoxicillin) — the pre-claim subject for the C2
/// direct-read DENY (its base row is unreadable by any pharmacy).
const String _kUnclaimedAmoxId = 'ed000000-0000-0000-0000-0000000000f1';

/// The seeded script ALREADY ACCEPTED by the Dev Pharmacy (Simvastatin, held by
/// pharmacist@…). Its detail reveals the drug (the accepted branch), and the RX-02
/// safety check over it fires the ONE curated `contraindicated` rule (simvastatin ×
/// the seeded active clarithromycin) + excludes the vaulted rosuvastatin.
const String _kAcceptedSimvaId = 'ed000000-0000-0000-0000-0000000000f3';

/// A seeded UNCLAIMED global script (Ciprofloxacin) — the subject of the masked→claim→
/// reveal round-trip (it is claimable but not yet held, so the pre-claim detail is
/// masked and the claim then unlocks the drug name).
const String _kUnclaimedCiproId = 'ed000000-0000-0000-0000-0000000000f5';

/// A SECOND pharmacy facility, created at test time via the service_role side channel,
/// used ONLY as the addressee of a NAMED script — the non-targeted-boundary negative
/// (the seeded pharmacist is NOT a member here, so it never reaches their inbox).
const String _kOtherPharmacyId = '7e000000-0000-0000-0000-0000000000fc';

/// A distinctive ASCII token on the fresh dispensable drug's display, so the
/// no-drug-name notification assertion has a concrete needle to prove is ABSENT.
const String _kDispenseToken = 'E2E-DISPENSE';

/// A FK-valid seeded RxNorm ingredient system (reused for the amoxicillin/ciprofloxacin
/// reads and the named script's drug) — the composite-code FK rejects an unseeded code.
const String _kRxNormSystem = 'http://www.nlm.nih.gov/research/umls/rxnorm';

/// The dev patient already carries an active Metformin (`urn:wumi:formulary` METF-500,
/// seeded refill ed…e2). A fresh METF-500 script therefore resolves to the metformin
/// ingredient and can only ever raise a same-ingredient DUPLICATE (tier `moderate`,
/// D6-43 non-gating) against the patient's crowded active-med list — never a
/// contraindicated / major that would gate. It is the deterministic CLEAN dispensable
/// drug for this heavily-seeded patient (every other seeded ingredient collides at a
/// gating tier). The safety preview is still asserted to carry NO contraindicated, and
/// any major is acked dynamically — so the leg holds even if the curated set changes.
const String _kFormularySystem = 'urn:wumi:formulary';
const String _kMetforminCode = 'METF-500';

void main() {
  patrolTest(
    'pharmacy vertical E2E (06-13): sign in (pharmacist+MFA) → inbox (RX-03) → '
    'targeting boundary + C2 direct-read DENY → claim→audited reveal → RX-02 safety '
    '(contraindicated + vault-exclusion + coverage) → dispense partial (RX-04) + C1 '
    'direct-DML DENY → notify + timeline auto-flow (SC3) → correction',
    ($) async {
      await bootWumiHealthApp($);
      await resetToSignedOut($);

      // ── 1. Sign in as the seeded PHARMACIST (the real /login UI) + enroll MFA. ──
      // A pharmacist IS in mfaRequiredRoles, so the first sign-in on a fresh reset
      // routes to /mfa-setup; the harness reads the real base32 secret + computes a
      // real RFC-6238 code (never a bypass) to complete enroll→verify, then lands on
      // the pharmacy shell (the realtime inbox home).
      await signInAsSeedAccount($, email: _kPharmacistEmail);
      await enrollMfaIfNeeded($);

      // The inbox home loads its rows async (skeleton → data) AND mounts the realtime
      // socket, so a bare post-MFA settle can land before the lanes paint. Wait
      // (bounded) for the "New" lane so this never races the inbox load.
      var inboxReady = find.text('New').evaluate().isNotEmpty;
      for (var i = 0; i < 20 && !inboxReady; i++) {
        await $.pump(const Duration(milliseconds: 500));
        inboxReady = find.text('New').evaluate().isNotEmpty;
      }

      // Assert we are PAST the MFA gate onto the pharmacy inbox shell — NOT a lenient
      // any-Scaffold pass (a persisted TOTP factor would strand the app on the
      // challenge; the run REQUIRES a fresh `supabase db reset`). The "New" lane is the
      // load-bearing proof the pharmacy inbox itself rendered its worklist.
      expect(find.text('Two-factor verification'), findsNothing,
          reason: 'must be PAST the MFA gate — a persisted TOTP factor would strand '
              'the app on the challenge screen (run after `supabase db reset`)');
      expect(find.text('New'), findsWidgets,
          reason: 'RX-03: the pharmacy realtime inbox home rendered its "New" lane '
              '(proof we reached the pharmacy shell, not a lenient any-Scaffold pass)');
      await _settle($);

      // ── 2. Inbox (RX-03) — the seeded masked feed rows surface, server-side. ──
      // `api_get_pharmacy_inbox` AS the signed-in pharmacist reads the …0100 masked
      // pharmacy_inbox_feed (never the base medication_requests row). The seeded
      // unclaimed global scripts must be present — the RLS-bound path the app itself
      // uses, asserted directly rather than via a flaky UI text-match.
      final inbox = await rpcAsSeedUser(_kPharmacistEmail, 'api_get_pharmacy_inbox');
      expect(inbox.isSuccess, isTrue,
          reason: 'the pharmacist reads its own inbox via the real RPC: $inbox');
      expect(_inboxHasId(inbox.body, _kUnclaimedAmoxId), isTrue,
          reason: 'RX-03: the seeded UNCLAIMED global script is visible to the '
              'signed-in pharmacy through the masked pharmacy_inbox_feed (the RLS-bound '
              'api_get_pharmacy_inbox) — the realtime-inbox boundary, proven '
              'server-side via the real pharmacy RPC: ${inbox.body}');

      // ── 3. Targeting boundary (RX-03 / D6-01) — a NAMED script for ANOTHER pharmacy
      //      never reaches this pharmacist. Create a second pharmacy (service_role), then
      //      the DOCTOR authors a `named`-scope script addressed ONLY to it. The seeded
      //      pharmacist (a member of …fb, NOT the other pharmacy) must not see it, and
      //      its detail read RAISEs not_authorized (branch iii). ──
      await _createOtherPharmacyFacility();
      final namedOtherId = await _createPrescription(
        display: 'Amoxicillin [E2E-NAMED-OTHER]',
        system: _kRxNormSystem,
        code: '723',
        visibilityScope: 'named',
        targetPharmacyIds: [_kOtherPharmacyId],
      );
      final inboxAfterNamed =
          await rpcAsSeedUser(_kPharmacistEmail, 'api_get_pharmacy_inbox');
      expect(_inboxHasId(inboxAfterNamed.body, namedOtherId), isFalse,
          reason: 'RX-03/D6-01: a NAMED script addressed to a DIFFERENT pharmacy is '
              'ABSENT from this non-targeted pharmacist''s inbox: ${inboxAfterNamed.body}');
      final namedDenied = await rpcAsSeedUser(
        _kPharmacistEmail,
        'api_get_pharmacy_prescription_detail',
        params: {'p_medication_request_id': namedOtherId},
      );
      expect(namedDenied.isSuccess, isFalse,
          reason: 'RX-03/D6-01: the non-targeted pharmacist is DENIED the named '
              'script''s detail (not_authorized, branch iii): $namedDenied');

      // ── 4. C2 / D6-39 direct-read DENY — a RAW PostgREST select of the drug-name
      //      column on an UNCLAIMED medication_requests row, as the pharmacist, returns
      //      0 rows. RLS is ROW-level and the base table has NO pharmacy SELECT branch
      //      (D6-39/M-016), so the row is entirely unreachable pre-claim — the drug name
      //      cannot leak even with a hand-crafted `select=`. ──
      final directRead = await _restAsUser(
        _kPharmacistEmail,
        'GET',
        'medication_requests?id=eq.$_kUnclaimedAmoxId&select=medication_code_display',
      );
      expect(directRead.body is List && (directRead.body as List).isEmpty, isTrue,
          reason: 'C2/D6-39: a direct SELECT medication_code_display on an UNCLAIMED '
              'script returns 0 rows to a pharmacy pre-claim (the base row carries no '
              'pharmacy SELECT branch — the mask holds by construction, M-016): '
              '${directRead.statusCode} ${directRead.body}');

      // ── 5. Claim → audited reveal (RX-03 / D6-28/29). Pre-claim: the detail is
      //      MASKED (claimable, NO drug). Claim it (the atomic first-writer-wins RPC).
      //      Post-claim: the SAME detail reveals the full drug name + dosage. ──
      final preClaim = await rpcAsSeedUser(
        _kPharmacistEmail,
        'api_get_pharmacy_prescription_detail',
        params: {'p_medication_request_id': _kUnclaimedCiproId},
      );
      expect(preClaim.isSuccess, isTrue, reason: 'pre-claim detail read: $preClaim');
      expect((preClaim.body as Map)['claimable'], true,
          reason: 'D6-28: the pre-claim detail is the CLAIMABLE masked branch');
      expect((preClaim.body as Map).containsKey('medication_code_display'), isFalse,
          reason: 'D6-28: the masked pre-claim projection carries NO drug name: '
              '${preClaim.body}');

      final claim = await rpcAsSeedUser(
        _kPharmacistEmail,
        'api_accept_medication_request',
        params: {'p_medication_request_id': _kUnclaimedCiproId},
      );
      expect((claim.body as Map)['claimed'], true,
          reason: 'RX-03/D6-01: the atomic claim RPC accepts the unclaimed script: $claim');

      final postClaim = await rpcAsSeedUser(
        _kPharmacistEmail,
        'api_get_pharmacy_prescription_detail',
        params: {'p_medication_request_id': _kUnclaimedCiproId},
      );
      expect((postClaim.body as Map)['accepted'], true,
          reason: 'D6-29: post-claim the detail is the accepted (holding) branch');
      expect(
          (postClaim.body as Map)['medication_code_display']
              .toString()
              .contains('Ciprofloxacin'),
          isTrue,
          reason: 'D6-29: the audited post-claim reveal returns the FULL drug name '
              '(masked → claim → un-masked): ${postClaim.body}');

      // The already-accepted simvastatin also reveals its drug (the accepted branch),
      // proving the reveal is not an artefact of THIS run's claim alone.
      final simvaDetail = await rpcAsSeedUser(
        _kPharmacistEmail,
        'api_get_pharmacy_prescription_detail',
        params: {'p_medication_request_id': _kAcceptedSimvaId},
      );
      expect(
          (simvaDetail.body as Map)['medication_code_display']
              .toString()
              .contains('Simvastatin'),
          isTrue,
          reason: 'D6-29: the seeded already-held script reveals its drug: $simvaDetail');

      // ── 6. RX-02 safety check on the HELD simvastatin script (D6-06/11/37/49/50).
      //      The pharmacy holds an ACCEPTED, active claim → the narrow read gate opens
      //      (record_access granted, basis = pharmacy_safety_claim). The compute fires
      //      the ONE curated `contraindicated` rule (simvastatin × the active seeded
      //      clarithromycin), EXCLUDES the vaulted rosuvastatin (D6-11), and reports the
      //      D6-37 coverage markers. ──
      final safety = await rpcAsSeedUser(
        _kPharmacistEmail,
        'api_check_medication_safety',
        params: {'p_medication_request_id': _kAcceptedSimvaId},
      );
      expect(safety.isSuccess, isTrue, reason: 'RX-02 safety check: $safety');
      final safetyBody = safety.body as Map;
      expect(_findingsHaveTier(safetyBody['findings'], 'contraindicated'), isTrue,
          reason: 'RX-02/D6-41: the held simvastatin × active clarithromycin fires the '
              'ONE curated CONTRAINDICATED finding (the hard-stop): ${safetyBody['findings']}');
      final coverage = safetyBody['coverage'] as Map;
      expect(coverage['record_access'], 'granted',
          reason: 'D6-49: a pharmacy holding an ACCEPTED active claim reads the '
              'patient''s active meds for the safety compute: $coverage');
      expect(coverage['record_access_basis'], 'pharmacy_safety_claim',
          reason: 'D6-49: the audited authority basis is the narrow claim-bounded read');
      expect(coverage['allergy_access'], 'granted',
          reason: 'D6-50: the narrow read extends to active allergies: $coverage');
      expect((coverage['excluded_vault'] as num) >= 1, isTrue,
          reason: 'D6-11/D6-37: the VAULTED rosuvastatin is excluded from the safety '
              'union AND counted in coverage (reduced coverage, never a silent gap): $coverage');

      // ── 7. Dispense loop (RX-04). Create a fresh CLEAN dispensable script (2nd actor:
      //      the doctor), claim it, preview the safety, then dispense PARTIALLY. ──
      final freshId = await _createPrescription(
        display: 'Metformin 500mg [$_kDispenseToken]',
        system: _kFormularySystem,
        code: _kMetforminCode,
        dispenseQuantity: 30,
        refillsAllowed: 1,
        visibilityScope: 'global',
      );
      final freshClaim = await rpcAsSeedUser(
        _kPharmacistEmail,
        'api_accept_medication_request',
        params: {'p_medication_request_id': freshId},
      );
      expect((freshClaim.body as Map)['claimed'], true,
          reason: 'the fresh clean script is claimed by the dev pharmacy: $freshClaim');

      // Preview the safety as the holding pharmacy (D6-49 record_access granted). The
      // clean drug carries NO contraindicated; any Major is acked dynamically so the
      // leg survives a curated-set change (M-004: the drug choice is a hypothesis).
      final preview = await rpcAsSeedUser(
        _kPharmacistEmail,
        'api_check_medication_safety',
        params: {'p_medication_request_id': freshId},
      );
      expect(preview.isSuccess, isTrue, reason: 'dispense-preview safety: $preview');
      final previewBody = preview.body as Map;
      expect((previewBody['coverage'] as Map)['record_access'], 'granted',
          reason: 'the holding pharmacy''s dispense preview reads the med union (D6-49)');
      expect(_findingsHaveTier(previewBody['findings'], 'contraindicated'), isFalse,
          reason: 'the clean dispensable drug produces NO contraindicated finding '
              '(only a non-gating moderate duplicate is expected): ${previewBody['findings']}');
      final acks = _majorAcks(previewBody['findings']);
      final expectedDigest = previewBody['result_digest'];

      // C1 / D6-38 direct-DML DENY — a RAW PostgREST INSERT on medication_dispenses, as
      // a fully-privileged pharmacist, is REFUSED: …0109 revoked INSERT from
      // authenticated and dropped the client write policies, so a dispense row can ONLY
      // be born through the SECURITY DEFINER api_dispense_medication. (The exact 42501 +
      // the RLS-bypassed state proof are pgTAP-exhaustive in dispense_write_boundary_test.)
      final directInsert = await _restAsUser(
        _kPharmacistEmail,
        'POST',
        'medication_dispenses',
        body: {
          'medication_request_id': freshId,
          'organization_id': _kDevPharmacyId,
          'status': 'completed',
          'quantity_value': 10,
          'quantity_unit': 'tablet',
        },
      );
      expect(directInsert.statusCode >= 400, isTrue,
          reason: 'C1/D6-38: a direct client INSERT on medication_dispenses is REFUSED '
              '(writes are RPC-only, …0109) — the ONLY door is api_dispense_medication: '
              '${directInsert.statusCode} ${directInsert.body}');

      // Partial dispense: 10 of 30 tablets. Server-verified re-auth (C10/AUTH-07).
      final dispenseParams = <String, dynamic>{
        'p_medication_request_id': freshId,
        'p_quantity_value': 10,
        'p_quantity_unit': 'tablet',
        'p_expected_result_digest': expectedDigest,
        'p_stepup_password': kSeedAccountPassword,
      };
      if (acks.isNotEmpty) {
        dispenseParams['p_interaction_ack'] = acks;
      }
      final dispense = await rpcAsSeedUser(
        _kPharmacistEmail,
        'api_dispense_medication',
        params: dispenseParams,
      );
      expect(dispense.isSuccess, isTrue,
          reason: 'RX-04/AUTH-07: api_dispense_medication succeeds with the '
              'server-verified step-up: $dispense');
      final dispenseBody = dispense.body as Map;
      expect(dispenseBody['dispensed'], true,
          reason: 'RX-04: the dispense record is written: $dispenseBody');
      expect(dispenseBody['fill_complete'], false,
          reason: 'D6-12: a PARTIAL fill (10 of 30) does not complete the fill episode');
      expect(dispenseBody['prescription_status'], 'active',
          reason: 'D6-12/D6-16: a partial fill leaves the prescription OPEN (active)');
      expect(dispenseBody['recipients'], 2,
          reason: 'D6-19: the fan-out writes EXACTLY two rows (patient + prescriber)');
      final dispenseId = dispenseBody['dispense_id'] as String;

      // Server-verify the dispense row landed (raw service-role read — not widget
      // presence). It is a real `completed` row for THIS script.
      final dispenseRows = await _serviceRoleGetList(
          'medication_dispenses?id=eq.$dispenseId&select=status,quantity_value');
      expect(dispenseRows, isNotEmpty,
          reason: 'the dispense row is readable via the service-role channel');
      expect((dispenseRows.first as Map)['status'], 'completed',
          reason: 'RX-04: the dispense landed as a completed record');

      // ── 8. Fan-out (D6-19/D6-20) — patient + prescriber each get ONE row, NO drug
      //      name (the drug reveals the condition; a notification lands on a lock screen).
      final patientNotifs =
          await rpcAsSeedUser(_kPatientEmail, 'api_list_my_notifications');
      expect(_hasDispenseNotification(patientNotifs.body, dispenseId), isTrue,
          reason: 'D6-19: the PATIENT is notified of the dispense: ${patientNotifs.body}');
      expect(_dispenseNotificationLeaksDrug(patientNotifs.body, dispenseId), isFalse,
          reason: 'D6-20: the patient notification carries NO drug name: ${patientNotifs.body}');
      final doctorNotifs =
          await rpcAsSeedUser(_kDoctorEmail, 'api_list_my_notifications');
      expect(_hasDispenseNotification(doctorNotifs.body, dispenseId), isTrue,
          reason: 'D6-19: the PRESCRIBER is notified of the dispense: ${doctorNotifs.body}');
      expect(_dispenseNotificationLeaksDrug(doctorNotifs.body, dispenseId), isFalse,
          reason: 'D6-20: the prescriber notification carries NO drug name: ${doctorNotifs.body}');

      // ── 9. Record reflection (RX-04 SC3 / D6-21) — the partial dispense AUTO-FLOWS
      //      into the patient's own timeline (a partial fill surfaces immediately,
      //      because the branch reads the DISPENSE, not the script's status).
      final timeline = await rpcAsSeedUser(
        _kPatientEmail,
        'api_get_my_timeline',
        params: {
          'p_types': ['medication_dispense'],
        },
      );
      expect(_timelineHasResource(timeline.body, dispenseId), isTrue,
          reason: 'RX-04 SC3/D6-21: the partial dispense auto-flowed into the patient '
              'timeline: ${timeline.body}');

      // ── 10. Correction (D6-17) — a SOFT-flip to entered-in-error, never a DELETE.
      final correction = await rpcAsSeedUser(
        _kPharmacistEmail,
        'api_mark_dispense_entered_in_error',
        params: {
          'p_dispense_id': dispenseId,
          'p_reason': 'E2E correction — wrong quantity keyed; re-dispensing.',
        },
      );
      expect((correction.body as Map)['changed'], true,
          reason: 'D6-17: the correction soft-flips the dispense: $correction');
      expect((correction.body as Map)['status'], 'entered-in-error',
          reason: 'D6-17: the correction is a soft status flip (never DELETE): $correction');

      // ── MANUAL-ONLY (Task 2, 06-VALIDATION § Manual-Only): the realtime LIVE-PUSH of
      //    a second-actor prescription into the inbox UI, and every on-device tap path
      //    (the tiered RX-02 panel: contraindicated hard-stop / Major coded picker /
      //    Moderate render-no-gate / all-clear / coverage warning / fail-closed +
      //    Retry / partial-fill / open-ended counter / re-auth submit / decline-hold),
      //    in BOTH light AND dark. Not deterministically assertable under flutter_test's
      //    pump clock vs real WebSocket I/O + data-gated UI branches (M-007/M-029) — the
      //    founder drives them on the emulator, server-verifying each write via MCP.
    },
  );
}

// ════════════════════════════════════════════════════════════════════════════════
// Second-actor + service-role helpers.
// ════════════════════════════════════════════════════════════════════════════════

/// Creates a fresh `type='pharmacy'` facility (…fc) via the LOCAL service_role channel
/// so a NAMED script has a REAL, ACTIVE pharmacy to address that the seeded pharmacist
/// is NOT a member of (facilities.status DEFAULTs to 'active' — …0019). Idempotent
/// (`Prefer: resolution=merge-duplicates`), so a re-run without a reset is harmless.
Future<void> _createOtherPharmacyFacility() async {
  final client = HttpClient();
  try {
    final req = await client
        .postUrl(Uri.parse('$kLocalSupabaseUrl/rest/v1/facilities'));
    req.headers.set('Content-Type', 'application/json');
    req.headers.set('apikey', kLocalServiceRoleKey);
    req.headers.set('Authorization', 'Bearer $kLocalServiceRoleKey');
    req.headers.set('Prefer', 'resolution=merge-duplicates');
    req.write(jsonEncode({
      'id': _kOtherPharmacyId,
      'name': 'E2E Other Pharmacy',
      'type': 'pharmacy',
    }));
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 300) {
      throw StateError(
        '_createOtherPharmacyFacility: POST facilities failed (${res.statusCode}): '
        '$body — is the local stack running with a fresh seed.sql applied?',
      );
    }
  } finally {
    client.close(force: true);
  }
}

/// Authors ONE prescription as the seeded DOCTOR (a second actor) via the REAL
/// `api_create_medication_request` on the seeded in-progress encounter, and returns the
/// new script id. Always passes the D6-01 targeting args (`p_visibility_scope` +
/// `p_target_pharmacy_ids` + `p_priority`) so PostgREST resolves the …0100 overload
/// UNAMBIGUOUSLY — the Phase-4 …0062 overload lacks those params, so a call carrying
/// them cannot match it (the M9/42725 "function is not unique" trap, avoided exactly as
/// the labs `_createLabOrder` does for api_create_service_request).
Future<String> _createPrescription({
  required String display,
  required String system,
  required String code,
  String visibilityScope = 'global',
  List<String>? targetPharmacyIds,
  num dispenseQuantity = 14,
  int refillsAllowed = 0,
}) async {
  final res = await rpcAsSeedUser(
    _kDoctorEmail,
    'api_create_medication_request',
    params: {
      'p_encounter_id': _kInProgressEncounterId,
      'p_system': system,
      'p_code': code,
      'p_display': display,
      'p_dose_quantity': 500,
      'p_dose_unit': 'mg',
      'p_route': 'oral',
      'p_frequency': 'BD',
      'p_duration_days': 7,
      'p_dispense_quantity': dispenseQuantity,
      'p_refills_allowed': refillsAllowed,
      'p_instructions': 'E2E pharmacy-vertical script. Take as directed.',
      // The …0100-only targeting args disambiguate the overload:
      'p_visibility_scope': visibilityScope,
      'p_target_pharmacy_ids': targetPharmacyIds,
      'p_priority': 'routine',
    },
  );
  expect(res.isSuccess, isTrue,
      reason: 'the doctor authors a prescription via the real '
          'api_create_medication_request (second-actor create): $res');
  expect(res.body, isA<String>(),
      reason: 'api_create_medication_request RETURNS the new script uuid');
  return res.body as String;
}

// ════════════════════════════════════════════════════════════════════════════════
// Raw REST helpers.
// ════════════════════════════════════════════════════════════════════════════════

/// A raw REST response as a scoped seed USER (not service_role): the status code + the
/// decoded body. Used for the C2 direct-READ DENY and the C1 direct-INSERT DENY, where
/// the PROPERTY under test is exactly what the user's own RLS/grant permits.
class _RestResult {
  const _RestResult({required this.statusCode, required this.body});
  final int statusCode;
  final dynamic body;
}

/// Performs a raw PostgREST call ([method] GET/POST) against `/rest/v1/[pathAndQuery]`
/// as the REAL, RLS-bound session of the seed account [email]: password-grants to obtain
/// that USER's access token (aal1 is sufficient for PostgREST), then issues the request
/// with `Authorization: Bearer <user JWT>`. A non-2xx is RETURNED (never thrown) so a
/// DENY is an assertable outcome — the whole point of the C1/C2 boundary probes.
Future<_RestResult> _restAsUser(
  String email,
  String method,
  String pathAndQuery, {
  Map<String, dynamic>? body,
}) async {
  final client = HttpClient();
  try {
    // 1. Password grant → the seed USER's own JWT.
    final tokenReq = await client.postUrl(
      Uri.parse('$kLocalSupabaseUrl/auth/v1/token?grant_type=password'),
    );
    tokenReq.headers.set('Content-Type', 'application/json');
    tokenReq.headers.set('apikey', kLocalServiceRoleKey);
    tokenReq.write(jsonEncode({'email': email, 'password': kSeedAccountPassword}));
    final tokenRes = await tokenReq.close();
    final tokenBody = await tokenRes.transform(utf8.decoder).join();
    if (tokenRes.statusCode >= 300) {
      throw StateError(
        '_restAsUser: password grant failed for $email (${tokenRes.statusCode}): '
        '$tokenBody — is the local stack running with a fresh seed.sql applied?',
      );
    }
    final accessToken =
        (jsonDecode(tokenBody) as Map<String, dynamic>)['access_token'] as String?;
    if (accessToken == null || accessToken.isEmpty) {
      throw StateError('_restAsUser: no access_token for $email');
    }

    // 2. The REST call as that user. A 4xx here (e.g. 401/403 permission denied) IS an
    //    assertable outcome — return it, never throw.
    final uri = Uri.parse('$kLocalSupabaseUrl/rest/v1/$pathAndQuery');
    final req = method == 'POST'
        ? await client.postUrl(uri)
        : await client.getUrl(uri);
    req.headers.set('Content-Type', 'application/json');
    req.headers.set('apikey', kLocalServiceRoleKey);
    req.headers.set('Authorization', 'Bearer $accessToken');
    if (body != null) {
      req.write(jsonEncode(body));
    }
    final res = await req.close();
    final resBody = await res.transform(utf8.decoder).join();
    dynamic decoded;
    if (resBody.isEmpty) {
      decoded = null;
    } else {
      try {
        decoded = jsonDecode(resBody);
      } on FormatException {
        decoded = resBody;
      }
    }
    return _RestResult(statusCode: res.statusCode, body: decoded);
  } finally {
    client.close(force: true);
  }
}

/// A raw GET over the LOCAL `service_role` PostgREST channel (RLS-bypassing) — the
/// template is `ConsentRequestSeed._getList` in the harness. Used to assert a
/// server-side fact (the dispense row landed) without borrowing the app's session.
Future<List<dynamic>> _serviceRoleGetList(String pathAndQuery) async {
  final client = HttpClient();
  try {
    final req =
        await client.getUrl(Uri.parse('$kLocalSupabaseUrl/rest/v1/$pathAndQuery'));
    req.headers.set('apikey', kLocalServiceRoleKey);
    req.headers.set('Authorization', 'Bearer $kLocalServiceRoleKey');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 300) {
      throw StateError(
        'serviceRoleGet: GET $pathAndQuery failed (${res.statusCode}): $body — is the '
        'local stack running with a fresh seed.sql applied?',
      );
    }
    if (body.isEmpty) return const [];
    return jsonDecode(body) as List<dynamic>;
  } finally {
    client.close(force: true);
  }
}

// ════════════════════════════════════════════════════════════════════════════════
// Pure assertion helpers over the RPC jsonb payloads.
// ════════════════════════════════════════════════════════════════════════════════

/// True iff [inbox] (an `api_get_pharmacy_inbox` jsonb array) carries a row whose
/// `id` (the medication_request_id) equals [scriptId].
bool _inboxHasId(dynamic inbox, String scriptId) {
  if (inbox is! List) return false;
  return inbox.whereType<Map>().any((r) => r['id'] == scriptId);
}

/// True iff [findings] (an `api_check_medication_safety` findings array) carries any
/// finding at [tier].
bool _findingsHaveTier(dynamic findings, String tier) {
  if (findings is! List) return false;
  return findings.whereType<Map>().any((f) => f['tier'] == tier);
}

/// Builds the D6-44 ack list for every CURRENT `major` finding: [{finding_id,
/// coded_reason}]. The server accepts any non-blank coded_reason (…0105 checks only
/// `btrim(coded_reason) <> ''`), so a fixed reason string satisfies the Major gate for
/// the exact recomputed finding_id — the dispense re-runs the identical compute, so the
/// finding_ids match. Returns [] when there is no Major (the expected clean case).
List<Map<String, String>> _majorAcks(dynamic findings) {
  if (findings is! List) return const [];
  return findings
      .whereType<Map>()
      .where((f) => f['tier'] == 'major' && f['finding_id'] != null)
      .map((f) => {
            'finding_id': f['finding_id'].toString(),
            'coded_reason': 'e2e_clinically_appropriate',
          })
      .toList();
}

/// True iff [notifications] (an `api_list_my_notifications` array) carries a
/// dispense notification for [dispenseId] (kind `prescription_dispensed`).
bool _hasDispenseNotification(dynamic notifications, String dispenseId) {
  if (notifications is! List) return false;
  return notifications.whereType<Map>().any((n) =>
      n['resource_id'] == dispenseId && n['kind'] == 'prescription_dispensed');
}

/// True iff the dispense notification for [dispenseId] LEAKS the drug — i.e. its title
/// contains the drug display token (D6-20 says it must not: the drug reveals the
/// condition, and a notification lands on a lock screen).
bool _dispenseNotificationLeaksDrug(dynamic notifications, String dispenseId) {
  if (notifications is! List) return false;
  return notifications.whereType<Map>().any((n) {
    if (n['resource_id'] != dispenseId) return false;
    final title = (n['title']?.toString() ?? '').toLowerCase();
    return title.contains(_kDispenseToken.toLowerCase()) ||
        title.contains('metformin');
  });
}

/// True iff [timeline] (an `api_get_my_timeline` array) carries an entry for the
/// dispensed [dispenseId] (`entry_type` == medication_dispense).
bool _timelineHasResource(dynamic timeline, String dispenseId) {
  if (timeline is! List) return false;
  return timeline.whereType<Map>().any((e) => e['resource_id'] == dispenseId);
}

/// A bounded settle helper mirroring the harness's own perpetual-animation tolerance:
/// a short fixed pump sequence + a final `pumpAndSettle` allowed to time out (a
/// glass-header glow / a loading spinner / the realtime socket can animate
/// indefinitely, so a bare `pumpAndSettle` would throw). Same rationale as the Phase-5
/// lab-loop E2E `_settle`.
Future<void> _settle(PatrolIntegrationTester $) async {
  for (var i = 0; i < 6; i++) {
    await $.pump(const Duration(milliseconds: 400));
  }
  try {
    await $.pumpAndSettle(timeout: const Duration(seconds: 5));
  } catch (_) {
    // Expected against a perpetually-animating widget — a broad catch is intentional
    // and safe; the only failure mode here is "still animating", never a real crash.
  }
}
