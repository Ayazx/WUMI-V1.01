-- ════════════════════════════════════════════════════════════════════════════
-- Phase-7 Scheduling & Atomic Booking — THE TWO NARROW LABEL READS (`…0122`),
-- created by plan 07-12: public.api_list_booking_subjects (D7-08) and
-- public.api_get_appointment_labels (DF-111).
-- ════════════════════════════════════════════════════════════════════════════
-- STATUS: LIVE from creation. This file carries ZERO `skip` rows — every row
-- below is an assertion that runs.
--
-- ── WHY ITS OWN FILE ────────────────────────────────────────────────────────
-- 07-VALIDATION.md's rule: never APPEND to a same-wave sibling's suite. Both
-- functions are net-new in `…0122`, so a new file is also the honest home —
-- appending to appointment_booking_test.sql would put a DF-111 labelling
-- assertion inside the APPT-02 atomicity proof.
--
-- ── THE QUESTION THAT DISCRIMINATES (M-017) ─────────────────────────────────
-- "api_get_appointment_labels only labels rows the caller can already see"
-- names a MECHANISM. Confirming the predicate is written in the function body
-- is transcription. Rows (5) and (6) are the pair that actually discriminates:
-- the SAME appointment id is ABSENT for the patient who does not own it and
-- PRESENT for the one who does — so the scoping is doing work rather than the
-- function returning an empty object for everybody. Row (7) asks the same of
-- the SECOND limb: a doctor at the facility gets the label through
-- authz.provider_sees_appointment, which proves that branch is ever TRUE.
--
-- The same shape governs (1)/(2): the ACTIVE dependent is listed and the
-- INACTIVE one is NOT, from the same caller, in the same call — an
-- "active-only" filter that is never shown refusing an inactive row is
-- indistinguishable from no filter at all (the DF-76 honesty rule, asserted).
--
-- ── M-003: THE BYPASS, NOT THE MECHANICS ────────────────────────────────────
-- Row (9) enumerates the OTHER doors: `anon` must hold EXECUTE on neither
-- function, and `authenticated` must hold EXECUTE on both — read from the
-- catalog, not from the migration text. Row (8) proves the 200-id cap RAISEs
-- rather than silently truncating, because a silently short answer renders as
-- "this appointment has no doctor" and the caller cannot tell.
--
-- ── SCOPING (M-038, both directions) ────────────────────────────────────────
-- Every count and every id below is this suite's own fixture. Nothing probes
-- the database at large: `db reset` seeds a dev cohort locally and `db push`
-- never runs seed.sql on cloud, so a database-wide count would be green in one
-- place and RED in the other for a reason unrelated to the code.
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(11);

-- ════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained → cloud-portable). Prefixes 6c…/f6…/c6…/b6…/e6…
--   6c…01  GUARDIAN patient "Omar Guardian" — the caller for (1)-(6). Owns
--          patient b6…01 and is the ACTIVE proxy for b6…02, the INACTIVE proxy
--          for b6…03.
--   6c…02  DOCTOR "Ayesha Khan" — practitioner c6…01 at f6…01, Pediatrics.
--   6c…03  STRANGER patient — owns b6…04 and its appointment e6…02. The actor
--          row (5) proves cannot label the guardian's appointment.
--   b6…01  the guardian's own patient row       b6…02  the ACTIVE dependent
--   b6…03  the INACTIVE dependent               b6…04  the stranger's patient row
--   e6…01  the guardian's own booked appointment (labelled in (4)/(6)/(7))
--   e6…02  the stranger's appointment (absent from the guardian's result, (5))
-- INSERT INTO auth.users fires authz.on_signup → an active coarse role plus a
-- profiles row built from raw_user_meta_data.display_name, which is the exact
-- string api_get_appointment_labels projects.
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email, raw_user_meta_data) VALUES
  ('00000000-0000-0000-0000-000000000000','6c000000-0000-0000-0000-000000000001','authenticated','authenticated','lbl_guardian@test.wumi','{"display_name":"Omar Guardian"}'),
  ('00000000-0000-0000-0000-000000000000','6c000000-0000-0000-0000-000000000002','authenticated','authenticated','lbl_doctor@test.wumi','{"display_name":"Ayesha Khan"}'),
  ('00000000-0000-0000-0000-000000000000','6c000000-0000-0000-0000-000000000003','authenticated','authenticated','lbl_stranger@test.wumi','{"display_name":"Stranger Patient"}');

