-- Wave 13 integration (migration …0268): cross-track joins between T1, T2 and T5.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(14);

-- ── Fixtures (synthetic) ─────────────────────────────────────────────────────────────────────
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','d2680000-0000-0000-0000-000000000001','authenticated','authenticated','w13i-patient@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2680000-0000-0000-0000-000000000002','authenticated','authenticated','w13i-doctor@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2680000-0000-0000-0000-000000000003','authenticated','authenticated','w13i-otherdoc@example.test');
INSERT INTO public.facilities (id, name, timezone) VALUES
  ('d2680000-0000-0000-0000-000000000011','W13I clinic','Asia/Karachi'),
  ('d2680000-0000-0000-0000-000000000012','W13I other clinic','Asia/Karachi');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('d2680000-0000-0000-0000-000000000002','d2680000-0000-0000-0000-000000000011','doctor'),
  ('d2680000-0000-0000-0000-000000000003','d2680000-0000-0000-0000-000000000012','doctor');
INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('d2680000-0000-0000-0000-000000000021','d2680000-0000-0000-0000-000000000002','Noor','Synthetic'),
  ('d2680000-0000-0000-0000-000000000022','d2680000-0000-0000-0000-000000000003','Omar','Synthetic');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, birth_date, gender) VALUES
  ('d2680000-0000-0000-0000-000000000031','d2680000-0000-0000-0000-000000000001',authz.issue_app_id(),'Zara','Synthetic','1992-04-04','female');
INSERT INTO public.appointments (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone) VALUES
  ('d2680000-0000-0000-0000-000000000041','d2680000-0000-0000-0000-000000000031','d2680000-0000-0000-0000-000000000011',
   'd2680000-0000-0000-0000-000000000021','booked', now() + interval '2 hours', now() + interval '150 minutes','Asia/Karachi'),
  ('d2680000-0000-0000-0000-000000000042','d2680000-0000-0000-0000-000000000031','d2680000-0000-0000-0000-000000000012',
   'd2680000-0000-0000-0000-000000000022','booked', now() + interval '3 days', now() + interval '3 days 30 minutes','Asia/Karachi');
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('d2680000-0000-0000-0000-000000000051','d2680000-0000-0000-0000-000000000031','d2680000-0000-0000-0000-000000000011',
        'in-progress','AMB', now(), 'd2680000-0000-0000-0000-000000000002');
-- Three finished navigator sessions: shared here, shared with the other clinic, not shared.
INSERT INTO authz.symptom_navigation_sessions
  (id, user_id, patient_id, locale, status, red_flag_gate_result, category_key, care_setting, answers, urgency,
   specialty_codes, reason_plain_cipher, shared_with_appointment_id, shared_at, finalized_at) VALUES
  ('d2680000-0000-0000-0000-000000000061','d2680000-0000-0000-0000-000000000001','d2680000-0000-0000-0000-000000000031','en',
   'finalized','clear','general_illness','doctor','{"duration":"days_1_3","fever":"yes"}','soon_within_week',
   ARRAY['family-medicine'], '\x00'::bytea, 'd2680000-0000-0000-0000-000000000041', now(), now()),
  ('d2680000-0000-0000-0000-000000000062','d2680000-0000-0000-0000-000000000001','d2680000-0000-0000-0000-000000000031','en',
   'finalized','clear','heart_bp','doctor','{}','routine',
   ARRAY['medicine'], NULL, 'd2680000-0000-0000-0000-000000000042', now(), now()),
  ('d2680000-0000-0000-0000-000000000063','d2680000-0000-0000-0000-000000000001','d2680000-0000-0000-0000-000000000031','en',
   'finalized','clear','heart_bp','doctor','{}','routine',
   ARRAY['medicine'], NULL, NULL, NULL, now());

CREATE FUNCTION pg_temp.as_user(p uuid) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
$$;

-- ── 1. Structure ─────────────────────────────────────────────────────────────────────────────
SELECT ok((SELECT prosrc !~ 'to_regclass|EXECUTE' AND prosrc ~ 'authz\.patient_onboarding_state'
           FROM pg_proc WHERE oid = 'public.api_list_deferred_intakes(uuid, text, int)'::regprocedure),
          'the deferred-intake list reads the T1 onboarding table directly, with no dynamic SQL');
