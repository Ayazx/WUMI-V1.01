-- Migration 069 — public.api_start_treatment_encounter CREATE OR REPLACE: RESUME the caller's
-- existing open encounter instead of spawning a NEW draft on every open (DF-57, founder-flagged).
--
-- BUG (DF-57). The …0058 bootstrap ALWAYS `INSERT`s a fresh in-progress encounter to mint the
-- has_patient_access grant (the "non-circular pivot"). Opening the SAME patient repeatedly therefore
-- piles up draft encounters — the worklist showed 16 "Resume: Dev Patient" drafts from one dev
-- session. Opening a patient the caller already has an OPEN encounter for must RESUME that one, not
-- create yet another.
--
-- FIX. Before the INSERT, reuse the caller's OWN still-open encounter for this patient at the acting
-- facility — the EXACT scope the worklist "Resume draft" affordance already keys on (…0064:
-- recorded_by = me AND status = 'in-progress'). Only when none exists is a fresh encounter minted.
-- Everything else is byte-for-byte the …0058 body: the …0038 branch-2 grant is facility-scoped (it
-- keys on ANY in-progress encounter at the caller's facility), so a REUSED encounter mints access
-- identically; the ONE audited READ still fires per open (each open is a distinct, purpose-carrying
-- READ event — D4-10, so re-opening a resumed encounter is still logged). Net effect: two consecutive
-- opens of the same patient by the same clinician reuse ONE encounter (idempotent-per-open).
--
-- Scoped to (patient, acting facility, recorded_by = me): a colleague's open encounter at the same
-- facility is NOT hijacked (each clinician documents their own encounter) — matching the worklist,
-- where "My drafts" are recorded_by = me. A FINALIZED encounter is never resumed (status filter).
--
-- Depends on: …0058 (the function being replaced), …0030 (public.encounters), …0038 (the grant),
-- …0064 (the worklist scope this mirrors). Portable standard SQL (D-02): idempotent (CREATE OR
-- REPLACE); no secrets; re-emits the REVOKE/GRANT. NEVER edits the shipped …0058 migration.

CREATE OR REPLACE FUNCTION public.api_start_treatment_encounter(
  p_patient_id      uuid,
  p_organization_id uuid DEFAULT NULL,
  p_purpose         text DEFAULT 'treatment'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_org          uuid;
  v_encounter_id uuid;
  v_correlation  uuid;
  v_record       jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Purpose-of-use (D4-10, threaded into the audited READ so the patient sees WHY in access-history).
  IF p_purpose IS NULL OR p_purpose NOT IN ('treatment', 'emergency', 'administrative') THEN
    RAISE EXCEPTION 'invalid_purpose' USING ERRCODE = 'P0001';
  END IF;

  -- Acting facility (D4-04): the caller-supplied org, else their primary membership.
  v_org := p_organization_id;
  IF v_org IS NULL THEN
    SELECT fm.facility_id INTO v_org
    FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
    ORDER BY fm.facility_id NULLS LAST
    LIMIT 1;
  END IF;

  -- Facility-permission gate at the acting facility (belt-and-suspenders — the encounters INSERT
  -- policy re-checks the same, but the RPC runs SECURITY DEFINER / bypasses RLS, so re-check here).
  -- is_active closes the suspended-provider gap (a suspended user keeps their facility_membership
  -- row, so has_permission alone would still pass — the coarse-status check is the real gate).
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ── DF-57: RESUME the caller's OWN open encounter for this patient at the acting facility rather
  --    than spawning a duplicate draft. Mirrors the worklist "Resume draft" scope (…0064: recorded_by
  --    = me AND status = 'in-progress'). Opening the same patient twice reuses ONE encounter. ────────
  SELECT e.id INTO v_encounter_id
  FROM public.encounters e
  WHERE e.patient_id      = p_patient_id
    AND e.organization_id = v_org
    AND e.recorded_by     = v_uid
    AND e.status          = 'in-progress'
  ORDER BY e.period_start DESC
  LIMIT 1;

  -- ── Only when the caller has NO open encounter yet: mint the grant by CREATING the first
  --    in-progress encounter (…0038 branch 2). The grant exists BEFORE the record is read
  --    (consensus HIGH #3), and a resumed encounter satisfies the same facility-scoped grant. ───────
  IF v_encounter_id IS NULL THEN
    INSERT INTO public.encounters
      (patient_id, organization_id, status, class_code, period_start, recorded_by)
    VALUES
      (p_patient_id, v_org, 'in-progress', 'AMB', now(), v_uid)
    RETURNING id INTO v_encounter_id;
  END IF;

  v_correlation := gen_random_uuid();

  -- ── ONE audited READ row for the OPEN, carrying the purpose-of-use + the correlation id (D4-10,
  --    T-04-04). Written BEFORE the projection bypass (the …0027 order), so the READ row exists
  --    regardless of the projection. api_get_patient_record is NOT reused here because it has no
  --    purpose param and would emit a SECOND, purpose-less READ row — this inline bracket keeps
  --    the open to exactly ONE correlated READ that carries the purpose. ─────────────────────────
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'patients',
    p_patient_id,
    'READ',
    jsonb_build_object(
      'op',             'treatment_open',
      'purpose',        p_purpose,
      'correlation_id', v_correlation::text,
      'encounter_id',   v_encounter_id::text
    )
  );

  -- Project the record UNDER the fresh grant (the …0027 gate→log→bypass→project→re-close bracket,
  -- inline). The txn-local bypass enables the patients self-or-bypass RLS for this projection only.
  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  SELECT jsonb_build_object(
    'id',          p.id,
    'app_id',      p.app_id,
    'given_name',  p.given_name,
    'family_name', p.family_name,
    'gender',      p.gender,
    'birth_date',  p.birth_date,
    'identifiers', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'type',   pi.type,
               'system', pi.system,
               'value',  authz.decrypt_phi(pi.value_cipher)
             )), '[]'::jsonb)
      FROM public.patient_identifiers pi
      WHERE pi.patient_id = p.id
    )
  )
  INTO v_record
  FROM public.patients p
  WHERE p.id = p_patient_id;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN jsonb_build_object(
    'encounter_id',   v_encounter_id,
    'correlation_id', v_correlation,
    'record',         v_record
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_start_treatment_encounter(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_start_treatment_encounter(uuid, uuid, text) TO authenticated;
