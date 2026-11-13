-- G-06 (ADR-0012) — merging two records for one person: who may, what it does, what it refuses,
-- and that undo is one column going back to NULL.
--
-- Self-contained fixtures: the seed has no duplicate, and inventing one in the seed would put a
-- half-merged pair in front of every demo.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(19);

-- ── Fixtures ──────────────────────────────────────────────────────────────────────────────────────
-- One clinic. An administrator who holds patient.merge there, a doctor who does not, and two records
-- for the same person: the survivor carries a live encounter (which is what makes it readable at all,
-- per authz.has_patient_access branch 2), the duplicate is a bare registration nobody has treated —
-- the ordinary shape of a duplicate.
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','9b000000-0000-0000-0000-000000000001','authenticated','authenticated','merge_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','9b000000-0000-0000-0000-000000000002','authenticated','authenticated','merge_doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','9b000000-0000-0000-0000-000000000003','authenticated','authenticated','merge_other@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('9a000000-0000-0000-0000-000000000001','Merge Test — Clinic','clinic');

INSERT INTO public.facility_memberships (id, user_id, facility_id, role) VALUES
  ('9c000000-0000-0000-0000-000000000001','9b000000-0000-0000-0000-000000000001','9a000000-0000-0000-0000-000000000001','clinic_admin'),
  ('9c000000-0000-0000-0000-000000000002','9b000000-0000-0000-0000-000000000002','9a000000-0000-0000-0000-000000000001','doctor'),
  ('9c000000-0000-0000-0000-000000000003','9b000000-0000-0000-0000-000000000003','9a000000-0000-0000-0000-000000000001','doctor');

INSERT INTO public.patients (id, app_id, card_token, given_name, family_name, gender, birth_date, managing_organization)
VALUES
  ('9d000000-0000-0000-0000-000000000001','MRG-SURVIVOR','tok-mrg-survivor','Ayesha','Khan','female','1990-04-02','9a000000-0000-0000-0000-000000000001'),
  ('9d000000-0000-0000-0000-000000000002','MRG-DUPLICATE','tok-mrg-duplicate','Aysha','Khan','female','1990-04-02','9a000000-0000-0000-0000-000000000001'),
  ('9d000000-0000-0000-0000-000000000003','MRG-CLAIMED-A','tok-mrg-claimed-a','Bilal','Ahmed','male','1985-01-01','9a000000-0000-0000-0000-000000000001'),
  ('9d000000-0000-0000-0000-000000000004','MRG-CLAIMED-B','tok-mrg-claimed-b','Bilal','Ahmad','male','1985-01-01','9a000000-0000-0000-0000-000000000001');

-- Two separate claimed accounts: two real people, two logins. Not a clerical duplicate.
UPDATE public.patients SET user_id = '9b000000-0000-0000-0000-000000000002' WHERE id = '9d000000-0000-0000-0000-000000000003';
UPDATE public.patients SET user_id = '9b000000-0000-0000-0000-000000000003' WHERE id = '9d000000-0000-0000-0000-000000000004';

-- The survivor's live encounter — the treatment relationship that makes it readable to the clinic team.
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('9e000000-0000-0000-0000-000000000001','9d000000-0000-0000-0000-000000000001',
        '9a000000-0000-0000-0000-000000000001','in-progress','AMB', now(), '9b000000-0000-0000-0000-000000000002');

-- ── (1) SETUP: the admin can see the survivor and holds the permission ───────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub','9b000000-0000-0000-0000-000000000001')::text, true);
SELECT ok(
  (SELECT authz.has_permission('patient.merge','9a000000-0000-0000-0000-000000000001')),
  '(1) SETUP: the administrator holds patient.merge at the clinic');

-- ── (2)-(4) REFUSALS ─────────────────────────────────────────────────────────────────────────────
SELECT throws_ok(
  $$SELECT public.api_merge_patient('9d000000-0000-0000-0000-000000000001',
                                    '9d000000-0000-0000-0000-000000000001', 'typo')$$,
  'P0001', 'merge_self',
  '(2) DENY: a record cannot be merged into itself');

SELECT throws_ok(
  $$SELECT public.api_merge_patient('9d000000-0000-0000-0000-000000000002',
                                    '9d000000-0000-0000-0000-000000000001', '  ')$$,
  'P0001', 'reason_required',
  '(3) DENY: a merge without a stated reason is refused — the reason is the only thing a reviewer can check');

SELECT throws_ok(
  $$SELECT public.api_merge_patient('9d000000-0000-0000-0000-000000000003',
                                    '9d000000-0000-0000-0000-000000000004', 'same person')$$,
  'P0001', 'merge_two_claimed_records',
  '(4) DENY: two claimed accounts are two people with two logins, not a clerical duplicate');

-- ── (5) A doctor holds no patient.merge ─────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  json_build_object('sub','9b000000-0000-0000-0000-000000000002')::text, true);
SELECT throws_ok(
  $$SELECT public.api_merge_patient('9d000000-0000-0000-0000-000000000002',
                                    '9d000000-0000-0000-0000-000000000001', 'same person')$$,
  'P0001', 'not_authorized',
  '(5) DENY: a clinician without patient.merge cannot merge, even with both records on screen');

-- ── (6)-(8) THE MERGE ITSELF ────────────────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub','9b000000-0000-0000-0000-000000000001')::text, true);
SELECT is(
  public.api_merge_patient('9d000000-0000-0000-0000-000000000002',
                           '9d000000-0000-0000-0000-000000000001', 'same CNIC, name misspelt at desk 2')
    ->> 'merged',
  'true',
  '(6) ALLOW: an administrator merges the duplicate into the survivor');

