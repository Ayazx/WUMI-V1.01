-- ════════════════════════════════════════════════════════════════════════════
-- Phase-7 Scheduling & Atomic Booking — AVAILABILITY SUBSTRATE
-- (APPT-01 / D7-01 / D7-02 / D7-27 / D7-35).
-- ════════════════════════════════════════════════════════════════════════════
-- STATUS: GREENED by plan 07-07 (wave 3). The four Wave-0 skip rows are now real
-- assertions (1)-(4); 07-07 APPENDED 35 more, so plan(4) became plan(39).
-- ZERO skips remain in this file.
--
-- ── THE PROPERTY THIS FILE PROTECTS ─────────────────────────────────────────
-- Free times are COMPUTE-ON-READ (RESEARCH LBF-6, recommendation B): the
-- exclusion constraint stays the SINGLE authority. A materialised slots table
-- would create two truths, which is the exact class of bug that produced the
-- prior build's slot-hijack. Row (4) is what keeps the two in step — an advisory
-- list that disagrees with the authoritative gate is a UX that hands users a
-- slot the server will then refuse.
--
-- ── ZONE DISCIPLINE (M-027, and it has already bitten this project) ─────────
-- Every day-boundary assertion PINS AN EXPLICIT ZONE. Never compare a local-tz
-- value against a server-tz now() truncation: that assertion passed locally by
-- timing luck and FAILED on the cloud pgTAP run (2026-07-13). Row (3) does it
-- the discriminating way — it does not re-implement the function it is testing
-- (M-025's lockstep trap). It creates TWO facilities, one 'Asia/Karachi' and one
-- 'UTC', and renders BOTH day-starts IN AN EXPLICIT 'Asia/Karachi' frame:
--   • the Pakistani facility's day must start at 00:00 PKT;
--   • the UTC facility's day must start at 05:00 PKT.
-- A function that computed the SERVER day would return 05:00 PKT for BOTH — i.e.
-- the exact `…0072` defect — so the row can only pass when the FACILITY's own
-- zone is really what is applied. Row (38) does the same for the projection.
--
-- ── WHY THE DENIALS HERE ARE NOT VACUOUS (M-003 / M-017) ────────────────────
-- A DENY test passes trivially if the caller was never privileged. Rows (5), (6),
-- (11-premise), (15) and (18) are PREMISE assertions proving, against the LIVE
-- schema, that the actor being refused is a real, active facility member, that
-- the branch that WOULD have admitted them genuinely works for somebody else, and
-- that the thing being suppressed genuinely exists when the suppressor is absent.
-- Without them a green suite would be indistinguishable from one where nobody had
-- permission and no rule had any hours.
--
-- ── WHY SOME ASSERTIONS RUN UNDER `RESET ROLE` ─────────────────────────────
-- The `authenticated` role deliberately lacks USAGE on the locked-down authz
-- schema (auth_rls_test.sql:147-151), so authz.* resolvers cannot be called AS
-- `authenticated`. `auth.uid()` reads the request.jwt.claims GUC regardless of DB
-- role, so the claims below select the intended actor either way. Same idiom as
-- appointment_write_boundary_test.sql (8)-(10). State assertions also run RLS-
-- bypassed, so a "denied" write is proven by the ABSENCE of the row, not by a
-- read that would have returned nothing anyway.
--
-- ── FIXTURE DATES ARE PINNED, AND THEIR WEEKDAYS WERE READ, NOT ASSUMED ─────
-- Measured on this stack 2026-07-28 (`SELECT EXTRACT(DOW …)`), not recalled:
--   2054-09-06 Sun(0) · 2054-09-07 Mon(1) · 2054-09-08 Tue(2) · 2054-09-09 Wed(3)
--   2054-09-10 Thu(4) · 2054-09-11 Fri(5) · 2054-09-12 Sat(6)
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(49);

-- ════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained → cloud-portable). Prefixes a8…/f8…/c8…/b8…/e8…/ad…/ae…
--   a8…01  the DOCTOR — 'doctor' at f8…01; owns practitioner c8…01 (the SELF branch).
--   a8…02  the DELEGATE — 'nurse' at f8…01, given an ACTIVE availability_delegates row.
--   a8…03  the NON-DELEGATE — 'pharmacist' at f8…01. A REAL, ACTIVE facility member with
--          no delegate row and no availability.write: the DENY that must hold.
--   a8…04  the CLINIC ADMIN at f8…01 — holds availability.write there (the admin branch).
--   a8…05  a CLINIC ADMIN AT ANOTHER FACILITY (f8…02) — holds availability.write at f8…02
--          and must STILL be refused here. This is the M-017 discriminator: a global
--          permission check would have admitted them.
--   a8…06  the PATIENT — the ordinary caller of api_get_available_slots.
--   f8…01  'Availability Test Clinic' (zone defaults to Asia/Karachi — `…0113`).
--   f8…02  'Availability Other Clinic'.
--   f8…03  'Availability UTC Facility', timezone 'UTC' — the zone discriminator.
--   ad…    template rules · ae…  overrides · e8…01  a booked appointment.
-- INSERT INTO auth.users fires authz.on_signup → user_coarse_roles status='active',
-- so authz.is_active() passes with no extra setup.
-- All timestamps are explicit-offset literals (M-027).
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000001','authenticated','authenticated','avail_doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000002','authenticated','authenticated','avail_delegate@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000003','authenticated','authenticated','avail_stranger@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000004','authenticated','authenticated','avail_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000005','authenticated','authenticated','avail_otheradmin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000006','authenticated','authenticated','avail_patient@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('f8000000-0000-0000-0000-000000000001','Availability Test Clinic'),
  ('f8000000-0000-0000-0000-000000000002','Availability Other Clinic');

INSERT INTO public.facilities (id, name, timezone) VALUES
  ('f8000000-0000-0000-0000-000000000003','Availability UTC Facility','UTC');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001','doctor'),
  ('a8000000-0000-0000-0000-000000000002','f8000000-0000-0000-0000-000000000001','nurse'),
  ('a8000000-0000-0000-0000-000000000003','f8000000-0000-0000-0000-000000000001','pharmacist'),
  ('a8000000-0000-0000-0000-000000000004','f8000000-0000-0000-0000-000000000001','clinic_admin'),
  ('a8000000-0000-0000-0000-000000000005','f8000000-0000-0000-0000-000000000002','clinic_admin');

