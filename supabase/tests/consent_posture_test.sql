-- ════════════════════════════════════════════════════════════════════════════
-- Phase-4 · CONSENT POSTURE gate (ENC-03 / D4-13) — the phase's HIGHEST-priority
-- new privacy surface. Greened in TWO waves:
--   • Plan 04-03 (…0059) greens the AUDITED point-of-care READ + the Private
--     facility-scoping + vault exclusion of api_get_clinician_summary (below).
--   • Plan 04-09 (…0065) greens the has_patient_access POSTURE branch + the
--     record_shares per-item blocklist (still skip-gated at the bottom).
-- ════════════════════════════════════════════════════════════════════════════
-- Seam anchors (1,2) confirm the substrate; (3,4) assert the Plan-09 state
-- (record_shares / record_sharing_posture) does NOT exist yet — both STILL true
-- after Plan 04-03 (…0059 references neither, T-04-46), so this file passes today
-- and the DEFAULT `supabase test db` suite stays GREEN.
--
-- Plan 04-03 (…0059) invariants proven below (RESEARCH §Pattern 4):
--   • api_get_clinician_summary AUDITS the cross-actor read, reusing the open's
--     correlation id → exactly ONE correlated READ (Review MEDIUM / D4-10).
--   • A vaulted row is EXCLUDED from the projection (D4-13 / …0055 is_vault_blocked).
--   • Under Private + NO explicit consent, a NON-consented category is facility-
--     scoped to the caller's ACTIVE facility (a cross-facility row is hidden);
--     an explicit category consent WIDENS it to every facility (consensus HIGH #3).
--
-- Plan 04-09 invariants (skip-gated at the bottom, each names Plan 09):
--   • has_patient_access Open-posture branch: a TREATING provider sees the whole
--     record; a NON-treating app provider under Open is STILL denied.
--   • record_shares.share_state='hidden' excludes an item; a vaulted item stays
--     hidden under Open unless share_state='revealed' (is_vault_blocked orthogonal).
--
-- JWT context per test user (mirrors clinical_write_rpc_test.sql):
--   SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claims', '{"sub":"<uuid>"}', true);
--   → auth.uid() inside policies/resolvers/RPCs returns that sub.
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(43);

-- ── Real anchors (Plan 09 …0065 now IN place — seams 3/4 flipped to assert existence) ─────
SELECT ok(
  EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
          WHERE n.nspname = 'authz' AND p.proname = 'has_patient_access'),
  '(1) authz.has_patient_access exists — Plan 09 added the posture branch (2b) inside it');
SELECT ok(
  to_regclass('public.patients') IS NOT NULL,
  '(2) public.patients exists — Plan 09 added the record_sharing_posture flag to it');
SELECT ok(
  to_regclass('public.record_shares') IS NOT NULL,
  '(3) public.record_shares EXISTS — Plan 09 added the per-item hide/reveal blocklist table (…0065)');
