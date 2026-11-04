-- ════════════════════════════════════════════════════════════════════════════
-- Phase-6 Pharmacy Vertical — PHARMACY INBOX RLS gate (RX-03, D6-28/D6-39) · GREENED 06-03.
-- ════════════════════════════════════════════════════════════════════════════
-- Flipped from the Plan-06-01 skip stub to real assertions by Plan 06-03 (migrations
-- …0099/…0100). The masked projection public.pharmacy_inbox_feed IS the pharmacy
-- boundary (postgres_changes honors its SELECT policy per-subscriber), so this file
-- proves that boundary directly: every ALLOW is paired with its DENY/bypass (DF-49 /
-- M-003 "test the BYPASS, not the mechanism").
--
-- ── The load-bearing assertion of this file: the C2 / D6-39 direct-read DENY (17/18) ──
-- RLS is ROW-level, NOT column security. …0034:103 grants SELECT on medication_requests
-- table-wide to `authenticated`, this project has ZERO column-level grants, and every
-- actor is the SAME `authenticated` role — so a column REVOKE could not separate them.
-- If a pharmacy branch were ever added to the base table's SELECT policy (which a
-- realtime subscription on medication_requests would REQUIRE), a pharmacist would read
-- medication_code_display pre-claim with one PostgREST call and defeat D6-28 (M-016).
-- Assertions 17/18 are what make that regression impossible to land silently: they
-- assert the pharmacist reads ZERO base rows — including for the very script whose
-- masked feed row they legitimately CAN see (18 is the precise D6-28 property).
-- Assertion 11 guards the same rule structurally at the catalog level, and 8 proves the
-- feed has no drug column to leak in the first place (the mask is by CONSTRUCTION).
--
-- The fixture drug names are deliberately condition-revealing (an HIV antiretroviral, an
-- antipsychotic, an oncology agent) — exactly the PHI that leaking the drug name would
-- disclose. If 17/18 ever go RED, that is what walked out the door.
--
-- NOTE (M-013): never call authz.pharmacy_sees_medication_request DIRECTLY as
-- `authenticated` — verified 2026-07-17 that `authenticated` has NO USAGE on schema authz
-- (only supabase_auth_admin does, …0003:83), so a direct call raises. The helper is
-- exercised the way production exercises it: THROUGH the feed's RLS policy (a plain
-- SELECT) and through the DEFINER api_* wrappers.
--
-- Fixed-UUID cohort (self-contained → cloud-portable via `supabase test db --linked`):
--   2a…01 Pharmacy A pharmacist @ pharmacy 2f…01   2a…02 Pharmacy B pharmacist @ 2f…02
--   2d…01 ordering DOCTOR @ clinic 2f…09           2c…01 the patient's account (owns 2b…01)
--   2b…01 patient (claimed)                        2b…02 a SECOND patient (isolation deny)
--   2e…01 in-progress encounter (create-RPC fixture)
--   Scripts 20…01 global · 20…02 targeted→A · 20…03 targeted→B · 20…04 non-order
--           (patient-recorded) · 20…05 accepted-by-B · 20…06 global for the 2nd patient
--           · 20…07 lifecycle (active → completed)
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(36);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) Contract shape — the boundary predicate, the realtime scope, and the mask.
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. The boundary helper exists.
SELECT has_function(
  'authz', 'pharmacy_sees_medication_request', ARRAY['uuid','text','uuid','text','text'],
  '(1) authz.pharmacy_sees_medication_request(uuid,text,uuid,text,text) exists — the pharmacy boundary helper');

-- 2. It is SECURITY DEFINER (reads facility_memberships/targets past RLS as the owner).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'pharmacy_sees_medication_request'
     AND pronamespace = 'authz'::regnamespace),
  true,
  '(2) authz.pharmacy_sees_medication_request is SECURITY DEFINER');

-- 3. It is LANGUAGE plpgsql, NOT sql — a sql DEFINER in RLS is inlined → recursion.
SELECT is(
  (SELECT l.lanname FROM pg_proc p JOIN pg_language l ON l.oid = p.prolang
     WHERE p.proname = 'pharmacy_sees_medication_request' AND p.pronamespace = 'authz'::regnamespace),
  'plpgsql',
  '(3) authz.pharmacy_sees_medication_request is plpgsql (never sql — avoids the DEFINER-inline RLS recursion)');

