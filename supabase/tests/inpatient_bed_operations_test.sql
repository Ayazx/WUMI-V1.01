BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(21);

INSERT INTO public.organizations(id,name,legal_registration_no,verification_status)
VALUES ('24900000-0000-0000-0000-000000000001','Synthetic Hospital Operator','SYNTHETIC-249','verified');
INSERT INTO public.facilities(id, name, type, organization_id)
VALUES ('24900000-0000-0000-0000-000000000002','Synthetic Hospital A','hospital','24900000-0000-0000-0000-000000000001'),
  ('24900000-0000-0000-0000-000000000003','Synthetic Hospital B','hospital','24900000-0000-0000-0000-000000000001');
INSERT INTO public.facility_memberships(user_id,facility_id,role)
SELECT id,'24900000-0000-0000-0000-000000000002','doctor' FROM auth.users WHERE email='doctor@wumihealth.dev';
INSERT INTO authz.user_permission_overrides(user_id,permission,effect,facility_id)
SELECT id,'inpatient.configure','grant','24900000-0000-0000-0000-000000000002'
FROM auth.users WHERE email='doctor@wumihealth.dev';
INSERT INTO public.encounters(id, patient_id, organization_id, status, class_code, period_start, recorded_by)
SELECT '24900000-0000-0000-0000-000000000004','e0000000-0000-0000-0000-0000000000d1',
  '24900000-0000-0000-0000-000000000002','in-progress','AMB',now(),id
FROM auth.users WHERE email='doctor@wumihealth.dev';
SELECT set_config('request.jwt.claims',
  json_build_object('sub',(SELECT id FROM auth.users WHERE email='doctor@wumihealth.dev'))::text,true);

SET LOCAL ROLE authenticated;
SELECT set_config('wumi.bed_a',public.api_inpatient_bed_set(
  '24900000-0000-0000-0000-000000000002',NULL,'Medical','Bed A',true)::text,true);
SELECT set_config('wumi.bed_b',public.api_inpatient_bed_set(
  '24900000-0000-0000-0000-000000000002',NULL,'Medical','Bed B',true)::text,true);
SELECT is(jsonb_array_length(public.api_get_inpatient_board('24900000-0000-0000-0000-000000000002')->'beds'),2,
  'A scoped configuration grant can create and view two beds');
SELECT is(jsonb_array_length(public.api_get_inpatient_board('24900000-0000-0000-0000-000000000002')->'sources'),0,
  'A config-only role sees no clinical admission candidates');
SELECT throws_ok($$SELECT public.api_get_inpatient_board('24900000-0000-0000-0000-000000000003')$$,
  'P0001','not_authorized','Another hospital board remains unavailable');
SELECT throws_ok(format($$SELECT public.api_apply_inpatient_transition(
  '24900000-0000-0000-0000-000000000002','admit','24900000-0000-0000-0000-000000000005',
  '24900000-0000-0000-0000-000000000004',p_bed_id=>%L,p_confirmed=>true)$$,current_setting('wumi.bed_a')),
  'P0001','not_authorized','Doctor membership alone cannot admit without delegated inpatient authority');

RESET ROLE;
INSERT INTO authz.user_permission_overrides(user_id,permission,effect,facility_id)
SELECT id,'inpatient.operate','grant','24900000-0000-0000-0000-000000000002'
FROM auth.users WHERE email='doctor@wumihealth.dev';
SET LOCAL ROLE authenticated;

SELECT throws_ok(format($$SELECT public.api_apply_inpatient_transition(
  '24900000-0000-0000-0000-000000000002','admit','24900000-0000-0000-0000-000000000005',
  '24900000-0000-0000-0000-000000000004',p_bed_id=>%L)$$,current_setting('wumi.bed_a')),
  'P0001','invalid_argument','Admission requires explicit verification and confirmation');
SELECT set_config('wumi.adt_stay',(public.api_apply_inpatient_transition(
  '24900000-0000-0000-0000-000000000002','admit','24900000-0000-0000-0000-000000000005',
  '24900000-0000-0000-0000-000000000004',p_bed_id=>current_setting('wumi.bed_a')::uuid,p_confirmed=>true
)->>'id'),true);
SELECT is(public.api_apply_inpatient_transition('24900000-0000-0000-0000-000000000002','admit',
  '24900000-0000-0000-0000-000000000005','24900000-0000-0000-0000-000000000004',
  p_bed_id=>current_setting('wumi.bed_a')::uuid,p_confirmed=>true)->>'id',current_setting('wumi.adt_stay'),
  'Admission retry with the same request reuses the same stay');
SELECT throws_ok(format($$SELECT public.api_apply_inpatient_transition(
  '24900000-0000-0000-0000-000000000002','admit','24900000-0000-0000-0000-000000000005',
  '24900000-0000-0000-0000-000000000004',p_bed_id=>%L,p_confirmed=>true)$$,current_setting('wumi.bed_b')),
  'P0001','idempotency_conflict','Changed destination cannot reuse the admission request');