SELECT ok(
  EXISTS (SELECT 1 FROM information_schema.columns
          WHERE table_schema = 'public' AND table_name = 'patients'
            AND column_name = 'record_sharing_posture'),
  '(4) patients.record_sharing_posture EXISTS — Plan 09 added the per-patient Private/Open flag');

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 04-03 (…0059) — api_get_clinician_summary fixtures (self-contained →
-- cloud-portable; readable prefixes 55…/f5…/b5…/e5…/05…/a5… distinct from every
-- other cohort).
--   55…01  a provider doctor @ f5…01 (holds encounter.write; the active facility)
--   f5…01  the caller's ACTIVE facility · f5…02  ANOTHER (cross) facility
--   b5…01  a patient with an in-progress encounter (the treatment grant, e5…01)
--   05…01  an observation @ f5…01 (active) · 05…02  an observation @ f5…02 (cross)
--   a5…01  a provider allergy @ the active facility (shows) · a5…02  the SAME but VAULTED
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','55000000-0000-0000-0000-000000000001','authenticated','authenticated','posture.doctor@test.wumi'),
  -- 55…02: a SUSPENDED doctor @ the active facility — the is_active bypass fixture (gap-closure).
  ('00000000-0000-0000-0000-000000000000','55000000-0000-0000-0000-000000000002','authenticated','authenticated','posture.suspended@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('f5000000-0000-0000-0000-000000000001','Posture Active Facility'),
  ('f5000000-0000-0000-0000-000000000002','Posture Other Facility');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('55000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001','doctor'),
  ('55000000-0000-0000-0000-000000000002','f5000000-0000-0000-0000-000000000001','doctor');

-- Deactivate 55…02 (the trigger created it active). The schema's only non-active coarse status is
-- 'pending' (…0003 CHECK: status IN ('active','pending')) → is_active()=false. It KEEPS its f5…01
-- doctor membership, so has_patient_access branch-2 (has_facility_access — no coarse-status check)
-- would STILL let it log a READ + open the summary; ONLY is_active() refuses it. Remove that gate
-- and (12)/(13) pass.
UPDATE authz.user_coarse_roles SET status = 'pending'
  WHERE user_id = '55000000-0000-0000-0000-000000000002';

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b5000000-0000-0000-0000-000000000001', NULL, authz.issue_app_id(),
        'Posture', 'Target', 'female', '1990-02-03');

-- The in-progress encounter (the …0038 branch-2 treatment grant + the ACTIVE facility source).
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('e5000000-0000-0000-0000-000000000001','b5000000-0000-0000-0000-000000000001',
        'f5000000-0000-0000-0000-000000000001','in-progress','AMB', now(),
        '55000000-0000-0000-0000-000000000001');

-- Two observations (same LOINC) — one at the ACTIVE facility, one at the CROSS facility.
INSERT INTO public.observations
  (id, patient_id, organization_id, encounter_id, status, code_system, code_code, code_display,
   value_type, value_quantity, value_unit, effective_time)
VALUES
  ('05000000-0000-0000-0000-000000000001','b5000000-0000-0000-0000-000000000001',
   'f5000000-0000-0000-0000-000000000001','e5000000-0000-0000-0000-000000000001','final',
   'http://loinc.org','8480-6','Systolic blood pressure','quantity',130,'mmHg', now()),
  ('05000000-0000-0000-0000-000000000002','b5000000-0000-0000-0000-000000000001',
   'f5000000-0000-0000-0000-000000000002', NULL,'final',
   'http://loinc.org','8480-6','Systolic blood pressure','quantity',145,'mmHg', now() - interval '1 day')
ON CONFLICT (id) DO NOTHING;

-- Two provider allergies at the ACTIVE facility (both would show under facility-scoping); the
-- SECOND is vaulted → the vault deny must exclude it even though it is at the active facility.
INSERT INTO public.allergy_intolerances
  (id, patient_id, code_system, code_code, code_display, clinical_status, verification_status,
   asserter, recorder_user_id, recorded_date, source_encounter_id, note_cipher)
VALUES
  ('a5000000-0000-0000-0000-000000000001','b5000000-0000-0000-0000-000000000001',
   NULL, NULL, NULL, 'active','confirmed','practitioner','55000000-0000-0000-0000-000000000001',
   now(), 'e5000000-0000-0000-0000-000000000001', authz.encrypt_phi('Sulfa — hives')),
  ('a5000000-0000-0000-0000-000000000002','b5000000-0000-0000-0000-000000000001',
   NULL, NULL, NULL, 'active','confirmed','practitioner','55000000-0000-0000-0000-000000000001',
   now(), 'e5000000-0000-0000-0000-000000000001', authz.encrypt_phi('Vaulted allergy — hidden'))
ON CONFLICT (id) DO NOTHING;

-- Vault the SECOND allergy (no live grant for this patient → is_vault_blocked = true).
INSERT INTO public.vault_items (patient_id, resource_type, resource_id)
VALUES ('b5000000-0000-0000-0000-000000000001','allergy','a5000000-0000-0000-0000-000000000002')
ON CONFLICT (patient_id, resource_type, resource_id) DO NOTHING;

