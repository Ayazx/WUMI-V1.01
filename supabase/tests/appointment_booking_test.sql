-- ════════════════════════════════════════════════════════════════════════════
-- Phase-7 Scheduling & Atomic Booking — THE BOOKING / LIFECYCLE SUITE
-- (APPT-01 / APPT-02).
-- ════════════════════════════════════════════════════════════════════════════
-- STATUS: FULLY GREENED — no `skip()` remains in this file. Plan 07-04 (wave 2)
-- flipped its own rows 1-6 and APPENDED 13 more (25-37) in section (e), so plan(24)
-- became plan(37). Plan 07-08 (wave 3) then flipped rows 7-9 and APPENDED 12 more
-- (38-49) in section (f), so plan(37) became plan(49). Plan 07-05 (wave 4) then
-- flipped rows 10-17 and APPENDED 9 more (50-58) in section (g), so plan(49) became
-- plan(58). Plan 07-06 (wave 5) then flipped rows 18-24 and APPENDED 10 more (59-68)
-- in section (h), so plan(58) became plan(68). Plan 07-17 (wave 8) then APPENDED 9
-- more (69-77) in section (i) — the founder-directed proxy read branch (`…0123` /
-- DF-110) and its M-048 delta re-audit — so plan(68) became plan(77) — and 7 more
-- (78-84) in section (j), the AUDITED patient-label read (DF-114), so plan(77)
-- became plan(84).
--
-- ⚠ M-025: a skipped row reports NOTHING, not PASS — and `supabase test db` runs
--   pg_prove in SUMMARY mode, which NEVER prints the SKIP directive, so grepping its
--   OUTPUT returns 0 whether there are 0 skipped rows or 14. Count them from SOURCE
--   instead, with a grep for the pgTAP skip() call. That count is now 0 for this file.
--
--   ⚠⚠ AND DO NOT SPELL THAT NEEDLE OUT HERE. This comment is inside the very file the
--   gate greps, so writing the literal call would make the count report 1 with zero
--   skipped rows present — a FALSE RED manufactured by the documentation of the check.
--   (Caught exactly that way while writing this header; M-025's inverse limb, which is
--   why the rule says to build such a needle categorically and never write the
--   forbidden literal into the file it gates.)
--
-- ── WHO FLIPS WHAT, IN WAVE ORDER ───────────────────────────────────────────
--   07-04 (wave 2) — the DDL: partial EXCLUDE + the D7-15 CHECKs → rows 1-6 ✅ DONE
--                    (+ appended 25-37, section (e))
--   07-08 (wave 3) — the provider read path (D7-33)              → rows 7-9 ✅ DONE
--                    (+ appended 38-49, section (f))
--   07-05 (wave 4) — `api_book_appointment` + the window gate     → rows 10-17 ✅ DONE
--                    (+ appended 50-58, section (g))
--   07-06 (wave 5) — cancel / reschedule / arrive / fulfilled     → rows 18-24 ✅ DONE
--                    (+ appended 59-68, section (h))
--
-- ── THE SIBLING-WRITER RULE, NOW DISCHARGED ─────────────────────────────────
-- Rows 12 / 14 / 15 / 16 / 17 each prove a rule that BOTH writers of
-- public.appointments must carry (the ONE window rule, the staff-only overbook,
-- the non-blank reason, D7-26 wall time), and they were flipped against
-- api_book_appointment ONLY. Section (h) carries the api_reschedule_appointment
-- instance of each — a gate added to one writer leaves the sibling path open
-- (M-006), and the reschedule instance is where the round-3 review finding
-- actually bit. The map, so a future editor of either writer knows what to keep
-- in step:
--     the ONE window rule      (12, 13) → (20), (64)
--     the staff-only overbook  (15)     → (21b), (59)
--     the non-blank reason     (14)     → (61)
--     the sanctioned overbook  (16)     → (60)
--     D7-26 stored wall time   (17)     → (63)
-- Anything added to ONE of the two writers from here on needs its twin row.
--
-- Each of those plans FLIPS its own scaffolded rows (leaving `plan(N)` alone
-- while it does), then APPENDs whatever extra assertions it needs and bumps
-- `plan(N)` by exactly that many. Never bump the plan for a flip — the count
-- must equal the assertions actually run or the file fails its own plan line
-- (the audit_trigger_gate_test rule, written by 06-03, is the ground truth).
-- 07-04 appended at the END of the file so every existing `W0 (n)` label keeps
-- its original ordinal in the TAP stream.
--
-- ── SCOPE NOTE — what does NOT live here ────────────────────────────────────
--   • The genuine two-session concurrency proof is `race/appointment_booking_race.sh`
--     (pgTAP runs inside BEGIN/ROLLBACK — a second session cannot see this
--     transaction's uncommitted fixtures, and dblink is unavailable to the role
--     `supabase test db` runs as; both MEASURED on this stack, see that file's
--     header). This suite proves the SEQUENTIAL shape only.
--   • The direct-DML write boundary (D7-12) is `appointment_write_boundary_test.sql`.
--   • Availability / free-slot projection is `availability_test.sql`.
--   • Specialty discovery is `specialty_discovery_test.sql`.
--
-- ── WHY EVERY WRITE BELOW IS AN OWNER WRITE ─────────────────────────────────
-- `…0112` made public.appointments RPC-only: `authenticated` holds SELECT and
-- nothing else. `supabase test db` connects as `postgres`, which OWNS the table,
-- so these INSERTs stand in for exactly what a SECURITY DEFINER RPC will do — and
-- they are now the ONLY way a row can exist. That is the point: the constraints
-- asserted here are the LAST line of defence, the one that survives a bug in every
-- caller (SC#2 says double-booking is *structurally* impossible, not "prevented by
-- the RPC"). The RPC-level assertions live in rows 10-17.
--
-- Source of every row below: `07-VALIDATION.md` § Per-Task Verification Map.
-- All timestamps are explicit-offset literals (M-027: never a local-tz value
-- compared against a server-tz now()).
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(95);

-- ════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained → cloud-portable). Prefixes a8…/f8…/b8…/c8…/e8…
--   a8…01/02/03  auth users: the patient, doctor #1, doctor #2.
--   f8…01        the facility (Asia/Karachi by …0113's default).
--   b8…01        the patient.
--   c8…01        practitioner #1 — the calendar every group below contends for.
--   c8…02        practitioner #2 — proves the constraint is PER PRACTITIONER (DF-93).
--   e8…01        the base booked appointment, 2054-10-01 09:00-09:30 PKT.
-- Each behaviour group uses its OWN DATE on c8…01 so the groups cannot interfere:
--   10-01 rows 1/2/3 · 10-02 row 4 · 10-03 rejections · 10-04 row 6 · 10-05 no-show
--   · 10-06 fulfilled-still-blocks.
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000001','authenticated','authenticated','book_patient@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000002','authenticated','authenticated','book_doctor1@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000003','authenticated','authenticated','book_doctor2@test.wumi'),
  -- 07-08 (wave 3) — the provider-read actor set. Every one of them exists to make ONE
  -- denial non-vacuous; see the (b)-section header below.
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000004','authenticated','authenticated','book_otherdoctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000005','authenticated','authenticated','book_unaffiliated@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000006','authenticated','authenticated','book_suspended@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000007','authenticated','authenticated','book_receptionist@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('f8000000-0000-0000-0000-000000000001','Booking Constraint Test Clinic'),
  ('f8000000-0000-0000-0000-000000000002','Booking Other Clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a8000000-0000-0000-0000-000000000002','f8000000-0000-0000-0000-000000000001','doctor'),
  ('a8000000-0000-0000-0000-000000000003','f8000000-0000-0000-0000-000000000001','doctor'),
  -- a8…04 is a doctor AT THE OTHER CLINIC — he genuinely holds appointment.write, just not here.
  ('a8000000-0000-0000-0000-000000000004','f8000000-0000-0000-0000-000000000002','doctor'),
  -- a8…06 is a doctor AT THIS CLINIC whose coarse status is flipped to 'pending' below.
  ('a8000000-0000-0000-0000-000000000006','f8000000-0000-0000-0000-000000000001','doctor'),
  -- a8…07 is a bare member of THIS clinic holding NO appointment.write (the D2-11 seam).
  ('a8000000-0000-0000-0000-000000000007','f8000000-0000-0000-0000-000000000001','pharmacist');
-- a8…05 gets NO membership row at all — the "no relationship to anything" caller.

-- The suspended provider. `authz.on_signup` created the row with status='active'; the coarse-status
-- CHECK admits only 'active'|'pending', so 'pending' IS this schema's inactive state (measured:
-- user_coarse_roles_status_check). authz.is_active() is what turns it into a refusal.
UPDATE authz.user_coarse_roles SET status = 'pending'
 WHERE user_id = 'a8000000-0000-0000-0000-000000000006';

INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('c8000000-0000-0000-0000-000000000001','a8000000-0000-0000-0000-000000000002','Bilal','Ahmed'),
  ('c8000000-0000-0000-0000-000000000002','a8000000-0000-0000-0000-000000000003','Sana','Iqbal'),
  ('c8000000-0000-0000-0000-000000000003','a8000000-0000-0000-0000-000000000004','Faisal','Raza'),
  ('c8000000-0000-0000-0000-000000000004','a8000000-0000-0000-0000-000000000005','Nadia','Khan');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b8000000-0000-0000-0000-000000000001','a8000000-0000-0000-0000-000000000001',
        authz.issue_app_id(),'Book','Subject','male','1987-02-03');

INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES
  ('e8000000-0000-0000-0000-000000000001','b8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001','booked',
   timestamptz '2054-10-01 09:00:00+05', timestamptz '2054-10-01 09:30:00+05','Asia/Karachi');

-- 07-08's OWN window, in a month no other group touches. Rows 7-9 run BEFORE section (e) and rows
-- 38-49 run AFTER it, so every read below is scoped to 2054-11-02 and its count is identical in
-- both positions. Without this the same assertion would mean different things at each end of the file.
INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone, description)
VALUES
  ('e8000000-0000-0000-0000-000000000009','b8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001','booked',
   timestamptz '2054-11-02 10:00:00+05', timestamptz '2054-11-02 10:30:00+05','Asia/Karachi',
   'Follow-up');

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) 07-04 (wave 2) — the constraint substrate: the partial EXCLUDE + D7-15 CHECKs
-- ══════════════════════════════════════════════════════════════════════════════

-- (1) THE GUARANTEE, sequential shape. The concurrent shape is the shell harness;
--     the TYPED slot_taken translation is appended by 07-05 (this row proves the
--     substrate that RPC catches).
SELECT throws_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-01 09:15:00+05', timestamptz '2054-10-01 09:45:00+05','Asia/Karachi')$$,
  '23P01', NULL,
  '(1) a SEQUENTIAL overlapping booking of the same practitioner+window is rejected with SQLSTATE '
  '23P01 (exclusion_violation, NOT 23505) — the substrate api_book_appointment translates into a '
  'typed slot_taken result (that half is appended by 07-05)');

-- (2) Half-open bounds.
SELECT lives_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-01 09:30:00+05', timestamptz '2054-10-01 10:00:00+05','Asia/Karachi')$$,
  '(2) BACK-TO-BACK booking is ALLOWED (09:00-09:30 then 09:30-10:00) — proves the range is built '
  'with half-open [) bounds and the second slot is not falsely blocked');

-- (3) The D7-05 bypass, WITH a reason. (The three no-reason refusals are rows 25-27.)
SELECT lives_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone,
       is_overbook, overbook_reason)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-01 09:15:00+05', timestamptz '2054-10-01 09:45:00+05','Asia/Karachi',
            true, 'walk-in emergency, consultant agreed')$$,
  '(3) an is_overbook=true row carrying a REAL reason BYPASSES the partial EXCLUDE predicate — the '
  'same 09:15-09:45 window row 1 was refused (D7-05). Rows 25-27 prove the flag alone is not a licence');

-- (4) D7-18 — a cancel frees the window immediately, no sweep, no vacuum wait.
INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES
  ('e8000000-0000-0000-0000-000000000002','b8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001','booked',
   timestamptz '2054-10-02 11:00:00+05', timestamptz '2054-10-02 11:30:00+05','Asia/Karachi');

UPDATE public.appointments
   SET status = 'cancelled', cancellation_reason = 'patient rescheduled by phone'
 WHERE id = 'e8000000-0000-0000-0000-000000000002';

SELECT lives_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-02 11:00:00+05', timestamptz '2054-10-02 11:30:00+05','Asia/Karachi')$$,
  '(4) a cancelled row FREES its window immediately (D7-18) — cancelled is outside the EXCLUDE '
  'predicate, so the identical window books again with no cleanup step');

-- (5) BYPASS PATH 1 of 2 (M-003 / RESEARCH LBF-3). Its pair — the NULL practitioner — is row 28.
SELECT throws_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-03 09:00:00+05', NULL, 'Asia/Karachi')$$,
  '23514', NULL,
  '(5) BYPASS PATH 1/2: a LIVE row with a NULL end_time is REJECTED by appointments_timed_bounds_chk '
  '— NOT because it would escape the constraint (tstzrange is NOT strict, so (NULL,NULL) is the '
  'UNIVERSAL range) but because it would BLOCK THE PRACTITIONER''S WHOLE CALENDAR. Path 2/2 = row 28');

-- (6) D7-17 — the reserved statuses cannot freeze a calendar.
INSERT INTO public.appointments
  (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES
  ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
   'c8000000-0000-0000-0000-000000000001','pending',
   timestamptz '2054-10-04 14:00:00+05', timestamptz '2054-10-04 14:30:00+05','Asia/Karachi');

INSERT INTO public.appointments
  (patient_id, organization_id, practitioner_id, status, desired_date)
VALUES
  ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
   'c8000000-0000-0000-0000-000000000001','waitlist', date '2054-10-04');

SELECT lives_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-04 14:00:00+05', timestamptz '2054-10-04 14:30:00+05','Asia/Karachi')$$,
  '(6) a pending row over the SAME window and a waitlist row for the SAME day do NOT block a real '
  'booking (D7-17) — both sit outside the EXCLUDE predicate''s status set, so a staff proposal '
  'cannot freeze a provider''s calendar without a confirmed patient');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) 07-08 (wave 3) — the provider read path (D7-33)  [FLIPPED by 07-08]
--
-- WHY THE DENIALS BELOW ARE NOT VACUOUS (M-003 / M-017). A DENY test passes
-- trivially if the refused caller was never privileged in the first place, so
-- every refusal here is paired with a PREMISE measured on the live schema:
--   a8…04  a doctor at f8…02 who GENUINELY HOLDS appointment.write — at his own
--          clinic. Row (38) proves that and then refuses him here.
--   a8…05  a practitioner with NO facility_memberships row anywhere.
--   a8…06  a doctor AT THIS CLINIC whose coarse status is 'pending'. Row (40)
--          proves the membership row exists and that his active twin IS admitted,
--          so the refusal is is_active(), not a missing membership.
--   a8…07  a bare member of THIS clinic with NO appointment.write — row (42)
--          proves the D7-07 receptionist branch actually FIRES for him, which is
--          also the honest disclosure of how wide that branch is.
-- The appended rows 38-49 carry those premises; 7-9 are the headline properties.
-- ══════════════════════════════════════════════════════════════════════════════

-- (7) The audited read path. Three facts in one row: the acting practitioner gets
--     his window, a provider at another facility gets ZERO rows through the same
--     call, and EXACTLY ONE audit READ row exists per successful call — the DENY
--     raises before the audit INSERT, so a refused call must leave no trace.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

SELECT set_config('wumi.t7_own',
  (public.api_get_provider_schedule(
     'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
     timestamptz '2054-11-02 00:00:00+05', timestamptz '2054-11-03 00:00:00+05'))::text, true);

SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000004","role":"authenticated"}', true);

SELECT set_config('wumi.t7_other',
  (public.api_get_provider_schedule(
     'c8000000-0000-0000-0000-000000000003','f8000000-0000-0000-0000-000000000002',
     timestamptz '2054-11-02 00:00:00+05', timestamptz '2054-11-03 00:00:00+05'))::text, true);

RESET ROLE;

SELECT is(
  array[
    jsonb_array_length((current_setting('wumi.t7_own')::jsonb)->'appointments'),
    jsonb_array_length((current_setting('wumi.t7_other')::jsonb)->'appointments'),
    (SELECT count(*)::int FROM authz.audit_log
      WHERE action = 'READ' AND new_data->>'op' = 'provider_schedule'
        AND actor_uid = 'a8000000-0000-0000-0000-000000000002'),
    (SELECT count(*)::int FROM authz.audit_log
      WHERE action = 'READ' AND new_data->>'op' = 'provider_schedule'
        AND actor_uid = 'a8000000-0000-0000-0000-000000000004')
  ],
  array[1, 0, 1, 1],
  '(7) api_get_provider_schedule returns the ACTING practitioner''s 1 row for the 2054-11-02 window, '
  'returns 0 rows for the other clinic''s doctor reading HIS OWN empty calendar, and each call wrote '
  'EXACTLY ONE audit READ row — the audited bracket, not the policy, is what records a provider read');

-- (8) THE M-017 DISCRIMINATING QUESTION. Not "does the branch exist" — that is
--     transcription, and it is exactly how D6-31 shipped a gate that was FALSE for
--     every real pharmacist. Measure the predicate against the live schema: it must
--     be TRUE for a REAL SEEDED DOCTOR and FALSE for a provider at another facility.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT set_config('wumi.t8_doctor',
  authz.provider_sees_appointment(
    'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001')::text, true);

SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT set_config('wumi.t8_other',
  authz.provider_sees_appointment(
    'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001')::text, true);

SELECT is(
  array[current_setting('wumi.t8_doctor')::boolean,
        current_setting('wumi.t8_other')::boolean],
  array[true, false],
  '(8) M-017: authz.provider_sees_appointment is genuinely TRUE for the REAL seeded doctor who owns '
  'practitioner c8…01 at f8…01, and FALSE for a real, active, appointment.write-holding doctor at '
  'f8…02 — the gate FIRES for the actor it admits and does not fire for the one it must not');

-- (9) THE REALTIME BOUNDARY, ASSERTED SERVER-SIDE (M-029). Postgres Changes evaluates
--     the TABLE's RLS per subscriber, so the SELECT below — run AS `authenticated`
--     with the subscriber's claims — IS the boundary a subscription rides. The live
--     PUSH stays a MANUAL-ONLY leg: the pump clock is not socket I/O, and DF-91 is
--     what proved that leg has to actually be walked.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT set_config('wumi.t9_doctor',
  (SELECT count(*) FROM public.appointments
    WHERE id = 'e8000000-0000-0000-0000-000000000009')::text, true);

SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT set_config('wumi.t9_other',
  (SELECT count(*) FROM public.appointments
    WHERE id = 'e8000000-0000-0000-0000-000000000009')::text, true);

RESET ROLE;

SELECT is(
  array[current_setting('wumi.t9_doctor')::int,
        current_setting('wumi.t9_other')::int,
        (SELECT count(*)::int FROM pg_publication_tables
          WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='appointments')],
  array[1, 0, 1],
  '(9) the realtime boundary, server-side: the scoped doctor''s OWN direct SELECT (what a '
  'postgres_changes subscriber''s RLS evaluation performs) returns the row, the other clinic''s '
  'doctor sees 0 of it, and public.appointments IS in supabase_realtime so a subscription exists '
  'to be bounded at all');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) 07-05 (wave 4) — api_book_appointment + the server-side window gate
--     Rows marked BOTH WRITERS are ALSO owned by 07-06's api_reschedule_appointment:
--     a gate added to only one writer of public.appointments leaves the sibling
--     path open (M-006 — enumerate every writer in the SAME edit).
-- ══════════════════════════════════════════════════════════════════════════════

-- ── Section-(c) fixtures. Everything here is NEW and lives in DECEMBER 2026, a month no other
--    section touches, so flipping these rows cannot disturb (a)/(b)/(e)/(f).
--
--    THE PUBLISHED GRID is the hard precondition for every row below: without it the window gate
--    refuses EVERYTHING and each DENY would pass vacuously (the exact M-017 shape). One template
--    rule PER WEEKDAY (09:00-13:00 local, 30-minute slots) so the suite is deterministic whatever
--    day it runs, plus ONE `closed` override for the day_closed leg. c8…02 gets the same grid so
--    the D7-04 row (52) is a real booking rather than another refusal.
--
--    b8…02 / b8…03 are DEPENDENTS (user_id NULL — a child has no account); b8…04 is an unrelated
--    adult patient with no account and no relationship, which is what makes row (53) non-vacuous.
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES
  ('b8000000-0000-0000-0000-000000000002', NULL, authz.issue_app_id(),'Dep','Active','female','2019-05-04'),
  ('b8000000-0000-0000-0000-000000000003', NULL, authz.issue_app_id(),'Dep','Inactive','male','2017-08-19'),
  ('b8000000-0000-0000-0000-000000000004', NULL, authz.issue_app_id(),'Unrelated','Adult','female','1979-03-11');

INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status) VALUES
  ('b8000000-0000-0000-0000-000000000002','a8000000-0000-0000-0000-000000000001','child','active'),
  ('b8000000-0000-0000-0000-000000000003','a8000000-0000-0000-0000-000000000001','child','inactive');

