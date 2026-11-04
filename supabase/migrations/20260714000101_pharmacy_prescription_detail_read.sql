-- Migration 101 (Phase 6, Plan 06-04) — AUDITED PHARMACY PRESCRIPTION-DETAIL OPEN (RX-03,
-- D6-28/D6-29, review C1).
--
-- api_get_pharmacy_prescription_detail(medication_request_id) is the ONE surface on which a
-- prescription's drug identity becomes readable to a pharmacy. It has THREE branches, and which branch
-- a caller lands on is the entire D6-28/D6-29 privacy property:
--
--   (i)  SEE/CLAIMABLE but NOT accepted  → the MASKED pre-claim projection (App-ID · coarse category ·
--        priority · time · claimable:true). NO drug name, NO decrypt, NO audit row. This is exactly the
--        same masked data public.pharmacy_inbox_feed already exposes to this caller (…0099/…0100), so it
--        discloses nothing new — it exists so a deep-link / cold-start / debug-jump entry with no
--        navigation `extra` renders the masked card + the Accept CTA instead of hard-failing.
--   (ii) ACCEPTED-HOLDING → the full reveal: medication_code_* + the structured dosage + the decrypted
--        instructions narrative + age/sex, with EXACTLY ONE authz.audit_log READ row.
--   (iii) neither → not_authorized (no existence oracle for a caller with nothing to act on).
--
-- ══ C1 (05-REVIEW-TRIAGE, inherited verbatim from …0078) — the DECRYPT is ACCEPTED-ONLY ══════════════
-- The decrypt/reveal gate is:
--     accepted_by_org IS NOT NULL  AND  accepted_by_org ∈ the caller's PHARMACIST facility_memberships.
-- It DELIBERATELY does NOT gate on authz.pharmacy_sees_medication_request: that helper's UNCLAIMED
-- branch (b) returns TRUE for a script a pharmacy can merely SEE / claim, so gating the reveal on it
-- would hand the drug name to every targeted pharmacy PRE-claim — defeating D6-28 and re-opening exactly
-- the leak the …0099/…0100 masked-projection design exists to close. The helper is used ONLY to decide
-- branch (i) vs (iii), where nothing sensitive is returned either way.
--
-- ⚠ NOTE FOR THE GUARD-WRITER — the labs analog's C1 grep guard does NOT port here.
-- lab_claim_test.sql assertion 2 asserts the …0078 body does NOT mention lab_sees_service_request. That
-- guard is structurally INAPPLICABLE to this function: branch (i) legitimately calls
-- pharmacy_sees_medication_request, so a `NOT ILIKE '%pharmacy_sees_medication_request%'` assertion could
-- never pass no matter how correct the code is. The C1 property here is proven BEHAVIOURALLY instead
-- (pharmacy_claim_test.sql: a see/claimable-but-not-accepted caller's detail read carries NO drug field)
-- — a strictly stronger check than a token grep, which cannot tell WHICH branch the helper gates.
--
-- ══ Vault / consent do NOT gate this read (the D5-36 shape) ══════════════════════════════════════════
-- An accepted script self-consents to the pharmacy holding it, so consent/vault/hidden do not gate the
-- reveal — this RPC returns ONLY the script's OWN fields + minimal demographics (age/sex), never any
-- OTHER record. (Verified, not assumed: this function's owner `postgres` carries rolbypassrls, so the
-- base table's SELECT policy — including its NOT authz.is_vault_blocked(...) leg — is not evaluated on
-- the DEFINER path at all. The set_config bypass below is therefore belt-and-braces that keeps the
-- …0078 bracket intact and portable if the owner ever loses that attribute; it is not what makes the
-- projection resolve.) A read-back of any OTHER record (the 06-05/…0104 safety check) routes through the
-- posture/vault/hidden chokepoints and is NOT part of this function.
--
-- Depends on: 008 (authz.is_active / current_role_at), 017 (authz.decrypt_phi(bytea,text) — DEFINER-only,
-- callable here because THIS runs as owner), 018 (authz.audit_log — the READ INSERT), 020 (public.patients
-- — app_id/birth_date/gender), 034 (public.medication_requests — medication_code_* /
-- dosage_instruction_narrative_cipher), 062 (the PLAIN structured dosage columns revealed post-claim),
-- 099 (accepted_by* / visibility_scope / pharmacy_display_category / priority), 100
-- (authz.pharmacy_sees_medication_request — branch (i) only), 004/019 (facility_memberships — the
-- accepted-org membership check). Portable standard SQL (D-02): idempotent (CREATE OR REPLACE); no
-- secrets; no forward reference.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- public.api_get_pharmacy_prescription_detail — resolve → (ii) accepted? log ONE READ → bypass → project
-- + decrypt + reveal → re-close · (i) see/claimable? → masked, unaudited · (iii) → not_authorized.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_pharmacy_prescription_detail(
  p_medication_request_id uuid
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
  v_scope        text;
  v_status       text;
  v_out          jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the script (dispensable scripts only — DELTA D-1: intent is the actor gate here, since
  -- medication_requests has no fulfillment_actor). A missing / non-order row yields NULL → not_authorized.
  SELECT mr.patient_id, mr.accepted_by_org, mr.visibility_scope, mr.status
    INTO v_pid, v_accepted_org, v_scope, v_status
  FROM public.medication_requests mr
  WHERE mr.id = p_medication_request_id
    AND mr.intent = 'order';
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ── (ii) ACCEPTED-HOLDING branch — the ONLY path on which the drug decrypts (C1/D6-29) ────────────
  -- accepted_by_org must be set (someone accepted it) AND resolve to a facility THIS caller is a
  -- pharmacist at. Checked FIRST because a holder also satisfies the see/claimable helper below.
  IF v_accepted_org IS NOT NULL
     AND EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_accepted_org
         AND fm.role = 'pharmacist'
     )
  THEN
    -- AUDIT-02: log exactly ONE cross-actor READ row keyed to the script's patient, BEFORE the bypass
    -- (so the READ trail exists regardless of what the projection returns). op='pharmacy_prescription_detail'.
    -- The masked branch below writes NO audit row: it reveals nothing the inbox has not already shown.
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (
      v_uid,
      (SELECT authz.current_role_at(NULL)),
      'patients',
      v_pid,
      'READ',
      jsonb_build_object('op', 'pharmacy_prescription_detail',
                         'medication_request_id', p_medication_request_id)
    );

    -- Transaction-local bypass — keeps the …0078 bracket shape intact (see the header: the DEFINER owner
    -- already bypasses RLS, so this is portability insurance, not the mechanism).
    PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

    -- The FULL reveal: drug identity + the PLAIN structured dosage (…0062) + the decrypted instructions
    -- narrative + minimal demographics (age/sex). This is the D6-29 post-claim un-masking.
    SELECT jsonb_build_object(
      'id',                        mr.id,
      'claimable',                 false,
      'accepted',                  true,
      'patient_app_id',            pt.app_id,
      'pharmacy_display_category', mr.pharmacy_display_category,
      'priority',                  mr.priority,
      'status',                    mr.status,
      'authored_on',               mr.authored_on,
      'accepted_by_org',           mr.accepted_by_org,
      'accepted_at',               mr.accepted_at,
      -- ── revealed ONLY here (D6-28/D6-29) ──
      'medication_code_system',    mr.medication_code_system,
      'medication_code_code',      mr.medication_code_code,
      'medication_code_display',   mr.medication_code_display,
      'dose_quantity',             mr.dose_quantity,
      'dose_unit',                 mr.dose_unit,
      'route',                     mr.route,
      'frequency',                 mr.frequency,
      'duration_days',             mr.duration_days,
      'dispense_quantity',         mr.dispense_quantity,
      'refills_allowed',           mr.refills_allowed,
      'instructions',              authz.decrypt_phi(mr.dosage_instruction_narrative_cipher),
      'patient_age',               CASE WHEN pt.birth_date IS NULL THEN NULL
                                        ELSE EXTRACT(YEAR FROM age(pt.birth_date))::int END,
      'patient_sex',               pt.gender
    )
    INTO v_out
    FROM public.medication_requests mr
    JOIN public.patients pt ON pt.id = mr.patient_id
    WHERE mr.id = p_medication_request_id;

    -- Re-close the bypass immediately (scope it to just the projection above).
    PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

    RETURN v_out;
  END IF;

  -- ── (i) SEE/CLAIMABLE-but-NOT-accepted → the MASKED pre-claim projection ──────────────────────────
  -- Identical in content to the caller's own pharmacy_inbox_feed row: opaque App-ID + coarse category +
  -- priority + time. NO drug, NO dosage, NO decrypt, NO audit row. The cold-start / deep-link insurance
  -- that lets the detail screen render the Accept CTA without leaking anything (C1 preserved).
  IF (SELECT authz.pharmacy_sees_medication_request(
        p_medication_request_id, v_scope, v_accepted_org, 'order', v_status))
  THEN
    PERFORM set_config('wumi.bypass_audit_lock', 'true', true);
    SELECT jsonb_build_object(
      'id',                        mr.id,
      'claimable',                 true,
      'accepted',                  false,
      'patient_app_id',            pt.app_id,
      'pharmacy_display_category', mr.pharmacy_display_category,
      'priority',                  mr.priority,
      'status',                    mr.status,
      'authored_on',               mr.authored_on
    )
    INTO v_out
    FROM public.medication_requests mr
    JOIN public.patients pt ON pt.id = mr.patient_id
    WHERE mr.id = p_medication_request_id;
    PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

    RETURN v_out;
  END IF;

  -- ── (iii) No relationship at all (untargeted, or accepted by ANOTHER pharmacy) ────────────────────
  RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_pharmacy_prescription_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_pharmacy_prescription_detail(uuid) TO authenticated;