-- 4. The FEED is realtime-published (the masked projection is what pharmacies subscribe to).
SELECT is(
  (SELECT count(*)::int FROM pg_publication_tables
     WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'pharmacy_inbox_feed'),
  1,
  '(4) pharmacy_inbox_feed IS in the supabase_realtime publication (postgres_changes can deliver it, RLS-gated)');

-- 5. D6-39 — medication_requests is NEVER realtime-published. Publishing it would force a pharmacy SELECT
--    branch onto the base table, which is exactly the C2 leak (17/18).
SELECT is(
  (SELECT count(*)::int FROM pg_publication_tables
     WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'medication_requests'),
  0,
  '(5) D6-39: medication_requests is NOT in supabase_realtime (the feed is the only realtime path)');

-- 6/7. The new relations exist.
SELECT has_table('public', 'medication_request_targets',
  '(6) public.medication_request_targets exists (script→pharmacy visibility map)');
SELECT has_table('public', 'pharmacy_inbox_feed',
  '(7) public.pharmacy_inbox_feed exists (the masked projection)');

-- 8. THE MASK, proven at the catalog (not by grepping a migration): pharmacy_inbox_feed carries NO drug
--    identity, NO dosage and NO cipher column. This is what makes D6-28 hold BY CONSTRUCTION — there is
--    no column for any policy bug, publication mis-scope or direct read to leak.
SELECT is(
  (SELECT COALESCE(array_agg(attname::text ORDER BY attname), ARRAY[]::text[])
     FROM pg_attribute
    WHERE attrelid = 'public.pharmacy_inbox_feed'::regclass
      AND attnum > 0 AND NOT attisdropped
      AND (attname ILIKE '%medication_code%' OR attname ILIKE '%dosage%' OR attname ILIKE '%cipher%'
           OR attname ILIKE '%drug%' OR attname ILIKE '%given_name%' OR attname ILIKE '%family_name%')),
  ARRAY[]::text[],
  '(8) D6-28 MASK: pharmacy_inbox_feed has NO drug/dosage/cipher/name column at all (the mask is by construction)');

-- 9. The masked inbox read exists and is SECURITY DEFINER.
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_get_pharmacy_inbox'
     AND pronamespace = 'public'::regnamespace),
  true,
  '(9) public.api_get_pharmacy_inbox(int,int) exists and is SECURITY DEFINER');

-- 10. It reads the FEED and cannot project a drug name / name / decrypt.
SELECT ok(
  pg_get_functiondef('public.api_get_pharmacy_inbox(int,int)'::regprocedure) ILIKE '%pharmacy_inbox_feed%'
  AND pg_get_functiondef('public.api_get_pharmacy_inbox(int,int)'::regprocedure) NOT ILIKE '%medication_code%'
  AND pg_get_functiondef('public.api_get_pharmacy_inbox(int,int)'::regprocedure) NOT ILIKE '%given_name%'
  AND pg_get_functiondef('public.api_get_pharmacy_inbox(int,int)'::regprocedure) NOT ILIKE '%family_name%'
  AND pg_get_functiondef('public.api_get_pharmacy_inbox(int,int)'::regprocedure) NOT ILIKE '%decrypt%',
  '(10) api_get_pharmacy_inbox reads pharmacy_inbox_feed and has NO medication_code / name / decrypt (D6-28)');