-- (5) The RPC exists.
SELECT has_function('public', 'api_get_clinician_summary', '(5) public.api_get_clinician_summary(uuid,uuid,text) exists (the ENC-03 audited cross-actor read)');

-- ── Act as the treating provider. Every call threads a FIXED correlation id (K) so the
--    dedup assertion below is deterministic. ────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- (6) Private + NO explicit consent → the CROSS-facility observation is hidden; only the
--     active-facility result appears (Private facility-scoping — consensus HIGH #3).
SELECT is(
  jsonb_array_length(
    (public.api_get_clinician_summary(
       'b5000000-0000-0000-0000-000000000001',
       'a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1'::uuid)) -> 'summary' -> 'recent_results'),
  1,
  '(6) Private + no consent: recent_results is facility-scoped to the active facility (cross-facility observation hidden)');

-- (7) The active-facility (non-vaulted) allergy IS present.
SELECT ok(
  EXISTS (
    SELECT 1 FROM jsonb_array_elements(
      (public.api_get_clinician_summary(
         'b5000000-0000-0000-0000-000000000001',
         'a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1'::uuid)) -> 'summary' -> 'allergies') x
    WHERE x ->> 'id' = 'a5000000-0000-0000-0000-000000000001'),
  '(7) the active-facility (non-vaulted) allergy appears in the summary');

-- (8) The VAULTED allergy is EXCLUDED even though it is at the active facility (D4-13 vault deny).
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(
      (public.api_get_clinician_summary(
         'b5000000-0000-0000-0000-000000000001',
         'a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1'::uuid)) -> 'summary' -> 'allergies') x
    WHERE x ->> 'id' = 'a5000000-0000-0000-0000-000000000002'),
  '(8) a vaulted allergy is EXCLUDED from the summary (is_vault_blocked, D4-13)');

-- Grant the provider an EXPLICIT 'labs' consent (RPC-only table → seed as superuser).
RESET ROLE;
INSERT INTO public.consents (patient_id, grantee_type, grantee_user_id, scope, category, status)
VALUES ('b5000000-0000-0000-0000-000000000001','provider','55000000-0000-0000-0000-000000000001',
        'category','labs','active');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- (9) With explicit 'labs' consent, the category WIDENS to every facility → BOTH results appear.
SELECT is(
  jsonb_array_length(
    (public.api_get_clinician_summary(
       'b5000000-0000-0000-0000-000000000001',
       'a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1'::uuid)) -> 'summary' -> 'recent_results'),
  2,
  '(9) explicit labs consent WIDENS the category to every facility (both results appear)');

-- (10) Correlation dedup: the four calls above all threaded the SAME correlation K → exactly ONE
--      correlated READ row (the first logged it; the rest deduped — Review MEDIUM / D4-10).
RESET ROLE;
SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE table_name = 'patients' AND row_pk = 'b5000000-0000-0000-0000-000000000001'
        AND action = 'READ'
        AND new_data ->> 'correlation_id' = 'a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1'$$,
  ARRAY[1],
  '(10) a threaded correlation id yields exactly ONE correlated READ across repeated summary reads (no duplicate)');

-- (11) A summary read with NO threaded correlation still logs exactly one fresh READ (never fewer
--      than one per genuine open).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001', NULL);
RESET ROLE;
SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE table_name = 'patients' AND row_pk = 'b5000000-0000-0000-0000-000000000001'
        AND action = 'READ' AND new_data ->> 'op' = 'clinician_summary'
        AND new_data ->> 'correlation_id' <> 'a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1'$$,
  ARRAY[1],
  '(11) a summary read with NO threaded correlation logs exactly one fresh READ (one open = one READ)');

