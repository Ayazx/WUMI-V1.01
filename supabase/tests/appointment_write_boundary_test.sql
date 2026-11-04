-- ════════════════════════════════════════════════════════════════════════════
-- Phase-7 Scheduling & Atomic Booking — THE M-003 WRITE-BOUNDARY / BYPASS SUITE
-- for public.appointments (APPT-01, D7-12).
-- ════════════════════════════════════════════════════════════════════════════
-- STATUS: GREENED by plan 07-04 (wave 2). The two Wave-0 skip rows are now real
-- assertions (1)-(2); 07-04 APPENDED 19 more, so plan(2) became plan(21).
-- Zero skips remain in this file.
--
-- ── WHY THIS FILE EXISTS AT ALL (it was not ceremony — it was a LIVE, SHIPPED hole) ──
-- This is the DF-49 lesson in its M-003 form: "test the BYPASS, not the mechanics
-- of the allowed path — ask what ELSE can write this row, and prove every other
-- door is DENIED." Two doors were open on public.appointments before `…0112`:
--
--   1. `…0037:119` GRANTed table-wide INSERT/UPDATE/DELETE on public.appointments
--      to `authenticated`, with no REVOKE anywhere. The exact grant shape that was
--      the Phase-6 C1 hole (closed there by `…0109`, which D7-12 mirrors here).
--      An atomic booking RPC is not a boundary while a client can POST straight to
--      PostgREST and write the row itself — including a row that sits OUTSIDE the
--      partial EXCLUDE predicate, defeating APPT-02 entirely.
--
--   2. `authz.has_facility_access(NULL)` returns TRUE for ANY facility member,
--      while `appointments.organization_id` was NULLABLE — so any facility member
--      could create an appointment for ANY patient by leaving the org NULL
--      (RESEARCH LBF-5: a live gap, not hypothetical). D7-11's NOT NULL closes the
--      widening; the migration was gated on the cloud row count measured by
--      Wave-0 spike G3 (07-01), because a NOT NULL cannot land over NULL rows.
--
-- ── WHAT MAKES THIS SUITE DISCRIMINATING RATHER THAN VACUOUS ────────────────
-- A DENY test passes trivially if the caller was never privileged in the first
-- place. So the PREMISE block (8)-(10) proves, against the LIVE schema, that:
--   • the pharmacist IS a facility member and `has_facility_access(NULL)` really is
--     TRUE for them — i.e. the dropped INSERT policy WOULD have admitted them; and
--   • the pharmacist holds NO `appointment.write`, so that widening branch was the
--     ONLY thing that would have let them through; and
--   • the doctor DOES hold `appointment.write` at the facility — so (11)/(13)/(15)
--     are the REVOKE refusing a GENUINELY-PRIVILEGED caller, not a no-op.
-- Without (8)-(10) a green suite would be indistinguishable from one where nobody
-- had permission anyway. That is the M-017 discriminating question applied to a
-- DENY: is the gate this test claims to prove ever TRUE for the actor it gates?
--
-- ── WHY THE STATE ASSERTIONS RUN UNDER `RESET ROLE` ────────────────────────
-- `p_appointments_select` is self-or-bypass, so a staff SELECT returns 0 rows
-- REGARDLESS of whether a write landed. Asserting true state as the attacker would
-- "pass" while proving nothing. State is therefore asserted as the OWNER (RLS
-- bypassed). Pairing every throw with its state proof also keeps the suite honest
-- if the mechanism ever degrades from "throws 42501" to "silently affects 0 rows"
-- — exactly what a restored GRANT would cause. (1) pins the MECHANISM;
-- (12)/(14)/(16) pin the SECURITY PROPERTY.
--
-- ── WHY THE PREMISES RUN UNDER `RESET ROLE` TOO (not as `authenticated`) ────
-- The `authenticated` role deliberately lacks USAGE on the locked-down authz schema
-- (auth_rls_test.sql:147-151), so the resolver cannot be called as `authenticated`
-- directly — `auth.uid()` reads the request.jwt.claims GUC regardless of DB role,
-- and the claims below select the intended actor either way. Same idiom as
-- dispense_write_boundary_test.sql (12)/(13).
--
-- ── SCOPE NOTE ──────────────────────────────────────────────────────────────
-- The encounters-side sibling hole (encounters.appointment_id is client-settable,
-- and p_encounters_update's WITH CHECK never validates it) is asserted in
-- `appointment_booking_test.sql` skip 24, greened by 07-06 — it belongs with the
-- fulfilled-flip trigger that makes it exploitable.
-- The OTHER sibling shape — has_facility_access() called with a nullable column on
-- tables this plan does not own (`public.encounters.organization_id`,
-- `public.consents.grantee_facility_id`, both measured NULLABLE with no CHECK) — is
-- registered as DF-104 and asserted nowhere here on purpose: an assertion would
-- either encode the bug or turn this suite RED for an out-of-scope defect.
-- (19) below asserts the property that IS in scope: no policy left on THIS table
-- can reach that helper at all.
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(21);

-- ════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained → cloud-portable). Prefixes a7…/f7…/b7…/c7…/e7…
--   a7…01  the PHARMACIST — ACTIVE, member of f7…01 as 'pharmacist'. `pharmacist` is
--          NOT in the appointment.write role seed (…0037:25-30 grants it to doctor /
--          nurse / clinic_admin / hospital_admin only), so this is exactly the
--          "facility member with no appointment permission" LBF-5 describes.
--   a7…02  the patient's own account (the self-read proof, 21).
--   a7…03  a DOCTOR at f7…01 — genuinely holds appointment.write.
--   b7…01  the VICTIM patient (user_id = a7…02) — "another patient" from the
--          pharmacist's point of view.
--   c7…01  the practitioner row for the doctor.
--   e7…01  a PRE-EXISTING 'booked' appointment, inserted as the OWNER — which is now
--          the ONLY way one can exist. Stands in for what the DEFINER
--          api_book_appointment (07-05) creates.
-- INSERT INTO auth.users fires authz.on_signup → creates user_coarse_roles
-- status='active', so authz.is_active() passes with no extra setup.
-- All timestamps are explicit-offset literals (M-027: never a local-tz value
-- compared against a server-tz now()).
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a7000000-0000-0000-0000-000000000001','authenticated','authenticated','appt_pharmacist@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a7000000-0000-0000-0000-000000000002','authenticated','authenticated','appt_patient@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a7000000-0000-0000-0000-000000000003','authenticated','authenticated','appt_doctor@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('f7000000-0000-0000-0000-000000000001','Appointment Boundary Test Clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a7000000-0000-0000-0000-000000000001','f7000000-0000-0000-0000-000000000001','pharmacist'),
  ('a7000000-0000-0000-0000-000000000003','f7000000-0000-0000-0000-000000000001','doctor');

