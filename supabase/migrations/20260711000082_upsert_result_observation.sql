-- Migration 082 (Phase 5, Plan 05-06, Task 3) — RESULT-ENTRY RPCs (LAB-03, D5-08/09/10/11/18):
-- the get-or-create draft report (C4) + the draft-observation upsert with a per-analyte note (C12) +
-- amend, with SERVER-SIDE interpretation compute (footguns unit guard) using ONE canonical critical
-- marker (C11). The …0039 write template (…0061 shape): plpgsql SECURITY DEFINER SET search_path='' ·
-- (SELECT auth.uid()) initPlan wrap · gate is_active + order-holding + has_permission at the LAB org ·
-- encrypt PHI INSIDE the DEFINER RPC · REVOKE/GRANT footer. The order is the patient-link (D5-36), so the
-- DEFINER role writes past the direct-table RLS (its has_patient_access INSERT policy stays as
-- defence-in-depth for the never-used client path — exactly like …0061); no consent/vault gate here.
--
-- ══ C4 — api_get_or_create_lab_diagnostic_report (the FIRST result-entry step) ═══════════════════════
-- The upsert/attachments (05-07)/publish (05-08) ALL key off a p_diagnostic_report_id that nothing
-- created. This RPC find-or-creates EXACTLY ONE lab-owned draft diagnostic_reports row per held order
-- (organization_id = the LAB's org = the order's accepted_by_org, service_request_id, status
-- 'registered') and writes the minimal specimen (C12: collected_at/specimen_type + specimen_note
-- ENCRYPTED → specimen_note_cipher). A pg_advisory_xact_lock on the order serializes concurrent opens so
-- two lab staff can never create two drafts (idempotent: a second call RETURNs the SAME report). The
-- report reaches the encounter transitively via service_request_id → service_requests.encounter_id
-- (diagnostic_reports carries no encounter_id column — …0032/…0080). 05-09 loadDraft calls this first.
--
-- ══ C12 — api_upsert_result_observation(..., p_note) ════════════════════════════════════════════════
-- Inserts/updates ONE draft (status 'preliminary') observation per analyte for the order's report,
-- supporting all 5 value types (D5-07): stores value (per value_type), the CONFIRMED unit + per-row
-- reference range (D5-08/11), an optional per-analyte note encrypted to note_cipher (C12), and the
-- server-computed interpretation. Upsert key = (diagnostic_report_id, code) when a LOINC is present
-- (a free-text line is append-only).
--
-- ══ Interpretation compute (D5-09) + footguns unit guard (D5-11) ════════════════════════════════════
--   • quantity + numeric range + p_range_unit = p_unit  → value<low⇒'L', value>high⇒'H', else 'N'.
--   • reference_range_unit <> value_unit (or any missing piece / non-quantity type) → SHORT-CIRCUITS to
--     NULL (no auto-flag; manual only) — the footguns checklist: one analyte, one unit convention.
--   • a lab override (p_interpretation_override) stores the chosen FHIR code + interpretation_overridden=true.
--   • a manual critical (p_manual_critical) stores a DIRECTIONAL 'LL'/'HH' when the unit-matched value is
--     below/above range, else overridden 'A' — NEVER a bare 'A'.
-- ══ C11 — ONE canonical critical marker (used identically in 05-08 + 05-09) ═════════════════════════
--     result_critical := interpretation IN ('LL','HH') OR (interpretation_overridden AND interpretation='A')
--   A bare 'A' (NOT overridden) is abnormal, NOT critical. This RPC only ever writes 'A' WITH
--   interpretation_overridden=true, so labCritical is never rendered off a bare 'A'.
--
-- ══ D5-18 — api_amend_observation ═══════════════════════════════════════════════════════════════════
-- Flips the SAME observation's value + status='amended' in place; the AFTER trigger captures old→new
-- (to_jsonb(OLD)/to_jsonb(NEW), …0018). NEVER a new row, NEVER a DELETE. Interpretation recompute on
-- amend is intentionally out of scope (the lab re-flags via the upsert override) — the plan scopes amend
-- to value + status.
--
-- Depends on: 008 (authz.is_active/has_permission), 017 (authz.encrypt_phi), 018 (authz.audit_row —
-- old→new capture), 031/061/075 (service_requests — accepted_by_org/encounter_id/fulfillment_actor),
-- 032/080 (diagnostic_reports + specimen cols), 033/080 (observations + range/interp/link cols), 004/019
-- (facility_memberships). Portable standard SQL (D-02): idempotent (CREATE OR REPLACE); no secrets; no
-- forward reference; applies on top of …0081.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (0) public.api_get_or_create_lab_diagnostic_report — the C4 draft-report source (idempotent).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_or_create_lab_diagnostic_report(
  p_service_request_id uuid,
  p_collected_at       timestamptz DEFAULT NULL,
  p_specimen_type      text        DEFAULT NULL,
  p_specimen_note      text        DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid     uuid;
  v_pid     uuid;
  v_lab_org uuid;
  v_report  uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the order (lab orders only) + its patient + accepting lab org. A missing/patient order → NULL.
  SELECT sr.patient_id, sr.accepted_by_org
    INTO v_pid, v_lab_org
  FROM public.service_requests sr
  WHERE sr.id = p_service_request_id
    AND sr.fulfillment_actor = 'lab';
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Order-holding gate: the order must be ACCEPTED and the caller must be a lab staffer at the accepting
  -- org (you must hold the order to create/open its report). A pre-accept / non-holding caller → DENY.
  IF v_lab_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_lab_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
     OR NOT (SELECT authz.has_permission('diagnostic_report.write', v_lab_org))
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Serialize concurrent opens of the SAME order so two lab staff never create two drafts (idempotency
  -- under a race). Transaction-scoped; cloud-portable standard Postgres.
  PERFORM pg_advisory_xact_lock(hashtext('lab_report:' || p_service_request_id::text));

  -- Find the existing lab-owned report for this order; else create exactly one draft ('registered').
  SELECT dr.id INTO v_report
  FROM public.diagnostic_reports dr
  WHERE dr.service_request_id = p_service_request_id
    AND dr.organization_id = v_lab_org
  LIMIT 1;

  IF v_report IS NULL THEN
    INSERT INTO public.diagnostic_reports
      (patient_id, organization_id, service_request_id, status,
       collected_at, specimen_type, specimen_note_cipher)
    VALUES
      (v_pid, v_lab_org, p_service_request_id, 'registered',
       p_collected_at, p_specimen_type,
       CASE WHEN p_specimen_note IS NULL THEN NULL ELSE authz.encrypt_phi(p_specimen_note) END)
    RETURNING id INTO v_report;
  ELSE
    -- Idempotent re-open: refresh the specimen fields only when a new value is supplied (never wipe).
    UPDATE public.diagnostic_reports
       SET collected_at         = COALESCE(p_collected_at, collected_at),
           specimen_type        = COALESCE(p_specimen_type, specimen_type),
           specimen_note_cipher = CASE WHEN p_specimen_note IS NULL THEN specimen_note_cipher
                                       ELSE authz.encrypt_phi(p_specimen_note) END,
           updated_at           = now()
     WHERE id = v_report;
  END IF;

  RETURN v_report;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_or_create_lab_diagnostic_report(uuid, timestamptz, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_or_create_lab_diagnostic_report(uuid, timestamptz, text, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_upsert_result_observation — draft result line + server interpretation (C11/C12, D5-07/08/11).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_upsert_result_observation(
  p_service_request_id      uuid,
  p_diagnostic_report_id    uuid,
  p_code_system             text,
  p_code                    text,
  p_code_display            text    DEFAULT NULL,
  p_value_type              text    DEFAULT 'quantity',
  p_value_quantity          numeric DEFAULT NULL,
  p_value_string            text    DEFAULT NULL,
  p_value_boolean           boolean DEFAULT NULL,
  p_value_integer           integer DEFAULT NULL,
  p_value_codeable_system   text    DEFAULT NULL,
  p_value_codeable_code     text    DEFAULT NULL,
  p_value_codeable_display  text    DEFAULT NULL,
  p_unit                    text    DEFAULT NULL,
  p_range_low               numeric DEFAULT NULL,
  p_range_high              numeric DEFAULT NULL,
  p_range_unit              text    DEFAULT NULL,
  p_manual_critical         boolean DEFAULT false,
  p_interpretation_override text    DEFAULT NULL,
  p_note                    text    DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid       uuid;
  v_pid       uuid;
  v_lab_org   uuid;
  v_enc       uuid;
  v_interp    text;
  v_overridden boolean := false;
  v_unit_ok   boolean;
  v_obs       uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the order (lab orders only) → patient / accepting lab org / encounter.
  SELECT sr.patient_id, sr.accepted_by_org, sr.encounter_id
    INTO v_pid, v_lab_org, v_enc
  FROM public.service_requests sr
  WHERE sr.id = p_service_request_id
    AND sr.fulfillment_actor = 'lab';
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Order-holding + capability gate (observation.write is seeded to lab_technician/lab_admin, …0033).
  IF v_lab_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_lab_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
     OR NOT (SELECT authz.has_permission('observation.write', v_lab_org))
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- The report must be THIS order's report owned by THIS lab (defence-in-depth on the client-passed id).
  IF NOT EXISTS (
    SELECT 1 FROM public.diagnostic_reports dr
    WHERE dr.id = p_diagnostic_report_id
      AND dr.service_request_id = p_service_request_id
      AND dr.organization_id = v_lab_org
  ) THEN
    RAISE EXCEPTION 'report_not_for_order' USING ERRCODE = 'P0001';
  END IF;

  -- ── Interpretation compute (D5-09) + the footguns unit guard (D5-11) ──────────────────────────────
  -- v_unit_ok is the SINGLE gate on any auto/directional flag: quantity + numeric value + numeric range
  -- + BOTH units present AND EQUAL. A unit mismatch (or a non-quantity type / missing range) leaves the
  -- flag NULL — the auto-interpretation SHORT-CIRCUITS (the footguns checklist: never compare mg/dL vs mmol/L).
  v_unit_ok := (p_value_type = 'quantity'
                AND p_value_quantity IS NOT NULL
                AND p_range_low  IS NOT NULL
                AND p_range_high IS NOT NULL
                AND p_range_unit IS NOT NULL
                AND p_unit       IS NOT NULL
                AND p_range_unit = p_unit);

  IF p_interpretation_override IS NOT NULL THEN
    -- Explicit lab override wins; validate the FHIR code + mark overridden.
    IF p_interpretation_override NOT IN ('N', 'L', 'H', 'LL', 'HH', 'A') THEN
      RAISE EXCEPTION 'invalid_interpretation' USING ERRCODE = 'P0001';
    END IF;
    v_interp     := p_interpretation_override;
    v_overridden := true;
  ELSIF COALESCE(p_manual_critical, false) THEN
    -- Manual critical → DIRECTIONAL LL/HH when the unit-matched value is below/above range; else
    -- overridden 'A' (never a bare 'A' — the C11 canonical marker treats overridden-'A' as critical).
    IF v_unit_ok AND p_value_quantity < p_range_low THEN
      v_interp := 'LL';
    ELSIF v_unit_ok AND p_value_quantity > p_range_high THEN
      v_interp := 'HH';
    ELSE
      v_interp     := 'A';
      v_overridden := true;
    END IF;
  ELSIF v_unit_ok THEN
    -- Auto-interpretation (unit-matched quantity only).
    IF    p_value_quantity < p_range_low  THEN v_interp := 'L';
    ELSIF p_value_quantity > p_range_high THEN v_interp := 'H';
    ELSE  v_interp := 'N';
    END IF;
  ELSE
    v_interp := NULL;   -- short-circuit: non-quantity / missing range / UNIT MISMATCH → no auto-flag
  END IF;

  -- ── Upsert the draft result line (status 'preliminary'). Key = (report, code) when a LOINC is present;
  --    a free-text line (NULL code) is append-only. The org is the LAB's (D5 §6). ─────────────────────
  IF p_code IS NOT NULL THEN
    SELECT o.id INTO v_obs
    FROM public.observations o
    WHERE o.diagnostic_report_id = p_diagnostic_report_id
      AND o.code_system IS NOT DISTINCT FROM p_code_system
      AND o.code_code   IS NOT DISTINCT FROM p_code
    LIMIT 1;
  END IF;

  IF v_obs IS NULL THEN
    INSERT INTO public.observations
      (patient_id, organization_id, encounter_id, service_request_id, diagnostic_report_id, status,
       code_system, code_code, code_display,
       value_type, value_quantity, value_unit, value_string, value_boolean, value_integer,
       value_codeable_system, value_codeable_code, value_codeable_display,
       reference_range_low, reference_range_high, reference_range_unit,
       interpretation, interpretation_overridden,
       note_cipher, effective_time)
    VALUES
      (v_pid, v_lab_org, v_enc, p_service_request_id, p_diagnostic_report_id, 'preliminary',
       p_code_system, p_code, p_code_display,
       COALESCE(p_value_type, 'quantity'), p_value_quantity, p_unit, p_value_string, p_value_boolean, p_value_integer,
       p_value_codeable_system, p_value_codeable_code, p_value_codeable_display,
       p_range_low, p_range_high, p_range_unit,
       v_interp, v_overridden,
       CASE WHEN p_note IS NULL THEN NULL ELSE authz.encrypt_phi(p_note) END, now())
    RETURNING id INTO v_obs;
  ELSE
    UPDATE public.observations
       SET code_display              = p_code_display,
           value_type                = COALESCE(p_value_type, 'quantity'),
           value_quantity            = p_value_quantity,
           value_unit                = p_unit,
           value_string              = p_value_string,
           value_boolean             = p_value_boolean,
           value_integer             = p_value_integer,
           value_codeable_system     = p_value_codeable_system,
           value_codeable_code       = p_value_codeable_code,
           value_codeable_display    = p_value_codeable_display,
           reference_range_low       = p_range_low,
           reference_range_high      = p_range_high,
           reference_range_unit      = p_range_unit,
           interpretation            = v_interp,
           interpretation_overridden = v_overridden,
           note_cipher               = CASE WHEN p_note IS NULL THEN note_cipher ELSE authz.encrypt_phi(p_note) END,
           effective_time            = now(),
           updated_at                = now()
     WHERE id = v_obs;
  END IF;

  RETURN v_obs;
END;
$$;

REVOKE ALL ON FUNCTION public.api_upsert_result_observation(
  uuid, uuid, text, text, text, text, numeric, text, boolean, integer, text, text, text,
  text, numeric, numeric, text, boolean, text, text
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_upsert_result_observation(
  uuid, uuid, text, text, text, text, numeric, text, boolean, integer, text, text, text,
  text, numeric, numeric, text, boolean, text, text
) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_amend_observation — in-place value correction → status='amended' (D5-18). NEVER a new
--     row, NEVER a DELETE; the AFTER trigger captures old→new.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_amend_observation(
  p_observation_id         uuid,
  p_value_quantity         numeric DEFAULT NULL,
  p_value_string           text    DEFAULT NULL,
  p_value_boolean          boolean DEFAULT NULL,
  p_value_integer          integer DEFAULT NULL,
  p_value_codeable_system  text    DEFAULT NULL,
  p_value_codeable_code    text    DEFAULT NULL,
  p_value_codeable_display text    DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid     uuid;
  v_sr      uuid;
  v_lab_org uuid;
  v_id      uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the observation → its order; a missing observation / non-lab order → not_authorized.
  SELECT o.service_request_id INTO v_sr
  FROM public.observations o
  WHERE o.id = p_observation_id;
  IF v_sr IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT sr.accepted_by_org INTO v_lab_org
  FROM public.service_requests sr
  WHERE sr.id = v_sr AND sr.fulfillment_actor = 'lab';

  -- Amend authority = the HOLDING lab (order-holding + observation.write), same gate as the upsert.
  IF v_lab_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_lab_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
     OR NOT (SELECT authz.has_permission('observation.write', v_lab_org))
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Flip the SAME row's value + status='amended' in place (the AFTER trigger captures old→new). Only the
  -- supplied value columns change (COALESCE keeps the rest). NEVER a new row, NEVER a DELETE.
  UPDATE public.observations
     SET value_quantity         = COALESCE(p_value_quantity, value_quantity),
         value_string           = COALESCE(p_value_string, value_string),
         value_boolean          = COALESCE(p_value_boolean, value_boolean),
         value_integer          = COALESCE(p_value_integer, value_integer),
         value_codeable_system  = COALESCE(p_value_codeable_system, value_codeable_system),
         value_codeable_code    = COALESCE(p_value_codeable_code, value_codeable_code),
         value_codeable_display = COALESCE(p_value_codeable_display, value_codeable_display),
         status                 = 'amended',
         updated_at             = now()
   WHERE id = p_observation_id
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_amend_observation(uuid, numeric, text, boolean, integer, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_amend_observation(uuid, numeric, text, boolean, integer, text, text, text) TO authenticated;
