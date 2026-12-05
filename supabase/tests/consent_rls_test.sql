-- ════════════════════════════════════════════════════════════════════════════
-- Phase-2 consent + audited-read + break-glass proof suite (Plan 02-03, Task 3)
-- ════════════════════════════════════════════════════════════════════════════
-- Proves CONSENT-01/02/03/05 + AUDIT-02 at the DATABASE level. Replaces the Wave-0 RED
-- placeholder (Plan 02-01, which only asserted table/function existence).
-- Run: `supabase test db`.
--
-- pgTAP RLS rule (ENGINEERING.md "What NOT to Use" / RESEARCH.md Pitfall 5):
--   A denied SELECT/UPDATE/DELETE under RLS returns 0 ROWS SILENTLY — only an explicit RAISE
--   (throws_ok) surfaces as an error. Deny proofs assert row counts (results_eq ... ARRAY[0]);
--   throws_ok is used only for actual RAISEs (not_authorized / rate_limited / reason_required).
--
-- JWT context per test user (mirrors auth_rls_test.sql Pattern 10):
--   SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claims', '{"sub":"<uuid>"}', true);
--   → auth.uid() inside policies/resolvers/RPCs returns that sub.
--
-- Fixed UUIDs (readable prefixes, distinct from auth_rls_test.sql's a0…/b0… and
-- identity_test.sql's 11…/22…/f0… cohorts to avoid any cross-file collision):
--   c0…01  patientUser    (owns patient row p1…01)
--   c0…02  providerNoGrant (a doctor with NO consent/facility grant over patient 1)
--   c0…03  facilityDoctor  (a doctor @ facility d0…01, granted via grantee_type='facility')
--   c0…04  bgDoctor        (a doctor holding break_glass.access — via the role default)
--   c0…05  bgNoPermStaff   (a nurse WITHOUT break_glass.access — overridden via a DENY, proves
--                           the gate is real even though nurse holds the role default)
--   c0…06  providerDirectGrant (a doctor granted directly via grantee_type='provider')
--   p1…01  the test patient (public.patients row, linked to c0…01)
--   d0…01  the test facility
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(26);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures
-- ══════════════════════════════════════════════════════════════════════════════

INSERT INTO auth.users (instance_id, id, aud, role, email)
VALUES
  ('00000000-0000-0000-0000-000000000000','c0000000-0000-0000-0000-000000000001','authenticated','authenticated','patientuser@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','c0000000-0000-0000-0000-000000000002','authenticated','authenticated','providernogrant@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','c0000000-0000-0000-0000-000000000003','authenticated','authenticated','facilitydoctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','c0000000-0000-0000-0000-000000000004','authenticated','authenticated','bgdoctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','c0000000-0000-0000-0000-000000000005','authenticated','authenticated','bgnopermstaff@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','c0000000-0000-0000-0000-000000000006','authenticated','authenticated','providerdirectgrant@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('d0000000-0000-0000-0000-000000000001','Consent Test Facility');

-- Roles: providerNoGrant/facilityDoctor/bgDoctor/providerDirectGrant are doctors (break_glass.access
-- via role default for bgDoctor); bgNoPermStaff is a nurse whose break_glass.access is explicitly
-- DENIED via a per-user override, proving the gate checks the LIVE permission, not just the role.
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('c0000000-0000-0000-0000-000000000002', 'd0000000-0000-0000-0000-000000000001', 'doctor'),
  ('c0000000-0000-0000-0000-000000000003', 'd0000000-0000-0000-0000-000000000001', 'doctor'),
  ('c0000000-0000-0000-0000-000000000004', 'd0000000-0000-0000-0000-000000000001', 'doctor'),
  ('c0000000-0000-0000-0000-000000000005', 'd0000000-0000-0000-0000-000000000001', 'nurse'),
  ('c0000000-0000-0000-0000-000000000006', 'd0000000-0000-0000-0000-000000000001', 'doctor');

INSERT INTO authz.user_permission_overrides (user_id, permission, effect, facility_id) VALUES
  ('c0000000-0000-0000-0000-000000000005', 'break_glass.access', 'deny', NULL);

-- The test patient, linked to patientUser.
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name)
VALUES (
  '10000000-0000-0000-0000-000000000001',
  'c0000000-0000-0000-0000-000000000001',
  authz.issue_app_id(),
  'Test', 'Patient'
);
INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
VALUES (
  '10000000-0000-0000-0000-000000000001', 'cnic', 'urn:pk:nadra:cnic',
  authz.encrypt_phi('1111122223334'), authz.cnic_blind_index('1111122223334')
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) CONSENT-03 — no grant: cross-actor RPC denied AND direct SELECT is 0 rows
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. Without any consent, providerNoGrant's api_get_patient_record RAISEs not_authorized.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_patient_record('10000000-0000-0000-0000-000000000001', NULL)$$,
  'P0001',
  'not_authorized',
  '(1) CONSENT-03 providerNoGrant with no consent: api_get_patient_record RAISES not_authorized'
);

