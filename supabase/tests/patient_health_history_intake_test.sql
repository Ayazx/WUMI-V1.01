-- Wave 13 · Track 2 — patient health-history intake and clinician reconciliation (migration …262).
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(89);

-- ── Fixtures (synthetic) ─────────────────────────────────────────────────────────────────────
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','d2620000-0000-0000-0000-000000000001','authenticated','authenticated','t2-patient@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2620000-0000-0000-0000-000000000002','authenticated','authenticated','t2-doctor@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2620000-0000-0000-0000-000000000003','authenticated','authenticated','t2-desk@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2620000-0000-0000-0000-000000000004','authenticated','authenticated','t2-guardian@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2620000-0000-0000-0000-000000000005','authenticated','authenticated','t2-stranger@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2620000-0000-0000-0000-000000000006','authenticated','authenticated','t2-otherdesk@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2620000-0000-0000-0000-000000000007','authenticated','authenticated','t2-vaulted@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2620000-0000-0000-0000-000000000008','authenticated','authenticated','t2-labtech@example.test');

INSERT INTO public.facilities (id, name, timezone) VALUES
  ('d2620000-0000-0000-0000-000000000011','T2 intake clinic','Asia/Karachi'),
  ('d2620000-0000-0000-0000-000000000012','T2 other clinic','Asia/Karachi');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('d2620000-0000-0000-0000-000000000002','d2620000-0000-0000-0000-000000000011','doctor'),
  ('d2620000-0000-0000-0000-000000000003','d2620000-0000-0000-0000-000000000011','clinic_admin'),
  ('d2620000-0000-0000-0000-000000000006','d2620000-0000-0000-0000-000000000012','clinic_admin'),
  ('d2620000-0000-0000-0000-000000000008','d2620000-0000-0000-0000-000000000011','lab_technician');
INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('d2620000-0000-0000-0000-000000000021','d2620000-0000-0000-0000-000000000002','Sana','Reviewer');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, birth_date, gender) VALUES
  ('d2620000-0000-0000-0000-000000000031','d2620000-0000-0000-0000-000000000001',authz.issue_app_id(),'Ayesha','Synthetic','1990-05-01','female'),
  ('d2620000-0000-0000-0000-000000000032',NULL,authz.issue_app_id(),'Bilal','Dependant','2018-02-10','male'),
  ('d2620000-0000-0000-0000-000000000033','d2620000-0000-0000-0000-000000000007',authz.issue_app_id(),'Hina','Vaulted','1988-03-03','female'),
  ('d2620000-0000-0000-0000-000000000034',NULL,authz.issue_app_id(),'NoBirth','Synthetic',NULL,NULL);
INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status) VALUES
  ('d2620000-0000-0000-0000-000000000032','d2620000-0000-0000-0000-000000000004','parent','active'),
  ('d2620000-0000-0000-0000-000000000034','d2620000-0000-0000-0000-000000000004','parent','active');
