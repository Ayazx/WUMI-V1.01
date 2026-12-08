-- ════════════════════════════════════════════════════════════════════════════
-- Phase-5 Labs Vertical — LAB CLAIM + ORDER-DETAIL gate (LAB-02, D5-01/32) · GREENED 05-03.
-- Two things prove out here (both Plan 05-03):
--   • ORDER-DETAIL OPEN (Task 2, …0078) — api_get_lab_order_detail decrypts the clinical
--       reason + reveals age/sex ONLY on the ACCEPTED branch (accepted_by_org ∈ caller
--       memberships, C1/D5-32), writing exactly ONE audit READ row; a PRE-ACCEPT caller (can
--       SEE/claim but has not accepted) and a NON-HOLDING caller are BOTH denied (the C1
--       pre-accept-decrypt DENY — DF-49 "test the bypass", threat T-05-09).
--   • ATOMIC CLAIM + reject/hold (Task 3, …0079) — flipped from the skip below: two claims →
--       exactly one claimed:true, the other claimed:false (the loser RETURNs a status, never
--       RAISEs — the …0042 Rule-1 lesson); a non-lab caller → not_a_lab_member; reject→revoked
--       (row persists) + provider notification + short-reason DENY; hold→on-hold.
--
-- Analog: report_access_test.sql (role/JWT switch L139-159) + lab_inbox_rls_test.sql (fixed-UUID
-- cohort + signup-trigger fixture idiom) + …0064 api_cancel_service_request + …0027 audited bracket.
-- Fixed-UUID cohort: 3a…01 Lab A tech @ lab 3f…01 · 3a…02 Lab B tech @ lab 3f…02 ·
--   3d…01 ordering DOCTOR @ clinic 3f…09 (also the non-lab authority-DENY caller) · patient 3b…01.
--   Orders — a1 accepted-by-A (detail ALLOW) · c1 unclaimed global (pre-accept DENY + Task-3 claim) ·
--   b1 accepted-by-B (no-relationship DENY) · d1 accepted-by-A (Task-3 reject) · e1 accepted-by-A
--   (Task-3 hold). Reasons encrypted so the ACCEPTED-branch decrypt returns real plaintext.
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(19);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained). A bare auth.users insert fires the signup trigger →
-- an ACTIVE user_coarse_roles row, so is_active() is true for every fixture user.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','3a000000-0000-0000-0000-000000000001','authenticated','authenticated','claim_labA_tech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','3a000000-0000-0000-0000-000000000002','authenticated','authenticated','claim_labB_tech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','3d000000-0000-0000-0000-000000000001','authenticated','authenticated','claim_ordering_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','3c000000-0000-0000-0000-000000000001','authenticated','authenticated','claim_patient@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('3f000000-0000-0000-0000-000000000001','Lab Claim Test — Lab A','lab'),
  ('3f000000-0000-0000-0000-000000000002','Lab Claim Test — Lab B','lab'),
  ('3f000000-0000-0000-0000-000000000009','Lab Claim Test — Ordering Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('3a000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000001','lab_technician'),
  ('3a000000-0000-0000-0000-000000000002','3f000000-0000-0000-0000-000000000002','lab_technician'),
  ('3d000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000009','doctor');   -- NOT a lab member

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('3b000000-0000-0000-0000-000000000001','3c000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Claim', 'Patient', 'female', '1990-02-15');

-- The ordering provider's encounter (recorded_by resolves the notification recipient in Task 3).
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('3e000000-0000-0000-0000-000000000001','3b000000-0000-0000-0000-000000000001',
        '3f000000-0000-0000-0000-000000000009','in-progress','AMB', now(),
        '3d000000-0000-0000-0000-000000000001');

-- Orders (superuser → RLS-bypassed). Reasons encrypted via authz.encrypt_phi so the ACCEPTED-branch
-- decrypt returns real plaintext. accepted_by* set explicitly to place each order in the right lane.
INSERT INTO public.service_requests
  (id, patient_id, organization_id, encounter_id, status, intent, code_display,
   reason_narrative_cipher, fulfillment_actor, visibility_scope, accepted_by, accepted_by_org, authored_on)
VALUES
  -- a1 ACCEPTED by Lab A — the detail-open ALLOW (Lab A decrypts the reason + sees age/sex).
  ('30000000-0000-0000-0000-0000000000a1','3b000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000009','3e000000-0000-0000-0000-000000000001','active','order','CBC panel',
   authz.encrypt_phi('Suspected iron-deficiency anemia - CBC'),'lab','global','3a000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000001', now() - interval '5 hours'),
  -- c1 UNCLAIMED global — Lab A can SEE/claim it but has NOT accepted → pre-accept-decrypt DENY;
  --    also the Task-3 atomic-claim target.
  ('30000000-0000-0000-0000-0000000000c1','3b000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000009','3e000000-0000-0000-0000-000000000001','active','order','CMP panel',
   authz.encrypt_phi('Fatigue workup - CMP'),'lab','global', NULL, NULL, now() - interval '4 hours'),
  -- b1 ACCEPTED by Lab B — Lab A has NO relationship → detail-open DENY.
  ('30000000-0000-0000-0000-0000000000b1','3b000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000009','3e000000-0000-0000-0000-000000000001','active','order','Lipid panel',
   authz.encrypt_phi('Cardiac risk - lipids'),'lab','global','3a000000-0000-0000-0000-000000000002','3f000000-0000-0000-0000-000000000002', now() - interval '3 hours'),
  -- d1 ACCEPTED by Lab A — the Task-3 reject target (status flips to revoked; row persists).
  ('30000000-0000-0000-0000-0000000000d1','3b000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000009','3e000000-0000-0000-0000-000000000001','active','order','TSH',
   authz.encrypt_phi('Thyroid screen'),'lab','global','3a000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000001', now() - interval '2 hours'),
  -- e1 ACCEPTED by Lab A — the Task-3 hold target (status flips to on-hold).
  ('30000000-0000-0000-0000-0000000000e1','3b000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000009','3e000000-0000-0000-0000-000000000001','active','order','HbA1c',
   authz.encrypt_phi('Diabetes monitoring'),'lab','global','3a000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000001', now() - interval '1 hour');

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) ORDER-DETAIL OPEN (Task 2, …0078) — the ACCEPTED-branch-only decrypt gate (C1/D5-32).
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. api_get_lab_order_detail(uuid) exists and is SECURITY DEFINER (the audited decrypt read).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_get_lab_order_detail'
     AND pronamespace = 'public'::regnamespace),
  true,
  '(1) public.api_get_lab_order_detail(uuid) exists and is SECURITY DEFINER');