INSERT INTO public.practitioner_availability
  (practitioner_id, organization_id, weekday, starts_at_local, ends_at_local, slot_minutes, effective_from)
SELECT p.id, 'f8000000-0000-0000-0000-000000000001',
       g, time '09:00', time '13:00', 30, date '2026-01-01'
FROM generate_series(0,6) g
CROSS JOIN (VALUES ('c8000000-0000-0000-0000-000000000001'::uuid),
                   ('c8000000-0000-0000-0000-000000000002'::uuid)) AS p(id);

INSERT INTO public.practitioner_availability_overrides
  (practitioner_id, organization_id, override_date, kind, reason)
VALUES ('c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
        date '2054-12-25','closed','Quaid-e-Azam Day — clinic shut');

-- (10) D7-08 PROXY. The allow and the deny in one row, plus the audit evidence. The deny is
--      captured through a DO block rather than throws_ok because it has to sit beside the allow:
--      a refusal that passes while the ALLOW is also broken would prove nothing.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t10_ok', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000002','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-09 09:00:00+05', timestamptz '2054-12-09 09:30:00+05'))::text, true);

DO $do10$
BEGIN
  PERFORM public.api_book_appointment(
    'b8000000-0000-0000-0000-000000000003','c8000000-0000-0000-0000-000000000001',
    'f8000000-0000-0000-0000-000000000001',
    timestamptz '2054-12-09 10:00:00+05', timestamptz '2054-12-09 10:30:00+05');
  PERFORM set_config('wumi.t10_deny', 'NO_REFUSAL', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('wumi.t10_deny', SQLSTATE || '/' || SQLERRM, true);
END
$do10$;

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.t10_ok')::jsonb->>'booked',
    current_setting('wumi.t10_ok')::jsonb->>'for_dependent',
    current_setting('wumi.t10_deny'),
    (SELECT count(*)::text FROM authz.audit_log
      WHERE new_data->>'op' = 'book'
        AND table_name = 'patients'
        AND row_pk     = 'b8000000-0000-0000-0000-000000000002'
        AND actor_uid  = 'a8000000-0000-0000-0000-000000000001'
        AND (new_data->>'for_dependent')::boolean),
    (SELECT count(*)::text FROM public.appointments
      WHERE patient_id = 'b8000000-0000-0000-0000-000000000003')
  ],
  array['true','true','P0001/not_authorized','1','0'],
  '(10) D7-08: the guardian books for the dependent carrying an ACTIVE patient_relationships row '
  'and is REFUSED for the INACTIVE one, and exactly ONE op=''book'' audit row is filed against the '
  'DEPENDENT recording the BOOKER (a8…01) and the proxy flag — so a booking made on someone''s '
  'behalf appears in THEIR access history naming who did it, which the table-level trigger row '
  '(filed against the appointment, carrying no proxy flag) cannot express');

-- (11) THE WINDOW GATE, patient path — each DENY asserting its TYPED detail, not merely "no".
--      The free-times list is ADVISORY and client-side (…0115); this is the server refusing an
--      arbitrary window that never went near that list.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t11_a', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-02 09:10:00+05', timestamptz '2054-12-02 09:40:00+05'))::text, true);

SELECT set_config('wumi.t11_b', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-25 09:00:00+05', timestamptz '2054-12-25 09:30:00+05'))::text, true);

SELECT set_config('wumi.t11_c', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-02 09:00:00+05', timestamptz '2054-12-02 09:20:00+05'))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.t11_a')::jsonb->>'reason', current_setting('wumi.t11_a')::jsonb->>'detail',
    current_setting('wumi.t11_b')::jsonb->>'reason', current_setting('wumi.t11_b')::jsonb->>'detail',
    current_setting('wumi.t11_c')::jsonb->>'reason', current_setting('wumi.t11_c')::jsonb->>'detail',
    -- The two contested DAYS only. A wider span would sweep in row (10)'s legitimate 2054-12-09
    -- booking and turn this cell into a count of unrelated work.
    (SELECT count(*)::text FROM public.appointments
      WHERE practitioner_id = 'c8000000-0000-0000-0000-000000000001'
        AND ((start_time >= timestamptz '2054-12-02 00:00:00+05'
              AND start_time <  timestamptz '2054-12-03 00:00:00+05')
          OR (start_time >= timestamptz '2054-12-25 00:00:00+05'
              AND start_time <  timestamptz '2054-12-26 00:00:00+05')))
  ],
  array['not_bookable','off_template',
        'not_bookable','day_closed',
        'not_bookable','bad_duration',
        '0'],
  '(11) WINDOW GATE (patient): a 09:10 start on a 09:00/30-minute grid is off_template, a '
  'kind=''closed'' override day is day_closed, and a 20-minute request on a 30-minute grid is '
  'bad_duration — each a TYPED result rather than a raw SQLSTATE, and NO row was written by any of '
  'the three');

-- (12) THE AVAILABILITY DoS, and the assertion that discriminates it. An is_overbook=false row is
--      INSIDE the …0114 predicate, so ONE accepted 09:00-21:00 self-booking would make the
--      per-practitioner EXCLUDE refuse every other booking that day. The last two cells are the
--      proof it did not happen: the day's grid is still FULL and nothing on it is taken.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t12', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-03 09:00:00+05', timestamptz '2054-12-03 21:00:00+05'))::text, true);

SELECT set_config('wumi.t12_slots',
  jsonb_array_length(public.api_get_available_slots(
    'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
    date '2054-12-03'))::text, true);

SELECT set_config('wumi.t12_taken',
  (SELECT count(*) FROM jsonb_array_elements(public.api_get_available_slots(
     'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
     date '2054-12-03')) e WHERE (e.value->>'taken')::boolean)::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.t12')::jsonb->>'booked',
    current_setting('wumi.t12')::jsonb->>'reason',
    (SELECT count(*)::text FROM public.appointments
      WHERE practitioner_id = 'c8000000-0000-0000-0000-000000000001'
        AND start_time >= timestamptz '2054-12-03 00:00:00+05'
        AND start_time <  timestamptz '2054-12-04 00:00:00+05'),
    current_setting('wumi.t12_slots'),
    current_setting('wumi.t12_taken')
  ],
  array['false','not_bookable','0','8','0'],
  '(12) THE WHOLE-DAY DoS IS REFUSED (07-06 restates this row for api_reschedule_appointment): a '
  '09:00-21:00 patient booking is rejected, no row lands, and the practitioner''s 2054-12-03 grid '
  'still offers all 8 slots with ZERO taken — one legitimate-looking call cannot blanket a '
  'doctor''s calendar through the EXCLUDE predicate');

-- (13) …AND STAFFHOOD IS NOT A BYPASS. a8…07 is a bare active member of f8…01 holding NO
--      appointment.write and owning NO practitioner row — row (42) proves that is enough to reach
--      the STAFF-PATH, because authz.has_facility_access has no permission check. His
--      is_overbook=false rows sit inside exactly the same predicate a patient's do, so the window
--      rule gates him identically. THESE TWO CELLS FAIL AGAINST A PATIENT-ONLY WINDOW GATE.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000007","role":"authenticated"}', true);

SELECT set_config('wumi.t13_a', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-04 09:10:00+05', timestamptz '2054-12-04 09:40:00+05'))::text, true);

SELECT set_config('wumi.t13_b', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-04 09:00:00+05', timestamptz '2054-12-04 21:00:00+05'))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.t13_a')::jsonb->>'booked',
    current_setting('wumi.t13_a')::jsonb->>'detail',
    current_setting('wumi.t13_b')::jsonb->>'booked',
    current_setting('wumi.t13_b')::jsonb->>'detail',
    (SELECT count(*)::text FROM public.appointments
      WHERE practitioner_id = 'c8000000-0000-0000-0000-000000000001'
        AND start_time >= timestamptz '2054-12-04 00:00:00+05'
        AND start_time <  timestamptz '2054-12-05 00:00:00+05')
  ],
  array['false','off_template','false','bad_duration','0'],
  '(13) WINDOW GATE (STAFF TOO): the bare facility member who reaches the STAFF-PATH is refused for '
  'BOTH an off-template start and a whole-day window while is_overbook=false, and writes nothing — '
  'because an is_overbook=false row is INSIDE the …0114 predicate no matter who created it. A gate '
  'guarded by a patient-only condition turns both of these cells RED');

-- (14) THE FLAG ALONE IS NOT A LICENCE (D7-05), enforced in the RPC as well as in the CHECK. A
--      staff caller who sets it with a blank reason is REFUSED rather than silently downgraded to
--      an ordinary booking, and — the discriminating cell — NO row exists outside the predicate.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000007","role":"authenticated"}', true);

SELECT set_config('wumi.t14_a', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-05 09:00:00+05', timestamptz '2054-12-05 09:30:00+05',
  true, ''))::text, true);

SELECT set_config('wumi.t14_b', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-05 09:00:00+05', timestamptz '2054-12-05 09:30:00+05',
  true, '   '))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.t14_a')::jsonb->>'reason',
    current_setting('wumi.t14_b')::jsonb->>'reason',
    (SELECT count(*)::text FROM public.appointments
      WHERE practitioner_id = 'c8000000-0000-0000-0000-000000000001'
        AND start_time >= timestamptz '2054-12-05 00:00:00+05'
        AND start_time <  timestamptz '2054-12-06 00:00:00+05'),
    (SELECT count(*)::text FROM public.appointments WHERE is_overbook AND overbook_reason IS NULL)
  ],
  array['overbook_reason_required','overbook_reason_required','0','0'],
  '(14) a staff overbook with an EMPTY or WHITESPACE-ONLY reason is REFUSED with the typed '
  'overbook_reason_required (07-06 restates this row for the reschedule writer), leaves NO row on '
  'that day, and leaves NO reason-less row outside the EXCLUDE predicate anywhere — the column '
  'receives the VALIDATED v_overbook_ok, never the raw parameter');

-- (15) OVERBOOK IS STAFF-ONLY (D7-05 / T-07-13d). Without this refusal a patient escapes the
--      EXCLUDE predicate with one extra POST field and double-books the practitioner at will,
--      defeating APPT-02 — the phase's headline criterion — with no privilege at all.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t15', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-06 09:00:00+05', timestamptz '2054-12-06 09:30:00+05',
  true, 'I would like to be seen anyway'))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.t15')::jsonb->>'booked',
    current_setting('wumi.t15')::jsonb->>'reason',
    current_setting('wumi.t15')::jsonb->>'detail',
    (SELECT count(*)::text FROM public.appointments
      WHERE is_overbook AND patient_id = 'b8000000-0000-0000-0000-000000000001'
        AND start_time >= timestamptz '2054-12-06 00:00:00+05'
        AND start_time <  timestamptz '2054-12-07 00:00:00+05')
  ],
  array['false','not_authorized','overbook_staff_only','0'],
  '(15) a PATIENT passing p_is_overbook=true — even with a plausible reason, and even on a window '
  'that IS on the grid — is REFUSED overbook_staff_only and produces NO row outside the EXCLUDE '
  'predicate (07-06 restates this row for api_reschedule_appointment, which is where the round-3 '
  'finding actually bit)');

-- (16) …and the sanctioned overbook DOES work, deliberately on a window that is BOTH off-grid AND
--      already occupied — so the row proves the bypass skips the window gate AND the EXCLUDE, and
--      that the reason is audited (D7-05's whole accountability story).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t16_base', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-07 09:00:00+05', timestamptz '2054-12-07 09:30:00+05'))::text, true);

SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000007","role":"authenticated"}', true);

SELECT set_config('wumi.t16_over', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-07 09:10:00+05', timestamptz '2054-12-07 09:55:00+05',
  true, '  walk-in emergency, consultant agreed  '))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.t16_base')::jsonb->>'booked',
    current_setting('wumi.t16_over')::jsonb->>'booked',
    current_setting('wumi.t16_over')::jsonb->>'is_overbook',
    (SELECT overbook_reason FROM public.appointments
      WHERE id = (current_setting('wumi.t16_over')::jsonb->>'id')::uuid),
    (SELECT new_data->>'overbook_reason' FROM authz.audit_log
      WHERE new_data->>'op' = 'book'
        AND new_data->>'appointment_id' = current_setting('wumi.t16_over')::jsonb->>'id'),
    (SELECT count(*)::text FROM public.appointments
      WHERE practitioner_id = 'c8000000-0000-0000-0000-000000000001'
        AND start_time >= timestamptz '2054-12-07 00:00:00+05'
        AND start_time <  timestamptz '2054-12-08 00:00:00+05')
  ],
  array['true','true','true',
        'walk-in emergency, consultant agreed',
        'walk-in emergency, consultant agreed',
        '2'],
  '(16) the SANCTIONED overbook: staff + the flag + a real reason books a window that is BOTH '
  'off-grid AND overlapping an existing booking — so it demonstrably bypasses the window gate and '
  'the EXCLUDE — and the trimmed reason is stored on the row AND carried on the op=''book'' audit '
  'record (07-06 restates this row for the reschedule writer)');

-- (17) D7-26 END TO END on the write path. The writer supplies `timezone` and ONLY `timezone`
--      (naming either generated column raises 428C9 — row (31)), so this is the assertion that the
--      wall time a patient actually chose is recoverable from stored data after any future
--      zone-rule change, rather than being re-derived from today's UTC offset.
SELECT is(
  array[
    (SELECT timezone FROM public.appointments
      WHERE id = (current_setting('wumi.t10_ok')::jsonb->>'id')::uuid),
    (SELECT start_time_local::text FROM public.appointments
      WHERE id = (current_setting('wumi.t10_ok')::jsonb->>'id')::uuid),
    (SELECT end_time_local::text FROM public.appointments
      WHERE id = (current_setting('wumi.t10_ok')::jsonb->>'id')::uuid),
    (SELECT ((start_time AT TIME ZONE timezone) = start_time_local
             AND (end_time AT TIME ZONE timezone) = end_time_local)::text
       FROM public.appointments
      WHERE id = (current_setting('wumi.t10_ok')::jsonb->>'id')::uuid)
  ],
  array['Asia/Karachi','2054-12-09 09:00:00','2054-12-09 09:30:00','true'],
  '(17) D7-26 on the BOOK path (07-06 restates it for the reschedule path): the row carries the '
  'facility''s IANA zone and both GENERATED wall-time columns, each consistent with the stored '
  'instant — 09:00 PKT is stored as 09:00 local even though the instant is 04:00Z');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) 07-06 (wave 5) — cancel / reschedule / arrive / no-show / fulfilled
--     [FLIPPED by 07-06; the appended instances are rows 59-68, section (h)]
--
-- ── Section-(d) fixtures: a FULLY SEPARATE COHORT, and that is deliberate ─────
-- Everything here is new — its own facility (f8…0a), its own practitioner
-- (c8…05), its own patients (b8…05-0a), its own actors (a8…08/09) and its own
-- month (JANUARY 2027, which no other section touches). Three reasons, none of
-- them tidiness:
--   1. Row (58) — which runs AFTER this section — asserts that every appointment
--      carrying booked_by_uid IN (a8…01, a8…07) has a matching op='book' audit
--      record. A reschedule legitimately files op='reschedule' instead, so
--      performing one as those actors would turn (58) RED for a correct writer.
--      A separate cohort keeps each writer's accounting honest; row (68) is this
--      section's own equivalent of (58).
--   2. `api_arrive_appointment` RESUMES the caller's open encounter for
--      (patient, facility, recorded_by) — the DF-57 bootstrap. Two rows sharing a
--      patient would therefore share an ENCOUNTER, and finalizing in one row
--      would flip the other row's appointment. Each encounter-touching row gets
--      its own patient so that coupling cannot exist.
--   3. Sections (e)/(f)/(g) still run after this one; a shared practitioner or
--      month would make their day-scoped counts mean something different.
--
--   b8…05 reschedule/cancel/no-show subject · b8…06 the cross-patient VICTIM ·
--   b8…07 the fulfilled subject · b8…08 the row-(23) attacker's own patient ·
--   b8…09 the arrive/link subject · b8…0a the walk-in + not-resurrected subject.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000008','authenticated','authenticated','lifecycle_patient@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000009','authenticated','authenticated','lifecycle_doctor@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('f8000000-0000-0000-0000-00000000000a','Lifecycle Clinic'),
  -- f8…0b exists ONLY so row (23) can vary the FACILITY while holding the PATIENT constant.
  -- Without it the trigger's organization_id limb is never exercised: every cross-patient case is
  -- already refused by the patient_id limb, so dropping the org equality would leave the suite
  -- GREEN (M-042 — one family covered is proof the technique works, not proof of coverage).
  ('f8000000-0000-0000-0000-00000000000b','Lifecycle Second Site');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a8000000-0000-0000-0000-000000000009','f8000000-0000-0000-0000-00000000000a','doctor');

INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('c8000000-0000-0000-0000-000000000005','a8000000-0000-0000-0000-000000000009','Lifecycle','Doc');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('b8000000-0000-0000-0000-000000000005','a8000000-0000-0000-0000-000000000008',authz.issue_app_id(),'Life','Cycle','male','1990-01-01'),
  ('b8000000-0000-0000-0000-000000000006',NULL,authz.issue_app_id(),'Victim','Patient','female','1985-06-06'),
  ('b8000000-0000-0000-0000-000000000007',NULL,authz.issue_app_id(),'Fulfilled','Subject','male','1978-04-02'),
  ('b8000000-0000-0000-0000-000000000008',NULL,authz.issue_app_id(),'Attacker','Own','female','1992-11-30'),
  ('b8000000-0000-0000-0000-000000000009',NULL,authz.issue_app_id(),'Arrive','Subject','male','2001-09-14'),
  ('b8000000-0000-0000-0000-00000000000a',NULL,authz.issue_app_id(),'Walkin','Subject','female','1969-12-25');

-- The published grid — the hard precondition for every window assertion below. Without it the
-- window gate refuses EVERYTHING and every DENY would pass vacuously (the M-017 shape).
INSERT INTO public.practitioner_availability
  (practitioner_id, organization_id, weekday, starts_at_local, ends_at_local, slot_minutes, effective_from)
SELECT 'c8000000-0000-0000-0000-000000000005','f8000000-0000-0000-0000-00000000000a',
       g, time '09:00', time '13:00', 30, date '2026-01-01'
FROM generate_series(0,6) g;

-- One `closed` override, for row (64)'s day_closed leg.
INSERT INTO public.practitioner_availability_overrides
  (practitioner_id, organization_id, override_date, kind, reason)
VALUES ('c8000000-0000-0000-0000-000000000005','f8000000-0000-0000-0000-00000000000a',
        date '2055-01-20','closed','Lifecycle clinic shut');

-- (18) D7-16 LINKAGE, and the LBF-10 race guarantee in the same row. The reschedule is not a
--      status flip: it CANCELS one row and CREATES another, linked by previous_appointment_id
--      (FHIR R5 Appointment.previousAppointment). The last three cells are the guarantee: when the
--      replacement INSERT loses to a conflicting live row it raises 23P01 INSIDE the shared
--      exception block, which unwinds the cancel WITH it — so the patient still has an appointment.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000008","role":"authenticated"}', true);

SELECT set_config('wumi.d18_orig', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-04 09:00:00+05', timestamptz '2055-01-04 09:30:00+05',
  false, NULL, 'Original purpose')->>'id'), true);

SELECT set_config('wumi.d18_moved', (public.api_reschedule_appointment(
  current_setting('wumi.d18_orig')::uuid,
  timestamptz '2055-01-04 11:00:00+05', timestamptz '2055-01-04 11:30:00+05'))::text, true);

-- The race leg, on its OWN day. The blocker is another patient's live booking at the target.
SELECT set_config('wumi.d18_race', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-05 09:00:00+05', timestamptz '2055-01-05 09:30:00+05')->>'id'), true);

RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000009","role":"authenticated"}', true);

SELECT set_config('wumi.d18_blocker', (public.api_book_appointment(
  'b8000000-0000-0000-0000-00000000000a','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-05 10:00:00+05', timestamptz '2055-01-05 10:30:00+05')->>'id'), true);

SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000008","role":"authenticated"}', true);

SELECT set_config('wumi.d18_lost', (public.api_reschedule_appointment(
  current_setting('wumi.d18_race')::uuid,
  timestamptz '2055-01-05 10:00:00+05', timestamptz '2055-01-05 10:30:00+05'))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.d18_moved')::jsonb->>'rescheduled',
    current_setting('wumi.d18_moved')::jsonb->>'previous_appointment_id',
    -- the superseded row LEFT the occupying set and says why
    (SELECT status              FROM public.appointments WHERE id = current_setting('wumi.d18_orig')::uuid),
    (SELECT cancellation_reason FROM public.appointments WHERE id = current_setting('wumi.d18_orig')::uuid),
    -- the description carries across, so the replacement is the SAME appointment moved
    (SELECT description FROM public.appointments
      WHERE id = (current_setting('wumi.d18_moved')::jsonb->>'id')::uuid),
    -- …and the race leg: typed refusal, and the ORIGINAL IS STILL BOOKED
    current_setting('wumi.d18_lost')::jsonb->>'rescheduled',
    current_setting('wumi.d18_lost')::jsonb->>'reason',
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d18_race')::uuid),
    -- exactly one live row still occupies the contested window: the blocker's
    (SELECT count(*)::text FROM public.appointments
      WHERE practitioner_id = 'c8000000-0000-0000-0000-000000000005'
        AND start_time = timestamptz '2055-01-05 10:00:00+05'
        AND status IN ('booked','arrived','fulfilled'))
  ],
  array['true', current_setting('wumi.d18_orig'),
        'cancelled','rescheduled',
        'Original purpose',
        'false','slot_taken','booked',
        '1'],
  '(18) D7-16: a reschedule CANCELS the original (cancellation_reason=''rescheduled'', so it leaves '
  'the EXCLUDE predicate) and CREATES a replacement carrying previous_appointment_id — and when the '
  'replacement LOSES the race it returns the typed slot_taken while THE ORIGINAL IS STILL `booked`. '
  'That last cell is RESEARCH LBF-10''s guarantee: the cancel and the INSERT share ONE exception '
  'block, so a 23P01 unwinds BOTH and the patient is never left with nothing');

