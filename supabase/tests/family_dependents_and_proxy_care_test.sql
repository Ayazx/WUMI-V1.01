-- Family care and existing chart access rules. The transaction includes all fixtures and audit writes.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions, pg_catalog;
SELECT plan(60);

CREATE TEMP TABLE family_fixture ON COMMIT DROP AS SELECT
  gen_random_uuid() AS owner_uid, gen_random_uuid() AS caregiver_uid, gen_random_uuid() AS stranger_uid,
  gen_random_uuid() AS inactive_uid, gen_random_uuid() AS cap_uid, gen_random_uuid() AS missing_id,
  gen_random_uuid() AS owner_chart, gen_random_uuid() AS owner_alias,
  gen_random_uuid() AS legacy_proxy_uid, gen_random_uuid() AS legacy_link,
  NULL::jsonb AS child, NULL::jsonb AS proxy_grant, NULL::jsonb AS revoked,
  NULL::jsonb AS second_grant, NULL::jsonb AS roster, NULL::jsonb AS analytics,
  NULL::bigint AS prior_reads;
GRANT SELECT, UPDATE ON pg_temp.family_fixture TO authenticated;

CREATE FUNCTION pg_temp.family_sign_in(actor uuid) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.family_sign_in(uuid) TO authenticated;

CREATE FUNCTION pg_temp.is_proxy(p uuid) RETURNS boolean LANGUAGE sql SECURITY DEFINER AS $$
  SELECT authz.is_patient_proxy(p);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.is_proxy(uuid) TO authenticated;

INSERT INTO auth.users (instance_id,id,aud,role,email)
SELECT '00000000-0000-0000-0000-000000000000',a.uid,'authenticated','authenticated',a.email
FROM pg_temp.family_fixture f CROSS JOIN LATERAL (VALUES
  (f.owner_uid,'w8_owner@test.wumi'), (f.caregiver_uid,'w8_carer@test.wumi'),
  (f.stranger_uid,'w8_stranger@test.wumi'), (f.inactive_uid,'w8_inactive@test.wumi'),
  (f.cap_uid,'w8_cap@test.wumi'), (f.legacy_proxy_uid,'w8_premerge@test.wumi')
) a(uid,email);
UPDATE public.profiles SET display_name = 'Test Caregiver' WHERE id = (SELECT caregiver_uid FROM pg_temp.family_fixture);
-- Existing authentication identity with no active app account; its email still resolves in auth.users.
UPDATE authz.user_coarse_roles SET status = 'pending' WHERE user_id = (SELECT inactive_uid FROM pg_temp.family_fixture);
DELETE FROM public.profiles WHERE id = (SELECT inactive_uid FROM pg_temp.family_fixture);
INSERT INTO public.patients (id,user_id,app_id,given_name,family_name,gender,birth_date,record_sharing_posture)
SELECT owner_chart,owner_uid,authz.issue_app_id(),'Test','Owner','other',DATE '1987-01-05','private'
FROM pg_temp.family_fixture;
INSERT INTO public.patients (id,app_id,given_name,family_name,gender,birth_date,record_sharing_posture)
SELECT owner_alias,authz.issue_app_id(),'Former','Owner','other',DATE '1987-01-05','private'
FROM pg_temp.family_fixture;
-- A historical grant existed on the duplicate chart before its merge.
INSERT INTO public.patient_relationships (id,patient_id,proxy_user_id,relationship,status)
SELECT legacy_link,owner_alias,legacy_proxy_uid,'caregiver','active' FROM pg_temp.family_fixture;
UPDATE public.patients p SET merged_into = f.owner_chart, merged_at = now(), merged_by = f.owner_uid
FROM pg_temp.family_fixture f WHERE p.id = f.owner_alias;

CREATE TEMP VIEW family_analytics_reads AS
SELECT actor_uid,row_pk::text AS chart_key
FROM authz.audit_log
WHERE action = 'READ' AND table_name = 'patients' AND new_data->>'op' = 'patient_health_analytics';