-- 2. C1 grep guard — the body gates on accepted_by_org and NEVER calls lab_sees_service_request
--    (whose unclaimed branch would decrypt the reason pre-accept, violating D5-32).
SELECT ok(
  (SELECT prosrc FROM pg_proc
    WHERE pronamespace = 'public'::regnamespace
      AND proname IN ('api_get_lab_order_detail', 'api_get_lab_order_detail_unbudgeted')
    ORDER BY proname DESC LIMIT 1) ILIKE '%accepted_by_org%'
  AND (SELECT prosrc FROM pg_proc
        WHERE pronamespace = 'public'::regnamespace
          AND proname IN ('api_get_lab_order_detail', 'api_get_lab_order_detail_unbudgeted')
        ORDER BY proname DESC LIMIT 1) NOT ILIKE '%lab_sees_service_request%',
  '(2) api_get_lab_order_detail gates the decrypt on accepted_by_org, NOT lab_sees_service_request (C1/D5-32)');

SET LOCAL ROLE authenticated;

-- ── As Lab A (3a…01) — opens the order IT accepted exactly ONCE (captured for reason/age/sex). ──
SELECT set_config('request.jwt.claims',
  '{"sub":"3a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.det',
  public.api_get_lab_order_detail('30000000-0000-0000-0000-0000000000a1')::text, true);

-- 3. ALLOW — the clinical reason decrypts to its real plaintext (D5-32/33; accepted branch).
SELECT is(
  (current_setting('wumi.det')::jsonb ->> 'reason'),
  'Suspected iron-deficiency anemia - CBC',
  '(3) ALLOW: an ACCEPTED order decrypts the clinical reason for its holding lab (D5-32)');

-- 4. ALLOW — minimal demographics are revealed: age computed + sex present (D5-33).
SELECT ok(
  (current_setting('wumi.det')::jsonb ->> 'patient_age') IS NOT NULL
  AND (current_setting('wumi.det')::jsonb ->> 'patient_sex') = 'female',
  '(4) ALLOW: the accepted order reveals patient age + sex (D5-33)');

