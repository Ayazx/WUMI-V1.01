-- ════════════════════════════════════════════════════════════════════════════
-- Phase-3 access-history gate — CONSENT-04 (Plan 03-07 …0054 turns this GREEN)
-- ════════════════════════════════════════════════════════════════════════════
-- Asserts the patient-facing access-history projection Plan 03-07 (…0054) builds:
--   public.api_get_my_access_history(p_limit int, p_offset int, p_type text) —
--   a SECURITY DEFINER wrapper over the REVOKE'd, append-only authz.audit_log
--   (…0018) returning ENRICHED, OWNER-SCOPED, reverse-chron receipts:
--     • only entries about the CALLER's own records (owner scope — a cross-actor
--       READ appears; an audit row about ANOTHER patient does NOT);
--     • enriched with actor NAME + ROLE + FACILITY (label only, never contact/PHI);
--     • break-glass rows flagged is_break_glass=true for the D3-24 banner;
--     • a consent-change row typed 'consent change';
--     • a direct client SELECT of authz.audit_log still returns 0 rows (REVOKE'd);
--     • not_authenticated / no_patient_record RAISE; pagination + p_type filter.
--
-- Fixed UUID cohort (readable prefix e5…, distinct per file):
--   e5…01  historyOwner (owns patient bc…01) — reads their OWN access history
--   e5…02  historyActor (a doctor at fac fc…01) — the cross-actor accessor
--   e5…03  otherOwner    (owns patient bc…02) — the owner-scope NEGATIVE
--   bc…01  the owner's patient row · bc…02 another patient's row
--   fc…01  the actor's facility (name join target)
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(15);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures — an owner patient, a second (other) patient, a cross-actor accessor
-- (a doctor with a profile display_name + a facility membership so enrichment
-- resolves), and hand-seeded audit_log rows covering: a cross-actor READ of the
-- owner's encounter, a consent-change, a break-glass grant (+ its audit row), and
-- an audit row about the OTHER patient (must be excluded by owner scope). Seeded
-- as the superuser (RESET ROLE) because authz.audit_log is REVOKE'd from clients.
-- ══════════════════════════════════════════════════════════════════════════════
RESET ROLE;

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','e5000000-0000-0000-0000-000000000001','authenticated','authenticated','historyowner@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','e5000000-0000-0000-0000-000000000002','authenticated','authenticated','historyactor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','e5000000-0000-0000-0000-000000000003','authenticated','authenticated','historyother@test.wumi');

-- Actor role + profile name (the trigger already wrote a patient/active coarse
-- role + a profiles row per auth.users insert; refine the actor to a doctor and
-- give it a display_name + a facility membership for the enrichment join).
UPDATE public.profiles SET display_name = 'Dr. Test Actor' WHERE id = 'e5000000-0000-0000-0000-000000000002';

INSERT INTO public.facilities (id, name) VALUES
  ('fc000000-0000-0000-0000-000000000001','Test City Clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('e5000000-0000-0000-0000-000000000002','fc000000-0000-0000-0000-000000000001','doctor');

-- The owner's patient row + another patient's row.
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name) VALUES
  ('bc000000-0000-0000-0000-000000000001','e5000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'History', 'Owner'),
  ('bc000000-0000-0000-0000-000000000002','e5000000-0000-0000-0000-000000000003', authz.issue_app_id(), 'Other', 'Owner');

-- An encounter on the owner's record (the cross-actor READ audit row targets it).
INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES
  ('ea000000-0000-0000-0000-000000000001','bc000000-0000-0000-0000-000000000001',
   'fc000000-0000-0000-0000-000000000001','finished','AMB', now() - interval '5 days',
   'e5000000-0000-0000-0000-000000000002');

-- A consent row owned by the owner (its audit row is the 'consent change').
INSERT INTO public.consents (id, patient_id, grantee_type, grantee_user_id, scope, status)
VALUES
  ('cc000000-0000-0000-0000-000000000001','bc000000-0000-0000-0000-000000000001',
   'provider','e5000000-0000-0000-0000-000000000002','whole','active');

-- A break-glass grant on the owner's record (patient-readable via …0024 RLS; its
-- own audit INSERT row also lands via the break_glass_grants_audit trigger).
INSERT INTO public.break_glass_grants (id, patient_id, actor_user_id, facility_id, reason, expires_at)
VALUES
  ('bd000000-0000-0000-0000-000000000001','bc000000-0000-0000-0000-000000000001',
   'e5000000-0000-0000-0000-000000000002','fc000000-0000-0000-0000-000000000001',
   'Emergency admission', now() + interval '1 hour');

-- Hand-seed the cross-actor READ audit row (…0027 shape) — the doctor VIEWED the
-- owner's encounter. (The trigger writes INSERT/UPDATE/DELETE; a READ row is
-- written explicitly by api_get_patient_record, so we insert it directly here.)
INSERT INTO authz.audit_log (ts, actor_uid, actor_role, table_name, row_pk, action, new_data)
VALUES
  (now() - interval '2 days',
   'e5000000-0000-0000-0000-000000000002','doctor',
   'encounters','ea000000-0000-0000-0000-000000000001','READ', NULL);

