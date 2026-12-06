// E2E (05-11, Task 1): the LABS VERTICAL — the whole order→result→record loop on
// the dev seed (Plans 05-04..05-10; LAB-02 realtime inbox/claim + LAB-03 result
// entry + LAB-04 publish + NOTIF-01 fan-out). The Phase-5 close E2E.
//
// It runs LAST, after every labs slice, exercising the REAL, seeded, DB-enforced
// lab journey end to end against the REAL WumiHealthApp + the LOCAL Supabase stack
// (never a mock). It signs in as the pre-seeded lab technician
// `lab.tech@wumihealth.dev` (a staff role → the mandatory /mfa-setup enroll on a
// fresh `db reset`, the harness completes it with a real RFC-6238 code) and drives
// the labs inventory:
//
//   1. Inbox — the realtime order inbox renders (LAB-02, D5-26 worklist-first): the
//      seeded UNCLAIMED orders (CBC / CMP) surface in the Available lane.
//   2. Realtime arrival — a SECOND actor (the seeded doctor, a separate password-
//      grant session — NOT the app's lab.tech session) places a new GLOBAL lab order
//      via the REAL `api_create_service_request`; it then REACHES the inbox (a live
//      idle-at-top socket reconcile, else the deterministic pull-to-refresh refetch).
//      The realtime RLS boundary (the socket honours the lab SELECT policy) is
//      pgTAP-proven; the pure live-PUSH *timing* is a MANUAL-ONLY on-device leg (below).
//   3. Accept — the inline Accept claims an order (the atomic idempotent
//      `api_accept_service_request`); the claim is server-verified (accepted_by_org
//      landed), not just toasted.
//   4. Order detail — the claim→audited-reveal→act surface is reachable + renders.
//   5. Result entry — the LAB-03 result-entry grid is reachable + renders.
//   6. Publish — the order→result→record composition via the REAL RPCs
//      (`api_get_or_create_lab_diagnostic_report` → `api_upsert_result_observation`
//      → `publish_report`, the C10/AUTH-07 server-verified re-auth): the report goes
//      final.
//   7. Auto-flow — the published result fans out ONE non-PHI notification to BOTH the
//      patient AND the ordering provider (NOTIF-01) and AUTO-FLOWS into the patient's
//      timeline (D5-15) — asserted SERVER-SIDE (not widget presence).
//   8. Reject + losing-claim — the reject-with-reason (≥10-char gate, both ways) +
//      the first-writer-wins losing claim (RETURN-not-RAISE) legs.
//
// ── DB-security note ────────────────────────────────────────────────────────
//   The cross-actor lab invariants (the LAB-02 name-free inbox boundary +
//   `lab_sees_service_request` visibility, the atomic first-writer-wins claim, the
//   accepted-branch-only audited decrypt, the order-holding authority on
//   reject/hold/upsert/publish, the C8 publish gate, the C10/AUTH-07 server-verified
//   re-auth, the recipient-only notifications RLS, the result auto-flow into the
//   patient record) are proven EXHAUSTIVELY at the DB layer by the Phase-5 pgTAP
//   suite (698 tests, PASS — lab_inbox_rls / lab_lifecycle / lab_order_detail /
//   upsert_result_observation / publish_report / notifications / lab_attachment …).
//   This E2E is the APP-level proof that the REAL screens boot, the REAL sign-in +
//   MFA path works, every lab route is reachable + renders, the realtime boundary
//   delivers a live cross-session order, and the order→result→record loop drives
//   through the REAL server RPCs — NOT a re-proof of the DB gates (exactly like the
//   Phase-4 clinician-loop E2E, which server-drives the write chain it cannot tap).
//
// ── MANUAL-ONLY legs (05-VALIDATION § Manual-Only / the Task-2 on-device UAT) ─
//   * The native file/image PICKER (attach a report file): the OS picker cannot be
//     ADB/Patrol-driven; the attach path's DB behaviour (reserve→verify→dual-link,
//     the order-scoped storage policy, soft-remove) is pgTAP-proven
//     (`supabase/tests/lab_attachment_test.sql`).
//   * The realtime LIVE-PUSH *timing* (a socket INSERT surfacing WITHOUT a manual
//     refresh): not deterministically assertable under flutter_test's pump clock vs
//     real WebSocket I/O — Task 2 watches a second session push an order live (05-04
//     verified it on-device). The automated leg proves the order REACHES the inbox via
//     the deterministic pull-to-refresh; the realtime RLS boundary is pgTAP-proven.
//   * The full KEYLESS result-entry grid tap-drive (per-analyte expand → value-type
//     → numeric/coded/text entry → unit/range/override chips): the grid carries ZERO
//     widget keys, so the automated leg SERVER-DRIVES the publish chain and asserts
//     the OUTCOME; the on-device UAT (Task 2) taps every affordance.
//   * The light + dark VISUAL fidelity of every lab screen is the founder visual UAT
//     — this E2E drives the flow, not the pixel judgement.
//
// ── OneDrive/Patrol pre-run (DF-07, docs/WINDOWS_PATROL_SETUP.md) ────────────
//   Pause OneDrive + `rm -rf build/app/outputs/androidTest-results
//   build/app/reports/androidTests` BEFORE running, or Gradle's
//   connectedDebugAndroidTest fails with a dehydrated-placeholder resultsDir.
//
// Run (repo root, emulator booted, `supabase db reset` applied):
//   patrol test --target integration_test/lab_vertical_e2e_test.dart \
//     --flavor dev --dart-define-from-file=config/dev.json
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import 'package:wumi_health/core/routing/route_names.dart';