UPDATE authz.user_coarse_roles SET role = 'doctor'
  WHERE user_id = '6c000000-0000-0000-0000-000000000002';

INSERT INTO public.facilities (id, name, type, timezone) VALUES
  ('f6000000-0000-0000-0000-000000000001','Label Test Clinic','clinic','Asia/Karachi');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('6c000000-0000-0000-0000-000000000002','f6000000-0000-0000-0000-000000000001','doctor');

INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('c6000000-0000-0000-0000-000000000001','6c000000-0000-0000-0000-000000000002','Ayesha','Khan');

-- The code is DERIVED from the regulation's printed wording, never typed (M-001).
INSERT INTO public.practitioner_specialties (practitioner_id, specialty_code, is_primary) VALUES
  ('c6000000-0000-0000-0000-000000000001', authz.pmdc_specialty_code('Pediatrics'), true),
  ('c6000000-0000-0000-0000-000000000001', authz.pmdc_specialty_code('Dermatology'), false);

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('b6000000-0000-0000-0000-000000000001','6c000000-0000-0000-0000-000000000001',
   authz.issue_app_id(),'Omar','Guardian','male','1988-03-04'),
  ('b6000000-0000-0000-0000-000000000004','6c000000-0000-0000-0000-000000000003',
   authz.issue_app_id(),'Stranger','Patient','female','1990-07-07');

-- The two dependents have NO auth account of their own (the real unclaimed-child shape).
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('b6000000-0000-0000-0000-000000000002', NULL, authz.issue_app_id(),'Ayesha','Guardian','female','2019-02-11'),
  ('b6000000-0000-0000-0000-000000000003', NULL, authz.issue_app_id(),'Expired','Relation','male','2001-09-09');

INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status) VALUES
  ('b6000000-0000-0000-0000-000000000002','6c000000-0000-0000-0000-000000000001','child','active'),
  ('b6000000-0000-0000-0000-000000000003','6c000000-0000-0000-0000-000000000001','other','inactive');

-- Explicit-offset literals (M-027: never a local-tz value compared to a server-tz now()).
INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone) VALUES
  ('e6000000-0000-0000-0000-000000000001','b6000000-0000-0000-0000-000000000001',
   'f6000000-0000-0000-0000-000000000001','c6000000-0000-0000-0000-000000000001','booked',
   timestamptz '2054-09-01 09:00:00+05', timestamptz '2054-09-01 09:30:00+05','Asia/Karachi'),
  ('e6000000-0000-0000-0000-000000000002','b6000000-0000-0000-0000-000000000004',
   'f6000000-0000-0000-0000-000000000001','c6000000-0000-0000-0000-000000000001','booked',
   timestamptz '2054-09-01 10:00:00+05', timestamptz '2054-09-01 10:30:00+05','Asia/Karachi');

-- ── The GUARDIAN is the caller for (1)-(6). ─────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"6c000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- ════════════════════════════════════════════════════════════════════════════
-- (1) D7-08 — the selector's option list: SELF first, then the ACTIVE dependent
--     with her name and the relationship word. This is what makes the proxy
--     branch of api_book_appointment reachable from a client at all: the
--     dependent's patients.id has no other read path (M-045).
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT ARRAY[
     jsonb_array_length(r)::text,
     r->0->>'patient_id',
     r->0->>'label',
     r->0->>'is_self',
     r->1->>'patient_id',
     r->1->>'label',
     r->1->>'relationship',
     r->1->>'is_self']
   FROM public.api_list_booking_subjects() r),
  ARRAY['2',
        'b6000000-0000-0000-0000-000000000001','Omar Guardian','true',
        'b6000000-0000-0000-0000-000000000002','Ayesha Guardian','child','false'],
  '(1) D7-08: api_list_booking_subjects returns the caller''s OWN patient id first, then the '
  'ACTIVE dependent with her display label and relationship — the booking RPC''s p_patient_id '
  'now has a client-reachable source for BOTH');

