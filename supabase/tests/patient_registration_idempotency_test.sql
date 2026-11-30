-- P-12 (3.1) request-idempotent api_register_patient. Local dev DB only; synthetic; rolled back.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(13);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','d0000000-0000-0000-0000-0000000000a1','authenticated','authenticated','p12_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','d0000000-0000-0000-0000-0000000000a2','authenticated','authenticated','p12_patient@test.wumi');
INSERT INTO public.facilities (id, name, type) VALUES ('e0000000-0000-0000-0000-0000000000a1','P12 Idem Clinic','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('d0000000-0000-0000-0000-0000000000a1','e0000000-0000-0000-0000-0000000000a1','clinic_admin');

SELECT set_config('request.jwt.claims','{"sub":"d0000000-0000-0000-0000-0000000000a1","role":"authenticated"}',true);

-- (1) no p_request_id -> canonical, no idempotency record
SELECT ok(public.api_register_patient('9000000111123','A','B','1990-01-01','female','03001112222',NULL)->>'status'='registered','(1) canonical no-key registered');
SELECT is((SELECT count(*)::int FROM public.patient_registration_requests WHERE actor_uid='d0000000-0000-0000-0000-0000000000a1'),0,'(2) no idempotency row without p_request_id');

-- (3-5) p_request_id same key + same payload twice -> replay original, one patient, one request, same claim_code
SELECT set_config('wumi.k', public.api_register_patient('9000000222234','C','D','1991-02-03','male','03001112223',NULL,'req-1')::text, true);
SELECT ok((current_setting('wumi.k')::jsonb->>'status')='registered','(3) first keyed registered');
SELECT ok((current_setting('wumi.k')::jsonb->>'idempotent_replay')::boolean = false,'(4) first not replay');
SELECT set_config('wumi.k2', public.api_register_patient('9000000222234','C','D','1991-02-03','male','03001112223',NULL,'req-1')::text, true);
SELECT ok((current_setting('wumi.k2')::jsonb->>'idempotent_replay')::boolean = true,'(5) retry replays original');

-- (6-8) same patient id, same claim_code, single patient for that CNIC, single request row
SELECT is((current_setting('wumi.k2')::jsonb->>'patient_id'),(current_setting('wumi.k')::jsonb->>'patient_id'),'(6) retry adopts original patient_id');
SELECT is((current_setting('wumi.k2')::jsonb->>'claim_code'),(current_setting('wumi.k')::jsonb->>'claim_code'),'(7) original claim_code replayed');
SELECT is((SELECT count(*)::int FROM public.patients WHERE id=(current_setting('wumi.k')::jsonb->>'patient_id')::uuid),1,'(8) exactly one patient created');
SELECT is((SELECT count(*)::int FROM public.patient_registration_requests WHERE request_key='req-1'),1,'(9) one idempotency row');

-- (10) same key + different payload -> idempotency_conflict
SELECT throws_ok($$SELECT public.api_register_patient('9000000222234','C','DIFFERENT','1991-02-03','male','03001112223',NULL,'req-1')$$,
  'P0001','idempotency_conflict','(10) same key different payload rejected');

-- (11) invalid_cnic checked before any idempotency write (nothing recorded)
SELECT throws_ok($$SELECT public.api_register_patient('123','X','Y','1990-01-01','female','0300',NULL,'req-bad')$$,'P0001','invalid_cnic','(11) invalid_cnic');
SELECT is((SELECT count(*)::int FROM public.patient_registration_requests WHERE request_key='req-bad'),0,'(12) invalid_cnic records no idempotency row');

-- (13) not_authorized (patient role) checked before idempotency write
SELECT set_config('request.jwt.claims','{"sub":"d0000000-0000-0000-0000-0000000000a2","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_register_patient('9000000333345','X','Y','1990-01-01','female','03001112222',NULL,'req-unauth')$$,'P0001','not_authorized','(13) not_authorized');

SELECT * FROM finish();
ROLLBACK;