INSERT INTO public.practitioners (id, user_id, given_name, family_name)
VALUES ('c7000000-0000-0000-0000-000000000001','a7000000-0000-0000-0000-000000000003','Ayesha','Khan');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b7000000-0000-0000-0000-000000000001','a7000000-0000-0000-0000-000000000002',
        authz.issue_app_id(),'Appt','Victim','female','1991-05-06');

INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES
  ('e7000000-0000-0000-0000-000000000001','b7000000-0000-0000-0000-000000000001',
   'f7000000-0000-0000-0000-000000000001','c7000000-0000-0000-0000-000000000001','booked',
   timestamptz '2054-09-01 09:00:00+05', timestamptz '2054-09-01 09:30:00+05','Asia/Karachi');

-- ════════════════════════════════════════════════════════════════════════════
-- (1) [W0 row 1, FLIPPED by 07-04] D7-12 — the MECHANISM. Neither client role holds
--     any write verb; `authenticated` RETAINS SELECT so the patient read path and the
--     07-08 realtime subscription are untouched. `anon` is NOT a tautology: locally it
--     was never granted DML, but on hosted Supabase the platform bootstrap
--     (ALTER DEFAULT PRIVILEGES … TO anon, authenticated) fired when …0037 ran
--     CREATE TABLE, so this is the line that holds on cloud wumi-health-dev.
--     This assertion fails loudly the moment somebody "restores" the grant.
-- ════════════════════════════════════════════════════════════════════════════
SELECT ok(
      NOT has_table_privilege('authenticated', 'public.appointments', 'INSERT')
  AND NOT has_table_privilege('authenticated', 'public.appointments', 'UPDATE')
  AND NOT has_table_privilege('authenticated', 'public.appointments', 'DELETE')
  AND NOT has_table_privilege('anon',          'public.appointments', 'INSERT')
  AND NOT has_table_privilege('anon',          'public.appointments', 'UPDATE')
  AND NOT has_table_privilege('anon',          'public.appointments', 'DELETE')
  AND     has_table_privilege('authenticated', 'public.appointments', 'SELECT'),
  '(1) D7-12: NEITHER `authenticated` NOR `anon` holds INSERT/UPDATE/DELETE on '
  'public.appointments, and `authenticated` RETAINS SELECT — writes are RPC-only (…0112 REVOKE)');