-- ════════════════════════════════════════════════════════════════════════════
-- (2) …and the INACTIVE relationship is NOT listed — not listed-and-disabled.
--     Same caller, same call as (1), so the filter is shown REFUSING a row that
--     exists rather than merely returning a short list (DF-76 honesty rule).
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT ARRAY[
     -- the inactive dependent's row EXISTS in the table…
     (SELECT count(*)::int FROM public.patient_relationships
       WHERE patient_id = 'b6000000-0000-0000-0000-000000000003'
         AND proxy_user_id = '6c000000-0000-0000-0000-000000000001'),
     -- …and does NOT appear in the selector's options.
     (SELECT count(*)::int FROM jsonb_array_elements(public.api_list_booking_subjects()) e
       WHERE e->>'patient_id' = 'b6000000-0000-0000-0000-000000000003'),
     -- …and the resolver agrees it is not accessible, so the filter is the RESOLVER's answer
     -- rather than a second, drifting copy of the rule.
     (SELECT (authz.has_patient_access('b6000000-0000-0000-0000-000000000003'))::int)]),
  ARRAY[1, 0, 0],
  '(2) DF-76: an INACTIVE relationship row EXISTS (1) yet is ABSENT from the selector (0), and '
  'authz.has_patient_access independently refuses it (0) — the option list is the resolver''s '
  'answer, not a second copy of the rule');

-- ════════════════════════════════════════════════════════════════════════════
-- (3) THE NON-VACUITY PREMISE (M-017): the resolver is ever TRUE for this
--     caller. Without it, (2) would pass just as happily against a function
--     that admits nobody.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  ARRAY[
    (SELECT authz.has_patient_access('b6000000-0000-0000-0000-000000000002')),
    (SELECT authz.has_patient_access('b6000000-0000-0000-0000-000000000003')),
    (SELECT authz.has_patient_access('b6000000-0000-0000-0000-000000000004'))
  ],
  ARRAY[true, false, false],
  '(3) M-017 premise: branch (4) of the consent resolver is TRUE for the ACTIVE dependent, FALSE '
  'for the INACTIVE one and FALSE for a stranger''s patient — the gate (2) relies on genuinely '
  'discriminates, and this caller genuinely holds record access to the dependent already');

-- ════════════════════════════════════════════════════════════════════════════
-- (4) DF-111 — WHO and WHERE for the caller's OWN appointment. Four labels,
--     each the same string public.api_search_providers already discloses to any
--     signed-in user, so nothing here is a new disclosure.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT ARRAY[
     r->'e6000000-0000-0000-0000-000000000001'->>'practitioner_label',
     r->'e6000000-0000-0000-0000-000000000001'->>'practitioner_specialty',
     r->'e6000000-0000-0000-0000-000000000001'->>'facility_label',
     r->'e6000000-0000-0000-0000-000000000001'->>'facility_type']
   FROM public.api_get_appointment_labels(
          ARRAY['e6000000-0000-0000-0000-000000000001']::uuid[]) r),
  ARRAY['Ayesha Khan','Pediatrics','Label Test Clinic','clinic'],
  '(4) DF-111: the patient''s own appointment resolves to the doctor''s directory name, her '
  'PRIMARY specialty display (Pediatrics, not the secondary Dermatology), the clinic name and '
  'its type');

-- ════════════════════════════════════════════════════════════════════════════
-- (5) THE SCOPING, PROVEN BY REFUSAL. A stranger's appointment id, handed in by
--     the same caller in the same call as their own, comes back ABSENT — not
--     null-valued, which would be an existence oracle wearing a null's clothes.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT ARRAY[
     (r ? 'e6000000-0000-0000-0000-000000000001')::text,
     (r ? 'e6000000-0000-0000-0000-000000000002')::text,
     (SELECT count(*)::text FROM jsonb_object_keys(r))]
   FROM public.api_get_appointment_labels(
          ARRAY['e6000000-0000-0000-0000-000000000001',
                'e6000000-0000-0000-0000-000000000002']::uuid[]) r),
  ARRAY['true','false','1'],
  '(5) the id set is p_appointments_select''s own: asked for BOTH ids in one call the guardian '
  'gets ONLY their own key back — a stranger''s appointment is ABSENT, never present-with-nulls');