-- 11. C2 STRUCTURAL GUARD — the base medication_requests SELECT policy carries NO pharmacy branch.
--     A future "just add a pharmacy OR-branch so realtime works" edit fails HERE, at the catalog, even if
--     someone also rewrote the row-count assertions below.
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'medication_requests' AND cmd = 'SELECT'
      AND (qual ILIKE '%pharmacy%' OR qual ILIKE '%accepted_by_org%')),
  '(11) C2/D6-39: the base medication_requests SELECT policy has NO pharmacy branch (patient-self/bypass only)');

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures. A bare auth.users insert fires the signup trigger → an ACTIVE
-- user_coarse_roles row, so is_active() is true for every fixture user. The pharmacy
-- ROLE that the boundary reads is facility_memberships.role, not the coarse role.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','2a000000-0000-0000-0000-000000000001','authenticated','authenticated','pharmA_rx@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','2a000000-0000-0000-0000-000000000002','authenticated','authenticated','pharmB_rx@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','2d000000-0000-0000-0000-000000000001','authenticated','authenticated','rx_ordering_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','2c000000-0000-0000-0000-000000000001','authenticated','authenticated','rxinbox_patient@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('2f000000-0000-0000-0000-000000000001','Rx Inbox Test — Pharmacy A','pharmacy'),
  ('2f000000-0000-0000-0000-000000000002','Rx Inbox Test — Pharmacy B','pharmacy'),
  ('2f000000-0000-0000-0000-000000000009','Rx Inbox Test — Ordering Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('2a000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000001','pharmacist'),
  ('2a000000-0000-0000-0000-000000000002','2f000000-0000-0000-0000-000000000002','pharmacist'),
  ('2d000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000009','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('2b000000-0000-0000-0000-000000000001','2c000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Rx', 'Patient', 'female', '1990-02-03'),
  ('2b000000-0000-0000-0000-000000000002', NULL,                                   authz.issue_app_id(), 'Other', 'RxPatient', 'male', '1985-07-11');

-- In-progress encounter at the ordering clinic (the create-RPC treatment-grant fixture).
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('2e000000-0000-0000-0000-000000000001','2b000000-0000-0000-0000-000000000001',
        '2f000000-0000-0000-0000-000000000009','in-progress','AMB', now(),
        '2d000000-0000-0000-0000-000000000001');

-- Scripts (inserted as superuser → RLS-bypassed; the feed trigger fires for each).
-- The drug names are deliberately condition-revealing — they ARE the PHI the mask protects.
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, status, intent, medication_code_display,
   visibility_scope, pharmacy_display_category, priority, accepted_by, accepted_by_org, authored_on)
VALUES
  -- 20…01 GLOBAL unclaimed script (every pharmacy sees its masked row).
  ('20000000-0000-0000-0000-000000000001','2b000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000009','active','order','Efavirenz 600mg',
   'global','Medication','routine', NULL, NULL, now() - interval '5 hours'),
  -- 20…02 NAMED → Pharmacy A only.
  ('20000000-0000-0000-0000-000000000002','2b000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000009','active','order','Olanzapine 10mg',
   'named','Medication','urgent', NULL, NULL, now() - interval '4 hours'),
  -- 20…03 NAMED → Pharmacy B only (the targeting bypass fixture).
  ('20000000-0000-0000-0000-000000000003','2b000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000009','active','order','Tamoxifen 20mg',
   'named','Medication','routine', NULL, NULL, now() - interval '3 hours'),
  -- 20…04 NON-ORDER (intent='plan' — a patient-recorded/self-asserted med, not a dispensable script).
  --       No pharmacy may ever see it, and the trigger must never admit it to the feed.
  ('20000000-0000-0000-0000-000000000004','2b000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000009','active','plan','Patient-recorded vitamin D',
   'global','Medication','routine', NULL, NULL, now() - interval '2 hours'),
  -- 20…05 ACCEPTED by Pharmacy B (its In-progress lane; hidden from Pharmacy A).
  ('20000000-0000-0000-0000-000000000005','2b000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000009','active','order','Metformin 500mg',
   'global','Medication','routine','2a000000-0000-0000-0000-000000000002','2f000000-0000-0000-0000-000000000002', now() - interval '1 hour'),
  -- 20…06 GLOBAL script for a DIFFERENT patient (patient-isolation deny; pharmacy cross-patient allow).
  ('20000000-0000-0000-0000-000000000006','2b000000-0000-0000-0000-000000000002','2f000000-0000-0000-0000-000000000009','active','order','Amoxicillin 500mg',
   'global','Medication','stat', NULL, NULL, now() - interval '30 minutes'),
  -- 20…07 lifecycle fixture (active now; flipped to completed at assertion 33).
  ('20000000-0000-0000-0000-000000000007','2b000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000009','active','order','Lifecycle script',
   'global','Medication','routine', NULL, NULL, now() - interval '20 minutes');

-- Visibility targets for the two named scripts.
INSERT INTO public.medication_request_targets (medication_request_id, target_type, target_id) VALUES
  ('20000000-0000-0000-0000-000000000002','pharmacy','2f000000-0000-0000-0000-000000000001'),  -- 20…02 → Pharmacy A
  ('20000000-0000-0000-0000-000000000003','pharmacy','2f000000-0000-0000-0000-000000000002');  -- 20…03 → Pharmacy B

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) The ALLOW + DENY matrix under the FEED's real RLS SELECT policy (the boundary).
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;

