-- ════════════════════════════════════════════════════════════════════════════
-- Plan 02-09 claim-flow proof suite (AUTH-05/06, BLOCKER-2, D2-05/§A4)
-- ════════════════════════════════════════════════════════════════════════════
-- Proves the takeover-resistance guardrails of the claim/reconciliation flow at the DATABASE
-- level. Replaces the Wave-0 RED placeholder (Plan 02-01), which only asserted table/function
-- existence. Run: `supabase test db`.
--
-- Seeds its OWN unclaimed patient + patient_identifiers cnic row + printed_code claim row inside
-- this test's own transaction — does NOT depend on the local/dev seed.sql guard (that seed is a
-- SEPARATE, real local-only row target for the debug menu / manual walkthroughs; this test must
-- pass identically whether or not seed.sql ever ran).
--
-- pgTAP RLS rule (ENGINEERING.md "What NOT to Use" / RESEARCH.md Pitfall 5):
--   A denied SELECT/UPDATE/DELETE under RLS returns 0 ROWS SILENTLY — only an explicit RAISE
--   (throws_ok) surfaces as an error. Every RPC failure asserted here is an explicit RAISE
--   (not_authenticated/invalid_code/admin_review/already_claimed/rate_limited/invalid_phone),
--   so throws_ok is the correct assertion for all of them.
--
-- JWT context per test user (mirrors auth_rls_test.sql Pattern 10):
--   SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claims', '{"sub":"<uuid>"}', true);
--   → auth.uid() inside policies/resolvers/RPCs returns that sub.
--
-- Fixed UUIDs (readable prefixes, distinct from every other test file's cohort —
-- consent_rls_test.sql's c0…/p1…/d0…, identity_test.sql's 11…/22…/f0…, fhir_schema_test.sql's
-- e0…/ea…/eb…, auth_rls_test.sql's a0…/b0… — hex-only, so no 'g'/'h'/etc. prefix):
--   9a…01  claimant       (the person who will claim the unclaimed record)
--   9a…02  otherClaimant  (a different, unrelated authenticated user — used for the
--                          already-claimed-has-no-code-path proof against 9a…01's OWN claim)
--   9b…01  the seeded UNCLAIMED patients row this test claims
--   9b…02  a SECOND unclaimed patients row for the admin-review escalation proof (kept separate
--          from 9b…01 so the happy-path claim in section (e) doesn't interfere with the
--          2nd-wrong-code proof in section (g))
--   9b…03  a THIRD unclaimed patients row for the pending-consent-resolved-in-transaction proof
--   9c…01  a test facility (the H3 pending-consent grantee)
-- Claim codes (plaintext, test-only):
--   'CORRECT-CODE-01'  → 9b…01's printed_code row
--   'CORRECT-CODE-02'  → 9b…02's printed_code row (never actually used correctly in this test —
--                         only wrong attempts are made against it, to drive the admin-review path)
--   'CORRECT-CODE-03'  → 9b…03's printed_code row (the H3 pending-consent proof)
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(22);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures
-- ══════════════════════════════════════════════════════════════════════════════

INSERT INTO auth.users (instance_id, id, aud, role, email)
VALUES
  ('00000000-0000-0000-0000-000000000000','9a000000-0000-0000-0000-000000000001','authenticated','authenticated','claimant@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','9a000000-0000-0000-0000-000000000002','authenticated','authenticated','otherclaimant@test.wumi');

-- Patient 1 — the happy-path claim target.
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, birth_date)
VALUES (
  '9b000000-0000-0000-0000-000000000001',
  NULL,
  authz.issue_app_id(),
  'Claim', 'TargetOne', '1985-06-15'
);
INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
VALUES (
  '9b000000-0000-0000-0000-000000000001', 'cnic', 'urn:pk:nadra:cnic',
  authz.encrypt_phi('3330011112223'), authz.cnic_blind_index('3330011112223')
);
INSERT INTO public.patient_claim_codes (patient_id, code_hash, kind, status)
VALUES (
  '9b000000-0000-0000-0000-000000000001',
  authz.claim_code_hash('CORRECT-CODE-01'),
  'printed_code',
  'active'
);