-- (19) ELIGIBLE-STATUS PRECONDITIONS. A `fulfilled` row is a COMPLETED CLINICAL VISIT. Without
--      these preconditions a reschedule would flip it to `cancelled` — the same destruction row
--      (21) guards against, arriving through the eligibility door instead — and a cancel would
--      erase a visit that demonstrably happened, freeing a window history says was used.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000009","role":"authenticated"}', true);

SELECT set_config('wumi.d19_appt', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000007','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-08 09:00:00+05', timestamptz '2055-01-08 09:30:00+05')->>'id'), true);

SELECT set_config('wumi.d19_enc',
  (public.api_arrive_appointment(current_setting('wumi.d19_appt')::uuid))->>'encounter_id', true);

SELECT set_config('wumi.d19_fin',
  (public.api_finalize_encounter(current_setting('wumi.d19_enc')::uuid))::text, true);

SELECT set_config('wumi.d19_resched', (public.api_reschedule_appointment(
  current_setting('wumi.d19_appt')::uuid,
  timestamptz '2055-01-08 11:00:00+05', timestamptz '2055-01-08 11:30:00+05'))::text, true);

SELECT set_config('wumi.d19_cancel', (public.api_cancel_appointment(
  current_setting('wumi.d19_appt')::uuid, 'patient changed their mind'))::text, true);

RESET ROLE;

SELECT is(
  array[
    -- the premise: the appointment really did reach `fulfilled` through the clinical path
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d19_appt')::uuid),
    current_setting('wumi.d19_resched')::jsonb->>'reason',
    current_setting('wumi.d19_cancel')::jsonb->>'reason',
    -- …and NEITHER refusal moved it
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d19_appt')::uuid),
    -- no replacement row was conjured by the refused reschedule
    (SELECT count(*)::text FROM public.appointments
      WHERE previous_appointment_id = current_setting('wumi.d19_appt')::uuid)
  ],
  array['fulfilled','not_reschedulable','not_cancellable','fulfilled','0'],
  '(19) ELIGIBLE-STATUS: a `fulfilled` appointment is neither reschedulable nor cancellable — both '
  'return a TYPED refusal, it is STILL `fulfilled` afterwards, and no replacement row was created. '
  'The first cell is the premise (it genuinely reached fulfilled through arrive -> finalize), so '
  'the two refusals are the precondition working rather than a call that never did anything');

-- (20) THE ONE WINDOW RULE ON THE RESCHEDULE WRITER, STAFF PATH. This is the round-2 defect class:
--      a rule stated on one sibling but tested only on the other. a8…09 reaches the STAFF-PATH
--      (cell 1 measures it) and is NOT the patient — b8…05 belongs to a8…08 — so this is genuinely
--      the staff branch. An is_overbook=false row sits inside the …0114 predicate no matter who
--      wrote it, so an ungated staff whole-day reschedule would blanket the practitioner's day.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000008","role":"authenticated"}', true);

SELECT set_config('wumi.d20_orig', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-07 09:00:00+05', timestamptz '2055-01-07 09:30:00+05')->>'id'), true);

RESET ROLE;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000009","role":"authenticated"}', true);

-- Measured as the OWNER, because `authenticated` holds no USAGE on schema authz (the same reason
-- row (8) measures its predicate outside the role block). The helper reads auth.uid() from the
-- claims GUC, so the answer is about a8…09 either way.
SELECT set_config('wumi.d20_staff', authz.has_facility_access(
  'f8000000-0000-0000-0000-00000000000a')::text, true);

SET LOCAL ROLE authenticated;

SELECT set_config('wumi.d20_off', (public.api_reschedule_appointment(
  current_setting('wumi.d20_orig')::uuid,
  timestamptz '2055-01-07 09:10:00+05', timestamptz '2055-01-07 09:40:00+05'))::text, true);

SELECT set_config('wumi.d20_day', (public.api_reschedule_appointment(
  current_setting('wumi.d20_orig')::uuid,
  timestamptz '2055-01-07 09:00:00+05', timestamptz '2055-01-07 21:00:00+05'))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.d20_staff'),
    current_setting('wumi.d20_off')::jsonb->>'reason',
    current_setting('wumi.d20_off')::jsonb->>'detail',
    current_setting('wumi.d20_day')::jsonb->>'reason',
    current_setting('wumi.d20_day')::jsonb->>'detail',
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d20_orig')::uuid),
    -- nothing new landed on that day: still exactly the one original row
    (SELECT count(*)::text FROM public.appointments
      WHERE practitioner_id = 'c8000000-0000-0000-0000-000000000005'
        AND start_time >= timestamptz '2055-01-07 00:00:00+05'
        AND start_time <  timestamptz '2055-01-08 00:00:00+05')
  ],
  array['true','not_bookable','off_template','not_bookable','bad_duration','booked','1'],
  '(20) WINDOW GATE ON RESCHEDULE, STAFF TOO: the staff caller (cell 1 proves he reaches the '
  'STAFF-PATH) is refused for BOTH an off-template start and a whole-day window while '
  'is_overbook=false, each with a TYPED detail — and THE ORIGINAL IS STILL `booked` with no new row '
  'on the day. A gate wrapped in a patient-only condition turns cells 2-5 RED; a gate placed AFTER '
  'the cancel turns cell 6 RED');

-- (21) RESCHEDULE NEVER DESTROYS (RESEARCH LBF-10) — THE ROW THIS PLAN EXISTS FOR.
--      A pre-execution review found a revision of this plan that cancelled the original and only
--      THEN evaluated the window gate, returning `not_bookable`. Because a plpgsql BEGIN…EXCEPTION
--      block is a SUBTRANSACTION that RETAINS its work on a normal RETURN, that ordering COMMITS
--      the cancel and creates no replacement: the patient's appointment is permanently destroyed,
--      with no race and no concurrency involved. Every cell below is green against correct code and
--      RED against that ordering — the `status` cells are the ones that discriminate, because the
--      typed refusals are IDENTICAL in both versions.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000008","role":"authenticated"}', true);

SELECT set_config('wumi.d21_orig', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-06 09:00:00+05', timestamptz '2055-01-06 09:30:00+05')->>'id'), true);

-- (a) refused by THE ONE WINDOW RULE
SELECT set_config('wumi.d21_a', (public.api_reschedule_appointment(
  current_setting('wumi.d21_orig')::uuid,
  timestamptz '2055-01-06 09:10:00+05', timestamptz '2055-01-06 09:40:00+05'))::text, true);
SELECT set_config('wumi.d21_a_status',
  (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d21_orig')::uuid), true);

-- (b) refused because a PATIENT may not set the overbook flag
SELECT set_config('wumi.d21_b', (public.api_reschedule_appointment(
  current_setting('wumi.d21_orig')::uuid,
  timestamptz '2055-01-06 10:00:00+05', timestamptz '2055-01-06 10:30:00+05',
  true, 'I would like to be seen anyway'))::text, true);
SELECT set_config('wumi.d21_b_status',
  (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d21_orig')::uuid), true);

-- (c) refused because the window is inverted/zero-length
SELECT set_config('wumi.d21_c', (public.api_reschedule_appointment(
  current_setting('wumi.d21_orig')::uuid,
  timestamptz '2055-01-06 10:00:00+05', timestamptz '2055-01-06 10:00:00+05'))::text, true);
SELECT set_config('wumi.d21_c_status',
  (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d21_orig')::uuid), true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.d21_a')::jsonb->>'reason', current_setting('wumi.d21_a_status'),
    current_setting('wumi.d21_b')::jsonb->>'detail', current_setting('wumi.d21_b_status'),
    current_setting('wumi.d21_c')::jsonb->>'detail', current_setting('wumi.d21_c_status'),
    -- and no orphan replacement, and no cancelled-without-successor row anywhere in the cohort
    (SELECT count(*)::text FROM public.appointments
      WHERE previous_appointment_id = current_setting('wumi.d21_orig')::uuid),
    (SELECT count(*)::text FROM public.appointments a
      WHERE a.patient_id = 'b8000000-0000-0000-0000-000000000005'
        AND a.status = 'cancelled'
        AND a.cancellation_reason = 'rescheduled'
        AND NOT EXISTS (SELECT 1 FROM public.appointments s
                         WHERE s.previous_appointment_id = a.id))
  ],
  array['not_bookable','booked',
        'overbook_staff_only','booked',
        'bad_duration','booked',
        '0','0'],
  '(21) RESCHEDULE NEVER DESTROYS (LBF-10): after EVERY refusal branch — the window gate, the '
  'patient-set overbook flag, and a zero-length window — the ORIGINAL ROW IS STILL `booked`, no '
  'replacement was conjured, and NO row anywhere in this cohort is cancelled-as-rescheduled without '
  'a successor. The refusal payloads alone cannot discriminate this: a cancel-then-return ordering '
  'returns the identical JSON while leaving the patient with no appointment at all');

-- (22) D7-20 ARRIVE: the clinical hand-off RESUMES rather than duplicating (the DF-57 bootstrap,
--      whose whole reason for existing was a worklist showing 16 draft encounters from one dev
--      session). Two arrives must therefore yield ONE in-progress encounter — and the link must be
--      stamped, which is the fact the fulfilled trigger later depends on.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000009","role":"authenticated"}', true);

SELECT set_config('wumi.d22_appt', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000009','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-09 09:00:00+05', timestamptz '2055-01-09 09:30:00+05')->>'id'), true);

SELECT set_config('wumi.d22_first',
  (public.api_arrive_appointment(current_setting('wumi.d22_appt')::uuid))::text, true);
SELECT set_config('wumi.d22_second',
  (public.api_arrive_appointment(current_setting('wumi.d22_appt')::uuid))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.d22_first')::jsonb->>'arrived',
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d22_appt')::uuid),
    current_setting('wumi.d22_first')::jsonb->>'resumed',
    current_setting('wumi.d22_second')::jsonb->>'resumed',
    (current_setting('wumi.d22_first')::jsonb->>'encounter_id'
       = current_setting('wumi.d22_second')::jsonb->>'encounter_id')::text,
    (SELECT count(*)::text FROM public.encounters
      WHERE patient_id = 'b8000000-0000-0000-0000-000000000009' AND status = 'in-progress'),
    (SELECT appointment_id::text FROM public.encounters
      WHERE id = (current_setting('wumi.d22_first')::jsonb->>'encounter_id')::uuid)
  ],
  array['true','arrived','false','true','true','1', current_setting('wumi.d22_appt')],
  '(22) D7-20: marking arrived flips the appointment to `arrived`, opens the treatment encounter '
  'and STAMPS encounters.appointment_id — and a SECOND arrive RESUMES the same encounter '
  '(resumed goes false -> true, the ids match, and exactly ONE in-progress encounter exists) rather '
  'than piling up drafts, which is the DF-57 property the …0069 bootstrap was written for');

-- (23) CROSS-PATIENT fulfilled-flip is DENIED (M-003 / T-07-20) — LAYER 2, MEASURED ALONE.
--      This row DELIBERATELY DEFEATS LAYER 1 (it sets the DEFINER marker itself) so that the
--      equality guard is measured on its own rather than hidden behind the write guard. That is
--      the point: the two layers must be independently sufficient, and a test that could not get
--      a forged link onto the row would be asserting nothing about the trigger at all.
--      The attacker holds encounter.write and finalizes his OWN, entirely legitimate encounter —
--      the only thing wrong is the FK it carries.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000009","role":"authenticated"}', true);

SELECT set_config('wumi.d23_victim', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000006','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-10 10:00:00+05', timestamptz '2055-01-10 10:30:00+05')->>'id'), true);

SELECT set_config('wumi.d23_own', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000008','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-10 09:00:00+05', timestamptz '2055-01-10 09:30:00+05')->>'id'), true);

SELECT set_config('wumi.d23_enc',
  (public.api_arrive_appointment(current_setting('wumi.d23_own')::uuid))->>'encounter_id', true);

RESET ROLE;

-- Force the forged link past LAYER 1 (owner + the marker), then finalize as the attacker.
SELECT set_config('wumi.appointment_stamp', current_setting('wumi.d23_victim'), true);
UPDATE public.encounters
   SET appointment_id = current_setting('wumi.d23_victim')::uuid
 WHERE id = current_setting('wumi.d23_enc')::uuid;
SELECT set_config('wumi.appointment_stamp', '', true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000009","role":"authenticated"}', true);
SELECT set_config('wumi.d23_fin',
  (public.api_finalize_encounter(current_setting('wumi.d23_enc')::uuid))::text, true);
RESET ROLE;

-- ── LIMB 2: SAME PATIENT, DIFFERENT FACILITY. The patient_id limb cannot refuse this one, so it
--    is the only case in the suite that can see the organization_id limb. b8…08 has an appointment
--    at f8…0b (written directly, as every fixture here is — …0112 made the table RPC-only for
--    clients and this suite runs as the owner) while the attacker's encounter is at f8…0a.
INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES
  ('e8000000-0000-0000-0000-00000000000b','b8000000-0000-0000-0000-000000000008',
   'f8000000-0000-0000-0000-00000000000b','c8000000-0000-0000-0000-000000000005','booked',
   timestamptz '2055-01-10 14:00:00+05', timestamptz '2055-01-10 14:30:00+05','Asia/Karachi');

INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES
  ('d8000000-0000-0000-0000-000000000002','b8000000-0000-0000-0000-000000000008',
   'f8000000-0000-0000-0000-00000000000a','in-progress','AMB',
   timestamptz '2055-01-10 13:00:00+05','a8000000-0000-0000-0000-000000000009');

SELECT set_config('wumi.appointment_stamp', 'e8000000-0000-0000-0000-00000000000b', true);
UPDATE public.encounters
   SET appointment_id = 'e8000000-0000-0000-0000-00000000000b'
 WHERE id = 'd8000000-0000-0000-0000-000000000002';
SELECT set_config('wumi.appointment_stamp', '', true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000009","role":"authenticated"}', true);
SELECT set_config('wumi.d23_fin2',
  (public.api_finalize_encounter('d8000000-0000-0000-0000-000000000002'))::text, true);
RESET ROLE;

SELECT is(
  array[
    -- the premise: the forged link really IS on the encounter, and it really WAS finalized
    (SELECT appointment_id::text FROM public.encounters
      WHERE id = current_setting('wumi.d23_enc')::uuid),
    (SELECT status FROM public.encounters WHERE id = current_setting('wumi.d23_enc')::uuid),
    -- the claim: the VICTIM's appointment is untouched…
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d23_victim')::uuid),
    -- …and the attacker's own appointment was NOT closed either, because the link no longer
    -- points at it — so the flip is keyed on the link AND the equality, not on "some appointment"
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d23_own')::uuid),
    -- LIMB 2 premise + claim: same patient, different facility, forged link present, encounter
    -- finished — and the cross-FACILITY appointment is still `booked`
    (SELECT status FROM public.encounters WHERE id = 'd8000000-0000-0000-0000-000000000002'),
    (SELECT appointment_id::text FROM public.encounters
      WHERE id = 'd8000000-0000-0000-0000-000000000002'),
    (SELECT status FROM public.appointments WHERE id = 'e8000000-0000-0000-0000-00000000000b'),
    (SELECT count(*)::text FROM public.appointments
      WHERE status = 'fulfilled'
        AND patient_id IN ('b8000000-0000-0000-0000-000000000006',
                           'b8000000-0000-0000-0000-000000000008'))
  ],
  array[current_setting('wumi.d23_victim'), 'finished', 'booked', 'arrived',
        'finished', 'e8000000-0000-0000-0000-00000000000b', 'booked', '0'],
  '(23) THE FULFILLED FLIP CANNOT BE AIMED AT ANOTHER PATIENT **OR** ANOTHER FACILITY. Limb 1: a '
  'clinician finalizes his OWN encounter carrying ANOTHER patient''s appointment_id and the '
  'victim''s appointment is STILL `booked`. Limb 2 holds the PATIENT constant and varies the '
  'FACILITY, which is the only case the patient_id limb cannot already refuse — so it is what makes '
  'the organization_id equality load-bearing rather than decorative. Cells 1-2 and 5-6 are the '
  'premises (each forged link really was present, each encounter really finished); drop EITHER '
  'equality from the trigger and this row goes RED');

-- (24) LAYER 1: encounters.appointment_id is NOT client-settable (M-003).
--
--      ⚠ THE CLAIM IS EXERCISED AS THE OWNER, AND THAT IS DELIBERATE. Measured on this schema
--        (2026-07-28): a real clinician — is_active, encounter.write at the org, has_patient_access
--        all TRUE — running the same UPDATE as `authenticated` affects **0 rows**, and so does an
--        UPDATE of an ORDINARY column, because `p_encounters_select` (…0030) is self-or-bypass and
--        an UPDATE whose WHERE references a column must also satisfy the SELECT policy. Cells 4-5
--        record that as the PREMISE. It also means an `authenticated` DENY row would pass WITH THIS
--        TRIGGER DELETED — a vacuous assertion wearing a security label (M-017/M-025). The owner
--        path is where the statement genuinely reaches the row, and it is the path every SECURITY
--        DEFINER function takes — including the ones DF-102's Phase-9 grant revision will add.
SELECT set_config('wumi.d24_before', (SELECT appointment_id::text FROM public.encounters
  WHERE id = (current_setting('wumi.d22_first')::jsonb->>'encounter_id')::uuid), true);

-- the authenticated PREMISE: reaches nothing today
DO $do24$
DECLARE n int;
BEGIN
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims',
    '{"sub":"a8000000-0000-0000-0000-000000000009","role":"authenticated"}', true);
  UPDATE public.encounters SET appointment_id = current_setting('wumi.d23_victim')::uuid
   WHERE id = (current_setting('wumi.d22_first')::jsonb->>'encounter_id')::uuid;
  GET DIAGNOSTICS n = ROW_COUNT;
  PERFORM set_config('wumi.d24_authrows', n::text, true);
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('wumi.d24_authrows', 'RAISED:' || SQLSTATE, true);
END
$do24$;
RESET ROLE;

-- the CLAIM: as the owner, an unstamped change RAISES; an unstamped INSERT lands NULL
DO $do24b$
BEGIN
  UPDATE public.encounters SET appointment_id = current_setting('wumi.d23_victim')::uuid
   WHERE id = (current_setting('wumi.d22_first')::jsonb->>'encounter_id')::uuid;
  PERFORM set_config('wumi.d24_owner', 'NO_REFUSAL', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('wumi.d24_owner', SQLSTATE || '/' || SQLERRM, true);
END
$do24b$;

DO $do24c$
BEGIN
  UPDATE public.encounters SET appointment_id = NULL
   WHERE id = (current_setting('wumi.d22_first')::jsonb->>'encounter_id')::uuid;
  PERFORM set_config('wumi.d24_clear', 'NO_REFUSAL', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('wumi.d24_clear', SQLSTATE || '/' || SQLERRM, true);
END
$do24c$;

INSERT INTO public.encounters
  (patient_id, organization_id, status, class_code, period_start, recorded_by, appointment_id)
VALUES
  ('b8000000-0000-0000-0000-000000000009','f8000000-0000-0000-0000-00000000000a','planned','AMB',
   timestamptz '2055-01-09 08:00:00+05','a8000000-0000-0000-0000-000000000009',
   current_setting('wumi.d23_victim')::uuid);

SELECT is(
  array[
    current_setting('wumi.d24_owner'),
    current_setting('wumi.d24_clear'),
    -- the unstamped INSERT was accepted but the link was forced to NULL
    (SELECT coalesce(appointment_id::text,'NULL') FROM public.encounters
      WHERE patient_id = 'b8000000-0000-0000-0000-000000000009' AND status = 'planned'),
    -- PREMISE: today's RLS also stops the authenticated path (0 rows), so cells 1-2 are the wall
    current_setting('wumi.d24_authrows'),
    -- the stamped write DID happen: api_arrive_appointment's link is untouched by all of the above
    (SELECT appointment_id::text FROM public.encounters
      WHERE id = (current_setting('wumi.d22_first')::jsonb->>'encounter_id')::uuid)
  ],
  array['P0001/appointment_link_not_client_settable',
        'P0001/appointment_link_not_client_settable',
        'NULL',
        '0',
        current_setting('wumi.d24_before')],
  '(24) encounters.appointment_id is DEFINER-STAMP-ONLY: an unstamped UPDATE that REPOINTS it — or '
  'merely CLEARS it — raises appointment_link_not_client_settable even for the TABLE OWNER (the '
  'class every SECURITY DEFINER function belongs to), an unstamped INSERT has the value forced to '
  'NULL, and the link api_arrive_appointment legitimately stamped survives all three. Cell 4 is the '
  'measured premise that today''s RLS independently blocks the authenticated path — which is '
  'exactly why the claim is asserted where it can actually go RED');

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) 07-04 APPENDED (25-37) — the rest of the constraint substrate. plan(24) → plan(37).
--     Appended at the END so rows 7-24 keep their original ordinals in the TAP stream.
-- ══════════════════════════════════════════════════════════════════════════════

-- (25)-(27) D7-05: the flag alone is NOT a licence. A bare `overbook_reason IS NOT NULL`
--           would have admitted '' and '   ', buying the EXCLUDE bypass with a blank
--           audited justification — which is the whole accountability story for an overbook.
SELECT throws_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone, is_overbook)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-03 10:00:00+05', timestamptz '2054-10-03 10:30:00+05','Asia/Karachi',
            true)$$,
  '23514', NULL,
  '(25) an overbook with NO reason at all is REJECTED by appointments_overbook_reason_chk');

SELECT throws_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone,
       is_overbook, overbook_reason)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-03 10:00:00+05', timestamptz '2054-10-03 10:30:00+05','Asia/Karachi',
            true, '')$$,
  '23514', NULL,
  '(26) an overbook whose reason is the EMPTY STRING is REJECTED — a bare IS NOT NULL would have '
  'let this through');

SELECT throws_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone,
       is_overbook, overbook_reason)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-03 10:00:00+05', timestamptz '2054-10-03 10:30:00+05','Asia/Karachi',
            true, '   ')$$,
  '23514', NULL,
  '(27) an overbook whose reason is WHITESPACE ONLY is REJECTED — btrim(coalesce(...)) is what '
  'closes the gap a NULL-check leaves open');