INSERT INTO public.vault_pin (user_id, pin_hash) VALUES ('d2620000-0000-0000-0000-000000000007', 'synthetic-hash');
-- Patient 31 is booked at clinic 11 today (deferred-intake scope).
INSERT INTO public.appointments (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES ('d2620000-0000-0000-0000-000000000041','d2620000-0000-0000-0000-000000000031','d2620000-0000-0000-0000-000000000011',
        'd2620000-0000-0000-0000-000000000021','booked', now() + interval '2 hours', now() + interval '150 minutes','Asia/Karachi');
-- The doctor is treating patient 31 (has_patient_access via an open visit).
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('d2620000-0000-0000-0000-000000000051','d2620000-0000-0000-0000-000000000031','d2620000-0000-0000-0000-000000000011',
        'in-progress','AMB', now(), 'd2620000-0000-0000-0000-000000000002');
-- A clinician-asserted allergy the patient must never be able to change.
INSERT INTO public.allergy_intolerances (id, patient_id, code_display, asserter, verification_status, clinical_status)
VALUES ('d2620000-0000-0000-0000-000000000061','d2620000-0000-0000-0000-000000000031','Sulfa','practitioner','confirmed','active');

CREATE FUNCTION pg_temp.as_user(p uuid) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
$$;
CREATE FUNCTION pg_temp.save(p_patient uuid, p_section text, p_payload jsonb, p_version int, p_req uuid DEFAULT gen_random_uuid())
RETURNS jsonb LANGUAGE sql AS $$ SELECT public.api_save_intake_section(p_patient, p_section, p_payload, p_version, p_req) $$;
CREATE FUNCTION pg_temp.ver(p_patient uuid, p_section text) RETURNS int LANGUAGE sql AS $$
  SELECT COALESCE((SELECT s->>'version' FROM jsonb_array_elements((public.api_get_my_intake(p_patient))->'sections') s
                   WHERE s->>'key' = p_section)::int, 0) $$;

-- ── 1. Structure: RLS forced, audit triggers, no client write grants (H-5) ───────────────────
SELECT ok((SELECT bool_and(c.relrowsecurity AND c.relforcerowsecurity) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE (n.nspname, c.relname) IN (('public','medication_statements'),('public','procedures'),('public','family_member_history'),
             ('public','social_history_entries'),('public','reproductive_history_entries'),('public','patient_access_needs'),
             ('public','patient_intake_submissions'),('authz','patient_intake_progress'),('authz','intake_requests'))
           HAVING count(*) = 9), 'every new table has RLS enabled and forced');
SELECT is((SELECT count(DISTINCT c.relname)::int FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
           WHERE t.tgfoid = 'authz.audit_row()'::regprocedure AND c.relname IN ('medication_statements','procedures',
             'family_member_history','social_history_entries','reproductive_history_entries','patient_access_needs',
             'patient_intake_submissions','patient_intake_progress','intake_requests')), 9, 'every new table has the audit trigger');
SELECT ok(NOT has_table_privilege('authenticated', 'public.medication_statements', 'INSERT')
          AND NOT has_table_privilege('authenticated', 'public.procedures', 'UPDATE')
          AND NOT has_table_privilege('authenticated', 'public.family_member_history', 'DELETE')
          AND NOT has_table_privilege('authenticated', 'public.social_history_entries', 'INSERT')
          AND NOT has_table_privilege('authenticated', 'public.reproductive_history_entries', 'INSERT')
          AND NOT has_table_privilege('authenticated', 'public.patient_access_needs', 'INSERT')
          AND NOT has_table_privilege('authenticated', 'public.patient_intake_submissions', 'INSERT'),
          'clients have no direct write grant on any new table (RPC-only writes)');
SELECT ok(NOT has_table_privilege('anon', 'public.medication_statements', 'SELECT')
          AND NOT has_table_privilege('authenticated', 'authz.patient_intake_progress', 'SELECT'), 'anon reads nothing; progress is RPC-only');
SELECT ok((SELECT bool_and(p.prosecdef AND p.proconfig @> ARRAY['search_path=""'] AND NOT has_function_privilege('anon', p.oid, 'EXECUTE'))
           FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('api_get_my_intake','api_get_patient_intake',
             'api_save_intake_section','api_set_intake_section_status','api_submit_intake','api_reconcile_reported_fact',
             'api_list_patient_reported_history','api_list_deferred_intakes')), 'RPCs are SECURITY DEFINER, empty search_path, not anon');
SELECT lives_ok($$ SELECT authz.rate_limit_coverage_gate() $$, 'rate_limit_coverage_gate passes with the new RPCs');
SELECT is((SELECT count(*)::int FROM public.social_history_entries WHERE loinc_code IS NOT NULL), 0, 'no LOINC code is stored (unverified, H-4)');
SELECT throws_ok($$ INSERT INTO public.patient_immunizations (patient_id, vaccine_code, vaccine_name, administered_on, asserter)
                    VALUES ('d2620000-0000-0000-0000-000000000031','X','X','2020-01-01','practitioner') $$,
                 '23514', NULL, 'a clinic immunization still needs a facility and recorder');

-- ── 2. Patient self-intake ───────────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT pg_temp.as_user('d2620000-0000-0000-0000-000000000001');

SELECT is((pg_temp.save(NULL, 'allergies', '{"answers":{"status":"has_items"},"items":[
   {"display":"Penicillin","category":"medication","reaction":"rash","severity":"severe","note":"As a child"}]}', 0,
   'd2620000-0000-0000-0000-0000000000a1'))->>'version', '1', 'patient saves allergies (version 1)');
SELECT is((SELECT asserter || '/' || verification_status FROM public.allergy_intolerances
           WHERE patient_id = 'd2620000-0000-0000-0000-000000000031' AND code_display = 'Penicillin'),
          'patient/unconfirmed', 'saved allergy is asserter=patient, unconfirmed (H-2)');