-- ════════════════════════════════════════════════════════════════════════════
-- GAP-CLOSURE (Phase-4 audit) — the is_active SUSPENDED-provider gate on the
-- audited cross-actor READ. A genuine bypass test: 55…02 keeps its f5…01 doctor
-- membership (so has_patient_access branch-2 would pass), and the deny MUST land
-- BEFORE the audit READ row is written (is_active is checked first, …0059 line 149).
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- (12) A SUSPENDED-but-membered provider is refused not_authorized (is_active gate — NOT
--      has_patient_access, which branch-2 would satisfy for a member of the active facility).
SELECT throws_ok(
  $$SELECT public.api_get_clinician_summary(
      'b5000000-0000-0000-0000-000000000001',
      'c2c2c2c2-c2c2-c2c2-c2c2-c2c2c2c2c2c2'::uuid)$$,
  'P0001', 'not_authorized',
  '(12) api_get_clinician_summary refuses a SUSPENDED provider (is_active gate — branch-2 grant alone would let them in)');

RESET ROLE;

-- (13) … and the deny wrote NO audit READ row (the refusal precedes the audit INSERT — a
--      suspended provider must not even leave a read trail on the patient's record).
SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE table_name = 'patients' AND row_pk = 'b5000000-0000-0000-0000-000000000001'
        AND action = 'READ'
        AND actor_uid = '55000000-0000-0000-0000-000000000002'$$,
  ARRAY[0],
  '(13) the SUSPENDED-provider deny wrote ZERO audit READ rows (refused BEFORE the audit INSERT)');

-- ════════════════════════════════════════════════════════════════════════════
-- PLAN 04-09 (…0065) — the consent-POSTURE invariant matrix (the phase's highest-
-- priority pgTAP target). Fixtures extend the …0059 cohort: the patient's OWN
-- account (55…04, claims b5…01, carries a bcrypt password for the step-up), a
-- NON-treating provider at the OTHER facility (55…03), per-source cross-facility +
-- vaulted rows (DF-51 broadening), attachments for the signed-URL mint, and a
-- patient-photo object for the cross-actor VIEW (DF-41/DF-54). Each assertion is a
-- BYPASS test — it fails if the exclusion/widen were removed.
-- ════════════════════════════════════════════════════════════════════════════
RESET ROLE;

-- The NON-treating provider (@ f5…02, active — but NO in-progress encounter for b5…01) + the
-- patient's OWN account (bcrypt password for the api_set_record_sharing_posture step-up).
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','55000000-0000-0000-0000-000000000003','authenticated','authenticated','posture.nontreat@test.wumi');
INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password) VALUES
  ('00000000-0000-0000-0000-000000000000','55000000-0000-0000-0000-000000000004','authenticated','authenticated',
   'posture.patient@test.wumi', extensions.crypt('patientpass', extensions.gen_salt('bf')));
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('55000000-0000-0000-0000-000000000003','f5000000-0000-0000-0000-000000000002','doctor');

-- Claim b5…01 to its own account (so the owner-resolved posture / hide / reveal RPCs work).
UPDATE public.patients SET user_id = '55000000-0000-0000-0000-000000000004'
  WHERE id = 'b5000000-0000-0000-0000-000000000001';

-- A CROSS-facility (f5…02) FINISHED encounter — the source for the cross-facility condition; NOT
-- in-progress, so it mints NO treatment grant at f5…02 (55…03 stays non-treating).
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start)
VALUES ('e5000000-0000-0000-0000-000000000002','b5000000-0000-0000-0000-000000000001',
        'f5000000-0000-0000-0000-000000000002','finished','AMB', now() - interval '2 days');

-- Conditions (DF-51): c5…01 @ active facility (shows Private), c5…02 @ cross facility (hidden
-- Private / shown Open), c5…03 @ active facility but VAULTED (hidden both).
-- (coded columns left NULL → the composite (system,code) FK is MATCH-SIMPLE-skipped; the tests key on id).
INSERT INTO public.conditions
  (id, patient_id, clinical_status, verification_status, asserter, recorded_date, source_encounter_id)