-- (28) BYPASS PATH 2 of 2 (M-003) — the pair of row 5, and the one RESEARCH LBF-3 identified as
--      the REAL escape hatch: EXCLUDE conflicts only when every element comparison is TRUE, and
--      NULL = NULL is NULL. A booked row with no practitioner conflicts with nothing at all.
SELECT throws_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            NULL,'booked',
            timestamptz '2054-10-03 11:00:00+05', timestamptz '2054-10-03 11:30:00+05','Asia/Karachi')$$,
  '23514', NULL,
  '(28) BYPASS PATH 2/2: a LIVE row with a NULL practitioner_id is REJECTED by '
  'appointments_live_practitioner_chk — otherwise it would slip past the ENTIRE guarantee, '
  'conflicting with nothing');

-- (29) D7-26 made structural: without this, `timezone` is a convention the first forgetful writer
--      breaks, and the patient's intended hour becomes unrecoverable after any zone-rule change.
SELECT throws_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-03 12:00:00+05', timestamptz '2054-10-03 12:30:00+05')$$,
  '23514', NULL,
  '(29) a booked row with a NULL timezone is REJECTED by appointments_wall_time_chk (D7-26) — the '
  'zone is the only wall-time column a writer supplies, so it cannot be optional');

-- (30) The ordering limb of timed_bounds: a zero-length window is not a booking.
SELECT throws_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-03 13:00:00+05', timestamptz '2054-10-03 13:00:00+05','Asia/Karachi')$$,
  '23514', NULL,
  '(30) end_time = start_time is REJECTED (the `end_time > start_time` limb) — a zero-length range '
  'is EMPTY and overlaps nothing, so it would sit inside the predicate while blocking no one');

-- (31) The contract 07-05 and 07-06 depend on, pinned here so a writer that names the generated
--      columns fails loudly at development time rather than mysteriously in review.
SELECT throws_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone,
       start_time_local)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-03 14:00:00+05', timestamptz '2054-10-03 14:30:00+05','Asia/Karachi',
            timestamp '2054-10-03 14:00:00')$$,
  '428C9', NULL,
  '(31) naming start_time_local in an INSERT raises 428C9 — the D7-26 wall-time columns are '
  'GENERATED, so writers supply `timezone` ONLY and cannot silently desynchronise them');

-- (32) …and the value they generate is the INTENDED WALL TIME, not the UTC instant.
SELECT is(
  (SELECT start_time_local FROM public.appointments
     WHERE id = 'e8000000-0000-0000-0000-000000000001'),
  timestamp '2054-10-01 09:00:00',
  '(32) D7-26 round trip: the row booked at 09:00 Asia/Karachi stores start_time_local = 09:00 '
  '(the instant is 04:00Z) — the intended wall time survives independently of today''s UTC offset');

-- (33) The catalog pin `race/mutate_and_run.sh` diffs its MUTATION_APPLIED gate against. The
--      NEGATIVE half is the discriminating one: a widen-predicate mutation (the overbook limb
--      removed) or a predicate that swallowed pending/waitlist would turn this RED.
SELECT ok(
      EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'btree_gist')
  AND (SELECT pg_get_constraintdef(c.oid) FROM pg_constraint c
        WHERE c.conrelid = 'public.appointments'::regclass
          AND c.conname  = 'appointments_no_practitioner_overlap'
          AND c.contype  = 'x') LIKE '%practitioner_id WITH =%'
  AND (SELECT pg_get_constraintdef(c.oid) FROM pg_constraint c
        WHERE c.conrelid = 'public.appointments'::regclass
          AND c.conname  = 'appointments_no_practitioner_overlap') LIKE '%tstzrange(start_time, end_time%'
  AND (SELECT pg_get_constraintdef(c.oid) FROM pg_constraint c
        WHERE c.conrelid = 'public.appointments'::regclass
          AND c.conname  = 'appointments_no_practitioner_overlap') LIKE '%NOT is_overbook%'
  AND (SELECT pg_get_constraintdef(c.oid) FROM pg_constraint c
        WHERE c.conrelid = 'public.appointments'::regclass
          AND c.conname  = 'appointments_no_practitioner_overlap') NOT LIKE '%pending%'
  AND (SELECT pg_get_constraintdef(c.oid) FROM pg_constraint c
        WHERE c.conrelid = 'public.appointments'::regclass
          AND c.conname  = 'appointments_no_practitioner_overlap') NOT LIKE '%waitlist%',
  '(33) btree_gist is installed and appointments_no_practitioner_overlap is a PARTIAL exclusion '
  'constraint keyed on practitioner_id + tstzrange, excluding is_overbook rows and NOT mentioning '
  'pending or waitlist — the exact definition the mutation harness diffs against');

-- (34) LBF-9's exemption is REAL, not decorative: a waitlist row must be storable with no window
--      and no zone, or the reserved status (DF-100) would be unusable by its future producer.
SELECT lives_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, desired_date)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','waitlist', date '2054-10-09')$$,
  '(34) a waitlist row with NO start/end and NO timezone is ALLOWED (FHIR start/end are 0..1) — '
  'the timed-bounds and wall-time CHECKs exempt it by design, and it carries desired_date instead');

-- (35) D7-19: marking a no-show must not leave the past hour blocked against a retro correction.
INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES
  ('e8000000-0000-0000-0000-000000000003','b8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001','booked',
   timestamptz '2054-10-05 16:00:00+05', timestamptz '2054-10-05 16:30:00+05','Asia/Karachi');

UPDATE public.appointments SET status = 'noshow'
 WHERE id = 'e8000000-0000-0000-0000-000000000003';

SELECT lives_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-05 16:00:00+05', timestamptz '2054-10-05 16:30:00+05','Asia/Karachi')$$,
  '(35) a noshow row FREES its window (D7-19) — the time has passed, so the slot must not stay '
  'blocked against the correction a staff member is about to make');

-- (36) DF-93: the conflict key is PRACTITIONER × TIME, one-dimensional on purpose. A room
--      dimension is a later, ADDITIVE change — this row is what proves the current key.
SELECT lives_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000002','booked',
            timestamptz '2054-10-01 09:00:00+05', timestamptz '2054-10-01 09:30:00+05','Asia/Karachi')$$,
  '(36) a DIFFERENT practitioner in the IDENTICAL window is ALLOWED — the constraint is per '
  'practitioner (D7-03), one-dimensional by design (rooms are DF-93)');

-- (37) `fulfilled` STAYS inside the predicate. Without this the calendar''s HISTORY could be
--      double-booked after the fact: a completed visit would stop blocking its own hour.
INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES
  ('e8000000-0000-0000-0000-000000000004','b8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001','booked',
   timestamptz '2054-10-06 08:00:00+05', timestamptz '2054-10-06 08:30:00+05','Asia/Karachi');

UPDATE public.appointments SET status = 'fulfilled'
 WHERE id = 'e8000000-0000-0000-0000-000000000004';

SELECT throws_ok(
  $$INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
    VALUES ('b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            'c8000000-0000-0000-0000-000000000001','booked',
            timestamptz '2054-10-06 08:00:00+05', timestamptz '2054-10-06 08:30:00+05','Asia/Karachi')$$,
  '23P01', NULL,
  '(37) a fulfilled appointment STILL BLOCKS its window (23P01) — a completed visit must not become '
  'retro-bookable, which is why fulfilled is in the OCCUPYING list while cancelled and noshow are not');

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) 07-08 APPENDED (38-49) — the M-003 bypass matrix for the NEW read surface,
--     the M-048 delta audit, and the two read RPCs' own boundaries. plan(37) → plan(49).
--
--     This plan ADDS a SELECT branch to a table holding patient data. 07-04's audit
--     PASSED against a table with NO provider read at all, so that pass is FROZEN at
--     the version it read (M-048) — everything below re-asks the question for READS.
-- ══════════════════════════════════════════════════════════════════════════════

-- (38) DENY 1/3 — a provider AT ANOTHER FACILITY, and the premise that makes the
--      denial mean something. He holds appointment.write at f8…02, so a branch
--      written as a GLOBAL has_permission (the 07-07 / D6-31 shape) would have
--      admitted him for every appointment in the system.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000004","role":"authenticated"}', true);

SELECT ok(
      authz.has_permission('appointment.write','f8000000-0000-0000-0000-000000000002')
  AND NOT authz.has_permission('appointment.write','f8000000-0000-0000-0000-000000000001')
  AND NOT authz.provider_sees_appointment(
            'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001'),
  '(38) PREMISE + DENY: the other clinic''s doctor GENUINELY HOLDS appointment.write at f8…02 and is '
  'still refused at f8…01 — the permission branch is facility-SCOPED, so the refusal is the scoping '
  'working rather than a permissionless caller (M-017)');

-- (39) DENY 2/3 — a real practitioner with NO relationship to anything: no
--      membership row anywhere, so no branch of the predicate has anything to match.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000005","role":"authenticated"}', true);

SELECT ok(
      NOT EXISTS (SELECT 1 FROM public.facility_memberships
                   WHERE user_id = 'a8000000-0000-0000-0000-000000000005')
  AND EXISTS (SELECT 1 FROM public.practitioners
               WHERE id = 'c8000000-0000-0000-0000-000000000004'
                 AND user_id = 'a8000000-0000-0000-0000-000000000005')
  AND NOT authz.provider_sees_appointment(
            'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001'),
  '(39) PREMISE + DENY: an UNAFFILIATED practitioner — a real practitioners row, zero facility '
  'memberships — is refused. Being a clinician is not itself authority; the scope is the facility');

-- (40) DENY 3/3 — an INACTIVE member OF THIS VERY FACILITY. The premise is the whole
--      row: his membership genuinely exists (so branches 2 and 3 would both match),
--      and his ACTIVE twin at the same facility IS admitted — so the only thing
--      refusing him is authz.is_active(), the suspended-provider gate the …0069
--      bracket exists for. Without this pairing the assertion could pass because the
--      membership was missing.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000006","role":"authenticated"}', true);

SELECT ok(
      EXISTS (SELECT 1 FROM public.facility_memberships
               WHERE user_id = 'a8000000-0000-0000-0000-000000000006'
                 AND facility_id = 'f8000000-0000-0000-0000-000000000001'
                 AND role = 'doctor')
  AND (SELECT status FROM authz.user_coarse_roles
        WHERE user_id = 'a8000000-0000-0000-0000-000000000006') = 'pending'
  AND NOT authz.is_active('a8000000-0000-0000-0000-000000000006')
  AND NOT authz.provider_sees_appointment(
            'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001'),
  '(40) PREMISE + DENY: a SUSPENDED doctor whose `doctor` membership at f8…01 is fully intact is '
  'refused — a suspended user KEEPS their membership row, so a membership/permission test alone '
  'would still admit them and is_active() is the real gate. His active twin a8…03 is admitted by (8)');

-- (41) The …0008 NULL-WIDENING, proven unreachable through this predicate — and proven
--      non-vacuously, because the SAME caller in the SAME breath is TRUE for the real org.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000007","role":"authenticated"}', true);

SELECT ok(
      authz.has_facility_access(NULL)
  AND NOT authz.provider_sees_appointment('c8000000-0000-0000-0000-000000000001', NULL)
  AND authz.provider_sees_appointment(
        'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001'),
  '(41) THE WIDENING ITSELF: has_facility_access(NULL) is TRUE for this caller (RESEARCH LBF-5), yet '
  'provider_sees_appointment(_, NULL) is FALSE while the same caller with the REAL org is TRUE — the '
  'NULL branch does not EXIST in this predicate rather than being guarded, and the refusal is not '
  'just an unprivileged caller');

-- (42) The D7-07 receptionist branch actually FIRES — and this is the honest disclosure
--      of how wide it is. a8…07 is a PHARMACIST: no appointment.write, no practitioner
--      row, just an active membership at f8…01. D7-07 locks facility membership as the
--      booking-authority boundary ("plus any active facility member"), and 07-05/07-06
--      gate their STAFF-PATH on exactly that, so the read mirrors the write rather than
--      inventing a narrower or wider second rule. If that is ever judged too wide, THIS
--      is the row that has to change — it is not hidden inside a policy string.
SELECT ok(
      NOT authz.has_permission('appointment.write','f8000000-0000-0000-0000-000000000001')
  AND NOT EXISTS (SELECT 1 FROM public.practitioners
                   WHERE user_id = 'a8000000-0000-0000-0000-000000000007')
  AND authz.provider_sees_appointment(
        'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001'),
  '(42) D7-07 / D2-11, stated rather than buried: a bare active facility member holding NO '
  'appointment.write and owning NO practitioner row IS admitted by branch 3 — the receptionist seam. '
  'The read branch is exactly as wide as the SHIPPED booking authority 07-05/07-06 gate on, no wider');

-- (43) THE IDOR SHAPE. api_get_appointment_detail takes a caller-supplied id, so the
--      authority must be evaluated against the FETCHED ROW's scope. Take a valid
--      request, change the actor to one who must not see that row, replay: refused.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000004","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_get_appointment_detail('e8000000-0000-0000-0000-000000000009')$$,
  'P0001', 'not_authorized',
  '(43) IDOR: the other clinic''s doctor passing a VALID appointment id straight to '
  'api_get_appointment_detail is REFUSED — authority is evaluated against the ROW''s own '
  'practitioner/organization, never against anything the caller supplied');

-- (44) …and the same call by the two actors who MAY make it returns the row — so (43)
--      is the authority refusing, not a broken RPC.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT set_config('wumi.t44_doc',
  ((public.api_get_appointment_detail('e8000000-0000-0000-0000-000000000009'))
     ->'appointment'->>'description'), true);

SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.t44_pat',
  ((public.api_get_appointment_detail('e8000000-0000-0000-0000-000000000009'))
     ->'appointment'->>'description'), true);

RESET ROLE;

SELECT is(
  array[current_setting('wumi.t44_doc'), current_setting('wumi.t44_pat')],
  array['Follow-up','Follow-up'],
  '(44) the SCOPED PRACTITIONER and the PATIENT THEMSELVES both get the row from the same call that '
  'refused (43) — the patient branch is included so their detail open is AUDITED too, and it widens '
  'nothing they could not already SELECT directly');

