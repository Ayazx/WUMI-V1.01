-- ════════════════════════════════════════════════════════════════════════════
-- Phase-4 · CLINICAL WRITE-RPC gate (ENC-01 lookup / LAB-01 / RX-01).
-- Plan 02 (lookup/register/bootstrap), Plan 05 (service_request) AND Plan 06
-- (medication_request) are all GREEN here.
-- ════════════════════════════════════════════════════════════════════════════
-- The ROLE-CAPABILITY anchors (1–5) are REAL today — the seeded permission matrix
-- already encodes the nurse-can-order / doctor-only-prescribe rule (…0031/…0034).
-- Anchor 6 is GREENED by Plan 05 (api_create_service_request EXISTS); anchor 7 is
-- GREENED by Plan 06 (api_create_medication_request EXISTS, …0062).
--
-- Plan 02 (…0058) greens the ENC-01 lookup/register/bootstrap spine (8–21):
--   • api_lookup_patient — identity-only (CNIC or card_token), claim_state
--     (unclaimed / already_active), NO audit row on a bare lookup, provider-gated.
--   • api_register_patient — the EXPLICIT provider-registration RPC: creates the
--     unclaimed row + the correct D2-05 claim path; a duplicate UNCLAIMED CNIC
--     RAISEs cnic_matches_existing_record, a duplicate CLAIMED CNIC RETURNs
--     already_active (never raises, never routes to claim — D4-07).
--   • api_start_treatment_encounter — the non-circular treatment bootstrap: mints
--     the grant by creating the first in-progress encounter, then writes EXACTLY
--     ONE audited READ carrying the purpose-of-use (D4-10, consensus HIGH #3).
--
-- Invariants proven / still-skip-gated (RESEARCH §Pattern 2):
--   • Plan 05 (…0061, GREEN here): api_create_service_request stamps priority; a panel = ONE order;
--     ownership is derived FROM the encounter + the in-progress gate holds; a NURSE order succeeds;
--     a patient-fulfillable request surfaces in the patient timeline (DF-46).
--   • Plan 06 (…0062, GREEN here): a DOCTOR prescribe succeeds; a NURSE prescribe → not_authorized
--     (doctor-only); the structured dosage columns are stored plaintext (interaction-check-ready);
--     the free-text instructions stay encrypted (bytea); a refill sets prior_prescription_id; a
--     prescribe on a finalized encounter → linked_encounter_locked_or_invalid; the allergy override
--     (flag + reason) is PERSISTED on the row.
--
-- JWT context per test user (mirrors consent_rls_test.sql):
--   SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claims', '{"sub":"<uuid>"}', true);
--   → auth.uid() inside policies/resolvers/RPCs returns that sub.
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(54);

-- ── Real anchors: the tables + the authoritative seeded permission matrix ────
SELECT ok(
  to_regclass('public.service_requests') IS NOT NULL,
  '(1) public.service_requests exists — Plan 05 writes into it');
SELECT ok(
  to_regclass('public.medication_requests') IS NOT NULL,
  '(2) public.medication_requests exists — Plan 06 writes into it');
SELECT ok(
  EXISTS (SELECT 1 FROM authz.role_permissions
          WHERE role = 'nurse' AND permission = 'service_request.write'),
  '(3) nurse HOLDS service_request.write — the nurse-can-order rule (D4-01/03)');
SELECT ok(
  EXISTS (SELECT 1 FROM authz.role_permissions
          WHERE role = 'doctor' AND permission = 'medication_request.write'),
  '(4) doctor HOLDS medication_request.write');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM authz.role_permissions
              WHERE role = 'nurse' AND permission = 'medication_request.write'),
  '(5) nurse does NOT hold medication_request.write — prescribing is doctor-only (D4-03)');
SELECT ok(
  EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
          WHERE n.nspname = 'public' AND p.proname = 'api_create_service_request'),
  '(6) public.api_create_service_request EXISTS — Plan 05 (…0061) added it');