SELECT ok(NOT has_function_privilege('anon', 'public.api_list_shared_symptom_summaries(uuid, uuid)', 'EXECUTE')
      AND has_function_privilege('authenticated', 'public.api_list_shared_symptom_summaries(uuid, uuid)', 'EXECUTE'),
          'shared symptom summaries are for signed-in staff only');
SELECT lives_ok($$SELECT authz.rate_limit_coverage_gate()$$, 'the new read calls authz.rate_limit (G-18)');
SELECT is((SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'public' AND p.proname LIKE 'api\_%' AND p.provolatile <> 'v'
             AND p.prosrc ~ 'authz\.rate_limit|INSERT INTO|UPDATE '), 0,
          'no STABLE or IMMUTABLE api_* function writes (PostgREST runs those read-only)');
SELECT is((SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'public' AND p.proname LIKE 'api\_%'
             AND p.prosrc ~* 'delete\s+from\s+[a-z_.]+\s*;'), 0,
          'no api_* function runs a DELETE with no WHERE (pg-safeupdate refuses it over PostgREST)');

-- ── 2. Clinician read of shared symptom summaries ────────────────────────────────────────────
SELECT pg_temp.as_user('d2680000-0000-0000-0000-000000000002');
SET LOCAL ROLE authenticated;
SELECT is(jsonb_array_length(public.api_list_shared_symptom_summaries('d2680000-0000-0000-0000-000000000031',
            'd2680000-0000-0000-0000-000000000011')->'items'), 1,
          'the treating doctor sees exactly the summary shared with a visit at their clinic');
SELECT is((public.api_list_shared_symptom_summaries('d2680000-0000-0000-0000-000000000031',
            'd2680000-0000-0000-0000-000000000011')->'items'->0->>'session_id'), 'd2680000-0000-0000-0000-000000000061',
          'it is the session shared with this clinic''s appointment');
SELECT is((public.api_list_shared_symptom_summaries('d2680000-0000-0000-0000-000000000031',
            'd2680000-0000-0000-0000-000000000011')->'items'->0->>'urgency'), 'soon_within_week',
          'urgency comes through');
SELECT ok(NOT ((public.api_list_shared_symptom_summaries('d2680000-0000-0000-0000-000000000031',
            'd2680000-0000-0000-0000-000000000011')->'items'->0) ?| ARRAY['reason_plain_cipher','reason','input_hash','model']),
          'no model text or hashes leave the database');
SELECT is((public.api_list_shared_symptom_summaries('d2680000-0000-0000-0000-000000000031',
            'd2680000-0000-0000-0000-000000000011')->'items'->0->>'review_status'), 'patient_reported',
          'the summary is labelled patient-reported');
SELECT throws_ok($$ SELECT public.api_list_shared_symptom_summaries('d2680000-0000-0000-0000-000000000031',
            'd2680000-0000-0000-0000-000000000012') $$, 'P0001', 'not_authorized',
          'a doctor cannot read through a clinic they do not belong to');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM authz.audit_log WHERE action = 'READ' AND table_name = 'symptom_navigation_sessions'
                    AND new_data->>'patient_id' = 'd2680000-0000-0000-0000-000000000031'),
          'each read is audited');

SELECT pg_temp.as_user('d2680000-0000-0000-0000-000000000003');
SET LOCAL ROLE authenticated;
SELECT is((SELECT array_agg(i->>'session_id') FROM jsonb_array_elements(public.api_list_shared_symptom_summaries(
            'd2680000-0000-0000-0000-000000000031','d2680000-0000-0000-0000-000000000012')->'items') i),
          ARRAY['d2680000-0000-0000-0000-000000000062'],
          'the other clinic, where the patient is booked, sees only the summary shared with its own visit');

SELECT pg_temp.as_user('d2680000-0000-0000-0000-000000000001');
SELECT throws_ok($$ SELECT public.api_list_shared_symptom_summaries('d2680000-0000-0000-0000-000000000031',
            'd2680000-0000-0000-0000-000000000011') $$, 'P0001', 'not_authorized',
          'the patient uses their own pages, not the clinician read');

SELECT * FROM finish();
ROLLBACK;