SELECT is((pg_temp.save(NULL, 'allergies', '{"answers":{"status":"has_items"},"items":[
   {"display":"Penicillin","category":"medication"}]}', 0, 'd2620000-0000-0000-0000-0000000000a1'))->>'version', '1',
   'replaying the same request id returns the first answer');
SELECT is((SELECT count(*)::int FROM public.allergy_intolerances WHERE patient_id = 'd2620000-0000-0000-0000-000000000031'
           AND asserter = 'patient'), 1, 'the replay wrote nothing');
SELECT throws_ok($$ SELECT pg_temp.save(NULL, 'allergies', '{"answers":{"status":"none_known"}}', 0) $$,
                 'P0001', 'version_conflict', 'a stale base version is refused');
SELECT throws_ok($$ SELECT public.api_set_intake_section_status(NULL, 'allergies', 'skipped', 'd2620000-0000-0000-0000-0000000000a1') $$,
                 'P0001', 'idempotency_conflict', 'a request id reused for another RPC is refused');
SELECT throws_ok($$ SELECT pg_temp.save(NULL, 'blood_type', '{}', 0) $$, 'P0001', 'invalid_section', 'unknown section refused');
SELECT throws_ok($$ SELECT pg_temp.save(NULL, 'review', '{}', 0) $$, 'P0001', 'invalid_section', 'review is not saved as a section');
SELECT throws_ok($$ SELECT pg_temp.save(NULL, 'medications', '{"answers":{"status":"has_items"},"items":[{"display":"X","frequency":"hourly"}]}', 0) $$,
                 'P0001', 'invalid_section_payload', 'an enum outside the schema is refused');
DO $$ BEGIN
  PERFORM pg_temp.save(NULL, 'medications', '{"answers":{"status":"has_items"},"items":[{"display":"X","frequency":"hourly"}]}', 0);
EXCEPTION WHEN others THEN
  DECLARE d text; BEGIN GET STACKED DIAGNOSTICS d = PG_EXCEPTION_DETAIL; PERFORM set_config('t2.detail', d, true); END;
END $$;
SELECT is(current_setting('t2.detail'), 'items[0].frequency', 'the refusal names the key path');
SELECT throws_ok($$ SELECT pg_temp.save(NULL, 'medications', '{"answers":{"status":"has_items"},"items":[{"frequency":"once_daily"}]}', 0) $$,
                 'P0001', 'uncoded_entry_requires_description', 'an uncoded medicine needs a description');
SELECT throws_ok($$ SELECT pg_temp.save(NULL, 'conditions', '{"answers":{"status":"has_items"},"items":[
                    {"code_system":"http://hl7.org/fhir/sid/icd-10","code_code":"ZZZ.99","display":"Made up"}]}', 0) $$,
                 'P0001', 'invalid_section_payload', 'a code that is not in public.codes is refused (FK)');
SELECT throws_ok($$ SELECT pg_temp.save(NULL, 'allergies', '{"answers":{"status":"none_known"},"items":[{"display":"Dust","category":"environment"}]}', 1) $$,
                 'P0001', 'invalid_section_payload', 'items with a "none known" answer are refused');
SELECT throws_ok($$ SELECT pg_temp.save(NULL, 'allergies', '{"answers":{"status":"has_items"},"extra":1}', 1) $$,
                 'P0001', 'invalid_section_payload', 'unknown top-level keys are refused');

SELECT lives_ok($$ SELECT pg_temp.save(NULL, 'medications', '{"answers":{"status":"has_items","ramadan_fasting_intent":"yes"},"items":[
   {"code_system":"urn:wumi:formulary","code_code":"AMLO-5","display":"Amlodipine 5mg tablet","frequency":"once_daily","prescribed_by":"doctor"},
   {"display":"Desi herbal tonic","frequency":"as_needed","note":"From hakeem"}]}', 0) $$, 'coded and uncoded medicines save');
SELECT is((SELECT count(*)::int FROM public.medication_statements WHERE patient_id = 'd2620000-0000-0000-0000-000000000031' AND code_code IS NULL),
          1, 'the uncoded medicine is stored without a code (flagged for clinician coding)');
SELECT ok((SELECT note_cipher IS NOT NULL AND position('hakeem' IN encode(note_cipher, 'escape')) = 0 FROM public.medication_statements
           WHERE display_name = 'Desi herbal tonic'), 'free-text note is encrypted at rest');