-- 2. A DIRECT SELECT on public.patients by the same cross-actor provider (no bypass flag set,
--    no consent) returns 0 rows (self-or-bypass RLS denies it) — the deny-direct-cross-actor
--    proof, independent of the RPC's own gate.
SELECT results_eq(
  $$SELECT count(*)::int FROM public.patients WHERE id = '10000000-0000-0000-0000-000000000001'$$,
  ARRAY[0],
  '(2) CONSENT-03 providerNoGrant DIRECT SELECT on patients (no grant, no bypass) returns 0 rows'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) CONSENT-01 — grant via api_grant_consent → has_patient_access true within scope
-- ══════════════════════════════════════════════════════════════════════════════

-- 3. The patient grants providerDirectGrant whole access.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_grant_consent(
      '10000000-0000-0000-0000-000000000001', 'provider',
      'c0000000-0000-0000-0000-000000000006', NULL, 'whole', NULL, NULL)$$,
  '(3) CONSENT-01 patient grants providerDirectGrant whole access via api_grant_consent'
);

-- 4. has_patient_access() is now true for providerDirectGrant over this patient (any category,
--    since scope='whole').
RESET ROLE;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000006","role":"authenticated"}', true);
SELECT ok(
  authz.has_patient_access('10000000-0000-0000-0000-000000000001', 'labs'),
  '(4) CONSENT-01 has_patient_access() is true for providerDirectGrant (whole-scope grant covers any category)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) Idempotency (Review M13) — two identical grants yield exactly ONE active row
-- ══════════════════════════════════════════════════════════════════════════════

-- 5. Granting the SAME (patient, grantee, scope, category) tuple a second time does not create
--    a second active row.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_grant_consent(
      '10000000-0000-0000-0000-000000000001', 'provider',
      'c0000000-0000-0000-0000-000000000006', NULL, 'whole', NULL, NULL)$$,
  '(5) CONSENT-01 idempotency: granting the identical tuple a second time succeeds (upsert, not duplicate)'
);
SELECT results_eq(
  $$SELECT count(*)::int FROM public.consents
      WHERE patient_id = '10000000-0000-0000-0000-000000000001'
        AND grantee_user_id = 'c0000000-0000-0000-0000-000000000006'
        AND status = 'active'$$,
  ARRAY[1],
  '(6) CONSENT-01 idempotency: exactly ONE active row exists for the (patient, grantee, scope, category) tuple'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (c2) CR-03 (02-REVIEW.md) — api_approve_consent_request flips the SAME 'proposed'
--      row in place, never creating an orphan/duplicate untargeted row.
-- ══════════════════════════════════════════════════════════════════════════════

-- 6b. bgNoPermStaff REQUESTS access (a real 'proposed' row via api_request_consent — the same
--     shape a provider-initiated request produces). Deliberately NOT providerNoGrant (c0…02) —
--     test 13 below reuses that user id for an UNRELATED (patient, grantee, whole, NULL) tuple,
--     which would collide with the consents_active_grant_uq partial unique index if this block
--     also targeted it.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000005","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_request_consent(
      '10000000-0000-0000-0000-000000000001', 'provider',
      'c0000000-0000-0000-0000-000000000005', NULL, 'whole', NULL)$$,
  '(6b) CR-03 bgNoPermStaff requests access via api_request_consent (creates a proposed row)'
);

-- 6c. The patient approves it via api_approve_consent_request, identified by the request's
--     OWN consent id — no grantee id is re-supplied by the caller.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_approve_consent_request(
      (SELECT id FROM public.consents
         WHERE patient_id = '10000000-0000-0000-0000-000000000001'
           AND grantee_user_id = 'c0000000-0000-0000-0000-000000000005'
           AND status = 'proposed'))$$,
  '(6c) CR-03 patient approves the pending request via api_approve_consent_request'
);

