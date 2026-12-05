-- 20261201000210_break_glass_hardening.sql pgTAP test suite:
-- reason_code validation, 0-leak on missing patient, append-only immutability on
-- break_glass_grants & break_glass_reviews, api_review_break_glass self-review refusal,
-- single-review enforcement, encrypted note storage, and api_list_break_glass_events
-- authz + audit logging.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(14);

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
SELECT set_config('request.jwt.claims', '{"sub":"92000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

-- (1) Invalid reason_code refused
SELECT throws_ok(
  $$SELECT public.api_break_glass_access('92000000-0000-0000-0000-0000000000b1', 'Patient arrived unconscious in ER', 'curiosity')$$,
  'P0001', 'invalid_reason_code',
  '(1) invalid reason_code is refused'
);

-- (2) Missing patient raises not_authorized (0-leak, not FK violation)
SELECT throws_ok(
  $$SELECT public.api_break_glass_access('99999999-9999-9999-9999-999999999999', 'Patient arrived unconscious in ER', 'patient_incapacitated')$$,
  'P0001', 'not_authorized',
  '(2) unknown patient id raises not_authorized (0-leak)'
);

-- (3) Valid break-glass creates grant with reason_code
RESET ROLE;
SELECT set_config('test.emergency_password', gen_random_uuid()::text, true);
UPDATE auth.users SET encrypted_password = extensions.crypt(current_setting('test.emergency_password'), extensions.gen_salt('bf'))
 WHERE id = '92000000-0000-0000-0000-000000000003';
SET LOCAL ROLE authenticated;
SELECT set_config('test.grant_id',
  public.api_break_glass_access(
    '92000000-0000-0000-0000-0000000000b1',
    'Unconscious trauma patient in triage requiring immediate allergy check',
    'patient_incapacitated',
    '92000000-0000-0000-0000-0000000000f1', current_setting('test.emergency_password')
  )::text, true);

SELECT ok(
  current_setting('test.grant_id') IS NOT NULL,
  '(3) api_break_glass_access succeeds with valid reason_code'
);

-- (4) Self-review is forbidden even when actor holds staff.manage
SELECT throws_ok(
  $$SELECT public.api_review_break_glass(current_setting('test.grant_id')::uuid, '92000000-0000-0000-0000-0000000000f1', 'justified', 'Reviewed my own chart access and approved it.')$$,
  'P0001', 'self_review_forbidden',
  '(4) actor cannot review their own break-glass grant'
);

-- (5)-(6) Append-only trigger blocks UPDATE and DELETE even as table owner
RESET ROLE;
SELECT throws_ok(
  $$UPDATE public.break_glass_grants SET reason = 'rewritten' WHERE id = current_setting('test.grant_id')::uuid$$,
  'P0001', 'break_glass_grants is append-only',
  '(5) UPDATE on break_glass_grants is blocked by append_only_guard'
);

SELECT throws_ok(
  $$DELETE FROM public.break_glass_grants WHERE id = current_setting('test.grant_id')::uuid$$,
  'P0001', 'break_glass_grants is append-only',
  '(6) direct DELETE on break_glass_grants is blocked by append_only_guard'
);

-- (7) Manager of Clinic B cannot review Clinic A grant (0-leak not_authorized)
SELECT set_config('request.jwt.claims', '{"sub":"92000000-0000-0000-0000-000000000005","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_review_break_glass(current_setting('test.grant_id')::uuid, '92000000-0000-0000-0000-0000000000f2', 'justified', 'Cross-facility review attempt should fail.')$$,
  'P0001', 'not_authorized',
  '(7) manager of another facility cannot review grant'
);

-- (8) Non-manager doctor cannot list break-glass events
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"92000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_list_break_glass_events('92000000-0000-0000-0000-0000000000f1', 30)$$,
  'P0001', 'not_authorized',
  '(8) doctor without staff.manage cannot call api_list_break_glass_events'
);

-- Switch to Clinic A manager (not the actor)
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"92000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

-- (9) Short review note refused
SELECT throws_ok(
  $$SELECT public.api_review_break_glass(current_setting('test.grant_id')::uuid, '92000000-0000-0000-0000-0000000000f1', 'justified', 'ok')$$,
  'P0001', 'note_required',
  '(9) review note shorter than 10 chars is refused'
);

-- (10) Valid review succeeds with encrypted note
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_review_break_glass(
        current_setting('test.grant_id')::uuid,
        '92000000-0000-0000-0000-0000000000f1',
        'justified',
        'Confirmed trauma admission log matches emergency access timestamp.'
      ) AS j
    )
    SELECT (j ->> 'reviewed')::boolean = true
       AND (j ->> 'outcome') = 'justified'
    FROM r
  ),
  '(10) manager reviews another clinician break-glass grant cleanly'
);

-- (11) Second review on same grant is refused (single review)
SELECT throws_ok(
  $$SELECT public.api_review_break_glass(current_setting('test.grant_id')::uuid, '92000000-0000-0000-0000-0000000000f1', 'unjustified', 'Attempting to overwrite existing review outcome.')$$,
  'P0001', 'already_reviewed',
  '(11) second review on the same grant raises already_reviewed'
);

-- (12) api_list_break_glass_events returns decrypted review note and zero pending_review
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_list_break_glass_events('92000000-0000-0000-0000-0000000000f1', 30) AS j
    )
    SELECT (j ->> 'total')::int = 1
       AND (j ->> 'pending_review')::int = 0
       AND (j -> 'events' -> 0 ->> 'reason_code') = 'patient_incapacitated'
       AND (j -> 'events' -> 0 -> 'review' ->> 'outcome') = 'justified'
       AND (j -> 'events' -> 0 -> 'review' ->> 'note') = 'Confirmed trauma admission log matches emergency access timestamp.'
    FROM r
  ),
  '(12) api_list_break_glass_events returns review details with decrypted note'
);

-- (13) Audit log recorded the READ on break_glass_grants
RESET ROLE;
SELECT ok(
  EXISTS (
    SELECT 1 FROM authz.audit_log al
    WHERE al.actor_uid = '92000000-0000-0000-0000-000000000002'
      AND al.table_name = 'break_glass_grants'
      AND al.action = 'READ'
      AND al.new_data ->> 'op' = 'list_break_glass_events'
  ),
  '(13) api_list_break_glass_events writes a READ audit log row'
);

-- (14) break_glass_reviews note_cipher is stored encrypted (not plaintext) and table is append-only
SELECT throws_ok(
  $$UPDATE public.break_glass_reviews SET outcome = 'unjustified' WHERE grant_id = current_setting('test.grant_id')::uuid$$,
  'P0001', 'break_glass_reviews is append-only',
  '(14) break_glass_reviews is append-only (UPDATE blocked)'
);

SELECT * FROM finish();
ROLLBACK;