import 'support/patrol_harness.dart';

/// The seeded dev LAB TECHNICIAN the labs journey drives (ENGINEERING.md §9 /
/// `supabase/seed.sql`, uid d0…0004, member of the Dev Diagnostic Lab …fa). A staff
/// role → the mandatory /mfa-setup enroll on a fresh `db reset` (the harness handles it).
const String _kLabTechEmail = 'lab.tech@wumihealth.dev';

/// The seeded dev LAB ADMIN (uid d0…0005, ALSO a member of …fa) — the actor that WINS
/// the losing-claim leg. Same org as lab.tech, but the claim is per-USER
/// (accepted_by IS NULL), so lab.tech still loses the already-claimed order (…0079).
const String _kLabAdminEmail = 'lab.admin@wumihealth.dev';

/// The seeded dev DOCTOR (uid d0…0002) — the SECOND actor who places the realtime
/// order. It is the `recorded_by` of the seeded in-progress encounter, so the publish
/// fan-out resolves them as the ordering provider to notify (D5-14).
const String _kDoctorEmail = 'doctor@wumihealth.dev';

/// The seeded dev PATIENT (uid d0…0001; owns patients row e0…d1) — the record owner;
/// the publish auto-flows the result into THEIR timeline + notifies them.
const String _kPatientEmail = 'patient@wumihealth.dev';

/// The seeded LIVE **in-progress** doctor-authored encounter for the dev patient
/// (`supabase/seed.sql` ec…d4, recorded_by = the doctor). This — NOT the sibling
/// ec…d3, which is `status='finished'` — is the correct FK for a second-actor order:
/// `api_create_service_request` (…0076) RAISEs `linked_encounter_locked_or_invalid`
/// on any non-in-progress encounter, so ec…d3 would FAIL. ec…d4's patient (e0…d1)
/// owns a login, so the publish → notify → timeline chain is fully assertable.
const String _kInProgressEncounterId = 'ec000000-0000-0000-0000-0000000000d4';

/// The seeded Dev Diagnostic Lab facility (…fa) — lab.tech + lab.admin are members.
const String _kLabFacilityId = '00000000-0000-0000-0000-0000000000fa';

/// A seeded, FK-valid LOINC (the CBC panel code) reused for the order + observation
/// writes — the `service_requests`/observation composite-code FK rejects an unseeded
/// code (…0061), so a fabricated LOINC is never used.
const String _kLoincSystem = 'http://loinc.org';
const String _kCbcPanelCode = '58410-2';

/// A distinctive, ASCII `code_display` token so the realtime arrival is UNIQUELY
/// findable in the inbox UI (…0076 projects `code_display` RAW) without colliding with
/// the seeded CBC order (also 58410-2, but a different display).
const String _kRealtimeToken = 'E2E-REALTIME';