-- ── The STRANGER now asks for the SAME pair. ────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"6c000000-0000-0000-0000-000000000003","role":"authenticated"}', true);

-- ════════════════════════════════════════════════════════════════════════════
-- (6) …and the answer INVERTS. This is what makes (5) a scoping proof rather
--     than "the function returns one key": the same two ids, the same call,
--     a different caller, the opposite key present.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT ARRAY[
     (r ? 'e6000000-0000-0000-0000-000000000001')::text,
     (r ? 'e6000000-0000-0000-0000-000000000002')::text]
   FROM public.api_get_appointment_labels(
          ARRAY['e6000000-0000-0000-0000-000000000001',
                'e6000000-0000-0000-0000-000000000002']::uuid[]) r),
  ARRAY['false','true'],
  '(6) the SAME two ids INVERT for the other patient — the guardian''s row is now absent and the '
  'stranger''s present, so (5) proves scoping rather than an empty function');

-- ── The DOCTOR asks: the SECOND limb of the predicate. ──────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"6c000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- ════════════════════════════════════════════════════════════════════════════
-- (7) M-017 on the provider limb: authz.provider_sees_appointment is ever TRUE,
--     so the OR branch is live code and not decoration. The doctor sees BOTH
--     appointments — they are hers.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT ARRAY[
     (SELECT count(*)::text FROM jsonb_object_keys(r)),
     r->'e6000000-0000-0000-0000-000000000002'->>'facility_label']
   FROM public.api_get_appointment_labels(
          ARRAY['e6000000-0000-0000-0000-000000000001',
                'e6000000-0000-0000-0000-000000000002']::uuid[]) r),
  ARRAY['2','Label Test Clinic'],
  '(7) the provider limb is LIVE: the practitioner these appointments belong to labels BOTH '
  'through authz.provider_sees_appointment — the predicate''s second branch is reachable');

-- ════════════════════════════════════════════════════════════════════════════
-- (8) The cap RAISEs rather than truncating. A silently short answer would
--     render as "this appointment has no doctor" with nothing to tell the
--     caller it was cut off.
-- ════════════════════════════════════════════════════════════════════════════
SELECT throws_ok(
  $$SELECT public.api_get_appointment_labels(
      (SELECT array_agg(gen_random_uuid()) FROM generate_series(1, 201)))$$,
  'P0001', 'too_many_ids',
  '(8) over 200 ids the call RAISEs too_many_ids — it never returns a silently truncated map');

-- ════════════════════════════════════════════════════════════════════════════
-- (9) M-003 — the OTHER doors, read from the CATALOG. `anon` holds EXECUTE on
--     neither; `authenticated` holds it on both. Read as the owner because
--     has_function_privilege needs no actor context.
-- ════════════════════════════════════════════════════════════════════════════
RESET ROLE;

SELECT ok(
      has_function_privilege('authenticated', 'public.api_list_booking_subjects()', 'EXECUTE')
  AND has_function_privilege('authenticated', 'public.api_get_appointment_labels(uuid[])', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.api_list_booking_subjects()', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.api_get_appointment_labels(uuid[])', 'EXECUTE'),
  '(9) M-003 grants, from the catalog: `authenticated` may EXECUTE both new reads and `anon` may '
  'EXECUTE neither');

-- ════════════════════════════════════════════════════════════════════════════
-- (10)-(11) An UNAUTHENTICATED caller is REFUSED by both — never answered with
--           an empty result, which would leave a signed-out client silently
--           rendering "no doctor" and "no one to book for".
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_list_booking_subjects()$$,
  'P0001', 'not_authenticated',
  '(10) an unauthenticated call to the "Booking for…" list is REJECTED, not answered with []');

SELECT throws_ok(
  $$SELECT public.api_get_appointment_labels(
      ARRAY['e6000000-0000-0000-0000-000000000001']::uuid[])$$,
  'P0001', 'not_authenticated',
  '(11) an unauthenticated call to the label read is REJECTED, not answered with {}');

RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