-- ════════════════════════════════════════════════════════════════════════════
-- (2) [W0 row 2, FLIPPED by 07-04] THE has_facility_access(NULL) HOLE, proven
--     BEHAVIOURALLY as the permissionless facility member — not by reading the policy
--     text. Before …0112 this exact statement would have SUCCEEDED: the dropped
--     p_appointments_insert admitted `has_facility_access(organization_id)` and
--     organization_id was nullable, so a NULL org made that branch TRUE for any
--     member (premise 8 proves it still is TRUE for this actor).
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT throws_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
    VALUES ('b7000000-0000-0000-0000-000000000001', NULL,
            'c7000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-09-02 11:00:00+05', timestamptz '2054-09-02 11:30:00+05','Asia/Karachi')$$,
  '42501', NULL,
  '(2) THE LBF-5 HOLE IS SHUT: a facility member holding NO appointment permission CANNOT '
  'create an appointment for ANOTHER patient by leaving organization_id NULL — DENIED (42501)');

RESET ROLE;

-- ════════════════════════════════════════════════════════════════════════════
-- (3)-(6) [APPENDED by 07-04] Policy catalog — the 3 write policies are GONE, the
--         SELECT policy is RETAINED. With the privilege revoked these are already
--         unreachable, but the catalog must state the boundary honestly: nobody should
--         read `\d public.appointments`, see a client INSERT policy, and believe one.
-- ════════════════════════════════════════════════════════════════════════════
SELECT ok(
  NOT EXISTS (SELECT 1 FROM pg_policies
              WHERE schemaname='public' AND tablename='appointments'
                AND policyname='p_appointments_insert'),
  '(3) p_appointments_insert is ABSENT — the permissive client INSERT policy is dropped (…0112)');

SELECT ok(
  NOT EXISTS (SELECT 1 FROM pg_policies
              WHERE schemaname='public' AND tablename='appointments'
                AND policyname='p_appointments_update'),
  '(4) p_appointments_update is ABSENT — the permissive client UPDATE policy is dropped (…0112)');

SELECT ok(
  NOT EXISTS (SELECT 1 FROM pg_policies
              WHERE schemaname='public' AND tablename='appointments'
                AND policyname='p_appointments_delete'),
  '(5) p_appointments_delete is ABSENT — the permissive client DELETE policy is dropped (…0112)');

SELECT ok(
  EXISTS (SELECT 1 FROM pg_policies
          WHERE schemaname='public' AND tablename='appointments'
            AND policyname='p_appointments_select'),
  '(6) p_appointments_select is PRESENT — reads are NOT over-revoked (…0047 is the live definition)');

-- ════════════════════════════════════════════════════════════════════════════
-- (7) [APPENDED] The immutable audit trail survived the revoke.
-- ════════════════════════════════════════════════════════════════════════════
SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg
    JOIN pg_proc pr      ON trg.tgfoid = pr.oid
    JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.appointments'::regclass
    AND pn.nspname='authz' AND pr.proname='audit_row'
    AND NOT trg.tgisinternal
), '(7) the authz.audit_row() AFTER trigger is STILL attached — the audit trail is untouched');

-- ════════════════════════════════════════════════════════════════════════════
-- (8)-(10) [APPENDED] THE PREMISES — without these, every DENY above and below could
--          be passing because nobody was privileged. See the header.
-- ════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT ok(
  authz.has_facility_access(NULL),
  '(8) PREMISE / THE WIDENING ITSELF: has_facility_access(NULL) is TRUE for the pharmacist — '
  'the dropped INSERT policy''s third branch WOULD have admitted this caller on a NULL org, '
  'so (2) is the boundary refusing an admitted caller, not a no-op (M-003 / M-017)');

SELECT ok(
  NOT authz.has_permission('appointment.write', 'f7000000-0000-0000-0000-000000000001'),
  '(9) PREMISE: the pharmacist holds NO appointment.write at f7…01 — so the has_facility_access '
  'branch was the ONLY door that would have let them write an appointment');

SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000003","role":"authenticated"}', true);

SELECT ok(
  authz.has_permission('appointment.write', 'f7000000-0000-0000-0000-000000000001'),
  '(10) PREMISE: the DOCTOR genuinely HOLDS appointment.write at f7…01 (…0037:25-30 role seed) — '
  'so (11)/(13)/(15) are the REVOKE refusing a fully-privileged caller');

-- ════════════════════════════════════════════════════════════════════════════
-- (11)-(12) [APPENDED] INSERT as the FULLY-PRIVILEGED doctor, with the CORRECT org —
--           the case the old schema unambiguously allowed. Writes are RPC-only for
--           EVERYONE, including the staff the feature is built for.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000003","role":"authenticated"}', true);

SELECT throws_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
    VALUES ('b7000000-0000-0000-0000-000000000001','f7000000-0000-0000-0000-000000000001',
            'c7000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-09-03 15:00:00+05', timestamptz '2054-09-03 15:30:00+05','Asia/Karachi')$$,
  '42501', NULL,
  '(11) even the appointment.write-holding DOCTOR''s DIRECT INSERT is DENIED (42501) — '
  'api_book_appointment is the only writer, so its EXCLUDE-catching path cannot be side-stepped');

RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.appointments
     WHERE patient_id = 'b7000000-0000-0000-0000-000000000001'),
  1,
  '(12) … and NO row was created — still exactly the 1 owner-inserted row (asserted RLS-bypassed)');

-- ════════════════════════════════════════════════════════════════════════════
-- (13)-(14) [APPENDED] UPDATE — the SLOT-HIJACK attack: silently move someone else's
--           booked window. This is the prior build's named defect (ENGINEERING.md §11).
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000003","role":"authenticated"}', true);

SELECT throws_ok(
  $$UPDATE public.appointments
       SET start_time = timestamptz '2054-09-01 14:00:00+05',
           end_time   = timestamptz '2054-09-01 14:30:00+05'
     WHERE id = 'e7000000-0000-0000-0000-000000000001'$$,
  '42501', NULL,
  '(13) the doctor''s direct UPDATE repointing another patient''s booked window is DENIED (42501)');

RESET ROLE;
SELECT is(
  (SELECT start_time FROM public.appointments
     WHERE id = 'e7000000-0000-0000-0000-000000000001'),
  timestamptz '2054-09-01 09:00:00+05',
  '(14) … and the window is UNCHANGED — the slot was not hijacked (asserted RLS-bypassed)');

-- ════════════════════════════════════════════════════════════════════════════
-- (15)-(16) [APPENDED] DELETE — an appointment is a clinical-schedule record; removal is
--           a status flip (cancelled / entered-in-error), never a client DELETE.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000003","role":"authenticated"}', true);

SELECT throws_ok(
  $$DELETE FROM public.appointments WHERE id = 'e7000000-0000-0000-0000-000000000001'$$,
  '42501', NULL,
  '(15) the doctor''s direct DELETE of an appointment is DENIED (42501) — removal is a status flip');

RESET ROLE;
SELECT ok(
  EXISTS (SELECT 1 FROM public.appointments
          WHERE id = 'e7000000-0000-0000-0000-000000000001'),
  '(16) … and the row STILL EXISTS — the patient''s booking was not destroyed (RLS-bypassed)');

-- ════════════════════════════════════════════════════════════════════════════
-- (17)-(18) [APPENDED] D7-11 — the SECOND half of the LBF-5 fix, proven two ways.
--           (17) pins the catalog so the widening cannot be re-created by a future
--           policy. (18) proves it BEHAVIOURALLY against the only writer that still
--           exists: even an OWNER/DEFINER write cannot produce the NULL-org row that
--           made the widening exploitable. `proposed` is exempt from the timed-bounds
--           and wall-time CHECKs, so 23502 is the ONLY thing that can reject this row —
--           the assertion discriminates the NOT NULL from every other constraint.
-- ════════════════════════════════════════════════════════════════════════════
SELECT ok(
  (SELECT attnotnull FROM pg_attribute
    WHERE attrelid = 'public.appointments'::regclass AND attname = 'organization_id'),
  '(17) appointments.organization_id is NOT NULL at the catalog (D7-11) — has_facility_access(NULL) '
  'can never again be reached through this column');

SELECT throws_ok(
  $$INSERT INTO public.appointments (patient_id, organization_id, status)
    VALUES ('b7000000-0000-0000-0000-000000000001', NULL, 'proposed')$$,
  '23502', NULL,
  '(18) even an OWNER-level (DEFINER-equivalent) INSERT with a NULL organization_id is REJECTED '
  '(23502) — no future RPC can re-create the exploitable row');

-- ════════════════════════════════════════════════════════════════════════════
-- (19) [APPENDED] M-006, the fix-everywhere check expressed as an INVARIANT rather than
--      a list: no policy left on THIS table can reach authz.has_facility_access at all,
--      through organization_id or any other column. A future reviewer adding a policy
--      that re-introduces the widening turns this RED.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT count(*)::int FROM pg_policies
    WHERE schemaname='public' AND tablename='appointments'
      AND (coalesce(qual,'') || ' ' || coalesce(with_check,'')) LIKE '%has_facility_access%'),
  0,
  '(19) NO remaining policy on public.appointments references authz.has_facility_access — the '
  'widening is unreachable from this table''s RLS, not merely NULL-guarded (M-006)');

-- ════════════════════════════════════════════════════════════════════════════
-- (20)-(21) [APPENDED] Reads are intact — we did not over-revoke. (21) is the one the
--           07-08 realtime today-view depends on.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT lives_ok(
  $$SELECT count(*) FROM public.appointments$$,
  '(20) the pharmacist''s direct SELECT does NOT raise — only writes were revoked');

SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT is(
  (SELECT count(*)::int FROM public.appointments
     WHERE patient_id = 'b7000000-0000-0000-0000-000000000001'),
  1,
  '(21) the PATIENT (self) still SELECTs their own appointment through p_appointments_select — '
  'the read path the 07-08 realtime subscription rides survives the revoke');

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