VALUES
  ('c5000000-0000-0000-0000-000000000001','b5000000-0000-0000-0000-000000000001','active','confirmed','practitioner', now(), 'e5000000-0000-0000-0000-000000000001'),
  ('c5000000-0000-0000-0000-000000000002','b5000000-0000-0000-0000-000000000001','active','confirmed','practitioner', now(), 'e5000000-0000-0000-0000-000000000002'),
  ('c5000000-0000-0000-0000-000000000003','b5000000-0000-0000-0000-000000000001','active','confirmed','practitioner', now(), 'e5000000-0000-0000-0000-000000000001');

-- Medication requests (DF-51): m5…01 @ active facility (shows), m5…02 @ cross (hidden Private /
-- shown Open), m5…03 @ active but VAULTED (hidden both).
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, status, intent, authored_on)
VALUES
  ('c5100000-0000-0000-0000-000000000001','b5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001','active','order', now()),
  ('c5100000-0000-0000-0000-000000000002','b5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000002','active','order', now()),
  ('c5100000-0000-0000-0000-000000000003','b5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001','active','order', now());

-- Diagnostic reports (DF-51): d5…01 @ active facility (shows), d5…02 @ cross (hidden Private /
-- shown Open), d5…03 @ active but VAULTED (hidden both).
INSERT INTO public.diagnostic_reports
  (id, patient_id, organization_id, status, issued_at)
VALUES
  ('d5000000-0000-0000-0000-000000000001','b5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001','final', now()),
  ('d5000000-0000-0000-0000-000000000002','b5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000002','final', now()),
  ('d5000000-0000-0000-0000-000000000003','b5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001','final', now());

-- Attachments for the signed-URL mint: att5…01 (plain), att5…02 (to be vaulted).
INSERT INTO public.attachments (id, patient_id, storage_path, mime, title, uploaded_by, encounter_id, category)
VALUES
  ('a5100000-0000-0000-0000-000000000001','b5000000-0000-0000-0000-000000000001','b5000000-0000-0000-0000-000000000001/att1.pdf','application/pdf','CBC', '55000000-0000-0000-0000-000000000001','e5000000-0000-0000-0000-000000000001','report'),
  ('a5100000-0000-0000-0000-000000000002','b5000000-0000-0000-0000-000000000001','b5000000-0000-0000-0000-000000000001/att2.pdf','application/pdf','MRI', '55000000-0000-0000-0000-000000000001','e5000000-0000-0000-0000-000000000001','report');

-- Vault the per-source vaulted rows + att5…02 (a5…02 allergy already vaulted above).
INSERT INTO public.vault_items (patient_id, resource_type, resource_id) VALUES
  ('b5000000-0000-0000-0000-000000000001','condition',         'c5000000-0000-0000-0000-000000000003'),
  ('b5000000-0000-0000-0000-000000000001','medication_request','c5100000-0000-0000-0000-000000000003'),
  ('b5000000-0000-0000-0000-000000000001','diagnostic_report', 'd5000000-0000-0000-0000-000000000003'),
  ('b5000000-0000-0000-0000-000000000001','attachment',        'a5100000-0000-0000-0000-000000000002')
ON CONFLICT (patient_id, resource_type, resource_id) DO NOTHING;

-- The patient-photo object (D4-09) under <pid>/photo/ — for the cross-actor VIEW policy.
INSERT INTO storage.objects (bucket_id, name, owner, owner_id, metadata)
VALUES ('reports','b5000000-0000-0000-0000-000000000001/photo/ph5.jpg',
        '55000000-0000-0000-0000-000000000004','55000000-0000-0000-0000-000000000004',
        jsonb_build_object('size', 400, 'mimetype', 'image/jpeg'));

-- Remove the explicit 'labs' consent granted in test 9 → back to the treatment-grant-only
-- (Private) baseline, so the Open-widen below is proven by POSTURE alone, not consent.
DELETE FROM public.consents
  WHERE patient_id = 'b5000000-0000-0000-0000-000000000001'
    AND grantee_user_id = '55000000-0000-0000-0000-000000000001';