-- Patient 2 — the admin-review escalation target (kept separate from Patient 1).
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, birth_date)
VALUES (
  '9b000000-0000-0000-0000-000000000002',
  NULL,
  authz.issue_app_id(),
  'Claim', 'TargetTwo', '1978-02-20'
);
INSERT INTO public.patient_claim_codes (patient_id, code_hash, kind, status)
VALUES (
  '9b000000-0000-0000-0000-000000000002',
  authz.claim_code_hash('CORRECT-CODE-02'),
  'printed_code',
  'active'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) H2 — the SEPARATE claim-code pepper, never the CNIC pepper
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. The seeded code_hash equals authz.claim_code_hash(code) and does NOT equal
--    authz.cnic_blind_index(code) — proves the claim pepper, not the CNIC pepper, backs the hash.
SELECT ok(
  (SELECT code_hash FROM public.patient_claim_codes
     WHERE patient_id = '9b000000-0000-0000-0000-000000000001') = authz.claim_code_hash('CORRECT-CODE-01')
  AND
  (SELECT code_hash FROM public.patient_claim_codes
     WHERE patient_id = '9b000000-0000-0000-0000-000000000001') <> authz.cnic_blind_index('CORRECT-CODE-01'),
  '(1) H2 code_hash = authz.claim_code_hash(code) and != authz.cnic_blind_index(code) — separate pepper proven'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) Masked-only probe (T-02-38/T-02-39/L4) + per-probe audit (T-02-43)
-- ══════════════════════════════════════════════════════════════════════════════

-- 2. api_probe_unclaimed_record returns ONLY masked fields — no full 13-digit CNIC anywhere in
--    the jsonb, and the masked CNIC is the L4-pinned "XXXXX-•••••••-•" form. Called ONCE (via a
--    CTE) so this assertion itself contributes exactly one PROBE audit row (test 3 below).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"9a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  (probe.result ->> 'cnic_masked') = '33300-•••••••-•'
  AND probe.result::text NOT LIKE '%3330011112223%',
  '(2) api_probe_unclaimed_record returns ONLY the masked CNIC (33300-•••••••-•) — never the full 13-digit CNIC'
)
FROM (SELECT public.api_probe_unclaimed_record('3330011112223') AS result) AS probe;

-- 3. Exactly ONE action='PROBE' row exists in authz.audit_log for that actor after ONE probe
--    (count action='PROBE' specifically — not a raw audit_log count, mirroring the Plan-03 W2 fix).
RESET ROLE;
SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE actor_uid = '9a000000-0000-0000-0000-000000000001'
        AND table_name = 'patient_claim_codes'
        AND new_data ->> 'op' = 'PROBE'$$,
  ARRAY[1],
  '(3) exactly ONE PROBE-op audit_log row exists for this actor after one probe call'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) Race-free rate limit (H6) — the (N+1)th probe in the window throws rate_limited
-- ══════════════════════════════════════════════════════════════════════════════

-- 4. Four MORE probes (attempts 2-5 in the same one-minute window, on top of test 2's attempt 1)
--    push attempt_count to 5, and the 6th call RAISEs rate_limited (threshold is > 5). NOTE: the
--    6th call's OWN increment is itself rolled back by throws_ok's exception-catching savepoint
--    (the same Postgres mechanism documented on api_claim_with_code above) — so the persisted
--    counter after this block is 5, not 6 (asserted in test 6 below).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"9a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_probe_unclaimed_record('3330011112223')$$, '(4a) probe attempt 2 (of 5) lives'
);
SELECT lives_ok(
  $$SELECT public.api_probe_unclaimed_record('3330011112223')$$, '(4b) probe attempt 3 (of 5) lives'
);
SELECT lives_ok(
  $$SELECT public.api_probe_unclaimed_record('3330011112223')$$, '(4c) probe attempt 4 (of 5) lives'
);
SELECT lives_ok(
  $$SELECT public.api_probe_unclaimed_record('3330011112223')$$, '(4d) probe attempt 5 (of 5) lives'
);
SELECT throws_ok(
  $$SELECT public.api_probe_unclaimed_record('3330011112223')$$,
  'P0001', 'rate_limited',
  '(5) H6 the 6th probe in the same window RAISEs rate_limited (race-free INSERT...ON CONFLICT counter)'
);