-- An audit row about the OTHER patient's own patients row (owner-scope NEGATIVE —
-- must NOT appear in the owner's history).
INSERT INTO authz.audit_log (ts, actor_uid, actor_role, table_name, row_pk, action, new_data)
VALUES
  (now() - interval '1 day',
   'e5000000-0000-0000-0000-000000000002','doctor',
   'patients','bc000000-0000-0000-0000-000000000002','READ', NULL);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) The raw audit log is REVOKE'd from clients — the boundary the RPC replaces.
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. A direct client SELECT of authz.audit_log is DENIED (permission denied for
--    schema authz, 42501) — the RPC is the ONLY patient-facing window.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e5000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT count(*) FROM authz.audit_log
      WHERE table_name = 'encounters' AND row_pk = 'ea000000-0000-0000-0000-000000000001'$$,
  '42501', NULL,
  '(1) CONSENT-04 a direct client SELECT of authz.audit_log is DENIED (RPC is the only window)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) The access-history RPC exists, is DEFINER, and is REVOKE'd/GRANT'd right.
-- ══════════════════════════════════════════════════════════════════════════════
RESET ROLE;

-- 2. public.api_get_my_access_history(int, int, text) exists.
SELECT has_function(
  'public', 'api_get_my_access_history', ARRAY['integer','integer','text'],
  '(2) CONSENT-04 public.api_get_my_access_history(int, int, text) exists'
);

-- 3. It is SECURITY DEFINER (reads the REVOKE'd audit_log, owner-scoped).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_get_my_access_history'
     AND pronamespace = 'public'::regnamespace),
  true,
  '(3) CONSENT-04 api_get_my_access_history is SECURITY DEFINER'
);

-- 4. EXECUTE for authenticated, denied for anon.
SELECT ok(
  has_function_privilege('authenticated', 'public.api_get_my_access_history(integer, integer, text)', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.api_get_my_access_history(integer, integer, text)', 'EXECUTE'),
  '(4) CONSENT-04 api_get_my_access_history is EXECUTE for authenticated, denied for anon'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) The owner call returns their own ENRICHED history (owner scope + coverage).
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e5000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 5. The owner can call it and it returns a JSON array projection.
SELECT ok(
  jsonb_typeof(public.api_get_my_access_history(50, 0, NULL)) = 'array',
  '(5) CONSENT-04 api_get_my_access_history returns a JSON array projection'
);

-- 6. The cross-actor READ of the owner's encounter appears, ENRICHED with the
--    actor NAME + ROLE + FACILITY (label only) and typed 'viewed'.
SELECT ok(
  EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_get_my_access_history(50, 0, NULL)) r
    WHERE r->>'event_type' = 'viewed'
      AND r->>'actor_name' = 'Dr. Test Actor'
      AND r->>'actor_role' = 'doctor'
      AND r->>'facility_name' = 'Test City Clinic'
  ),
  '(6) CONSENT-04 the cross-actor READ appears, enriched with actor name/role/facility'
);

-- 7. A break-glass entry appears and is flagged is_break_glass=true.
SELECT ok(
  EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_get_my_access_history(50, 0, NULL)) r
    WHERE (r->>'is_break_glass')::boolean = true
      AND r->>'event_type' = 'break-glass'
  ),
  '(7) CONSENT-04 a break-glass entry appears and is flagged is_break_glass=true'
);