INSERT INTO public.practitioners (id, user_id, given_name, family_name)
VALUES ('c8000000-0000-0000-0000-000000000001','a8000000-0000-0000-0000-000000000001','Sana','Iqbal');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b8000000-0000-0000-0000-000000000001','a8000000-0000-0000-0000-000000000006',
        authz.issue_app_id(),'Avail','Patient','female','1993-02-11');

INSERT INTO public.availability_delegates (practitioner_id, delegate_user_id, granted_by, active)
VALUES ('c8000000-0000-0000-0000-000000000001','a8000000-0000-0000-0000-000000000002',
        'a8000000-0000-0000-0000-000000000001', true);

-- The weekly template. Each weekday carries exactly the property one assertion needs.
INSERT INTO public.practitioner_availability
  (id, practitioner_id, organization_id, weekday, starts_at_local, ends_at_local,
   slot_minutes, effective_from, effective_to, active)
VALUES
  -- Mon(1): TWO NON-OVERLAPPING sessions → BOTH must project (8 + 6 = 14 slots).
  ('ad000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001',1,'09:00','13:00',30,'2026-01-01',NULL,true),
  ('ad000000-0000-0000-0000-000000000002','c8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001',1,'17:00','20:00',30,'2026-01-01',NULL,true),
  -- Tue(2): real hours, SUPPRESSED on 2054-09-08 by a `closed` override.
  ('ad000000-0000-0000-0000-000000000003','c8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001',2,'09:00','12:00',30,'2026-01-01',NULL,true),
  -- Wed(3): real hours, REPLACED on 2054-09-09 by a `custom` override.
  ('ad000000-0000-0000-0000-000000000004','c8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001',3,'09:00','12:00',30,'2026-01-01',NULL,true),
  -- Thu(4): TWO OVERLAPPING rules — the deterministic tie-break. The row with the HIGHER
  --         effective_from wins outright; the other overlaps it and is dropped. Reversing the
  --         order would yield 6 slots of 30 min instead of 1 of 60 — fully discriminating.
  ('ad000000-0000-0000-0000-000000000005','c8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001',4,'09:00','12:00',30,'2026-01-01',NULL,true),
  ('ad000000-0000-0000-0000-000000000006','c8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001',4,'10:00','11:00',60,'2026-06-01',NULL,true),
  -- Fri(5): one INACTIVE rule and one EXPIRED rule → the day must project NOTHING.
  ('ad000000-0000-0000-0000-000000000007','c8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001',5,'09:00','12:00',30,'2026-01-01',NULL,false),
  ('ad000000-0000-0000-0000-000000000008','c8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001',5,'13:00','15:00',30,'2026-01-01','2026-01-31',true),
  -- The SAME 09:00 wall time, at a facility whose zone is UTC (row 38).
  ('ad000000-0000-0000-0000-000000000009','c8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000003',1,'09:00','10:00',60,'2026-01-01',NULL,true);

INSERT INTO public.practitioner_availability_overrides
  (id, practitioner_id, organization_id, override_date, kind,
   starts_at_local, ends_at_local, slot_minutes, reason)
VALUES
  ('ae000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001','2054-09-08','closed',NULL,NULL,NULL,'Public holiday'),
  ('ae000000-0000-0000-0000-000000000002','c8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001','2054-09-09','custom','14:00','15:00',20,'Short afternoon clinic');

-- A LIVE booking occupying the Monday 09:00-09:30 window (rows 2 and 28).
INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES
  ('e8000000-0000-0000-0000-000000000001','b8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001','c8000000-0000-0000-0000-000000000001','booked',
   timestamptz '2054-09-07 09:00:00+05', timestamptz '2054-09-07 09:30:00+05','Asia/Karachi');

-- ════════════════════════════════════════════════════════════════════════════
-- (1) [W0 row 1, FLIPPED by 07-07] D7-01 — a NON-DELEGATE cannot edit the doctor's
--     template. Proven BEHAVIOURALLY as that actor, through the only writer that
--     exists (the table itself is SELECT-only for every client), not by reading the
--     policy text. Premises (5)/(6) prove this caller is a real, active facility
--     member for whom no branch of the authority happens to be true.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000003","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_upsert_availability_template(
      'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
      6, time '08:00', time '10:00', 60)$$,
  'P0001', 'not_authorized',
  '(1) D7-01: a facility member who is NEITHER the practitioner, NOR a delegate, NOR an '
  'availability.write holder is REFUSED (not_authorized) when editing the doctor''s template');

RESET ROLE;

-- ════════════════════════════════════════════════════════════════════════════
-- (2) [W0 row 2, FLIPPED] The free-slots list EXCLUDES a window already booked.
--     14 candidate starts exist on the Monday; exactly ONE is occupied by e8…01, so
--     13 are free and the 09:00 entry carries taken=true. Compute-on-read: no slot row
--     was written when the appointment was created — the anti-join simply sees it.
-- ════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000006","role":"authenticated"}', true);

SELECT is(
  (SELECT array[
     count(*)::int,
     count(*) FILTER (WHERE (e->>'taken')::boolean IS FALSE)::int,
     count(*) FILTER (WHERE e->>'start_local' = '09:00' AND (e->>'taken')::boolean)::int]
   FROM jsonb_array_elements(public.api_get_available_slots(
          'c8000000-0000-0000-0000-000000000001',
          'f8000000-0000-0000-0000-000000000001','2054-09-07')) e),
  ARRAY[14, 13, 1],
  '(2) the free-slots projection lists all 14 Monday candidates, marks exactly the ONE booked '
  '09:00 window taken, and leaves 13 free — the booked window is excluded from the free set');

-- ════════════════════════════════════════════════════════════════════════════
-- (3) [W0 row 3, FLIPPED] D7-27 — the day boundary is the FACILITY's midnight, and the
--     assertion pins an EXPLICIT zone on BOTH sides. Deliberately NOT a re-implementation
--     of the function under test (M-025): the discrimination comes from comparing two
--     facilities whose zones differ. A server-day implementation returns 05:00 PKT for
--     BOTH — that is the `…0072` defect this row exists to catch.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  ARRAY[
    (authz.facility_day_start('f8000000-0000-0000-0000-000000000001') AT TIME ZONE 'Asia/Karachi')::time,
    (authz.facility_day_start('f8000000-0000-0000-0000-000000000003') AT TIME ZONE 'Asia/Karachi')::time
  ],
  ARRAY[time '00:00:00', time '05:00:00'],
  '(3) D7-27: the Asia/Karachi facility''s day starts at 00:00 PKT while the UTC facility''s '
  'starts at 05:00 PKT — rendered in an EXPLICIT zone, so a server-day implementation (the '
  '`…0072` bug) would return 05:00 for both and turn this RED (M-027)');