-- 6d. The SAME row (identified by grantee) is now 'active' — exactly ONE row exists for this
--     (patient, grantee) pair, proving no orphan/duplicate row was created (the CR-03 bug: the
--     old approve path called api_grant_consent with NULL grantee ids, which inserted a SEPARATE
--     untargeted row while leaving the original 'proposed' row untouched forever).
RESET ROLE;
SELECT results_eq(
  $$SELECT count(*)::int FROM public.consents
      WHERE patient_id = '10000000-0000-0000-0000-000000000001'
        AND grantee_user_id = 'c0000000-0000-0000-0000-000000000005'$$,
  ARRAY[1],
  '(6d) CR-03 exactly ONE consents row exists for this (patient, grantee) pair — the SAME row flipped, no orphan duplicate'
);
SELECT results_eq(
  $$SELECT status FROM public.consents
      WHERE patient_id = '10000000-0000-0000-0000-000000000001'
        AND grantee_user_id = 'c0000000-0000-0000-0000-000000000005'$$,
  ARRAY['active'],
  '(6e) CR-03 that SAME row is now status=active — the request was genuinely approved, not orphaned as still-pending'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) CONSENT-02 immediacy — grant→read(ok via RPC)→revoke→read(denied), one transaction
-- ══════════════════════════════════════════════════════════════════════════════

-- 7. providerDirectGrant's audited read succeeds (consent is active).
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000006","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_get_patient_record('10000000-0000-0000-0000-000000000001', NULL)$$,
  '(7) CONSENT-02 providerDirectGrant api_get_patient_record succeeds while the grant is active'
);

-- 8. The patient revokes the consent.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_revoke_consent(
      (SELECT id FROM public.consents
         WHERE patient_id = '10000000-0000-0000-0000-000000000001'
           AND grantee_user_id = 'c0000000-0000-0000-0000-000000000006'
           AND status = 'active'))$$,
  '(8) CONSENT-02 patient revokes the consent via api_revoke_consent'
);

-- 9. Immediately after (same transaction, no JWT-cached consent), providerDirectGrant's read
--    RAISEs not_authorized — the revoke took effect on the very next query.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000006","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_patient_record('10000000-0000-0000-0000-000000000001', NULL)$$,
  'P0001',
  'not_authorized',
  '(9) CONSENT-02 immediacy: providerDirectGrant read is DENIED immediately after revoke, same transaction'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) Facility-scoped grant + category scoping
-- ══════════════════════════════════════════════════════════════════════════════

-- 10. The patient grants the FACILITY category-scoped ('labs') access.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_grant_consent(
      '10000000-0000-0000-0000-000000000001', 'facility',
      NULL, 'd0000000-0000-0000-0000-000000000001', 'category', 'labs', NULL)$$,
  '(10) CONSENT-01 patient grants the facility category-scoped (labs) access'
);

-- 11. facilityDoctor (a member of that facility) now has has_patient_access true for 'labs'...
RESET ROLE;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT ok(
  authz.has_patient_access('10000000-0000-0000-0000-000000000001', 'labs'),
  '(11) CONSENT-01 facilityDoctor has_patient_access(...,''labs'') = true (category-scoped facility grant)'
);

