-- P-12 / G-46 + G-45 — the processor register is a table, and the chart states the notice accepted.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(7);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','f8000000-0000-0000-0000-000000000001','authenticated','authenticated','pn_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','f8000000-0000-0000-0000-000000000002','authenticated','authenticated','pn_patient@test.wumi');
INSERT INTO public.facilities (id, name, type) VALUES ('f9000000-0000-0000-0000-000000000001','Processors — Clinic','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('f8000000-0000-0000-0000-000000000001','f9000000-0000-0000-0000-000000000001','clinic_admin');
INSERT INTO public.patients (id, app_id, card_token, given_name, family_name, gender, birth_date, managing_organization, user_id)
VALUES ('fa000000-0000-0000-0000-000000000001','PN-1','tok-pn','Aisha','Noor','female','1990-01-01',
        'f9000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000002');
INSERT INTO public.pdpb_consents (user_id, privacy_notice_version, consented_at)
VALUES ('f8000000-0000-0000-0000-000000000002','2026-11-v1', now() - interval '10 days');
INSERT INTO public.encounters (patient_id, organization_id, status, class_code, period_start)
VALUES ('fa000000-0000-0000-0000-000000000001','f9000000-0000-0000-0000-000000000001','in-progress','AMB', now());

-- (1)-(2) The register exists and states its unknowns rather than inventing certainty.
SELECT ok(
  (SELECT count(*) >= 1 FROM public.processors WHERE contract_status = 'unknown'),
  '(1) the register names processors whose contract status is honestly unknown');

SELECT ok(
  (SELECT count(*) >= 1 FROM public.processors WHERE verified_at IS NULL),
  '(2) no seeded entry claims a human checked it — that date must be set deliberately');

-- (2b) The notice version travels in the export too, not just the chart read. The patient is the
-- one caller who can export this chart — an administrator has no treatment relationship here.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','f8000000-0000-0000-0000-000000000002')::text, true);
SELECT is(
  public.api_export_patient_record('fa000000-0000-0000-0000-000000000001') -> 'privacy_notice' ->> 'version',
  '2026-11-v1',
  '(2b) the exported file states the same notice version as the chart');

-- (3) The chart read states the notice version the patient accepted.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','f8000000-0000-0000-0000-000000000001')::text, true);
SELECT is(
  public.api_get_patient_record('fa000000-0000-0000-0000-000000000001') -> 'privacy_notice' ->> 'version',
  '2026-11-v1',
  '(3) the chart states which privacy notice the patient accepted');

-- (4) A patient account is refused by the only door that exists.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','f8000000-0000-0000-0000-000000000002')::text, true);
SELECT throws_ok(
  $$SELECT * FROM public.api_list_processors()$$,
  'P0001', 'not_authorized',
  '(4) DENY: a patient account cannot read the processor register');

-- (5) Staff read it through the RPC, and the table itself is unreachable.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','f8000000-0000-0000-0000-000000000001')::text, true);
SELECT ok(
  (SELECT count(*) >= 1 FROM public.api_list_processors()),
  '(5) a clinic administrator reads the register');

SELECT ok(
  not has_table_privilege('authenticated', 'public.processors', 'select'),
  '(6) the table has no direct grant — the register is RPC-only');

SELECT * FROM finish();
ROLLBACK;