-- ════════════════════════════════════════════════════════════════════════════
-- (4) [W0 row 4, FLIPPED] THE ADVISORY LIST EQUALS THE AUTHORITATIVE GATE.
--     Every start api_get_available_slots emits satisfies authz.is_bookable_window, and
--     starts it OMITS (an off-grid 09:10 on a template day; 09:00 on a closed day) do not.
--     Run RLS-bypassed because is_bookable_window is DEFINER-internal (no client EXECUTE).
-- ════════════════════════════════════════════════════════════════════════════
SELECT ok(
  (SELECT count(*) FROM jsonb_array_elements(public.api_get_available_slots(
            'c8000000-0000-0000-0000-000000000001',
            'f8000000-0000-0000-0000-000000000001','2054-09-07')) e
    WHERE NOT authz.is_bookable_window('c8000000-0000-0000-0000-000000000001',
            'f8000000-0000-0000-0000-000000000001',
            (e->>'start')::timestamptz, (e->>'end')::timestamptz)) = 0
  AND NOT authz.is_bookable_window('c8000000-0000-0000-0000-000000000001',
        'f8000000-0000-0000-0000-000000000001',
        timestamptz '2054-09-07 09:10:00+05', timestamptz '2054-09-07 09:40:00+05')
  AND NOT authz.is_bookable_window('c8000000-0000-0000-0000-000000000001',
        'f8000000-0000-0000-0000-000000000001',
        timestamptz '2054-09-08 09:00:00+05', timestamptz '2054-09-08 09:30:00+05'),
  '(4) THE ADVISORY LIST EQUALS THE AUTHORITATIVE GATE: EVERY start api_get_available_slots '
  'returns satisfies authz.is_bookable_window, and two starts it OMITS (an off-grid 09:10, and '
  '09:00 on a closed day) return FALSE — one derivation, so the two cannot drift');

-- ════════════════════════════════════════════════════════════════════════════
-- (5)-(6) [APPENDED] THE PREMISES for (1). Without them (1) could be passing because
--         nobody was privileged and the delegate branch never worked at all.
-- ════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000003","role":"authenticated"}', true);

SELECT ok(
      authz.is_active('a8000000-0000-0000-0000-000000000003')
  AND authz.has_facility_access('f8000000-0000-0000-0000-000000000001')
  AND NOT authz.can_edit_availability('c8000000-0000-0000-0000-000000000001'),
  '(5) PREMISE: the refused caller is an ACTIVE member of the very clinic (has_facility_access '
  'is TRUE for them) and can_edit_availability is nevertheless FALSE — (1) is a real refusal of '
  'a real insider, not a no-op (M-003/M-017)');

SELECT ok(
  NOT authz.has_permission('availability.write', 'f8000000-0000-0000-0000-000000000001'),
  '(6) PREMISE: that caller holds NO availability.write at the clinic — so the admin branch is '
  'the door they lack, and the delegate branch is the other; both are genuinely shut for them');

-- ════════════════════════════════════════════════════════════════════════════
-- (7)-(8) [APPENDED] THE DELEGATE CAN EDIT — the positive half of D7-01, proven by a
--         successful RPC call AND by the row landing (state proof, RLS-bypassed).
--         weekday 6 (Saturday) is used for every RPC-written rule so it cannot disturb
--         the Mon-Fri projections asserted elsewhere.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

SELECT lives_ok(
  $$SELECT set_config('wumi.avail_test_tpl',
      public.api_upsert_availability_template(
        'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
        6, time '08:00', time '10:00', 60) ->> 'id', true)$$,
  '(7) D7-01: an ACTIVE DELEGATE CAN edit the doctor''s availability template');

RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.practitioner_availability a
    WHERE a.id::text = current_setting('wumi.avail_test_tpl', true)
      AND a.weekday = 6 AND a.created_by = 'a8000000-0000-0000-0000-000000000002'),
  1,
  '(8) … and the rule LANDED, stamped with the delegate as created_by (asserted RLS-bypassed)');

-- ════════════════════════════════════════════════════════════════════════════
-- (9)-(10) [APPENDED] The other two authority branches genuinely work: the practitioner
--          themselves, and a facility admin holding availability.write at THIS clinic.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT lives_ok(
  $$SELECT public.api_upsert_availability_template(
      'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
      6, time '10:00', time '11:00', 60)$$,
  '(9) SELF: the practitioner can edit their own availability template');

SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000004","role":"authenticated"}', true);

SELECT lives_ok(
  $$SELECT public.api_upsert_availability_template(
      'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
      6, time '11:00', time '12:00', 60)$$,
  '(10) ADMIN: a clinic_admin holding availability.write AT THIS CLINIC can edit the '
  'practitioner''s template — so the admin branch is live, and (11)/(12) are not passing '
  'because the branch is simply broken');

RESET ROLE;

-- ════════════════════════════════════════════════════════════════════════════
-- (11)-(12) [APPENDED] M-017, the discriminating question for the admin branch: is it
--           TRUE for an actor it must NOT be true for? A clinic_admin at ANOTHER facility
--           genuinely holds availability.write THERE — a global has_permission(perm, NULL)
--           check would have admitted them. The shared-facility form refuses.
-- ════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000005","role":"authenticated"}', true);

SELECT ok(
      authz.has_permission('availability.write', 'f8000000-0000-0000-0000-000000000002')
  AND NOT authz.can_edit_availability('c8000000-0000-0000-0000-000000000001'),
  '(11) M-017: an admin who genuinely HOLDS availability.write at their OWN facility is still '
  'FALSE for a practitioner who does not work there — the authority is facility-scoped through '
  'the PRACTITIONER''s memberships, not a global permission check');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000005","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_upsert_availability_template(
      'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
      6, time '06:00', time '07:00', 60)$$,
  'P0001', 'not_authorized',
  '(12) … and their RPC call is REFUSED behaviourally, not merely by the helper''s return value');

RESET ROLE;