-- (45) THE AUDIT COUNT IS THE DISCRIMINATOR. Two successful detail opens wrote exactly
--      two READ rows, both filed against the PATIENT (…0101's idiom, so they surface in
--      that patient's access history) — and the REFUSED call in (43) wrote NOTHING,
--      because every DENY raises before the audit INSERT.
SELECT is(
  array[
    (SELECT count(*)::int FROM authz.audit_log
      WHERE action='READ' AND new_data->>'op'='appointment_detail'
        AND new_data->>'appointment_id'='e8000000-0000-0000-0000-000000000009'),
    (SELECT count(*)::int FROM authz.audit_log
      WHERE action='READ' AND new_data->>'op'='appointment_detail'
        AND row_pk='b8000000-0000-0000-0000-000000000001' AND table_name='patients'),
    (SELECT count(*)::int FROM authz.audit_log
      WHERE action='READ' AND new_data->>'op'='appointment_detail'
        AND actor_uid='a8000000-0000-0000-0000-000000000004')
  ],
  array[2, 2, 0],
  '(45) EXACTLY ONE audit READ row per successful detail open (2 opens → 2 rows), each filed against '
  'the PATIENT so it appears in their access history — and the REFUSED open wrote ZERO. A DENY that '
  'still logged would be indistinguishable from an allow in the trail');

-- (46) THE M-048 DELTA, and the single most important row in this section. Widening
--      SELECT must NOT widen writes: in Phase 6 a SELECT policy turned out to be
--      load-bearing for UPDATE/DELETE, because a write must read its target row.
--      Here the caller is a provider who can NOW read the row (proven in the same
--      assertion) and still cannot touch it.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

SELECT throws_ok(
  $$UPDATE public.appointments SET status = 'cancelled'
     WHERE id = 'e8000000-0000-0000-0000-000000000009'$$,
  '42501', NULL,
  '(46) M-048 DELTA: the provider who can now READ this row STILL cannot UPDATE it (42501) — '
  'widening SELECT did not widen writes, because …0112 revoked the privilege and 42501 fires before '
  'RLS is ever consulted. This is the Phase-6 "a SELECT policy is load-bearing for WRITES" lesson, '
  'measured on the new read surface instead of assumed away');

RESET ROLE;

SELECT is(
  array[
    (SELECT status FROM public.appointments
      WHERE id = 'e8000000-0000-0000-0000-000000000009'),
    (SELECT count(*)::text FROM pg_policies
      WHERE schemaname='public' AND tablename='appointments' AND cmd <> 'SELECT'),
    (SELECT count(*)::text FROM information_schema.role_table_grants
      WHERE table_schema='public' AND table_name='appointments'
        AND grantee IN ('anon','authenticated')
        AND privilege_type IN ('INSERT','UPDATE','DELETE'))
  ],
  array['booked','0','0'],
  '(47) … and NO write landed (asserted RLS-bypassed): the row is still `booked`, there are still '
  'ZERO non-SELECT policies on the table, and NEITHER anon NOR authenticated holds any of '
  'INSERT/UPDATE/DELETE. 07-04''s RPC-only write boundary survives the read widening intact');

-- (48) The invariant appointment_write_boundary_test (19) protects, re-asserted AFTER
--      the policy was re-emitted: the new branch must not have re-introduced the
--      NULL-widening helper into this table's RLS by the back door. Its inline
--      membership test (…0116) is what keeps this row honest rather than merely green.
SELECT is(
  array[
    (SELECT count(*)::int FROM pg_policies
      WHERE schemaname='public' AND tablename='appointments'
        AND (coalesce(qual,'')||' '||coalesce(with_check,'')) LIKE '%has_facility_access%'),
    (SELECT count(*)::int FROM pg_policies
      WHERE schemaname='public' AND tablename='appointments'
        AND qual LIKE '%provider_sees_appointment%'),
    (SELECT count(*)::int FROM pg_proc p
      WHERE p.pronamespace='authz'::regnamespace
        AND p.proname='provider_sees_appointment'
        AND p.prosrc LIKE '%has_facility_access%')
  ],
  array[0, 1, 0],
  '(48) the write-boundary (19) invariant SURVIVES the re-emission: no policy on this table reaches '
  'authz.has_facility_access, the provider branch IS present, and the helper''s own BODY does not '
  'call it either — checked one level DOWN, because moving the call into a helper is exactly how a '
  'text-scanning invariant stops discriminating (M-025)');

-- (49) Catalog pins on the two new RPCs + the helper. plpgsql (never the inlined
--      plain-SQL form, which strips DEFINER and re-triggers RLS recursion), DEFINER,
--      locked search_path, and REVOKEd from anon — the house contract, checked at the
--      CATALOG rather than by grepping the migration file (M-038).
SELECT is(
  array[
    (SELECT count(*)::int FROM pg_proc p
       JOIN pg_language l ON l.oid = p.prolang
      WHERE p.proname IN ('api_get_provider_schedule','api_get_appointment_detail')
        AND p.pronamespace = 'public'::regnamespace
        AND l.lanname = 'plpgsql' AND p.prosecdef
        AND p.proconfig @> ARRAY['search_path=""']),
    (SELECT count(*)::int FROM pg_proc p
       JOIN pg_language l ON l.oid = p.prolang
      WHERE p.proname = 'provider_sees_appointment'
        AND p.pronamespace = 'authz'::regnamespace
        AND l.lanname = 'plpgsql' AND p.prosecdef AND p.provolatile = 's'
        AND p.proconfig @> ARRAY['search_path=""']),
    (SELECT count(*)::int FROM information_schema.routine_privileges
      WHERE routine_schema IN ('public','authz') AND grantee = 'anon'
        AND routine_name IN ('api_get_provider_schedule','api_get_appointment_detail',
                             'provider_sees_appointment'))
  ],
  array[2, 1, 0],
  '(49) both read RPCs and the predicate are plpgsql SECURITY DEFINER with search_path='''' (the '
  'predicate additionally STABLE, since a policy calls it per row), and NONE of the three is '
  'EXECUTEable by anon — the DEFINER footer is present, not assumed');

-- ══════════════════════════════════════════════════════════════════════════════
-- (g) 07-05 APPENDED (50-58) — the happy path, the typed loser, D7-04, and the
--     M-003 BYPASS MATRIX for the new WRITE surface. plan(49) → plan(58).
--
--     Rows 10-17 above prove the window/overbook rules. These prove the rest of
--     the boundary: every remaining argument a client controls, and the fact
--     that the audited record and the rows agree. `api_book_appointment` is the
--     ONLY way a new appointment row can exist (…0112 revoked client DML), so
--     this function IS the wall — testing the allowed path is testing the lock.
-- ══════════════════════════════════════════════════════════════════════════════

-- (50) THE HAPPY SELF-BOOK (D7-06: straight to `booked`, no confirmation step).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t50', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-01 09:00:00+05', timestamptz '2054-12-01 09:30:00+05',
  false, NULL, 'Routine follow-up'))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.t50')::jsonb->>'booked',
    current_setting('wumi.t50')::jsonb->>'status',
    current_setting('wumi.t50')::jsonb->>'via',
    current_setting('wumi.t50')::jsonb->>'is_overbook',
    (SELECT booked_by_uid::text FROM public.appointments
      WHERE id = (current_setting('wumi.t50')::jsonb->>'id')::uuid),
    (SELECT count(*)::text FROM public.appointments
      WHERE practitioner_id = 'c8000000-0000-0000-0000-000000000001'
        AND start_time = timestamptz '2054-12-01 09:00:00+05')
  ],
  array['true','booked','self','false','a8000000-0000-0000-0000-000000000001','1'],
  '(50) a patient self-books an on-grid slot: the RPC returns booked=true with status `booked` '
  'straight away (D7-06 — no pending/confirm step), the row records booked_by_uid, and exactly one '
  'row occupies the window');

-- (51) THE TYPED LOSER, sequential shape. Row (1) proved the SUBSTRATE raises 23P01; this proves
--      the RPC TRANSLATES it into D7-13's recovery payload instead of leaking a SQLSTATE — and
--      that it did so by CATCHING the constraint, never by pre-checking (a pre-check is a race by
--      construction; the CONCURRENT shape is race/appointment_booking_race.sh).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t51', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-01 09:00:00+05', timestamptz '2054-12-01 09:30:00+05'))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.t51')::jsonb->>'booked',
    current_setting('wumi.t51')::jsonb->>'reason',
    (jsonb_array_length(current_setting('wumi.t51')::jsonb->'next_free') > 0)::text,
    (SELECT count(*)::text FROM jsonb_array_elements(current_setting('wumi.t51')::jsonb->'next_free') e
      WHERE (e.value->>'taken')::boolean),
    (SELECT count(*)::text FROM public.appointments
      WHERE practitioner_id = 'c8000000-0000-0000-0000-000000000001'
        AND start_time = timestamptz '2054-12-01 09:00:00+05')
  ],
  array['false','slot_taken','true','0','1'],
  '(51) the LOSER gets a TYPED slot_taken and a non-empty next_free list with NOTHING taken in it '
  '(D7-13 recovery, never a raw 23P01 and never a RAISE — a RAISE would abort the whole PostgREST '
  'transaction), and the contested window still holds exactly ONE row');

-- (85) THE SHAPE OF next_free, asserted for its own sake.
--      Row (51) already calls jsonb_array_length(), which RAISES on a scalar or an object, so it
--      has always been an incidental shape check. This makes the guarantee EXPLICIT, because the
--      07-16 close now RESTS on it: 07-UI-SPEC surface 7's "we couldn't load the next times +
--      Retry" state was struck as unreachable precisely BECAUSE authz.advisory_next_free returns a
--      jsonb ARRAY on every exit (…0117:157-159 null-arg guard, :164 COALESCE over the aggregate),
--      with authz.facility_zone TOTAL upstream (…0115:350). A spec amendment resting on an
--      incidental side effect of a length check is one refactor away from being unsupported.
SELECT is(
  jsonb_typeof(current_setting('wumi.t51')::jsonb->'next_free'),
  'array',
  '(85) next_free is ALWAYS a jsonb array on the slot_taken branch, never null and never an '
  'object — the property 07-UI-SPEC surface 7''s amended Error row depends on');

-- (52) D7-04 IS PRESERVED. The window rule never inspects the patient's OTHER appointments, so a
--      patient may hold two overlapping appointments with DIFFERENT practitioners — the conflict
--      key is practitioner × time (D7-03 / DF-93). A rule that "helpfully" refused this would
--      break a real workflow (two departments, one morning) and is not what APPT-02 asks for.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t52', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000002',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-01 09:00:00+05', timestamptz '2054-12-01 09:30:00+05'))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.t52')::jsonb->>'booked',
    (SELECT count(*)::text FROM public.appointments
      WHERE patient_id = 'b8000000-0000-0000-0000-000000000001'
        AND status = 'booked'
        AND start_time = timestamptz '2054-12-01 09:00:00+05')
  ],
  array['true','2'],
  '(52) D7-04: the SAME patient in the SAME window with a DIFFERENT practitioner is ALLOWED — the '
  'patient now holds two overlapping booked appointments, which is their own business. The window '
  'rule added by this plan does not quietly narrow that');

-- (53) M-003 BYPASS 1/3 — p_patient_id aimed at someone else. b8…04 is a real patient with no
--      account and no relationship to anyone, so neither the self nor the proxy branch can match
--      and the caller is not staff at f8…01.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_book_appointment(
      'b8000000-0000-0000-0000-000000000004','c8000000-0000-0000-0000-000000000001',
      'f8000000-0000-0000-0000-000000000001',
      timestamptz '2054-12-10 09:00:00+05', timestamptz '2054-12-10 09:30:00+05')$$,
  'P0001', 'not_authorized',
  '(53) M-003: a patient naming ANOTHER patient''s id is REFUSED — self OR an active '
  'patient_relationships row OR staff at the named organization, and this caller is none of them. '
  'The parameter is fully attacker-chosen, so this is the wall, not the lock');

SELECT is(
  (SELECT count(*)::text FROM public.appointments
    WHERE patient_id = 'b8000000-0000-0000-0000-000000000004'),
  '0',
  '(54) …and the refused cross-patient call wrote NOTHING — the DENY raises before the INSERT and '
  'before the audit row, so a refusal leaves no trace at all (the property 07-08 row (45) asserts '
  'for the read RPCs, re-asked for the write surface)');

-- (55) M-003 BYPASS 2/3 — p_organization_id. A PATIENT may name ANY org (no membership is
--      required of them), so the ONLY thing standing between a caller and a booking at an
--      unrelated facility is the window gate: availability is published per
--      (practitioner, organization), so there is no grid at f8…02 for c8…01 and the day resolves
--      to zero windows. The second cell is the premise that makes it non-vacuous — the IDENTICAL
--      window at the RIGHT org is bookable.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t55_wrong', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000002',
  timestamptz '2054-12-11 09:00:00+05', timestamptz '2054-12-11 09:30:00+05'))::text, true);

SELECT set_config('wumi.t55_right', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-11 09:00:00+05', timestamptz '2054-12-11 09:30:00+05'))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.t55_wrong')::jsonb->>'booked',
    current_setting('wumi.t55_wrong')::jsonb->>'detail',
    current_setting('wumi.t55_right')::jsonb->>'booked',
    (SELECT count(*)::text FROM public.appointments
      WHERE organization_id = 'f8000000-0000-0000-0000-000000000002')
  ],
  array['false','day_closed','true','0'],
  '(55) M-003: the SAME caller, the SAME practitioner and the SAME window is REFUSED at f8…02 and '
  'ALLOWED at f8…01 — a client-supplied organization_id cannot be used to book a practitioner at a '
  'facility that publishes no hours for them, and zero rows landed at the other clinic. The refusal '
  'is the org scoping working, not an unprivileged caller');

-- (56) M-003 BYPASS 3/3 — p_practitioner_id ON THE ONE PATH THAT SKIPS THE WINDOW GATE. Every
--      gated path is protected by the grid being per (practitioner, organization); the overbook
--      bypass is not, so without an explicit membership test a staff member of f8…01 could write
--      appointments onto the calendar of ANY practitioner in the system. c8…03 is a real, active
--      practitioner — he simply works at the OTHER clinic.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000007","role":"authenticated"}', true);

SELECT set_config('wumi.t56', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000003',
  'f8000000-0000-0000-0000-000000000001',
  timestamptz '2054-12-12 09:00:00+05', timestamptz '2054-12-12 09:45:00+05',
  true, 'squeezed in by reception'))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.t56')::jsonb->>'booked',
    current_setting('wumi.t56')::jsonb->>'detail',
    (SELECT count(*)::text FROM public.appointments
      WHERE practitioner_id = 'c8000000-0000-0000-0000-000000000003'),
    (SELECT count(*)::text FROM public.facility_memberships
      WHERE user_id = 'a8000000-0000-0000-0000-000000000004'
        AND facility_id = 'f8000000-0000-0000-0000-000000000001')
  ],
  array['false','practitioner_not_at_facility','0',
        '0'],
  '(56) the OVERBOOK BYPASS is still scoped: a staff member of f8…01 cannot overbook a '
  'practitioner who does not work there (his membership count at f8…01 is 0), and no row lands on '
  'his calendar. This is the one path that skips the window gate, so the membership test the grid '
  'was implicitly providing has to be made explicit here');

-- (57) THE DEFINER CONTRACT, checked at the CATALOG rather than by grepping the migration (M-038:
--      only the catalog can answer "the live definition"). plpgsql — never the inlinable
--      plain-SQL form, which strips the definer context and re-triggers RLS in the caller's — with
--      a locked search_path, and unreachable by anon.
SELECT is(
  array[
    (SELECT count(*)::int FROM pg_proc p JOIN pg_language l ON l.oid = p.prolang
      WHERE p.proname = 'api_book_appointment' AND p.pronamespace = 'public'::regnamespace
        AND l.lanname = 'plpgsql' AND p.prosecdef
        AND p.proconfig @> ARRAY['search_path=""']),
    (SELECT count(*)::int FROM pg_proc p JOIN pg_language l ON l.oid = p.prolang
      WHERE p.proname = 'advisory_next_free' AND p.pronamespace = 'authz'::regnamespace
        AND l.lanname = 'plpgsql' AND p.prosecdef AND p.provolatile = 's'
        AND p.proconfig @> ARRAY['search_path=""']),
    (SELECT count(*)::int FROM information_schema.routine_privileges
      WHERE routine_schema IN ('public','authz') AND grantee IN ('anon','authenticated')
        AND routine_name = 'advisory_next_free'),
    (SELECT count(*)::int FROM information_schema.routine_privileges
      WHERE routine_schema = 'public' AND grantee = 'anon'
        AND routine_name = 'api_book_appointment')
  ],
  array[1, 1, 0, 0],
  '(57) the booking writer is plpgsql SECURITY DEFINER with search_path='''' and is NOT EXECUTEable '
  'by anon; its advisory-alternatives helper is additionally STABLE and reachable by NO client role '
  'at all — a client wanting that list calls api_get_available_slots');

-- (58) THE AUDITED RECORD AND THE ROWS AGREE — the accounting that makes a missing, duplicated or
--      orphaned audit row RED. Deliberately expressed as an EQUALITY between two independently
--      derived counts rather than a hand-typed number (M-014), and a refusal that wrote an audit
--      row without an appointment breaks it just as loudly as a booking that wrote none.
--
--      ⚠ SCOPED TO THIS SUITE'S OWN ACTORS, and that is not incidental tidiness. authz.audit_log
--        is APPEND-ONLY BY DESIGN (authz.audit_block RAISEs unconditionally on UPDATE/DELETE), so
--        race/appointment_booking_race.sh and booking_race_client_test.dart — which commit real
--        bookings and then delete the appointment rows — permanently leave op='book' records
--        pointing at appointments that no longer exist. A database-wide version of this assertion
--        is therefore GREEN on a pristine `db reset` and RED the moment anyone runs a harness
--        first: a FALSE RED produced by a probe scoped WIDER than the claim it is making. The
--        claim here is about THIS transaction's bookings, so the probe is too (a8…01 the patient,
--        a8…07 the staff member — both created inside this transaction, so no pre-existing row can
--        carry them).
SELECT ok(
      (SELECT count(*) FROM authz.audit_log
        WHERE new_data->>'op' = 'book'
          AND actor_uid IN ('a8000000-0000-0000-0000-000000000001',
                            'a8000000-0000-0000-0000-000000000007'))
    = (SELECT count(*) FROM public.appointments
        WHERE booked_by_uid IN ('a8000000-0000-0000-0000-000000000001',
                                'a8000000-0000-0000-0000-000000000007'))
  AND (SELECT count(*) FROM public.appointments
        WHERE booked_by_uid IN ('a8000000-0000-0000-0000-000000000001',
                                'a8000000-0000-0000-0000-000000000007')) > 0
  AND NOT EXISTS (
        SELECT 1 FROM public.appointments a
        WHERE a.booked_by_uid IN ('a8000000-0000-0000-0000-000000000001',
                                  'a8000000-0000-0000-0000-000000000007')
          AND NOT EXISTS (
            SELECT 1 FROM authz.audit_log al
            WHERE al.new_data->>'op' = 'book'
              AND al.new_data->>'appointment_id' = a.id::text
              AND al.actor_uid = a.booked_by_uid))
  AND NOT EXISTS (
        SELECT 1 FROM authz.audit_log al
        WHERE al.new_data->>'op' = 'book'
          AND al.actor_uid IN ('a8000000-0000-0000-0000-000000000001',
                               'a8000000-0000-0000-0000-000000000007')
          AND NOT EXISTS (SELECT 1 FROM public.appointments a
                           WHERE a.id::text = al.new_data->>'appointment_id')),
  '(58) EXACTLY ONE op=''book'' audit row per RPC-created appointment and none without one: the two '
  'counts are equal and non-zero, every booked row has a matching record naming its own booker, and '
  'no record points at an appointment that does not exist — so every refusal above (each of which '
  'wrote no row) also wrote no audit entry');

-- ══════════════════════════════════════════════════════════════════════════════
-- (h) 07-06 APPENDED (59-68) — the RESCHEDULE INSTANCE of every rule rows 12-17
--     prove for api_book_appointment, plus the rest of the lifecycle. plan(58) → plan(68).
--
--     The file header's note to 07-06 says it exactly: rows 12/14/15/16/17 each
--     prove a rule that BOTH writers of public.appointments must carry, and they
--     were flipped against api_book_appointment ONLY. A gate added to one writer
--     leaves the sibling path open (M-006) — and the reschedule instance is where
--     the round-3 review finding actually bit. These rows are those instances.
--     They all run on the section-(d) cohort (c8…05 @ f8…0a, January 2027).
-- ══════════════════════════════════════════════════════════════════════════════

-- (59) THE SIBLING-PATH APPT-02 DEFEAT — row (15)'s instance on the reschedule writer.
--      This is the concrete attack the round-3 review found: a patient cannot escape the …0114
--      predicate through api_book_appointment (row 15 refuses it), so they escape through the
--      writer nobody gated — book normally, then RESCHEDULE with p_is_overbook=true. An
--      is_overbook row is invisible to the EXCLUDE, so the practitioner is double-booked at will
--      and APPT-02, the phase's headline criterion, falls to one extra POST field.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000008","role":"authenticated"}', true);

SELECT set_config('wumi.d59_orig', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-11 09:00:00+05', timestamptz '2055-01-11 09:30:00+05')->>'id'), true);

SELECT set_config('wumi.d59', (public.api_reschedule_appointment(
  current_setting('wumi.d59_orig')::uuid,
  timestamptz '2055-01-11 09:10:00+05', timestamptz '2055-01-11 09:55:00+05',
  true, 'squeeze me in please'))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.d59')::jsonb->>'rescheduled',
    current_setting('wumi.d59')::jsonb->>'reason',
    current_setting('wumi.d59')::jsonb->>'detail',
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d59_orig')::uuid),
    -- THE DISCRIMINATING CELL: no row escaped the EXCLUDE predicate on that practitioner's day
    (SELECT count(*)::text FROM public.appointments
      WHERE practitioner_id = 'c8000000-0000-0000-0000-000000000005'
        AND is_overbook
        AND start_time >= timestamptz '2055-01-11 00:00:00+05'
        AND start_time <  timestamptz '2055-01-12 00:00:00+05'),
    -- …and no overbook row was created for this patient by ANY path
    (SELECT count(*)::text FROM public.appointments
      WHERE is_overbook AND patient_id = 'b8000000-0000-0000-0000-000000000005')
  ],
  array['false','not_authorized','overbook_staff_only','booked','0','0'],
  '(59) SIBLING-PATH APPT-02 DEFEAT, CLOSED: a PATIENT rescheduling with p_is_overbook=true — even '
  'with a plausible reason — is REFUSED overbook_staff_only, the original is untouched, and NO row '
  'outside the EXCLUDE predicate exists for that practitioner on that day. Row (15) proves this for '
  'api_book_appointment; without this row the identical escape stays open on the sibling writer');

-- (60) …AND THE SANCTIONED STAFF OVERBOOK STILL WORKS ON THIS WRITER — row (16)'s instance.
--      Deliberately onto an OFF-GRID window, so the row proves the bypass really does skip the
--      window gate rather than happening to land on the grid, and that the reason is TRIMMED into
--      both the row and the audit record (D7-05's entire accountability story).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000008","role":"authenticated"}', true);

SELECT set_config('wumi.d60_orig', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-12 09:00:00+05', timestamptz '2055-01-12 09:30:00+05')->>'id'), true);

SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000009","role":"authenticated"}', true);

SELECT set_config('wumi.d60', (public.api_reschedule_appointment(
  current_setting('wumi.d60_orig')::uuid,
  timestamptz '2055-01-12 09:10:00+05', timestamptz '2055-01-12 09:55:00+05',
  true, '  consultant agreed to squeeze them in  '))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.d60')::jsonb->>'rescheduled',
    current_setting('wumi.d60')::jsonb->>'is_overbook',
    (SELECT overbook_reason FROM public.appointments
      WHERE id = (current_setting('wumi.d60')::jsonb->>'id')::uuid),
    (SELECT new_data->>'overbook_reason' FROM authz.audit_log
      WHERE new_data->>'op' = 'reschedule'
        AND new_data->>'appointment_id' = current_setting('wumi.d60')::jsonb->>'id'),
    (SELECT new_data->>'previous_appointment_id' FROM authz.audit_log
      WHERE new_data->>'op' = 'reschedule'
        AND new_data->>'appointment_id' = current_setting('wumi.d60')::jsonb->>'id'),
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d60_orig')::uuid)
  ],
  array['true','true',
        'consultant agreed to squeeze them in',
        'consultant agreed to squeeze them in',
        current_setting('wumi.d60_orig'),
        'cancelled'],
  '(60) the SANCTIONED overbook works on the RESCHEDULE writer too: staff + the flag + a real '
  'reason moves the appointment onto an OFF-GRID window (so the bypass demonstrably skips the '
  'window gate), the TRIMMED reason is stored on the replacement AND carried on the '
  'op=''reschedule'' audit record together with the superseded id, and the original is cancelled');

-- (61) THE FLAG ALONE IS NOT A LICENCE — row (14)'s instance on the reschedule writer. A staff
--      caller who sets the flag with a blank reason is REFUSED rather than silently downgraded,
--      because the reason IS the accountability for leaving the predicate. The last cell is the
--      discriminator: no reason-less row exists outside the EXCLUDE predicate ANYWHERE.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000008","role":"authenticated"}', true);