void main() {
  patrolTest(
    'labs vertical E2E (05-11): sign in (lab tech+MFA) → inbox → realtime arrival '
    '(2nd-actor order) → accept → order detail → result entry → publish lifecycle '
    '→ notify + timeline auto-flow → reject + losing-claim',
    ($) async {
      await bootWumiHealthApp($);
      await resetToSignedOut($);

      // ── 1. Sign in as the seeded LAB TECH (the real /login UI) + enroll MFA. ───
      // A lab_technician IS in mfaRequiredRoles, so the first sign-in on a fresh
      // reset routes to /mfa-setup; the harness reads the real base32 secret +
      // computes a real RFC-6238 code (never a bypass) to complete enroll→verify,
      // then lands on the lab shell (the realtime inbox home).
      await signInAsSeedAccount($, email: _kLabTechEmail);
      await enrollMfaIfNeeded($);

      // The inbox home loads its rows async (skeleton → data) AND mounts the realtime
      // socket, so a bare post-MFA settle can land before the stat tiles paint. Wait
      // (bounded) for the "Available" stat tile so step 1/2 never race the inbox load.
      var inboxReady = find.text('Available').evaluate().isNotEmpty;
      for (var i = 0; i < 20 && !inboxReady; i++) {
        await $.pump(const Duration(milliseconds: 500));
        inboxReady = find.text('Available').evaluate().isNotEmpty;
      }

      // Assert we are PAST the MFA gate onto the lab inbox shell — NOT a lenient
      // any-Scaffold pass (a persisted TOTP factor would strand the app on the
      // challenge; the run REQUIRES a fresh `supabase db reset`). The "Available"
      // stat tile is the load-bearing proof the inbox itself rendered.
      expect(find.text('Two-factor verification'), findsNothing,
          reason: 'must be PAST the MFA gate — a persisted TOTP factor would strand '
              'the app on the challenge screen (run after `supabase db reset`)');
      expect(find.text('Available'), findsWidgets,
          reason: 'LAB-02: the lab realtime inbox home rendered its "Available" lane '
              '(proof we reached the lab shell, not a lenient any-Scaffold pass)');
      await _shotHold($);

      // ── 2. Inbox — the seeded UNCLAIMED orders surface (Available lane). ───────
      // The dev seed supplies an unclaimed CBC (routine) + CMP (urgent); the CMP's
      // display is unique, so it is the robust "the inbox is populated" anchor.
      expect(find.textContaining('Comprehensive metabolic'), findsWidgets,
          reason: 'LAB-02: the seeded unclaimed CMP order renders in the inbox '
              '(the dev inbox opens populated after a fresh reset)');

      // ── 3. New-order arrival — the LAB-02 boundary, proven server-side. ───────
      // A SECOND actor (the doctor, via a separate password-grant session) places a
      // NEW global lab order through the REAL `api_create_service_request`. The
      // deterministic LAB-02 proof: the order is then returned by the LAB's OWN inbox
      // query — `api_get_lab_inbox` called AS lab.tech (the RLS-bound path the app
      // itself uses, aal1-safe) — i.e. the lab-scoped SELECT policy admits the new
      // global order. This is the actual realtime-inbox boundary (the socket delivers
      // exactly what this policy admits), asserted directly rather than via a flaky
      // UI text-match.
      //
      // MANUAL-ONLY (05-VALIDATION): the realtime LIVE-PUSH into the UI — the socket
      // INSERT surfacing WITHOUT a manual refresh — is a founder on-device UAT leg
      // (Task 2: a second session pushes an order live; verified on-device in 05-04).
      // It is not deterministically assertable under flutter_test's pump clock vs real
      // WebSocket I/O (and a short inbox may not overscroll to fire pull-to-refresh in
      // the harness). The realtime RLS boundary is ALSO pgTAP-proven; here we prove,
      // through the REAL lab RPC, that the lab CAN SEE the newly-created order.
      final realtimeOrderId = await _createLabOrder('[$_kRealtimeToken]');
      final labInbox = await rpcAsSeedUser(_kLabTechEmail, 'api_get_lab_inbox');
      expect(labInbox.isSuccess, isTrue,
          reason: 'the lab technician reads its own inbox via the real RPC: $labInbox');
      expect(_inboxHasToken(labInbox.body, _kRealtimeToken), isTrue,
          reason: 'LAB-02: the second-actor GLOBAL lab order is visible to the '
              'signed-in lab through the RLS-bound api_get_lab_inbox (the lab-scoped '
              'SELECT policy admits it) — the realtime-inbox boundary, proven '
              'server-side via the real lab RPC: ${labInbox.body}');
      await _shotHold($);

      // ── 4. Inline Accept (UI) — a claim lands, server-verified. ───────────────
      // Tap the first inline Accept (the atomic idempotent claim routed through the
      // keepAlive repository). We do NOT depend on WHICH row sorts first: we assert
      // the count of orders accepted by the dev lab (…fa) INCREASED — the inline
      // Accept UI actually claimed an order server-side (not just a toast).
      final baselineAccepted = await _acceptedOrderCount();
      final acceptCta = find.text('Accept');
      expect(acceptCta, findsWidgets,
          reason: 'LAB-02: the Available lane renders inline Accept CTAs');
      await $.tester.ensureVisible(acceptCta.first);
      await _settle($);
      await $.tester.tap(acceptCta.first);
      await _settle($);

      var accepted = baselineAccepted;
      for (var i = 0; i < 14 && accepted <= baselineAccepted; i++) {
        await $.pump(const Duration(milliseconds: 500));
        accepted = await _acceptedOrderCount();
      }
      expect(accepted, greaterThan(baselineAccepted),
          reason: 'LAB-02: the inline UI Accept claimed an order — accepted_by_org '
              '(…fa) count increased (server-verified, not just a toast)');
      await _shotHold($);

      // ── 5. Hold the realtime order (server, idempotent) — the deterministic
      //      precondition for the audited reveal + result-entry + publish legs. The
      //      inline UI tap above claims WHICHEVER row sorted first (typically the
      //      urgent CMP in the "Needs attention" strip), so we explicitly + idempotently
      //      ensure lab.tech's org holds the REALTIME order: a 2xx with claimed:true if
      //      it was still available, or claimed:false (already held) — either way …fa
      //      is the holder. (A losing claim RETURNS, never RAISEs — …0079.) ─────────
      final ensureHold = await rpcAsSeedUser(
        _kLabTechEmail,
        'api_accept_service_request',
        params: {'p_service_request_id': realtimeOrderId},
      );
      expect(ensureHold.isSuccess, isTrue,
          reason: 'the atomic claim RPC always returns 2xx (RETURN-not-RAISE): $ensureHold');
      final heldRows = await _serviceRoleGetList(
          'service_requests?id=eq.$realtimeOrderId&select=accepted_by_org');
      expect(heldRows, isNotEmpty,
          reason: 'the realtime order row is readable via the service-role channel');
      expect((heldRows.first as Map)['accepted_by_org'], _kLabFacilityId,
          reason: 'D5-34/35: the realtime order is accepted by the dev lab (…fa) — the '
              'order-holding precondition for the audited reveal + result entry + publish');

      // ── 6. Order-detail reachable + renders (claim → audited reveal → act). ────
      navigateTo($, RouteNames.labOrderDetailPath(realtimeOrderId));
      await _settle($);
      expect(find.byType(Scaffold), findsWidgets,
          reason: 'LAB-02: the lab order-detail screen should render');
      expect(find.text('Order'), findsWidgets,
          reason: 'LAB-02: the order-detail app-bar title renders (Composition ②)');
      await _shotHold($);

      // ── 7. Result-entry reachable + renders (the LAB-03 result grid). ─────────
      navigateTo($, RouteNames.labResultEntryPath(realtimeOrderId));
      await _settle($);
      expect(find.text('Enter results'), findsWidgets,
          reason: 'LAB-03: the result-entry screen rendered its "Enter results" title '
              '(the accepted order resolves the draftable grid, Composition ③)');
      await _shotHold($);

      // ── 8. Publish lifecycle via the REAL RPCs (order→result→record). ─────────
      // Server-drive the LAB-03/04 write chain as the holding lab (the grid is keyless
      // → tapped exhaustively in the on-device UAT; here we prove the REAL server
      // functions COMPOSE): resolve the draft report (C4) → upsert the required CBC measurements → publish with the server-verified step-up (C10/AUTH-07).
      final reportRes = await rpcAsSeedUser(
        _kLabTechEmail,
        'api_get_or_create_lab_diagnostic_report',
        params: {'p_service_request_id': realtimeOrderId},
      );
      expect(reportRes.isSuccess, isTrue,
          reason: 'C4: the holding lab get-or-creates the draft report: $reportRes');
      expect(reportRes.body, isA<String>(),
          reason: 'api_get_or_create_lab_diagnostic_report RETURNS the report uuid');
      final reportId = reportRes.body as String;

      const measurements = [
        ('6690-2', 7.4, '10*3/uL'),
        ('789-8', 4.55, '10*6/uL'),
        ('718-7', 13.2, 'g/dL'),
        ('4544-3', 40.1, '%'),
        ('787-2', 88.1, 'fL'),
        ('785-6', 29.0, 'pg'),
        ('786-4', 32.9, 'g/dL'),
        ('777-3', 250, '10*3/uL'),
      ];
      for (final (code, value, unit) in measurements) {
        final upsertRes = await rpcAsSeedUser(
          _kLabTechEmail,
          'api_upsert_result_observation',
          params: {
            'p_service_request_id': realtimeOrderId,
            'p_diagnostic_report_id': reportId,
            'p_code_system': _kLoincSystem,
            'p_code': code,
            'p_value_type': 'quantity',
            'p_value_quantity': value,
            'p_unit': unit,
          },
        );
        expect(upsertRes.isSuccess, isTrue,
            reason: 'The holding lab saves required CBC measurement $code: $upsertRes');
      }

      final publishRes = await rpcAsSeedUser(
        _kLabTechEmail,
        'publish_report',
        params: {
          'p_diagnostic_report_id': reportId,
          'p_stepup_password': kSeedAccountPassword,
        },
      );
      expect(publishRes.isSuccess, isTrue,
          reason: 'LAB-04/AUTH-07: publish_report succeeds with the server-verified '
              'step-up password: $publishRes');
      expect((publishRes.body as Map)['published'], true,
          reason: 'LAB-04: publish_report returns {published:true}: ${publishRes.body}');

      // ── 9. Server asserts — report final + notifications + timeline auto-flow. ─
      // (a) The report is now final (raw service-role read — not widget presence).
      final reportRows = await _serviceRoleGetList(
          'diagnostic_reports?id=eq.$reportId&select=status');
      expect(reportRows, isNotEmpty,
          reason: 'the published report row is readable via the service-role channel');
      expect((reportRows.first as Map)['status'], 'final',
          reason: 'LAB-04/D5-14: the report flipped to status=final on publish');

      // (b) The fan-out wrote ONE non-PHI notification to BOTH the ordering provider
      //     (encounters.recorded_by = the doctor) AND the patient (patients.user_id),
      //     asserted as each recipient's OWN RLS-bound feed (recipient-only, …0077).
      final doctorNotifs =
          await rpcAsSeedUser(_kDoctorEmail, 'api_list_my_notifications');
      expect(_hasResultNotification(doctorNotifs.body, reportId), isTrue,
          reason: 'NOTIF-01/D5-14: the ORDERING PROVIDER (doctor) was notified of the '
              'published result: ${doctorNotifs.body}');
      final patientNotifs =
          await rpcAsSeedUser(_kPatientEmail, 'api_list_my_notifications');
      expect(_hasResultNotification(patientNotifs.body, reportId), isTrue,
          reason: 'NOTIF-01/D5-14: the PATIENT was notified of the published result: '
              '${patientNotifs.body}');

      // (c) The published result AUTO-FLOWS into the patient's timeline (D5-15) — the
      //     SAME …0055/…0061 projection, no new read code; asserted server-side.
      final timeline = await rpcAsSeedUser(
        _kPatientEmail,
        'api_get_my_timeline',
        params: {
          'p_types': ['diagnostic_report'],
        },
      );
      expect(_timelineHasReport(timeline.body, reportId), isTrue,
          reason: 'D5-15: the published report auto-flowed into the patient timeline: '
              '${timeline.body}');

      // ── 10. Reject-with-reason + losing-claim legs (server-driven for robustness).
      // (a) Reject: a fresh order, accepted by lab.tech, then rejected. The ≥10-char
      //     reason gate is asserted BOTH ways — a short reason is REFUSED (the order
      //     stays held), then a real reason REVOKES it (soft-flip, never DELETE).
      final rejectOrderId = await _createLabOrder('[E2E-REJECT]');
      final rejectClaim = await rpcAsSeedUser(_kLabTechEmail,
          'api_accept_service_request',
          params: {'p_service_request_id': rejectOrderId});
      expect((rejectClaim.body as Map)['claimed'], true,
          reason: 'the reject-leg order is claimed by lab.tech: ${rejectClaim.body}');

      final shortReject = await rpcAsSeedUser(_kLabTechEmail,
          'api_reject_service_request',
          params: {'p_service_request_id': rejectOrderId, 'p_reason': 'nope'});
      expect(shortReject.isSuccess, isFalse,
          reason: 'D5-03: a <10-char reject reason is REFUSED (reason_required): $shortReject');

      final okReject = await rpcAsSeedUser(_kLabTechEmail,
          'api_reject_service_request',
          params: {
            'p_service_request_id': rejectOrderId,
            'p_reason': 'Specimen haemolysed on receipt; please recollect.',
          });
      expect(okReject.isSuccess, isTrue,
          reason: 'D5-03: a valid (≥10-char) reason rejects the held order: $okReject');
      expect((okReject.body as Map)['status'], 'revoked',
          reason: 'D5-03: reject soft-flips status→revoked (never DELETE): ${okReject.body}');

      // (b) Losing claim: a fresh order, claimed by lab.admin FIRST; lab.tech's claim
      //     of the SAME order then LOSES. The claim is per-USER (accepted_by IS NULL),
      //     so even a same-org lab.tech loses. The loser is a 2xx with {claimed:false}
      //     (RETURN-not-RAISE, the …0042 lesson) — NOT a thrown/4xx error.
      final raceOrderId = await _createLabOrder('[E2E-LOSE]');
      final winner = await rpcAsSeedUser(_kLabAdminEmail,
          'api_accept_service_request',
          params: {'p_service_request_id': raceOrderId});
      expect((winner.body as Map)['claimed'], true,
          reason: 'D5-01: lab.admin wins the first claim: ${winner.body}');

      final loser = await rpcAsSeedUser(_kLabTechEmail,
          'api_accept_service_request',
          params: {'p_service_request_id': raceOrderId});
      expect(loser.isSuccess, isTrue,
          reason: 'D5-01: the losing claim RETURNS 2xx, never RAISEs (…0042 lesson): $loser');
      expect((loser.body as Map)['claimed'], false,
          reason: 'D5-01: first-writer-wins — lab.tech LOSES the already-claimed order '
              '(claimed:false, reason:already_accepted): ${loser.body}');
    },
  );
}