-- 6. The probe_rate_limit row's attempt_count reflects the 5 PERSISTED attempts (the rate-limit
--    RAISE, unlike the wrong-code path above, does not need to persist ITS OWN increment past
--    the threshold — only that the 6th call was correctly rejected, which test 5 already proves).
RESET ROLE;
SELECT results_eq(
  $$SELECT attempt_count FROM public.probe_rate_limit
      WHERE actor_uid = '9a000000-0000-0000-0000-000000000001'
        AND probe_window_start = date_trunc('minute', now())$$,
  ARRAY[5],
  '(6) H6 probe_rate_limit.attempt_count = 5 after 5 persisted attempts (the 6th, rejected, call''s own increment rolls back with its RAISE)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) Enumeration-safe no-match (DF-29 stance, T-02-39)
-- ══════════════════════════════════════════════════════════════════════════════

-- 7. A probe against a CNIC with NO unclaimed match returns NULL (not a distinguishable error).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"9a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT ok(
  public.api_probe_unclaimed_record('9999999999999') IS NULL,
  '(7) DF-29 a probe against a CNIC with no unclaimed match returns NULL (enumeration-safe)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) Claim happy path + idempotent LINK (consensus #3, no collision)
-- ══════════════════════════════════════════════════════════════════════════════

-- 8. api_claim_with_code with the correct code LINKS the unclaimed row to the caller.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"9a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_claim_with_code('9b000000-0000-0000-0000-000000000001', 'CORRECT-CODE-01', NULL)$$,
  '(8) api_claim_with_code with the correct code succeeds — LINKS the unclaimed row'
);

-- 9. patients.user_id is now set to the caller, and the code is marked redeemed.
RESET ROLE;
SELECT ok(
  (SELECT user_id FROM public.patients WHERE id = '9b000000-0000-0000-0000-000000000001')
    = '9a000000-0000-0000-0000-000000000001'
  AND
  (SELECT status FROM public.patient_claim_codes
     WHERE patient_id = '9b000000-0000-0000-0000-000000000001') = 'redeemed',
  '(9) patients.user_id is set to the caller AND the claim code is marked redeemed'
);

-- 10. A SECOND call with the SAME (now-redeemed) code against the already-linked-to-self row is
--     idempotent — no error, no double-link, no UNIQUE(user_id) violation. api_claim_with_code
--     short-circuits on "already linked to THIS caller" BEFORE re-checking the code.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"9a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_claim_with_code('9b000000-0000-0000-0000-000000000001', 'CORRECT-CODE-01', NULL)$$,
  '(10) a second identical claim call against the already-linked-to-self row is idempotent (no error, no double-link)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) Pending consent resolved IN THE SAME TRANSACTION as the claim (H3)
-- ══════════════════════════════════════════════════════════════════════════════

-- 11. A fresh unclaimed patient claimed WITH a pending-consent payload creates exactly one
--     active consent row for that patient/grantee in the SAME call.
RESET ROLE;
INSERT INTO public.facilities (id, name) VALUES ('9c000000-0000-0000-0000-000000000001', 'Claim Test Facility');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name)
VALUES ('9b000000-0000-0000-0000-000000000003', NULL, authz.issue_app_id(), 'Claim', 'TargetThree');
INSERT INTO public.patient_claim_codes (patient_id, code_hash, kind, status)
VALUES ('9b000000-0000-0000-0000-000000000003', authz.claim_code_hash('CORRECT-CODE-03'), 'printed_code', 'active');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"9a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_claim_with_code(
      '9b000000-0000-0000-0000-000000000003', 'CORRECT-CODE-03',
      jsonb_build_object(
        'grantee_type', 'facility',
        'grantee_facility_id', '9c000000-0000-0000-0000-000000000001',
        'scope', 'whole'
      ))$$,
  '(11) H3 claiming WITH a pending-consent payload succeeds — LINK + consent resolve in one call'
);