SELECT set_config('wumi.d61_orig', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-13 09:00:00+05', timestamptz '2055-01-13 09:30:00+05')->>'id'), true);

SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000009","role":"authenticated"}', true);

SELECT set_config('wumi.d61_a', (public.api_reschedule_appointment(
  current_setting('wumi.d61_orig')::uuid,
  timestamptz '2055-01-13 09:10:00+05', timestamptz '2055-01-13 09:55:00+05',
  true, ''))::text, true);

SELECT set_config('wumi.d61_b', (public.api_reschedule_appointment(
  current_setting('wumi.d61_orig')::uuid,
  timestamptz '2055-01-13 09:10:00+05', timestamptz '2055-01-13 09:55:00+05',
  true, '   '))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.d61_a')::jsonb->>'reason',
    current_setting('wumi.d61_b')::jsonb->>'reason',
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d61_orig')::uuid),
    (SELECT count(*)::text FROM public.appointments
      WHERE practitioner_id = 'c8000000-0000-0000-0000-000000000005'
        AND start_time >= timestamptz '2055-01-13 00:00:00+05'
        AND start_time <  timestamptz '2055-01-14 00:00:00+05'),
    (SELECT count(*)::text FROM public.appointments
      WHERE is_overbook AND btrim(coalesce(overbook_reason,'')) = '')
  ],
  array['overbook_reason_required','overbook_reason_required','booked','1','0'],
  '(61) a RESCHEDULE overbook with an EMPTY or WHITESPACE-ONLY reason is REFUSED with the typed '
  'overbook_reason_required (row (14)''s instance on the sibling writer), the original stays '
  '`booked` with no extra row on the day, and NO reason-less row exists outside the EXCLUDE '
  'predicate anywhere — the column receives the VALIDATED value, never the raw parameter');

-- (62) SELF-OVERLAP. The commonest reschedule of all is a small nudge — 09:00-09:30 to 09:15-09:45
--      — where the new window OVERLAPS THE ROW BEING MOVED. This is what forces cancel-FIRST
--      INSIDE the exception block: with insert-first the row would collide with ITSELF and return
--      a spurious slot_taken for an operation that is obviously legal. Asserted at maximum
--      overlap — the IDENTICAL window — so the ordering is measured, not approximated.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000008","role":"authenticated"}', true);

SELECT set_config('wumi.d62_orig', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-14 09:00:00+05', timestamptz '2055-01-14 09:30:00+05')->>'id'), true);

SELECT set_config('wumi.d62', (public.api_reschedule_appointment(
  current_setting('wumi.d62_orig')::uuid,
  timestamptz '2055-01-14 09:00:00+05', timestamptz '2055-01-14 09:30:00+05'))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.d62')::jsonb->>'rescheduled',
    current_setting('wumi.d62')::jsonb->>'previous_appointment_id',
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d62_orig')::uuid),
    -- exactly ONE live row occupies the window afterwards — the replacement, not both
    (SELECT count(*)::text FROM public.appointments
      WHERE practitioner_id = 'c8000000-0000-0000-0000-000000000005'
        AND start_time = timestamptz '2055-01-14 09:00:00+05'
        AND status IN ('booked','arrived','fulfilled'))
  ],
  array['true', current_setting('wumi.d62_orig'), 'cancelled', '1'],
  '(62) SELF-OVERLAP SUCCEEDS: rescheduling onto a window overlapping the row being moved — here '
  'the IDENTICAL window — is ALLOWED and leaves exactly one live row. The cancel happens FIRST '
  'inside the shared exception block, so the original has already left the …0114 predicate before '
  'the replacement is offered to it; insert-first would collide with itself and return slot_taken');

-- (63) D7-26 ON THE RESCHEDULE PATH — row (17)'s instance. The moved row must carry its own IANA
--      zone and both GENERATED wall-time columns, or the patient's INTENDED HOUR is recoverable
--      only for booked rows and silently lost for moved ones after any future zone-rule change.
SELECT is(
  array[
    (SELECT timezone FROM public.appointments
      WHERE id = (current_setting('wumi.d18_moved')::jsonb->>'id')::uuid),
    (SELECT start_time_local::text FROM public.appointments
      WHERE id = (current_setting('wumi.d18_moved')::jsonb->>'id')::uuid),
    (SELECT end_time_local::text FROM public.appointments
      WHERE id = (current_setting('wumi.d18_moved')::jsonb->>'id')::uuid),
    (SELECT ((start_time AT TIME ZONE timezone) = start_time_local
             AND (end_time AT TIME ZONE timezone) = end_time_local)::text
       FROM public.appointments
      WHERE id = (current_setting('wumi.d18_moved')::jsonb->>'id')::uuid),
    -- the superseded row keeps ITS wall time too: cancelled is inside appointments_wall_time_chk,
    -- because un-renderable history is not history
    (SELECT start_time_local::text FROM public.appointments
      WHERE id = current_setting('wumi.d18_orig')::uuid)
  ],
  array['Asia/Karachi','2055-01-04 11:00:00','2055-01-04 11:30:00','true','2055-01-04 09:00:00'],
  '(63) D7-26 ON THE RESCHEDULE PATH (row (17)''s instance): the replacement carries the facility''s '
  'IANA zone and both GENERATED wall-time columns consistent with its stored instant — 11:00 PKT is '
  'stored as 11:00 local though the instant is 06:00Z — and the superseded row keeps its own wall '
  'time. The writer supplies `timezone` and ONLY `timezone`; naming either generated column '
  'would raise 428C9');

-- (64) THE TWIN-DERIVATION DRIFT GUARD. `…0117` and `…0119` each classify a window refusal into
--      day_closed | bad_duration | off_template. Both derive it from the SAME authz.resolve_day_rules,
--      so they can only diverge in the LABEL — and a comment saying "keep these in sync" is not a
--      guard (M-041: a duplication is defined by its BODY, and every doc written from the same
--      needle inherits the blind spot). This row makes the divergence itself RED: the two writers
--      are asked about the SAME three windows and must answer identically.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000008","role":"authenticated"}', true);