SELECT ok(EXISTS (
  SELECT 1 FROM pg_attribute a JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
  WHERE a.attrelid = 'public.patient_relationships'::regclass AND a.attname = 'can_manage_consents'
    AND a.atttypid = 'boolean'::regtype AND a.attnotnull AND pg_get_expr(d.adbin,d.adrelid) = 'false'
), 'consent delegation is a non-null boolean that defaults to false');
SELECT ok(EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.patient_relationships'::regclass
             AND attname = 'revoked_at' AND atttypid = 'timestamptz'::regtype AND NOT attnotnull)
  AND EXISTS (SELECT 1 FROM pg_constraint k JOIN pg_attribute a ON a.attrelid = k.conrelid AND a.attnum = ANY(k.conkey)
             WHERE k.conrelid = 'public.patient_relationships'::regclass AND a.attname = 'revoked_by'
               AND a.atttypid = 'uuid'::regtype AND k.contype = 'f' AND k.confrelid = 'auth.users'::regclass),
  'revocations have a nullable timestamp and an actor referencing auth.users');
SELECT ok(EXISTS (
  SELECT 1 FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
  WHERE i.indrelid = 'public.patient_relationships'::regclass AND c.relname = 'idx_patient_relationships_active_uq'
    AND i.indisunique AND i.indisvalid AND i.indnkeyatts = 2
    AND pg_get_indexdef(c.oid,1,true) = 'patient_id' AND pg_get_indexdef(c.oid,2,true) = 'proxy_user_id'
    AND pg_get_expr(i.indpred,i.indrelid) LIKE '%status%''active''%'
), 'active patient and proxy pairs have a partial unique index');
SELECT ok(c.relrowsecurity AND EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid = c.oid
    AND tgfoid = 'authz.audit_row()'::regprocedure AND tgenabled IN ('A','O') AND tgtype = 29)
  AND EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid = c.oid
    AND tgfoid = 'authz.rate_limit_write()'::regprocedure AND tgenabled IN ('A','O') AND tgtype = 23),
  'existing row security, row auditing and write throttling remain enabled')
FROM pg_class c WHERE c.oid = 'public.patient_relationships'::regclass;

CREATE TEMP TABLE family_rpc (fn regprocedure, defaults int) ON COMMIT DROP;
INSERT INTO family_rpc VALUES
  ('public.api_create_dependent_patient(text,text,text,date,text)',1),
  ('public.api_grant_family_proxy(text,text,boolean)',2),
  ('public.api_revoke_family_proxy(uuid)',0),
  ('public.api_list_my_family_care()',0);
SELECT ok(bool_and(p.prorettype = 'jsonb'::regtype AND NOT p.proretset AND p.pronargdefaults = r.defaults
  AND p.provolatile = 'v' AND p.prosecdef AND l.lanname = 'plpgsql'
  AND EXISTS (SELECT 1 FROM unnest(p.proconfig) cfg WHERE cfg IN ('search_path=""','search_path='))
  AND p.prosrc ~* 'perform[[:space:]]+authz[.]rate_limit[[:space:]]*[(]'),
  'all four RPCs have the contracted signatures, security settings and direct rate limiters')
