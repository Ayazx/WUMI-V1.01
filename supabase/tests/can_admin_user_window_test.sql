-- MASTER-006 — admin-on-admin authorization must honour membership windows.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(6);

INSERT INTO auth.users (instance_id,id,aud,role,email) VALUES
 ('00000000-0000-0000-0000-000000000000','ea900000-0000-0000-0000-000000000001','authenticated','authenticated','caw_caller@test.wumi'),
 ('00000000-0000-0000-0000-000000000000','ea900000-0000-0000-0000-000000000002','authenticated','authenticated','caw_target@test.wumi');
INSERT INTO public.facilities (id,name,type) VALUES ('eb900000-0000-0000-0000-000000000001','Admin Window','clinic');
INSERT INTO public.facility_memberships (user_id,facility_id,role,valid_from,valid_until) VALUES
 ('ea900000-0000-0000-0000-000000000001','eb900000-0000-0000-0000-000000000001','clinic_admin',now()-interval '2 days',null),
 ('ea900000-0000-0000-0000-000000000002','eb900000-0000-0000-0000-000000000001','doctor',now()-interval '2 days',null);
GRANT USAGE ON SCHEMA authz TO authenticated;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', json_build_object('sub','ea900000-0000-0000-0000-000000000001')::text, true);

SELECT is(authz.can_admin_user('ea900000-0000-0000-0000-000000000002'), true,
 '(1) active shared facility permits admin');

RESET ROLE;
UPDATE public.facility_memberships SET valid_until = now() - interval '1 day'
 WHERE user_id='ea900000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
SELECT is(authz.can_admin_user('ea900000-0000-0000-0000-000000000002'), false,
 '(2) expired caller membership cannot admin');

RESET ROLE;
UPDATE public.facility_memberships SET valid_until = null, valid_from = now() + interval '1 day'
 WHERE user_id='ea900000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
SELECT is(authz.can_admin_user('ea900000-0000-0000-0000-000000000002'), false,
 '(3) future-dated caller membership cannot admin');

RESET ROLE;
UPDATE public.facility_memberships SET valid_from = now() - interval '2 days'
 WHERE user_id='ea900000-0000-0000-0000-000000000001';
UPDATE public.facility_memberships SET valid_until = now() - interval '1 day'
 WHERE user_id='ea900000-0000-0000-0000-000000000002';
SET LOCAL ROLE authenticated;
SELECT is(authz.can_admin_user('ea900000-0000-0000-0000-000000000002'), false,
 '(4) expired target membership cannot be administered');

RESET ROLE;
UPDATE public.facility_memberships SET role='super_admin', valid_from=now()-interval '2 days', valid_until=now()-interval '1 day'
 WHERE user_id='ea900000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
SELECT is(authz.can_admin_user('ea900000-0000-0000-0000-000000000002'), false,
 '(5) expired global super_admin cannot admin anyone');

RESET ROLE;
UPDATE public.facility_memberships SET valid_until=null, facility_id=null
 WHERE user_id='ea900000-0000-0000-0000-000000000001';
UPDATE public.facility_memberships SET valid_until=null
 WHERE user_id='ea900000-0000-0000-0000-000000000002';
INSERT INTO authz.super_admin_access (actor_uid, organization_id, reason, ticket_ref, expires_at)
VALUES ('ea900000-0000-0000-0000-000000000001', 'eb900000-0000-0000-0000-000000000001', 'pgTAP G-41 break-glass grant', 'TEST-06', now() + interval '1 hour');
SET LOCAL ROLE authenticated;
SELECT is(authz.can_admin_user('ea900000-0000-0000-0000-000000000002'), true,
 '(6) active global super_admin with break-glass may admin target');

SELECT * FROM finish();
ROLLBACK;