SELECT set_config('wumi.d64_orig', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-15 09:00:00+05', timestamptz '2055-01-15 09:30:00+05')->>'id'), true);

-- off_template (09:10 on a 09:00/30-minute grid)
SELECT set_config('wumi.d64_bk_off', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-16 09:10:00+05', timestamptz '2055-01-16 09:40:00+05')->>'detail'), true);
SELECT set_config('wumi.d64_rs_off', (public.api_reschedule_appointment(
  current_setting('wumi.d64_orig')::uuid,
  timestamptz '2055-01-16 09:10:00+05', timestamptz '2055-01-16 09:40:00+05')->>'detail'), true);

-- day_closed (the kind='closed' override on 2055-01-20)
SELECT set_config('wumi.d64_bk_cls', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-20 09:00:00+05', timestamptz '2055-01-20 09:30:00+05')->>'detail'), true);
SELECT set_config('wumi.d64_rs_cls', (public.api_reschedule_appointment(
  current_setting('wumi.d64_orig')::uuid,
  timestamptz '2055-01-20 09:00:00+05', timestamptz '2055-01-20 09:30:00+05')->>'detail'), true);

-- bad_duration (20 minutes on a 30-minute grid)
SELECT set_config('wumi.d64_bk_dur', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-21 09:00:00+05', timestamptz '2055-01-21 09:20:00+05')->>'detail'), true);
SELECT set_config('wumi.d64_rs_dur', (public.api_reschedule_appointment(
  current_setting('wumi.d64_orig')::uuid,
  timestamptz '2055-01-21 09:00:00+05', timestamptz '2055-01-21 09:20:00+05')->>'detail'), true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.d64_bk_off'), current_setting('wumi.d64_rs_off'),
    current_setting('wumi.d64_bk_cls'), current_setting('wumi.d64_rs_cls'),
    current_setting('wumi.d64_bk_dur'), current_setting('wumi.d64_rs_dur'),
    -- six refusals, and the original survived every one of them
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d64_orig')::uuid)
  ],
  array['off_template','off_template',
        'day_closed','day_closed',
        'bad_duration','bad_duration',
        'booked'],
  '(64) TWIN-DERIVATION DRIFT GUARD: api_book_appointment and api_reschedule_appointment are asked '
  'about the SAME three refused windows and return the SAME typed detail — off_template, '
  'day_closed, bad_duration — so the two inline classifiers cannot drift apart silently, which a '
  '"keep in sync" comment could never prevent. And the original survives all six refusals');

-- (65) D7-18 / D7-19 — a cancel and a no-show both FREE the window immediately, with no sweep and
--      no vacuum wait, because both statuses sit outside the …0114 predicate. Row (4) proves the
--      SUBSTRATE behaves that way for a raw UPDATE; this proves the RPCs actually reach it, and
--      that cancel is authority-gated rather than open to anyone holding an id.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000008","role":"authenticated"}', true);

SELECT set_config('wumi.d65_c', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-16 10:00:00+05', timestamptz '2055-01-16 10:30:00+05')->>'id'), true);

SELECT set_config('wumi.d65_cancel',
  (public.api_cancel_appointment(current_setting('wumi.d65_c')::uuid, 'work meeting'))::text, true);

SELECT set_config('wumi.d65_rebook', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-16 10:00:00+05', timestamptz '2055-01-16 10:30:00+05')->>'booked'), true);

-- the no-show leg, staff-only and manual (D7-19)
SELECT set_config('wumi.d65_n', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-17 10:00:00+05', timestamptz '2055-01-17 10:30:00+05')->>'id'), true);

-- A PATIENT may mark neither a no-show nor an arrival — both are statements the FACILITY makes
-- about attendance. Captured through DO blocks because these RAISE (identity/authority failures
-- raise; only request-shape problems return a typed payload), and a bare call would abort the
-- whole suite rather than record a refusal.
DO $do65a$
BEGIN
  PERFORM public.api_mark_noshow(current_setting('wumi.d65_n')::uuid);
  PERFORM set_config('wumi.d65_pt_noshow', 'NO_REFUSAL', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('wumi.d65_pt_noshow', SQLSTATE || '/' || SQLERRM, true);
END
$do65a$;

DO $do65b$
BEGIN
  PERFORM public.api_arrive_appointment(current_setting('wumi.d65_n')::uuid);
  PERFORM set_config('wumi.d65_pt_arrive', 'NO_REFUSAL', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('wumi.d65_pt_arrive', SQLSTATE || '/' || SQLERRM, true);
END
$do65b$;

RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000009","role":"authenticated"}', true);

SELECT set_config('wumi.d65_noshow',
  (public.api_mark_noshow(current_setting('wumi.d65_n')::uuid))->>'status', true);

SELECT set_config('wumi.d65_rebook2', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-17 10:00:00+05', timestamptz '2055-01-17 10:30:00+05')->>'booked'), true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.d65_cancel')::jsonb->>'cancelled',
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d65_c')::uuid),
    (SELECT cancellation_reason FROM public.appointments WHERE id = current_setting('wumi.d65_c')::uuid),
    current_setting('wumi.d65_rebook'),
    current_setting('wumi.d65_pt_noshow'),
    current_setting('wumi.d65_pt_arrive'),
    current_setting('wumi.d65_noshow'),
    current_setting('wumi.d65_rebook2'),
    -- one op='cancel' and one op='noshow' record, each filed against the PATIENT
    (SELECT count(*)::text FROM authz.audit_log
      WHERE new_data->>'op' = 'cancel'
        AND new_data->>'appointment_id' = current_setting('wumi.d65_c')
        AND table_name = 'patients' AND row_pk = 'b8000000-0000-0000-0000-000000000005'),
    (SELECT count(*)::text FROM authz.audit_log
      WHERE new_data->>'op' = 'noshow'
        AND new_data->>'appointment_id' = current_setting('wumi.d65_n'))
  ],
  array['true','cancelled','work meeting','true',
        'P0001/not_authorized','P0001/not_authorized',
        'noshow','true','1','1'],
  '(65) D7-18/D7-19: api_cancel_appointment frees the window IMMEDIATELY (the identical window '
  'books again with no cleanup step) recording the caller''s reason, and a staff no-show does the '
  'same — both statuses sit outside the EXCLUDE predicate. The PATIENT is refused for BOTH '
  'no-show and arrive, so attendance stays a statement the FACILITY makes — and note the patient '
  'COULD cancel the very same appointment, which is what makes those two refusals a real authority '
  'boundary rather than an unprivileged caller. Each successful op writes exactly ONE audit record '
  'filed against the patient, so it appears in that patient''s own access history');

-- (66) THE THREE WAYS THE `fulfilled` TRIGGER MUST **NOT** FIRE, plus the one way it must.
--      (a) `fulfilled` STAYS inside the …0114 predicate — a completed visit must keep blocking a
--          retro-booking of its own window, or the calendar's history double-books after the fact.
--      (b) a WALK-IN encounter (appointment_id IS NULL) must flip nothing.
--      (c) a CANCELLED appointment must not be RESURRECTED by finalizing an encounter that was
--          linked to it before the cancel — which is why the trigger is scoped to
--          status IN ('arrived','booked') rather than "whatever it points at".
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000008","role":"authenticated"}', true);

-- (a) row (19) left b8…07's 2055-01-08 09:00 appointment `fulfilled`
SELECT set_config('wumi.d66_retro', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-08 09:00:00+05', timestamptz '2055-01-08 09:30:00+05')->>'reason'), true);

RESET ROLE;

-- (b) a walk-in: an in-progress encounter with NO appointment link, beside a live appointment for
--     the same patient that must stay `booked`
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000009","role":"authenticated"}', true);
SELECT set_config('wumi.d66_live', (public.api_book_appointment(
  'b8000000-0000-0000-0000-00000000000a','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-18 09:00:00+05', timestamptz '2055-01-18 09:30:00+05')->>'id'), true);
RESET ROLE;

INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES
  ('d8000000-0000-0000-0000-000000000001','b8000000-0000-0000-0000-00000000000a',
   'f8000000-0000-0000-0000-00000000000a','in-progress','AMB',
   timestamptz '2055-01-18 08:30:00+05','a8000000-0000-0000-0000-000000000009');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000009","role":"authenticated"}', true);
SELECT set_config('wumi.d66_walkin',
  (public.api_finalize_encounter('d8000000-0000-0000-0000-000000000001'))::text, true);

-- (c) arrive (which stamps the link), then CANCEL, then finalize
SELECT set_config('wumi.d66_canc', (public.api_book_appointment(
  'b8000000-0000-0000-0000-00000000000a','c8000000-0000-0000-0000-000000000005',
  'f8000000-0000-0000-0000-00000000000a',
  timestamptz '2055-01-19 09:00:00+05', timestamptz '2055-01-19 09:30:00+05')->>'id'), true);
SELECT set_config('wumi.d66_enc',
  (public.api_arrive_appointment(current_setting('wumi.d66_canc')::uuid))->>'encounter_id', true);
SELECT set_config('wumi.d66_cancelled',
  (public.api_cancel_appointment(current_setting('wumi.d66_canc')::uuid, 'left before being seen'))
    ::jsonb->>'cancelled', true);
SELECT set_config('wumi.d66_fin2',
  (public.api_finalize_encounter(current_setting('wumi.d66_enc')::uuid))::text, true);

RESET ROLE;

SELECT is(
  array[
    current_setting('wumi.d66_retro'),
    -- the walk-in finalized, and the patient's live appointment is untouched
    (SELECT status FROM public.encounters WHERE id = 'd8000000-0000-0000-0000-000000000001'),
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d66_live')::uuid),
    -- the cancelled appointment stayed cancelled although its linked encounter finished
    current_setting('wumi.d66_cancelled'),
    (SELECT status FROM public.encounters WHERE id = current_setting('wumi.d66_enc')::uuid),
    (SELECT status FROM public.appointments WHERE id = current_setting('wumi.d66_canc')::uuid),
    (SELECT appointment_id::text FROM public.encounters WHERE id = current_setting('wumi.d66_enc')::uuid)
  ],
  array['slot_taken','finished','booked','true','finished','cancelled',
        current_setting('wumi.d66_canc')],
  '(66) the fulfilled trigger''s three NON-firings: a `fulfilled` visit STILL BLOCKS its own window '
  '(the retro-booking gets slot_taken — fulfilled stays inside the EXCLUDE predicate), a WALK-IN '
  'encounter with a NULL appointment_id finalizes without touching the patient''s live appointment, '
  'and a CANCELLED appointment is NOT resurrected by finalizing the encounter still linked to it. '
  'The last cell proves that link really was present, so the non-firing is the status scope working');

-- (67) THE DEFINER CONTRACT for everything this plan adds, read from the CATALOG rather than by
--      grepping the migration (M-038: only the catalog answers "the live definition"). plpgsql —
--      never the inlinable plain-SQL form, which strips the definer context and re-triggers RLS in
--      the caller's — with a locked search_path, unreachable by anon, and both triggers ATTACHED.
SELECT is(
  array[
    (SELECT count(*)::int FROM pg_proc p JOIN pg_language l ON l.oid = p.prolang
      WHERE p.proname IN ('api_cancel_appointment','api_reschedule_appointment',
                          'api_arrive_appointment','api_mark_noshow')
        AND p.pronamespace = 'public'::regnamespace
        AND l.lanname = 'plpgsql' AND p.prosecdef
        AND p.proconfig @> ARRAY['search_path=""']),
    (SELECT count(*)::int FROM pg_proc p JOIN pg_language l ON l.oid = p.prolang
      WHERE p.proname IN ('guard_encounter_appointment_link',
                          'close_appointment_on_encounter_finalize')
        AND p.pronamespace = 'authz'::regnamespace
        AND l.lanname = 'plpgsql' AND p.prosecdef
        AND p.proconfig @> ARRAY['search_path=""']),
    (SELECT count(*)::int FROM information_schema.routine_privileges
      WHERE routine_schema = 'public' AND grantee IN ('anon','PUBLIC')
        AND routine_name IN ('api_cancel_appointment','api_reschedule_appointment',
                             'api_arrive_appointment','api_mark_noshow')),
    (SELECT count(*)::int FROM pg_trigger
      WHERE tgrelid = 'public.encounters'::regclass AND NOT tgisinternal
        AND tgname IN ('encounters_appointment_link_guard','encounters_close_appointment')),
    -- the equality guard is IN the live trigger body, not merely in the migration file
    (SELECT count(*)::int FROM pg_proc
      WHERE pronamespace = 'authz'::regnamespace
        AND proname = 'close_appointment_on_encounter_finalize'
        AND prosrc LIKE '%patient_id%NEW.patient_id%'
        AND prosrc LIKE '%organization_id%NEW.organization_id%')
  ],
  array[4, 2, 0, 2, 1],
  '(67) all four lifecycle RPCs and both trigger functions are plpgsql SECURITY DEFINER with '
  'search_path='''', none of the RPCs is EXECUTEable by anon or PUBLIC, both triggers are ATTACHED '
  'to public.encounters, and the fulfilled trigger''s LIVE body carries BOTH equality limbs — the '
  'cross-patient defence is asserted from pg_proc, not from the file I wrote');

-- (68) THE AUDITED RECORD AND THE LIFECYCLE ROWS AGREE — this section's equivalent of row (58),
--      and the reason section (d) uses its own actors: a reschedule legitimately files
--      op='reschedule' rather than op='book', so running one as (58)'s actors would turn a CORRECT
--      writer RED. Expressed as EQUALITIES between independently derived counts rather than
--      hand-typed numbers (M-014), so a missing, duplicated or orphaned record is loud.
SELECT ok(
      -- every successful reschedule produced exactly one record AND one linked replacement row
      (SELECT count(*) FROM authz.audit_log
        WHERE new_data->>'op' = 'reschedule'
          AND actor_uid IN ('a8000000-0000-0000-0000-000000000008',
                            'a8000000-0000-0000-0000-000000000009'))
    = (SELECT count(*) FROM public.appointments
        WHERE previous_appointment_id IS NOT NULL
          AND booked_by_uid IN ('a8000000-0000-0000-0000-000000000008',
                                'a8000000-0000-0000-0000-000000000009'))
  AND (SELECT count(*) FROM public.appointments
        WHERE previous_appointment_id IS NOT NULL
          AND booked_by_uid IN ('a8000000-0000-0000-0000-000000000008',
                                'a8000000-0000-0000-0000-000000000009')) > 0
      -- …and every superseded row has exactly one successor: no cancel without a replacement,
      --   which is the LBF-10 destruction property asserted over the WHOLE cohort at once
  AND NOT EXISTS (
        SELECT 1 FROM public.appointments a
        WHERE a.status = 'cancelled'
          AND a.cancellation_reason = 'rescheduled'
          AND a.organization_id = 'f8000000-0000-0000-0000-00000000000a'
          AND NOT EXISTS (SELECT 1 FROM public.appointments s
                           WHERE s.previous_appointment_id = a.id))
      -- …and no lifecycle record points at an appointment that does not exist
  AND NOT EXISTS (
        SELECT 1 FROM authz.audit_log al
        WHERE al.new_data->>'op' IN ('reschedule','cancel','arrive','noshow')
          AND al.actor_uid IN ('a8000000-0000-0000-0000-000000000008',
                               'a8000000-0000-0000-0000-000000000009')
          AND NOT EXISTS (SELECT 1 FROM public.appointments a
                           WHERE a.id::text = al.new_data->>'appointment_id')),
  '(68) the lifecycle audit and the rows agree: one op=''reschedule'' record per linked replacement '
  '(equal, non-zero counts), EVERY cancelled-as-rescheduled row in this cohort has a successor — '
  'the LBF-10 no-destruction property asserted over the whole cohort rather than one branch at a '
  'time — and no cancel/arrive/noshow/reschedule record points at an appointment that never existed');

-- ══════════════════════════════════════════════════════════════════════════════
-- (i) 07-17 APPENDED (69-77) — THE PROXY READ BRANCH (`…0123`, DF-110).
--     plan(68) → plan(77).
--
--     This plan adds a FOURTH branch to p_appointments_select, so 07-08's M-003
--     bypass matrix in section (f) is FROZEN at the version it read (M-048) and
--     every question it asked is re-asked here for the new branch — this time
--     BEHAVIOURALLY, as the scoped role, because a policy branch is only real
--     when a `SET LOCAL ROLE authenticated` SELECT returns (or does not return)
--     the row.
--
--     THE QUESTION THAT DISCRIMINATES (M-017). "Scoped to ACTIVE relationships"
--     names a mechanism; confirming `status = 'active'` is written in the helper
--     is transcription. Rows (69) and (70) are the pair that measures it: the
--     SAME caller, in the same file, SEES the active dependent's appointment and
--     does NOT see the inactive one — and (70) proves the inactive appointment
--     genuinely EXISTS (owner count 1) so the zero is a refusal, not an absence.
--
--     Row (71) is the other direction: an unrelated patient with a working
--     session and an appointment of their OWN sees theirs and zero of the
--     dependent's, so (69) is the branch admitting a proxy rather than the
--     policy admitting everybody.
-- ══════════════════════════════════════════════════════════════════════════════

-- ── Section-(i) fixtures. A FRESH practitioner so nothing here can contend with any
--    other section's windows on the `…0114` EXCLUDE, and a MARCH 2027 date no other
--    group touches.
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-00000000000a','authenticated','authenticated','book_unrelated_patient@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-00000000000b','authenticated','authenticated','book_proxydoctor@test.wumi');

INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('c8000000-0000-0000-0000-000000000006','a8000000-0000-0000-0000-00000000000b','Rabia','Durrani');

-- An unrelated patient WITH their own account and their own appointment: without the
-- second half, row (71) could pass because this caller cannot read anything at all.
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b8000000-0000-0000-0000-00000000000b','a8000000-0000-0000-0000-00000000000a',
        authz.issue_app_id(),'Unrelated','Account','male','1991-06-21');

INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES
  -- The INACTIVE dependent's appointment. It EXISTS; the guardian must still not see it.
  ('e8000000-0000-0000-0000-00000000000c','b8000000-0000-0000-0000-000000000003',
   'f8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000006','booked',
   timestamptz '2055-03-15 09:00:00+05', timestamptz '2055-03-15 09:30:00+05','Asia/Karachi'),
  -- The unrelated patient's own appointment — row (71)'s non-vacuity premise.
  ('e8000000-0000-0000-0000-00000000000d','b8000000-0000-0000-0000-00000000000b',
   'f8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000006','booked',
   timestamptz '2055-03-15 10:00:00+05', timestamptz '2055-03-15 10:30:00+05','Asia/Karachi');

-- The dependent's appointment id, captured as the OWNER (row 10 booked it through the RPC,
-- so it has a generated id). M-001: read the value, never compose one.
SELECT set_config('wumi.t_dep_appt',
  (SELECT a.id::text FROM public.appointments a
    WHERE a.patient_id = 'b8000000-0000-0000-0000-000000000002'), true);
SELECT set_config('wumi.t70_owner',
  (SELECT count(*) FROM public.appointments
    WHERE patient_id = 'b8000000-0000-0000-0000-000000000003')::text, true);

-- (69) THE ALLOW, behaviourally, as the scoped role. Four facts in one row: the guardian's
--      direct SELECT returns the dependent's appointment, `is_patient_self` is FALSE for that
--      patient (so it is the NEW branch doing the work and not the old one), the new predicate
--      is TRUE, and the same caller still reads their OWN rows (nothing was traded away).
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- ⚠ THE HELPER ANSWERS ARE TAKEN AS THE OWNER, DELIBERATELY, AND EVERY ROW BELOW FOLLOWS THE
--   SAME SPLIT. `authz` grants no USAGE to `authenticated`, so a direct `authz.*` call inside
--   `SET LOCAL ROLE authenticated` dies with "permission denied for schema authz" rather than
--   answering — which is why sections (b)/(f) call the predicates with the CLAIMS set and the
--   role left alone. The claims are what the helper reads (`auth.uid()`), so the answer is the
--   caller's; only the TABLE reads below need to be executed as the client role, because those
--   are the ones RLS is evaluated for. (Measured, not remembered: the first draft of this
--   section died exactly there.)
SELECT set_config('wumi.t69_self',
  (SELECT authz.is_patient_self('b8000000-0000-0000-0000-000000000002'))::text, true);
SELECT set_config('wumi.t69_proxy',
  (SELECT authz.is_patient_proxy('b8000000-0000-0000-0000-000000000002'))::text, true);

SET LOCAL ROLE authenticated;

SELECT set_config('wumi.t69_dep',
  (SELECT count(*) FROM public.appointments
    WHERE patient_id = 'b8000000-0000-0000-0000-000000000002')::text, true);
SELECT set_config('wumi.t69_own',
  (SELECT count(*) FROM public.appointments
    WHERE patient_id = 'b8000000-0000-0000-0000-000000000001')::text, true);

RESET ROLE;

SELECT is(
  ARRAY[
    current_setting('wumi.t69_dep'),
    current_setting('wumi.t69_self'),
    current_setting('wumi.t69_proxy'),
    (current_setting('wumi.t69_own')::int > 0)::text
  ],
  ARRAY['1', 'false', 'true', 'true'],
  '(69) DF-110 ALLOW: the guardian''s OWN direct SELECT — the same read the patient list and a '
  'realtime subscriber perform — now returns the dependent''s appointment, while '
  'authz.is_patient_self is FALSE for that patient, so the FOURTH branch is what admitted it; '
  'and the caller still reads their own rows');

-- (70) THE DENY, same caller, same call. The inactive dependent's appointment EXISTS (the owner
--      count above is 1), so a zero here is the `status = 'active'` filter refusing a row rather
--      than there being nothing to refuse. An active-only filter never shown refusing an
--      inactive row is indistinguishable from no filter at all.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.t70_proxy',
  (SELECT authz.is_patient_proxy('b8000000-0000-0000-0000-000000000003'))::text, true);

SET LOCAL ROLE authenticated;

SELECT set_config('wumi.t70_guardian',
  (SELECT count(*) FROM public.appointments
    WHERE patient_id = 'b8000000-0000-0000-0000-000000000003')::text, true);

RESET ROLE;

SELECT is(
  ARRAY[
    current_setting('wumi.t70_owner'),
    current_setting('wumi.t70_guardian'),
    current_setting('wumi.t70_proxy'),
    (SELECT status FROM public.patient_relationships
      WHERE patient_id = 'b8000000-0000-0000-0000-000000000003'
        AND proxy_user_id = 'a8000000-0000-0000-0000-000000000001')
  ],
  ARRAY['1', '0', 'false', 'inactive'],
  '(70) DENY: the INACTIVE dependent''s appointment genuinely EXISTS (1 as the owner) and the '
  'guardian who sees the ACTIVE dependent''s row sees ZERO of it — access is not advertised for a '
  'relationship the patient has ended');

-- (71) DENY, the other direction: an unrelated patient with a WORKING session sees their own
--      appointment and zero of the dependent's. Without the first limb this row would pass just
--      as happily against a caller whose session reads nothing at all.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
SELECT set_config('wumi.t71_proxy',
  (SELECT authz.is_patient_proxy('b8000000-0000-0000-0000-000000000002'))::text, true);

SET LOCAL ROLE authenticated;

SELECT set_config('wumi.t71_own',
  (SELECT count(*) FROM public.appointments
    WHERE id = 'e8000000-0000-0000-0000-00000000000d')::text, true);
SELECT set_config('wumi.t71_dep',
  (SELECT count(*) FROM public.appointments
    WHERE patient_id IN ('b8000000-0000-0000-0000-000000000002',
                         'b8000000-0000-0000-0000-000000000003'))::text, true);

RESET ROLE;

SELECT is(
  ARRAY[current_setting('wumi.t71_own'),
        current_setting('wumi.t71_dep'),
        current_setting('wumi.t71_proxy')],
  ARRAY['1', '0', 'false'],
  '(71) DENY: an UNRELATED patient with a working session reads their OWN appointment and ZERO of '
  'either dependent''s — the proxy branch admits a proxy, not everybody');

-- (72) THE ANTI-DRIFT ROW. `authz.is_patient_proxy` is deliberately a SECOND function rather
--      than a call into authz.has_patient_access — putting that four-branch resolver in a SELECT
--      policy would hand consent grantees and break-glass holders a direct base-table read.
--      What must hold instead is that the two AGREE about relationships: same three patients,
--      same three answers. A future edit that moves one and not the other turns this RED.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t72',
  ARRAY[
    (SELECT authz.is_patient_proxy('b8000000-0000-0000-0000-000000000002'))::text,
    (SELECT authz.has_patient_access('b8000000-0000-0000-0000-000000000002'))::text,
    (SELECT authz.is_patient_proxy('b8000000-0000-0000-0000-000000000003'))::text,
    (SELECT authz.has_patient_access('b8000000-0000-0000-0000-000000000003'))::text,
    (SELECT authz.is_patient_proxy('b8000000-0000-0000-0000-00000000000b'))::text,
    (SELECT authz.has_patient_access('b8000000-0000-0000-0000-00000000000b'))::text
  ]::text, true);

SELECT is(
  current_setting('wumi.t72'),
  '{true,true,false,false,false,false}',
  '(72) the new predicate and branch (4) of the consent resolver AGREE on all three patients — '
  'ACTIVE dependent true/true, INACTIVE dependent false/false, stranger false/false — so the '
  'deliberate second definition cannot drift from the resolver it mirrors');

-- (73) THE M-048 DELTA, on the new branch. Widening SELECT must not widen WRITES: an
--      `UPDATE … WHERE` has to read its target through the SELECT policy, which is exactly how a
--      SELECT policy turned out to be load-bearing for writes in Phase 6. The guardian can NOW
--      read this row (69) and still cannot touch it.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT throws_ok(
  $$UPDATE public.appointments SET status = 'cancelled'
     WHERE patient_id = 'b8000000-0000-0000-0000-000000000002'$$,
  '42501', NULL,
  '(73) M-048 DELTA: the PROXY who can now READ the dependent''s row STILL cannot UPDATE it '
  '(42501) — …0112''s revocation fires before RLS is consulted, so the proxy read widening did '
  'not make any client DML reachable');

SELECT throws_ok(
  $$DELETE FROM public.appointments
     WHERE patient_id = 'b8000000-0000-0000-0000-000000000002'$$,
  '42501', NULL,
  '(74) …and DELETE is refused the same way — the sibling verb, checked rather than assumed to '
  'follow from UPDATE');

RESET ROLE;

-- (75) …and NOTHING landed, re-read from the CATALOG rather than inherited from 07-04's pass.
SELECT is(
  ARRAY[
    (SELECT a.status FROM public.appointments a
      WHERE a.patient_id = 'b8000000-0000-0000-0000-000000000002'),
    (SELECT count(*)::text FROM pg_policies
      WHERE schemaname = 'public' AND tablename = 'appointments' AND cmd <> 'SELECT'),
    (SELECT count(*)::text FROM information_schema.role_table_grants
      WHERE table_schema = 'public' AND table_name = 'appointments'
        AND grantee IN ('anon','authenticated')
        AND privilege_type IN ('INSERT','UPDATE','DELETE')),
    (SELECT count(*)::text FROM pg_policies
      WHERE schemaname = 'public' AND tablename = 'appointments'
        AND (COALESCE(qual,'') || ' ' || COALESCE(with_check,'')) LIKE '%has_facility_access%')
  ],
  ARRAY['booked', '0', '0', '0'],
  '(75) the row is still `booked`, there are still ZERO non-SELECT policies, NEITHER client role '
  'holds INSERT/UPDATE/DELETE, and no policy on this table reaches the …0008 NULL-widening helper '
  '— 07-04''s RPC-only write boundary survives the proxy read widening intact');

-- (76) THE TABLE THAT DID **NOT** WIDEN. `public.patients` is still self-or-bypass (`…0025:128`),
--      so a proxy reading their dependent's APPOINTMENT still cannot resolve `patient_id` to a
--      person through a direct SELECT — identity still costs a DEFINER path. This is the M-016
--      limb: the branch published one table's rows, not the whole graph they point at.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t76_direct',
  (SELECT count(*) FROM public.patients
    WHERE id = 'b8000000-0000-0000-0000-000000000002')::text, true);
SELECT set_config('wumi.t76_definer',
  (SELECT count(*) FROM jsonb_array_elements(public.api_list_booking_subjects()) e
    WHERE e->>'patient_id' = 'b8000000-0000-0000-0000-000000000002')::text, true);

RESET ROLE;

SELECT is(
  ARRAY[current_setting('wumi.t76_direct'), current_setting('wumi.t76_definer')],
  ARRAY['0', '1'],
  '(76) M-016: the proxy read did NOT widen public.patients — a DIRECT SELECT for the dependent '
  'still returns ZERO rows, while the DEFINER path (api_list_booking_subjects) does return her. '
  'The appointment row''s patient_id remains an opaque uuid to a raw PostgREST call');

-- (77) THE AUDITED HALF. The policy branch writes NO audit row — a policy cannot — so the
--      audited event is the DETAIL OPEN, which now admits the proxy and files its ONE READ row
--      against the DEPENDENT, naming the guardian. The refused call by the unrelated patient
--      writes NOTHING, so the count is the discriminator rather than the outcome.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.t77_ok',
  ((public.api_get_appointment_detail(current_setting('wumi.t_dep_appt')::uuid))
     ->'appointment'->>'status'), true);

SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);

DO $do77$
BEGIN
  PERFORM public.api_get_appointment_detail(current_setting('wumi.t_dep_appt')::uuid);
  PERFORM set_config('wumi.t77_deny', 'NO_REFUSAL', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('wumi.t77_deny', SQLSTATE || '/' || SQLERRM, true);
END
$do77$;

RESET ROLE;

SELECT is(
  ARRAY[
    current_setting('wumi.t77_ok'),
    current_setting('wumi.t77_deny'),
    (SELECT count(*)::text FROM authz.audit_log
      WHERE action = 'READ' AND new_data->>'op' = 'appointment_detail'
        AND table_name = 'patients'
        AND row_pk     = 'b8000000-0000-0000-0000-000000000002'
        AND actor_uid  = 'a8000000-0000-0000-0000-000000000001'),
    (SELECT count(*)::text FROM authz.audit_log
      WHERE action = 'READ' AND new_data->>'op' = 'appointment_detail'
        AND actor_uid = 'a8000000-0000-0000-0000-00000000000a')
  ],
  ARRAY['booked', 'P0001/not_authorized', '1', '0'],
  '(77) THE AUDITED HALF: the guardian''s detail open on the dependent''s appointment SUCCEEDS and '
  'files EXACTLY ONE authz.audit_log READ row filed against the DEPENDENT naming the guardian — so '
  'it surfaces in the child''s own access history — while the unrelated patient is refused and '
  'writes ZERO. A DENY that still logged would be indistinguishable from an allow in the trail');

-- ══════════════════════════════════════════════════════════════════════════════
-- (j) 07-17 APPENDED (78-84) — THE AUDITED PATIENT-LABEL READ (`…0123`, DF-114).
--     plan(77) → plan(84).
--
--     This is the SECOND read widening in this plan and the more sensitive one: a
--     PATIENT'S NAME, disclosed to a provider. It lives here rather than in
--     booking_labels_test because the DENYs need the cross-facility, receptionist
--     and patient actors section (b)/(f) already built — and a DENY written
--     against an actor who was never admitted to anything proves nothing.
--
--     THE PAIR THAT DISCRIMINATES (M-017 / M-003): (78) and (79) hand the SAME TWO
--     IDS to two different callers and get 2 keys / 0 keys back. Without (78), (79)
--     would pass just as happily against a function that returns {} for everybody;
--     without (79), (78) would pass against one with no scoping at all.
--
--     THE AUDIT COUNT IS PART OF EVERY ROW, not a separate one, because "audited"
--     and "refused" are the two halves of the same claim: a disclosure writes
--     EXACTLY ONE row and a refusal writes ZERO.
-- ══════════════════════════════════════════════════════════════════════════════

-- (78) ALLOW. The row's own facility doctor labels BOTH appointments at f8…01 and the call
--      writes EXACTLY ONE audit row — one per CALL, not one per id, which is what "per access"
--      means for a batch read (the …0064 worklist idiom this is shaped after).
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

SET LOCAL ROLE authenticated;
SELECT set_config('wumi.t78',
  (public.api_get_appointment_patient_labels(
     ARRAY['e8000000-0000-0000-0000-000000000009',
           'e8000000-0000-0000-0000-00000000000d']::uuid[]))::text, true);
RESET ROLE;

SELECT is(
  ARRAY[
    (SELECT count(*)::text FROM jsonb_object_keys(current_setting('wumi.t78')::jsonb)),
    current_setting('wumi.t78')::jsonb
      ->'e8000000-0000-0000-0000-000000000009'->>'patient_label',
    current_setting('wumi.t78')::jsonb
      ->'e8000000-0000-0000-0000-00000000000d'->>'patient_label',
    (SELECT count(*)::text FROM authz.audit_log
      WHERE action = 'READ' AND new_data->>'op' = 'appointment_patient_labels'
        AND actor_uid = 'a8000000-0000-0000-0000-000000000002'),
    (SELECT (new_data->>'purpose') FROM authz.audit_log
      WHERE new_data->>'op' = 'appointment_patient_labels'
        AND actor_uid = 'a8000000-0000-0000-0000-000000000002')
  ],
  ARRAY['2', 'Book Subject', 'Unrelated Account', '1', 'administrative'],
  '(78) DF-114 ALLOW: the facility''s doctor resolves BOTH appointments to a patient DISPLAY NAME, '
  'and the batch wrote EXACTLY ONE authz.audit_log READ row carrying the administrative '
  'purpose-of-use — one per CALL, which is what "per access" means for a batch read');

-- (79) DENY, cross-facility — THE SAME TWO IDS, a different caller, the opposite answer. The
--      doctor at f8…02 genuinely holds appointment.write THERE (row 38's premise), so this is the
--      facility scoping refusing rather than a permissionless caller. Zero keys AND zero audit
--      rows: a refusal that still logged would read like a disclosure in the trail.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000004","role":"authenticated"}', true);

SET LOCAL ROLE authenticated;
SELECT set_config('wumi.t79',
  (public.api_get_appointment_patient_labels(
     ARRAY['e8000000-0000-0000-0000-000000000009',
           'e8000000-0000-0000-0000-00000000000d']::uuid[]))::text, true);
RESET ROLE;

SELECT is(
  ARRAY[
    (SELECT count(*)::text FROM jsonb_object_keys(current_setting('wumi.t79')::jsonb)),
    current_setting('wumi.t79'),
    (SELECT count(*)::text FROM authz.audit_log
      WHERE new_data->>'op' = 'appointment_patient_labels'
        AND actor_uid = 'a8000000-0000-0000-0000-000000000004'),
    (SELECT authz.has_permission('appointment.write',
                                 'f8000000-0000-0000-0000-000000000002'))::text
  ],
  ARRAY['0', '{}', '0', 'true'],
  '(79) DENY: the OTHER clinic''s doctor hands in the SAME two ids and gets an EMPTY object and '
  'ZERO audit rows — while genuinely holding appointment.write at his own facility, so it is the '
  'scoping refusing him and not a caller with no authority anywhere');

-- (80) DENY, the PATIENT caller — and deliberately the strongest form of it. a8…01 OWNS
--      e8…09 and is the ACTIVE PROXY for the dependent's appointment, so both rows are ones this
--      caller can fully SELECT. They still get NO name, because this function has no
--      is_patient_self limb at all: a patient can never obtain a patient name through it, for
--      their own appointment or anyone else's.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SET LOCAL ROLE authenticated;
SELECT set_config('wumi.t80',
  (public.api_get_appointment_patient_labels(
     ARRAY['e8000000-0000-0000-0000-000000000009'::uuid,
           current_setting('wumi.t_dep_appt')::uuid]))::text, true);
SELECT set_config('wumi.t80_sees',
  (SELECT count(*) FROM public.appointments
    WHERE id IN ('e8000000-0000-0000-0000-000000000009'::uuid,
                 current_setting('wumi.t_dep_appt')::uuid))::text, true);
RESET ROLE;

SELECT is(
  ARRAY[
    current_setting('wumi.t80'),
    current_setting('wumi.t80_sees'),
    (SELECT count(*)::text FROM authz.audit_log
      WHERE new_data->>'op' = 'appointment_patient_labels'
        AND actor_uid = 'a8000000-0000-0000-0000-000000000001')
  ],
  ARRAY['{}', '2', '0'],
  '(80) DENY: a PATIENT gets an empty object and ZERO audit rows for BOTH their OWN appointment '
  'and their dependent''s — rows they can genuinely SELECT (2 of them, asserted) — because the '
  'label read has no patient limb whatsoever');

-- (81) THE WIDTH, STATED RATHER THAN BURIED — row (42)'s instance on the label read. a8…07 is a
--      PHARMACIST at f8…01: no appointment.write, no practitioners row, just an active membership.
--      D7-07 makes facility membership the booking authority (the receptionist seam), and this
--      read asks that same predicate rather than inventing a narrower copy — so the receptionist
--      who books the appointment can also see whose it is. If that is ever judged too wide, THIS
--      is the row that changes, and `authz.provider_sees_appointment` is the one place to change.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000007","role":"authenticated"}', true);

SET LOCAL ROLE authenticated;
SELECT set_config('wumi.t81',
  (public.api_get_appointment_patient_labels(
     ARRAY['e8000000-0000-0000-0000-000000000009']::uuid[]))::text, true);
RESET ROLE;

SELECT is(
  ARRAY[
    current_setting('wumi.t81')::jsonb
      ->'e8000000-0000-0000-0000-000000000009'->>'patient_label',
    (SELECT authz.has_permission('appointment.write',
                                 'f8000000-0000-0000-0000-000000000001'))::text,
    (EXISTS (SELECT 1 FROM public.practitioners
              WHERE user_id = 'a8000000-0000-0000-0000-000000000007'))::text,
    (SELECT count(*)::text FROM authz.audit_log
      WHERE new_data->>'op' = 'appointment_patient_labels'
        AND actor_uid = 'a8000000-0000-0000-0000-000000000007')
  ],
  ARRAY['Book Subject', 'false', 'false', '1'],
  '(81) THE INHERITED WIDTH, disclosed: a bare active facility member holding NO appointment.write '
  'and owning NO practitioner row DOES read the patient name — the D7-07 receptionist seam, '
  'exactly as wide as the shipped booking authority and no wider — and their read is audited');

-- (82) The cap RAISEs rather than truncating: a silently short answer renders as "this
--      appointment has no patient", with nothing to tell the caller it was cut off.
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_get_appointment_patient_labels(
      (SELECT array_agg(gen_random_uuid()) FROM generate_series(1, 201)))$$,
  'P0001', 'too_many_ids',
  '(82) over 200 ids the patient-label read RAISEs too_many_ids — it never returns a silently '
  'truncated map');

-- (83) An UNAUTHENTICATED caller is REFUSED, never answered with an empty object — a signed-out
--      client rendering "no patient" would be indistinguishable from a real refusal.
SELECT set_config('request.jwt.claims', '{"role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_get_appointment_patient_labels(
      ARRAY['e8000000-0000-0000-0000-000000000009']::uuid[])$$,
  'P0001', 'not_authenticated',
  '(83) an unauthenticated call to the patient-label read is REJECTED, not answered with {}');

RESET ROLE;

-- (84) The house DEFINER contract, read from the CATALOG rather than by grepping the migration
--      (M-038): plpgsql — never the procedural language the planner inlines, which would strip
--      DEFINER — SECURITY DEFINER, locked search_path, EXECUTEable by `authenticated` and NOT by
--      `anon`. `anon` is not decorative: on hosted Supabase the platform bootstrap grants execute
--      broadly, so this is the line that holds on cloud.
SELECT is(
  ARRAY[
    (SELECT count(*)::int FROM pg_proc p
       JOIN pg_language l ON l.oid = p.prolang
      WHERE p.proname = 'api_get_appointment_patient_labels'
        AND p.pronamespace = 'public'::regnamespace
        AND l.lanname = 'plpgsql' AND p.prosecdef
        AND p.proconfig @> ARRAY['search_path=""']),
    (SELECT count(*)::int FROM pg_proc p
       JOIN pg_language l ON l.oid = p.prolang
      WHERE p.pronamespace = 'authz'::regnamespace
        AND p.proname IN ('is_patient_proxy', 'patient_notice_recipient')
        AND l.lanname = 'plpgsql' AND p.prosecdef AND p.provolatile = 's'
        AND p.proconfig @> ARRAY['search_path=""']),
    has_function_privilege('authenticated',
      'public.api_get_appointment_patient_labels(uuid[])', 'EXECUTE')::int,
    has_function_privilege('anon',
      'public.api_get_appointment_patient_labels(uuid[])', 'EXECUTE')::int,
    (SELECT count(*)::int FROM information_schema.routine_privileges
      WHERE routine_schema = 'authz' AND grantee IN ('anon', 'authenticated')
        AND routine_name = 'patient_notice_recipient')
  ],
  ARRAY[1, 2, 1, 0, 0],
  '(84) the DEFINER footer, from the catalog: the label read and BOTH new helpers are plpgsql '
  'SECURITY DEFINER with search_path='''' (the two helpers additionally STABLE, since a policy '
  'calls one per row); `authenticated` may EXECUTE the label read and `anon` may not; and the '
  'recipient resolver — which answers a question about someone ELSE''s account — is EXECUTEable by '
  'NEITHER client role');

-- ══════════════════════════════════════════════════════════════════════════════
-- (k) 07-16 APPENDED (86-89) — DF-136: `booked_by_self`, the CLINICIAN-facing
--     booking provenance flag (`…0126`). plan(85) → plan(89).
--
--     WHY THIS EXISTS. DF-135 found the client computing "did staff book this?"
--     as `booked_by_uid != <the signed-in user>`, which is the right question
--     only while that user IS the patient. On the staff rail it INVERTED. The
--     client cannot ask the right question: it holds an auth uid and a
--     `patients` row id with nothing mapping them. So the server answers.
--
--     THE ROW THAT DISCRIMINATES IS (88), and it is the reason this is a flag
--     and not a second uid: the obvious shortcut — return the patient's own
--     `user_id` and let the client compare — would hand every clinician a
--     durable identifier for the patient. (88) proves the server knew that uid
--     (because (86) got the right answer) and did NOT ship it. Without (88),
--     (86) would pass just as happily against the leaky implementation.
--
--     (86) is a TRIPLE, not three rows, because the three states only mean
--     something against each other: true / false / NULL must come back from the
--     same call shape on three rows that differ ONLY in `booked_by_uid`.
-- ══════════════════════════════════════════════════════════════════════════════

-- December window — no other group in this file touches it, so these three rows
-- cannot shift any earlier count.
RESET ROLE;
INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status,
   start_time, end_time, timezone, booked_by_uid)
VALUES
  -- k1: the PATIENT booked it themselves.
  ('e8000000-0000-0000-0000-0000000000e1'::uuid,
   'b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
   'c8000000-0000-0000-0000-000000000001','booked',
   timestamptz '2054-12-15 09:00:00+05', timestamptz '2054-12-15 09:30:00+05',
   'Asia/Karachi','a8000000-0000-0000-0000-000000000001'),
  -- k2: the facility DOCTOR booked it for them.
  ('e8000000-0000-0000-0000-0000000000e2'::uuid,
   'b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
   'c8000000-0000-0000-0000-000000000001','booked',
   timestamptz '2054-12-15 10:00:00+05', timestamptz '2054-12-15 10:30:00+05',
   'Asia/Karachi','a8000000-0000-0000-0000-000000000002'),
  -- k3: unknowable — a seeded/legacy row with no booker recorded.
  ('e8000000-0000-0000-0000-0000000000e3'::uuid,
   'b8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
   'c8000000-0000-0000-0000-000000000001','booked',
   timestamptz '2054-12-15 11:00:00+05', timestamptz '2054-12-15 11:30:00+05',
   'Asia/Karachi', NULL);

-- (86) THE THREE STATES, read by the patient. Asserted on the JSONB value, not the
--      text projection, because `->>` collapses JSON null and SQL NULL into the same
--      thing and this row's whole point is telling "not self" from "unknowable".
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT is(
  ARRAY[
    ((public.api_get_appointment_detail('e8000000-0000-0000-0000-0000000000e1'::uuid))
       -> 'appointment' -> 'booked_by_self')::text,
    ((public.api_get_appointment_detail('e8000000-0000-0000-0000-0000000000e2'::uuid))
       -> 'appointment' -> 'booked_by_self')::text,
    ((public.api_get_appointment_detail('e8000000-0000-0000-0000-0000000000e3'::uuid))
       -> 'appointment' -> 'booked_by_self')::text
  ],
  ARRAY['true', 'false', 'null'],
  '(86) booked_by_self is TRI-STATE and each state is reachable: true when the patient booked it, '
  'false when someone else did, and JSON null when booked_by_uid is absent — three rows differing '
  'in nothing but that column');

-- (87) THE CLINICIAN GETS THE SAME ANSWER. This is the DF-136 use case: the flag has to be
--      readable on the STAFF rail, by the row's own facility doctor, or the fix is decorative.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT is(
  ((public.api_get_appointment_detail('e8000000-0000-0000-0000-0000000000e2'::uuid))
     -> 'appointment' -> 'booked_by_self')::text,
  'false',
  '(87) the row''s own facility DOCTOR reads the same flag the patient does — the answer is a '
  'property of the ROW, not of the reader, which is exactly what the client could not compute');

-- (88) THE INGREDIENT NEVER SHIPS. k2 was booked by the doctor, so the PATIENT'S uid
--      (a8…01) is NOT this row's booked_by_uid — which makes it a clean probe: the server
--      had to know that uid to answer (87), and the payload must still not contain it.
SELECT is(
  ARRAY[
    (((public.api_get_appointment_detail('e8000000-0000-0000-0000-0000000000e2'::uuid))
       -> 'appointment')::text
       LIKE '%a8000000-0000-0000-0000-000000000001%')::int,
    (((public.api_get_appointment_detail('e8000000-0000-0000-0000-0000000000e2'::uuid))
       -> 'appointment') ? 'user_id')::int,
    (((public.api_get_appointment_detail('e8000000-0000-0000-0000-0000000000e2'::uuid))
       -> 'appointment') ? 'booked_by_self')::int
  ],
  ARRAY[0, 0, 1],
  '(88) the flag is computed from the patient''s user_id and that uid NEVER crosses the wire: it '
  'appears nowhere in the payload, there is no user_id key, and only the boolean answer is '
  'present. Returning the uid for the client to compare would have passed (86) and (87) too');

-- (89) THE ALLOW-LIST IS OTHERWISE UNTOUCHED (M-048 — a revision that ADDS surface voids the
--      prior audit, so re-assert the shape rather than assuming one key was appended cleanly).
SELECT is(
  ARRAY[
    (SELECT count(*)::int FROM jsonb_object_keys(
       (public.api_get_appointment_detail('e8000000-0000-0000-0000-0000000000e1'::uuid))
         -> 'appointment')),
    (((public.api_get_appointment_detail('e8000000-0000-0000-0000-0000000000e1'::uuid))
       -> 'appointment') ? 'fhir_extensions')::int
  ],
  ARRAY[20, 0],
  '(89) the projection carries EXACTLY the 19 pre-existing keys plus booked_by_self, and '
  'fhir_extensions is still excluded — `…0116`''s forward constraint survives the widening');


-- ══════════════════════════════════════════════════════════════════════════════
-- (l) 07-16 APPENDED (90-95) — DF-112: an appointment can no longer be CREATED in
--     a window that has already started (`…0127`). plan(89) → plan(95).
--
--     WHY THIS EXISTS. Reproduced 2054-09-05 against the dev seed: with the grid
--     widened backwards so a past Friday was genuinely published, the seeded
--     patient called api_book_appointment for a window TWO DAYS GONE and got
--     `"booked": true`, writing a `booked` row with start_time < now(). Nothing
--     in the booking path consulted the clock. The client already dropped such a
--     slot, but the client is not the authority.
--
--     THE ROW THAT DISCRIMINATES IS (91)'s last element. It asserts that
--     authz.is_bookable_window STILL answers `true` for that same past window —
--     because it answers "is this on the published grid?", which is a different
--     question and remains correctly TRUE. Without it, this section would pass
--     just as happily against a "fix" that broke the grid gate instead, and the
--     15 assertions in availability_test.sql that pin the grid contract would be
--     the only thing left standing between us and that.
--
--     EVERY DATE BELOW IS RELATIVE (same weekday, -7d / +7d). That is deliberate
--     and is not the house style in this file: a temporal rule tested against an
--     absolute literal stops testing anything the day the literal goes past, and
--     would then fail for the wrong reason. -7/+7 also keeps the same weekday, so
--     the all-week fixture grid covers both, and never straddles midnight.
--
--     ⚠ THE REST OF THIS FILE IS NOT RELATIVE, AND THAT NOW MATTERS. Its ~42
--     absolute dates encode meaning (specific weekdays, a Christmas closed
--     override, DST boundaries) and must NOT be mechanically relativised. But
--     once real time passes them, every row that BOOKS through the RPC will fail
--     with `in_the_past`. Row (95) is the early-warning: it goes red first, and
--     says what to do, so nobody debugs 40 red rows looking for a code defect.
-- ══════════════════════════════════════════════════════════════════════════════

-- (90) THE GATE ITSELF, AT ITS BOUNDARY. `<=`, not `<`, and that is not a detail:
--      the client keeps a slot only when `s.start.toUtc().isAfter(now.toUtc())`,
--      so it drops `start == now`. Asserting the boundary here is what makes the
--      two layers agree on the INSTANT rather than merely in spirit.
RESET ROLE;

SELECT is(
  ARRAY[
    authz.is_past_window(now() - interval '1 second')::text,
    authz.is_past_window(now())::text,
    authz.is_past_window(now() + interval '1 second')::text,
    authz.is_past_window(NULL)::text
  ],
  ARRAY['true', 'true', 'false', 'false'],
  '(90) authz.is_past_window is true for a window already started, TRUE at the exact instant '
  '(matching the client filter it has to agree with), false for the future, and false — not '
  'NULL — for a NULL start, so a missing argument is never relabelled as a timing refusal');

-- (91) THE REPORTED DEFECT. A patient books a window one week gone.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t91', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  ((now() AT TIME ZONE 'Asia/Karachi')::date - 7 + time '09:00') AT TIME ZONE 'Asia/Karachi',
  ((now() AT TIME ZONE 'Asia/Karachi')::date - 7 + time '09:30') AT TIME ZONE 'Asia/Karachi'
  ))::text, true);

RESET ROLE;

SELECT is(
  ARRAY[
    current_setting('wumi.t91')::jsonb->>'booked',
    current_setting('wumi.t91')::jsonb->>'reason',
    current_setting('wumi.t91')::jsonb->>'detail',
    (SELECT count(*)::text FROM public.appointments
      WHERE start_time =
        ((now() AT TIME ZONE 'Asia/Karachi')::date - 7 + time '09:00') AT TIME ZONE 'Asia/Karachi'),
    authz.is_bookable_window(
      'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
      ((now() AT TIME ZONE 'Asia/Karachi')::date - 7 + time '09:00') AT TIME ZONE 'Asia/Karachi',
      ((now() AT TIME ZONE 'Asia/Karachi')::date - 7 + time '09:30') AT TIME ZONE 'Asia/Karachi'
      )::text
  ],
  ARRAY['false', 'not_bookable', 'in_the_past', '0', 'true'],
  '(91) booking a window that has already started is refused with the typed in_the_past detail '
  'and writes NOTHING — while is_bookable_window still says true for that same window, which is '
  'what proves the refusal came from the new temporal gate and not from a broken grid gate');

-- (92) THE BYPASS, AND ITS POSITIVE CONTROL IN THE SAME ROW (M-003). The D7-05
--      force-overbook is the ONE path that skips the window gate, so it is the one
--      path on which this defect would survive a gate-only fix. Both halves are
--      asserted together because a "fix" that simply broke overbooking would pass
--      the first half alone.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000007","role":"authenticated"}', true);

SELECT set_config('wumi.t92_past', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  ((now() AT TIME ZONE 'Asia/Karachi')::date - 7 + time '10:00') AT TIME ZONE 'Asia/Karachi',
  ((now() AT TIME ZONE 'Asia/Karachi')::date - 7 + time '10:30') AT TIME ZONE 'Asia/Karachi',
  true, 'walk-in, consultant agreed'))::text, true);

