-- MASTER-006 / R1 — two devices, two idempotency keys, one stale baseline.
-- Both guards can read T0 before either target commits (the guard lock is per key). The CAS in the
-- target RPC must refuse the second writer and roll back its whole write. This test reproduces the
-- interleaving deterministically by capturing T0 once and replaying two targets against it.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(6);

INSERT INTO auth.users (instance_id,id,aud,role,email) VALUES
 ('00000000-0000-0000-0000-000000000000','ea910000-0000-0000-0000-000000000001','authenticated','authenticated','r1_owner@test.wumi');
INSERT INTO public.facilities (id,name,type) VALUES ('eb910000-0000-0000-0000-000000000001','R1 Clinic','clinic');
INSERT INTO public.patients (id,app_id,card_token,given_name,family_name,gender,birth_date,user_id,managing_organization)
VALUES ('ec910000-0000-0000-0000-000000000001','R1-1','tok-r1','R1','Owner','female','1990-01-01',
        'ea910000-0000-0000-0000-000000000001','eb910000-0000-0000-0000-000000000001');

GRANT USAGE ON SCHEMA authz TO authenticated;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ea910000-0000-0000-0000-000000000001')::text, true);

SELECT set_config('wumi.t0', authz.outbox_current_version(
  jsonb_build_object('p_patient_id','ec910000-0000-0000-0000-000000000001'))::text, true);

-- Device A: guard accepted at T0, then target commits with that baseline.
SELECT set_config('wumi.a_id', public.api_add_my_asserted_fact(
  'allergy','http://loinc.org','29463-7','Penicillin','active','A writes',
  current_setting('wumi.t0')::bigint)::text, true);

SELECT is(
  (SELECT count(*)::int FROM public.allergy_intolerances
    WHERE patient_id='ec910000-0000-0000-0000-000000000001'),
  1, '(1) device A write applied');

-- now() is transaction-start time, so a second write inside this test would keep the same token.
-- Advance the patient row explicitly to represent ANOTHER device committing after A.
RESET ROLE;
UPDATE public.patients SET updated_at = now() + interval '2 seconds'
 WHERE id = 'ec910000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ea910000-0000-0000-0000-000000000001')::text, true);
SELECT ok(
  authz.outbox_current_version(
    jsonb_build_object('p_patient_id','ec910000-0000-0000-0000-000000000001'))::bigint
    <> current_setting('wumi.t0')::bigint,
  '(2) token advanced after another device committed');

-- Device B: its guard ALSO saw T0, but A committed in between. CAS must refuse at apply time.
SELECT throws_ok(
  format($$SELECT public.api_add_my_asserted_fact(
      'allergy','http://loinc.org','8302-2','Latex','active','B writes',%s)$$,
      current_setting('wumi.t0')::bigint),
  'P0001', 'outbox_conflict',
  '(3) DENY: stale baseline is refused by compare-and-set at apply time');

SELECT is(
  (SELECT count(*)::int FROM public.allergy_intolerances
    WHERE patient_id='ec910000-0000-0000-0000-000000000001'),
  1, '(4) losing device wrote no row — no silent overwrite');

SELECT is(
  (SELECT count(*)::int FROM public.allergy_intolerances
    WHERE code_code = '8302-2' AND patient_id='ec910000-0000-0000-0000-000000000001'),
  0, '(5) the losing device fact rolled back atomically');

SELECT is(
  (SELECT count(*)::int FROM public.allergy_intolerances
    WHERE code_code = '29463-7' AND patient_id='ec910000-0000-0000-0000-000000000001'),
  1, '(6) the winning device fact remains intact');

SELECT * FROM finish();
ROLLBACK;