-- ── As Pharmacy A (2a…01) ─────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"2a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 12. ALLOW — the global unclaimed script's masked row is visible.
SELECT is(
  (SELECT count(*)::int FROM public.pharmacy_inbox_feed WHERE medication_request_id = '20000000-0000-0000-0000-000000000001'),
  1, '(12) ALLOW: Pharmacy A sees the GLOBAL unclaimed script''s masked feed row');

-- 13. ALLOW — a script targeted at Pharmacy A is visible.
SELECT is(
  (SELECT count(*)::int FROM public.pharmacy_inbox_feed WHERE medication_request_id = '20000000-0000-0000-0000-000000000002'),
  1, '(13) ALLOW: Pharmacy A sees the script TARGETED at its own facility');

-- 14. DENY (the targeting bypass) — a script targeted only at Pharmacy B is NOT visible to A.
SELECT is(
  (SELECT count(*)::int FROM public.pharmacy_inbox_feed WHERE medication_request_id = '20000000-0000-0000-0000-000000000003'),
  0, '(14) DENY: Pharmacy A gets 0 feed rows for a script targeted only at ANOTHER pharmacy (DF-49 bypass)');

-- 15. DENY — a script accepted by Pharmacy B is NOT visible to Pharmacy A.
SELECT is(
  (SELECT count(*)::int FROM public.pharmacy_inbox_feed WHERE medication_request_id = '20000000-0000-0000-0000-000000000005'),
  0, '(15) DENY: Pharmacy A does NOT see a script ACCEPTED by another pharmacy');

-- 16. ALLOW — a pharmacy spans patients (the inbox is cross-patient by design, App-ID-only).
SELECT is(
  (SELECT count(*)::int FROM public.pharmacy_inbox_feed WHERE medication_request_id = '20000000-0000-0000-0000-000000000006'),
  1, '(16) ALLOW: a pharmacy is cross-patient — Pharmacy A sees another patient''s GLOBAL script (masked)');

-- ── 17/18. THE C2 / D6-39 BYPASS DENY — the load-bearing assertions of this file (M-016). ──
-- 17. A direct PostgREST-shaped read of the drug name across ALL active orders, as a pharmacist,
--     returns ZERO rows. This is the exact call a pharmacy client could make
--     (GET /rest/v1/medication_requests?select=medication_code_display&status=eq.active&intent=eq.order).
SELECT is(
  (SELECT count(*)::int FROM public.medication_requests
     WHERE status = 'active' AND intent = 'order'),
  0,
  '(17) C2 DENY: a pharmacist''s DIRECT read of medication_requests (the drug name) returns 0 rows — the base table has NO pharmacy SELECT branch (M-016)');

-- 18. The precise D6-28 property: for the very script whose masked feed row Pharmacy A legitimately SEES
--     (20…01, asserted at 12), the pharmacist STILL cannot read the base row — so the drug name
--     ('Efavirenz 600mg', which would disclose the patient''s HIV status) is unreachable pre-claim.
SELECT is(
  (SELECT count(*)::int FROM public.medication_requests WHERE id = '20000000-0000-0000-0000-000000000001'),
  0,
  '(18) C2 DENY (the precise D6-28 property): the script whose MASKED row Pharmacy A can see is STILL unreadable on the base table — the drug name never leaks pre-claim');

-- 19. DENY — a NON-ORDER (patient-recorded, intent='plan') med is never admitted to the feed at all.
SELECT is(
  (SELECT count(*)::int FROM public.pharmacy_inbox_feed WHERE medication_request_id = '20000000-0000-0000-0000-000000000004'),
  0, '(19) DENY: a non-order (patient-recorded, intent=plan) med never enters the feed — no pharmacy sees it');