-- ── PRIVATE baseline (as the treating doctor; posture still the default 'private', no consent) ──
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- (14-16) DF-51: each remaining source's CROSS-facility row is HIDDEN under Private (facility-scoped).
SELECT ok(
  NOT EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1'::uuid)) -> 'summary' -> 'active_problems') x
    WHERE x ->> 'id' = 'c5000000-0000-0000-0000-000000000002'),
  '(14) Private: the CROSS-facility condition is hidden from active_problems (facility-scoped, DF-51)');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1'::uuid)) -> 'summary' -> 'current_medications') x
    WHERE x ->> 'id' = 'c5100000-0000-0000-0000-000000000002'),
  '(15) Private: the CROSS-facility medication is hidden from current_medications (facility-scoped, DF-51)');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1'::uuid)) -> 'timeline') x
    WHERE x ->> 'resource_id' = 'd5000000-0000-0000-0000-000000000002'),
  '(16) Private: the CROSS-facility diagnostic report is hidden from the timeline (facility-scoped, DF-51)');

-- (17) control: the ACTIVE-facility condition IS shown under Private.
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1'::uuid)) -> 'summary' -> 'active_problems') x
    WHERE x ->> 'id' = 'c5000000-0000-0000-0000-000000000001'),
  '(17) Private: the ACTIVE-facility condition IS shown (control)');

-- (18-20) DF-51: each remaining source's VAULTED row is excluded even at the active facility.
SELECT ok(
  NOT EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1'::uuid)) -> 'summary' -> 'active_problems') x
    WHERE x ->> 'id' = 'c5000000-0000-0000-0000-000000000003'),
  '(18) a VAULTED condition is excluded from active_problems (is_vault_blocked per-source, DF-51)');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1'::uuid)) -> 'summary' -> 'current_medications') x
    WHERE x ->> 'id' = 'c5100000-0000-0000-0000-000000000003'),
  '(19) a VAULTED medication is excluded from current_medications (is_vault_blocked per-source, DF-51)');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1'::uuid)) -> 'timeline') x
    WHERE x ->> 'resource_id' = 'd5000000-0000-0000-0000-000000000003'),
  '(20) a VAULTED diagnostic report is excluded from the timeline (is_vault_blocked per-source, DF-51)');

-- ── Set the posture to OPEN (step-up-gated) as the PATIENT (55…04) ──────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000004","role":"authenticated"}', true);

-- (21) BYPASS: a WRONG step-up password is rejected — the posture change requires a fresh proof.
SELECT throws_ok(
  $$SELECT public.api_set_record_sharing_posture('open','wrong-password')$$,
  'P0001', 'step_up_required',
  '(21) api_set_record_sharing_posture rejects a WRONG step-up password (step_up_required — the posture is a global PHI setting)');

-- (22) with the CORRECT password it applies.
SELECT lives_ok(
  $$SELECT public.api_set_record_sharing_posture('open','patientpass')$$,
  '(22) api_set_record_sharing_posture applies with the correct step-up password');

-- (23) … and the flag flipped to 'open'.
RESET ROLE;
SELECT is(
  (SELECT record_sharing_posture FROM public.patients WHERE id = 'b5000000-0000-0000-0000-000000000001'),
  'open',
  '(23) the record_sharing_posture flag is now open');

-- ── OPEN-branch widening (as the treating doctor; NO consent — posture alone widens) ─────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'c1c1c1c1-c1c1-c1c1-c1c1-c1c1c1c1c1c1'::uuid)) -> 'summary' -> 'active_problems') x
    WHERE x ->> 'id' = 'c5000000-0000-0000-0000-000000000002'),
  '(24) Open: the CROSS-facility condition NOW appears (posture widens the whole record to a treating provider)');
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'c1c1c1c1-c1c1-c1c1-c1c1-c1c1c1c1c1c1'::uuid)) -> 'summary' -> 'current_medications') x
    WHERE x ->> 'id' = 'c5100000-0000-0000-0000-000000000002'),
  '(25) Open: the CROSS-facility medication NOW appears');
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'c1c1c1c1-c1c1-c1c1-c1c1-c1c1c1c1c1c1'::uuid)) -> 'timeline') x
    WHERE x ->> 'resource_id' = 'd5000000-0000-0000-0000-000000000002'),
  '(26) Open: the CROSS-facility diagnostic report NOW appears in the timeline (DF-51 timeline feed)');
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'c1c1c1c1-c1c1-c1c1-c1c1-c1c1c1c1c1c1'::uuid)) -> 'summary' -> 'recent_results') x
    WHERE x ->> 'id' = '05000000-0000-0000-0000-000000000002'),
  '(27) Open: the CROSS-facility observation NOW appears in recent_results');