-- 6. DENY (pre-accept) — Lab A can SEE the unclaimed global order but has NOT accepted it → the
--    decrypt is refused (the C1 pre-accept-decrypt DENY; NOT gated on lab_sees_service_request).
SELECT throws_ok(
  $$SELECT public.api_get_lab_order_detail('30000000-0000-0000-0000-0000000000c1')$$,
  'P0001', 'not_authorized',
  '(6) DENY (pre-accept): a lab that can SEE/claim but has NOT accepted cannot decrypt (C1/D5-32/DF-49)');

-- 7. DENY (no relationship) — Lab A opens an order accepted by Lab B → not_authorized.
SELECT throws_ok(
  $$SELECT public.api_get_lab_order_detail('30000000-0000-0000-0000-0000000000b1')$$,
  'P0001', 'not_authorized',
  '(7) DENY: a lab with NO relationship to the order (accepted by another lab) is refused');

RESET ROLE;

-- 5. AUDIT-02 — the single successful open above wrote EXACTLY ONE READ row for the patient
--    (op=lab_order_detail); the two DENY opens raised before the audit INSERT → no extra rows.
SELECT is(
  (SELECT count(*)::int FROM authz.audit_log
     WHERE table_name = 'patients' AND row_pk = '3b000000-0000-0000-0000-000000000001'
       AND action = 'READ' AND new_data ->> 'op' = 'lab_order_detail'),
  1,
  '(5) the successful order-open wrote EXACTLY ONE audit READ row (pre-accept DENYs wrote none)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) ATOMIC CLAIM (…0079) — first-writer-wins; the loser RETURNs a status, never RAISEs.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;

-- ── As Lab A (3a…01) — claims the unclaimed global order c1 (the winner). ──────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"3a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 8. ALLOW (winner) — the first claim succeeds.
SELECT is(
  (public.api_accept_service_request('30000000-0000-0000-0000-0000000000c1', NULL) ->> 'claimed'),
  'true',
  '(8) ALLOW (claim winner): the first lab to accept an unclaimed order → claimed:true');

-- 9. The winning claim stamped accepted_by_org = the caller's OWN lab (never a client-supplied org).
SELECT is(
  (SELECT accepted_by_org FROM public.service_requests WHERE id = '30000000-0000-0000-0000-0000000000c1'),
  '3f000000-0000-0000-0000-000000000001'::uuid,
  '(9) the winning claim stamped accepted_by_org = the caller''s own lab facility');

-- ── As Lab B (3a…02) — a second concurrent claim of the SAME order (the loser). ────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"3a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- 10. LOSER — a second claim RETURNs {claimed:false, already_accepted} and does NOT RAISE (the …0042
--     Rule-1 lesson: a RAISE would roll back the audit rows the loser path needs). If it raised, this
--     assertion would ERROR — so a passing `is` proves the RETURN-not-RAISE contract.
SELECT is(
  public.api_accept_service_request('30000000-0000-0000-0000-0000000000c1', NULL),
  jsonb_build_object('claimed', false, 'reason', 'already_accepted'),
  '(10) LOSER: a second concurrent claim → {claimed:false, already_accepted}, never RAISE (…0042 lesson)');

-- ── As the ordering DOCTOR (3d…01 — NOT a lab member) — the authority DENY. ────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"3d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 11. DENY (authority) — a non-lab caller cannot claim → not_a_lab_member.
SELECT throws_ok(
  $$SELECT public.api_accept_service_request('30000000-0000-0000-0000-0000000000b1', NULL)$$,
  'P0001', 'not_a_lab_member',
  '(11) DENY: a non-lab caller cannot accept an order → not_a_lab_member');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) REJECT (…0079) — the HOLDING lab only; required reason; status→revoked (row persists) + notify.
-- ══════════════════════════════════════════════════════════════════════════════

-- ── As Lab B (3a…02) — does NOT hold d1 (held by Lab A) → reject DENY. ─────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"3a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- 12. DENY — a lab NOT holding the order cannot reject it (a valid-length reason is supplied so it is
--     the authority check, not the reason guard, that fires).
SELECT throws_ok(
  $$SELECT public.api_reject_service_request('30000000-0000-0000-0000-0000000000d1', 'Wrong specimen received for this test')$$,
  'P0001', 'not_authorized',
  '(12) DENY: a lab NOT holding the order cannot reject it (not_authorized)');

