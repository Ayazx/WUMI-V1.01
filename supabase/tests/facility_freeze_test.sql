-- P-07 / G-52 + G-54 — the kill switch stops every write at a frozen facility, reads keep working, and
-- the freeze itself is audited.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(10);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','eb000000-0000-0000-0000-000000000001','authenticated','authenticated','fr_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','eb000000-0000-0000-0000-000000000002','authenticated','authenticated','fr_doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','eb000000-0000-0000-0000-000000000003','authenticated','authenticated','fr_super@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('ec000000-0000-0000-0000-000000000001','Freeze Test — Clinic','clinic'),
  ('ec000000-0000-0000-0000-000000000002','Freeze Test — Other','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('eb000000-0000-0000-0000-000000000001','ec000000-0000-0000-0000-000000000001','clinic_admin'),
  ('eb000000-0000-0000-0000-000000000002','ec000000-0000-0000-0000-000000000001','doctor'),
  ('eb000000-0000-0000-0000-000000000003', NULL, 'super_admin');

-- ── (1)-(3) The freeze and what it stops ─────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub','eb000000-0000-0000-0000-000000000001')::text, true);

SELECT throws_ok(
  $$SELECT public.api_set_facility_freeze('ec000000-0000-0000-0000-000000000001', true, '  ')$$,
  'P0001', 'freeze_reason_required',
  '(1) DENY: freezing without a reason is refused — an unexplained freeze is its own incident');

SELECT is(
  public.api_set_facility_freeze('ec000000-0000-0000-0000-000000000001', true,
                                 'suspected duplicate charging at desk 2') ->> 'frozen',
  'true',
  '(2) ALLOW: the facility''s own administrator freezes their facility, with a reason');

SELECT throws_ok(
  $$INSERT INTO public.patients (app_id, card_token, given_name, family_name, gender, birth_date,
                                 managing_organization)
     VALUES ('FR-PATIENT','tok-fr','Test','Patient','female','1990-01-01',
             'ec000000-0000-0000-0000-000000000001')$$,
  'P0001', 'facility_frozen',
  '(3) DENY: a write at the frozen facility is refused at the table, whichever RPC made it');

-- ── (4)-(5) What it does NOT stop ────────────────────────────────────────────────────────────────
SELECT lives_ok(
  $$SELECT * FROM public.facilities$$,
  '(4) a read still works while the facility is frozen');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','eb000000-0000-0000-0000-000000000002')::text, true);
SELECT is(
  authz.has_permission('encounter.write','ec000000-0000-0000-0000-000000000001'),
  true,
  '(5) permissions are untouched — the freeze is an operational stop, not a revocation');

-- ── (6)-(7) Who may freeze whom ──────────────────────────────────────────────────────────────────
SELECT throws_ok(
  $$SELECT public.api_set_facility_freeze('ec000000-0000-0000-0000-000000000002', true, 'reach')$$,
  'P0001', 'not_authorized',
  '(6) DENY: an administrator cannot freeze a facility they do not administer');

-- (7) a super_admin's reach is the standing global membership, which the gate checks directly.

INSERT INTO authz.super_admin_access (actor_uid, organization_id, reason, ticket_ref, expires_at)
VALUES ('eb000000-0000-0000-0000-000000000003', 'ec000000-0000-0000-0000-000000000001', 'pgTAP G-41 break-glass grant', 'TEST-07', now() + interval '1 hour');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','eb000000-0000-0000-0000-000000000003','aal','aal2')::text, true);
SELECT is(
  public.api_set_facility_freeze('ec000000-0000-0000-0000-000000000001', true,
                                 'platform-level containment') ->> 'frozen',
  'true',
  '(7) ALLOW: a super_admin with break-glass freezes any facility');

-- ── (8) Unfreeze restores writes (G-52: super_admin freeze requires super_admin + aal2 + approval) ──
INSERT INTO authz.pending_approvals (action, organization_id, requested_by, approved_by, approved_at, status)
VALUES ('unfreeze_facility', 'ec000000-0000-0000-0000-000000000001',
        'eb000000-0000-0000-0000-000000000001', 'eb000000-0000-0000-0000-000000000003', now(), 'approved');

SELECT is(
  public.api_set_facility_freeze('ec000000-0000-0000-0000-000000000001', false,
                                 'resolved: duplicate confirmed as two people') ->> 'frozen',
  'false',
  '(8) ALLOW: super_admin with aal2 + two-person approval unfreezes');

SELECT lives_ok(
  $$INSERT INTO public.patients (app_id, card_token, given_name, family_name, gender, birth_date,
                                 managing_organization)
     VALUES ('FR-PATIENT-2','tok-fr-2','Test','Patient','female','1990-01-01',
             'ec000000-0000-0000-0000-000000000001')$$,
  '(9) writes resume after the unfreeze');

-- ── (10) The freeze cycle is audited ─────────────────────────────────────────────────────────────
SELECT ok(
  (SELECT count(*) >= 3 FROM authz.audit_log
    WHERE table_name = 'facility_freezes'),
  '(10) every freeze and unfreeze is an audited administrative act');

SELECT * FROM finish();
ROLLBACK;
