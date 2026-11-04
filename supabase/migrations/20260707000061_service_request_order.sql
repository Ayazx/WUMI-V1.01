-- Migration 061 (Phase 4, Plan 04-05) — ORDER DIAGNOSTIC TESTS (ServiceRequest, LAB-01, D4-20..23).
-- A clinician (doctor OR nurse — both hold service_request.write) orders a diagnostic test from
-- within an in-progress encounter: a curated LOINC-coded pick or a free-text fallback, a single
-- test OR a named panel (one order = one panel LOINC code, D4-21), a priority (routine/urgent/stat)
-- + an encrypted clinical reason, on an UNASSIGNED lab (any Phase-5 lab inbox picks it up), and an
-- optional patient-fulfillable flag (DF-46) that surfaces the order in the PATIENT's own timeline as
-- an actionable "provider requested — upload/record this" item they fulfil into that same visit.
--
-- ── Each RPC is the …0039 write template (…0060 shape), copied — never a direct client insert ─────
-- plpgsql SECURITY DEFINER SET search_path='' · (SELECT auth.uid()) initPlan wrap · gate is_active +
-- has_permission('service_request.write', <org derived FROM the encounter>) + has_patient_access ·
-- encrypt the reason via authz.encrypt_phi INSIDE the DEFINER RPC (authenticated has no authz USAGE —
-- a direct client insert could never write the cipher, D2-17/T-04-17) · REVOKE-FROM-PUBLIC,anon +
-- GRANT-TO-authenticated footer.
--
-- ── Review corrections landed here ────────────────────────────────────────────────────────────────
-- • Consensus HIGH #2 (ownership derivation, T-04-19): api_create_service_request derives
--   patient_id + organization_id FROM the encounter_id — NEVER a client-supplied pid/org — so an
--   order can never be attached to a patient/facility the caller can't reach. A missing encounter is
--   encounter_not_found.
-- • Consensus HIGH #1 (child-write immutability, T-04-19): the linked encounter MUST still be
--   status='in-progress' — an order on a finalized/cancelled encounter RAISEs
--   linked_encounter_locked_or_invalid (mirrors …0060's child-write gate). Asserted BEFORE the
--   treatment-grant gate so a finalized encounter yields the SPECIFIC error, not a masked
--   not_authorized (the …0060 decision-#2 ordering lesson — the branch-2 grant vanishes at finalize).
-- • Facility access (consensus HIGH #2 "requires caller facility access"): has_permission at the
--   DERIVED org is the stable facility-authority gate (a cross-facility caller fails here →
--   not_authorized); has_patient_access(<derived pid>,'encounters') is the additional treatment-grant
--   gate (branch 2, …0038 — live because the encounter is in-progress), matching the …0031
--   service_requests INSERT policy exactly (defence-in-depth over the never-used direct-table path).
-- • Review HIGH enabler (D4-35/36): api_create_service_request accepts p_part_of_encounter_id UP FRONT
--   (nullable, set only from a visit) so Plan 11 forms care-threads silently without re-emitting it.
-- • T-04-18 (fabricated LOINC): the composite-code FK (…0031 service_requests_code_fk) rejects an
--   unseeded/typo'd code (23503); the honest uncatalogued path is the free-text fallback (NULL code +
--   a display) — never a fabricated code.
-- • Review MEDIUM (D4-23 patient half): api_get_my_timeline (…0055 body) gains a 6th UNION source so a
--   patient-fulfillable service_request (fulfillment_actor='patient') for the calling patient surfaces
--   in THEIR OWN timeline as an actionable item; the fulfil-via-upload write-storage is Plan 07.
-- • Review MEDIUM (initPlan wrap): every auth.uid() is wrapped (SELECT auth.uid()). priority /
--   fulfillment_actor are DEFAULT-mitigated CHECK columns (kept — a missing value is a safe default).
--
-- Depends on: migration 008 (authz.is_active / has_permission), 017 (authz.encrypt_phi), 025/038
-- (authz.has_patient_access + the branch-2 treatment grant), 028 (public.codes — the composite-FK
-- target), 031 (public.service_requests — the table ALTERed + its RLS/audit), 055 (api_get_my_timeline
-- — the patient timeline UNION extended), 060 (public.encounters — the ownership + in-progress source).
-- Portable standard SQL (D-02): idempotent (ADD COLUMN IF NOT EXISTS / CREATE OR REPLACE); no secrets;
-- applies on top of …0060.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.service_requests — additive priority + fulfillment_actor (DF-46). Both DEFAULT-mitigated
--     CHECK columns so existing Phase-2/3 rows (none today) and a missing value are always valid.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.service_requests
  ADD COLUMN IF NOT EXISTS priority          text DEFAULT 'routine',   -- routine | urgent | stat (D4-20)
  ADD COLUMN IF NOT EXISTS fulfillment_actor text DEFAULT 'lab';        -- lab (default) | patient (DF-46)

-- Re-emittable named CHECKs (idempotent DROP + ADD) — the value sets D4-20 / DF-46 need.
ALTER TABLE public.service_requests DROP CONSTRAINT IF EXISTS service_requests_priority_check;
ALTER TABLE public.service_requests
  ADD CONSTRAINT service_requests_priority_check
  CHECK (priority IS NULL OR priority IN ('routine', 'urgent', 'stat'));

ALTER TABLE public.service_requests DROP CONSTRAINT IF EXISTS service_requests_fulfillment_actor_check;
ALTER TABLE public.service_requests
  ADD CONSTRAINT service_requests_fulfillment_actor_check
  CHECK (fulfillment_actor IS NULL OR fulfillment_actor IN ('lab', 'patient'));

-- A patient reads their own patient-fulfillable orders through api_get_my_timeline (below); index the
-- projection's lookup so that per-patient scan is an index scan.
CREATE INDEX IF NOT EXISTS idx_service_requests_fulfillment
  ON public.service_requests (patient_id, fulfillment_actor);

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_create_service_request — place a ServiceRequest from within an in-progress encounter.
--     Ownership is DERIVED FROM the encounter (never a trusted client pid/org). A panel is ONE order
--     (one row with the panel LOINC code — the Phase-5 lab expands it, D4-21). The order is unassigned
--     (no lab FK). Returns the new order id.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_create_service_request(
  p_encounter_id       uuid,
  p_system             text,
  p_code               text,
  p_display            text,
  p_priority           text DEFAULT 'routine',
  p_reason             text DEFAULT NULL,
  p_fulfillment_actor  text DEFAULT 'lab',
  p_part_of_encounter_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid       uuid;
  v_pid       uuid;
  v_org       uuid;
  v_status    text;
  v_priority  text;
  v_actor     text;
  v_id        uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Validate the priority + fulfillment actor (also enforced by the CHECKs above; defaulted).
  v_priority := COALESCE(p_priority, 'routine');
  IF v_priority NOT IN ('routine', 'urgent', 'stat') THEN
    RAISE EXCEPTION 'invalid_priority' USING ERRCODE = 'P0001';
  END IF;
  v_actor := COALESCE(p_fulfillment_actor, 'lab');
  IF v_actor NOT IN ('lab', 'patient') THEN
    RAISE EXCEPTION 'invalid_fulfillment_actor' USING ERRCODE = 'P0001';
  END IF;

  -- Derive patient_id + organization_id + status FROM the encounter — never trust a client-supplied
  -- pid/org (consensus HIGH #2, T-04-19). A missing encounter is not_found.
  SELECT e.patient_id, e.organization_id, e.status INTO v_pid, v_org, v_status
  FROM public.encounters e WHERE e.id = p_encounter_id;
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- Caller facility access: an active provider with service_request.write at the encounter's facility
  -- (doctor + nurse both hold it, …0031). A cross-facility caller fails here → not_authorized. This is
  -- the stable facility-authority gate (it does NOT vanish at finalize, unlike the branch-2 grant).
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
  -- NULL code + a display. Unassigned (organization_id is the ordering facility; no lab FK). The
  -- reason is encrypted server-side; part_of_encounter_id rides up front for Plan 11 (care-threads).
  INSERT INTO public.service_requests
    (patient_id, organization_id, encounter_id, status, intent,
     code_system, code_code, code_display,
     reason_narrative_cipher, priority, fulfillment_actor, fhir_extensions)
  VALUES
    (v_pid, v_org, p_encounter_id, 'active', 'order',
     p_system, p_code, p_display,
     authz.encrypt_phi(p_reason), v_priority, v_actor,
     CASE WHEN p_part_of_encounter_id IS NULL THEN NULL
          ELSE jsonb_build_object('part_of_encounter_id', p_part_of_encounter_id) END)
  RETURNING id INTO v_id;

  -- The AFTER audit trigger on public.service_requests records the write (+ the actor) automatically.
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_create_service_request(uuid, text, text, text, text, text, text, uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_create_service_request(uuid, text, text, text, text, text, text, uuid)
  TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.api_get_my_timeline — CREATE OR REPLACE the …0055 body VERBATIM + ONE new UNION source:
--     patient-fulfillable service_requests (fulfillment_actor='patient') for the calling patient surface
--     in their OWN timeline as an actionable "provider requested — upload/record this" item (D4-23,
--     Review MEDIUM). Only OPEN orders (active/draft/on-hold) surface — a completed/revoked order drops
--     off. service_requests is NOT one of the 7 vaultable tables, so there is no vault interaction here.
--     The fulfil action (upload into the same encounter) is Plan 07's write-Storage (DEFERRED row).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_my_timeline(
  p_types       text[]      DEFAULT NULL,
  p_from        timestamptz DEFAULT NULL,
  p_to          timestamptz DEFAULT NULL,
  p_facility_id uuid        DEFAULT NULL,
  p_limit       int         DEFAULT 50,
  p_offset      int         DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_out        jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  WITH feed AS (
    -- ── Encounters (vaulted rows EXCLUDED here — re-added masked below) ─────────────────────────
    SELECT
      'encounter'::text                                            AS entry_type,
      e.id                                                          AS resource_id,
      e.period_start                                                AS occurred_at,
      COALESCE(NULLIF(e.diagnosis_display, ''), e.class_code, 'Visit') AS title,
      authz.decrypt_phi(e.note_cipher)                              AS narrative,
      e.organization_id                                             AS facility_id,
      e.status                                                      AS status,
      false                                                         AS is_self_authored,
      false                                                         AS is_vaulted
    FROM public.encounters e
    WHERE e.patient_id = v_patient_id
      AND NOT authz.is_vault_blocked('encounter', e.id, v_patient_id)

    UNION ALL
    -- ── Diagnostic reports ──────────────────────────────────────────────────────────────────
    SELECT
      'diagnostic_report'::text,
      d.id,
      COALESCE(d.effective_time, d.issued_at),
      COALESCE(NULLIF(d.code_display, ''), 'Report'),
      authz.decrypt_phi(d.conclusion_cipher),
      d.organization_id,
      d.status,
      false,
      false
    FROM public.diagnostic_reports d
    WHERE d.patient_id = v_patient_id
      AND NOT authz.is_vault_blocked('diagnostic_report', d.id, v_patient_id)

    UNION ALL
    -- ── Medication requests (e-prescriptions) ───────────────────────────────────────────────
    SELECT
      'medication_request'::text,
      m.id,
      m.authored_on,
      COALESCE(NULLIF(m.medication_code_display, ''), 'Prescription'),
      authz.decrypt_phi(m.note_cipher),
      m.organization_id,
      m.status,
      false,
      false
    FROM public.medication_requests m
    WHERE m.patient_id = v_patient_id
      AND NOT authz.is_vault_blocked('medication_request', m.id, v_patient_id)

    UNION ALL
    -- ── Observations (vitals / labs) ────────────────────────────────────────────────────────
    SELECT
      'observation'::text,
      o.id,
      o.effective_time,
      COALESCE(NULLIF(o.code_display, ''), 'Observation'),
      authz.decrypt_phi(o.note_cipher),
      o.organization_id,
      o.status,
      false,
      false
    FROM public.observations o
    WHERE o.patient_id = v_patient_id
      AND NOT authz.is_vault_blocked('observation', o.id, v_patient_id)

    UNION ALL
    -- ── Patient-fulfillable orders (D4-23 / DF-46 — NEW …0061 source) ───────────────────────────
    --    A provider-placed ServiceRequest marked fulfillment_actor='patient' surfaces in the PATIENT's
    --    own timeline as an actionable "provider requested — upload/record this" item. Only OPEN
    --    orders surface (a completed/revoked order drops off, so it never nags after it is fulfilled).
    --    entry_type='service_request'; the client renders it as an action-needed row + a fulfil seam
    --    (Plan 07 write-Storage). Not a vaultable table → no vault-exclusion predicate needed.
    SELECT
      'service_request'::text,
      sr.id,
      sr.authored_on,
      COALESCE(NULLIF(sr.code_display, ''), 'Requested test'),
      NULL::text,
      sr.organization_id,
      sr.status,
      false,
      false
    FROM public.service_requests sr
    WHERE sr.patient_id = v_patient_id
      AND sr.fulfillment_actor = 'patient'
      AND sr.status IN ('active', 'draft', 'on-hold')

    UNION ALL
    -- ── MASKED VAULTED PLACEHOLDERS (D3-07) — every vaulted row of the 4 timeline source types is
    --    re-added with its content STRIPPED (title='Protected record', narrative NULL, status/
    --    facility NULL) but its entry_type + occurred_at kept so it still sorts/appears in place.
    --    The client renders is_vaulted=true as a masked placeholder that taps through to /vault.
    --    Uses vault_items directly (NOT the self-or-bypass source tables, whose SELECT now denies a
    --    vaulted row) joined to each source ONLY for the timestamp; the join is under the same bypass
    --    bracket but is scoped to v_patient_id's own vaulted rows. ────────────────────────────────
    SELECT
      vi.resource_type                                              AS entry_type,
      vi.resource_id                                                AS resource_id,
      CASE vi.resource_type
        WHEN 'encounter'          THEN (SELECT e.period_start   FROM public.encounters e          WHERE e.id = vi.resource_id)
        WHEN 'diagnostic_report'  THEN (SELECT COALESCE(d.effective_time, d.issued_at) FROM public.diagnostic_reports d WHERE d.id = vi.resource_id)
        WHEN 'medication_request' THEN (SELECT m.authored_on    FROM public.medication_requests m WHERE m.id = vi.resource_id)
        WHEN 'observation'        THEN (SELECT o.effective_time FROM public.observations o         WHERE o.id = vi.resource_id)
        ELSE NULL
      END                                                           AS occurred_at,
      'Protected record'::text                                      AS title,
      NULL::text                                                    AS narrative,
      NULL::uuid                                                    AS facility_id,
      NULL::text                                                    AS status,
      false                                                         AS is_self_authored,
      true                                                          AS is_vaulted
    FROM public.vault_items vi
    WHERE vi.patient_id = v_patient_id
      AND vi.resource_type IN ('encounter', 'diagnostic_report', 'medication_request', 'observation')
      AND NOT authz.has_live_vault_grant(v_patient_id)   -- only mask WHILE locked; once unlocked the real rows show
  )
  SELECT COALESCE(jsonb_agg(row_to_json(f)::jsonb ORDER BY f.occurred_at DESC NULLS LAST), '[]'::jsonb)
  INTO v_out
  FROM (
    SELECT *
    FROM feed
    WHERE (p_types       IS NULL OR entry_type  = ANY(p_types))
      AND (p_from        IS NULL OR occurred_at >= p_from)
      AND (p_to          IS NULL OR occurred_at <= p_to)
      AND (p_facility_id IS NULL OR facility_id  = p_facility_id)
    ORDER BY occurred_at DESC NULLS LAST
    LIMIT  GREATEST(p_limit, 0)
    OFFSET GREATEST(p_offset, 0)
  ) f;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_my_timeline(text[], timestamptz, timestamptz, uuid, int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_timeline(text[], timestamptz, timestamptz, uuid, int, int) TO authenticated;