-- ── As Pharmacy B (2a…02) ─────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"2a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- 20. ALLOW — Pharmacy B sees the global script.
SELECT is(
  (SELECT count(*)::int FROM public.pharmacy_inbox_feed WHERE medication_request_id = '20000000-0000-0000-0000-000000000001'),
  1, '(20) ALLOW: Pharmacy B sees the GLOBAL unclaimed script');

-- 21. ALLOW — Pharmacy B sees its OWN accepted script (In-progress lane, branch a).
SELECT is(
  (SELECT count(*)::int FROM public.pharmacy_inbox_feed WHERE medication_request_id = '20000000-0000-0000-0000-000000000005'),
  1, '(21) ALLOW: Pharmacy B sees the script IT accepted (its In-progress lane)');

-- 22. DENY — Pharmacy B does NOT see a script targeted only at Pharmacy A (the bypass, both directions).
SELECT is(
  (SELECT count(*)::int FROM public.pharmacy_inbox_feed WHERE medication_request_id = '20000000-0000-0000-0000-000000000002'),
  0, '(22) DENY: Pharmacy B does NOT see a script targeted only at Pharmacy A (bypass, both directions)');

-- ── As the patient (2c…01) ────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"2c000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 23. SELF — the patient still sees their OWN prescription on the base table (self branch intact:
--     the C2 fix removed nothing the patient had).
SELECT is(
  (SELECT count(*)::int FROM public.medication_requests WHERE id = '20000000-0000-0000-0000-000000000001'),
  1, '(23) SELF: the patient still reads their OWN prescription on the base table (self branch intact)');

-- 24. DENY — the patient does NOT see another patient''s prescription.
SELECT is(
  (SELECT count(*)::int FROM public.medication_requests WHERE id = '20000000-0000-0000-0000-000000000006'),
  0, '(24) DENY: the patient does NOT see another patient''s prescription (self isolation preserved)');

-- 25. DENY — a non-pharmacist cannot read the feed at all (the feed is not a public list).
SELECT is(
  (SELECT count(*)::int FROM public.pharmacy_inbox_feed),
  0, '(25) DENY: the patient (no pharmacist membership) reads ZERO rows from pharmacy_inbox_feed');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) The create RPC — M9 both call shapes + targeting + the H7 persisted ack/override.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"2d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- M9 (overload safety): the LEGACY call shape — the original 12 required args, exactly as every
-- pre-06-03 caller invokes it. If the …0062 17-arg overload had survived beside the new 22-arg one,
-- THIS call raises 42725 "function is not unique" at runtime (the 2026-07-12 bug, M-031/M9).
SELECT set_config('wumi.rx_legacy',
  public.api_create_medication_request(
    '2e000000-0000-0000-0000-000000000001', NULL, NULL, 'Legacy-shape script',
    500, 'mg', 'oral', 'BD', 7, 14, 1, 'Take with food')::text, true);

-- M9: the NEW targeted shape (named notation) — visibility + targets + priority + the H7 ack/override.
SELECT set_config('wumi.rx_targeted',
  public.api_create_medication_request(
    p_encounter_id => '2e000000-0000-0000-0000-000000000001',
    p_system => NULL, p_code => NULL, p_display => 'Targeted-shape script',
    p_dose_quantity => 250, p_dose_unit => 'mg', p_route => 'oral', p_frequency => 'OD',
    p_duration_days => 5, p_dispense_quantity => 5, p_refills_allowed => 0,
    p_instructions => 'Finish the course',
    p_visibility_scope => 'named',
    p_target_pharmacy_ids => ARRAY['2f000000-0000-0000-0000-000000000001'::uuid],
    p_priority => 'urgent',
    p_prescribe_interaction_ack => '{"tier":"major","pair":"warfarin+amoxicillin"}'::jsonb,
    p_prescribe_interaction_override => 'Benefit outweighs bleeding risk; INR monitored weekly')::text, true);

RESET ROLE;

