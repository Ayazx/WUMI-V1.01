BEGIN;
SELECT plan(14);

-- 1. Tables exist and have RLS enabled
SELECT has_table('authz', 'facility_channel_configs', 'facility_channel_configs exists');
SELECT has_table('authz', 'comms_handoff_queue', 'comms_handoff_queue exists');
SELECT has_table('authz', 'operational_follow_up_tasks', 'operational_follow_up_tasks exists');

-- 2. RPCs exist
SELECT has_function('public', 'api_get_facility_comms_readiness', ARRAY['uuid'], 'api_get_facility_comms_readiness exists');
SELECT has_function('public', 'api_list_comms_handoff_queue', ARRAY['uuid', 'integer'], 'api_list_comms_handoff_queue exists');
SELECT has_function('public', 'api_resolve_comms_handoff', ARRAY['uuid', 'uuid', 'text', 'text', 'integer'], 'api_resolve_comms_handoff exists');
SELECT has_function('public', 'api_create_operational_follow_up', ARRAY['uuid', 'text', 'uuid', 'text', 'timestamptz', 'uuid'], 'api_create_operational_follow_up exists');
SELECT has_function('public', 'api_complete_operational_follow_up', ARRAY['uuid', 'uuid', 'text', 'text'], 'api_complete_operational_follow_up exists');

-- 3. Fail-closed channel config CHECK constraint prevents enabling voice without calling_api_entitled
INSERT INTO public.organizations (id, name, country_code, verification_status, legal_registration_no)
VALUES ('c2560000-0000-4000-8000-000000000001', 'Test Comms Org', 'PK', 'verified', 'SECP-TEST-0256')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.facilities (id, organization_id, name, type, status)
VALUES ('c2560000-0000-4000-8000-000000000002', 'c2560000-0000-4000-8000-000000000001', 'Test Comms Clinic', 'clinic', 'active')
ON CONFLICT (id) DO NOTHING;

SELECT throws_ok(
  $$INSERT INTO authz.facility_channel_configs (facility_id, channel, sender_verified, consent_template_approved, calling_api_entitled, enabled)
    VALUES ('c2560000-0000-4000-8000-000000000002', 'voice', true, true, false, true)$$,
  '23514',
  NULL,
  'voice channel cannot be enabled without calling_api_entitled'
);

SELECT throws_ok(
  $$INSERT INTO authz.facility_channel_configs (facility_id, channel, sender_verified, consent_template_approved, calling_api_entitled, enabled)
    VALUES ('c2560000-0000-4000-8000-000000000002', 'whatsapp', false, true, false, true)$$,
  '23514',
  NULL,
  'whatsapp channel cannot be enabled without sender_verified'
);

SELECT lives_ok(
  $$INSERT INTO authz.facility_channel_configs (facility_id, channel, sender_verified, consent_template_approved, calling_api_entitled, enabled)
    VALUES ('c2560000-0000-4000-8000-000000000002', 'whatsapp', true, true, false, true)$$,
  'whatsapp channel can be enabled when sender and consent template are verified'
);

-- 4. Unauthenticated / anonymous callers are rejected
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{}', true);

SELECT throws_ok(
  $$SELECT public.api_get_facility_comms_readiness('c2560000-0000-4000-8000-000000000002')$$,
  'P0001',
  'not_authorized',
  'unauthenticated readiness check fails closed'
);

SELECT throws_ok(
  $$SELECT public.api_list_comms_handoff_queue('c2560000-0000-4000-8000-000000000002', 20)$$,
  'P0001',
  'not_authorized',
  'unauthenticated handoff list fails closed'
);

SELECT throws_ok(
  $$SELECT public.api_create_operational_follow_up(
      'c2560000-0000-4000-8000-000000000002', 'dental_recall', NULL,
      'Follow up crown fitting', now() + interval '1 day', gen_random_uuid())$$,
  'P0001',
  'not_authorized',
  'unauthenticated follow-up creation fails closed'
);

SELECT * FROM finish();
ROLLBACK;