SELECT lives_ok($$ SELECT pg_temp.save(NULL, 'conditions', '{"answers":{"status":"has_items","hepatitis_exposures":["barber_shaving","shared_toothbrush_or_miswak"],"tb_household_contact_2y":"no"},"items":[
   {"condition_key":"diabetes","display":"Diabetes","clinical_status":"active","onset_year":2015,"controlled":"yes"},
   {"condition_key":"tuberculosis","display":"TB","clinical_status":"resolved","treatment_completed":"yes"},
   {"code_system":"http://hl7.org/fhir/sid/icd-10","code_code":"I10","display":"Essential (primary) hypertension"}]}', 0) $$,
   'conditions save with checklist, code search and Pakistan-specific answers');
SELECT is((SELECT count(*)::int FROM public.conditions WHERE patient_id = 'd2620000-0000-0000-0000-000000000031'
           AND asserter = 'patient' AND fhir_extensions->>'source' = 'intake'), 3, 'three patient conditions stored');
SELECT lives_ok($$ SELECT pg_temp.save(NULL, 'procedures', '{"answers":{"status":"has_items"},"items":[
   {"kind":"surgery","display":"Appendix removed","year":2010,"facility_name":"Synthetic General","complications":"none"}]}', 0) $$, 'surgery saves');
SELECT lives_ok($$ SELECT pg_temp.save(NULL, 'hospital_stays', '{"answers":{"status":"has_items"},"items":[{"display":"Dengue","year":2019}]}', 0) $$,
   'hospital stay saves');
SELECT is((SELECT string_agg(category, ',' ORDER BY category) FROM public.procedures WHERE patient_id = 'd2620000-0000-0000-0000-000000000031'),
          'hospital_admission,surgery', 'hospital stays reuse procedures (category hospital_admission)');
SELECT lives_ok($$ SELECT pg_temp.save(NULL, 'family_history', '{"answers":{"status":"has_items","parents_related":"first_cousin"},"items":[
   {"relationship":"father","condition_key":"diabetes","display":"Diabetes","onset_age":45,"deceased":"no"},
   {"relationship":"brother","condition_key":"thalassaemia_trait","display":"Thalassaemia trait"}]}', 0) $$, 'family history with consanguinity saves');
SELECT lives_ok($$ SELECT pg_temp.save(NULL, 'lifestyle', '{"items":[
   {"item_key":"smokeless_tobacco","answer":"current","products":["naswar","chhalia_areca"],"frequency":"daily"},
   {"item_key":"alcohol","answer":"prefer_not_to_say"},
   {"item_key":"sleep","answer":"unknown"}]}', 0) $$, 'lifestyle saves with smokeless tobacco products');
SELECT is((SELECT answer FROM public.social_history_entries WHERE patient_id = 'd2620000-0000-0000-0000-000000000031' AND item_key = 'alcohol'),
          'prefer_not_to_say', '"prefer not to say" is stored as itself');
SELECT is((SELECT answer FROM public.social_history_entries WHERE patient_id = 'd2620000-0000-0000-0000-000000000031' AND item_key = 'sleep'),
          'unknown', '"I don''t know" is stored as itself, distinct from never');
SELECT throws_ok($$ SELECT pg_temp.save(NULL, 'lifestyle', '{"items":[{"item_key":"alcohol","answer":"current","products":["naswar"]}]}', 1) $$,
                 'P0001', 'invalid_section_payload', 'a detail field from another item is refused');
SELECT lives_ok($$ SELECT pg_temp.save(NULL, 'vaccinations', '{"answers":{"status":"has_items","hbv_doses":"3_or_more"},"items":[
   {"vaccine_key":"hepatitis_b","dose_number":3,"date_precision":"unknown"},
   {"vaccine_key":"covid_19","dose_number":2,"date_precision":"year","year":2021}]}', 0) $$, 'reported vaccines save, date unknown allowed');
SELECT is((SELECT count(*)::int FROM public.patient_immunizations WHERE patient_id = 'd2620000-0000-0000-0000-000000000031'
           AND asserter = 'patient' AND facility_id IS NULL AND vaccine_code = 'uncoded'), 2,
          'patient vaccines have no facility and no invented vaccine code');
