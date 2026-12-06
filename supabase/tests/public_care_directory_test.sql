-- ════════════════════════════════════════════════════════════════════════════════════════════
-- WAVE 13 · TRACK 4 · public care directory (migration …000264). Contract §3.4.
--
-- What this proves, behaviourally and as the real client roles:
--   • anon sees ONLY published + verified + active listings, through ONLY the allow-listed keys
--     (exact JSON key sets, not "contains");
--   • a suspended, inactive or expired practitioner and a suspended organization drop out on the
--     very next call (no cache, no sweep needed);
--   • the slot read exposes free windows only (no taken flag, no booking or patient fields);
--   • moderation is super-admin + aal2 only, needs a reason to unpublish/reject, needs licence
--     evidence to publish a facility, refuses self-moderation, logs append-only, replays safely;
--   • facility editing is permission-scoped, versioned, and screens PMDC reg. 31 claims;
--   • the flag is fail-closed and the anon rate limit trips.
-- Fixtures need Track 3's tables (practitioner_profiles, practitioner_verification_requests,
-- organizations.kind): present after …000263, or the local stand-in noted in VERIFICATION.md.
-- Transaction-wrapped (BEGIN/ROLLBACK).
-- ════════════════════════════════════════════════════════════════════════════════════════════
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(70);

-- ── Fixtures ────────────────────────────────────────────────────────────────────────────────
INSERT INTO auth.users (instance_id, id, aud, role, email, raw_user_meta_data) VALUES
  ('00000000-0000-0000-0000-000000000000','e4000000-0000-0000-0000-000000000001','authenticated','authenticated','t4_sa@test.wumi','{"display_name":"T4 Super"}'),
  ('00000000-0000-0000-0000-000000000000','e4000000-0000-0000-0000-000000000002','authenticated','authenticated','t4_ca@test.wumi','{"display_name":"T4 Clinic Admin"}'),
  ('00000000-0000-0000-0000-000000000000','e4000000-0000-0000-0000-000000000003','authenticated','authenticated','t4_oa@test.wumi','{"display_name":"T4 Other Admin"}'),
  ('00000000-0000-0000-0000-000000000000','e4000000-0000-0000-0000-000000000011','authenticated','authenticated','t4_d1@test.wumi','{"display_name":"Amna Tariq"}'),
  ('00000000-0000-0000-0000-000000000000','e4000000-0000-0000-0000-000000000012','authenticated','authenticated','t4_d2@test.wumi','{"display_name":"Bilal Khan"}'),
  ('00000000-0000-0000-0000-000000000000','e4000000-0000-0000-0000-000000000013','authenticated','authenticated','t4_d3@test.wumi','{"display_name":"Expired Doc"}'),
  ('00000000-0000-0000-0000-000000000000','e4000000-0000-0000-0000-000000000014','authenticated','authenticated','t4_d4@test.wumi','{"display_name":"Inactive Doc"}'),
  ('00000000-0000-0000-0000-000000000000','e4000000-0000-0000-0000-000000000015','authenticated','authenticated','t4_d5@test.wumi','{"display_name":"Pending Doc"}'),
  ('00000000-0000-0000-0000-000000000000','e4000000-0000-0000-0000-000000000016','authenticated','authenticated','t4_d6@test.wumi','{"display_name":"Unverified Doc"}'),
  ('00000000-0000-0000-0000-000000000000','e4000000-0000-0000-0000-000000000017','authenticated','authenticated','t4_d7@test.wumi','{"display_name":"No Hours Doc"}'),
  ('00000000-0000-0000-0000-000000000000','e4000000-0000-0000-0000-000000000021','authenticated','authenticated','t4_pt@test.wumi','{"display_name":"T4 Patient"}');

UPDATE authz.user_coarse_roles SET role = 'super_admin', status = 'active' WHERE user_id = 'e4000000-0000-0000-0000-000000000001';
UPDATE authz.user_coarse_roles SET role = 'clinic_admin', status = 'active'
 WHERE user_id IN ('e4000000-0000-0000-0000-000000000002','e4000000-0000-0000-0000-000000000003');
UPDATE authz.user_coarse_roles SET role = 'doctor', status = 'active'
 WHERE user_id::text LIKE 'e4000000-0000-0000-0000-00000000001%';

INSERT INTO public.organizations (id, name, legal_registration_no, verification_status, kind) VALUES
  ('a4000000-0000-0000-0000-000000000001','Amna Tariq practice', NULL, 'verified', 'solo_practice'),
  ('a4000000-0000-0000-0000-000000000002','Riverside Health Pvt Ltd', 'SECP-T4-0001', 'verified', 'facility_group'),
  ('a4000000-0000-0000-0000-000000000003','Closed Health Pvt Ltd', 'SECP-T4-0003', 'suspended', 'facility_group');