-- (28) BYPASS: a NON-treating app provider under Open is STILL denied (posture widens WHAT, not WHO).
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'd1d1d1d1-d1d1-d1d1-d1d1-d1d1d1d1d1d1'::uuid)$$,
  'P0001', 'not_authorized',
  '(28) a NON-treating app provider under Open is STILL denied (posture widens WHAT a treating provider sees, not WHO counts as treating)');

-- ── Vault authoritative in BOTH postures + the reveal lift ──────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'c1c1c1c1-c1c1-c1c1-c1c1-c1c1c1c1c1c1'::uuid)) -> 'summary' -> 'allergies') x
    WHERE x ->> 'id' = 'a5000000-0000-0000-0000-000000000002'),
  '(29) a VAULTED allergy stays hidden even under Open (is_vault_blocked authoritative in BOTH postures)');

-- Reveal it as the patient, then it appears to the treating provider under Open.
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT public.api_reveal_record_to_providers('allergy','a5000000-0000-0000-0000-000000000002');
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'c1c1c1c1-c1c1-c1c1-c1c1-c1c1c1c1c1c1'::uuid)) -> 'summary' -> 'allergies') x
    WHERE x ->> 'id' = 'a5000000-0000-0000-0000-000000000002'),
  '(30) a patient REVEAL (record_shares revealed) lifts the vault deny for that item under Open');

-- ── Per-item HIDE deny-wins (Open) ──────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT public.api_hide_record_from_providers('condition','c5000000-0000-0000-0000-000000000001');
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_clinician_summary('b5000000-0000-0000-0000-000000000001',
      'c1c1c1c1-c1c1-c1c1-c1c1-c1c1c1c1c1c1'::uuid)) -> 'summary' -> 'active_problems') x
    WHERE x ->> 'id' = 'c5000000-0000-0000-0000-000000000001'),
  '(31) a patient HIDE (record_shares hidden) excludes an active-facility item under Open (per-item deny-wins)');

-- ── Hide/reveal ownership (Review MEDIUM → not_found) ───────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_hide_record_from_providers('condition','ffffffff-0000-0000-0000-000000000099')$$,
  'P0001', 'not_found',
  '(32) api_hide_record_from_providers rejects a resource that does not exist / is not the caller''s (not_found)');
SELECT throws_ok(
  $$SELECT public.api_reveal_record_to_providers('observation','ffffffff-0000-0000-0000-000000000098')$$,
  'P0001', 'not_found',
  '(33) api_reveal_record_to_providers rejects a resource that does not belong to the caller (not_found)');

-- ── Signed-URL MINT is the access decision (consensus HIGH #4 / FILE-02) — as the treating doctor ──
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- (34) a plain (treating-grant) attachment → the cross-actor mint returns the storage path.
SELECT isnt(
  public.api_get_report_signed_url('a5100000-0000-0000-0000-000000000001'),
  NULL,
  '(34) api_get_report_signed_url returns the path for a treating provider (cross-actor mint)');

-- (35) … and the mint wrote exactly ONE audit READ row for that attachment (cross-actor PHI access).
RESET ROLE;
SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE table_name = 'attachments' AND row_pk = 'a5100000-0000-0000-0000-000000000001'
        AND action = 'READ' AND new_data ->> 'op' = 'report_signed_url_mint'$$,
  ARRAY[1],
  '(35) the cross-actor signed-URL mint wrote exactly ONE audit READ row (the mint is an audited PHI access)');