SELECT ok(
  EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
          WHERE n.nspname = 'public' AND p.proname = 'api_create_medication_request'),
  '(7) public.api_create_medication_request EXISTS — Plan 06 (…0062) added it');

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 02 (…0058) — lookup / register / treatment-bootstrap fixtures
-- ════════════════════════════════════════════════════════════════════════════
-- Self-contained (never depends on seed.sql → cloud-portable). Readable prefixes
-- a4… (users) / f4… (facility) / b4… (patients), distinct from every other cohort.
--   a4…01  provider doctor @ f4…01 (holds encounter.write)
--   a4…02  a NON-provider (no facility membership) — the deny path
--   a4…03  the claimed patient's account
--   b4…01  an UNCLAIMED patient (user_id NULL, CNIC 7777700001111, known card_token)
--   b4…02  a CLAIMED patient (user_id = a4…03, CNIC 8888800002222)
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a4000000-0000-0000-0000-000000000001','authenticated','authenticated','provider04@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a4000000-0000-0000-0000-000000000002','authenticated','authenticated','nonprovider04@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a4000000-0000-0000-0000-000000000003','authenticated','authenticated','claimedpatient04@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('f4000000-0000-0000-0000-000000000001','Clinical Write Test Facility');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a4000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000001','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date, card_token)
VALUES ('b4000000-0000-0000-0000-000000000001', NULL, authz.issue_app_id(),
        'Unclaimed', 'LookupTarget', 'female', '1992-03-04', 'wumi-test-card-token-000001');
INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
VALUES ('b4000000-0000-0000-0000-000000000001', 'cnic', 'https://nadra.gov.pk/fhir/identifier/cnic',
        authz.encrypt_phi('7777700001111'), authz.cnic_blind_index('7777700001111'));

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b4000000-0000-0000-0000-000000000002', 'a4000000-0000-0000-0000-000000000003', authz.issue_app_id(),
        'Claimed', 'LookupTarget', 'male', '1985-06-07');
INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
VALUES ('b4000000-0000-0000-0000-000000000002', 'cnic', 'https://nadra.gov.pk/fhir/identifier/cnic',
        authz.encrypt_phi('8888800002222'), authz.cnic_blind_index('8888800002222'));

-- ── (a) api_lookup_patient — identity-only, claim_state, NO audit, provider-gated ──
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT is(
  (public.api_lookup_patient('7777700001111', NULL))->>'claim_state',
  'unclaimed',
  '(8) api_lookup_patient by CNIC resolves the unclaimed patient with claim_state=unclaimed');

SELECT is(
  (public.api_lookup_patient('8888800002222', NULL))->>'claim_state',
  'already_active',
  '(9) api_lookup_patient by CNIC resolves the CLAIMED patient with claim_state=already_active');

SELECT is(
  (public.api_lookup_patient('0000000000000', NULL))->>'found',
  'false',
  '(10) api_lookup_patient on an unknown CNIC returns found=false (a bare not-found)');

SELECT is(
  (public.api_lookup_patient(NULL, 'wumi-test-card-token-000001'))->>'found',
  'true',
  '(11) api_lookup_patient resolves the scan card_token → found=true (the QR-scan seam)');

-- D4-10: the four identity-only lookups above wrote ZERO audit READ rows (only an OPEN is audited).
RESET ROLE;
SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE table_name = 'patients' AND action = 'READ'
        AND actor_uid = 'a4000000-0000-0000-0000-000000000001'$$,
  ARRAY[0],
  '(12) D4-10: the identity-only lookups wrote ZERO audit READ rows (a bare not-found is not audited)');

-- A NON-provider (no facility membership) is refused — a patient can never enumerate CNIC→identity.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_lookup_patient('7777700001111', NULL)$$,
  'P0001', 'not_authorized',
  '(13) api_lookup_patient by a non-provider (no facility membership) RAISES not_authorized');

-- ── (b) api_register_patient — provider-registration + duplicate routing ──────
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT is(
  (public.api_register_patient('9999900003333','New','PatientNoEmail','1990-10-10','female','03001234567', NULL))->>'claim_path',
  'printed_code',
  '(14) api_register_patient (no email) creates an unclaimed row + the printed_code claim path');

SELECT is(
  (public.api_register_patient('9999900004444','New','PatientEmail','1991-11-11','male','03007654321','patient04@example.com'))->>'claim_path',
  'email',
  '(15) api_register_patient (with email) auto-selects the temp-password email claim path (D2-05)');

SELECT throws_ok(
  $$SELECT public.api_register_patient('7777700001111','Dup','Unclaimed','1992-03-04','female','03001112222', NULL)$$,
  'P0001', 'cnic_matches_existing_record',
  '(16) a duplicate UNCLAIMED CNIC RAISES cnic_matches_existing_record → the claim-probe route');

SELECT is(
  (public.api_register_patient('8888800002222','Dup','Claimed','1985-06-07','male','03003334444', NULL))->>'status',
  'already_active',
  '(17) a duplicate CLAIMED CNIC RETURNS status=already_active (never raises, never routes to claim)');

