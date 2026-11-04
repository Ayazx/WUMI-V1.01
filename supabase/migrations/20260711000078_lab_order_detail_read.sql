-- Migration 078 (Phase 5, Plan 05-03) — AUDITED LAB ORDER-DETAIL OPEN (LAB-02, D5-31/32/33/36).
--
-- api_get_lab_order_detail(order_id) — the audited cross-actor read a lab runs when it OPENS an
-- order it has ACCEPTED: it decrypts the clinical reason + reveals minimal demographics (age/sex),
-- writing exactly ONE authz.audit_log READ row (the …0027 api_get_patient_record bracket). The raw
-- pre-claim inbox (…0076 api_get_lab_inbox + the realtime rows) never decrypts; the audit fires ONLY
-- on this detail open.
--
-- ══ C1 FIX (05-REVIEW-TRIAGE, Review HIGH → REAL_GAP) — decrypt is gated ACCEPTED-ONLY ════════════
-- The decrypt gate is the ACCEPTED branch ONLY:
--     accepted_by_org IS NOT NULL  AND  accepted_by_org ∈ the caller's lab memberships.
-- It DELIBERATELY does NOT call authz.lab_sees_service_request: that helper's UNCLAIMED branch (b)
-- returns TRUE for an order a lab can merely SEE / claim, so gating the decrypt on it would decrypt
-- the clinical reason in the PRE-CLAIM inbox — violating locked D5-32 ("decrypt the reason ONLY after
-- claim/accept"). lab_sees_service_request stays the boundary for inbox VISIBILITY + the claim
-- WHERE-guard (…0076 / …0079), NEVER for this DECRYPT. A caller who can SEE/claim but has NOT accepted
-- → not_authorized (the pre-accept-decrypt DENY); a caller with NO relationship → not_authorized. Both
-- are DENY-tested in lab_claim_test.sql (DF-49 "test the bypass", threat T-05-09).
--
-- ══ Vault/posture do NOT gate this read (D5-36 — the order self-consents) ═══════════════════════════
-- The incoming order self-consents to the performing lab, so consent/vault/hidden do NOT gate it; but
-- this RPC returns ONLY the order's OWN fields + minimal demographics (age/sex), never any OTHER record
-- — a read-back of other records would route through the posture/vault/hidden chokepoints elsewhere.
--
-- Depends on: migration 008 (authz.is_active / current_role_at), 017 (authz.decrypt_phi — the reason
-- cipher; DEFINER-only, callable here because THIS runs as owner), 018 (authz.audit_log — the READ
-- INSERT), 020 (public.patients — app_id/birth_date/gender), 031/075 (public.service_requests —
-- accepted_by_org / reason_narrative_cipher / fulfillment_actor), 004/019 (facility_memberships — the
-- accepted-org membership check). Portable standard SQL (D-02): idempotent (CREATE OR REPLACE); no
-- secrets; no forward reference.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- public.api_get_lab_order_detail — gate (ACCEPTED-branch only, C1) → log ONE READ → set txn-local
-- bypass → project order + decrypt reason + age/sex → re-close. Returns the order's own fields only.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_lab_order_detail(
  p_order_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_pid          uuid;
  v_accepted_org uuid;
  v_out          jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the order's patient + accepting org (lab orders only). A missing / patient-fulfillable
  -- order yields NULL → not_authorized (no existence oracle for a caller with nothing to act on).
  SELECT sr.patient_id, sr.accepted_by_org
    INTO v_pid, v_accepted_org
  FROM public.service_requests sr
  WHERE sr.id = p_order_id
    AND sr.fulfillment_actor = 'lab';
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ── C1 / D5-32 — DECRYPT GATE = the ACCEPTED branch ONLY ────────────────────────────────────────
  -- accepted_by_org must be set (someone accepted it) AND resolve to a lab facility THIS caller belongs
  -- to (lab_technician/lab_admin). We deliberately do NOT reuse the inbox VISIBILITY predicate (its
  -- unclaimed branch would let a pre-accept caller decrypt the reason — see the migration header for
  -- the full C1 rationale). A pre-accept OR non-holding caller → not_authorized.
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

  -- AUDIT-02: log exactly ONE cross-actor READ row keyed to the order's patient, BEFORE the bypass
  -- (so the READ trail exists regardless of what the projection returns). op='lab_order_detail'.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'patients',
    v_pid,
    'READ',
    jsonb_build_object('op', 'lab_order_detail', 'service_request_id', p_order_id)
  );

  -- Transaction-local bypass — enables the self-or-bypass RLS on patients/service_requests for THIS
  -- projection only (the lab is not the patient + has no consent, so the patients JOIN needs it).
  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  -- Project the order's OWN fields + the decrypted clinical reason + minimal demographics (age/sex,
  -- D5-33). Age is computed from birth_date (server date); sex is the patient's gender. NO other record.
  SELECT jsonb_build_object(
    'id',              sr.id,
    'patient_app_id',  pt.app_id,
    'code_system',     sr.code_system,
    'code_code',       sr.code_code,
    'code_display',    sr.code_display,
    'priority',        sr.priority,
    'status',          sr.status,
    'authored_on',     sr.authored_on,
    'accepted_by_org', sr.accepted_by_org,
    'reason',          authz.decrypt_phi(sr.reason_narrative_cipher),
    'patient_age',     CASE WHEN pt.birth_date IS NULL THEN NULL
                            ELSE EXTRACT(YEAR FROM age(pt.birth_date))::int END,
    'patient_sex',     pt.gender
  )
  INTO v_out
  FROM public.service_requests sr
  JOIN public.patients pt ON pt.id = sr.patient_id
  WHERE sr.id = p_order_id;

  -- Re-close the bypass immediately (scope it to just the projection above).
  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_lab_order_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_lab_order_detail(uuid) TO authenticated;