-- 26. M9 — the LEGACY shape resolved (no 42725) and defaults to global / 0 targets / routine / NULL ack.
SELECT ok(
  (SELECT visibility_scope FROM public.medication_requests WHERE id = current_setting('wumi.rx_legacy')::uuid) = 'global'
  AND (SELECT priority FROM public.medication_requests WHERE id = current_setting('wumi.rx_legacy')::uuid) = 'routine'
  AND (SELECT prescribe_interaction_ack FROM public.medication_requests WHERE id = current_setting('wumi.rx_legacy')::uuid) IS NULL
  AND (SELECT count(*) FROM public.medication_request_targets
         WHERE medication_request_id = current_setting('wumi.rx_legacy')::uuid) = 0,
  '(26) M9: the LEGACY api_create_medication_request call shape resolves (no 42725) → global, 0 targets, routine, NULL ack');

-- 27. M9 — the NEW targeted shape resolved: named + exactly 1 pharmacy target + priority persisted.
SELECT ok(
  (SELECT visibility_scope FROM public.medication_requests WHERE id = current_setting('wumi.rx_targeted')::uuid) = 'named'
  AND (SELECT priority FROM public.medication_requests WHERE id = current_setting('wumi.rx_targeted')::uuid) = 'urgent'
  AND (SELECT count(*) FROM public.medication_request_targets
         WHERE medication_request_id = current_setting('wumi.rx_targeted')::uuid AND target_type = 'pharmacy') = 1,
  '(27) M9: the TARGETED call shape resolves → visibility_scope=named + exactly 1 pharmacy target + priority=urgent');

-- 28. H7/D6-10 — the prescribe-time override is PERSISTED and genuinely ENCRYPTED: the ack is queryable
--     plain jsonb, the reason round-trips through authz.decrypt_phi, and the stored bytea does NOT contain
--     the plaintext (proving it is a real cipher, not a cast — M-003: assert the property, not the call).
SELECT ok(
  (SELECT prescribe_interaction_ack->>'tier' FROM public.medication_requests
     WHERE id = current_setting('wumi.rx_targeted')::uuid) = 'major'
  AND (SELECT prescribe_interaction_override_cipher FROM public.medication_requests
         WHERE id = current_setting('wumi.rx_targeted')::uuid) IS NOT NULL
  AND (SELECT position('Benefit outweighs'::bytea in prescribe_interaction_override_cipher) FROM public.medication_requests
         WHERE id = current_setting('wumi.rx_targeted')::uuid) = 0
  AND (SELECT authz.decrypt_phi(prescribe_interaction_override_cipher) FROM public.medication_requests
         WHERE id = current_setting('wumi.rx_targeted')::uuid) = 'Benefit outweighs bleeding risk; INR monitored weekly',
  '(28) H7/D6-10: the prescribe-time ack persists as queryable jsonb and the override reason is genuinely ENCRYPTED (no plaintext in the bytea; decrypt_phi round-trips)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) Target validity (Review-M / the labs W-2 lesson) — no undeliverable orphan script.
--     throws_ok savepoint-rolls back each failed call.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"2d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 29. named + NULL targets → no_valid_targets.
SELECT throws_ok(
  $$SELECT public.api_create_medication_request(
      '2e000000-0000-0000-0000-000000000001', NULL, NULL, 'Named no-target script',
      1, 'mg', 'oral', 'OD', 1, 1, 0, 'x', NULL, NULL, NULL, false, NULL, 'named', NULL)$$,
  'P0001', 'no_valid_targets',
  '(29) target-validity: a named script with NULL targets throws no_valid_targets (no undeliverable orphan)');

-- 30. named + EMPTY array → no_valid_targets.
SELECT throws_ok(
  $$SELECT public.api_create_medication_request(
      '2e000000-0000-0000-0000-000000000001', NULL, NULL, 'Named empty-array script',
      1, 'mg', 'oral', 'OD', 1, 1, 0, 'x', NULL, NULL, NULL, false, NULL, 'named', ARRAY[]::uuid[])$$,
  'P0001', 'no_valid_targets',
  '(30) target-validity: a named script with an EMPTY target array throws no_valid_targets');

-- 31. named + a STALE/unknown facility UUID → no_valid_targets.
SELECT throws_ok(
  $$SELECT public.api_create_medication_request(
      '2e000000-0000-0000-0000-000000000001', NULL, NULL, 'Named stale-uuid script',
      1, 'mg', 'oral', 'OD', 1, 1, 0, 'x', NULL, NULL, NULL, false, NULL, 'named',
      ARRAY['2f000000-0000-0000-0000-0000000000ff'::uuid])$$,
  'P0001', 'no_valid_targets',
  '(31) target-validity: a named script whose target UUID does not exist throws no_valid_targets');

-- 32. targeted + a NON-PHARMACY facility (the ordering clinic) → filtered to 0 → no_valid_targets.
SELECT throws_ok(
  format($$SELECT public.api_create_medication_request(
      '2e000000-0000-0000-0000-000000000001', NULL, NULL, 'Targeted non-pharmacy script',
      1, 'mg', 'oral', 'OD', 1, 1, 0, 'x', NULL, NULL, NULL, false, NULL, 'targeted', ARRAY[%L::uuid])$$,
      '2f000000-0000-0000-0000-000000000009'),
  'P0001', 'no_valid_targets',
  '(32) target-validity: a targeted script whose only facility is a NON-pharmacy (clinic) throws no_valid_targets');

RESET ROLE;

-- 33. The rejected scripts left NO orphan base row AND no orphan feed row (the RAISE rolled back the
--     insert, its feed row and its audit row together).
SELECT ok(
  (SELECT count(*)::int FROM public.medication_requests
     WHERE medication_code_display IN ('Named no-target script','Named empty-array script',
                                       'Named stale-uuid script','Targeted non-pharmacy script')) = 0
  AND (SELECT count(*)::int FROM public.pharmacy_inbox_feed f
         JOIN public.medication_requests mr ON mr.id = f.medication_request_id
        WHERE mr.medication_code_display LIKE '%no-target%') = 0,
  '(33) target-validity: every rejected script rolled back — no orphan base row and no orphan feed row persists');

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) Feed lifecycle + the masked inbox read.
-- ══════════════════════════════════════════════════════════════════════════════

