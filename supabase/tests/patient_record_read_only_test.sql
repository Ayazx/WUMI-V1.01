-- G-87 — the chart read audits itself, so it must be VOLATILE. When it was marked STABLE, PostgREST ran
-- it in a read-only transaction, the audit INSERT was refused, and every chart read rendered
-- "This record is not open to you". pgTAP cannot catch that by calling the function in a normal
-- read-write transaction, so this test asserts the volatility itself.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(3);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ff000000-0000-0000-0000-000000000001','authenticated','authenticated','ro_doc@test.wumi');
INSERT INTO public.facilities (id, name, type) VALUES
  ('ff100000-0000-0000-0000-000000000001','ReadOnly — Clinic','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('ff000000-0000-0000-0000-000000000001','ff100000-0000-0000-0000-000000000001','doctor');
INSERT INTO public.patients (id, app_id, card_token, given_name, family_name, gender, birth_date, managing_organization)
VALUES ('ff200000-0000-0000-0000-000000000001','RO-1','tok-ro','Nadia','Rashid','female','1988-02-02','ff100000-0000-0000-0000-000000000001');
INSERT INTO public.encounters (patient_id, organization_id, status, class_code, period_start)
VALUES ('ff200000-0000-0000-0000-000000000001','ff100000-0000-0000-0000-000000000001','in-progress','AMB', now());

-- (1) VOLATILE ('v'), never STABLE ('s') — this is the flag PostgREST reads to decide whether it may
-- open a read-only transaction.
SELECT is(
  (SELECT p.provolatile::text FROM pg_proc p
    WHERE p.oid = 'public.api_get_patient_record(uuid,text)'::regprocedure),
  'v',
  '(1) the chart read is VOLATILE — it audits its own read');

-- (2) It answers.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ff000000-0000-0000-0000-000000000001')::text, true);
SELECT is(
  public.api_get_patient_record('ff200000-0000-0000-0000-000000000001') ->> 'app_id',
  'RO-1',
  '(2) the chart read returns the record');

-- (3) …and the reason it cannot be STABLE: the read is on the audit log.
SELECT is(
  (SELECT count(*)::int FROM authz.audit_log
    WHERE table_name = 'patients' AND row_pk = 'ff200000-0000-0000-0000-000000000001'
      AND action = 'READ'),
  1,
  '(3) the read was audited — the write that makes STABLE impossible');

SELECT * FROM finish();
ROLLBACK;
