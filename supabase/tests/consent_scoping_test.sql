-- 20261201000209_consent_scoping.sql pgTAP test suite:
-- read_only vs read_write blocking write RPCs, api_grant_scoped_consent validation,
-- api_update_consent_scope narrowing/widening/expiry clearing, and api_revoke_all_consents
-- with automatic revoked_at / revoked_by stamping.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(18);

-- Fixtures (prefix 91...)
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000', '91000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'cs_pat@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '91000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'cs_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '91000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'cs_other_pat@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('91000000-0000-0000-0000-0000000000f1', 'Consent Scope Clinic', 'clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('91000000-0000-0000-0000-000000000002', '91000000-0000-0000-0000-0000000000f1', 'doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('91000000-0000-0000-0000-0000000000b1', '91000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Scope', 'Patient', 'female', '1990-05-10');

-- Finished encounter (NOT in-progress, so doctor has NO treating relationship!)
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, period_end, recorded_by) VALUES
  ('91000000-0000-0000-0000-0000000000e1', '91000000-0000-0000-0000-0000000000b1', '91000000-0000-0000-0000-0000000000f1',
   'finished', 'AMB', now() - interval '2 days', now() - interval '2 days' + interval '30 minutes', '91000000-0000-0000-0000-000000000002');

-- Observation from that encounter for testing write RPC gating (api_retract_observation)
INSERT INTO public.observations (id, patient_id, organization_id, encounter_id, status, code_system, code_code, code_display, value_type, value_quantity, value_unit) VALUES
  ('91000000-0000-0000-0000-0000000000a1', '91000000-0000-0000-0000-0000000000b1', '91000000-0000-0000-0000-0000000000f1',
   '91000000-0000-0000-0000-0000000000e1', 'final', 'http://loinc.org', '2951-2', 'Sodium', 'quantity', 140, 'mmol/L');

-- (1) Non-owner cannot grant scoped consent (0-leak not_authorized)
SELECT set_config('request.jwt.claims', '{"sub":"91000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_grant_scoped_consent('91000000-0000-0000-0000-0000000000b1', 'provider', 'read_only', '91000000-0000-0000-0000-000000000002')$$,
  'P0001', 'not_authorized',
  '(1) non-owner cannot call api_grant_scoped_consent'
);

-- Switch to patient owner
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"91000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

-- (2) Invalid access_level refused
SELECT throws_ok(
  $$SELECT public.api_grant_scoped_consent('91000000-0000-0000-0000-0000000000b1', 'provider', 'admin', '91000000-0000-0000-0000-000000000002')$$,
  'P0001', 'invalid_access_level',
  '(2) invalid access_level is refused'
);

-- (3) Past expiry refused
SELECT throws_ok(
  $$SELECT public.api_grant_scoped_consent('91000000-0000-0000-0000-0000000000b1', 'provider', 'read_only', '91000000-0000-0000-0000-000000000002', NULL, 'whole', NULL, now() - interval '1 minute')$$,
  'P0001', 'invalid_expiry',
  '(3) already-expired timestamp is refused'
);

-- (4) Category scope without category refused
SELECT throws_ok(
  $$SELECT public.api_grant_scoped_consent('91000000-0000-0000-0000-0000000000b1', 'provider', 'read_only', '91000000-0000-0000-0000-000000000002', NULL, 'category', NULL)$$,
  'P0001', 'invalid_category',
  '(4) scope=category without category is refused'
);

-- (5) Patient grants read_only whole consent to doctor
SELECT set_config('test.consent_id',
  public.api_grant_scoped_consent(
    '91000000-0000-0000-0000-0000000000b1',
    'provider',
    'read_only',
    '91000000-0000-0000-0000-000000000002',
    NULL,
    'whole',
    NULL,
    now() + interval '7 days'
  ) ->> 'consent_id', true);

SELECT ok(
  current_setting('test.consent_id') IS NOT NULL,
  '(5) api_grant_scoped_consent creates an active read_only consent'
);

-- Switch to doctor: has read access, NO write access
-- (authz.* schema helpers are evaluated with doctor's JWT claims under postgres role;
--  public.api_* RPCs are called under SET LOCAL ROLE authenticated.)
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"91000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

SELECT is(
  authz.has_patient_access('91000000-0000-0000-0000-0000000000b1', NULL),
  true,
  '(6) read_only consent grants authz.has_patient_access'
);

SELECT is(
  authz.has_patient_write_access('91000000-0000-0000-0000-0000000000b1', NULL),
  false,
  '(7) read_only consent denies authz.has_patient_write_access'
);

SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_start_episode('91000000-0000-0000-0000-0000000000b1', 'Hypertension care')$$,
  'P0001', 'not_authorized',
  '(8) read_only consent blocks write RPC api_start_episode'
);

SELECT throws_ok(
  $$SELECT public.api_retract_observation('91000000-0000-0000-0000-0000000000a1', 'Entered in error')$$,
  'P0001', 'not_authorized',
  '(9) read_only consent blocks write RPC api_retract_observation'
);

SELECT is(
  (public.api_get_clinician_summary('91000000-0000-0000-0000-0000000000b1') -> 'access' ->> 'can_write'),
  'false',
  '(9a) D133: the clinician summary tells the chart a read_only grant cannot write'
);

-- Patient widens consent to read_write and clears expiry
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"91000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT ok(
  (
    WITH r AS (
      SELECT public.api_update_consent_scope(
        current_setting('test.consent_id')::uuid,
        'read_write',
        NULL,
        true
      ) AS j
    )
    SELECT (j ->> 'access_level') = 'read_write'
       AND (j -> 'expires_at') = 'null'::jsonb
    FROM r
  ),
  '(10) api_update_consent_scope upgrades access_level to read_write and clears expiry'
);

-- Doctor can now write immediately (CONSENT-02 live evaluation)
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"91000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

SELECT is(
  authz.has_patient_write_access('91000000-0000-0000-0000-0000000000b1', NULL),
  true,
  '(11) read_write consent immediately grants authz.has_patient_write_access'
);

SELECT is(
  (public.api_get_clinician_summary('91000000-0000-0000-0000-0000000000b1') -> 'access' ->> 'can_write'),
  'true',
  '(11a) D133: after the upgrade the clinician summary reports can_write'
);

SET LOCAL ROLE authenticated;

SELECT ok(
  public.api_start_episode('91000000-0000-0000-0000-0000000000b1', 'Hypertension care') IS NOT NULL,
  '(12) read_write consent permits api_start_episode'
);

-- Add a second (facility) consent + a proposed consent, then call api_revoke_all_consents
RESET ROLE;
INSERT INTO public.consents (patient_id, grantee_type, grantee_facility_id, scope, status, granted_by, purpose, access_level) VALUES
  ('91000000-0000-0000-0000-0000000000b1', 'facility', '91000000-0000-0000-0000-0000000000f1', 'whole', 'proposed',
   '91000000-0000-0000-0000-000000000002', 'records.share', 'read_only');
SELECT set_config('test.proposed_id', (SELECT id::text FROM public.consents
  WHERE patient_id = '91000000-0000-0000-0000-0000000000b1' AND status = 'proposed' LIMIT 1), true);

SELECT set_config('request.jwt.claims', '{"sub":"91000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

-- Matrix D94: the patient sets terms on a pending request before approving it; it stays pending.
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_update_consent_scope(current_setting('test.proposed_id')::uuid, 'read_only',
        now() + interval '30 days', false) AS j
    )
    SELECT (j ->> 'status') = 'proposed' AND (j ->> 'access_level') = 'read_only' AND (j ->> 'expires_at') IS NOT NULL
    FROM r
  ),
  '(12b) a patient sets access and expiry on a pending request without approving it'
);

SELECT ok(
  (
    WITH r AS (
      SELECT public.api_revoke_all_consents('91000000-0000-0000-0000-0000000000b1', 'Switching provider') AS j
    )
    SELECT (j ->> 'revoked')::int = 1
       AND (j ->> 'requests_rejected')::int = 1
    FROM r
  ),
  '(13) api_revoke_all_consents revokes active grants and rejects proposed requests'
);

-- Trigger stamped revoked_at and revoked_by on withdrawn rows
RESET ROLE;
SELECT ok(
  EXISTS (
    SELECT 1 FROM public.consents c
    WHERE c.id = current_setting('test.consent_id')::uuid
      AND c.status = 'inactive'
      AND c.revoked_at IS NOT NULL
      AND c.revoked_by = '91000000-0000-0000-0000-000000000001'
      AND c.revocation_reason = 'Switching provider'
  ),
  '(14) consents_stamp_revocation trigger stamped revoked_at, revoked_by, and revocation_reason'
);

-- Doctor immediately loses access after revoke_all
SELECT set_config('request.jwt.claims', '{"sub":"91000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

SELECT is(
  authz.has_patient_access('91000000-0000-0000-0000-0000000000b1', NULL),
  false,
  '(15) doctor loses access immediately after api_revoke_all_consents'
);

SELECT * FROM finish();
ROLLBACK;
