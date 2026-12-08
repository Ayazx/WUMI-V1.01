-- =============================================================================
-- pgTAP tests for 20261130000207_organizations_and_staff_invites.sql
-- Covers:
--   1. Organization application submission -> org pending, facility inactive
--   2. Non-super_admin cannot approve (not_authorized)
--   3. Global super_admin approves -> org verified, facility active, applicant
--      granted clinic_admin membership & active coarse role
--   4. clinic_admin creates doctor invite; non-admin cannot create invite
--   5. Email-bound invite rejects wrong email (invite_email_mismatch), accepts
--      matching email -> creates doctor membership and marks invite accepted
--   6. authz.rate_limit_coverage_gate() passes
-- =============================================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(16);

-- -----------------------------------------------------------------------------
-- Fixtures
-- -----------------------------------------------------------------------------
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000', 'd1000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'applicant@smilecenter.pk'),
  ('00000000-0000-0000-0000-000000000000', 'd1000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'superadmin@wumi.test'),
  ('00000000-0000-0000-0000-000000000000', 'd1000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'wrong.doc@other.pk'),
  ('00000000-0000-0000-0000-000000000000', 'd1000000-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'dr.sara@smilecenter.pk');

INSERT INTO authz.user_coarse_roles (user_id, role, status) VALUES
  ('d1000000-0000-0000-0000-000000000001', 'patient', 'active'),
  ('d1000000-0000-0000-0000-000000000002', 'super_admin', 'active'),
  ('d1000000-0000-0000-0000-000000000003', 'doctor', 'active'),
  ('d1000000-0000-0000-0000-000000000004', 'patient', 'active')
ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('d1000000-0000-0000-0000-000000000002', NULL, 'super_admin');

-- Scratch table to pass IDs between assertions cleanly
CREATE TEMP TABLE _org_test_ctx (
  org_id      uuid,
  facility_id uuid,
  invite_code text
);
GRANT ALL ON TABLE _org_test_ctx TO authenticated;

-- -----------------------------------------------------------------------------
-- 1. Applicant submits "Smile Center Dental Clinic" -> pending + inactive
-- -----------------------------------------------------------------------------
SET LOCAL ROLE authenticated;
SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', 'd1000000-0000-0000-0000-000000000001', 'role', 'authenticated')::text,
  true
);

WITH submitted AS (
  SELECT public.api_submit_organization_application(
    'Smile Center Healthcare Pvt Ltd',
    'SECP-2026-99887',
    'Smile Center Dental Clinic',
    'dental',
    'Lahore',
    'appointments',
    '[{"name":"phc_license.pdf","path":"org-docs/phc_license.pdf"}]'::jsonb
  ) AS res
)
INSERT INTO _org_test_ctx (org_id, facility_id)
SELECT (res ->> 'organization_id')::uuid, (res ->> 'facility_id')::uuid
FROM submitted;

RESET ROLE;

SELECT is(
  (SELECT o.verification_status FROM public.organizations o WHERE o.id = (SELECT org_id FROM _org_test_ctx)),
  'pending',
  '(1) submitted organization starts with verification_status = pending'
);

SELECT is(
  (SELECT f.status FROM public.facilities f WHERE f.id = (SELECT facility_id FROM _org_test_ctx)),
  'inactive',
  '(2) submitted facility starts with status = inactive'
);

-- Applicant sees own application via api_list_organization_applications
SET LOCAL ROLE authenticated;
SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', 'd1000000-0000-0000-0000-000000000001', 'role', 'authenticated')::text,
  true
);

SELECT is(
  jsonb_array_length(public.api_list_organization_applications('pending')),
  1,
  '(3) applicant lists their own pending organization application'
);

-- -----------------------------------------------------------------------------
-- 2. Non-super_admin cannot approve (not_authorized)
-- -----------------------------------------------------------------------------
SELECT throws_ok(
  $$SELECT public.api_review_organization_application((SELECT org_id FROM _org_test_ctx), 'approve')$$,
  'P0001',
  'not_authorized',
  '(4) non-super_admin cannot approve an organization application'
);

-- -----------------------------------------------------------------------------
-- 3. Global super_admin approves -> verified + active + clinic_admin membership
-- -----------------------------------------------------------------------------
SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', 'd1000000-0000-0000-0000-000000000002', 'role', 'authenticated')::text,
  true
);

SELECT is(
  (public.api_review_organization_application((SELECT org_id FROM _org_test_ctx), 'approve') ->> 'verification_status'),
  'verified',
  '(5) global super_admin approves organization application'
);

RESET ROLE;