INSERT INTO public.facilities (id, name, type, status, organization_id, address) VALUES
  ('f4000000-0000-0000-0000-000000000001','Amna Tariq Clinic','clinic','active','a4000000-0000-0000-0000-000000000001','{"area":"Gulberg","city":"Lahore","province":"Punjab"}'),
  ('f4000000-0000-0000-0000-000000000002','Riverside Clinic','clinic','active','a4000000-0000-0000-0000-000000000002','{"area":"DHA","city":"Lahore","province":"Punjab","line1":"12 Main Blvd"}'),
  ('f4000000-0000-0000-0000-000000000003','City Hospital T4','hospital','active',NULL,'{"city":"Karachi"}'),
  ('f4000000-0000-0000-0000-000000000004','Closed Clinic T4','clinic','active','a4000000-0000-0000-0000-000000000003','{"city":"Lahore"}');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('e4000000-0000-0000-0000-000000000001', NULL, 'super_admin'),
  ('e4000000-0000-0000-0000-000000000002','f4000000-0000-0000-0000-000000000002','clinic_admin'),
  ('e4000000-0000-0000-0000-000000000003','f4000000-0000-0000-0000-000000000003','clinic_admin'),
  ('e4000000-0000-0000-0000-000000000011','f4000000-0000-0000-0000-000000000001','doctor'),
  ('e4000000-0000-0000-0000-000000000011','f4000000-0000-0000-0000-000000000002','doctor'),
  ('e4000000-0000-0000-0000-000000000012','f4000000-0000-0000-0000-000000000002','doctor');

INSERT INTO public.practitioners (id, user_id, given_name, family_name, active) VALUES
  ('c4000000-0000-0000-0000-000000000001','e4000000-0000-0000-0000-000000000011','Amna','Tariq', true),
  ('c4000000-0000-0000-0000-000000000002','e4000000-0000-0000-0000-000000000012','Bilal','Khan', true),
  ('c4000000-0000-0000-0000-000000000003','e4000000-0000-0000-0000-000000000013','Expired','Doc', true),
  ('c4000000-0000-0000-0000-000000000004','e4000000-0000-0000-0000-000000000014','Inactive','Doc', true),
  ('c4000000-0000-0000-0000-000000000005','e4000000-0000-0000-0000-000000000015','Pending','Doc', true),
  ('c4000000-0000-0000-0000-000000000006','e4000000-0000-0000-0000-000000000016','Unverified','Doc', true),
  ('c4000000-0000-0000-0000-000000000007','e4000000-0000-0000-0000-000000000017','Nohours','Doc', true);

INSERT INTO public.practitioner_specialties (practitioner_id, specialty_code, is_primary) VALUES
  ('c4000000-0000-0000-0000-000000000001', authz.pmdc_specialty_code('Dermatology'), true),
  ('c4000000-0000-0000-0000-000000000002', authz.pmdc_specialty_code('Orthodontics'), true),
  ('c4000000-0000-0000-0000-000000000003', authz.pmdc_specialty_code('Dermatology'), true),
  ('c4000000-0000-0000-0000-000000000004', authz.pmdc_specialty_code('Dermatology'), true),
  ('c4000000-0000-0000-0000-000000000005', authz.pmdc_specialty_code('Cardiology'), true),
  ('c4000000-0000-0000-0000-000000000007', authz.pmdc_specialty_code('Nephrology'), true);

INSERT INTO authz.practitioner_verification_requests
  (user_id, practitioner_id, facility_id, practice_type, pmdc_registration_no, registration_category, name_on_register,
   cnic_blind_index, specialty_codes, specialty_claims, verified_specialty_codes, status, expires_at, decided_at)
SELECT v.uid::uuid, v.pid::uuid, CASE WHEN v.st = 'submitted' THEN NULL ELSE 'f4000000-0000-0000-0000-000000000002'::uuid END,
       v.pt, v.reg, 'full', v.nm, extensions.digest(v.reg, 'sha256'), ARRAY[v.code], '[]'::jsonb,
       CASE WHEN v.st = 'submitted' THEN '{}'::text[] ELSE ARRAY[v.code] END, v.st, v.exp, v.dec
FROM (VALUES
  ('e4000000-0000-0000-0000-000000000011','c4000000-0000-0000-0000-000000000001','medical','12345-P','Amna Tariq', authz.pmdc_specialty_code('Dermatology'),'approved', current_date + 365, now() - interval '3 days'),
  ('e4000000-0000-0000-0000-000000000012','c4000000-0000-0000-0000-000000000002','dental','6789-D','Bilal Khan', authz.pmdc_specialty_code('Orthodontics'),'approved', current_date + 365, now() - interval '3 days'),
  ('e4000000-0000-0000-0000-000000000013','c4000000-0000-0000-0000-000000000003','medical','11111-P','Expired Doc', authz.pmdc_specialty_code('Dermatology'),'approved', current_date - 2, now() - interval '400 days'),
  ('e4000000-0000-0000-0000-000000000014','c4000000-0000-0000-0000-000000000004','medical','22222-P','Inactive Doc', authz.pmdc_specialty_code('Dermatology'),'approved', current_date + 365, now() - interval '3 days'),
  ('e4000000-0000-0000-0000-000000000015','c4000000-0000-0000-0000-000000000005','medical','33333-P','Pending Doc', authz.pmdc_specialty_code('Cardiology'),'approved', current_date + 365, now() - interval '3 days'),
  ('e4000000-0000-0000-0000-000000000016','c4000000-0000-0000-0000-000000000006','medical','44444-P','Unverified Doc', authz.pmdc_specialty_code('Cardiology'),'submitted', NULL::date, NULL::timestamptz),
  ('e4000000-0000-0000-0000-000000000017','c4000000-0000-0000-0000-000000000007','medical','55555-P','Nohours Doc', authz.pmdc_specialty_code('Nephrology'),'approved', current_date + 365, now() - interval '3 days')
) AS v(uid, pid, pt, reg, nm, code, st, exp, dec);