-- ── (c) api_start_treatment_encounter — mint grant + ONE correlated purpose READ ──
-- ONE call (its side effects — the encounter + the single READ row — are asserted below).
SELECT is(
  (public.api_start_treatment_encounter(
     'b4000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000001','treatment'))
   ->'record'->>'given_name',
  'Unclaimed',
  '(18) api_start_treatment_encounter projects the record UNDER the freshly-minted grant (non-circular)');

RESET ROLE;
SELECT results_eq(
  $$SELECT count(*)::int FROM public.encounters
      WHERE patient_id = 'b4000000-0000-0000-0000-000000000001' AND status = 'in-progress'$$,
  ARRAY[1],
  '(19) the bootstrap created exactly ONE in-progress encounter (minting the has_patient_access grant)');

SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE table_name = 'patients' AND row_pk = 'b4000000-0000-0000-0000-000000000001'
        AND action = 'READ' AND new_data->>'purpose' = 'treatment'$$,
  ARRAY[1],
  '(20) the open wrote EXACTLY ONE correlated READ row carrying the purpose-of-use (D4-10, T-04-04)');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_start_treatment_encounter(
      'b4000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000001','snooping')$$,
  'P0001', 'invalid_purpose',
  '(21) api_start_treatment_encounter rejects a non-enumerated purpose-of-use (invalid_purpose)');

-- ── DF-57 RESUME-not-spawn — a SECOND open of the SAME patient by the SAME clinician RESUMES the
--    existing in-progress encounter instead of piling up a new draft (…0069). Capture the first
--    open's encounter id (as owner, RLS-free), then re-open and assert the returned id is identical
--    and the in-progress count is still exactly ONE. ──────────────────────────────────────────────
RESET ROLE;
SELECT set_config('wumi.test_first_open_enc',
  (SELECT id::text FROM public.encounters
     WHERE patient_id = 'b4000000-0000-0000-0000-000000000001'
       AND recorded_by = 'a4000000-0000-0000-0000-000000000001'
       AND status = 'in-progress'
     ORDER BY period_start DESC LIMIT 1), true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT is(
  (public.api_start_treatment_encounter(
     'b4000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000001','treatment'))
   ->>'encounter_id',
  current_setting('wumi.test_first_open_enc'),
  '(21b) DF-57 — a SECOND open of the same patient RESUMES the caller''s existing in-progress encounter (no new draft)');

RESET ROLE;
SELECT results_eq(
  $$SELECT count(*)::int FROM public.encounters
      WHERE patient_id = 'b4000000-0000-0000-0000-000000000001'
        AND recorded_by = 'a4000000-0000-0000-0000-000000000001' AND status = 'in-progress'$$,
  ARRAY[1],
  '(21c) DF-57 — two opens of the same patient leave EXACTLY ONE in-progress encounter (resume, not spawn)');

RESET ROLE;

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 05 (…0061) — api_create_service_request (LAB-01) fixtures + proofs.
-- Self-contained (never depends on seed.sql → cloud-portable). Prefixes a5…
-- (users) / f5… (facilities) / b5… (patient), distinct from every other cohort.
--   a5…01  doctor @ f5…01 (holds service_request.write via role='doctor')
--   a5…02  nurse  @ f5…01 (ALSO holds service_request.write — the nurse-can-order rule D4-01/03)
--   a5…03  doctor @ f5…02 (a DIFFERENT facility — the cross-facility / derived-org deny)
--   a5…04  the patient's own account (calls api_get_my_timeline)
--   b5…01  a CLAIMED patient (user_id = a5…04) at f5…01
-- The generated encounter/order ids are threaded via role-independent GUCs.
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a5000000-0000-0000-0000-000000000001','authenticated','authenticated','ord_doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a5000000-0000-0000-0000-000000000002','authenticated','authenticated','ord_nurse@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a5000000-0000-0000-0000-000000000003','authenticated','authenticated','ord_otherfac@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a5000000-0000-0000-0000-000000000004','authenticated','authenticated','ord_patient@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('f5000000-0000-0000-0000-000000000001','Order Test Facility A'),
  ('f5000000-0000-0000-0000-000000000002','Order Test Facility B');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001','doctor'),
  ('a5000000-0000-0000-0000-000000000002','f5000000-0000-0000-0000-000000000001','nurse'),
  ('a5000000-0000-0000-0000-000000000003','f5000000-0000-0000-0000-000000000002','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000004', authz.issue_app_id(),
        'Order', 'Target', 'female', '1990-01-02');

-- ── As the treating DOCTOR (a5…01): open an in-progress encounter (mints the …0038 grant) ──
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.test_enc',
  public.api_save_encounter(
    'b5000000-0000-0000-0000-000000000001',
    'f5000000-0000-0000-0000-000000000001',
    'AMB', 'Screening visit', NULL, NULL, NULL, NULL, NULL)::text, true);