SELECT lives_ok($$ SELECT pg_temp.save(NULL, 'emergency_contact', '{"answers":{"name":"Imran Synthetic","phone":"+92 300 0000000","relation":"spouse"}}', 0) $$,
   'emergency contact saves');
SELECT is((SELECT fhir_extensions#>>'{emergency_contact,name}' FROM public.patients WHERE id = 'd2620000-0000-0000-0000-000000000031'),
          'Imran Synthetic', 'emergency contact reuses patients.fhir_extensions (same as api_update_emergency_contact)');
SELECT lives_ok($$ SELECT pg_temp.save(NULL, 'womens_health', '{"answers":{"applicable":"yes"},"items":[
   {"item_key":"pregnancy_status","status":"prefer_not_to_say"},{"item_key":"gravida","status":"answered","value_int":2}]}', 0) $$,
   'women''s health saves');
SELECT is((SELECT count(*)::int FROM public.vault_items WHERE patient_id = 'd2620000-0000-0000-0000-000000000031'), 0,
          'without a Vault PIN, answers are not vaulted (the patient could not open them)');
SELECT is(public.api_set_intake_section_status(NULL, 'documents', 'skipped', gen_random_uuid())->>'status', 'skipped', 'a section can be skipped');
SELECT throws_ok($$ SELECT public.api_set_intake_section_status(NULL, 'documents', 'completed', gen_random_uuid()) $$,
                 'P0001', 'invalid_status', 'only skipped or declined via the status RPC');

-- Editing: dropping an item removes the patient's own unconfirmed row.
SELECT lives_ok($$ SELECT pg_temp.save(NULL, 'hospital_stays', '{"answers":{"status":"none"}}', pg_temp.ver(NULL, 'hospital_stays')) $$,
   'saving "none" for hospital stays');
SELECT is((SELECT count(*)::int FROM public.procedures WHERE category = 'hospital_admission' AND patient_id = 'd2620000-0000-0000-0000-000000000031'),
          0, 'the dropped hospital stay is removed');

-- PAT-05 on every table, and the H-2 guard.
SELECT throws_ok($$ INSERT INTO public.medication_statements (patient_id, display_name, frequency, asserter)
                    VALUES ('d2620000-0000-0000-0000-000000000031','X','unknown','patient') $$, '42501', NULL,
                 'a patient cannot insert into medication_statements directly');
SELECT throws_ok($$ UPDATE public.allergy_intolerances SET verification_status = 'confirmed'
                    WHERE patient_id = 'd2620000-0000-0000-0000-000000000031' AND asserter = 'patient' $$, 'P0001', 'not_authorized',
                 'a patient cannot mark their own reported allergy confirmed');
UPDATE public.allergy_intolerances SET code_display = 'Changed' WHERE id = 'd2620000-0000-0000-0000-000000000061';
SELECT is((SELECT code_display FROM public.allergy_intolerances WHERE id = 'd2620000-0000-0000-0000-000000000061'), 'Sulfa',
          'a patient cannot edit a clinician-asserted allergy (PAT-05)');