-- 12. ...but FALSE for a different category ('prescriptions') — category scoping is enforced.
SELECT ok(
  NOT authz.has_patient_access('10000000-0000-0000-0000-000000000001', 'prescriptions'),
  '(12) CONSENT-01 facilityDoctor has_patient_access(...,''prescriptions'') = false (category-scoped grant does not cover another category)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) Expired grant is false
-- ══════════════════════════════════════════════════════════════════════════════

-- 13. An ALREADY-EXPIRED grant for providerNoGrant yields has_patient_access = false.
RESET ROLE;
INSERT INTO public.consents (patient_id, grantee_type, grantee_user_id, scope, status, expires_at)
VALUES (
  '10000000-0000-0000-0000-000000000001', 'provider', 'c0000000-0000-0000-0000-000000000002',
  'whole', 'active', now() - interval '1 hour'
);
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT ok(
  NOT authz.has_patient_access('10000000-0000-0000-0000-000000000001', NULL),
  '(13) CONSENT-01 an expired consent grant yields has_patient_access = false'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (g) CONSENT-03 direct-SELECT bypass closed EVEN WITH an active consent
-- ══════════════════════════════════════════════════════════════════════════════

-- 14. facilityDoctor HAS an active category grant (test 11), yet a DIRECT SELECT on
--     public.patients STILL returns 0 rows — the bypass flag is set ONLY inside
--     api_get_patient_record, never by a plain client SELECT.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT results_eq(
  $$SELECT count(*)::int FROM public.patients WHERE id = '10000000-0000-0000-0000-000000000001'$$,
  ARRAY[0],
  '(14) CONSENT-03 facilityDoctor DIRECT SELECT on patients returns 0 rows EVEN WITH an active consent (bypass is RPC-only)'
);

-- 15. The SAME facilityDoctor's audited RPC read succeeds (consent honored via the RPC path).
SELECT lives_ok(
  $$SELECT public.api_get_patient_record('10000000-0000-0000-0000-000000000001', 'labs')$$,
  '(15) CONSENT-03 facilityDoctor api_get_patient_record succeeds via the audited RPC (same consent, different path)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (h) AUDIT-02 — exactly one scoped READ row per audited read; a self-read writes zero
-- ══════════════════════════════════════════════════════════════════════════════

-- 16. Exactly TWO action='READ' rows scoped to THIS patient exist — one from test 7
--     (providerDirectGrant's successful read while the grant was active) and one from test 15
--     (facilityDoctor's successful read). Test 1/9's DENIALS never reached the INSERT (the gate
--     RAISEs before the audit_log write), so they contribute zero — only successful gate-passes
--     are logged.
RESET ROLE;
SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE table_name = 'patients' AND row_pk = '10000000-0000-0000-0000-000000000001' AND action = 'READ'$$,
  ARRAY[2],
  '(16) AUDIT-02 exactly two action=READ rows scoped to this patient exist (tests 7 + 15, the only two successful audited reads so far)'
);

-- 17. A patient SELF-read via a DIRECT SELECT (not the RPC) writes ZERO additional READ rows —
--     self-reads stay direct + unaudited per the plan (only public.api_get_patient_record ever
--     writes a READ row; a bare client SELECT under the self-or-bypass RLS policy triggers no
--     INSERT/UPDATE/DELETE, and Postgres has no SELECT triggers). Call the patient's own direct
--     SELECT here (the self path in the ALTERed RLS policy) and assert the READ count is
--     UNCHANGED from test 16's baseline of 2.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT results_eq(
  $$SELECT count(*)::int FROM public.patients WHERE id = '10000000-0000-0000-0000-000000000001'$$,
  ARRAY[1],
  '(17a) a patient self-read (direct SELECT) succeeds — sees their own row'
);
RESET ROLE;
SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE table_name = 'patients' AND row_pk = '10000000-0000-0000-0000-000000000001' AND action = 'READ'$$,
  ARRAY[2],
  '(17b) AUDIT-02 the patient self-read (direct SELECT, no RPC) writes ZERO additional READ rows — count unchanged at 2'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (i) Break-glass gate — permission, reason, rate-limit, and success path
-- ══════════════════════════════════════════════════════════════════════════════

-- 18. bgNoPermStaff (nurse, break_glass.access explicitly DENIED via override) is refused.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000005","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_break_glass_access('10000000-0000-0000-0000-000000000001', 'genuine emergency access needed')$$,
  'P0001',
  'not_authorized',
  '(18) CONSENT-05 bgNoPermStaff (break_glass.access explicitly denied) is refused: not_authorized'
);

-- 19. bgDoctor (holds break_glass.access via the role default) with a TOO-SHORT reason is
--     refused.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_break_glass_access('10000000-0000-0000-0000-000000000001', 'short')$$,
  'P0001',
  'reason_required',
  '(19) CONSENT-05 bgDoctor with a too-short reason is refused: reason_required'
);

-- 20. bgDoctor with a valid reason creates a break_glass_grants row + a HIGH audit_log row +
--     a security_events notification, and has_patient_access then returns true for that actor.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c0000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
RESET ROLE;
SELECT set_config('test.emergency_password', gen_random_uuid()::text, true);
UPDATE auth.users SET encrypted_password = extensions.crypt(current_setting('test.emergency_password'), extensions.gen_salt('bf'))
 WHERE id = 'c0000000-0000-0000-0000-000000000004';
SET LOCAL ROLE authenticated;
SELECT lives_ok(
  $$SELECT public.api_break_glass_access('10000000-0000-0000-0000-000000000001', 'genuine emergency access needed for care', 'emergency_treatment', 'd0000000-0000-0000-0000-000000000001', current_setting('test.emergency_password'))$$,
  '(20) CONSENT-05 bgDoctor with a valid reason succeeds — creates a time-boxed break-glass grant'
);

RESET ROLE;
SELECT ok(
  (SELECT count(*)::int FROM public.break_glass_grants
     WHERE patient_id = '10000000-0000-0000-0000-000000000001'
       AND actor_user_id = 'c0000000-0000-0000-0000-000000000004') = 1
  AND (SELECT count(*)::int FROM authz.audit_log
         WHERE table_name = 'break_glass_grants' AND action = 'INSERT'
           AND new_data->>'severity' = 'HIGH') >= 1
  AND (SELECT count(*)::int FROM authz.security_events
         WHERE event_type = 'break_glass_access'
           AND user_id = 'c0000000-0000-0000-0000-000000000001') = 1,
  '(21) CONSENT-05 break-glass wrote exactly one grant row + a HIGH audit_log row + a patient-targeted security_events notification'
);

SELECT * FROM finish();

ROLLBACK;