-- 12. Exactly one active consent row exists for that patient/facility (H3 — resolved
--     in-transaction, not a separate follow-up call).
RESET ROLE;
SELECT results_eq(
  $$SELECT count(*)::int FROM public.consents
      WHERE patient_id = '9b000000-0000-0000-0000-000000000003'
        AND grantee_facility_id = '9c000000-0000-0000-0000-000000000001'
        AND status = 'active'$$,
  ARRAY[1],
  '(12) H3 exactly ONE active consent row was created in the same transaction as the claim LINK'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (g) 2nd wrong code → audited ADMIN-REVIEW terminal, NEVER a silent merge (T-02-40/41)
-- ══════════════════════════════════════════════════════════════════════════════

-- 13. The FIRST wrong-code attempt against Patient 2 RETURNS {status:'invalid_code'} (NOT a
--     RAISE — see the function header's Rule-1 note: a RAISE would roll back the attempt_count
--     increment this assertion depends on, a real Postgres/PostgREST transaction constraint) AND
--     leaves user_id NULL.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"9a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  (result.out ->> 'status') = 'invalid_code',
  '(13) the FIRST wrong-code attempt returns {status: invalid_code}'
)
FROM (SELECT public.api_claim_with_code('9b000000-0000-0000-0000-000000000002', 'WRONG-CODE-XX', NULL) AS out) AS result;
RESET ROLE;
SELECT ok(
  (SELECT user_id FROM public.patients WHERE id = '9b000000-0000-0000-0000-000000000002') IS NULL,
  '(13b) after the first wrong attempt, patients.user_id is STILL NULL (no partial link)'
);

-- 14. The SECOND wrong-code attempt escalates: status='admin_review', a HIGH security_events row
--     is written, the call RETURNS {status:'admin_review'}, and user_id is STILL NULL (never
--     merged).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"9a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  (result.out ->> 'status') = 'admin_review',
  '(14) the SECOND wrong-code attempt escalates and returns {status: admin_review} (never merges)'
)
FROM (SELECT public.api_claim_with_code('9b000000-0000-0000-0000-000000000002', 'ANOTHER-WRONG-01', NULL) AS out) AS result;
RESET ROLE;
SELECT ok(
  (SELECT status FROM public.patient_claim_codes
     WHERE patient_id = '9b000000-0000-0000-0000-000000000002') = 'admin_review'
  AND
  (SELECT count(*)::int FROM authz.security_events
     WHERE event_type = 'claim_admin_review'
       AND metadata ->> 'patient_id' = '9b000000-0000-0000-0000-000000000002') = 1
  AND
  (SELECT user_id FROM public.patients WHERE id = '9b000000-0000-0000-0000-000000000002') IS NULL,
  '(15) the claim code is status=admin_review, a security_events row was written, and user_id is STILL NULL (no silent merge)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (h) Already-claimed has NO code path (A4d, T-02-40)
-- ══════════════════════════════════════════════════════════════════════════════

-- 16. A claim attempt (by a DIFFERENT caller) against Patient 1 — already claimed in section
--     (e) — RAISEs already_claimed, regardless of the code supplied.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"9a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_claim_with_code('9b000000-0000-0000-0000-000000000001', 'CORRECT-CODE-01', NULL)$$,
  'P0001', 'already_claimed',
  '(16) A4d a claim attempt by a DIFFERENT caller against an already-claimed row RAISEs already_claimed'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (i) Phone normalize (L7)
-- ══════════════════════════════════════════════════════════════════════════════

-- 17. authz.normalize_pk_phone normalizes both a 10-digit and an 11-digit input to the same
--     canonical '0300-1234567' form, and RAISEs on a malformed value.
RESET ROLE;
SELECT ok(
  authz.normalize_pk_phone('3001234567') = '0300-1234567'
  AND authz.normalize_pk_phone('03001234567') = '0300-1234567',
  '(17a) L7 authz.normalize_pk_phone normalizes 10-digit and 11-digit input to the same 0300-1234567 form'
);
SELECT throws_ok(
  $$SELECT authz.normalize_pk_phone('12345')$$,
  'P0001', 'invalid_phone',
  '(17b) L7 authz.normalize_pk_phone RAISEs invalid_phone on a malformed value'
);

SELECT * FROM finish();

ROLLBACK;