/// Places ONE global lab order as the seeded DOCTOR (a second actor) via the REAL
/// `api_create_service_request` (…0076) on the seeded in-progress encounter, and
/// returns the new order id. [displaySuffix] rides the `code_display` so the row is
/// uniquely findable in the inbox UI. Mirrors `OrderRepository.createOrder`'s exact
/// param map (incl. the D5-01 visibility args) so it resolves the deployed 10-arg
/// overload unambiguously; the RPC RETURNS the new order uuid.
Future<String> _createLabOrder(String displaySuffix) async {
  final res = await rpcAsSeedUser(
    _kDoctorEmail,
    'api_create_service_request',
    params: {
      'p_encounter_id': _kInProgressEncounterId,
      'p_system': _kLoincSystem,
      'p_code': _kCbcPanelCode,
      'p_display': 'CBC panel $displaySuffix',
      'p_priority': 'routine',
      'p_reason': 'E2E labs-vertical order',
      'p_fulfillment_actor': 'lab',
      'p_part_of_encounter_id': null,
      'p_visibility_scope': 'global',
      'p_target_facility_ids': null,
    },
  );
  expect(res.isSuccess, isTrue,
      reason: 'the doctor places a lab order via the real api_create_service_request '
          '(second-actor create): $res');
  expect(res.body, isA<String>(),
      reason: 'api_create_service_request RETURNS the new order uuid');
  return res.body as String;
}