-- ════════════════════════════════════════════════════════════════════════════
-- (13)-(15) [APPENDED] THE ESCALATION PATH IS SHUT. A delegate can edit the calendar but
--           must NEVER be able to appoint delegates — otherwise the authority is
--           self-perpetuating and transitively grantable to anyone. This is the M-003
--           question asked of the delegates table specifically: what else can write it?
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_set_availability_delegate(
      'c8000000-0000-0000-0000-000000000001','a8000000-0000-0000-0000-000000000003', true)$$,
  'P0001', 'not_authorized',
  '(13) ESCALATION SHUT: an ACTIVE DELEGATE — who CAN edit the template (7) — is REFUSED when '
  'appointing a further delegate (api_set_availability_delegate is gated by the NARROWER '
  'authz.can_grant_availability_delegate)');

RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.availability_delegates d
    WHERE d.practitioner_id  = 'c8000000-0000-0000-0000-000000000001'
      AND d.delegate_user_id = 'a8000000-0000-0000-0000-000000000003'),
  0,
  '(14) … and NO delegate row was created for the stranger (asserted RLS-bypassed)');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT lives_ok(
  $$SELECT public.api_set_availability_delegate(
      'c8000000-0000-0000-0000-000000000001','a8000000-0000-0000-0000-000000000003', true)$$,
  '(15) PREMISE for (13): the SAME call by the PRACTITIONER SUCCEEDS — so (13) is the authority '
  'gate refusing, not a broken RPC');

RESET ROLE;

-- ════════════════════════════════════════════════════════════════════════════
-- (16) [APPENDED] The DF-104 shape, closed on the way in: neither authority helper widens
--      on a NULL argument. Both tables' practitioner_id is NOT NULL (row 33), so this is
--      belt-and-braces — but a NULL-widening helper is exactly what made
--      has_facility_access(NULL) exploitable on public.appointments.
-- ════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT ok(
      NOT authz.can_edit_availability(NULL)
  AND NOT authz.can_grant_availability_delegate(NULL),
  '(16) both authority helpers are FALSE for a NULL practitioner — no NULL-argument widening '
  '(the has_facility_access(NULL) / DF-104 shape, closed before it ships)');

-- ════════════════════════════════════════════════════════════════════════════
-- (17)-(18) [APPENDED] D7-01b — the override BEATS the template, and `closed` yields
--           nothing. (18) pairs the closed day with the SAME weekday one week later, where
--           no override exists, so it proves the SUPPRESSION rather than an empty template.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT array[
     count(*)::int,
     count(*) FILTER (WHERE e->>'source' = 'override')::int,
     count(*) FILTER (WHERE e->>'slot_minutes' = '20')::int,
     count(*) FILTER (WHERE e->>'start_local' >= '14:00')::int]
   FROM jsonb_array_elements(public.api_get_available_slots(
          'c8000000-0000-0000-0000-000000000001',
          'f8000000-0000-0000-0000-000000000001','2054-09-09')) e),
  ARRAY[3, 3, 3, 3],
  '(17) D7-01b: a `custom` override BEATS the recurring template — the Wednesday projects the '
  'override''s 14:00-15:00 @20min (3 slots), NOT the template''s 09:00-12:00 @30min (6 slots)');

SELECT is(
  ARRAY[
    jsonb_array_length(public.api_get_available_slots(
      'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001','2054-09-08')),
    jsonb_array_length(public.api_get_available_slots(
      'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001','2054-09-15'))
  ],
  ARRAY[0, 6],
  '(18) D7-01b: a `closed` override yields ZERO free slots — while the SAME weekday one week '
  'later, with no override, yields 6. The suppression is the override''s doing, not an empty '
  'template (the premise that makes the zero meaningful)');

-- ════════════════════════════════════════════════════════════════════════════
-- (19)-(23) [APPENDED] authz.is_bookable_window — the exact gates 07-05 / 07-06 enforce.
-- ════════════════════════════════════════════════════════════════════════════
SELECT ok(
  authz.is_bookable_window('c8000000-0000-0000-0000-000000000001',
    'f8000000-0000-0000-0000-000000000001',
    timestamptz '2054-09-07 09:30:00+05', timestamptz '2054-09-07 10:00:00+05'),
  '(19) TRUE for an on-grid window (09:30-10:00 is a real slot boundary of the 09:00-13:00 rule)');

SELECT ok(
  NOT authz.is_bookable_window('c8000000-0000-0000-0000-000000000001',
    'f8000000-0000-0000-0000-000000000001',
    timestamptz '2054-09-07 09:10:00+05', timestamptz '2054-09-07 09:40:00+05'),
  '(20) FALSE for an OFF-TEMPLATE start: a correct 30-minute duration that does not land on a '
  'slot boundary (the `off_template` refusal 07-05 returns)');

SELECT ok(
  NOT authz.is_bookable_window('c8000000-0000-0000-0000-000000000001',
    'f8000000-0000-0000-0000-000000000001',
    timestamptz '2054-09-08 09:00:00+05', timestamptz '2054-09-08 09:30:00+05'),
  '(21) FALSE on a `closed` override day, even for a window that is on the template grid every '
  'other Tuesday (the `day_closed` refusal)');

SELECT ok(
  NOT authz.is_bookable_window('c8000000-0000-0000-0000-000000000001',
    'f8000000-0000-0000-0000-000000000001',
    timestamptz '2054-09-07 09:00:00+05', timestamptz '2054-09-07 10:00:00+05'),
  '(22) FALSE for the WRONG DURATION: a 60-minute request against a 30-minute grid, starting on '
  'a real boundary (the `bad_duration` refusal)');

SELECT ok(
  NOT authz.is_bookable_window('c8000000-0000-0000-0000-000000000001',
    'f8000000-0000-0000-0000-000000000001',
    timestamptz '2054-09-07 09:00:00+05', timestamptz '2054-09-07 21:00:00+05'),
  '(23) FALSE for a WHOLE-DAY window — the DoS shape: one oversized booking would otherwise '
  'blanket the practitioner''s entire day through the `…0114` EXCLUDE constraint');

-- ════════════════════════════════════════════════════════════════════════════
-- (24)-(27) [APPENDED] Rule selection is deterministic and honours every field it claims to.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT array_agg(w.win_start::text ORDER BY w.win_start)
   FROM authz.resolve_day_rules('c8000000-0000-0000-0000-000000000001',
          'f8000000-0000-0000-0000-000000000001','2054-09-07') w),
  ARRAY['09:00:00','17:00:00'],
  '(24) MULTI-SESSION: two NON-overlapping rules on the same weekday BOTH project (a morning '
  'and an evening clinic) — an arbitrary LIMIT 1 would silently delete the doctor''s evening');