FROM family_rpc r JOIN pg_proc p ON p.oid = r.fn JOIN pg_language l ON l.oid = p.prolang;
SELECT ok(bool_and(has_function_privilege('authenticated',p.oid,'EXECUTE')
  AND NOT has_function_privilege('anon',p.oid,'EXECUTE')
  AND NOT EXISTS (SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a
                  WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')),
  'authenticated clients can execute each RPC and PUBLIC and anon cannot')
FROM family_rpc r JOIN pg_proc p ON p.oid = r.fn;

SELECT ok(EXISTS (SELECT 1 FROM auth.users u WHERE u.id = f.inactive_uid)
          AND authz.is_active(f.inactive_uid) IS NOT TRUE,
  'inactive fixture has an authentication identity and no active Wumi account') FROM pg_temp.family_fixture f;

SET LOCAL ROLE authenticated;
SELECT pg_temp.family_sign_in(NULL);
SELECT throws_ok($$SELECT public.api_create_dependent_patient(NULL,NULL,NULL,NULL)$$,
  'P0001','not_authenticated','creating a dependent requires a subject');
SELECT throws_ok($$SELECT public.api_grant_family_proxy(NULL)$$,
  'P0001','not_authenticated','granting a proxy requires a subject');
SELECT throws_ok($$SELECT public.api_revoke_family_proxy(NULL)$$,
  'P0001','not_authenticated','revoking a proxy requires a subject');
SELECT throws_ok($$SELECT public.api_list_my_family_care()$$,
  'P0001','not_authenticated','family list requires a subject');
SELECT pg_temp.family_sign_in(inactive_uid) FROM pg_temp.family_fixture;
SELECT throws_ok($$SELECT public.api_create_dependent_patient('No','Access','other',CURRENT_DATE)$$,
  'P0001','not_authorized','inactive caller cannot create a dependent');
SELECT throws_ok($$SELECT public.api_list_my_family_care()$$,
  'P0001','not_authorized','inactive caller cannot read a roster');
SELECT pg_temp.family_sign_in(stranger_uid) FROM pg_temp.family_fixture;
SELECT throws_ok($$SELECT public.api_grant_family_proxy('w8_carer@test.wumi')$$,
  'P0001','not_authorized','an active user without an owned chart cannot delegate one');
SELECT is(public.api_list_my_family_care(),'{"dependents":[],"caregivers":[]}'::jsonb,
  'an unrelated active caller starts with both empty arrays');
SELECT pg_temp.family_sign_in(legacy_proxy_uid) FROM pg_temp.family_fixture;
SELECT ok(pg_temp.is_proxy(owner_alias) IS TRUE AND pg_temp.is_proxy(owner_chart) IS FALSE,
  'a pre-merge link grants proxy authority on the alias alone') FROM pg_temp.family_fixture;
SELECT is(public.api_list_my_family_care(),'{"dependents":[],"caregivers":[]}'::jsonb,
  'an alias-only proxy receives no roster demographics for either chart');
SELECT throws_ok($$SELECT public.api_get_patient_health_analytics(owner_alias,30) FROM pg_temp.family_fixture$$,
  'P0001','not_authorized','an alias-only grant cannot read analytics resolved to the surviving chart');
UPDATE pg_temp.family_fixture SET revoked = public.api_revoke_family_proxy(legacy_link);
SELECT ok(revoked->>'relationship_id' = legacy_link::text AND revoked->>'status' = 'inactive'
  AND pg_temp.is_proxy(owner_alias) IS FALSE,
  'the historical proxy can self-leave and the alias no longer grants authority') FROM pg_temp.family_fixture;

-- Create a child chart and grant a second caregiver access to the owner's own chart.
SELECT pg_temp.family_sign_in(owner_uid) FROM pg_temp.family_fixture;
SELECT throws_ok($$SELECT public.api_create_dependent_patient('  ','Family','female',CURRENT_DATE)$$,
  'P0001','invalid_argument','blank given name is refused');
SELECT throws_ok($$SELECT public.api_create_dependent_patient('Name',' ','female',CURRENT_DATE)$$,
  'P0001','invalid_argument','blank family name is refused');
SELECT throws_ok($$SELECT public.api_create_dependent_patient('Name','Family','invalid',CURRENT_DATE)$$,
  'P0001','invalid_argument','unsupported gender is refused');
SELECT throws_ok($$SELECT public.api_create_dependent_patient('Name','Family','other',CURRENT_DATE+1)$$,
  'P0001','invalid_argument','future birth date is refused');
SELECT throws_ok($$SELECT public.api_create_dependent_patient('Name','Family','other',DATE '1899-12-31')$$,
  'P0001','invalid_argument','birth date before 1900 is refused');
SELECT throws_ok($$SELECT public.api_create_dependent_patient('Name','Family','other',CURRENT_DATE,'friend')$$,
  'P0001','invalid_argument','unsupported relationship is refused');
UPDATE pg_temp.family_fixture SET child = public.api_create_dependent_patient(
  p_given_name => 'Asha', p_family_name => 'Family', p_gender => 'female', p_birth_date => DATE '2021-05-14');
SELECT ok(pg_temp.is_proxy((child->>'patient_id')::uuid),
  'existing proxy authority immediately recognizes the creator') FROM pg_temp.family_fixture;
UPDATE pg_temp.family_fixture SET analytics = public.api_get_patient_health_analytics((child->>'patient_id')::uuid,14);
SELECT ok(analytics->>'patient_id' = child->>'patient_id' AND analytics->'window_days' = '14'::jsonb
  AND analytics ?& ARRAY['summary','vitals','lab_trends','privacy_pulse'],
  'parent receives the dependent’s chart and requested window in the health analytics response') FROM pg_temp.family_fixture;

SELECT throws_ok($$SELECT public.api_grant_family_proxy('  ')$$,
  'P0001','invalid_argument','grant rejects blank email');
SELECT throws_ok($$SELECT public.api_grant_family_proxy('w8_carer@test.wumi','friend')$$,
  'P0001','invalid_argument','grant validates the relationship');
SELECT throws_ok($$SELECT public.api_grant_family_proxy(' W8_OWNER@TEST.WUMI ')$$,
  'P0001','invalid_argument','owner cannot grant proxy access to themselves');
SELECT throws_ok($$SELECT public.api_grant_family_proxy('w8_missing@test.wumi')$$,
  'P0001','not_found','a missing target returns not_found');
SELECT throws_ok($$SELECT public.api_grant_family_proxy('w8_inactive@test.wumi')$$,
  'P0001','not_found','an inactive target has the same response as a missing target');
UPDATE pg_temp.family_fixture SET proxy_grant = public.api_grant_family_proxy(' W8_CARER@TEST.WUMI ');
SELECT is(proxy_grant,jsonb_build_object('relationship_id',proxy_grant->>'relationship_id',
  'patient_id',owner_chart,'proxy_user_id',caregiver_uid,'relationship','caregiver',
  'can_manage_consents',false,'status','active'),
  'case-insensitive, trimmed grant returns exactly the active relationship with consent management disabled')
FROM pg_temp.family_fixture;
SELECT throws_ok($$SELECT public.api_grant_family_proxy('w8_carer@test.wumi','spouse',true)$$,
  'P0001','already_exists','a duplicate active grant cannot replace role or elevate consent rights');
UPDATE pg_temp.family_fixture SET roster = public.api_list_my_family_care();

-- Inspect stored rows as the fixture owner. API behavior above runs under the authenticated role.
RESET ROLE;
SELECT is(f.child,jsonb_build_object('patient_id',p.id,'relationship_id',r.id,'app_id',p.app_id,
  'given_name','Asha','family_name','Family','gender','female','birth_date',DATE '2021-05-14',
  'relationship','child','status','active'),'create returns the exact chart and relationship payload')
FROM pg_temp.family_fixture f LEFT JOIN public.patients p ON p.id = (f.child->>'patient_id')::uuid
LEFT JOIN public.patient_relationships r ON r.id = (f.child->>'relationship_id')::uuid;
SELECT ok(p.user_id IS NULL AND p.record_sharing_posture = 'private' AND NULLIF(p.app_id::text,'') IS NOT NULL
  AND r.patient_id = p.id AND r.proxy_user_id = f.owner_uid AND r.status = 'active' AND r.can_manage_consents,
  'created chart is private and unclaimed with consent management delegated to its creator')
FROM pg_temp.family_fixture f LEFT JOIN public.patients p ON p.id = (f.child->>'patient_id')::uuid
LEFT JOIN public.patient_relationships r ON r.id = (f.child->>'relationship_id')::uuid;
SELECT is(f.roster,jsonb_build_object(
  'dependents',jsonb_build_array(jsonb_build_object('relationship_id',child_link.id,'patient_id',p.id,
    'app_id',p.app_id,'full_name','Asha Family','given_name','Asha','family_name','Family','gender','female',
    'birth_date',DATE '2021-05-14','relationship','child','can_manage_consents',true,'status','active',
    'created_at',child_link.created_at)),
  'caregivers',jsonb_build_array(jsonb_build_object('relationship_id',grant_link.id,'proxy_user_id',f.caregiver_uid,
    'caregiver_name','Test Caregiver','relationship','caregiver','can_manage_consents',false,'status','active',
    'created_at',grant_link.created_at))),'roster returns the exact dependent and caregiver envelopes on the correct sides')
FROM pg_temp.family_fixture f LEFT JOIN public.patients p ON p.id = (f.child->>'patient_id')::uuid
LEFT JOIN public.patient_relationships child_link ON child_link.id = (f.child->>'relationship_id')::uuid
LEFT JOIN public.patient_relationships grant_link ON grant_link.id = (f.proxy_grant->>'relationship_id')::uuid;
UPDATE pg_temp.family_fixture f SET prior_reads = (
  SELECT count(*) FROM pg_temp.family_analytics_reads a WHERE a.actor_uid = f.caregiver_uid
);

SET LOCAL ROLE authenticated;
SELECT pg_temp.family_sign_in(caregiver_uid) FROM pg_temp.family_fixture;
SELECT ok(pg_temp.is_proxy(owner_chart) AND NOT pg_temp.is_proxy(owner_alias)
  AND NOT pg_temp.is_proxy((child->>'patient_id')::uuid),
  'the proxy helper recognizes the exact granted chart and excludes aliases and the owner’s dependents')
FROM pg_temp.family_fixture;
UPDATE pg_temp.family_fixture SET analytics = public.api_get_patient_health_analytics(owner_alias,30);
SELECT ok(analytics->'patient_id' = to_jsonb(owner_chart) AND analytics->'window_days' = '30'::jsonb
  AND analytics ?& ARRAY['summary','vitals','lab_trends','privacy_pulse'],
  'analytics resolves the alias to the authorized root and returns the requested window') FROM pg_temp.family_fixture;
RESET ROLE;
SELECT ok((SELECT count(*) FROM pg_temp.family_analytics_reads a WHERE a.actor_uid = f.caregiver_uid) = f.prior_reads + 1
  AND EXISTS (SELECT 1 FROM pg_temp.family_analytics_reads a
              WHERE a.actor_uid = f.caregiver_uid AND a.chart_key = f.owner_chart::text),
  'one successful proxy analytics call writes exactly one READ against the canonical patient')
FROM pg_temp.family_fixture f;
SET LOCAL ROLE authenticated;
UPDATE pg_temp.family_fixture SET roster = public.api_list_my_family_care();
SELECT ok((roster->'dependents'->0->>'patient_id')::uuid = owner_chart AND roster->'caregivers' = '[]'::jsonb,
  'a caregiver without an owned chart sees the delegated chart on their dependent list') FROM pg_temp.family_fixture;
RESET ROLE;
SELECT is((SELECT jsonb_agg(jsonb_build_object('chart',a.row_pk::text,'payload',a.new_data))
  FROM authz.audit_log a WHERE a.actor_uid = f.caregiver_uid AND a.table_name = 'patients'
    AND a.action = 'READ' AND a.new_data->>'op' = 'list_my_family_care'),
  jsonb_build_array(jsonb_build_object('chart',f.owner_chart,'payload','{"op":"list_my_family_care"}'::jsonb)),
  'one roster read audits the canonical chart and stores only the operation in the payload')
FROM pg_temp.family_fixture f;
SET LOCAL ROLE authenticated;
SELECT pg_temp.family_sign_in(stranger_uid) FROM pg_temp.family_fixture;
SELECT throws_ok($$SELECT public.api_revoke_family_proxy((proxy_grant->>'relationship_id')::uuid)
  FROM pg_temp.family_fixture$$,'P0001','not_authorized','third party cannot revoke an existing relationship');
SELECT throws_ok($$SELECT public.api_revoke_family_proxy(missing_id) FROM pg_temp.family_fixture$$,
  'P0001','not_authorized','missing relationship gives the same third-party refusal');
SELECT is(public.api_list_my_family_care(),'{"dependents":[],"caregivers":[]}'::jsonb,
  'third-party roster discloses neither the new child nor the caregiver');

SELECT pg_temp.family_sign_in(owner_uid) FROM pg_temp.family_fixture;
UPDATE pg_temp.family_fixture SET revoked = public.api_revoke_family_proxy((proxy_grant->>'relationship_id')::uuid);
SELECT is(public.api_list_my_family_care()->'caregivers','[]'::jsonb,
  'owner revocation immediately removes the active caregiver');
SELECT throws_ok($$SELECT public.api_revoke_family_proxy((proxy_grant->>'relationship_id')::uuid)
  FROM pg_temp.family_fixture$$,'P0001','invalid_state','authorized double revocation is refused');
RESET ROLE;
SELECT is(f.revoked,jsonb_build_object('relationship_id',r.id,'status','inactive','revoked_at',r.revoked_at),
  'revoke response contains exactly the stored relationship, status and timestamp')
FROM pg_temp.family_fixture f LEFT JOIN public.patient_relationships r ON r.id = (f.proxy_grant->>'relationship_id')::uuid;
SELECT ok(r.status = 'inactive' AND r.revoked_by = f.owner_uid AND r.revoked_at IS NOT NULL,
  'inactive row retains owner revocation attribution')
FROM pg_temp.family_fixture f LEFT JOIN public.patient_relationships r ON r.id = (f.proxy_grant->>'relationship_id')::uuid;

SET LOCAL ROLE authenticated;
SELECT pg_temp.family_sign_in(caregiver_uid) FROM pg_temp.family_fixture;
SELECT ok(pg_temp.is_proxy(owner_chart) IS FALSE,'revocation removes proxy authority') FROM pg_temp.family_fixture;
SELECT throws_ok($$SELECT public.api_get_patient_health_analytics(owner_alias,30) FROM pg_temp.family_fixture$$,
  'P0001','not_authorized','revocation removes analytics access to the formerly delegated private chart');
RESET ROLE;
SELECT is((SELECT count(*) FROM pg_temp.family_analytics_reads a WHERE a.actor_uid = f.caregiver_uid),
  f.prior_reads + 1,'the denied analytics request does not add a successful chart-read audit') FROM pg_temp.family_fixture f;
SET LOCAL ROLE authenticated;
SELECT is(public.api_list_my_family_care(),'{"dependents":[],"caregivers":[]}'::jsonb,
  'revoked caregiver no longer sees the chart');
SELECT pg_temp.family_sign_in(owner_uid) FROM pg_temp.family_fixture;
UPDATE pg_temp.family_fixture SET second_grant = public.api_grant_family_proxy('w8_carer@test.wumi','spouse',true);
SELECT ok(second_grant @> '{"status":"active","relationship":"spouse","can_manage_consents":true}'::jsonb,
  'owner can regrant with an explicit relationship and consent rights') FROM pg_temp.family_fixture;
SELECT pg_temp.family_sign_in(caregiver_uid) FROM pg_temp.family_fixture;
UPDATE pg_temp.family_fixture SET revoked = public.api_revoke_family_proxy((second_grant->>'relationship_id')::uuid);
SELECT ok(pg_temp.is_proxy(owner_chart) IS FALSE,'proxy can leave without the owner') FROM pg_temp.family_fixture;
RESET ROLE;
SELECT ok(r.status = 'inactive' AND r.revoked_by = f.caregiver_uid AND r.revoked_at IS NOT NULL,
  'self-leave is attributed to the proxy')
FROM pg_temp.family_fixture f LEFT JOIN public.patient_relationships r ON r.id = (f.second_grant->>'relationship_id')::uuid;

-- Fill all twelve slots under a separate identity, then free one and create again.
SET LOCAL ROLE authenticated;
SELECT pg_temp.family_sign_in(cap_uid) FROM pg_temp.family_fixture;
DO $cap$
BEGIN
  FOR i IN 1..12 LOOP
    PERFORM public.api_create_dependent_patient('Test ' || chr(64+i),'Capacity','unknown',DATE '1900-01-01','guardian');
  END LOOP;
END;
$cap$;
SELECT is(jsonb_array_length(public.api_list_my_family_care()->'dependents'),12,
  'an active account can create twelve dependents, including the earliest allowed birth date');
SELECT throws_ok($$SELECT public.api_create_dependent_patient(missing_id::text,'Capacity','other',CURRENT_DATE)
  FROM pg_temp.family_fixture$$,'P0001','limit_exceeded','thirteenth active dependent is refused');
DO $replace_link$
BEGIN
  PERFORM public.api_revoke_family_proxy((public.api_list_my_family_care()->'dependents'->0->>'relationship_id')::uuid);
  PERFORM public.api_create_dependent_patient('New slot','Capacity','male',CURRENT_DATE);
END;
$replace_link$;
SELECT is(jsonb_array_length(public.api_list_my_family_care()->'dependents'),12,
  'inactive links free a slot and a newborn can be added');
RESET ROLE;
SELECT ok(NOT EXISTS (SELECT 1 FROM public.patients p WHERE p.given_name = f.missing_id::text),
  'the failed thirteenth creation leaves no orphan patient record') FROM pg_temp.family_fixture f;
SELECT * FROM finish();
ROLLBACK;
