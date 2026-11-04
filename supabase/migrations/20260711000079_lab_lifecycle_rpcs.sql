-- Migration 079 (Phase 5, Plan 05-03) — LAB LIFECYCLE RPCs (LAB-02, D5-01/03/35): the atomic accept
-- (claim) + reject + hold. Mirrors the …0064 api_cancel_service_request status-flip shape.
--
-- ══ ATOMIC ACCEPT (D5-01) — first-writer-wins, RETURN-not-RAISE on the loser ═════════════════════════
-- api_accept_service_request is a SINGLE conditional UPDATE … WHERE accepted_by IS NULL RETURNING: the
-- statement takes a row-level lock, so two concurrent claims serialize; the second sees accepted_by
-- already set, matches 0 rows, and RETURNs {claimed:false,reason:'already_accepted'} — it NEVER RAISEs
-- (a RAISE would roll back the audit rows the loser path needs — the …0042 api_claim_with_code Rule-1
-- lesson). The WHERE also re-checks authz.lab_sees_service_request (the CLAIM visibility guard, distinct
-- from the order-detail DECRYPT gate which is accepted-only per C1/…0078) as defence-in-depth over the
-- SELECT policy — a lab cannot claim an order it could not see. A non-lab caller → not_a_lab_member.
--
-- ══ REJECT / HOLD (D5-03) — status-flip soft-updates, never DELETE ══════════════════════════════════
-- Reject/hold clone the …0064 status-flip, but scope authority to the HOLDING lab (accepted_by_org ∈
-- the caller's lab memberships — you must ACCEPT before you can reject/hold). Reject requires a real
-- reason (length ≥ 10, the …0027 break-glass reason guard), stores it ENCRYPTED in note_cipher (never
-- plaintext PHI), and flips status → 'revoked'. Hold flips status → 'on-hold'. Each inserts ONE
-- notifications row for the ordering provider (resolved via encounters.recorded_by — service_requests
-- carry no requester_id, D5-14; NULL provider → skip the row, patient-fulfilled has no clinician
-- recorder). NEITHER hard-DELETEs (immutable audit + the DELETE-not-RLS-filtered realtime gotcha). The
-- AFTER audit trigger on service_requests records every write automatically.
--
-- Depends on: migration 008 (authz.is_active), 017 (authz.encrypt_phi — the reject-reason cipher; DEFINER-
-- only, callable here as owner), 031/075 (service_requests — status / accepted_by* / note_cipher), 076
-- (authz.lab_sees_service_request — the claim guard), 077 (public.notifications — the fan-out target),
-- 004/019 (facility_memberships), 030 (encounters — recorded_by). Portable standard SQL (D-02): idempotent
-- (CREATE OR REPLACE); no secrets; no forward reference.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_accept_service_request — the atomic idempotent claim (D5-01/35).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_accept_service_request(
  p_service_request_id uuid,
  p_organization_id    uuid DEFAULT NULL   -- acting lab org; else the caller's lab membership
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_org uuid;
  v_id  uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the acting LAB org: the client-supplied org iff the caller is a lab_technician/lab_admin
  -- there, else their (a) lab membership. A non-lab caller resolves NULL → not_a_lab_member.
  SELECT fm.facility_id INTO v_org
  FROM public.facility_memberships fm
  WHERE fm.user_id = v_uid
    AND fm.role IN ('lab_technician', 'lab_admin')
    AND (p_organization_id IS NULL OR fm.facility_id = p_organization_id)
  ORDER BY (fm.facility_id = p_organization_id) DESC NULLS LAST
  LIMIT 1;
  IF v_org IS NULL THEN
    RAISE EXCEPTION 'not_a_lab_member' USING ERRCODE = 'P0001';
  END IF;

  -- ATOMIC first-writer-wins claim. The single UPDATE row-locks the order; a concurrent loser sees
  -- accepted_by already set → 0 rows. The WHERE re-checks lab_sees_service_request (the OLD-row values:
  -- accepted_by_org is still NULL here) as defence-in-depth over the SELECT policy — a lab cannot claim
  -- an order it could not see.
  UPDATE public.service_requests sr
     SET accepted_by     = v_uid,
         accepted_by_org = v_org,
         accepted_at     = now(),
         updated_at      = now()
   WHERE sr.id = p_service_request_id
     AND sr.fulfillment_actor = 'lab'
     AND sr.status = 'active'
     AND sr.accepted_by IS NULL
     AND (SELECT authz.lab_sees_service_request(
            sr.id, sr.visibility_scope, sr.accepted_by_org, sr.fulfillment_actor, sr.status))
  RETURNING sr.id INTO v_id;

  -- Loser (0 rows) — RETURN a status, NEVER RAISE (a RAISE rolls back the audit rows the loser needs).
  IF v_id IS NULL THEN
    RETURN jsonb_build_object('claimed', false, 'reason', 'already_accepted');
  END IF;

  -- Winner — the AFTER audit trigger recorded the UPDATE (+ actor) automatically.
  RETURN jsonb_build_object('claimed', true, 'id', v_id);
END;
$$;

REVOKE ALL ON FUNCTION public.api_accept_service_request(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_accept_service_request(uuid, uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_reject_service_request — the holding lab rejects with a required reason (D5-03). Status
--     → 'revoked'; reason stored ENCRYPTED (note_cipher); ONE provider notification; NEVER a DELETE.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_reject_service_request(
  p_service_request_id uuid,
  p_reason             text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_accepted_org uuid;
  v_status       text;
  v_enc          uuid;
  v_provider     uuid;
  v_id           uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the order (lab orders only) + its holding org / status / encounter.
  SELECT sr.accepted_by_org, sr.status, sr.encounter_id
    INTO v_accepted_org, v_status, v_enc
  FROM public.service_requests sr
  WHERE sr.id = p_service_request_id
    AND sr.fulfillment_actor = 'lab';

  -- Authority: ONLY a lab staffer at the order's accepted_by_org may reject (you must have ACCEPTED it).
  -- A missing / unaccepted order (v_accepted_org NULL) OR a non-holder → not_authorized (no oracle).
  IF v_accepted_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_accepted_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Required, non-trivial reason (the …0027 break-glass reason guard: ≥ 10 chars).
  IF p_reason IS NULL OR length(trim(p_reason)) < 10 THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;

  -- Only an OPEN order can be rejected (a completed/already-terminal one cannot).
  IF v_status NOT IN ('active', 'on-hold') THEN
    RAISE EXCEPTION 'order_not_actionable' USING ERRCODE = 'P0001';
  END IF;

  -- Status-flip soft-update → 'revoked' (NEVER DELETE); store the reason ENCRYPTED in note_cipher.
  UPDATE public.service_requests
     SET status      = 'revoked',
         note_cipher = authz.encrypt_phi(p_reason),
         updated_at  = now()
   WHERE id = p_service_request_id
  RETURNING id INTO v_id;

  -- Notify the ordering provider (resolved via encounters.recorded_by; NULL → skip, patient-only order).
  SELECT e.recorded_by INTO v_provider FROM public.encounters e WHERE e.id = v_enc;
  IF v_provider IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_provider, 'order_rejected', 'service_request', p_service_request_id, 'A lab order was rejected');
  END IF;

  RETURN jsonb_build_object('id', v_id, 'status', 'revoked');
END;
$$;

REVOKE ALL ON FUNCTION public.api_reject_service_request(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_reject_service_request(uuid, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.api_hold_service_request — the holding lab places the order on hold (D5-03). Status →
--     'on-hold'; ONE provider notification; NEVER a DELETE.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_hold_service_request(
  p_service_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_accepted_org uuid;
  v_status       text;
  v_enc          uuid;
  v_provider     uuid;
  v_id           uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT sr.accepted_by_org, sr.status, sr.encounter_id
    INTO v_accepted_org, v_status, v_enc
  FROM public.service_requests sr
  WHERE sr.id = p_service_request_id
    AND sr.fulfillment_actor = 'lab';

  -- Authority: ONLY the holding lab (accepted_by_org ∈ caller's lab memberships).
  IF v_accepted_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_accepted_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Only an OPEN order can be placed on hold.
  IF v_status NOT IN ('active', 'on-hold') THEN
    RAISE EXCEPTION 'order_not_actionable' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.service_requests
     SET status     = 'on-hold',
         updated_at = now()
   WHERE id = p_service_request_id
  RETURNING id INTO v_id;

  SELECT e.recorded_by INTO v_provider FROM public.encounters e WHERE e.id = v_enc;
  IF v_provider IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_provider, 'order_on_hold', 'service_request', p_service_request_id, 'A lab order was placed on hold');
  END IF;

  RETURN jsonb_build_object('id', v_id, 'status', 'on-hold');
END;
$$;

REVOKE ALL ON FUNCTION public.api_hold_service_request(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_hold_service_request(uuid) TO authenticated;