SELECT is(
  (SELECT f.status FROM public.facilities f WHERE f.id = (SELECT facility_id FROM _org_test_ctx)),
  'active',
  '(6) approving organization activates its facility'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM public.facility_memberships fm
    WHERE fm.user_id = 'd1000000-0000-0000-0000-000000000001'
      AND fm.facility_id = (SELECT facility_id FROM _org_test_ctx)
      AND fm.role = 'clinic_admin'
  ),
  '(7) applicant is granted clinic_admin membership at the new dental facility'
);

-- -----------------------------------------------------------------------------
-- 4. clinic_admin creates doctor invite; non-admin cannot create invite
-- -----------------------------------------------------------------------------
SET LOCAL ROLE authenticated;
SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', 'd1000000-0000-0000-0000-000000000003', 'role', 'authenticated')::text,
  true
);

SELECT throws_ok(
  $$SELECT public.api_create_staff_invite((SELECT facility_id FROM _org_test_ctx), 'doctor', 'dr.sara@smilecenter.pk', 48)$$,
  'P0001',
  'not_authorized',
  '(8) non-admin cannot create a staff invite for the facility'
);

SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', 'd1000000-0000-0000-0000-000000000001', 'role', 'authenticated')::text,
  true
);

WITH inv AS (
  SELECT public.api_create_staff_invite(
    (SELECT facility_id FROM _org_test_ctx),
    'doctor',
    'dr.sara@smilecenter.pk',
    48
  ) AS res
)
UPDATE _org_test_ctx
   SET invite_code = (SELECT res ->> 'invite_code' FROM inv);

SELECT ok(
  (SELECT invite_code FROM _org_test_ctx) LIKE 'WUMI-%',
  '(9) clinic_admin creates a doctor invite with WUMI-* code'
);

SELECT is(
  jsonb_array_length(public.api_list_staff_invites((SELECT facility_id FROM _org_test_ctx))),
  1,
  '(10) clinic_admin lists staff invites for their facility'
);

-- -----------------------------------------------------------------------------
-- 5. Email-bound invite rejects wrong email, accepts matching email
-- -----------------------------------------------------------------------------
SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', 'd1000000-0000-0000-0000-000000000003', 'role', 'authenticated')::text,
  true
);

SELECT throws_ok(
  $$SELECT public.api_accept_staff_invite((SELECT invite_code FROM _org_test_ctx))$$,
  'P0001',
  'invite_email_mismatch',
  '(11) email-bound invite rejects wrong user email with invite_email_mismatch'
);

SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', 'd1000000-0000-0000-0000-000000000004', 'role', 'authenticated')::text,
  true
);

SELECT is(
  (public.api_accept_staff_invite((SELECT invite_code FROM _org_test_ctx)) ->> 'status'),
  'accepted',
  '(12) matching email user accepts staff invite'
);

RESET ROLE;

SELECT ok(
  EXISTS (
    SELECT 1 FROM public.facility_memberships fm
    WHERE fm.user_id = 'd1000000-0000-0000-0000-000000000004'
      AND fm.facility_id = (SELECT facility_id FROM _org_test_ctx)
      AND fm.role = 'doctor'
  )
  AND (
    SELECT si.status FROM public.staff_invites si
    WHERE si.invite_code = (SELECT invite_code FROM _org_test_ctx)
  ) = 'accepted',
  '(13) accepting invite grants doctor membership and marks invite accepted'
);

-- -----------------------------------------------------------------------------
-- 6. rate_limit_coverage_gate() passes
-- -----------------------------------------------------------------------------
SELECT lives_ok(
  $$SELECT authz.rate_limit_coverage_gate()$$,
  '(14) authz.rate_limit_coverage_gate() passes with new RPCs'
);

-- -----------------------------------------------------------------------------
-- 7. A lab admin invites lab staff, and only lab roles (migration 315)
-- -----------------------------------------------------------------------------
RESET ROLE;
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000', 'd1000000-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 'lab.owner@lab.pk');
INSERT INTO authz.user_coarse_roles (user_id, role, status) VALUES ('d1000000-0000-0000-0000-000000000005', 'lab_admin', 'active')
ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
INSERT INTO public.facilities (id, name, type) VALUES ('d1000000-0000-0000-0000-0000000000b1', 'Test Diagnostic Lab', 'lab');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('d1000000-0000-0000-0000-000000000005', 'd1000000-0000-0000-0000-0000000000b1', 'lab_admin');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', 'd1000000-0000-0000-0000-000000000005', 'role', 'authenticated')::text, true);
SELECT is(
  public.api_create_staff_invite('d1000000-0000-0000-0000-0000000000b1', 'lab_technician') ->> 'role',
  'lab_technician',
  '(15) a lab admin invites a lab technician to their lab'
);
SELECT throws_ok(
  $$SELECT public.api_create_staff_invite('d1000000-0000-0000-0000-0000000000b1', 'doctor')$$,
  'P0001', 'invalid_role',
  '(16) a lab invite cannot name a non-lab role'
);
RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