-- 8. A consent-change entry appears typed 'consent change'.
SELECT ok(
  EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_get_my_access_history(50, 0, NULL)) r
    WHERE r->>'event_type' = 'consent change'
      AND r->>'table_name' = 'consents'
  ),
  '(8) CONSENT-04 a consent-change entry appears typed ''consent change'''
);

-- 9. OWNER SCOPE — the audit row about the OTHER patient's record (bc…02) must
--    NOT surface for this owner. We seeded that row with a distinct, older ts
--    ('1 day' ago); assert the projection over the whole (unpaginated) feed
--    contains ZERO receipts at that timestamp. (The owner's OWN patients-row
--    audit rows legitimately DO appear — owner scope excludes only OTHER
--    patients' rows, not the caller's own record-creation events.) The
--    time-window probe is exact: only the other-patient row was seeded at that ts.
SELECT is(
  (SELECT count(*)::int
     FROM jsonb_array_elements(public.api_get_my_access_history(200, 0, NULL)) r
    WHERE (r->>'ts')::timestamptz
            BETWEEN now() - interval '1 day' - interval '1 minute'
                AND now() - interval '1 day' + interval '1 minute'),
  0,
  '(9) CONSENT-04 owner scope — an audit row about ANOTHER patient is absent'
);

-- 10. Enrichment discloses NAME/ROLE/FACILITY only — the projection keys never
--     include a contact/email/phone/PHI field (T-03-25).
SELECT is(
  (SELECT count(*)::int
     FROM jsonb_array_elements(public.api_get_my_access_history(50, 0, NULL)) r,
          jsonb_object_keys(r) k
    WHERE k IN ('email','phone','contact','cnic','value','old_data','new_data')),
  0,
  '(10) CONSENT-04 the receipt discloses no contact/PHI keys (name/role/facility only)'
);

-- 11. The p_type='emergency' filter returns ONLY break-glass rows.
SELECT ok(
  (SELECT bool_and((r->>'is_break_glass')::boolean)
     FROM jsonb_array_elements(public.api_get_my_access_history(50, 0, 'emergency')) r)
  IS NOT DISTINCT FROM true,
  '(11) CONSENT-04 the p_type=''emergency'' filter returns only break-glass rows'
);

-- 12. The p_type='views' filter returns ONLY viewed (non-break-glass) rows.
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_get_my_access_history(50, 0, 'views')) r
    WHERE r->>'event_type' <> 'viewed'
  ),
  '(12) CONSENT-04 the p_type=''views'' filter returns only viewed rows'
);

-- 13. Pagination — LIMIT 1 returns at most one row (the newest by ts DESC).
SELECT ok(
  jsonb_array_length(public.api_get_my_access_history(1, 0, NULL)) <= 1,
  '(13) CONSENT-04 pagination — LIMIT 1 returns at most one receipt'
);

-- 14. A DIFFERENT authenticated user with NO patients row → no_patient_record RAISE.
SELECT set_config('request.jwt.claims',
  '{"sub":"e5000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_my_access_history(50, 0, NULL)$$,
  'P0001', 'no_patient_record',
  '(14) CONSENT-04 a caller with no patients row raises no_patient_record'
);

-- 15. D138: an actor at two facilities. The break-glass row names the facility it recorded, and a
--     view names both facilities rather than whichever membership is oldest.
RESET ROLE;
INSERT INTO public.facilities (id, name) VALUES ('fc000000-0000-0000-0000-000000000002','Zeta Evening Clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role, created_at) VALUES
  ('e5000000-0000-0000-0000-000000000002','fc000000-0000-0000-0000-000000000002','doctor', now() - interval '1 day');
SELECT set_config('request.jwt.claims',
  '{"sub":"e5000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(public.api_get_my_access_history(50, 0, NULL)) r
           WHERE (r->>'is_break_glass')::boolean AND r->>'facility_name' = 'Test City Clinic')
  AND EXISTS (SELECT 1 FROM jsonb_array_elements(public.api_get_my_access_history(50, 0, NULL)) r
           WHERE r->>'event_type' = 'viewed' AND r->>'facility_name' = 'Test City Clinic or Zeta Evening Clinic'),
  '(15) D138 break-glass names its recorded facility; a view names every facility of the actor'
);

SELECT * FROM finish();

ROLLBACK;