-- (36) BYPASS: hide att5…01 → the mint now RAISES not_authorized (record_shares hidden at mint time).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT public.api_hide_record_from_providers('attachment','a5100000-0000-0000-0000-000000000001');
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_report_signed_url('a5100000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(36) the mint REFUSES a record_shares-hidden attachment (the mint IS the access decision, T-04-51)');

-- (37) BYPASS: a VAULTED attachment → the mint RAISES not_authorized (vault authoritative at mint time).
SELECT throws_ok(
  $$SELECT public.api_get_report_signed_url('a5100000-0000-0000-0000-000000000002')$$,
  'P0001', 'not_authorized',
  '(37) the mint REFUSES a VAULTED attachment (is_vault_blocked applies to the signed-URL mint, FILE-02 gap closed)');

-- (38) … after a patient REVEAL of the vaulted attachment, the mint returns the path.
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT public.api_reveal_record_to_providers('attachment','a5100000-0000-0000-0000-000000000002');
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT isnt(
  public.api_get_report_signed_url('a5100000-0000-0000-0000-000000000002'),
  NULL,
  '(38) a patient REVEAL lifts the vault deny at the signed-URL mint too (vaulted + revealed → path returned)');

-- ── Cross-actor patient-photo VIEW (DF-41/DF-54, D4-09 set+view) ────────────────────────────
-- (39) a treating/consented provider CAN read the photo object (the photo-scoped storage.objects policy).
SELECT is(
  (SELECT count(*)::int FROM storage.objects
     WHERE bucket_id = 'reports' AND name = 'b5000000-0000-0000-0000-000000000001/photo/ph5.jpg'),
  1,
  '(39) a treating provider CAN read the patient photo object (grant-gated, photo-folder-scoped storage read — D4-09 view)');

-- (40) a NON-treating provider CANNOT read the photo object (has_patient_access denies).
SELECT set_config('request.jwt.claims',
  '{"sub":"55000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT is(
  (SELECT count(*)::int FROM storage.objects
     WHERE bucket_id = 'reports' AND name = 'b5000000-0000-0000-0000-000000000001/photo/ph5.jpg'),
  0,
  '(40) a NON-treating provider CANNOT read the patient photo object (the photo view respects has_patient_access)');

RESET ROLE;

-- ── (41-43) …0067 GRANT HARDENING — the record_sharing_posture step-up cannot be bypassed by a
--    direct client UPDATE (adversarial security-audit HIGH finding, 2026-07-09). The authenticated
--    UPDATE grant is column-scoped to fhir_extensions only, so a direct write of the posture (or
--    card_token) is rejected while the emergency-contact self-edit is preserved. ─────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"b5000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
-- 4-arg throws_ok(sql, errcode, errmsg, description): errcode 42501 (insufficient_privilege),
-- errmsg NULL (don't pin the exact "permission denied for table/column" wording).
SELECT throws_ok(
  $$UPDATE public.patients SET record_sharing_posture = 'private'
      WHERE id = 'b5000000-0000-0000-0000-000000000001'$$,
  '42501'::char(5), NULL::text,
  '(41) a DIRECT client UPDATE of record_sharing_posture is REJECTED (insufficient_privilege) — the step-up bypass is closed (…0067); the posture flips only via the bcrypt-gated api_set_record_sharing_posture');
RESET ROLE;
SELECT ok(
  has_column_privilege('authenticated', 'public.patients', 'fhir_extensions', 'UPDATE'),
  '(42) authenticated CAN still directly UPDATE fhir_extensions — the emergency-contact self-edit is preserved');
SELECT ok(
  NOT has_column_privilege('authenticated', 'public.patients', 'card_token', 'UPDATE'),
  '(43) authenticated CANNOT directly UPDATE card_token — RPC-managed (collateral over-grant closed)');

SELECT * FROM finish();

ROLLBACK;