-- A DOCTOR places a routine coded LOINC order → succeeds; capture the id (priority checked below).
SELECT set_config('wumi.test_ord',
  public.api_create_service_request(
    current_setting('wumi.test_enc')::uuid,
    'http://loinc.org', '4548-4', 'Hemoglobin A1c', 'routine', 'Diabetes monitoring', 'lab', NULL)::text, true);

-- A PANEL is ONE order — a single row carrying the panel LOINC code (the lab expands it in Phase 5, D4-21).
SELECT public.api_create_service_request(
  current_setting('wumi.test_enc')::uuid,
  'http://loinc.org', '24331-1', 'Lipid 1996 panel - Serum or Plasma', 'urgent', NULL, 'lab', NULL);

-- (25) A bad/unseeded LOINC code is rejected by the composite-code FK (…0031 service_requests_code_fk).
SELECT throws_ok(
  $$SELECT public.api_create_service_request(current_setting('wumi.test_enc')::uuid,
      'http://loinc.org', 'ZZZ-BOGUS', 'Bogus test', 'routine', NULL, 'lab', NULL)$$,
  '23503', NULL,
  '(25) an unseeded LOINC code is rejected by the composite-code FK (foreign_key_violation)');

-- The free-text fallback (NULL system + NULL code + a display) → succeeds; capture the id.
SELECT set_config('wumi.test_ord_free',
  public.api_create_service_request(
    current_setting('wumi.test_enc')::uuid,
    NULL, NULL, 'Uncatalogued special assay (free text)', 'routine', NULL, 'lab', NULL)::text, true);

-- A patient-fulfillable order (fulfillment_actor='patient', DF-46) → capture its id for the timeline check.
SELECT set_config('wumi.test_ord_pat',
  public.api_create_service_request(
    current_setting('wumi.test_enc')::uuid,
    'http://loinc.org', '58410-2', 'CBC panel - Blood by Automated count', 'routine',
    'Please get this done and upload the report', 'patient', NULL)::text, true);

-- (24) As the NURSE (a5…02) at the SAME facility: an order succeeds (nurse HOLDS service_request.write).
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_create_service_request(current_setting('wumi.test_enc')::uuid,
      'http://loinc.org', '24356-8', 'Urinalysis complete panel - Urine', 'routine', NULL, 'lab', NULL)$$,
  '(24) a NURSE order succeeds — nurse HOLDS service_request.write (the nurse-can-order rule D4-01/03)');

-- (28) A cross-facility DOCTOR (a5…03 @ f5…02) is rejected — ownership is derived FROM the encounter.
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_create_service_request(current_setting('wumi.test_enc')::uuid,
      'http://loinc.org', '4548-4', 'Hemoglobin A1c', 'routine', NULL, 'lab', NULL)$$,
  'P0001', 'not_authorized',
  '(28) an order by a provider at a DIFFERENT facility (derived-org mismatch) is rejected (T-04-19)');

-- (27) As the PATIENT (a5…04): the patient-fulfillable order surfaces in their OWN timeline (DF-46).
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT ok(
  EXISTS (
    SELECT 1 FROM jsonb_array_elements(
        public.api_get_my_timeline(NULL, NULL, NULL, NULL, 50, 0)) AS e
    WHERE e->>'entry_type' = 'service_request'
      AND e->>'resource_id' = current_setting('wumi.test_ord_pat')),
  '(27) a patient-fulfillable order surfaces in the patient api_get_my_timeline as an actionable item (DF-46)');

-- (29) The in-progress gate: finalize the encounter, then an order → linked_encounter_locked_or_invalid.
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.api_finalize_encounter(current_setting('wumi.test_enc')::uuid);
SELECT throws_ok(
  $$SELECT public.api_create_service_request(current_setting('wumi.test_enc')::uuid,
      'http://loinc.org', '4548-4', 'Hemoglobin A1c', 'routine', NULL, 'lab', NULL)$$,
  'P0001', 'linked_encounter_locked_or_invalid',
  '(29) an order on a FINALIZED encounter raises linked_encounter_locked_or_invalid (child-write immutability, HIGH #1)');

RESET ROLE;

-- ── Superuser side-effect checks (RLS-bypassed) on the placed orders ──
SELECT is(
  (SELECT priority FROM public.service_requests WHERE id = current_setting('wumi.test_ord')::uuid),
  'routine',
  '(22) api_create_service_request stamped the priority on the placed order');

SELECT is(
  (SELECT count(*)::int FROM public.service_requests
     WHERE encounter_id = current_setting('wumi.test_enc')::uuid AND code_code = '24331-1'),
  1,
  '(23) a PANEL is ONE order — a single service_request row carries the panel LOINC code (D4-21)');

