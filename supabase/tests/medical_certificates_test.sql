-- Wave 7 medical certificate lifecycle. Every fixture and audit entry rolls back.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions, pg_catalog;
SELECT plan(52);

-- Two clinics treat one patient; only B treats the other patient.
CREATE TEMP TABLE cert_fixture ON COMMIT DROP AS SELECT
  gen_random_uuid() AS clinic_a, gen_random_uuid() AS clinic_b,
  gen_random_uuid() AS doctor_a, gen_random_uuid() AS doctor_b,
  gen_random_uuid() AS admin_a, gen_random_uuid() AS pharmacist_a,
  gen_random_uuid() AS patient_user, gen_random_uuid() AS verifier,
  gen_random_uuid() AS patient_a, gen_random_uuid() AS other_patient,
  gen_random_uuid() AS alias_id, gen_random_uuid() AS missing_id,
  gen_random_uuid() AS visit_a, gen_random_uuid() AS visit_b,
  gen_random_uuid() AS other_visit, gen_random_uuid() AS error_visit,
  NULL::jsonb AS main_cert, NULL::jsonb AS expired_cert,
  NULL::jsonb AS b_cert, NULL::jsonb AS other_cert, NULL::jsonb AS revoked;
GRANT SELECT, UPDATE ON pg_temp.cert_fixture TO authenticated;

