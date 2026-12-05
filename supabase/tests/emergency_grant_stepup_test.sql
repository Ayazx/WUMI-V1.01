BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(16);

-- Fixtures (prefix 92...)
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000', '92000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'bg_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '92000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'bg_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '92000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'bg_doc_mgr@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '92000000-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'bg_pat@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '92000000-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 'bg_other_admin@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('92000000-0000-0000-0000-0000000000f1', 'Break Glass Clinic A', 'clinic'),
  ('92000000-0000-0000-0000-0000000000f2', 'Break Glass Clinic B', 'clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('92000000-0000-0000-0000-000000000001', '92000000-0000-0000-0000-0000000000f1', 'doctor'),
  ('92000000-0000-0000-0000-000000000002', '92000000-0000-0000-0000-0000000000f1', 'clinic_admin'),
  -- Doctor who also holds staff.manage override (to test self_review_forbidden)
  ('92000000-0000-0000-0000-000000000003', '92000000-0000-0000-0000-0000000000f1', 'doctor'),
  ('92000000-0000-0000-0000-000000000005', '92000000-0000-0000-0000-0000000000f2', 'clinic_admin');

INSERT INTO authz.user_permission_overrides (user_id, permission, effect, facility_id, reason) VALUES
  ('92000000-0000-0000-0000-000000000003', 'staff.manage', 'grant', '92000000-0000-0000-0000-0000000000f1', 'Medical director managing facility staff');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('92000000-0000-0000-0000-0000000000b1', '92000000-0000-0000-0000-000000000004', authz.issue_app_id(), 'Emergency', 'Patient', 'male', '1980-01-15');

-- Doctor+Manager invokes break-glass
SELECT set_config('test.e_password', gen_random_uuid()::text, true);
UPDATE auth.users
  SET encrypted_password = extensions.crypt(current_setting('test.e_password'), extensions.gen_salt('bf'))
  WHERE id = '92000000-0000-0000-0000-000000000001';
SELECT set_config('request.jwt.claims', '{"sub":"92000000-0000-0000-0000-000000000001","role":"authenticated","session_id":"a1111111-1111-4111-8111-111111111111"}', true);
SET LOCAL ROLE authenticated;

-- Exercise the same calls as the application. Generated credentials are transaction-local.
SELECT throws_ok($$SELECT public.api_break_glass_access('92000000-0000-0000-0000-0000000000b1','Clinical emergency review','other')$$,
 'P0001', 'reauth_required', 'An eligible single-facility caller still needs fresh proof');
SELECT is(public.api_break_glass_access('92000000-0000-0000-0000-0000000000b1','Clinical emergency review','other',
 '92000000-0000-0000-0000-0000000000f1','incorrect-test-value'), NULL::uuid, 'Incorrect password returns no grant and commits its verification budget');
SELECT throws_ok($$SELECT public.api_break_glass_access('92000000-0000-0000-0000-0000000000b1','Clinical emergency review','other',
 '92000000-0000-0000-0000-0000000000f2', current_setting('test.e_password'))$$,
 'P0001','not_authorized','An unavailable selected facility is refused before a grant');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.break_glass_grants WHERE actor_user_id='92000000-0000-0000-0000-000000000001'),
 0::bigint, 'Refused requests created no grant');
SET LOCAL ROLE authenticated;
SELECT set_config('request.path','/rpc/api_verify_password',true);
SELECT ok(public.api_verify_password(current_setting('test.e_password')),'The separate legacy password verifier succeeds');
SELECT set_config('request.jwt.claims',
 '{"sub":"92000000-0000-0000-0000-000000000001","role":"authenticated","session_id":"a2222222-2222-4222-8222-222222222222"}',true);
SELECT throws_ok($$SELECT public.api_break_glass_access('92000000-0000-0000-0000-0000000000b1','Clinical emergency review','other')$$,
 'P0001','reauth_required','A second session for the same actor cannot spend the proof');
SELECT set_config('request.jwt.claims',
 '{"sub":"92000000-0000-0000-0000-000000000001","role":"authenticated","session_id":"a1111111-1111-4111-8111-111111111111"}',true);
SELECT ok(public.api_break_glass_access('92000000-0000-0000-0000-0000000000b1','Clinical emergency review','other') IS NOT NULL,
 'The same single-facility session can spend the fresh proof once');
SELECT throws_ok($$SELECT public.api_break_glass_access('92000000-0000-0000-0000-0000000000b1','Clinical emergency review','other')$$,
 'P0001','reauth_required','A spent proof cannot authorize another grant');
SELECT ok(public.api_verify_password(current_setting('test.e_password')), 'A new password check can authorize a later grant');
RESET ROLE;
UPDATE authz.break_glass_stepup_receipts SET expires_at=clock_timestamp()-interval '1 second'
 WHERE actor_uid='92000000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.api_break_glass_access('92000000-0000-0000-0000-0000000000b1','Clinical emergency review','other')$$,
 'P0001','reauth_required','Expired proof cannot authorize a grant');
SELECT ok(public.api_verify_password(current_setting('test.e_password')), 'Fresh proof is available for the facility-selection check');
RESET ROLE;
INSERT INTO public.facility_memberships(user_id,facility_id,role) VALUES
 ('92000000-0000-0000-0000-000000000001','92000000-0000-0000-0000-0000000000f2','doctor');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.api_break_glass_access('92000000-0000-0000-0000-0000000000b1','Clinical emergency review','other')$$,
 'P0001','not_authorized','Multiple facilities cannot infer a selection even with fresh legacy proof');
SELECT set_config('test.scoped_grant', public.api_break_glass_access(
 '92000000-0000-0000-0000-0000000000b1','Clinical emergency review','other',
 '92000000-0000-0000-0000-0000000000f2',current_setting('test.e_password'))::text,true);
RESET ROLE;
SELECT is((SELECT facility_id FROM public.break_glass_grants WHERE id=current_setting('test.scoped_grant')::uuid),
 '92000000-0000-0000-0000-0000000000f2'::uuid,'The explicit authenticated grant belongs to the chosen second facility');
SELECT is((SELECT count(*) FROM authz.audit_log WHERE row_pk=current_setting('test.scoped_grant')::uuid AND new_data->>'severity'='HIGH'),
 1::bigint,'The authorized scoped grant has one high-severity audit event');
SELECT is((SELECT count(*) FROM public.break_glass_grants WHERE actor_user_id='92000000-0000-0000-0000-000000000001'),
 2::bigint,'Only the two authorized grants persisted');
SELECT ok(NOT has_table_privilege('authenticated','authz.break_glass_stepup_receipts','INSERT'),
 'An application user cannot manufacture a receipt');
SELECT * FROM finish();
ROLLBACK;