SELECT ok((SELECT count(*) = 0 FROM jsonb_array_elements((public.api_get_my_intake())->'sections') s,
           jsonb_array_elements(s#>'{payload,items}') i WHERE i->>'id' = 'd2620000-0000-0000-0000-000000000061'),
          'clinician rows never appear as editable intake items');
SELECT throws_ok(format($$ SELECT pg_temp.save(NULL, 'allergies', '{"answers":{"status":"has_items"},"items":[{"id":"%s","display":"X","category":"other"}]}', %s) $$,
                 'd2620000-0000-0000-0000-000000000061', pg_temp.ver(NULL, 'allergies')),
                 'P0001', 'invalid_section_payload', 'sending a clinician row id in a save is refused');
SELECT is(jsonb_array_length((SELECT s->'payload'->'items' FROM jsonb_array_elements((public.api_get_my_intake())->'sections') s
           WHERE s->>'key' = 'medications')), 2, 'resume: saved medicines come back in the payload');
SELECT is((SELECT i->>'note' FROM jsonb_array_elements((public.api_get_my_intake())->'sections') s, jsonb_array_elements(s#>'{payload,items}') i
           WHERE s->>'key' = 'medications' AND i->>'display' = 'Desi herbal tonic'), 'From hakeem', 'the owner reads their decrypted note');
SELECT throws_ok($$ SELECT public.api_get_my_intake('d2620000-0000-0000-0000-000000000032') $$, 'P0001', 'not_authorized',
                 'a patient cannot read someone else''s intake');
SELECT throws_ok($$ SELECT public.api_submit_intake(NULL, 'proxy', true, gen_random_uuid()) $$, 'P0001', 'invalid_mode',
                 'the submitted mode must match who the caller is');
SELECT is((public.api_submit_intake(NULL, 'self', false, gen_random_uuid()))->>'sections_completed', '10', 'self intake submits');
SELECT ok((SELECT section_summary::text !~ 'Penicillin|hakeem|Imran' FROM public.patient_intake_submissions
           WHERE patient_id = 'd2620000-0000-0000-0000-000000000031'), 'the submission summary holds no free text');

-- ── 3. Vault: a patient with a PIN gets sensitive answers protected by default ────────────────
SELECT pg_temp.as_user('d2620000-0000-0000-0000-000000000007');
SELECT lives_ok($$ SELECT pg_temp.save(NULL, 'womens_health', '{"answers":{"applicable":"yes"},"items":[{"item_key":"pregnancy_status","status":"answered","value_code":"pregnant"}]}', 0) $$,
   'vault-PIN patient saves women''s health');
SELECT is((SELECT count(*)::int FROM public.vault_items WHERE patient_id = 'd2620000-0000-0000-0000-000000000033'
           AND resource_type = 'reproductive_history'), 1, 'the answer is added to the Vault');
SELECT is((SELECT count(*)::int FROM public.reproductive_history_entries WHERE patient_id = 'd2620000-0000-0000-0000-000000000033'), 0,
          'a vaulted answer is hidden by RLS until the Vault is unlocked');
SELECT ok((SELECT (s->'locked_items'->0->>'protected')::boolean FROM jsonb_array_elements((public.api_get_my_intake())->'sections') s
           WHERE s->>'key' = 'womens_health'), 'the intake read shows it as protected with no content');

-- ── 4. Proxy (…0220) ──────────────────────────────────────────────────────────────────────────
SELECT pg_temp.as_user('d2620000-0000-0000-0000-000000000004');
SELECT lives_ok($$ SELECT pg_temp.save('d2620000-0000-0000-0000-000000000032', 'vaccinations',
   '{"answers":{"status":"has_items"},"items":[{"vaccine_key":"bcg","date_precision":"unknown"}]}', 0) $$, 'an active proxy fills a dependant''s intake');
SELECT is(public.api_get_my_intake('d2620000-0000-0000-0000-000000000032')->>'acting_as', 'proxy', 'the read says the caller acts as proxy');
SELECT throws_ok($$ SELECT public.api_submit_intake('d2620000-0000-0000-0000-000000000034', 'proxy', true, gen_random_uuid()) $$,
                 'P0001', 'minimum_identity_required', 'submit needs name, date of birth and sex');
SELECT pg_temp.as_user('d2620000-0000-0000-0000-000000000005');
SELECT throws_ok($$ SELECT pg_temp.save('d2620000-0000-0000-0000-000000000032', 'vaccinations', '{"answers":{"status":"none"}}', 1) $$,
                 'P0001', 'not_authorized', 'a stranger cannot write a dependant''s intake');

-- ── 5. Reception: deferred list and staff-assisted intake ─────────────────────────────────────
SELECT pg_temp.as_user('d2620000-0000-0000-0000-000000000003');
SELECT is((SELECT count(*)::int FROM jsonb_array_elements(public.api_list_deferred_intakes('d2620000-0000-0000-0000-000000000011')->'items') i
           WHERE i->>'patient_id' = 'd2620000-0000-0000-0000-000000000031'), 0, 'a submitted intake is not listed as waiting');
RESET ROLE;
DELETE FROM public.patient_intake_submissions WHERE patient_id = 'd2620000-0000-0000-0000-000000000031';
SET LOCAL ROLE authenticated;
-- wave13:integration — the list reads Track 1's onboarding state (…0261, …0268): only "my doctor will help me".
SELECT is((SELECT count(*)::int FROM jsonb_array_elements(public.api_list_deferred_intakes('d2620000-0000-0000-0000-000000000011')->'items') i
           WHERE i->>'patient_id' = 'd2620000-0000-0000-0000-000000000031'), 0,
          'a booked patient who did not ask for help is not listed');
RESET ROLE;
INSERT INTO authz.patient_onboarding_state (user_id, path, status, patient_id)
VALUES ('d2620000-0000-0000-0000-000000000001', 'defer_to_clinician', 'deferred', 'd2620000-0000-0000-0000-000000000031')
ON CONFLICT (user_id) DO UPDATE SET path = EXCLUDED.path, status = EXCLUDED.status, patient_id = EXCLUDED.patient_id;
SET LOCAL ROLE authenticated;
SELECT is((SELECT i->>'appointment_id' FROM jsonb_array_elements(public.api_list_deferred_intakes('d2620000-0000-0000-0000-000000000011')->'items') i
           WHERE i->>'patient_id' = 'd2620000-0000-0000-0000-000000000031'), 'd2620000-0000-0000-0000-000000000041',
          'reception sees the booked patient whose intake is not submitted');
SELECT lives_ok($$ SELECT pg_temp.save('d2620000-0000-0000-0000-000000000031', 'access_needs',
   '{"answers":{"status":"has_items","interpreter_needed":"yes","interpreter_language":"pashto"},"items":[{"need_type":"hearing","preferred_communication":"written"}]}', 0) $$,
   'reception completes a section for a booked patient');
RESET ROLE;
SELECT is((SELECT asserter FROM public.patient_access_needs WHERE patient_id = 'd2620000-0000-0000-0000-000000000031'), 'patient',
          'staff-entered answers stay patient-reported');
SET LOCAL ROLE authenticated;
SELECT ok((public.api_get_patient_intake('d2620000-0000-0000-0000-000000000031','d2620000-0000-0000-0000-000000000011'))->'sections' IS NOT NULL,
          'reception reads the intake for a booked patient');
SELECT throws_ok($$ SELECT public.api_get_my_intake('d2620000-0000-0000-0000-000000000031') $$, 'P0001', 'not_authorized',
                 'staff use the staff read, not the patient read');
SELECT pg_temp.as_user('d2620000-0000-0000-0000-000000000006');
SELECT is(jsonb_array_length(public.api_list_deferred_intakes('d2620000-0000-0000-0000-000000000012')->'items'), 0,
          'another clinic''s desk sees none of these patients');
SELECT throws_ok($$ SELECT public.api_list_deferred_intakes('d2620000-0000-0000-0000-000000000011') $$, 'P0001', 'not_authorized',
                 'a desk cannot list another clinic');
SELECT throws_ok($$ SELECT pg_temp.save('d2620000-0000-0000-0000-000000000031', 'documents', '{}', 0) $$, 'P0001', 'not_authorized',
                 'a desk with no booking link cannot write the intake');
SELECT pg_temp.as_user('d2620000-0000-0000-0000-000000000008');
SELECT throws_ok($$ SELECT public.api_list_deferred_intakes('d2620000-0000-0000-0000-000000000011') $$, 'P0001', 'not_authorized',
                 'a lab technician cannot list deferred intakes');

-- ── 6. Clinician reconciliation ───────────────────────────────────────────────────────────────
SELECT pg_temp.as_user('d2620000-0000-0000-0000-000000000002');
RESET ROLE;
SELECT set_config('t2.allergy', (SELECT id::text FROM public.allergy_intolerances WHERE code_display = 'Penicillin' AND patient_id = 'd2620000-0000-0000-0000-000000000031'), true);
SELECT set_config('t2.allergy_before', (SELECT (to_jsonb(a) - ARRAY['verification_status','reviewed_by','reviewed_at','updated_at'])::text
                                         FROM public.allergy_intolerances a WHERE code_display = 'Penicillin' AND a.patient_id = 'd2620000-0000-0000-0000-000000000031'), true);
SELECT set_config('t2.med', (SELECT id::text FROM public.medication_statements WHERE display_name = 'Desi herbal tonic'), true);
SELECT set_config('t2.vax', (SELECT id::text FROM public.patient_immunizations WHERE intake_item_key = 'hepatitis_b'), true);
SET LOCAL ROLE authenticated;
SELECT ok((public.api_reconcile_reported_fact('allergy_intolerances', current_setting('t2.allergy')::uuid, 'confirm', NULL,
           'd2620000-0000-0000-0000-000000000011', gen_random_uuid()))->>'practitioner_row_id' IS NOT NULL, 'doctor confirms an allergy');
RESET ROLE;
SELECT is((SELECT asserter || '/' || verification_status FROM public.allergy_intolerances WHERE derived_from_reported_id = current_setting('t2.allergy')::uuid),
          'practitioner/confirmed', 'confirm creates a linked practitioner row');
SELECT is((SELECT source_encounter_id FROM public.allergy_intolerances WHERE derived_from_reported_id = current_setting('t2.allergy')::uuid),
          'd2620000-0000-0000-0000-000000000051'::uuid, 'D66: the confirmed copy is tied to the facility''s open visit');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM jsonb_array_elements(public.api_get_clinician_summary('d2620000-0000-0000-0000-000000000031'::uuid,
             NULL, 'TREAT', 'd2620000-0000-0000-0000-000000000011'::uuid)->'summary'->'allergies') x WHERE x->>'code_display' = 'Penicillin'),
          1, 'D66: the chart shows a reconciled allergy once, as the clinician copy');
RESET ROLE;
SELECT is((SELECT (to_jsonb(a) - ARRAY['verification_status','reviewed_by','reviewed_at','updated_at'])::text
           FROM public.allergy_intolerances a WHERE id = current_setting('t2.allergy')::uuid), current_setting('t2.allergy_before'),
          'the patient''s own row is unchanged apart from its review status');
SET LOCAL ROLE authenticated;
SELECT ok((public.api_reconcile_reported_fact('medication_statements', current_setting('t2.med')::uuid, 'confirm',
           '{"code_system":"urn:wumi:formulary","code_code":"PARA-650","display":"Paracetamol 650mg tablet"}',
           'd2620000-0000-0000-0000-000000000011', gen_random_uuid()))->>'practitioner_row_id' IS NOT NULL, 'doctor corrects and codes a medicine');
SELECT throws_ok(format($$ SELECT public.api_reconcile_reported_fact('patient_immunizations', '%s', 'confirm', NULL,
                 'd2620000-0000-0000-0000-000000000011', gen_random_uuid()) $$, current_setting('t2.vax')), 'P0001', 'invalid_argument',
                 'confirming a vaccine with no date needs the date');
SELECT is((public.api_reconcile_reported_fact('patient_immunizations', current_setting('t2.vax')::uuid, 'refute', NULL,
           'd2620000-0000-0000-0000-000000000011', gen_random_uuid()))->>'action', 'refute', 'doctor marks a fact not relevant');
SELECT throws_ok($$ SELECT public.api_reconcile_reported_fact('allergy_intolerances', current_setting('t2.allergy')::uuid, 'refute', NULL,
                 'd2620000-0000-0000-0000-000000000011', gen_random_uuid()) $$, 'P0001', 'version_conflict', 'a reviewed fact cannot be reviewed again');
SELECT throws_ok($$ SELECT public.api_reconcile_reported_fact('allergy_intolerances', 'd2620000-0000-0000-0000-000000000061', 'confirm', NULL,
                 'd2620000-0000-0000-0000-000000000011', gen_random_uuid()) $$, 'P0001', 'not_patient_reported', 'clinician rows are not reconciled');
SELECT throws_ok($$ SELECT public.api_reconcile_reported_fact('patients', gen_random_uuid(), 'confirm', NULL,
                 'd2620000-0000-0000-0000-000000000011', gen_random_uuid()) $$, 'P0001', 'invalid_reconcile_table', 'table allow-list');
SELECT throws_ok($$ SELECT public.api_reconcile_reported_fact('allergy_intolerances', gen_random_uuid(), 'approve', NULL,
                 'd2620000-0000-0000-0000-000000000011', gen_random_uuid()) $$, 'P0001', 'invalid_reconcile_action', 'action allow-list');
SELECT is((SELECT i->>'confirmed_by' FROM jsonb_array_elements(public.api_list_patient_reported_history('d2620000-0000-0000-0000-000000000031',
             'd2620000-0000-0000-0000-000000000011')->'sections') s, jsonb_array_elements(s->'items') i
           WHERE i->>'row_id' = current_setting('t2.allergy')), 'Sana Reviewer', 'the panel shows who confirmed it');
SELECT pg_temp.as_user('d2620000-0000-0000-0000-000000000003');
SELECT throws_ok($$ SELECT public.api_reconcile_reported_fact('medication_statements', gen_random_uuid(), 'refute', NULL,
                 'd2620000-0000-0000-0000-000000000011', gen_random_uuid()) $$, 'P0001', 'not_authorized', 'reception cannot reconcile');

SELECT * FROM finish();
ROLLBACK;