-- Read as the migration role: patients RLS does not show an administrator another patient's row.
RESET ROLE;
SELECT is(
  (SELECT merged_into FROM public.patients WHERE id = '9d000000-0000-0000-0000-000000000002'),
  '9d000000-0000-0000-0000-000000000001'::uuid,
  '(7) the duplicate now points at the survivor');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  json_build_object('sub','9b000000-0000-0000-0000-000000000001')::text, true);

SELECT is(
  public.patient_root('9d000000-0000-0000-0000-000000000002'),
  '9d000000-0000-0000-0000-000000000001'::uuid,
  '(8) patient_root resolves the duplicate to the survivor');

-- ── (9) A merged record cannot be merged again — that is how a chain starts ─────────────────────
SELECT throws_ok(
  $$SELECT public.api_merge_patient('9d000000-0000-0000-0000-000000000002',
                                    '9d000000-0000-0000-0000-000000000001', 'again')$$,
  'P0001', 'patient_merged',
  '(9) DENY: an already-merged record cannot be merged again');

-- ── (10) …and a chain that got in some other way is refused, not walked ─────────────────────────
RESET ROLE;
UPDATE public.patients SET merged_into = '9d000000-0000-0000-0000-000000000002',
                           merged_at = now(), merged_by = '9b000000-0000-0000-0000-000000000001'
 WHERE id = '9d000000-0000-0000-0000-000000000003';
SELECT throws_ok(
  $$SELECT public.patient_root('9d000000-0000-0000-0000-000000000003')$$,
  'P0001', 'merge_chain',
  '(10) DENY: A→B→C raises merge_chain instead of resolving silently');
UPDATE public.patients SET merged_into = NULL, merged_at = NULL, merged_by = NULL
 WHERE id = '9d000000-0000-0000-0000-000000000003';

-- ── (11) A write addressed to a merged record is refused, not redirected ────────────────────────
SELECT throws_ok(
  $$INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, recorded_by)
    VALUES ('9e000000-0000-0000-0000-000000000002','9d000000-0000-0000-0000-000000000002',
            '9a000000-0000-0000-0000-000000000001','in-progress','AMB','9b000000-0000-0000-0000-000000000002')$$,
  'P0001', 'patient_merged',
  '(11) DENY: a new encounter on the merged record is refused — a stale tab must not append to another patient');

-- ── (12)-(14) A RESOLVED READ STILL SEES EVERYTHING ─────────────────────────────────────────────
-- The duplicate carries its own identifier; the survivor carries the visit. Neither may vanish.
RESET ROLE;
INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
VALUES ('9d000000-0000-0000-0000-000000000002', 'cnic', 'urn:pk:nadra:cnic',
        authz.encrypt_phi('35202-9999999-9'), authz.cnic_blind_index('35202-9999999-9'));
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  json_build_object('sub','9b000000-0000-0000-0000-000000000001')::text, true);

SELECT is(
  public.api_get_patient_record('9d000000-0000-0000-0000-000000000002') ->> 'id',
  '9d000000-0000-0000-0000-000000000001',
  '(12) asking for the merged record answers with the survivor');

SELECT ok(
  (public.api_get_patient_record('9d000000-0000-0000-0000-000000000002') -> 'identifiers')
    @> '[{"type":"cnic"}]',
  '(13) the CNIC recorded on the duplicate is still visible on the merged record');

SELECT ok(
  EXISTS (
    SELECT 1 FROM public.api_list_patient_encounters('9d000000-0000-0000-0000-000000000002') e
     WHERE e.id = '9e000000-0000-0000-0000-000000000001'),
  '(14) listing visits by the merged id returns the survivor''s visit — the chart is not half a chart');

-- ── (15)-(16) FINDING THE DUPLICATE, WITHOUT WIDENING THE CLINICAL LOOKUP ────────────────────────
SELECT is(
  public.api_find_patient_for_merge('MRG-DUPLICATE') ->> 'id',
  '9d000000-0000-0000-0000-000000000002',
  '(15) an administrator resolves a duplicate by app id — the lookup api_lookup_patient refuses them');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  json_build_object('sub','9b000000-0000-0000-0000-000000000002')::text, true);
SELECT throws_ok(
  $$SELECT public.api_find_patient_for_merge('MRG-DUPLICATE')$$,
  'P0001', 'not_authorized',
  '(16) DENY: a clinician without patient.merge cannot use the merge lookup either');

-- ── (17)-(19) UNMERGE ───────────────────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  json_build_object('sub','9b000000-0000-0000-0000-000000000001')::text, true);
SELECT throws_ok(
  $$SELECT public.api_unmerge_patient('9d000000-0000-0000-0000-000000000001', 'not merged')$$,
  'P0001', 'not_merged',
  '(17) DENY: unmerge on a record that was never merged');

SELECT is(
  public.api_unmerge_patient('9d000000-0000-0000-0000-000000000002', 'wrong Ayesha — two patients')
    ->> 'unmerged',
  'true',
  '(18) ALLOW: the administrator undoes the merge');

SELECT is(
  public.patient_root('9d000000-0000-0000-0000-000000000002'),
  '9d000000-0000-0000-0000-000000000002'::uuid,
  '(19) after unmerge the record resolves to itself again — nothing was lost on the way');

SELECT * FROM finish();
ROLLBACK;
