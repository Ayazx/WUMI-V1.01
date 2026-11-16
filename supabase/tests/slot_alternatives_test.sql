-- ════════════════════════════════════════════════════════════════════════════════════════════
-- G-56 — a taken slot refuses with `slot_taken` AND a non-empty `alternatives` array
-- computed by the SAME engine that offers slots, and writes no booking.
--
-- The discriminating assertion is (6): the refused payload's starts are byte-for-byte the
-- non-taken starts of public.api_get_available_slots. A second "find me a free slot" query
-- that happened to agree by coincidence would also pass (1)-(5); it would fail here.
-- (10) then books one of the alternatives, so the list is proven usable, not just non-empty.
--
-- Self-contained fixtures in a month no other suite touches (2056-06). Transaction-wrapped
-- like the rest of the pgTAP suite, so it is safe on a linked database.
-- ════════════════════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(11);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a9100000-0000-0000-0000-000000000001','authenticated','authenticated','slotalt_patient@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a9100000-0000-0000-0000-000000000002','authenticated','authenticated','slotalt_doctor@test.wumi');

INSERT INTO public.facilities (id, name, timezone) VALUES
  ('f9100000-0000-0000-0000-000000000001','Slot Alternatives Clinic','Asia/Karachi');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a9100000-0000-0000-0000-000000000002','f9100000-0000-0000-0000-000000000001','doctor');

INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('c9100000-0000-0000-0000-000000000001','a9100000-0000-0000-0000-000000000002','Slot','Doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b9100000-0000-0000-0000-000000000001','a9100000-0000-0000-0000-000000000001',
        authz.issue_app_id(),'Slot','Subject','male','1988-04-04');

-- A full weekday grid: 09:00-13:00 in 30-minute slots = 8 bookable starts. One is taken
-- below, so the refusal must have up to the engine's 6-alternative cap to offer.
INSERT INTO public.practitioner_availability
  (practitioner_id, organization_id, weekday, starts_at_local, ends_at_local,
   slot_minutes, effective_from)
SELECT 'c9100000-0000-0000-0000-000000000001','f9100000-0000-0000-0000-000000000001',
       g, time '09:00', time '13:00', 30, date '2056-01-01'
FROM generate_series(0,6) g;

-- ── Patient books 09:00, then retries the same window, then books the first alternative ────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a9100000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.sa_first', (public.api_book_appointment(
  'b9100000-0000-0000-0000-000000000001','c9100000-0000-0000-0000-000000000001',
  'f9100000-0000-0000-0000-000000000001',
  timestamptz '2056-06-01 09:00:00+05', timestamptz '2056-06-01 09:30:00+05'))::text, true);

SELECT set_config('wumi.sa_refused', (public.api_book_appointment(
  'b9100000-0000-0000-0000-000000000001','c9100000-0000-0000-0000-000000000001',
  'f9100000-0000-0000-0000-000000000001',
  timestamptz '2056-06-01 09:00:00+05', timestamptz '2056-06-01 09:30:00+05'))::text, true);

-- The engine's own projection, at the same instant, with the taken one dropped.
SELECT set_config('wumi.sa_engine_starts', (
  SELECT COALESCE(jsonb_agg(e.value->'start' ORDER BY e.value->>'start'), '[]'::jsonb)
  FROM jsonb_array_elements(public.api_get_available_slots(
         'c9100000-0000-0000-0000-000000000001','f9100000-0000-0000-0000-000000000001',
         date '2056-06-01')) e
  WHERE (e.value->>'taken')::boolean IS NOT TRUE
)::text, true);

SELECT set_config('wumi.sa_alt_starts', (
  SELECT COALESCE(jsonb_agg(a.value->'start' ORDER BY a.value->>'start'), '[]'::jsonb)
  FROM jsonb_array_elements(current_setting('wumi.sa_refused')::jsonb->'alternatives') a
)::text, true);

SELECT set_config('wumi.sa_third', (public.api_book_appointment(
  'b9100000-0000-0000-0000-000000000001','c9100000-0000-0000-0000-000000000001',
  'f9100000-0000-0000-0000-000000000001',
  (current_setting('wumi.sa_refused')::jsonb->'alternatives'->0->>'start')::timestamptz,
  (current_setting('wumi.sa_refused')::jsonb->'alternatives'->0->>'end')::timestamptz
))::text, true);

RESET ROLE;

SELECT is(
  current_setting('wumi.sa_first')::jsonb->>'booked', 'true',
  '(1) the first 09:00 booking succeeds — the conflict below is real, not a vacuous refusal');

SELECT is(
  current_setting('wumi.sa_refused')::jsonb->>'booked', 'false',
  '(2) retrying the taken window is refused');

SELECT is(
  current_setting('wumi.sa_refused')::jsonb->>'reason', 'slot_taken',
  '(3) the refusal code is the stable snake_case `slot_taken`');

SELECT is(
  jsonb_typeof(current_setting('wumi.sa_refused')::jsonb->'alternatives'), 'array',
  '(4) `alternatives` is always an array on the slot_taken branch, never null or an object');

SELECT ok(
  jsonb_array_length(current_setting('wumi.sa_refused')::jsonb->'alternatives') > 0,
  '(5) the alternatives array is NON-EMPTY — a taken slot is not a dead end');

-- advisory_next_free caps this projection at 6 (…0117). Compare against the first six engine starts,
-- not all of them: the property is that the desk offers the engine's own answer, not a second derivation.
SELECT is(
  current_setting('wumi.sa_alt_starts')::jsonb,
  (SELECT COALESCE(jsonb_agg(e ORDER BY ord), '[]'::jsonb)
     FROM jsonb_array_elements(current_setting('wumi.sa_engine_starts')::jsonb) WITH ORDINALITY AS t(e, ord)
    WHERE ord <= 6),
  '(6) the alternatives are byte-for-byte the first six non-taken starts from the availability engine');

SELECT ok(
  (SELECT bool_and(a.value ? 'start' AND a.value ? 'end')
     FROM jsonb_array_elements(current_setting('wumi.sa_refused')::jsonb->'alternatives') a)
  IS TRUE,
  '(7) every alternative carries a start and an end the desk can post straight back');

SELECT is(
  (SELECT count(*)::text FROM public.appointments
    WHERE practitioner_id = 'c9100000-0000-0000-0000-000000000001'
      AND start_time = timestamptz '2056-06-01 09:00:00+05'),
  '1',
  '(8) the refused retry created NO booking — only the original 09:00 row exists');

SELECT is(
  (SELECT count(*)::text FROM authz.audit_log
    WHERE table_name = 'patients' AND new_data->>'op' = 'book'
      AND row_pk = 'b9100000-0000-0000-0000-000000000001'),
  '2',
  '(9) exactly two op=book audit rows exist (the first booking and the chosen alternative), so '
  'the REFUSED retry wrote none — a refusal leaves no trace');

SELECT is(
  current_setting('wumi.sa_third')::jsonb->>'booked', 'true',
  '(10) picking the first alternative books successfully — the offered slot is usable');

SELECT is(
  (SELECT count(*)::text FROM public.appointments
    WHERE practitioner_id = 'c9100000-0000-0000-0000-000000000001'
      AND start_time >= timestamptz '2056-06-01 00:00:00+05'
      AND start_time <  timestamptz '2056-06-02 00:00:00+05'),
  '2',
  '(11) exactly two bookings exist: the original taken slot and the chosen alternative');

SELECT * FROM finish();
ROLLBACK;