-- 34. LIFECYCLE — the feed row exists while the script is inbox-eligible and is DELETED the moment it
--     completes, so it drops out of every pharmacy inbox (and realtime emits the removal) without the
--     base row ever being pharmacy-readable.
SELECT ok(
  (SELECT count(*)::int FROM public.pharmacy_inbox_feed
     WHERE medication_request_id = '20000000-0000-0000-0000-000000000007') = 1,
  '(34a) LIFECYCLE: an inbox-eligible script HAS a masked feed row');

UPDATE public.medication_requests SET status = 'completed'
  WHERE id = '20000000-0000-0000-0000-000000000007';

SELECT is(
  (SELECT count(*)::int FROM public.pharmacy_inbox_feed
     WHERE medication_request_id = '20000000-0000-0000-0000-000000000007'),
  0,
  '(34b) LIFECYCLE: completing the script DELETES its feed row (it leaves every pharmacy inbox)');

-- 35. api_get_pharmacy_inbox as Pharmacy A: returns rows carrying App-ID + coarse category and NO name/
--     drug key, and its WHERE does NOT diverge from the RLS boundary — it EXCLUDES the B-targeted script
--     (20…03) and the non-order med (20…04). A wrapper-only leak (widening past the RLS predicate) would
--     stay green without this exclusion check (the I-20 lab lesson).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"2a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  (SELECT count(*) FROM jsonb_array_elements(public.api_get_pharmacy_inbox(50, 0)) AS e) >= 1
  AND EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_get_pharmacy_inbox(50, 0)) AS e
     WHERE e ? 'patient_app_id' AND e ? 'pharmacy_display_category')
  AND NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_get_pharmacy_inbox(50, 0)) AS e
     WHERE e ? 'name' OR e ? 'given_name' OR e ? 'family_name' OR e ? 'patient_name'
        OR e ? 'medication_code_display' OR e ? 'medication_code_code')
  AND NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_get_pharmacy_inbox(50, 0)) AS e
     WHERE e->>'id' IN ('20000000-0000-0000-0000-000000000003',   -- targeted only at Pharmacy B
                        '20000000-0000-0000-0000-000000000004')), -- non-order (patient-recorded)
  '(35) api_get_pharmacy_inbox: App-ID + coarse category only (NO name, NO drug key) and it EXCLUDES the B-targeted + non-order scripts (the wrapper matches the RLS boundary, I-20)');
RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