INSERT INTO public.practitioner_profiles (practitioner_id, slug, display_name, title, gender, photo_path, bio, languages,
                                          years_in_practice, qualifications, consultation_modes, fee_minor, fee_currency,
                                          show_fee, fee_hidden_reason, publish_status, published_at) VALUES
  ('c4000000-0000-0000-0000-000000000001','dr-amna-tariq','Amna Tariq','Dr.','female',
   'practitioners/c4000000-0000-0000-0000-000000000001/0b6f8e2a-3c1d-4e5f-9a8b-7c6d5e4f3a2b.webp',
   'Skin and hair care.', '{English,Urdu}', 9, '[{"degree":"FCPS Dermatology","institution":"CPSP","year":2018}]',
   '{in_person,video}', 200000, 'PKR', NULL, NULL, 'published', now()),
  ('c4000000-0000-0000-0000-000000000002','dr-bilal-khan','Bilal Khan','Dr.','male', NULL, NULL, '{Urdu,Punjabi}', 6, '[]',
   '{in_person}', 150000, 'PKR', false, 'Fee varies by treatment', 'published', now()),
  ('c4000000-0000-0000-0000-000000000003','dr-expired-doc','Expired Doc','Dr.','male', NULL, NULL, '{}', 1, '[]', '{in_person}', NULL, 'PKR', NULL, NULL, 'published', now()),
  ('c4000000-0000-0000-0000-000000000004','dr-inactive-doc','Inactive Doc','Dr.','male', NULL, NULL, '{}', 1, '[]', '{in_person}', NULL, 'PKR', NULL, NULL, 'published', now()),
  ('c4000000-0000-0000-0000-000000000005','dr-pending-doc','Pending Doc','Dr.','female', NULL, NULL, '{}', 1, '[]', '{in_person}', NULL, 'PKR', NULL, NULL, 'pending_review', NULL),
  ('c4000000-0000-0000-0000-000000000006','dr-unverified-doc','Unverified Doc','Dr.','male', NULL, NULL, '{}', 1, '[]', '{in_person}', NULL, 'PKR', NULL, NULL, 'pending_review', NULL),
  ('c4000000-0000-0000-0000-000000000007','dr-nohours-doc','Nohours Doc','Dr.','male', NULL, NULL, '{}', 2, '[]', '{in_person}', NULL, 'PKR', NULL, NULL, 'published', now());

-- Hours every day; Amna works mornings at her solo clinic and afternoons at Riverside.
INSERT INTO public.practitioner_availability
  (practitioner_id, organization_id, weekday, starts_at_local, ends_at_local, slot_minutes, effective_from, active)
SELECT p.pid::uuid, p.fid::uuid, wd::smallint, p.st, p.en, 30, date '2020-01-01', true
FROM generate_series(0, 6) wd,
     (VALUES ('c4000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000001', time '06:00', time '12:00'),
             ('c4000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000002', time '13:00', time '23:30'),
             ('c4000000-0000-0000-0000-000000000002','f4000000-0000-0000-0000-000000000002', time '06:00', time '23:30'),
             ('c4000000-0000-0000-0000-000000000003','f4000000-0000-0000-0000-000000000002', time '06:00', time '12:00'),
             ('c4000000-0000-0000-0000-000000000004','f4000000-0000-0000-0000-000000000002', time '06:00', time '12:00'),
             ('c4000000-0000-0000-0000-000000000005','f4000000-0000-0000-0000-000000000002', time '06:00', time '12:00')) AS p(pid, fid, st, en);

-- Suspended after their hours were set (Track 3 refuses new active hours for an inactive practitioner).
UPDATE public.practitioners SET active = false WHERE id = 'c4000000-0000-0000-0000-000000000004';

INSERT INTO public.facility_public_profiles (facility_id, slug, description, services, hours, publish_status, published_at) VALUES
  ('f4000000-0000-0000-0000-000000000002','riverside-clinic-lahore','A family clinic near the main boulevard with skin and dental care.',
   '["Skin care","Braces"]','{"mon":[{"open":"09:00","close":"17:00"}]}','published', now()),
  ('f4000000-0000-0000-0000-000000000004','closed-clinic-lahore','A clinic whose organization is suspended.', '[]',
   '{"mon":[{"open":"09:00","close":"17:00"}]}','published', now());

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b4000000-0000-0000-0000-000000000001','e4000000-0000-0000-0000-000000000021', authz.issue_app_id(),'T4','Patient','female','1990-01-01');

