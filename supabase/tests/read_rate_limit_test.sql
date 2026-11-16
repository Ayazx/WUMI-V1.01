-- G-18 read half — a budgeted read charges its bucket, and the unbudgeted internal is not a second door.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(5);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','fe100000-0000-0000-0000-000000000001','authenticated','authenticated','rl_doc@test.wumi');
INSERT INTO public.facilities (id, name, type) VALUES
  ('ff300000-0000-0000-0000-000000000001','RateLimit — Clinic','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('fe100000-0000-0000-0000-000000000001','ff300000-0000-0000-0000-000000000001','doctor');
INSERT INTO public.patients (id, app_id, card_token, given_name, family_name, gender, birth_date, managing_organization)
VALUES ('ff400000-0000-0000-0000-000000000001','RL-1','tok-rl','Bilal','Khan','male','1985-03-03','ff300000-0000-0000-0000-000000000001');
INSERT INTO public.encounters (patient_id, organization_id, status, class_code, period_start)
VALUES ('ff400000-0000-0000-0000-000000000001','ff300000-0000-0000-0000-000000000001','in-progress','AMB', now());

SELECT set_config('request.jwt.claims',
  json_build_object('sub','fe100000-0000-0000-0000-000000000001')::text, true);

-- (1) The read still answers through the wrapper.
SELECT is(
  public.api_get_patient_record('ff400000-0000-0000-0000-000000000001') ->> 'app_id',
  'RL-1',
  '(1) a budgeted chart read still returns the record');

-- (2) …and it charged the bucket.
SELECT is(
  (SELECT attempt_count FROM public.rate_limit_counters
    WHERE actor_uid = 'fe100000-0000-0000-0000-000000000001' AND bucket = 'chart_read'),
  1,
  '(2) the chart read charged exactly one unit of its bucket');

-- (3) A second read charges a second unit — the budget is per call, not per session.
SELECT public.api_get_patient_record('ff400000-0000-0000-0000-000000000001');
SELECT is(
  (SELECT attempt_count FROM public.rate_limit_counters
    WHERE actor_uid = 'fe100000-0000-0000-0000-000000000001' AND bucket = 'chart_read'),
  2,
  '(3) each read is counted');

-- (4) The internal is not a second door: a client cannot call it directly.
SELECT is(
  has_function_privilege('authenticated',
    'public.api_get_patient_record_unbudgeted(uuid,text)', 'execute'),
  false,
  '(4) the unbudgeted internal is not executable by a client');

-- (5) The coverage counter measures the client surface, not every api_* in the schema.
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM authz.rate_limit_unwired() u
    WHERE u.fn LIKE '%\_unbudgeted' ESCAPE '\'
  ),
  '(5) internals are excluded from the unwired count');
SELECT * FROM finish();
ROLLBACK;
