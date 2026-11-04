-- ════════════════════════════════════════════════════════════════════════════
-- DISPENSE WRITE BOUNDARY (quick task 260716-2dl) — review finding C1.
-- public.medication_dispenses WRITES ARE RPC-ONLY (migration …0109).
-- ════════════════════════════════════════════════════════════════════════════
-- DENY-FIRST. Proves the direct-PostgREST-DML door is SHUT against a caller the OLD
-- schema would have ADMITTED:
--   • the 3 permissive client write policies are GONE (2-4); the SELECT policy REMAINS (5);
--   • `authenticated` holds SELECT and NOT INSERT/UPDATE/DELETE (6-9); `anon` holds no DML (10);
--   • the authz.audit_row() AFTER trigger is still attached (11) — the immutable audit trail;
--   • PREMISE (12-13): the fixture pharmacist satisfies EVERY predicate the dropped policies
--     checked — has_permission('medication_dispense.write', f9…01) AND
--     has_patient_access(b9…01, 'prescriptions') — so the denials below are the REVOKE refusing a
--     GENUINELY-PRIVILEGED caller, not a no-op against an unprivileged one. Without 12-13 a green
--     suite would be indistinguishable from one where the pharmacist simply lacked permission
--     (the DF-49 lesson: test the bypass, not the mechanics).
--   • INSERT / UPDATE / DELETE each raise 42501 (14/16/18) AND the row state is provably UNTOUCHED
--     (15/17/19) — the fabricated `completed` row never lands, the 'preparation' row never flips,
--     the row is never destroyed (D6-17's soft-flip stays the only removal path);
--   • reads are NOT over-revoked: the pharmacist's SELECT does not raise (20) and the patient still
--     reads their own row (21) — the Phase-6 + patient-timeline read path is intact.
--
-- WHY 15/17/19 ASSERT UNDER `RESET ROLE`: the retained SELECT policy is self-or-bypass, so the
-- pharmacist's SELECT returns 0 rows REGARDLESS of whether a write landed. Asserting true state as
-- the pharmacist would "pass" while proving nothing — the classic no-op. State is therefore asserted
-- as the OWNER (RLS-bypassed). Pairing each throw with its state proof also means the suite still
-- catches the fabrication if the mechanism ever degrades from "throws 42501" to "silently affects 0
-- rows" — exactly what a restored GRANT would cause. 6-9 pin the MECHANISM; 15/17/19 pin the
-- SECURITY PROPERTY.
--
-- WHY 12/13 RUN UNDER `RESET ROLE` (not as `authenticated`): the `authenticated` role deliberately
-- lacks USAGE on the locked-down authz schema (auth_rls_test.sql:147-151, invariant (h)/test 14), so
-- the resolver CANNOT be called as `authenticated` directly — auth.uid() reads the request.jwt.claims
-- GUC regardless of DB role, and the claims below select the pharmacist either way. This mirrors how
-- the resolver actually runs in production: inside an RLS policy, as the SECURITY DEFINER owner. Same
-- idiom as auth_rls_test.sql (3)/(4) and consent_rls_test.sql (11)/(12).
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe to run against the live cloud DB via
-- `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(21);

-- ════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained → cloud-portable). Prefixes a9…/f9…/b9…/e9…
--   a9…01  the PHARMACIST — ACTIVE, member of f9…01 as 'pharmacist', and …0035:17 seeds
--          ('pharmacist','medication_dispense.write') → has_permission TRUE at f9…01.
--   a9…02  the patient's own account (the self-read proof, 21).
--   b9…01  the target patient (user_id = a9…02).
--   e9…01  a PRE-EXISTING 'preparation' dispense row, inserted as the OWNER — which is now the ONLY
--          way one can exist. Stands in for what the DEFINER api_dispense_medication creates in Phase 6.
-- INSERT INTO auth.users fires authz.on_signup → creates user_coarse_roles status='active',
-- so authz.is_active() passes with no extra setup.
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a9000000-0000-0000-0000-000000000001','authenticated','authenticated','disp_pharmacist@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a9000000-0000-0000-0000-000000000002','authenticated','authenticated','disp_patient@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('f9000000-0000-0000-0000-000000000001','Dispense Boundary Test Pharmacy');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a9000000-0000-0000-0000-000000000001','f9000000-0000-0000-0000-000000000001','pharmacist');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b9000000-0000-0000-0000-000000000001','a9000000-0000-0000-0000-000000000002',
        authz.issue_app_id(),'Dispense','Target','male','1988-03-04');

-- has_patient_access branch (1) → the pharmacist satisfies the LAST predicate the dropped policies
-- checked. WITHOUT this row the DENY tests would pass for the WRONG reason (a no-op).
INSERT INTO public.consents (patient_id, grantee_type, grantee_user_id, scope, category, status)
VALUES ('b9000000-0000-0000-0000-000000000001','provider','a9000000-0000-0000-0000-000000000001',
        'category','prescriptions','active');

INSERT INTO public.medication_dispenses (id, patient_id, organization_id, status)
VALUES ('e9000000-0000-0000-0000-000000000001','b9000000-0000-0000-0000-000000000001',
        'f9000000-0000-0000-0000-000000000001','preparation');

-- ════════════════════════════════════════════════════════════════════════════
-- (1) The table itself.
-- ════════════════════════════════════════════════════════════════════════════
SELECT has_table('public', 'medication_dispenses',
  '(1) public.medication_dispenses exists (…0035)');

-- ════════════════════════════════════════════════════════════════════════════
-- (2-5) Policy catalog — the 3 write policies are GONE, the SELECT policy is RETAINED.
-- ════════════════════════════════════════════════════════════════════════════
SELECT ok(
  NOT EXISTS (SELECT 1 FROM pg_policies
              WHERE schemaname = 'public' AND tablename = 'medication_dispenses'
                AND policyname = 'p_medication_dispenses_insert'),
  '(2) p_medication_dispenses_insert is ABSENT — the permissive client INSERT policy is dropped (…0109)');

SELECT ok(
  NOT EXISTS (SELECT 1 FROM pg_policies
              WHERE schemaname = 'public' AND tablename = 'medication_dispenses'
                AND policyname = 'p_medication_dispenses_update'),
  '(3) p_medication_dispenses_update is ABSENT — the permissive client UPDATE policy is dropped (…0109)');

SELECT ok(
  NOT EXISTS (SELECT 1 FROM pg_policies
              WHERE schemaname = 'public' AND tablename = 'medication_dispenses'
                AND policyname = 'p_medication_dispenses_delete'),
  '(4) p_medication_dispenses_delete is ABSENT — the permissive client DELETE policy is dropped (…0109)');

SELECT ok(
  EXISTS (SELECT 1 FROM pg_policies
          WHERE schemaname = 'public' AND tablename = 'medication_dispenses'
            AND policyname = 'p_medication_dispenses_select'),
  '(5) p_medication_dispenses_select is PRESENT — reads are NOT over-revoked (T-2dl-04)');

-- ════════════════════════════════════════════════════════════════════════════
-- (6-9) Table privileges for `authenticated` — the write verbs are gone, SELECT stays.
--       These pin the MECHANISM: they fail loudly the moment someone "restores" the GRANT.
-- ════════════════════════════════════════════════════════════════════════════
SELECT ok(
  NOT has_table_privilege('authenticated', 'public.medication_dispenses', 'INSERT'),
  '(6) `authenticated` has NO INSERT privilege on public.medication_dispenses (…0109 REVOKE)');

SELECT ok(
  NOT has_table_privilege('authenticated', 'public.medication_dispenses', 'UPDATE'),
  '(7) `authenticated` has NO UPDATE privilege on public.medication_dispenses (…0109 REVOKE)');

SELECT ok(
  NOT has_table_privilege('authenticated', 'public.medication_dispenses', 'DELETE'),
  '(8) `authenticated` has NO DELETE privilege on public.medication_dispenses (…0109 REVOKE)');

SELECT ok(
  has_table_privilege('authenticated', 'public.medication_dispenses', 'SELECT'),
  '(9) `authenticated` RETAINS SELECT — Phase 6 + the patient timeline read through it');

-- (10) `anon` holds none of the write verbs. NOT a tautology: locally nothing was ever granted to
--      anon (…0010:133-144), but on hosted Supabase the platform bootstrap
--      (ALTER DEFAULT PRIVILEGES … TO anon, authenticated) fired when …0035 ran CREATE TABLE, so this
--      is the assertion that holds the line on cloud wumi-health-dev.
SELECT ok(
  NOT has_table_privilege('anon', 'public.medication_dispenses', 'INSERT')
  AND NOT has_table_privilege('anon', 'public.medication_dispenses', 'UPDATE')
  AND NOT has_table_privilege('anon', 'public.medication_dispenses', 'DELETE'),
  '(10) `anon` holds NO INSERT/UPDATE/DELETE (the hosted ALTER DEFAULT PRIVILEGES residual is revoked too)');

-- ════════════════════════════════════════════════════════════════════════════
-- (11) The immutable audit trail is untouched by the revoke.
-- ════════════════════════════════════════════════════════════════════════════
SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg
    JOIN pg_proc pr ON trg.tgfoid = pr.oid
    JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.medication_dispenses'::regclass
    AND pn.nspname = 'authz' AND pr.proname = 'audit_row'
    AND NOT trg.tgisinternal
), '(11) the authz.audit_row() AFTER trigger is STILL attached — the immutable audit trail is untouched');

-- ════════════════════════════════════════════════════════════════════════════
-- (12-13) PREMISE — the fixture is a GENUINELY-PRIVILEGED caller. Both predicates the dropped
--         policies checked are TRUE for this pharmacist, so 14/16/18 below are the REVOKE refusing a
--         caller the OLD schema WOULD HAVE ADMITTED. Run under RESET ROLE with the pharmacist's
--         claims — see the header (authenticated lacks USAGE on authz; auth.uid() reads the GUC).
-- ════════════════════════════════════════════════════════════════════════════
RESET ROLE;
SELECT set_config('request.jwt.claims',
  '{"sub":"a9000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT ok(
  authz.has_permission('medication_dispense.write', 'f9000000-0000-0000-0000-000000000001'),
  '(12) PREMISE: the pharmacist HAS medication_dispense.write at f9…01 (…0035:17 role seed) — '
  'the dropped INSERT/UPDATE/DELETE policies would have admitted them on this predicate');

SELECT ok(
  authz.has_patient_access('b9000000-0000-0000-0000-000000000001', 'prescriptions'),
  '(13) PREMISE: the pharmacist HAS has_patient_access(b9…01, ''prescriptions'') via the active '
  'consent — every predicate the dropped policies checked is satisfied (so 14/16/18 are NOT a no-op)');

-- ════════════════════════════════════════════════════════════════════════════
-- (14-15) INSERT — the fabrication attack: a `completed` dispense in the patient's permanent record.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a9000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT throws_ok(
  $$INSERT INTO public.medication_dispenses (patient_id, organization_id, status)
    VALUES ('b9000000-0000-0000-0000-000000000001','f9000000-0000-0000-0000-000000000001','completed')$$,
  '42501', NULL,
  '(14) the fully-privileged pharmacist''s direct INSERT of a fabricated `completed` dispense is DENIED (42501)');

RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.medication_dispenses
     WHERE patient_id = 'b9000000-0000-0000-0000-000000000001'),
  1,
  '(15) … and NO row was created — the patient still has exactly the 1 owner-inserted row (asserted RLS-bypassed)');

-- ════════════════════════════════════════════════════════════════════════════
-- (16-17) UPDATE — the real attack: flip the existing 'preparation' row to 'completed'.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a9000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT throws_ok(
  $$UPDATE public.medication_dispenses SET status = 'completed'
      WHERE id = 'e9000000-0000-0000-0000-000000000001'$$,
  '42501', NULL,
  '(16) the pharmacist''s direct UPDATE flipping `preparation` → `completed` is DENIED (42501)');

RESET ROLE;
SELECT is(
  (SELECT status FROM public.medication_dispenses
     WHERE id = 'e9000000-0000-0000-0000-000000000001'),
  'preparation',
  '(17) … and the row''s status is UNCHANGED — the dispense was not fabricated (asserted RLS-bypassed)');

-- ════════════════════════════════════════════════════════════════════════════
-- (18-19) DELETE — D6-17: destruction is never a client operation; the soft-flip to
--         `entered-in-error` (via the RPC) is the only removal path.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a9000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT throws_ok(
  $$DELETE FROM public.medication_dispenses
      WHERE id = 'e9000000-0000-0000-0000-000000000001'$$,
  '42501', NULL,
  '(18) the pharmacist''s direct DELETE of a dispense row is DENIED (42501) — D6-17 soft-flip is the only removal path');

RESET ROLE;
SELECT ok(
  EXISTS (SELECT 1 FROM public.medication_dispenses
          WHERE id = 'e9000000-0000-0000-0000-000000000001'),
  '(19) … and the row STILL EXISTS — the permanent record was not destroyed (asserted RLS-bypassed)');

-- ════════════════════════════════════════════════════════════════════════════
-- (20-21) Reads are intact — we did not over-revoke (T-2dl-04).
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a9000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT lives_ok(
  $$SELECT count(*) FROM public.medication_dispenses$$,
  '(20) the pharmacist''s direct SELECT does NOT raise — the SELECT privilege is retained (only writes were revoked)');

-- (21) the PATIENT (self) still reads their own dispense row through p_medication_dispenses_select —
--      the Phase-6 + patient-timeline read path is intact.
SELECT set_config('request.jwt.claims',
  '{"sub":"a9000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT is(
  (SELECT count(*)::int FROM public.medication_dispenses
     WHERE patient_id = 'b9000000-0000-0000-0000-000000000001'),
  1,
  '(21) the PATIENT (self) still SELECTs their own dispense row — the read path survives the revoke');

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