SELECT is(
  (SELECT array[w.win_start::text, w.win_end::text, w.win_slot_minutes::text]
   FROM authz.resolve_day_rules('c8000000-0000-0000-0000-000000000001',
          'f8000000-0000-0000-0000-000000000001','2054-09-10') w),
  ARRAY['10:00:00','11:00:00','60'],
  '(25) TIE-BREAK: with TWO OVERLAPPING rules on one weekday, the higher effective_from wins '
  'outright and the other is dropped — deterministic (effective_from DESC, created_at DESC, '
  'id ASC), never physical row order. A reversed tie-break would yield 09:00-12:00 @30');

SELECT is(
  jsonb_array_length(public.api_get_available_slots(
    'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001','2054-09-11')),
  0,
  '(26) an INACTIVE rule and an EXPIRED rule (effective_to in the past) are BOTH honoured — '
  'the Friday projects nothing even though two rows physically exist for weekday 5');

SELECT is(
  jsonb_array_length(public.api_get_available_slots(
    'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001','2054-09-06')),
  0,
  '(27) a weekday with NO rule at all projects nothing (Sunday) — the resolver fails closed');

-- ════════════════════════════════════════════════════════════════════════════
-- (28) [APPENDED] D7-18 — A CANCEL FREES THE WINDOW AT THE SAME INSTANT. This is the
--      whole argument for compute-on-read: there is no slot row to flip back, no sweep,
--      and no window in which the two truths could disagree.
-- ════════════════════════════════════════════════════════════════════════════
UPDATE public.appointments SET status = 'cancelled'
 WHERE id = 'e8000000-0000-0000-0000-000000000001';

SELECT is(
  (SELECT count(*) FILTER (WHERE (e->>'taken')::boolean IS FALSE)::int
   FROM jsonb_array_elements(public.api_get_available_slots(
          'c8000000-0000-0000-0000-000000000001',
          'f8000000-0000-0000-0000-000000000001','2054-09-07')) e),
  14,
  '(28) D7-18: cancelling the 09:00 appointment re-opens its window IMMEDIATELY — 13 free '
  'candidates become 14, with no second write and nothing to go stale');

-- ════════════════════════════════════════════════════════════════════════════
-- (29)-(32) [APPENDED] THE M-003 WRITE BOUNDARY on all three tables — the catalog AND
--           the behaviour, as the two actors most likely to be believed privileged.
-- ════════════════════════════════════════════════════════════════════════════
SELECT ok(
  (SELECT bool_and(
       NOT has_table_privilege(r, t, 'INSERT')
   AND NOT has_table_privilege(r, t, 'UPDATE')
   AND NOT has_table_privilege(r, t, 'DELETE'))
   FROM unnest(ARRAY['anon','authenticated']) r
   CROSS JOIN unnest(ARRAY['public.practitioner_availability',
                           'public.practitioner_availability_overrides',
                           'public.availability_delegates']) t)
  AND (SELECT bool_and(has_table_privilege('authenticated', t, 'SELECT'))
       FROM unnest(ARRAY['public.practitioner_availability',
                         'public.practitioner_availability_overrides',
                         'public.availability_delegates']) t),
  '(29) NEITHER `authenticated` NOR `anon` holds INSERT/UPDATE/DELETE on ANY of the three '
  'availability tables, and `authenticated` RETAINS SELECT on all three — writes are RPC-only. '
  '`anon` is not a tautology: on cloud the platform bootstrap grants it on CREATE TABLE');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT throws_ok(
  $$INSERT INTO public.practitioner_availability
      (practitioner_id, organization_id, weekday, starts_at_local, ends_at_local,
       slot_minutes, effective_from)
    VALUES ('c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
            0, time '00:00', time '23:00', 10, '2026-01-01')$$,
  '42501', NULL,
  '(30) even the PRACTITIONER''s OWN direct INSERT into their availability is DENIED (42501) — '
  'the editor RPC is the only writer, so its authority + audit bracket cannot be side-stepped');

RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.practitioner_availability a WHERE a.weekday = 0),
  0,
  '(31) … and NO weekday-0 rule exists — the write did not silently land (asserted RLS-bypassed)');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

SELECT throws_ok(
  $$INSERT INTO public.availability_delegates (practitioner_id, delegate_user_id, active)
    VALUES ('c8000000-0000-0000-0000-000000000001',
            'a8000000-0000-0000-0000-000000000004', true)$$,
  '42501', NULL,
  '(32) the DELEGATE''s DIRECT INSERT into availability_delegates is DENIED (42501) too — the '
  'escalation refused at the RPC in (13) is also shut at the privilege layer, not just one door');

RESET ROLE;

-- ════════════════════════════════════════════════════════════════════════════
-- (33)-(36) [APPENDED] Catalog invariants a future edit must not be able to break.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT count(*)::int FROM pg_attribute a
     JOIN pg_class c ON c.oid = a.attrelid
     JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname IN ('practitioner_availability','practitioner_availability_overrides',
                        'availability_delegates')
      AND a.attname IN ('practitioner_id','organization_id')
      AND NOT a.attnotnull),
  0,
  '(33) every practitioner_id / organization_id on the three tables is NOT NULL — so '
  'authz.has_facility_access(NULL), which is TRUE for ANY facility member, can never be reached '
  'through a column of these tables (the DF-104 shape, structurally excluded)');

SELECT is(
  (SELECT count(*)::int FROM pg_proc p
     JOIN pg_namespace n ON n.oid = p.pronamespace
     JOIN pg_language l ON l.oid = p.prolang
    WHERE n.nspname = 'authz'
      AND p.proname IN ('can_edit_availability','can_grant_availability_delegate',
                        'is_bookable_window','resolve_day_rules','facility_zone')
      AND l.lanname = 'plpgsql' AND p.prosecdef),
  5,
  '(34) all FIVE authz helpers are plpgsql SECURITY DEFINER — never LANGUAGE sql, which the '
  'planner INLINES, stripping the definer context and re-triggering RLS in the caller''s '
  'context (the sehatnaama landmine; two of them are used inside RLS policies)');