-- Tomorrow 14:00 Karachi is booked for Amna at Riverside.
INSERT INTO public.appointments (patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES ('b4000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000002','c4000000-0000-0000-0000-000000000001','booked',
        ((now() AT TIME ZONE 'Asia/Karachi')::date + 1 + time '14:00') AT TIME ZONE 'Asia/Karachi',
        ((now() AT TIME ZONE 'Asia/Karachi')::date + 1 + time '14:30') AT TIME ZONE 'Asia/Karachi', 'Asia/Karachi');

CREATE TEMP TABLE t4 (k text PRIMARY KEY, v jsonb);
GRANT ALL ON t4 TO anon, authenticated;
INSERT INTO t4 VALUES ('derm', to_jsonb(authz.pmdc_specialty_code('Dermatology')));

CREATE FUNCTION pg_temp.as_anon() RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', '{"role":"anon"}', true); $$;
CREATE FUNCTION pg_temp.as_user(p_sub text, p_aal text DEFAULT 'aal1') RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object('sub', p_sub, 'role', 'authenticated', 'aal', p_aal)::text, true); $$;
CREATE FUNCTION pg_temp.slugs(p jsonb) RETURNS text[] LANGUAGE sql AS $$
  SELECT COALESCE(array_agg(i ->> 'slug' ORDER BY i ->> 'slug'), '{}') FROM jsonb_array_elements(p -> 'items') i; $$;
CREATE FUNCTION pg_temp.keys(p jsonb) RETURNS text[] LANGUAGE sql AS $$
  SELECT COALESCE(array_agg(k ORDER BY k), '{}') FROM jsonb_object_keys(p) k; $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO anon, authenticated;

-- ── 1-8: structure and client boundaries ────────────────────────────────────────────────────
SELECT ok((SELECT relrowsecurity AND relforcerowsecurity FROM pg_class WHERE oid = 'public.facility_public_profiles'::regclass), '(1) facility_public_profiles has RLS enabled and forced');
SELECT ok(NOT has_table_privilege('anon', 'public.facility_public_profiles', 'SELECT')
      AND NOT has_table_privilege('authenticated', 'public.facility_public_profiles', 'SELECT'), '(2) no client reads the profile table directly');
SELECT ok(NOT has_table_privilege('authenticated', 'authz.directory_moderation_events', 'INSERT'), '(3) clients cannot write the moderation log');
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_proc p ON p.oid = t.tgfoid
                  WHERE t.tgrelid = 'public.facility_public_profiles'::regclass AND p.proname = 'audit_row'), '(4) profile table is audited');
SELECT ok(has_function_privilege('anon', 'public.api_public_search_care(text,text,text,text,text,text,text,integer,text,integer,text)', 'EXECUTE')
      AND has_function_privilege('anon', 'public.api_public_get_slots(uuid,uuid,date,date,text)', 'EXECUTE'), '(5) the public reads are anon-callable');
SELECT ok(NOT has_function_privilege('anon', 'public.api_publish_listing(text,uuid,text,text,jsonb,uuid)', 'EXECUTE')
      AND NOT has_function_privilege('anon', 'public.api_list_directory_moderation(text,text,text,integer)', 'EXECUTE')
      AND NOT has_function_privilege('anon', 'public.api_update_facility_public_profile(uuid,jsonb,integer,uuid)', 'EXECUTE'), '(6) moderation and editing are not anon-callable');