SELECT ok(
  (SELECT code_code IS NULL AND code_display IS NOT NULL
     FROM public.service_requests WHERE id = current_setting('wumi.test_ord_free')::uuid),
  '(26) the free-text fallback order (NULL code + a display) was placed (the honest uncatalogued path)');

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 06 (…0062) — api_create_medication_request (RX-01) fixtures + proofs.
-- Reuse the a5/f5/b5 cohort (doctor a5…01, nurse a5…02, patient b5…01 @ f5…01). A
-- FRESH in-progress encounter (wumi.test_penc) is opened for prescribing — the order
-- block finalized wumi.test_enc. medication_request.write is DOCTOR-ONLY (…0034).
-- Amoxicillin (rxnorm 723) + Amoxicillin/clavulanate (formulary COAMOX-625) are seeded (…0057).
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- Open a fresh in-progress encounter (mints the …0038 grant for the prescribe gate).
SELECT set_config('wumi.test_penc',
  public.api_save_encounter(
    'b5000000-0000-0000-0000-000000000001',
    'f5000000-0000-0000-0000-000000000001',
    'AMB', 'Prescribe visit', NULL, NULL, NULL, NULL, NULL)::text, true);

-- rx1: a DOCTOR prescribe with structured dosage (PLAIN) + encrypted instructions, no override.
SELECT set_config('wumi.test_rx',
  public.api_create_medication_request(
    current_setting('wumi.test_penc')::uuid,
    'http://www.nlm.nih.gov/research/umls/rxnorm', '723', 'Amoxicillin',
    500, 'mg', 'oral', 'BD', 7, 14, 0, 'Take one tablet after food',
    NULL, NULL, NULL, false, NULL)::text, true);

-- rx2: a REFILL of rx1 → prior_prescription_id links back to the original (D4-36, Plan 11 consumes it).
SELECT set_config('wumi.test_rx_refill',
  public.api_create_medication_request(
    current_setting('wumi.test_penc')::uuid,
    'http://www.nlm.nih.gov/research/umls/rxnorm', '723', 'Amoxicillin',
    500, 'mg', 'oral', 'BD', 7, 14, 1, NULL,
    current_setting('wumi.test_rx')::uuid, NULL, NULL, false, NULL)::text, true);

-- rx3: an ALLERGY OVERRIDE → allergy_override=true + a persisted reason (D4-26, Review MEDIUM).
SELECT set_config('wumi.test_rx_ovr',
  public.api_create_medication_request(
    current_setting('wumi.test_penc')::uuid,
    'urn:wumi:formulary', 'COAMOX-625', 'Amoxicillin/clavulanate 625mg tablet',
    625, 'mg', 'oral', 'TDS', 5, 15, 0, 'Complete the full course',
    NULL, NULL, NULL, true, 'Reviewed Penicillin allergy — benefit outweighs risk')::text, true);

-- (32) a NURSE prescribe → not_authorized (medication_request.write is DOCTOR-ONLY, T-04-20).
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_create_medication_request(current_setting('wumi.test_penc')::uuid,
      'http://www.nlm.nih.gov/research/umls/rxnorm', '723', 'Amoxicillin',
      250, 'mg', 'oral', 'OD', 5, 5, 0, NULL, NULL, NULL, NULL, false, NULL)$$,
  'P0001', 'not_authorized',
  '(32) a NURSE prescribe → not_authorized — medication_request.write is DOCTOR-ONLY (T-04-20)');

-- (33) a prescribe on a FINALIZED encounter → linked_encounter_locked_or_invalid (child-write immutability).
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.api_finalize_encounter(current_setting('wumi.test_penc')::uuid);
SELECT throws_ok(
  $$SELECT public.api_create_medication_request(current_setting('wumi.test_penc')::uuid,
      'http://www.nlm.nih.gov/research/umls/rxnorm', '723', 'Amoxicillin',
      500, 'mg', 'oral', 'BD', 7, 14, 0, NULL, NULL, NULL, NULL, false, NULL)$$,
  'P0001', 'linked_encounter_locked_or_invalid',
  '(33) a prescribe on a FINALIZED encounter raises linked_encounter_locked_or_invalid (HIGH #1)');

RESET ROLE;

-- ── Superuser side-effect checks (RLS-bypassed) on the prescriptions ──
-- (30) structured dosage stored PLAIN + readable (Pitfall 6 / T-04-21 — interaction-check-ready).
SELECT is(
  (SELECT dose_quantity::text || '|' || dose_unit || '|' || route || '|' || frequency
     FROM public.medication_requests WHERE id = current_setting('wumi.test_rx')::uuid),
  '500|mg|oral|BD',
  '(30) the structured dosage columns are stored PLAIN + readable (Pitfall 6 / T-04-21)');