SELECT ok(
  (SELECT bool_and(NOT has_function_privilege(r, p.oid, 'EXECUTE'))
   FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   CROSS JOIN unnest(ARRAY['anon','authenticated']) r
   WHERE n.nspname = 'authz'
     AND p.proname IN ('is_bookable_window','resolve_day_rules','facility_zone')),
  '(35) the DEFINER-INTERNAL resolvers (is_bookable_window / resolve_day_rules / facility_zone) '
  'carry the REVOKE footer — NO client role holds EXECUTE, matching `…0018:81`''s audit_row shape');

SELECT is(
  (SELECT count(*)::int FROM information_schema.tables
    WHERE table_schema = 'public' AND table_type = 'BASE TABLE' AND table_name ILIKE '%slot%'),
  0,
  '(36) NO materialised slots table exists — free times are computed on read, so the `…0114` '
  'EXCLUDE constraint stays the SINGLE authority (LBF-6: two truths is the prior build''s bug)');

-- ════════════════════════════════════════════════════════════════════════════
-- (37) [APPENDED] The editor RPCs are AUDITED. These tables are deliberately allow-listed
--      out of the authz.audit_row() trigger gate (non-PHI, RPC-only), so the RPC's own
--      audit row is the ENTIRE accountability story — it has to actually be written.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT count(*)::int FROM authz.audit_log al
    WHERE al.actor_uid  = 'a8000000-0000-0000-0000-000000000002'
      AND al.table_name = 'practitioner_availability'
      AND al.action     = 'INSERT'
      AND al.row_pk::text = current_setting('wumi.avail_test_tpl', true)),
  1,
  '(37) the delegate''s successful edit (7) wrote EXACTLY ONE authz.audit_log row naming that '
  'delegate as the actor and the created rule as row_pk — the allow-list rationale in '
  'audit_trigger_gate_test.sql is a fact, not a promise');

-- ════════════════════════════════════════════════════════════════════════════
-- (38) [APPENDED] THE ZONE IS REALLY APPLIED, not assumed. The SAME practitioner has the
--      SAME 09:00 wall-time rule at two facilities whose zones differ. A generator that
--      ignored the facility zone (or hard-coded +05) would emit the same instant twice.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  ARRAY[
    (SELECT (e->>'start')::timestamptz FROM jsonb_array_elements(
        public.api_get_available_slots('c8000000-0000-0000-0000-000000000001',
          'f8000000-0000-0000-0000-000000000001','2054-09-07')) e
      WHERE e->>'start_local' = '09:00'),
    (SELECT (e->>'start')::timestamptz FROM jsonb_array_elements(
        public.api_get_available_slots('c8000000-0000-0000-0000-000000000001',
          'f8000000-0000-0000-0000-000000000003','2054-09-07')) e
      WHERE e->>'start_local' = '09:00')
  ],
  ARRAY[timestamptz '2054-09-07 09:00:00+05', timestamptz '2054-09-07 09:00:00+00'],
  '(38) D7-27: the SAME 09:00 WALL TIME resolves to 04:00Z at the Asia/Karachi facility and to '
  '09:00Z at the UTC facility — the FACILITY''s zone is what is applied, and a hard-coded offset '
  'or a device/server zone would make these two identical');

-- ════════════════════════════════════════════════════════════════════════════
-- (39) [APPENDED] The allow-list rationale, asserted rather than asserted-in-prose: these
--      three tables carry no patient-identifying column at all, which is WHY they are
--      allow-listed out of the audit-trigger gate instead of trigger-attached.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT count(*)::int FROM pg_attribute a
     JOIN pg_class c ON c.oid = a.attrelid
     JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname IN ('practitioner_availability','practitioner_availability_overrides',
                        'availability_delegates')
      AND a.attnum > 0 AND NOT a.attisdropped
      AND a.attname IN ('patient_id','app_id','cnic','encounter_id')),
  0,
  '(39) NONE of the three tables carries a patient-identifying column — the written non-PHI '
  'rationale for allow-listing them in audit_trigger_gate_test.sql is checked here, so a future '
  'PHI column added to one of them makes the allow-list entry visibly wrong');

-- ════════════════════════════════════════════════════════════════════════════
-- (40)-(46) [APPENDED by 07-14] public.api_get_availability_editor (`…0124`) — the
--     editor's read seam. M-031: a client-facing api_* wrapper needs rows that INVOKE it,
--     not rows that test its callees.
--
--     The count fixtures below live at f8…02 ('Availability Other Clinic') on purpose:
--     rows (2), (28) and (38) assert exact slot counts at f8…01 and f8…03, and a booking
--     dropped into either would silently move their expected numbers. f8…02 carries no
--     template at all, so it is inert for every other assertion in this file.
--
--     Their DATE is derived from the FACILITY's own clock (`now() AT TIME ZONE …`), never
--     hard-coded: an expected value that encodes the calendar on which the suite was
--     written is green today and red in September (M-025's third limb — an assertion whose
--     verdict is decided by the runner's environment rather than by the implementation).
-- ════════════════════════════════════════════════════════════════════════════
--     The extra ACTORS below are also created HERE rather than in the top fixture block, for
--     the same reason: rows (5)/(6)/(11) are premise assertions about who is and is not an
--     insider at f8…01, and widening the shared fixture is how a premise quietly stops
--     discriminating.
--
--     a8…07 is the row-(42) subject and it has to be minted late: the file's original
--     "stranger" a8…03 is made an ACTIVE DELEGATE by row (15), so by this point they can edit.
--     Reusing them would have produced a green-looking row asserting the opposite of what it
--     claims. (Measured, not assumed — the first run of (42) returned can_edit=true.)
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000007',
   'authenticated','authenticated','avail_bystander@test.wumi');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a8000000-0000-0000-0000-000000000007','f8000000-0000-0000-0000-000000000001','lab_technician');

-- The delegate NAMES. `authz.on_signup` mints the user_coarse_roles row but not a profile, so
-- without these the label the RPC exists to supply would be NULL and row (40) would assert
-- nothing about the join that is the whole point.
INSERT INTO public.profiles (id, display_name) VALUES
  ('a8000000-0000-0000-0000-000000000002','Sana Nurse'),
  ('a8000000-0000-0000-0000-000000000003','Zia Pharmacist')
ON CONFLICT (id) DO UPDATE SET display_name = EXCLUDED.display_name;

INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES
  ('e8000000-0000-0000-0000-000000000002','b8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000002','c8000000-0000-0000-0000-000000000001','booked',
   ((now() AT TIME ZONE 'Asia/Karachi')::date + 3 + time '10:00') AT TIME ZONE 'Asia/Karachi',
   ((now() AT TIME ZONE 'Asia/Karachi')::date + 3 + time '10:30') AT TIME ZONE 'Asia/Karachi',
   'Asia/Karachi'),
  -- The DISCRIMINATOR: same practitioner, same facility, same day, but CANCELLED. A count
  -- that forgot the status filter would report 2 and turn row (44) red.
  ('e8000000-0000-0000-0000-000000000003','b8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000002','c8000000-0000-0000-0000-000000000001','cancelled',
   ((now() AT TIME ZONE 'Asia/Karachi')::date + 3 + time '11:00') AT TIME ZONE 'Asia/Karachi',
   ((now() AT TIME ZONE 'Asia/Karachi')::date + 3 + time '11:30') AT TIME ZONE 'Asia/Karachi',
   'Asia/Karachi');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- (40) THE PRACTITIONER themselves: both tiers TRUE, and the delegate list carries each
--      delegate's NAME. The name is the whole reason this RPC exists — public.profiles is
--      unreadable for another user without users.view (`…0010:33`), so a client-side join
--      would render a raw uuid here. TWO delegates are expected, because row (15) granted the
--      second one through the real RPC.
SELECT is(
  (SELECT ARRAY[
     r->>'can_edit',
     r->>'can_grant_delegate',
     jsonb_array_length(r->'delegates')::text,
     r->'delegates'->0->>'label',
     r->'delegates'->0->>'user_id',
     r->'delegates'->1->>'label']
   FROM public.api_get_availability_editor(
          'c8000000-0000-0000-0000-000000000001',
          'f8000000-0000-0000-0000-000000000001') r),
  ARRAY['true','true','2','Sana Nurse','a8000000-0000-0000-0000-000000000002','Zia Pharmacist'],
  '(40) D7-35: the PRACTITIONER gets both authority tiers TRUE and BOTH active delegates listed '
  'with the display NAME their client cannot read for itself, in a stable label order');

-- (41) THE DELEGATE: can_edit TRUE, can_grant_delegate FALSE. This is the row that makes the
--      two-tier authority visible to the UI at all: a delegate may change the hours and must
--      never see "Add someone" / "Remove". An RPC that returned one boolean under two names
--      would be green everywhere else and RED here.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

SELECT is(
  (SELECT ARRAY[r->>'can_edit', r->>'can_grant_delegate']
   FROM public.api_get_availability_editor(
          'c8000000-0000-0000-0000-000000000001',
          'f8000000-0000-0000-0000-000000000001') r),
  ARRAY['true','false'],
  '(41) D7-01a: an ACTIVE delegate may EDIT the hours but may NOT grant delegation — the two '
  'tiers are genuinely different values, which is what the editor renders read-only sections from');

-- (42) THE NON-DELEGATE facility member (a8…07, the late-minted lab technician): the call
--      SUCCEEDS with can_edit FALSE and `delegates` NULL. Succeeding is the point — UI-SPEC
--      surface 13 requires a neutral READ-ONLY state, not a blank error, and NULL rather than
--      [] is what stops the UI from rendering "no one can edit your times" as though it were
--      an observation.
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000007","role":"authenticated"}', true);

SELECT is(
  (SELECT ARRAY[
     r->>'can_edit',
     r->>'can_grant_delegate',
     (r->'delegates' IS NULL OR r->>'delegates' IS NULL)::text,
     (jsonb_array_length(r->'weekly') > 0)::text]
   FROM public.api_get_availability_editor(
          'c8000000-0000-0000-0000-000000000001',
          'f8000000-0000-0000-0000-000000000001') r),
  ARRAY['false','false','true','true'],
  '(42) the permission-denied READ-ONLY state is a successful read: a plain facility member '
  'sees the hours (has_facility_access, exactly as p_practitioner_availability_select admits '
  'them) but gets can_edit=false and delegates NULL — never [] and never an error');

-- (43) A caller admitted by NEITHER branch is refused. The patient is a real, active user who
--      successfully calls api_get_available_slots in row (2), so this denial is the gate
--      working rather than a permissionless caller (M-003: a DENY is vacuous without its premise).
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000006","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_get_availability_editor(
      'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(43) a caller who can neither edit the practitioner''s availability nor access the facility '
  'is REFUSED — the editor read carries its own gate, because a DEFINER function bypasses the '
  'table policy that would otherwise have stopped it');

RESET ROLE;

-- (44) THE CLOSE-WITH-BOOKINGS COUNT: keyed by the FACILITY-LOCAL date, counting only
--      appointments that are still standing. The cancelled sibling at the same window is the
--      discriminator.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT is(
  (SELECT ARRAY[
     (r->'booked_by_date')::text,
     r->>'timezone']
   FROM public.api_get_availability_editor(
          'c8000000-0000-0000-0000-000000000001',
          'f8000000-0000-0000-0000-000000000002') r),
  ARRAY[
    jsonb_build_object(
      to_char((now() AT TIME ZONE 'Asia/Karachi')::date + 3, 'YYYY-MM-DD'), 1)::text,
    'Asia/Karachi'],
  '(44) the close-with-bookings notice counts EXACTLY the still-standing appointments, keyed by '
  'the FACILITY''s calendar date: the booked row is counted, the cancelled row at the same day '
  'is not, and the key is a date in the facility''s zone rather than a UTC midnight');

-- (45) The weekly payload includes INACTIVE rules. `…0115` ships no DELETE verb for a template
--      row, so `active=false` IS how a day is closed — an editor whose read dropped them could
--      never re-open one, and the Friday fixture (ad…07, inactive) is exactly that shape.
SELECT is(
  (SELECT count(*)::int
   FROM public.api_get_availability_editor(
          'c8000000-0000-0000-0000-000000000001',
          'f8000000-0000-0000-0000-000000000001') r,
        jsonb_array_elements(r->'weekly') w
   WHERE (w->>'active')::boolean IS FALSE),
  1,
  '(45) the editor read returns INACTIVE template rules too (the Friday ad…07 fixture): '
  'deactivation is how a day is closed, so a read that filtered on active would make re-opening '
  'a closed day unreachable from the UI');

RESET ROLE;