SELECT is((SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname IN ('public', 'authz')
             AND (p.proname LIKE 'api\_public\_%' OR p.proname LIKE 'directory\_%' OR p.proname IN
                  ('api_publish_listing','api_list_directory_moderation','api_update_facility_public_profile',
                   'api_submit_facility_for_publication','api_get_my_facility_public_profile'))
             AND p.prolang = (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')
             AND NOT (p.prosecdef AND p.proconfig @> ARRAY['search_path=""'])
             AND p.proname NOT IN ('directory_refuse_change', 'directory_clean_text_list')), 0,
          '(7) every T4 plpgsql function that reads data is SECURITY DEFINER with an empty search_path (the two pure helpers are exempt)');
SELECT lives_ok($$SELECT authz.rate_limit_coverage_gate()$$, '(8) the …0158 read rate-limit coverage gate still passes');

-- ── 9: fail-closed flag ─────────────────────────────────────────────────────────────────────
SET LOCAL ROLE anon;
SELECT pg_temp.as_anon();
SELECT throws_ok($$SELECT public.api_public_search_care(p_client_key := 'k9')$$, 'P0001', 'feature_disabled', '(9) with the flag off the directory serves nothing');
RESET ROLE;
UPDATE authz.feature_flags SET enabled = true WHERE key = 'public_directory';

-- ── 10-21: what anon sees ───────────────────────────────────────────────────────────────────
SET LOCAL ROLE anon;
SELECT pg_temp.as_anon();
INSERT INTO t4 VALUES ('all', public.api_public_search_care(p_limit := 50, p_client_key := 'k10'));
SELECT is(pg_temp.slugs((SELECT v FROM t4 WHERE k = 'all')),
          ARRAY['dr-amna-tariq','dr-bilal-khan','dr-nohours-doc','riverside-clinic-lahore'],
          '(10) only published + verified + active listings: expired, inactive, pending, unverified and suspended-org listings are absent');
INSERT INTO t4 SELECT 'amna_card', i FROM jsonb_array_elements((SELECT v FROM t4 WHERE k = 'all') -> 'items') i WHERE i ->> 'slug' = 'dr-amna-tariq';
SELECT is(pg_temp.keys((SELECT v FROM t4 WHERE k = 'amna_card')),
          ARRAY['area','city','consultation_modes','display_name','fee','kind','languages','next_available','photo_url',
                'practice_label','practice_name','slug','specialties','title','verification'],
          '(11) a practitioner card carries exactly the allow-listed keys');
SELECT is(pg_temp.keys((SELECT i FROM jsonb_array_elements((SELECT v FROM t4 WHERE k = 'all') -> 'items') i WHERE i ->> 'slug' = 'riverside-clinic-lahore')),
          ARRAY['area','city','consultation_modes','display_name','fee','kind','languages','next_available','photo_url',
                'practice_label','practice_name','slug','specialties','title','verification'],
          '(12) a facility card carries exactly the same allow-listed keys');
SELECT is((SELECT v ->> 'kind' FROM t4 WHERE k = 'amna_card') || '|' || (SELECT v ->> 'practice_label' FROM t4 WHERE k = 'amna_card')
          || '|' || (SELECT v ->> 'practice_name' FROM t4 WHERE k = 'amna_card'),
          'doctor|solo_practice|Amna Tariq Clinic', '(13) the card names the solo practice first and labels it');
SELECT is((SELECT v -> 'verification' FROM t4 WHERE k = 'amna_card'),
          jsonb_build_object('pmdc_verified', true, 'pmdc_registration_no', '12345-P',
                             'verified_on', ((now() - interval '3 days') AT TIME ZONE 'Asia/Karachi')::date),
          '(14) the PMDC badge shows the registration number and the check date from Track 3');
SELECT is((SELECT v -> 'fee' FROM t4 WHERE k = 'amna_card'), '{"amount_minor":200000,"currency":"PKR"}'::jsonb,
          '(15) an unchosen fee shows by default (D-5 contract default)');
SELECT ok((SELECT i -> 'fee' FROM jsonb_array_elements((SELECT v FROM t4 WHERE k = 'all') -> 'items') i WHERE i ->> 'slug' = 'dr-bilal-khan') = 'null'::jsonb,
          '(16) a practitioner who hid the fee shows none');
SELECT matches((SELECT v ->> 'photo_url' FROM t4 WHERE k = 'amna_card'),
               '^/storage/v1/object/public/directory-public/practitioners/', '(17) photo is a public-bucket path only');
SELECT ok((SELECT v::text FROM t4 WHERE k = 'all') !~* '(user_id|email|"phone"|patient|e4000000|taken|cnic)',
          '(18) the search payload carries no user ids, contact details, patient or booking fields');
SELECT ok((SELECT v ->> 'next_available' FROM t4 WHERE k = 'amna_card') IN ('today', 'tomorrow'),
          '(19) next available is a coarse bucket');
SELECT is((SELECT i -> 'next_available' FROM jsonb_array_elements((SELECT v FROM t4 WHERE k = 'all') -> 'items') i WHERE i ->> 'slug' = 'dr-nohours-doc'),
          'null'::jsonb, '(20) a listing with no hours has no next slot');
SELECT is((SELECT (v -> 'items' -> -1 ->> 'slug') FROM t4 WHERE k = 'all'), 'dr-nohours-doc',
          '(21) ranking puts available listings before ones with no availability');

-- ── 22-30: filters and argument checks ──────────────────────────────────────────────────────
SELECT is(pg_temp.slugs(public.api_public_search_care(p_kind := 'dentist', p_client_key := 'k22')), ARRAY['dr-bilal-khan'], '(22) kind=dentist returns only dentists');
SELECT is(pg_temp.slugs(public.api_public_search_care(p_specialty_code := (SELECT v #>> '{}' FROM t4 WHERE k = 'derm'), p_client_key := 'k23')),
          ARRAY['dr-amna-tariq','riverside-clinic-lahore'], '(23) specialty filter returns the doctor and the listed clinic she works at');
SELECT is(pg_temp.slugs(public.api_public_search_care(p_city := 'karachi', p_client_key := 'k24')), '{}'::text[], '(24) city filter (no published Karachi listing)');
SELECT is((public.api_public_search_care(p_city := 'gulberg', p_client_key := 'k25') -> 'items' -> 0 ->> 'slug'), 'dr-amna-tariq', '(25) an area name matches too');
SELECT is(pg_temp.slugs(public.api_public_search_care(p_gender := 'female', p_language := 'urdu', p_mode := 'video', p_client_key := 'k26')),
          ARRAY['dr-amna-tariq'], '(26) gender, language and video filters combine');
SELECT is(pg_temp.slugs(public.api_public_search_care(p_query := 'orthodon', p_client_key := 'k27')), ARRAY['dr-bilal-khan'], '(27) free text matches a specialty');
SELECT throws_ok($$SELECT public.api_public_search_care(p_kind := 'lab', p_client_key := 'k28')$$, 'P0001', 'invalid_argument', '(28) unknown kind is refused');
SELECT throws_ok($$SELECT public.api_public_search_care(p_query := '%', p_client_key := 'k29')$$, 'P0001', 'invalid_argument', '(29) a one-character query cannot walk the directory');
SELECT is((public.api_public_search_care(p_limit := 1, p_client_key := 'k30') ->> 'next_cursor'), '1', '(30) cursor paging');

-- ── 31-38: profiles ─────────────────────────────────────────────────────────────────────────
INSERT INTO t4 VALUES ('amna', public.api_public_get_practitioner('dr-amna-tariq', 'k31'));
SELECT is(pg_temp.keys((SELECT v FROM t4 WHERE k = 'amna')),
          ARRAY['affiliations','area','bio','booking','city','consultation_modes','display_name','fee','kind','languages',
                'next_available','photo_url','practice_label','practice_name','qualifications','slug','specialties','title',
                'verification','years_in_practice'], '(31) a practitioner profile carries exactly the allow-listed keys');
SELECT is((SELECT v -> 'booking' -> 'facility_ids' FROM t4 WHERE k = 'amna'),
          '["f4000000-0000-0000-0000-000000000001","f4000000-0000-0000-0000-000000000002"]'::jsonb, '(32) booking lists both practice places, solo first');
SELECT is((SELECT v -> 'affiliations' FROM t4 WHERE k = 'amna'),
          '[{"kind":"clinic","slug":"riverside-clinic-lahore","name":"Riverside Clinic","area":"DHA","city":"Lahore"}]'::jsonb,
          '(33) affiliations show only published facilities');
SELECT throws_ok($$SELECT public.api_public_get_practitioner('dr-expired-doc', 'k34')$$, 'P0001', 'listing_not_found', '(34) an expired verification hides the profile');
SELECT throws_ok($$SELECT public.api_public_get_practitioner('dr-pending-doc', 'k35')$$, 'P0001', 'listing_not_found', '(35) an unpublished profile looks the same as a missing one');
INSERT INTO t4 VALUES ('riverside', public.api_public_get_facility('riverside-clinic-lahore', 'k36'));
SELECT is(pg_temp.keys((SELECT v FROM t4 WHERE k = 'riverside')),
          ARRAY['address','description','hours','kind','name','photos','practitioners','services','slug'],
          '(36) a facility profile carries exactly the allow-listed keys (no phone unless opted in)');
SELECT is((SELECT v -> 'address' FROM t4 WHERE k = 'riverside'), '{"area":"DHA","city":"Lahore","province":"Punjab"}'::jsonb,
          '(37) the facility address is area, city and province only');
SELECT throws_ok($$SELECT public.api_public_get_facility('closed-clinic-lahore', 'k38')$$, 'P0001', 'listing_not_found', '(38) a suspended organization hides its facility');

-- ── 39-43: slots ────────────────────────────────────────────────────────────────────────────
INSERT INTO t4 VALUES ('slots', public.api_public_get_slots('c4000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000002',
                       (now() AT TIME ZONE 'Asia/Karachi')::date + 1, (now() AT TIME ZONE 'Asia/Karachi')::date + 2, 'k39'));
SELECT is(pg_temp.keys((SELECT v -> 'days' -> 0 -> 'slots' -> 0 FROM t4 WHERE k = 'slots')), ARRAY['end','start'], '(39) a slot is only start and end');
SELECT ok(NOT EXISTS (SELECT 1 FROM jsonb_array_elements((SELECT v -> 'days' -> 0 -> 'slots' FROM t4 WHERE k = 'slots')) s
                      WHERE (s ->> 'start')::timestamptz = ((now() AT TIME ZONE 'Asia/Karachi')::date + 1 + time '14:00') AT TIME ZONE 'Asia/Karachi')
      AND EXISTS (SELECT 1 FROM jsonb_array_elements((SELECT v -> 'days' -> 0 -> 'slots' FROM t4 WHERE k = 'slots')) s
                      WHERE (s ->> 'start')::timestamptz = ((now() AT TIME ZONE 'Asia/Karachi')::date + 1 + time '14:30') AT TIME ZONE 'Asia/Karachi'),
          '(40) a booked window is simply absent; its neighbour is offered');
SELECT throws_ok($$SELECT public.api_public_get_slots('c4000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000002',
                   current_date, current_date + 20, 'k41')$$, 'P0001', 'invalid_argument', '(41) a window over 14 days is refused');
SELECT throws_ok($$SELECT public.api_public_get_slots('c4000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000003',
                   current_date, current_date + 1, 'k42')$$, 'P0001', 'listing_not_found', '(42) a facility the practitioner does not book at is refused');
SELECT throws_ok($$SELECT public.api_public_get_slots('c4000000-0000-0000-0000-000000000003','f4000000-0000-0000-0000-000000000002',
                   current_date, current_date + 1, 'k43')$$, 'P0001', 'listing_not_found', '(43) an unlisted practitioner has no public slots');

-- ── 44-46: suspension and fee setting take effect on the next request ──────────────────────
RESET ROLE;
UPDATE public.practitioners SET active = false WHERE id = 'c4000000-0000-0000-0000-000000000002';
UPDATE authz.feature_flags SET enabled = true WHERE key = 'directory_fees_opt_in_only';
SET LOCAL ROLE anon;
SELECT pg_temp.as_anon();
SELECT is(pg_temp.slugs(public.api_public_search_care(p_kind := 'dentist', p_client_key := 'k44')), '{}'::text[], '(44) a suspended practitioner vanishes from search immediately');
SELECT throws_ok($$SELECT public.api_public_get_practitioner('dr-bilal-khan', 'k45')$$, 'P0001', 'listing_not_found', '(45) and from their profile page');
SELECT ok(public.api_public_get_practitioner('dr-amna-tariq', 'k46') -> 'fee' = 'null'::jsonb,
          '(46) with fees set to opt-in, an unchosen fee is hidden by the one switch');
RESET ROLE;
UPDATE authz.feature_flags SET enabled = false WHERE key = 'directory_fees_opt_in_only';

-- ── 47-56: moderation ───────────────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT pg_temp.as_user('e4000000-0000-0000-0000-000000000021', 'aal2');
SELECT throws_ok($$SELECT public.api_list_directory_moderation()$$, 'P0001', 'not_authorized', '(47) a patient cannot moderate');
SELECT pg_temp.as_user('e4000000-0000-0000-0000-000000000001', 'aal1');
SELECT throws_ok($$SELECT public.api_list_directory_moderation()$$, 'P0001', 'aal2_required', '(48) a super-admin without MFA cannot moderate');
SELECT pg_temp.as_user('e4000000-0000-0000-0000-000000000001', 'aal2');
SELECT ok((SELECT array_agg(i ->> 'id') FROM jsonb_array_elements(public.api_list_directory_moderation('pending_review', 'practitioner') -> 'items') i)
          @> ARRAY['c4000000-0000-0000-0000-000000000005'], '(49) the queue lists profiles awaiting review');
SELECT throws_ok($$SELECT public.api_publish_listing('practitioner','c4000000-0000-0000-0000-000000000006','publish',NULL,'{}','d4000000-0000-0000-0000-000000000001')$$,
                 'P0001', 'practitioner_not_verified', '(50) an unverified practitioner cannot be published');
SELECT throws_ok($$SELECT public.api_publish_listing('practitioner','c4000000-0000-0000-0000-000000000005','reject',' ','{}','d4000000-0000-0000-0000-000000000002')$$,
                 'P0001', 'reason_required', '(51) a rejection needs a reason');
SELECT is(public.api_publish_listing('practitioner','c4000000-0000-0000-0000-000000000005','publish',NULL,'{}','d4000000-0000-0000-0000-000000000003') ->> 'publish_status',
          'published', '(52) a verified profile is published');
SELECT is(public.api_publish_listing('practitioner','c4000000-0000-0000-0000-000000000005','publish',NULL,'{}','d4000000-0000-0000-0000-000000000003') ->> 'publish_status',
          'published', '(53) a replay with the same request id returns the first answer');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM authz.directory_moderation_events WHERE listing_id = 'c4000000-0000-0000-0000-000000000005'), 1,
          '(54) and writes exactly one moderation event');
SET LOCAL ROLE authenticated;
SELECT pg_temp.as_user('e4000000-0000-0000-0000-000000000001', 'aal2');
SELECT is(public.api_publish_listing('facility','f4000000-0000-0000-0000-000000000004','unpublish','Organization suspended','{}','d4000000-0000-0000-0000-000000000004') ->> 'publish_status',
          'unpublished', '(55) a moderator can take a listing down with a reason');
RESET ROLE;
SELECT throws_ok($$UPDATE authz.directory_moderation_events SET reason = 'edited' WHERE listing_id = 'c4000000-0000-0000-0000-000000000005'$$,
                 'P0001', 'append_only', '(56) the moderation log is append-only');

-- ── 57-67: facility admins edit and submit; moderators publish with licence evidence ────────
SET LOCAL ROLE authenticated;
SELECT pg_temp.as_user('e4000000-0000-0000-0000-000000000002');
SELECT throws_ok($$SELECT public.api_update_facility_public_profile('f4000000-0000-0000-0000-000000000003','{"description":"x"}',0,'d4000000-0000-0000-0000-000000000010')$$,
                 'P0001', 'not_authorized', '(57) an admin of another facility cannot edit this profile');
SELECT pg_temp.as_user('e4000000-0000-0000-0000-000000000003');
INSERT INTO t4 VALUES ('h1', public.api_update_facility_public_profile('f4000000-0000-0000-0000-000000000003',
  '{"description":"A general hospital with emergency and outpatient care.","departments":["Cardiology","Emergency"],"appointment_phone":"0300 1234567","address":{"area":"Clifton","city":"Karachi","province":"Sindh"}}',
  0, 'd4000000-0000-0000-0000-000000000011'));
SELECT is((SELECT v FROM t4 WHERE k = 'h1') - 'slug', '{"version":1,"publish_status":"draft"}'::jsonb, '(58) the first save creates a draft at version 1');
SELECT is(public.api_update_facility_public_profile('f4000000-0000-0000-0000-000000000003','{"description":"changed"}',0,'d4000000-0000-0000-0000-000000000011'),
          (SELECT v FROM t4 WHERE k = 'h1'), '(59) a replay returns the first result and changes nothing');
SELECT throws_ok($$SELECT public.api_update_facility_public_profile('f4000000-0000-0000-0000-000000000003','{"description":"stale"}',0,'d4000000-0000-0000-0000-000000000012')$$,
                 'P0001', 'version_conflict', '(60) a stale base version is refused');
SELECT throws_ok($$SELECT public.api_update_facility_public_profile('f4000000-0000-0000-0000-000000000003','{"description":"The best hospital in Karachi."}',1,'d4000000-0000-0000-0000-000000000013')$$,
                 'P0001', 'prohibited_claim', '(61) PMDC reg. 31 quality claims are refused');
SELECT throws_ok($$SELECT public.api_submit_facility_for_publication('f4000000-0000-0000-0000-000000000003','d4000000-0000-0000-0000-000000000014')$$,
                 'P0001', 'profile_incomplete', '(62) a profile without hours cannot be submitted');
SELECT public.api_update_facility_public_profile('f4000000-0000-0000-0000-000000000003','{"hours":{"mon":[{"open":"09:00","close":"17:00"}]}}',1,'d4000000-0000-0000-0000-000000000015');
SELECT is(public.api_submit_facility_for_publication('f4000000-0000-0000-0000-000000000003','d4000000-0000-0000-0000-000000000016') ->> 'publish_status',
          'pending_review', '(63) a complete profile goes to review');
SELECT pg_temp.as_user('e4000000-0000-0000-0000-000000000001', 'aal2');
SELECT throws_ok($$SELECT public.api_publish_listing('facility','f4000000-0000-0000-0000-000000000003','publish',NULL,'{"licence_authority":"Sindh Healthcare Commission"}','d4000000-0000-0000-0000-000000000017')$$,
                 'P0001', 'evidence_required', '(64) publishing a facility needs a checked licence');
RESET ROLE;
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES ('e4000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000003','clinic_admin');
SET LOCAL ROLE authenticated;
SELECT pg_temp.as_user('e4000000-0000-0000-0000-000000000001', 'aal2');
SELECT throws_ok($$SELECT public.api_publish_listing('facility','f4000000-0000-0000-0000-000000000003','publish',NULL,
                   jsonb_build_object('licence_authority','Sindh Healthcare Commission','licence_number','SHCC-T4-1','checked_on',current_date,'attestation',true),
                   'd4000000-0000-0000-0000-000000000018')$$, 'P0001', 'not_authorized', '(65) a moderator cannot publish a facility they work at');
RESET ROLE;
DELETE FROM public.facility_memberships WHERE user_id = 'e4000000-0000-0000-0000-000000000001' AND facility_id = 'f4000000-0000-0000-0000-000000000003';
SET LOCAL ROLE authenticated;
SELECT pg_temp.as_user('e4000000-0000-0000-0000-000000000001', 'aal2');
SELECT public.api_publish_listing('facility','f4000000-0000-0000-0000-000000000003','publish',NULL,
         jsonb_build_object('licence_authority','Sindh Healthcare Commission','licence_number','SHCC-T4-1','checked_on',(now() AT TIME ZONE 'Asia/Karachi')::date,'attestation',true),
         'd4000000-0000-0000-0000-000000000019');
SET LOCAL ROLE anon;
SELECT pg_temp.as_anon();
SELECT is((SELECT jsonb_build_object('kind', v -> 'kind', 'phone', v -> 'appointment_phone', 'departments', v -> 'departments')
           FROM (SELECT public.api_public_get_facility((SELECT v ->> 'slug' FROM t4 WHERE k = 'h1'), 'k66') AS v) x),
          '{"kind":"hospital","phone":"+923001234567","departments":["Cardiology","Emergency"]}'::jsonb,
          '(66) a published hospital shows its opted-in appointment line and departments');
SET LOCAL ROLE authenticated;
SELECT pg_temp.as_user('e4000000-0000-0000-0000-000000000003');
SELECT is(public.api_update_facility_public_profile('f4000000-0000-0000-0000-000000000003','{"services":["Outpatient clinic"]}',4,'d4000000-0000-0000-0000-000000000020') ->> 'publish_status',
          'pending_review', '(67) editing a live listing sends it back to review');

-- ── 68-70: anon rate limit and sitemap ──────────────────────────────────────────────────────
RESET ROLE;
INSERT INTO authz.public_rate_limit_counters (actor_key, bucket, window_start, attempt_count)
SELECT 'anon:' || encode(extensions.digest('k-limited', 'sha256'), 'hex'), 'public_directory_sitemap', w, 120
FROM (VALUES (to_timestamp(floor(extract(epoch FROM now()) / 60) * 60)),
             (to_timestamp(floor(extract(epoch FROM now()) / 60) * 60 + 60))) t(w);
SET LOCAL ROLE anon;
SELECT pg_temp.as_anon();
SELECT throws_ok($$SELECT public.api_public_directory_sitemap('k-limited')$$, 'P0001', 'rate_limited', '(68) the per-client anon limit trips at 120 a minute');
SELECT is((SELECT array_agg(i ->> 'slug' ORDER BY i ->> 'slug') FROM jsonb_array_elements(public.api_public_directory_sitemap('k70') -> 'items') i),
          ARRAY['dr-amna-tariq','dr-nohours-doc','dr-pending-doc','riverside-clinic-lahore'],
          '(69) the sitemap lists only what the public pages would serve');
RESET ROLE;
INSERT INTO authz.public_rate_limit_counters (actor_key, bucket, window_start, attempt_count)
SELECT 'anon:*', 'public_directory_sitemap', w, 3000
FROM (VALUES (to_timestamp(floor(extract(epoch FROM now()) / 60) * 60)),
             (to_timestamp(floor(extract(epoch FROM now()) / 60) * 60 + 60))) t(w)
ON CONFLICT (actor_key, bucket, window_start) DO UPDATE SET attempt_count = 3000;
SET LOCAL ROLE anon;
SELECT pg_temp.as_anon();
SELECT throws_ok($$SELECT public.api_public_directory_sitemap('k-fresh-rotated-key')$$, 'P0001', 'rate_limited', '(70) rotating the client key still hits the anon-wide ceiling');

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