-- (31) the free-text instructions narrative is ENCRYPTED (bytea) + decrypts back — ONLY the narrative.
SELECT ok(
  (SELECT dosage_instruction_narrative_cipher IS NOT NULL
            AND authz.decrypt_phi(dosage_instruction_narrative_cipher) = 'Take one tablet after food'
     FROM public.medication_requests WHERE id = current_setting('wumi.test_rx')::uuid),
  '(31) the instructions narrative is encrypted (bytea) + decrypts back — only the narrative is encrypted');

-- (34) a refill sets prior_prescription_id → the care-thread link to the original (D4-36).
SELECT is(
  (SELECT prior_prescription_id FROM public.medication_requests
     WHERE id = current_setting('wumi.test_rx_refill')::uuid),
  current_setting('wumi.test_rx')::uuid,
  '(34) a refill sets prior_prescription_id → the care-thread link to the original prescription (D4-36)');

-- (35) the allergy override PERSISTS allergy_override=true on the row (a real recorded override).
SELECT is(
  (SELECT allergy_override FROM public.medication_requests
     WHERE id = current_setting('wumi.test_rx_ovr')::uuid),
  true,
  '(35) an allergy override persists allergy_override=true on the row (D4-26, Review MEDIUM)');

-- (36) … and the override REASON is persisted (not UI-only).
SELECT is(
  (SELECT allergy_override_reason FROM public.medication_requests
     WHERE id = current_setting('wumi.test_rx_ovr')::uuid),
  'Reviewed Penicillin allergy — benefit outweighs risk',
  '(36) … and the override reason is persisted (a real recorded override, not UI-only)');

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 08 (…0064) — api_get_clinician_worklist (D4-02) + api_cancel_service_request.
-- Fresh self-contained cohort a8…/f8…/b8… so the worklist counts are DETERMINISTIC
-- (never entangled with the a5/b5 orders above).
--   a8…01  doctor @ f8…01 (records the encounters below → they are HIS worklist)
--   b8…01  a patient (gets the DRAFT encounter + an open order)
--   b8…02  a second patient (gets a finalized encounter today → distinct today-patient #2)
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000001','authenticated','authenticated','wl_doctor@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('f8000000-0000-0000-0000-000000000001','Worklist Test Facility');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a8000000-0000-0000-0000-000000000001','f8000000-0000-0000-0000-000000000001','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('b8000000-0000-0000-0000-000000000001', NULL, authz.issue_app_id(), 'Worklist', 'DraftTarget', 'male',   '1970-02-03'),
  ('b8000000-0000-0000-0000-000000000002', NULL, authz.issue_app_id(), 'Worklist', 'SeenTarget',  'female', '1988-04-05');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- A DRAFT (in-progress) encounter for b8…01 — a resume target + today-patient #1.
SELECT set_config('wumi.test_wl_draft',
  public.api_save_encounter(
    'b8000000-0000-0000-0000-000000000001',
    'f8000000-0000-0000-0000-000000000001',
    'AMB', 'Draft worklist visit', NULL, NULL, NULL, NULL, NULL)::text, true);

-- An OPEN order on the draft encounter (my open order).
SELECT set_config('wumi.test_wl_ord',
  public.api_create_service_request(
    current_setting('wumi.test_wl_draft')::uuid,
    'http://loinc.org', '58410-2', 'CBC panel - Blood by Automated count', 'urgent',
    'Worklist order', 'lab', NULL)::text, true);

-- A finalized encounter TODAY for b8…02 — today-patient #2 (distinct patient), NOT a draft.
SELECT set_config('wumi.test_wl_enc2',
  public.api_save_encounter(
    'b8000000-0000-0000-0000-000000000002',
    'f8000000-0000-0000-0000-000000000001',
    'AMB', 'Seen worklist visit', NULL, NULL, NULL, NULL, NULL)::text, true);
SELECT public.api_finalize_encounter(current_setting('wumi.test_wl_enc2')::uuid);

-- ── First worklist read: capture the projection for the count/label assertions. ──
SELECT set_config('wumi.test_wl_json',
  public.api_get_clinician_worklist(NULL)::text, true);

SELECT is(
  (current_setting('wumi.test_wl_json')::jsonb -> 'counts' ->> 'draft_encounters')::int,
  1,
  '(37) api_get_clinician_worklist returns exactly ONE draft encounter (the clinician''s in-progress row)');

SELECT is(
  (current_setting('wumi.test_wl_json')::jsonb -> 'counts' ->> 'today_patients')::int,
  2,
  '(38) today''s patients = 2 DISTINCT patient_ids from the clinician''s own encounters in the CLINIC-LOCAL (Asia/Karachi) day (…0072, supersedes D4-02 UTC)');

SELECT ok(
  (current_setting('wumi.test_wl_json')::jsonb -> 'counts' ->> 'open_orders')::int >= 1,
  '(39) my open orders surfaces the placed, still-unfulfilled order');

-- (41) Minimal labels only: a today-patient carries given_name + app_id, and the whole payload
--      contains NO cnic / cipher / value field (no full PHI in a label — T-04-29).
SELECT ok(
  (current_setting('wumi.test_wl_json')::jsonb -> 'today_patients' -> 0 ->> 'given_name') = 'Worklist'
    AND (current_setting('wumi.test_wl_json')::jsonb -> 'today_patients' -> 0 ->> 'app_id') IS NOT NULL
    AND current_setting('wumi.test_wl_json') NOT ILIKE '%cnic%'
    AND current_setting('wumi.test_wl_json') NOT ILIKE '%cipher%',
  '(41) the worklist returns MINIMAL labels only (name + app_id; no CNIC / cipher / full PHI — T-04-29)');

RESET ROLE;

-- (38b/38c) The worklist "today" boundary is the CLINIC-LOCAL Asia/Karachi calendar day (…0072), NOT
--           the UTC server day (the D4-02 footgun that dropped a just-seen patient when UTC crossed
--           midnight). authz.clinic_day_start() is the single source of truth the worklist filters on.
--           Run as postgres — the authz schema is reachable only outside the authenticated role.
SELECT is(
  (authz.clinic_day_start() AT TIME ZONE 'Asia/Karachi'),
  date_trunc('day', now() AT TIME ZONE 'Asia/Karachi'),
  '(38b) clinic_day_start() is exactly the Asia/Karachi calendar-day start (Pakistan-local)');

SELECT ok(
  EXTRACT(hour FROM authz.clinic_day_start() AT TIME ZONE 'UTC') = 19,
  '(38c) the clinic day starts at 19:00 UTC — 5h BEFORE the UTC calendar-day midnight (…0072), so an early-PKT-morning encounter the old UTC boundary dropped is inside "today" (deterministic: PKT=UTC+5 always; the prior `< date_trunc(day, now())` compare was wall-clock-flaky — false for the 19:00–24:00 UTC window)');

-- (40) The worklist OPEN wrote EXACTLY ONE audited READ row carrying purpose-of-use='administrative'
--      (Review HIGH — the worklist is auditable, not unaudited self-authored).
SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE action = 'READ'
        AND actor_uid = 'a8000000-0000-0000-0000-000000000001'
        AND new_data->>'op' = 'clinician_worklist'
        AND new_data->>'purpose' = 'administrative'$$,
  ARRAY[1],
  '(40) the worklist open wrote EXACTLY ONE audited READ (purpose-of-use=administrative, T-04-29)');