CREATE FUNCTION pg_temp.sign_in(actor uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.sign_in(uuid) TO authenticated;

INSERT INTO auth.users (instance_id,id,aud,role,email)
SELECT '00000000-0000-0000-0000-000000000000',u.actor,'authenticated','authenticated',u.email
FROM pg_temp.cert_fixture f CROSS JOIN LATERAL (VALUES
  (f.doctor_a,'w7_doc_a@test.wumi'), (f.doctor_b,'w7_doc_b@test.wumi'),
  (f.admin_a,'w7_admin@test.wumi'), (f.pharmacist_a,'w7_pharmacist@test.wumi'),
  (f.patient_user,'w7_patient@test.wumi'), (f.verifier,'w7_verifier@test.wumi')
) u(actor,email);
INSERT INTO public.facilities (id,name,type)
SELECT c.site,c.label,'clinic' FROM pg_temp.cert_fixture f CROSS JOIN LATERAL (VALUES
  (f.clinic_a,'Certificate Clinic A'), (f.clinic_b,'Certificate Clinic B')
) c(site,label);
INSERT INTO public.facility_memberships (user_id,facility_id,role)
SELECT m.actor,m.site,m.role FROM pg_temp.cert_fixture f CROSS JOIN LATERAL (VALUES
  (f.doctor_a,f.clinic_a,'doctor'), (f.admin_a,f.clinic_a,'clinic_admin'),
  (f.pharmacist_a,f.clinic_a,'pharmacist'), (f.doctor_b,f.clinic_b,'doctor')
) m(actor,site,role);
INSERT INTO public.practitioners (user_id,given_name,family_name,qualification)
SELECT doctor_a,'Test','Clinician','MBBS' FROM pg_temp.cert_fixture;
UPDATE public.profiles SET display_name = 'Test Clinician' WHERE id = (SELECT doctor_a FROM pg_temp.cert_fixture);

-- Use the writable demographics in the installed schema. The supplied 0216
-- fixture uses split names and birth_date, while the newer catalog lists full_name and date_of_birth.
DO $fixture$
DECLARE
  cols text;
  vals text;
BEGIN
  SELECT string_agg(quote_ident(attname), ', ' ORDER BY attnum),
         string_agg(format('p.%I',attname), ', ' ORDER BY attnum)
    INTO cols, vals FROM pg_catalog.pg_attribute
   WHERE attrelid = 'public.patients'::regclass AND NOT attisdropped AND attgenerated = ''
     AND attname IN ('id','user_id','app_id','given_name','family_name','full_name','gender','birth_date',
                     'date_of_birth','managing_organization','record_sharing_posture');
  EXECUTE format($insert$
    INSERT INTO public.patients (%s)
    SELECT %s FROM pg_temp.cert_fixture f CROSS JOIN LATERAL (VALUES
      (f.patient_a,f.patient_user,'Shared',f.clinic_a), (f.other_patient,NULL::uuid,'Other',f.clinic_b),
      (f.alias_id,NULL::uuid,'Duplicate',f.clinic_a)
    ) x(pid,actor,surname,site) CROSS JOIN LATERAL jsonb_populate_record(NULL::public.patients,jsonb_build_object(
      'id',x.pid,'user_id',x.actor,'app_id',authz.issue_app_id(),'given_name','Test','family_name',x.surname,
      'full_name','Test ' || x.surname,'gender','female','birth_date','1990-05-01','date_of_birth','1990-05-01',
      'managing_organization',x.site,'record_sharing_posture','private'
    )) p
  $insert$,cols,vals);
END;
$fixture$;
UPDATE public.patients p SET merged_into = f.patient_a, merged_at = now(), merged_by = f.doctor_a
FROM pg_temp.cert_fixture f WHERE p.id = f.alias_id;
INSERT INTO public.encounters (id,patient_id,organization_id,status,class_code,period_start,recorded_by)
SELECT e.eid,e.patient,e.site,e.state,'AMB',now(),e.actor
FROM pg_temp.cert_fixture f CROSS JOIN LATERAL (VALUES
  (f.visit_a,f.patient_a,f.clinic_a,'in-progress',f.doctor_a),
  (f.visit_b,f.patient_a,f.clinic_b,'in-progress',f.doctor_b),
  (f.other_visit,f.other_patient,f.clinic_b,'in-progress',f.doctor_b),
  (f.error_visit,f.patient_a,f.clinic_a,'entered-in-error',f.doctor_a)
) e(eid,patient,site,state,actor);
INSERT INTO public.consents (patient_id,grantee_type,grantee_facility_id,scope,status,granted_by)
SELECT f.patient_a,'facility',c.site,'whole','active',f.patient_user
FROM pg_temp.cert_fixture f CROSS JOIN LATERAL (VALUES (f.clinic_a),(f.clinic_b)) c(site);

SELECT columns_are('public','medical_certificates',ARRAY[
  'id','verification_code','patient_id','facility_id','encounter_id','issued_by','certificate_type',
  'title','summary_text','clinical_notes','valid_from','valid_until','status','issued_at','revoked_at',
  'revoked_by','revocation_reason','created_at','updated_at'], 'certificate columns match the locked contract');
SELECT ok(relrowsecurity AND relforcerowsecurity,'row-level security is enabled and forced')
FROM pg_class WHERE oid = 'public.medical_certificates'::regclass;
SELECT ok(has_table_privilege('authenticated','public.medical_certificates','SELECT')
  AND NOT has_table_privilege('authenticated','public.medical_certificates','INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
  AND NOT has_table_privilege('anon','public.medical_certificates','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'),
  'clients have only authenticated SELECT on the underlying table');
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.medical_certificates'::regclass
    AND tgfoid = 'authz.audit_row()'::regprocedure AND tgenabled IN ('A','O') AND tgtype = 29)
  AND EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.medical_certificates'::regclass
    AND tgfoid = 'authz.rate_limit_write()'::regprocedure AND tgenabled IN ('A','O') AND tgtype = 23),
  'all row changes are audited and inserts and updates are rate-limited');
CREATE TEMP TABLE cert_rpc (fn regprocedure, defaults int) ON COMMIT DROP;
INSERT INTO cert_rpc VALUES
  ('public.api_issue_medical_certificate(uuid,uuid,text,text,text,date,date,uuid,text)',3),
  ('public.api_list_patient_certificates(uuid,uuid)',2),
  ('public.api_revoke_medical_certificate(uuid,uuid,text)',0),
  ('public.api_verify_medical_certificate(text)',0);
SELECT ok(bool_and(p.prorettype = 'jsonb'::regtype AND NOT p.proretset AND p.pronargdefaults = r.defaults
  AND p.provolatile = 'v' AND p.prosecdef AND l.lanname = 'plpgsql'
  AND EXISTS (SELECT 1 FROM unnest(p.proconfig) cfg WHERE cfg IN ('search_path=""','search_path='))
  AND p.prosrc ~* 'perform[[:space:]]+authz[.]rate_limit[[:space:]]*[(]'),
  'four locked RPCs have the required defaults, return type, definer settings and direct limiters')
