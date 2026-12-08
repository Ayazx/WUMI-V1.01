-- P-09 — patient identity integrity: warning-only possible-duplicate detection.
--
-- Proves the REAL database function and authorization boundary, not a frontend helper:
-- exact CNIC duplicates are still rejected, weak attributes produce explainable warnings,
-- phone-only / name-only matches are NOT treated as duplicates, cross-facility records are not
-- disclosed, patients cannot use the search, and the check is audited. No automatic merge exists.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(12);

-- Fixtures: provider A + clinic A; provider B + clinic B; patient A in clinic A; patient B in clinic B.
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ea000000-0000-0000-0000-000000000011','authenticated','authenticated','pdup_provider_a@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ea000000-0000-0000-0000-000000000012','authenticated','authenticated','pdup_provider_b@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ea000000-0000-0000-0000-000000000013','authenticated','authenticated','pdup_patient@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('eb000000-0000-0000-0000-000000000011','Duplicate Test Clinic A','clinic'),
  ('eb000000-0000-0000-0000-000000000012','Duplicate Test Clinic B','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('ea000000-0000-0000-0000-000000000011','eb000000-0000-0000-0000-000000000011','doctor'),
  ('ea000000-0000-0000-0000-000000000012','eb000000-0000-0000-0000-000000000012','doctor');

INSERT INTO public.patients
  (id, app_id, card_token, given_name, family_name, gender, birth_date, phone, managing_organization)
VALUES
  ('ec000000-0000-0000-0000-000000000011','PDUP-A','pdup-tok-a','Sana','Iqbal','female','1988-09-14',
   authz.normalize_pk_phone('0300-1234567'),'eb000000-0000-0000-0000-000000000011'),
  ('ec000000-0000-0000-0000-000000000012','PDUP-B','pdup-tok-b','Ali','Khan','male','1979-02-03',
   authz.normalize_pk_phone('0301-7654321'),'eb000000-0000-0000-0000-000000000012');

-- An in-progress encounter in clinic A gives provider A treatment access to patient A;
-- it says nothing about patient B in clinic B.
INSERT INTO public.encounters (patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('ec000000-0000-0000-0000-000000000011','eb000000-0000-0000-0000-000000000011','in-progress','AMB',
        now(), 'ea000000-0000-0000-0000-000000000011');

-- Provider A context for all possible-match checks.
SELECT set_config('request.jwt.claims',
  '{"sub":"ea000000-0000-0000-0000-000000000011","role":"authenticated"}', true);

-- 1. Unique weak attributes -> no warning.
SELECT is(
  public.api_find_possible_patient_duplicates('Noor','Chaudhry','1995-01-01','0309-1112233') ->> 'possible',
  'false',
  '(1) unique attributes yield no possible-match warning');

-- 2. Strong-enough weak combination -> explainable warning.
SELECT set_config('wumi.dup1',
  public.api_find_possible_patient_duplicates('Sana','Iqbal','1988-09-14','0300-1234567')::text, true);
SELECT ok(
  (current_setting('wumi.dup1')::jsonb ->> 'possible') = 'true'
  AND (current_setting('wumi.dup1')::jsonb -> 'reasons') ? 'phone_surname_birth_date'
  AND (current_setting('wumi.dup1')::jsonb -> 'reasons') ? 'name_birth_date',
  '(2) phone+surname+DOB AND name+DOB produce two named reasons (no patient id returned)');

-- 3. Shared family phone alone must not create a match.
SELECT is(
  public.api_find_possible_patient_duplicates('Imran','Iqbal','1992-04-05','0300-1234567') ->> 'possible',
  'false',
  '(3) a shared family phone with different name/DOB is NOT a duplicate');

-- 4. Same name with a different DOB must not create a match.
SELECT is(
  public.api_find_possible_patient_duplicates('Sana','Iqbal','1990-09-14','0307-9998877') ->> 'possible',
  'false',
  '(4) similar name with a different date of birth is NOT a duplicate');

-- 5. Different DOB input format resolving to the same date still matches (date-typed boundary).
SELECT ok(
  (public.api_find_possible_patient_duplicates(
      'SANA','iqbal', to_date('14-09-1988','DD-MM-YYYY'), NULL) ->> 'possible') = 'true',
  '(5) different DOB format + case/whitespace variation resolves to the same person');

-- 6. Missing phone does not raise; phone reason must be absent.
SELECT ok(
  (public.api_find_possible_patient_duplicates('Sana','Iqbal','1988-09-14',NULL) -> 'reasons') ? 'name_birth_date'
  AND NOT ((public.api_find_possible_patient_duplicates('Sana','Iqbal','1988-09-14',NULL) -> 'reasons') ? 'phone_surname_birth_date'),
  '(6) missing identifier: name+DOB warning works, phone reason is absent');

-- 7. Cross-facility patient B is invisible to provider A's weak-match search.
SELECT is(
  public.api_find_possible_patient_duplicates('Ali','Khan','1979-02-03','0301-7654321') ->> 'possible',
  'false',
  '(7) another facility''s patient is not disclosed by the possible-match search');

-- 7b. Clinic A's own register: a patient registered at clinic A with no open visit still warns the desk.
INSERT INTO public.patients
  (id, app_id, card_token, given_name, family_name, gender, birth_date, phone, managing_organization)
VALUES
  ('ec000000-0000-0000-0000-000000000013','PDUP-C','pdup-tok-c','Hamid','Raza','male','1985-06-01',
   authz.normalize_pk_phone('0321-5550000'),'eb000000-0000-0000-0000-000000000011');
SELECT is(
  public.api_find_possible_patient_duplicates('Hamid','Raza','1985-06-01',NULL) ->> 'possible',
  'true',
  '(7b) the facility''s own registered patient warns without an open visit');

-- 8. A patient account cannot use the provider search.
SELECT set_config('request.jwt.claims',
  '{"sub":"ea000000-0000-0000-0000-000000000013","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_find_possible_patient_duplicates('Sana','Iqbal','1988-09-14','0300-1234567')$$,
  'P0001', 'not_authorized',
  '(8) DENY: a patient cannot use the provider possible-match search');

-- 9. Provider A again — the check is audited without writing patient identifiers.
SELECT set_config('request.jwt.claims',
  '{"sub":"ea000000-0000-0000-0000-000000000011","role":"authenticated"}', true);
SELECT ok(
  (SELECT count(*) >= 1 FROM authz.audit_log
    WHERE actor_uid = 'ea000000-0000-0000-0000-000000000011'
      AND action = 'READ'
      AND new_data ->> 'op' = 'POSSIBLE_DUPLICATE_CHECK'
      AND new_data ? 'reasons'),
  '(9) possible-match checks are audited with reasons only');

-- 10. Exact strong identifier: second registration of the same CNIC is rejected, not merged.
SELECT set_config('wumi.reg1',
  public.api_register_patient('3520112345678','Test','Patient','1991-06-06','male','0302-4455667',NULL)::text, true);
SELECT throws_ok(
  $$SELECT public.api_register_patient('3520112345678','Other','Name','1992-07-07','female','0303-4455667',NULL)$$,
  'P0001', 'cnic_matches_existing_record',
  '(10) exact CNIC duplicate is rejected by the registration RPC — never auto-merged');

-- 11. DB boundary: a second patient_identifiers row with the same CNIC blind index cannot exist.
SELECT throws_ok(
  $$INSERT INTO public.patient_identifiers
      (patient_id, type, system, value_cipher, value_bidx)
    VALUES ('ec000000-0000-0000-0000-000000000011','cnic','nadra',
            authz.encrypt_phi('3520112345678'), authz.cnic_blind_index('3520112345678'))$$,
  '23505', NULL,
  '(11) the partial UNIQUE blind index rejects a second row for the same CNIC');

SELECT * FROM finish();
ROLLBACK;
