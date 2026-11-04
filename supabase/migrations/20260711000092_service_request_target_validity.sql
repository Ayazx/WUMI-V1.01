-- Migration 092 (Phase 5 — 05-REVIEW W-2 + I-2 fix) — no more UNDELIVERABLE lab orders.
--
-- BUG (W-2): api_create_service_request (…0076) inserted target rows with only `WHERE fid IS NOT NULL` and
-- never checked that a non-global order actually recorded ≥1 real lab target. A 'targeted'/'named' order
-- with p_target_facility_ids => NULL / {} / {NULL} / a typo'd or non-lab id inserted an ACTIVE order with
-- 0 (valid) targets; authz.lab_sees_service_request is then false for every lab → the order is in NO
-- inbox, never claimable, and NO error is raised — the ordering provider believes the test was dispatched.
--
-- I-2 (compounding): service_request_targets.target_id (…0075) has no FK/type check, so a typo'd facility
-- id silently becomes an undeliverable target.
--
-- FIX:
--   (W-2) api_create_service_request now FILTERS p_target_facility_ids to REAL active `type='lab'`
--         facilities (a typo'd / non-lab / inactive id is dropped) and, for a non-global scope, RAISEs
--         'no_valid_targets' when that resolves to ZERO targets — which rolls back the whole function
--         (the orphan order + its audit row), so an unroutable order is never persisted.
--   (I-2)  a lightweight BEFORE INSERT/UPDATE trigger validates that a target_type='lab' row references a
--         real `type='lab'` facility (defence-in-depth over the RPC — the only writer today; a hard FK is
--         avoided because target_type also admits 'company'/'area' schema-forward rows, DF-68). company/area
--         rows skip the lab check (none are written this phase).
--
-- The …0076 body is reproduced VERBATIM except the targets block. No signature change (the 10-arg version),
-- so a plain CREATE OR REPLACE (no DROP). Portable standard SQL (D-02): idempotent; no secrets; no forward
-- reference; applies on top of …0091.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_create_service_request — the …0076 body + the W-2 target-validity guard.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_create_service_request(
  p_encounter_id         uuid,
  p_system               text,
  p_code                 text,
  p_display              text,
  p_priority             text   DEFAULT 'routine',
  p_reason               text   DEFAULT NULL,
  p_fulfillment_actor    text   DEFAULT 'lab',
  p_part_of_encounter_id uuid   DEFAULT NULL,
  p_visibility_scope     text   DEFAULT 'global',
  p_target_facility_ids  uuid[] DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_pid          uuid;
  v_org          uuid;
  v_status       text;
  v_priority     text;
  v_actor        text;
  v_scope        text;
  v_id           uuid;
  v_target_count int;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Validate the priority + fulfillment actor + visibility scope (also enforced by CHECKs; defaulted).
  v_priority := COALESCE(p_priority, 'routine');
  IF v_priority NOT IN ('routine', 'urgent', 'stat') THEN
    RAISE EXCEPTION 'invalid_priority' USING ERRCODE = 'P0001';
  END IF;
  v_actor := COALESCE(p_fulfillment_actor, 'lab');
  IF v_actor NOT IN ('lab', 'patient') THEN
    RAISE EXCEPTION 'invalid_fulfillment_actor' USING ERRCODE = 'P0001';
  END IF;
  v_scope := COALESCE(p_visibility_scope, 'global');
  IF v_scope NOT IN ('global', 'targeted', 'named') THEN
    RAISE EXCEPTION 'invalid_visibility_scope' USING ERRCODE = 'P0001';
  END IF;

  -- Derive patient_id + organization_id + status FROM the encounter — never trust a client-supplied
  -- pid/org (consensus HIGH #2, T-04-19). A missing encounter is not_found.
  SELECT e.patient_id, e.organization_id, e.status INTO v_pid, v_org, v_status
  FROM public.encounters e WHERE e.id = p_encounter_id;
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- Caller facility access: an active provider with service_request.write at the encounter's facility
  -- (doctor + nurse both hold it, …0031). A cross-facility caller fails here → not_authorized. The
  -- stable facility-authority gate (does NOT vanish at finalize, unlike the branch-2 grant).
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('service_request.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Child-write immutability (consensus HIGH #1, T-04-19): an order attaches only to an IN-PROGRESS
  -- encounter. Asserted BEFORE the treatment-grant gate so a FINALIZED encounter yields the specific
  -- linked_encounter_locked_or_invalid, not a masked not_authorized (the …0060 decision-#2 ordering).
  IF v_status <> 'in-progress' THEN
    RAISE EXCEPTION 'linked_encounter_locked_or_invalid' USING ERRCODE = 'P0001';
  END IF;

  -- Treatment-grant gate (…0038 branch 2 — live because the encounter is in-progress): matches the
  -- …0031 service_requests INSERT policy (defence-in-depth over the never-used direct-table path).
  IF NOT (SELECT authz.has_patient_access(v_pid, 'encounters')) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Insert the order. A panel is ONE row with the panel LOINC code (D4-21). The composite FK
  -- (service_requests_code_fk) rejects an unseeded/typo'd code (23503); the free-text fallback is a
  -- NULL code + a display. Unassigned (organization_id is the ordering facility; no lab FK). The reason
  -- is encrypted server-side; part_of_encounter_id rides up front for Plan 11 (care-threads);
  -- visibility_scope carries the D5-01 order-targeting default/selection.
  INSERT INTO public.service_requests
    (patient_id, organization_id, encounter_id, status, intent,
     code_system, code_code, code_display,
     reason_narrative_cipher, priority, fulfillment_actor, visibility_scope, fhir_extensions)
  VALUES
    (v_pid, v_org, p_encounter_id, 'active', 'order',
     p_system, p_code, p_display,
     authz.encrypt_phi(p_reason), v_priority, v_actor, v_scope,
     CASE WHEN p_part_of_encounter_id IS NULL THEN NULL
          ELSE jsonb_build_object('part_of_encounter_id', p_part_of_encounter_id) END)
  RETURNING id INTO v_id;

  -- Order-visibility targeting (D5-01), W-2 hardened: a non-global scope records the addressed labs,
  -- FILTERED to REAL active `type='lab'` facilities (a typo'd / non-lab / inactive id is dropped, never
  -- silently making the order undeliverable). Only target_type='lab' is written this phase (company/area
  -- are schema-forward — DF-68/Phase-8). The DEFINER role writes past the no-client-write RLS. A
  -- non-global scope that resolves to ZERO valid lab targets is a HARD error → the RAISE rolls back the
  -- whole function (the orphan order + its audit row), so an unroutable order is NEVER persisted.
  IF v_scope <> 'global' THEN
    INSERT INTO public.service_request_targets (service_request_id, target_type, target_id)
    SELECT DISTINCT v_id, 'lab', f.id
    FROM public.facilities f
    WHERE f.id = ANY (COALESCE(p_target_facility_ids, ARRAY[]::uuid[]))
      AND f.type = 'lab'
      AND f.status = 'active';

    GET DIAGNOSTICS v_target_count = ROW_COUNT;
    IF v_target_count = 0 THEN
      RAISE EXCEPTION 'no_valid_targets' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  -- The AFTER audit trigger on public.service_requests records the write (+ the actor) automatically.
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_create_service_request(uuid, text, text, text, text, text, text, uuid, text, uuid[])
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_create_service_request(uuid, text, text, text, text, text, text, uuid, text, uuid[])
  TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) I-2 — service_request_targets integrity trigger. A hard FK is avoided (target_type admits
--     'company'/'area' schema-forward rows, DF-68); instead a BEFORE trigger asserts that a
--     target_type='lab' row references a real `type='lab'` facility. Defence-in-depth over the RPC (the
--     only writer today); company/area rows pass through (none are written this phase).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.service_request_targets_validate()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.target_type = 'lab' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.facilities f
      WHERE f.id = NEW.target_id AND f.type = 'lab'
    ) THEN
      RAISE EXCEPTION 'target_not_a_lab_facility' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_service_request_targets_validate ON public.service_request_targets;
CREATE TRIGGER trg_service_request_targets_validate
  BEFORE INSERT OR UPDATE ON public.service_request_targets
  FOR EACH ROW EXECUTE FUNCTION public.service_request_targets_validate();