-- (46) The catalog footer, mirroring rows (34)/(35) for the new wrapper: plpgsql (never the
--      inlinable LANGUAGE that strips the definer context), SECURITY DEFINER, and the
--      REVOKE/GRANT pair that keeps anon out.
SELECT is(
  (SELECT ARRAY[
     p.prolang_name,
     p.prosecdef::text,
     has_function_privilege('anon', p.oid, 'EXECUTE')::text,
     has_function_privilege('authenticated', p.oid, 'EXECUTE')::text]
   FROM (SELECT pr.oid, pr.prosecdef, l.lanname::text AS prolang_name
           FROM pg_proc pr
           JOIN pg_namespace n ON n.oid = pr.pronamespace
           JOIN pg_language  l ON l.oid = pr.prolang
          WHERE n.nspname = 'public' AND pr.proname = 'api_get_availability_editor') p),
  ARRAY['plpgsql','true','false','true'],
  '(46) api_get_availability_editor is plpgsql SECURITY DEFINER with the REVOKE/GRANT footer — '
  'anon holds no EXECUTE and authenticated does; a plain-SQL definer would be INLINED and '
  're-trigger RLS in the caller''s context');


-- ══════════════════════════════════════════════════════════════════════════════
-- 07-16 APPENDED (47-49) — DF-113: api_get_closed_days, the patient-facing read
--     of WHY a day is shut (`…0128`). plan(46) → plan(49).
--
--     THE ROW THAT DISCRIMINATES IS (47)'s last element. It asserts that the SAME
--     patient, selecting the base table directly, sees ZERO rows — which is what
--     proves the RPC's SECURITY DEFINER is doing the work, and that the gate it
--     bypasses genuinely excludes this actor. Without it, (47) would pass just as
--     happily if the overrides table had been left readable by everyone, which is
--     the outcome this design exists to avoid.
--
--     `a8…0006` is the PATIENT's user and holds NO facility membership and no
--     delegation — the exact actor whose unreachability is DF-113.
-- ══════════════════════════════════════════════════════════════════════════════

-- A third override, on a date no other row in this file touches, whose reason is
-- BLANK rather than absent: the RPC normalises it to null so the client has ONE
-- emptiness test instead of two.
RESET ROLE;
INSERT INTO public.practitioner_availability_overrides
  (id, practitioner_id, organization_id, override_date, kind,
   starts_at_local, ends_at_local, slot_minutes, reason)
VALUES
  ('ae000000-0000-0000-0000-000000000003','c8000000-0000-0000-0000-000000000001',
   'f8000000-0000-0000-0000-000000000001','2054-09-10','closed',NULL,NULL,NULL,'   ');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000006","role":"authenticated"}', true);

SELECT set_config('wumi.t47', (public.api_get_closed_days(
  'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
  date '2054-09-07', date '2054-09-11'))::text, true);

SELECT set_config('wumi.t47_direct',
  (SELECT count(*)::text FROM public.practitioner_availability_overrides), true);

RESET ROLE;

-- (47) The patient reads the CLOSURES and their reasons, and nothing else.
SELECT is(
  ARRAY[
    jsonb_array_length(current_setting('wumi.t47')::jsonb)::text,
    current_setting('wumi.t47')::jsonb->0->>'date',
    current_setting('wumi.t47')::jsonb->0->>'reason',
    (current_setting('wumi.t47')::jsonb->1->'reason')::text,
    current_setting('wumi.t47_direct')
  ],
  ARRAY['2', '2054-09-08', 'Public holiday', 'null', '0'],
  '(47) a patient with NO facility membership and no delegation reads both CLOSED days and the '
  'recorded reason, a blank reason comes back as JSON null, the CUSTOM override is excluded '
  'because different hours are not a closure — and the same patient selecting the base table '
  'directly sees ZERO rows, which is what proves the DEFINER is load-bearing');

-- (48) The gate is the SLOTS gate, not a wider one: a SUSPENDED user is refused,
--      exactly as api_get_available_slots refuses them. A read that explains an
--      empty list must not outlive the caller's right to fetch that list.
RESET ROLE;
-- The real seam, read rather than assumed: authz.is_active compares
-- authz.user_coarse_roles.STATUS to 'active', and the column's CHECK allows only
-- 'active' or 'pending' -- there is no 'suspended' value. 'pending' is therefore what
-- a not-yet-active caller actually looks like, and is_active() answers false for it.
UPDATE authz.user_coarse_roles SET status = 'pending'
 WHERE user_id = 'a8000000-0000-0000-0000-000000000006';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000006","role":"authenticated"}', true);

DO $do48$
BEGIN
  PERFORM public.api_get_closed_days(
    'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
    date '2054-09-07', date '2054-09-11');
  PERFORM set_config('wumi.t48', 'NO_REFUSAL', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('wumi.t48', SQLERRM, true);
END
$do48$;

RESET ROLE;
UPDATE authz.user_coarse_roles SET status = 'active'
 WHERE user_id = 'a8000000-0000-0000-0000-000000000006';

SELECT is(
  current_setting('wumi.t48'),
  'not_authorized',
  '(48) a caller who is not active is refused, the same way the slots RPC refuses them — the explanation '
  'never outlives the right to fetch the thing it explains');

-- (49) The bounds are REFUSALS, not empty answers. An inverted range returned as
--      `[]` would let a client swap its arguments and render every closed day as
--      open; an unbounded range would walk the whole table on one request.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000006","role":"authenticated"}', true);

DO $do49$
DECLARE v_inv text; v_wide text;
BEGIN
  BEGIN
    PERFORM public.api_get_closed_days(
      'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
      date '2054-09-11', date '2054-09-07');
    v_inv := 'NO_REFUSAL';
  EXCEPTION WHEN OTHERS THEN v_inv := SQLERRM;
  END;
  BEGIN
    PERFORM public.api_get_closed_days(
      'c8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001',
      date '2054-09-07', date '2055-09-07');
    v_wide := 'NO_REFUSAL';
  EXCEPTION WHEN OTHERS THEN v_wide := SQLERRM;
  END;
  PERFORM set_config('wumi.t49', v_inv || '/' || v_wide, true);
END
$do49$;

RESET ROLE;

SELECT is(
  current_setting('wumi.t49'),
  'invalid_arguments/invalid_arguments',
  '(49) an INVERTED range and an over-wide one are both refused rather than answered with an '
  'empty array — a swapped pair of dates must never read as "nothing is closed"');

SELECT * FROM finish();

ROLLBACK;