SELECT is(public.api_get_inpatient_board('24900000-0000-0000-0000-000000000002')->'beds'->0->>'occupied','true',
  'First bed is occupied');
SELECT throws_ok(format($$SELECT public.api_inpatient_bed_set(
  '24900000-0000-0000-0000-000000000002',%L,NULL,NULL,false,true)$$,current_setting('wumi.bed_a')),
  'P0001','inpatient_bed_occupied','An occupied bed cannot be taken out of service');
SELECT throws_ok(format($$SELECT public.api_apply_inpatient_transition(
  '24900000-0000-0000-0000-000000000002','admit','24900000-0000-0000-0000-000000000006',
  '24900000-0000-0000-0000-000000000004',p_bed_id=>%L,p_confirmed=>true)$$,current_setting('wumi.bed_b')),
  'P0001','inpatient_stay_exists','The same patient cannot occupy two beds at this hospital');

SELECT throws_ok(format($$SELECT public.api_apply_inpatient_transition(
  '24900000-0000-0000-0000-000000000002','discharge','24900000-0000-0000-0000-000000000007',
  p_stay_id=>%L,p_expected_version=>1,p_confirmed=>true)$$,current_setting('wumi.adt_stay')),
  'P0001','inpatient_discharge_note_required','Bed release is refused while the visit is unsigned');
SELECT is(public.api_apply_inpatient_transition('24900000-0000-0000-0000-000000000002','transfer',
  '24900000-0000-0000-0000-000000000008',p_stay_id=>current_setting('wumi.adt_stay')::uuid,
  p_bed_id=>current_setting('wumi.bed_b')::uuid,p_expected_version=>1,p_confirmed=>true)->>'version','2',
  'A confirmed transfer increments the version');
SELECT throws_ok(format($$SELECT public.api_apply_inpatient_transition(
  '24900000-0000-0000-0000-000000000002','transfer','24900000-0000-0000-0000-000000000009',
  p_stay_id=>%L,p_bed_id=>%L,p_expected_version=>1,p_confirmed=>true)$$,
  current_setting('wumi.adt_stay'),current_setting('wumi.bed_a')),'P0001','conflict',
  'A competing transfer with the old version cannot overwrite the new destination');
SELECT is(public.api_get_inpatient_board('24900000-0000-0000-0000-000000000002')->'beds'->0->>'occupied','false',
  'Previous bed is released in the transfer transaction');
SELECT set_config('wumi.adt_visit',public.api_get_inpatient_board('24900000-0000-0000-0000-000000000002')
  ->'beds'->1->'stay'->>'encounter_id',true);
RESET ROLE;
SELECT is((SELECT class_code FROM public.encounters WHERE id=current_setting('wumi.adt_visit')::uuid),'IMP',
  'The inpatient stay is tied to a real inpatient encounter');
SELECT is((SELECT e.status FROM public.episode_of_care e JOIN authz.inpatient_stays s ON s.episode_id=e.id
  WHERE s.id=current_setting('wumi.adt_stay')::uuid),'active','Its linked clinical episode is active');
SELECT throws_ok(format('UPDATE public.encounters SET class_code=%L WHERE id=%L','AMB',current_setting('wumi.adt_visit')),
  'P0001','inpatient_link_is_immutable','Generic edit cannot detach inpatient encounter classification');

SET LOCAL ROLE authenticated;
SELECT throws_ok(format('SELECT public.api_finalize_encounter(%L)',current_setting('wumi.adt_visit')),
  'P0001','inpatient_discharge_note_required','An open stay''s encounter cannot be signed without a note');
SELECT public.api_save_encounter(p_patient_id=>'e0000000-0000-0000-0000-0000000000d1',
  p_organization_id=>'24900000-0000-0000-0000-000000000002',p_class_code=>'IMP',
  p_note=>'Synthetic clinician-authored discharge note',p_encounter_id=>current_setting('wumi.adt_visit')::uuid);
SELECT public.api_finalize_encounter(current_setting('wumi.adt_visit')::uuid);
SELECT public.api_record_discharge_med_reconciliation(
  '24900000-0000-0000-0000-000000000002',
  current_setting('wumi.adt_stay')::uuid,
  '{}'::jsonb,
  true,
  '24900000-0000-0000-0000-000000000099'
);
SELECT is(public.api_apply_inpatient_transition('24900000-0000-0000-0000-000000000002','discharge',
  '24900000-0000-0000-0000-000000000007',p_stay_id=>current_setting('wumi.adt_stay')::uuid,
  p_expected_version=>2,p_confirmed=>true)->>'version','3',
  'Final inpatient note unlocks the clinical actor’s explicit discharge');
SELECT is(public.api_get_inpatient_board('24900000-0000-0000-0000-000000000002')->'beds'->1->>'occupied','false',
  'Discharge releases the occupied bed');
RESET ROLE;
SELECT is((SELECT e.status FROM public.episode_of_care e JOIN authz.inpatient_stays s ON s.episode_id=e.id
  WHERE s.id=current_setting('wumi.adt_stay')::uuid),'finished','Discharge closes the linked clinical episode');
SELECT * FROM finish();
ROLLBACK;