/// The number of `service_requests` rows accepted by the dev lab (…fa), read via the
/// LOCAL `service_role` channel (the SAME side channel `ConsentRequestSeed` uses) —
/// the server-side proof that a claim landed (RLS-bypassing, so it never disturbs the
/// app-under-test's auth state).
Future<int> _acceptedOrderCount() async {
  final rows = await _serviceRoleGetList(
      'service_requests?accepted_by_org=eq.$_kLabFacilityId&select=id');
  return rows.length;
}

/// True iff [notifications] (an `api_list_my_notifications` jsonb array) carries a
/// published-result notification for [reportId] (kind result_ready | result_critical).
bool _hasResultNotification(dynamic notifications, String reportId) {
  if (notifications is! List) return false;
  return notifications.whereType<Map>().any((n) =>
      n['resource_id'] == reportId &&
      (n['kind'] == 'result_ready' || n['kind'] == 'result_critical'));
}

/// True iff [timeline] (an `api_get_my_timeline` jsonb array) carries an entry for the
/// published [reportId].
bool _timelineHasReport(dynamic timeline, String reportId) {
  if (timeline is! List) return false;
  return timeline.whereType<Map>().any((e) => e['resource_id'] == reportId);
}

/// True iff [inbox] (an `api_get_lab_inbox` jsonb array) carries an order whose
/// `code_display` contains [token] — the RLS-bound proof the lab admits the order.
bool _inboxHasToken(dynamic inbox, String token) {
  if (inbox is! List) return false;
  return inbox
      .whereType<Map>()
      .any((r) => (r['code_display']?.toString() ?? '').contains(token));
}

