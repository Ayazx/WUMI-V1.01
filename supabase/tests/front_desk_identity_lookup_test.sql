-- P-02 / G-83 + G-28 — the front desk can find a patient without being able to read the chart.
--
-- The important assertions here are the ones that prove what is ABSENT: an administrator who can now
-- look someone up must still not be able to learn anything clinical about them.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(10);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ea000000-0000-0000-0000-000000000001','authenticated','authenticated','fd_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ea000000-0000-0000-0000-000000000002','authenticated','authenticated','fd_tech@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('eb000000-0000-0000-0000-000000000001','Front Desk Test — Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('ea000000-0000-0000-0000-000000000001','eb000000-0000-0000-0000-000000000001','clinic_admin'),
  ('ea000000-0000-0000-0000-000000000002','eb000000-0000-0000-0000-000000000001','lab_technician');

INSERT INTO public.patients (id, app_id, card_token, given_name, family_name, gender, birth_date, managing_organization)
VALUES ('ec000000-0000-0000-0000-000000000001','FD-PATIENT','tok-fd-1','Sana','Iqbal','female','1988-09-14',
        'eb000000-0000-0000-0000-000000000001');

INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
VALUES ('ec000000-0000-0000-0000-000000000001','cnic','nadra',
        authz.encrypt_phi('3520112345678'), authz.cnic_blind_index('3520112345678'));

-- A clinical record exists, so "cannot see it" is a real test rather than an empty-chart artefact.
-- It is FINISHED on purpose: an in-progress visit is itself the treatment relationship that opens the
-- chart to every member of the facility (authz.has_patient_access branch 2), so an open one would make
-- assertion (6) pass for the wrong reason.
INSERT INTO public.encounters (patient_id, organization_id, status, class_code, period_start, period_end)
VALUES ('ec000000-0000-0000-0000-000000000001','eb000000-0000-0000-0000-000000000001','finished','AMB',
        now() - interval '3 days', now() - interval '3 days');

-- ── (1)-(5) The administrator can now use the desk ───────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ea000000-0000-0000-0000-000000000001')::text, true);

SELECT is(
  (SELECT given_name FROM public.api_lookup_patient_demographics('3520112345678')),
  'Sana',
  '(1) ALLOW: an administrator finds a patient by CNIC — the desk works without a clinician');

SELECT is(
  (SELECT cnic_masked FROM public.api_lookup_patient_demographics('3520112345678')),
  '****-5678',
  '(2) the CNIC is masked to the last four digits, never read back in full');

SELECT is(
  (SELECT birth_year FROM public.api_lookup_patient_demographics('3520112345678')),
  1988,
  '(3) the birth YEAR is shown, not the full date of birth');

SELECT is(
  (SELECT claim_state FROM public.api_lookup_patient_demographics(null, 'tok-fd-1')),
  'unclaimed',
  '(4) a card token finds the same patient, and says the account is unclaimed');

SELECT is(
  (SELECT count(*)::int FROM public.api_lookup_patient_demographics('3520112345678')),
  1,
  '(5) one CNIC, one row — the lookup is not a wildcard search');

-- ── (6)-(8) …and still cannot see the chart ─────────────────────────────────────────────────────
-- The record read raises when there is no treatment relationship, so that is what is asserted: an
-- administrator who can now find a patient still cannot open the chart.
SELECT throws_ok(
  $$SELECT public.api_get_patient_record('ec000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(6) DENY: the same administrator still cannot open the chart — the new door is narrow');

SELECT ok(
  (SELECT string_agg(k, ',') FROM jsonb_object_keys(
     (SELECT to_jsonb(d) FROM public.api_lookup_patient_demographics('3520112345678') d)) k)
    !~ '(note|diagnosis|result|allergy|medication|invoice|observation)',
  '(7) the returned shape contains no clinical key at all');

SELECT throws_ok(
  $$SELECT public.api_lookup_patient('3520112345678')$$,
  'P0001', 'not_authorized',
  '(8) the CLINICAL lookup is unchanged — it still refuses the desk, so the chart has not been widened');

-- ── (9)-(10) Audited, and not a harvesting tool ─────────────────────────────────────────────────
SELECT ok(
  (SELECT count(*) >= 1 FROM authz.audit_log
    WHERE table_name = 'patient_identifiers' AND action = 'READ'
      AND new_data ->> 'op' = 'DEMOGRAPHIC_LOOKUP'),
  '(9) every lookup is audited, before the result is returned');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','ea000000-0000-0000-0000-000000000002')::text, true);
SELECT throws_ok(
  $$SELECT * FROM public.api_lookup_patient_demographics('3520112345678')$$,
  'P0001', 'not_authorized',
  '(10) DENY: a lab technician holds no identity.lookup — the permission is not the whole staff');

SELECT * FROM finish();
ROLLBACK;