-- ── As Lab A (3a…01) — holds d1. ──────────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"3a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 13. DENY — an empty/short reason is rejected (< 10 chars → reason_required), even for the holder.
SELECT throws_ok(
  $$SELECT public.api_reject_service_request('30000000-0000-0000-0000-0000000000d1', 'no')$$,
  'P0001', 'reason_required',
  '(13) DENY: reject with an empty/short reason → reason_required');

-- 14. ALLOW — the holding lab rejects with a real reason → status revoked (returned).
SELECT is(
  (public.api_reject_service_request('30000000-0000-0000-0000-0000000000d1', 'Specimen hemolyzed, unable to process') ->> 'status'),
  'revoked',
  '(14) ALLOW: the holding lab rejects with a real reason → status revoked');

RESET ROLE;

-- 14b (I-19). The reject reason was stored ENCRYPTED (note_cipher bytea), NEVER plaintext: the cipher
--     is present AND authz.decrypt_phi round-trips it back to the EXACT reason. Tests 14/15 only prove
--     status='revoked' + the notification — a regression writing the reason as plaintext (or to the
--     wrong column) stays GREEN without this. decrypt_phi is REVOKEd from authenticated, so this reads
--     as the test superuser (post-RESET ROLE).
SELECT ok(
  (SELECT note_cipher FROM public.service_requests
     WHERE id = '30000000-0000-0000-0000-0000000000d1') IS NOT NULL
  AND authz.decrypt_phi(
        (SELECT note_cipher FROM public.service_requests
           WHERE id = '30000000-0000-0000-0000-0000000000d1'))
      = 'Specimen hemolyzed, unable to process',
  '(14b) I-19: the reject reason is stored ENCRYPTED in note_cipher and decrypts to the exact reason (never plaintext)');

-- 15. Reject is a SOFT flip — the order row STILL EXISTS with status='revoked' (never DELETEd), and
--     EXACTLY ONE notification fanned out to the ordering provider (encounters.recorded_by).
SELECT ok(
  (SELECT status FROM public.service_requests WHERE id = '30000000-0000-0000-0000-0000000000d1') = 'revoked'
  AND (SELECT count(*)::int FROM public.notifications
         WHERE recipient_uid = '3d000000-0000-0000-0000-000000000001'
           AND kind = 'order_rejected'
           AND resource_id = '30000000-0000-0000-0000-0000000000d1') = 1,
  '(15) reject SOFT-flips (row persists, status=revoked, NOT deleted) + exactly ONE provider notification');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) HOLD (…0079) — the holding lab places the order on-hold + notifies the provider.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"3a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.hold',
  public.api_hold_service_request('30000000-0000-0000-0000-0000000000e1')::text, true);
RESET ROLE;

-- 16. Hold flips status → 'on-hold' (a soft update, never DELETE) + exactly ONE provider notification.
SELECT ok(
  (SELECT status FROM public.service_requests WHERE id = '30000000-0000-0000-0000-0000000000e1') = 'on-hold'
  AND (SELECT count(*)::int FROM public.notifications
         WHERE recipient_uid = '3d000000-0000-0000-0000-000000000001'
           AND kind = 'order_on_hold'
           AND resource_id = '30000000-0000-0000-0000-0000000000e1') = 1,
  '(16) hold flips status → on-hold + exactly ONE provider notification');

-- (e) RESUME (…0300) — the holding lab takes the order off hold; a second resume is refused.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"3a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.resume',
  public.api_resume_service_request('30000000-0000-0000-0000-0000000000e1')::text, true);
-- 17. A second resume of an active order is refused.
SELECT throws_ok(
  $$ SELECT public.api_resume_service_request('30000000-0000-0000-0000-0000000000e1') $$,
  'P0001', 'order_not_actionable',
  '(17) resume refuses an order that is not on hold');
RESET ROLE;

-- 18. Resume flips on-hold → active + exactly ONE provider notification.
SELECT ok(
  (SELECT status FROM public.service_requests WHERE id = '30000000-0000-0000-0000-0000000000e1') = 'active'
  AND (SELECT count(*)::int FROM public.notifications
         WHERE recipient_uid = '3d000000-0000-0000-0000-000000000001'
           AND kind = 'order_resumed'
           AND resource_id = '30000000-0000-0000-0000-0000000000e1') = 1,
  '(18) resume flips status → active + exactly ONE provider notification');

SELECT * FROM finish();

ROLLBACK;