-- (42) Vault exclusion: vault the draft encounter (no live grant) → it drops out of the worklist.
INSERT INTO public.vault_items (patient_id, resource_type, resource_id)
VALUES ('b8000000-0000-0000-0000-000000000001', 'encounter',
        current_setting('wumi.test_wl_draft')::uuid);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT is(
  (public.api_get_clinician_worklist(NULL) -> 'counts' ->> 'draft_encounters')::int,
  0,
  '(42) a patient-VAULTED encounter is EXCLUDED from the worklist (D4-13 / is_vault_blocked)');
RESET ROLE;

-- ════════════════════════════════════════════════════════════════════════════
-- GAP-CLOSURE (Phase-4 completeness audit) — the is_active SUSPENDED-provider gate
-- + 04-02's two untested NON-provider deny paths.
-- Each is_active test is a GENUINE BYPASS test: the suspended user KEEPS their
-- facility_membership (so has_permission — and, for the write RPCs, has_patient_access
-- branch-2 — would STILL pass). Only the coarse-status is_active() gate refuses them;
-- remove that gate and every one of these would proceed. (Previously NO pgTAP would
-- fail if the is_active gate were deleted from these RPCs.)
--   a4…04  a SUSPENDED doctor @ f4…01 (membership present; coarse status suspended)
--   a5…05  a SUSPENDED doctor @ f5…01 (membership present; coarse status suspended)
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a4000000-0000-0000-0000-000000000004','authenticated','authenticated','suspended04@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a5000000-0000-0000-0000-000000000005','authenticated','authenticated','suspended05@test.wumi');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a4000000-0000-0000-0000-000000000004','f4000000-0000-0000-0000-000000000001','doctor'),
  ('a5000000-0000-0000-0000-000000000005','f5000000-0000-0000-0000-000000000001','doctor');