SELECT set_config('wumi.t92_future', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  ((now() AT TIME ZONE 'Asia/Karachi')::date + 7 + time '10:00') AT TIME ZONE 'Asia/Karachi',
  ((now() AT TIME ZONE 'Asia/Karachi')::date + 7 + time '10:30') AT TIME ZONE 'Asia/Karachi',
  true, 'walk-in, consultant agreed'))::text, true);

RESET ROLE;

SELECT is(
  ARRAY[
    current_setting('wumi.t92_past')::jsonb->>'booked',
    current_setting('wumi.t92_past')::jsonb->>'detail',
    current_setting('wumi.t92_future')::jsonb->>'booked',
    current_setting('wumi.t92_future')::jsonb->>'is_overbook'
  ],
  ARRAY['false', 'in_the_past', 'true', 'true'],
  '(92) a staff force-overbook cannot buy its way into the past — the D7-05 bypass skips the '
  'WINDOW rule, never the clock — while the same overbook in the future still succeeds and is '
  'still flagged, so the bypass was closed rather than the feature broken');

-- (93) THE SIBLING WRITER (M-006). api_reschedule_appointment creates an
--      appointment too, so it carries the twin gate. The second half is the LBF-10
--      hazard: this writer CANCELS the original before writing the successor, so a
--      refusal arriving in the wrong place would destroy a live booking and leave
--      nothing in its place.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t93_src', (public.api_book_appointment(
  'b8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
  'f8000000-0000-0000-0000-000000000001',
  ((now() AT TIME ZONE 'Asia/Karachi')::date + 7 + time '11:00') AT TIME ZONE 'Asia/Karachi',
  ((now() AT TIME ZONE 'Asia/Karachi')::date + 7 + time '11:30') AT TIME ZONE 'Asia/Karachi'
  ))::text, true);

SELECT set_config('wumi.t93_move', (public.api_reschedule_appointment(
  (current_setting('wumi.t93_src')::jsonb->>'id')::uuid,
  ((now() AT TIME ZONE 'Asia/Karachi')::date - 7 + time '11:00') AT TIME ZONE 'Asia/Karachi',
  ((now() AT TIME ZONE 'Asia/Karachi')::date - 7 + time '11:30') AT TIME ZONE 'Asia/Karachi'
  ))::text, true);

RESET ROLE;

SELECT is(
  ARRAY[
    current_setting('wumi.t93_src')::jsonb->>'booked',
    current_setting('wumi.t93_move')::jsonb->>'rescheduled',
    current_setting('wumi.t93_move')::jsonb->>'reason',
    current_setting('wumi.t93_move')::jsonb->>'detail',
    (SELECT status FROM public.appointments
      WHERE id = (current_setting('wumi.t93_src')::jsonb->>'id')::uuid)
  ],
  ARRAY['true', 'false', 'not_bookable', 'in_the_past', 'booked'],
  '(93) the SIBLING writer refuses a move into the past with the same typed detail, and the '
  'original survives the refusal still booked — a gate added to one writer and not the other is '
  'the sibling-path defeat, and here it would have destroyed a live appointment');

-- (94) THE READ PATH. api_get_available_slots states in its own body that it emits
--      only what the writers accept; that agreement is now two gates, so a passed
--      window must stop being offered. Asserted as a PAIR over the SAME weekday
--      grid — a filter that simply emptied the list would pass the first half.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.t94',
  jsonb_array_length(public.api_get_available_slots(
    'c8000000-0000-0000-0000-000000000002','f8000000-0000-0000-0000-000000000001',
    ((now() AT TIME ZONE 'Asia/Karachi')::date - 7)))::text
  || '/' ||
  jsonb_array_length(public.api_get_available_slots(
    'c8000000-0000-0000-0000-000000000002','f8000000-0000-0000-0000-000000000001',
    ((now() AT TIME ZONE 'Asia/Karachi')::date + 7)))::text, true);

RESET ROLE;

SELECT is(
  current_setting('wumi.t94'),
  '0/8',
  '(94) a day that has wholly passed offers ZERO free slots, while the identical published grid '
  'one week ahead still offers all 8 — so the passed-window filter discriminates by TIME rather '
  'than emptying the list, and the slot-taken recovery card (built from this RPC via '
  'advisory_next_free) can no longer suggest a time that has gone');

-- (95) THE STALENESS EARLY-WARNING. Not a property of the code — a property of
--      THIS FILE's fixtures, and the one row that will go red first when they rot.
--      Re-derive the date with:
--        grep -ohE "timestamptz '20[0-9]{2}-[0-9]{2}-[0-9]{2}" \
--          supabase/tests/appointment_booking_test.sql | sort -u | head -1
--      (first measured 2026-09-05 as 2026-10-01, the earliest of 42 distinct literals; every fixture date was later moved forward 28 years, a whole Gregorian cycle, so each weekday, the holiday override and every DST boundary is unchanged).
SELECT ok(
  now() < timestamptz '2054-10-01 00:00:00+05',
  '(95) EARLY WARNING, not a code defect: every absolute date this file books at is still in the '
  'future. When this row fails, api_book_appointment will correctly start refusing those fixtures '
  'with in_the_past — move the fixture dates forward; do NOT relax the temporal gate, and do NOT '
  'mechanically relativise the other dates, which encode weekdays, a holiday override and DST');
SELECT * FROM finish();

ROLLBACK;