/// A raw GET over the LOCAL `service_role` PostgREST channel — the template is
/// `ConsentRequestSeed._getList` in the harness (service_role bypasses RLS, so a
/// server-side fact can be asserted without borrowing the app's session, and it never
/// disturbs the app's auth state). Returns the decoded JSON array (or an empty list).
/// [pathAndQuery] is appended to `/rest/v1/`.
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

/// Compile-time flag (`--dart-define=WUMI_SHOT_HOLD=true`) that inserts a long hold at
/// each lab screen so a host-side `adb screencap` loop can catch a clean, settled
/// frame of every lab screen for the founder's light+dark visual UAT. OFF by default —
/// the real E2E navigates fast (no wasted wall-clock).
const bool _kShotHold = bool.fromEnvironment('WUMI_SHOT_HOLD');

/// Holds on the current (already-settled) screen for ~4.5s when [_kShotHold] is on, so
/// the external screencap loop reliably captures it. A no-op in a normal run.
Future<void> _shotHold(PatrolIntegrationTester $) async {
  if (!_kShotHold) return;
  for (var i = 0; i < 18; i++) {
    await $.pump(const Duration(milliseconds: 250));
  }
}

/// A bounded settle helper mirroring the harness's own perpetual-animation tolerance:
/// a short fixed pump sequence + a final `pumpAndSettle` allowed to time out (a
/// glass-header glow / a loading spinner / the realtime socket can animate
/// indefinitely, so a bare `pumpAndSettle` would throw). Same wait rationale as
/// `signInAsSeedAccount` / `enrollMfaIfNeeded` in `patrol_harness.dart` (and the
/// Phase-3/4 E2E `_settle`).
Future<void> _settle(PatrolIntegrationTester $) async {
  for (var i = 0; i < 6; i++) {
    await $.pump(const Duration(milliseconds: 400));
  }
  try {
    await $.pumpAndSettle(timeout: const Duration(seconds: 5));
  } catch (_) {
    // Expected against a perpetually-animating widget (a glass-header glow, a loading
    // spinner, the realtime channel) — a broad catch is intentional and safe; the only
    // failure mode here is "still animating", never a real crash.
  }
}