-- Deactivate both — the signup trigger created them status='active'. The schema's only
-- non-active coarse status is 'pending' (…0003 CHECK: status IN ('active','pending')), and
-- is_active() returns COALESCE(status,'pending')='active' → false for a 'pending' user. So a
-- 'pending' coarse status WITH a live facility_membership IS the suspended/deactivated-provider
-- state the is_active gate exists to catch (has_permission reads memberships, not coarse status).
UPDATE authz.user_coarse_roles SET status = 'pending'
  WHERE user_id IN ('a4000000-0000-0000-0000-000000000004',
                    'a5000000-0000-0000-0000-000000000005');

-- (43) The bypass premise: the suspended provider STILL holds the capability via their
--      membership — so is_active is the ONLY thing that can refuse the RPCs below.
SELECT ok(
  EXISTS (SELECT 1 FROM public.facility_memberships
          WHERE user_id = 'a4000000-0000-0000-0000-000000000004'
            AND facility_id = 'f4000000-0000-0000-0000-000000000001' AND role = 'doctor')
  AND NOT (SELECT authz.is_active('a4000000-0000-0000-0000-000000000004')),
  '(43) the suspended provider KEEPS a doctor membership but is_active()=false — the bypass premise');

-- ── (44-46) …0058 RPCs refuse a SUSPENDED-but-membered provider (is_active gate) ──
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000004","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_lookup_patient('7777700001111', NULL)$$,
  'P0001', 'not_authorized',
  '(44) api_lookup_patient refuses a SUSPENDED provider (is_active gate — membership + encounter.write alone would pass)');

SELECT throws_ok(
  $$SELECT public.api_register_patient('1212100005555','Sus','Pended','1990-01-01','male','03001234567', NULL)$$,
  'P0001', 'not_authorized',
  '(45) api_register_patient refuses a SUSPENDED provider (is_active gate — before any create)');

SELECT throws_ok(
  $$SELECT public.api_start_treatment_encounter(
      'b4000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000001','treatment')$$,
  'P0001', 'not_authorized',
  '(46) api_start_treatment_encounter refuses a SUSPENDED provider BEFORE minting a grant / writing a READ (is_active gate)');

-- ── (47-48) 04-02''s two untested deny paths: a NON-provider (no membership) is refused ──
SELECT set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_register_patient('1313100006666','Non','Provider','1990-01-01','female','03007654321', NULL)$$,
  'P0001', 'not_authorized',
  '(47) api_register_patient by a NON-provider (no facility membership) RAISES not_authorized (T-04-05)');
SELECT throws_ok(
  $$SELECT public.api_start_treatment_encounter(
      'b4000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000001','treatment')$$,
  'P0001', 'not_authorized',
  '(48) api_start_treatment_encounter by a NON-provider (not a member of the org) RAISES not_authorized');

-- ── (49-50) …0061/…0062 refuse a SUSPENDED provider (is_active gate). An ACTIVE doctor opens a
--    FRESH in-progress encounter so the ONLY thing denying the suspended caller is is_active
--    (has_permission + the branch-2 treatment grant would both otherwise pass). ───────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.test_ienc',
  public.api_save_encounter(
    'b5000000-0000-0000-0000-000000000001',
    'f5000000-0000-0000-0000-000000000001',
    'AMB', 'Suspended-gate visit', NULL, NULL, NULL, NULL, NULL)::text, true);

SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000005","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_create_service_request(current_setting('wumi.test_ienc')::uuid,
      'http://loinc.org', '4548-4', 'Hemoglobin A1c', 'routine', NULL, 'lab', NULL)$$,
  'P0001', 'not_authorized',
  '(49) api_create_service_request refuses a SUSPENDED provider (is_active gate — service_request.write + branch-2 grant alone would pass)');
SELECT throws_ok(
  $$SELECT public.api_create_medication_request(current_setting('wumi.test_ienc')::uuid,
      'http://www.nlm.nih.gov/research/umls/rxnorm', '723', 'Amoxicillin',
      500, 'mg', 'oral', 'BD', 7, 14, 0, NULL, NULL, NULL, NULL, false, NULL)$$,
  'P0001', 'not_authorized',
  '(50) api_create_medication_request refuses a SUSPENDED provider (is_active gate — doctor med.write + branch-2 grant alone would pass)');

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