FROM cert_rpc r JOIN pg_proc p ON p.oid = r.fn JOIN pg_language l ON l.oid = p.prolang;
SELECT ok(bool_and(has_function_privilege('authenticated',p.oid,'EXECUTE')
  AND NOT has_function_privilege('anon',p.oid,'EXECUTE')
  AND NOT EXISTS (SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a
                  WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')),
  'authenticated may execute all RPCs and PUBLIC and anon cannot') FROM cert_rpc r JOIN pg_proc p ON p.oid = r.fn;
SELECT ok(regexp_replace(lower(prosrc),'[[:space:]]','','g') LIKE '%performauthz.rate_limit(''clinical_read'',120,3600)%',
  'the active-user verifier directly limits the clinical_read bucket to 120 per hour')
FROM pg_proc WHERE oid = 'public.api_verify_medical_certificate(text)'::regprocedure;

SET LOCAL ROLE authenticated;
SELECT pg_temp.sign_in(NULL);
SELECT throws_ok($$SELECT public.api_issue_medical_certificate(NULL,NULL,NULL,NULL,NULL,NULL)$$,
  'P0001','not_authenticated','issue requires a JWT subject');
SELECT throws_ok($$SELECT public.api_list_patient_certificates()$$,
  'P0001','not_authenticated','list requires a JWT subject');
SELECT throws_ok($$SELECT public.api_revoke_medical_certificate(NULL,NULL,NULL)$$,
  'P0001','not_authenticated','revoke requires a JWT subject');
SELECT throws_ok($$SELECT public.api_verify_medical_certificate('WMC-00000000')$$,
  'P0001','not_authenticated','verification requires a JWT subject');
SELECT pg_temp.sign_in(missing_id) FROM pg_temp.cert_fixture;
SELECT throws_ok($$SELECT public.api_verify_medical_certificate('WMC-00000000')$$,
  'P0001','not_authorized','a subject without an active account cannot verify');

SELECT pg_temp.sign_in(doctor_b) FROM pg_temp.cert_fixture;
UPDATE pg_temp.cert_fixture SET b_cert = public.api_issue_medical_certificate(patient_a,clinic_b,
  'medical_fitness','Open fitness letter','Synthetic attestation from clinic B.',CURRENT_DATE + 1);
UPDATE pg_temp.cert_fixture SET other_cert = public.api_issue_medical_certificate(other_patient,clinic_b,
  'referral_letter','Other patient letter','Synthetic attestation for the other patient.',CURRENT_DATE);
SELECT throws_ok($$SELECT public.api_issue_medical_certificate(patient_a,clinic_b,'sick_leave','Leave',
  'Valid attestation.',CURRENT_DATE,p_encounter_id => other_visit) FROM pg_temp.cert_fixture$$,
  'P0001','not_authorized','an encounter at the right clinic must also belong to the right patient');

SELECT pg_temp.sign_in(doctor_a) FROM pg_temp.cert_fixture;
SELECT throws_ok($$INSERT INTO public.medical_certificates DEFAULT VALUES$$,
  '42501',NULL,'clinician cannot insert certificates directly');
SELECT throws_ok($$SELECT public.api_issue_medical_certificate(patient_a,clinic_b,NULL,NULL,NULL,NULL)
  FROM pg_temp.cert_fixture$$,'P0001','not_authorized','foreign facility is refused before validating issue fields');
SELECT throws_ok($$SELECT public.api_issue_medical_certificate(other_patient,clinic_a,NULL,NULL,NULL,NULL)
  FROM pg_temp.cert_fixture$$,'P0001','not_authorized','local staff membership cannot replace patient access');
SELECT throws_ok($$SELECT public.api_issue_medical_certificate(missing_id,clinic_a,NULL,NULL,NULL,NULL)
  FROM pg_temp.cert_fixture$$,'P0001','not_authorized','unknown and unrelated patients receive the same refusal');
SELECT throws_ok($$SELECT public.api_issue_medical_certificate(patient_a,clinic_a,'sick_leave','Leave',
  'Valid attestation.',CURRENT_DATE,p_encounter_id => visit_b) FROM pg_temp.cert_fixture$$,
  'P0001','not_authorized','an encounter for the same patient cannot be attached across facilities');
SELECT throws_ok($$SELECT public.api_issue_medical_certificate(patient_a,clinic_a,'sick_leave','Leave',
  'Valid attestation.',CURRENT_DATE,p_encounter_id => error_visit) FROM pg_temp.cert_fixture$$,
  'P0001','not_authorized','entered-in-error encounters cannot be attached');
SELECT throws_ok($$SELECT public.api_issue_medical_certificate(patient_a,clinic_a,'unknown','Leave',
  'Valid attestation.',CURRENT_DATE) FROM pg_temp.cert_fixture$$,
  'P0001','invalid_argument','unknown certificate type is refused');
SELECT throws_ok($$SELECT public.api_issue_medical_certificate(patient_a,clinic_a,'sick_leave',' x ',
  'Valid attestation.',CURRENT_DATE) FROM pg_temp.cert_fixture$$,
  'P0001','invalid_argument','trimmed title must be at least four characters');
SELECT throws_ok($$SELECT public.api_issue_medical_certificate(patient_a,clinic_a,'sick_leave','Leave',
  ' short ',CURRENT_DATE) FROM pg_temp.cert_fixture$$,
  'P0001','invalid_argument','trimmed summary must be at least ten characters');
SELECT throws_ok($$SELECT public.api_issue_medical_certificate(patient_a,clinic_a,'sick_leave','Leave',
  'Valid attestation.',CURRENT_DATE,CURRENT_DATE-1) FROM pg_temp.cert_fixture$$,
  'P0001','invalid_argument','valid_until cannot precede valid_from');

UPDATE pg_temp.cert_fixture SET main_cert = public.api_issue_medical_certificate(
  p_patient_id => alias_id, p_facility_id => clinic_a, p_certificate_type => 'medical_fitness',
  p_title => 'Medical fitness letter', p_summary_text => 'Synthetic examination attestation.',
  p_valid_from => CURRENT_DATE-2, p_valid_until => CURRENT_DATE, p_encounter_id => visit_a,
  p_clinical_notes => 'Private synthetic note.');
SELECT is(f.main_cert,jsonb_build_object('id',c.id,'verification_code',c.verification_code,'status','issued',
  'issued_at',c.issued_at),'issue response contains exactly the stored id, code, issued status and timestamp')
FROM pg_temp.cert_fixture f LEFT JOIN public.medical_certificates c ON c.id = (f.main_cert->>'id')::uuid;
SELECT ok(c.patient_id = f.patient_a AND c.issued_by = f.doctor_a AND c.encounter_id = f.visit_a,
  'issue on a merged alias saves the canonical patient, caller and authorized encounter')
FROM pg_temp.cert_fixture f LEFT JOIN public.medical_certificates c ON c.id = (f.main_cert->>'id')::uuid;
SELECT is(public.api_list_patient_certificates(f.patient_a,f.clinic_a),jsonb_build_array(jsonb_build_object(
  'id',c.id,'verification_code',c.verification_code,'patient_id',f.patient_a,'facility_id',f.clinic_a,
  'facility_name','Certificate Clinic A','encounter_id',f.visit_a,'issued_by_name','Test Clinician',
  'certificate_type','medical_fitness','title','Medical fitness letter','summary_text','Synthetic examination attestation.',
  'clinical_notes','Private synthetic note.','valid_from',CURRENT_DATE-2,'valid_until',CURRENT_DATE,
  'status','issued','issued_at',c.issued_at,'revoked_at',NULL,'revocation_reason',NULL,'is_expired',false)),
  'clinical list has exactly the locked fields, including notes and validity through today')
FROM pg_temp.cert_fixture f LEFT JOIN public.medical_certificates c ON c.id = (f.main_cert->>'id')::uuid;
UPDATE pg_temp.cert_fixture SET expired_cert = public.api_issue_medical_certificate(patient_a,clinic_a,
  'sick_leave','Sick leave letter','Synthetic leave attestation.',CURRENT_DATE-4,CURRENT_DATE-1);
SELECT ok((main_cert->>'verification_code') ~ '^WMC-[A-Z0-9]{8}$'
  AND (expired_cert->>'verification_code') ~ '^WMC-[A-Z0-9]{8}$'
  AND main_cert->>'verification_code' <> expired_cert->>'verification_code',
  'issuing two certificates generates distinct eight-character verification codes') FROM pg_temp.cert_fixture;
SELECT is(jsonb_array_length(public.api_list_patient_certificates(patient_a)),2,
  'unfiltered clinician list includes only certificates at accessible facilities') FROM pg_temp.cert_fixture;
SELECT throws_ok($$SELECT public.api_list_patient_certificates(patient_a,clinic_b) FROM pg_temp.cert_fixture$$,
  'P0001','not_authorized','explicit foreign facility filter is refused');
SELECT throws_ok($$SELECT public.api_list_patient_certificates(other_patient) FROM pg_temp.cert_fixture$$,
  'P0001','not_authorized','clinician cannot list an unrelated patient');
SELECT is((SELECT count(*) FROM public.medical_certificates c WHERE c.id IN (
  (f.b_cert->>'id')::uuid,(f.other_cert->>'id')::uuid)),0::bigint,'direct RLS hides both peer clinic records')
FROM pg_temp.cert_fixture f;

-- The verifier has no chart, clinic memberships or relationship to either patient.
SELECT pg_temp.sign_in(verifier) FROM pg_temp.cert_fixture;
SELECT is(public.api_verify_medical_certificate(E'\t\n ' || lower(main_cert->>'verification_code') || '  '),
  jsonb_build_object('found',true,'valid',true,'verification_code',main_cert->>'verification_code',
    'status','issued','certificate_type','medical_fitness','facility_name','Certificate Clinic A',
    'issued_at',main_cert->'issued_at','valid_from',CURRENT_DATE-2,'valid_until',CURRENT_DATE,'is_expired',false),
  'unrelated active verifier gets the exact ten-field PHI-free allowlist for a normalized code')
FROM pg_temp.cert_fixture;
SELECT is(public.api_verify_medical_certificate('not-a-certificate-code'),'{"found":false,"valid":false}'::jsonb,
  'an unknown code returns only the two false booleans');
SELECT ok(public.api_verify_medical_certificate(expired_cert->>'verification_code')
  @> '{"found":true,"valid":false,"status":"issued","is_expired":true}'::jsonb,
  'issued certificate ending yesterday verifies as expired') FROM pg_temp.cert_fixture;
SELECT ok(public.api_verify_medical_certificate(b_cert->>'verification_code')
  @> '{"found":true,"valid":true,"valid_until":null,"is_expired":false}'::jsonb,
  'an open-ended future-dated issue follows the specified issued-and-unexpired validity rule') FROM pg_temp.cert_fixture;
SELECT is(public.api_list_patient_certificates(),'[]'::jsonb,'self list is empty without a patient chart');
SELECT is((SELECT count(*) FROM public.medical_certificates c WHERE c.patient_id = f.patient_a),0::bigint,
  'verification access grants no direct clinical table visibility') FROM pg_temp.cert_fixture f;

-- A pharmacist has a real clinic membership, while the clinic administrator can manage staff.
SELECT pg_temp.sign_in(pharmacist_a) FROM pg_temp.cert_fixture;
SELECT throws_ok($$SELECT public.api_issue_medical_certificate(patient_a,clinic_a,'sick_leave','Leave',
  'Valid attestation.',CURRENT_DATE) FROM pg_temp.cert_fixture$$,
  'P0001','not_authorized','staff without encounter.write cannot issue');
SELECT throws_ok($$SELECT public.api_revoke_medical_certificate((main_cert->>'id')::uuid,clinic_a,
  'Issued twice by mistake.') FROM pg_temp.cert_fixture$$,
  'P0001','not_authorized','staff without encounter.write or staff.manage cannot revoke');
SELECT pg_temp.sign_in(admin_a) FROM pg_temp.cert_fixture;
SELECT throws_ok($$SELECT public.api_revoke_medical_certificate((b_cert->>'id')::uuid,clinic_a,'x')
  FROM pg_temp.cert_fixture$$,'P0001','not_authorized','local manager cannot revoke a foreign certificate');
SELECT throws_ok($$SELECT public.api_revoke_medical_certificate(missing_id,clinic_a,'x') FROM pg_temp.cert_fixture$$,
  'P0001','not_authorized','unknown certificate gives the same refusal before reason validation');
SELECT throws_ok($$SELECT public.api_revoke_medical_certificate((main_cert->>'id')::uuid,clinic_a,'  short  ')
  FROM pg_temp.cert_fixture$$,'P0001','invalid_argument','revocation requires a substantive reason');
UPDATE pg_temp.cert_fixture SET revoked = public.api_revoke_medical_certificate(
  (main_cert->>'id')::uuid,clinic_a,'Issued twice by mistake.');
SELECT ok(c.status = 'revoked' AND c.revoked_by = f.admin_a AND c.revoked_at IS NOT NULL
  AND c.revocation_reason = 'Issued twice by mistake.' AND f.revoked->'revoked_at' = to_jsonb(c.revoked_at),
  'staff.manage can revoke and the stored timestamp, actor and reason identify the change')
FROM pg_temp.cert_fixture f LEFT JOIN public.medical_certificates c ON c.id = (f.main_cert->>'id')::uuid;
SELECT throws_ok($$SELECT public.api_revoke_medical_certificate((main_cert->>'id')::uuid,clinic_a,
  'Second revocation attempt.') FROM pg_temp.cert_fixture$$,
  'P0001','invalid_state','double revocation cannot overwrite the original decision');

SELECT pg_temp.sign_in(patient_user) FROM pg_temp.cert_fixture;
SELECT is((SELECT item FROM jsonb_array_elements(public.api_list_patient_certificates()) item
  WHERE item->>'id' = f.main_cert->>'id'),f.revoked,
  'revoke returns the same complete certificate object as subsequent patient self-read')
FROM pg_temp.cert_fixture f;
SELECT is(public.api_list_patient_certificates(NULL,clinic_b) -> 0 ->> 'id',b_cert->>'id',
  'patient can filter their own certificates by clinic') FROM pg_temp.cert_fixture;
SELECT is((SELECT array_agg(item->>'id' ORDER BY item->>'id')
    FROM jsonb_array_elements(public.api_list_patient_certificates()) item),
  (SELECT array_agg(id ORDER BY id) FROM unnest(ARRAY[f.main_cert->>'id',f.expired_cert->>'id',f.b_cert->>'id']) ids(id)),
  'wallet contains exactly the patient’s own certificates across clinics, including revoked and expired')
FROM pg_temp.cert_fixture f;
SELECT ok((SELECT bool_and(previous IS NULL OR previous >= issued) FROM (
  SELECT (item->>'issued_at')::timestamptz AS issued,
    lag((item->>'issued_at')::timestamptz) OVER (ORDER BY position) AS previous
  FROM jsonb_array_elements(public.api_list_patient_certificates()) WITH ORDINALITY AS r(item,position)
) chronology),'wallet is ordered by issue time, newest first');
SELECT is((SELECT count(*) FROM public.medical_certificates c WHERE c.id IN (
  (f.main_cert->>'id')::uuid,(f.expired_cert->>'id')::uuid,(f.b_cert->>'id')::uuid,(f.other_cert->>'id')::uuid)),
  3::bigint,'patient RLS admits the three owned records and hides the unrelated one') FROM pg_temp.cert_fixture f;
SELECT throws_ok($$SELECT public.api_list_patient_certificates(other_patient) FROM pg_temp.cert_fixture$$,
  'P0001','not_authorized','patient cannot request another chart');
SELECT throws_ok($$SELECT public.api_revoke_medical_certificate((b_cert->>'id')::uuid,clinic_b,
  'Please withdraw this letter.') FROM pg_temp.cert_fixture$$,
  'P0001','not_authorized','patient cannot revoke an otherwise visible issued certificate');
SELECT pg_temp.sign_in(verifier) FROM pg_temp.cert_fixture;
SELECT is(public.api_verify_medical_certificate(main_cert->>'verification_code'),
  jsonb_build_object('found',true,'valid',false,'verification_code',main_cert->>'verification_code',
    'status','revoked','certificate_type','medical_fitness','facility_name','Certificate Clinic A',
    'issued_at',main_cert->'issued_at','valid_from',CURRENT_DATE-2,'valid_until',CURRENT_DATE,'is_expired',false),
  'revoked certificate remains findable and invalid without disclosing its reason or any new fields')
FROM pg_temp.cert_fixture;

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
