-- Matrix sim D104 [P1]: a lab's approved analyzer policy carries critical limits (…0253), but the
-- result-entry path ignored them, so potassium 6.8 mmol/L against an approved critical high of 6.5
-- saved and released as plain 'H' and no critical alert was raised. Only amendments applied them.
-- Re-create the entry function with the approved policy's critical limits on the auto path.
CREATE OR REPLACE FUNCTION authz.api_upsert_lab_result_unlocked_00237(p_service_request_id uuid, p_diagnostic_report_id uuid, p_code_system text, p_code text, p_code_display text DEFAULT NULL::text, p_value_type text DEFAULT 'quantity'::text, p_value_quantity numeric DEFAULT NULL::numeric, p_value_string text DEFAULT NULL::text, p_value_boolean boolean DEFAULT NULL::boolean, p_value_integer integer DEFAULT NULL::integer, p_value_codeable_system text DEFAULT NULL::text, p_value_codeable_code text DEFAULT NULL::text, p_value_codeable_display text DEFAULT NULL::text, p_unit text DEFAULT NULL::text, p_range_low numeric DEFAULT NULL::numeric, p_range_high numeric DEFAULT NULL::numeric, p_range_unit text DEFAULT NULL::text, p_manual_critical boolean DEFAULT false, p_interpretation_override text DEFAULT NULL::text, p_note text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid       uuid;
  v_pid       uuid;
  v_lab_org   uuid;
  v_enc       uuid;
  v_interp    text;
  v_overridden boolean := false;
  v_unit_ok   boolean;
  v_obs       uuid;
  v_birth     date;
  v_sex       text;
  v_specimen  text;
  v_policy    authz.lab_analyzer_policies;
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

  -- ── Interpretation compute (D5-09) + the footguns unit guard (D5-11), ONE-SIDED-AWARE (…0089) ──────
  -- v_unit_ok gates the manual-critical DIRECTIONAL flag: quantity + numeric value + AT LEAST ONE numeric
  -- bound + BOTH units present AND EQUAL. The pure AUTO path delegates to authz.result_auto_interpretation
  -- (the shared one-sided-aware helper) — a one-sided clinical range now flags correctly.
  v_unit_ok := (p_value_type = 'quantity'
                AND p_value_quantity IS NOT NULL
                AND (p_range_low IS NOT NULL OR p_range_high IS NOT NULL)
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
    -- Manual critical → DIRECTIONAL LL/HH when the unit-matched value is beyond a PRESENT bound; else
    -- overridden 'A' (C11: overridden-'A' renders critical; a bare 'A' never does).
    IF    v_unit_ok AND p_range_high IS NOT NULL AND p_value_quantity > p_range_high THEN
      v_interp := 'HH';
    ELSIF v_unit_ok AND p_range_low  IS NOT NULL AND p_value_quantity < p_range_low  THEN
      v_interp := 'LL';
    ELSE
      v_interp     := 'A';
      v_overridden := true;
    END IF;
  ELSE
    -- Auto-interpretation — the shared one-sided-aware, unit-guarded helper (NULL ⇒ no auto-flag).
    v_interp := authz.result_auto_interpretation(
                  p_value_quantity, p_range_low, p_range_high, p_unit, p_range_unit);
    -- D104 (…0301): the lab's approved analyzer critical limits apply when the result is entered,
    -- not only on a later amendment (…0253). No approved policy keeps the manual-critical behaviour.
    IF p_value_type = 'quantity' AND p_value_quantity IS NOT NULL AND p_unit IS NOT NULL AND p_code IS NOT NULL THEN
      SELECT p.birth_date, p.gender INTO v_birth, v_sex FROM public.patients p WHERE p.id = v_pid;
      SELECT s.specimen_type INTO v_specimen FROM authz.lab_specimens s
       WHERE s.service_request_id = p_service_request_id AND s.status = 'accessioned'
       ORDER BY s.accessioned_at DESC LIMIT 1;
      v_policy := authz.resolve_lab_analyzer_policy(v_lab_org, p_code, p_unit, v_specimen, v_birth, v_sex, now());
      IF v_policy.id IS NULL AND v_specimen IS NOT NULL THEN
        v_policy := authz.resolve_lab_analyzer_policy(v_lab_org, p_code, p_unit, NULL, v_birth, v_sex, now());
      END IF;
      IF v_policy.id IS NOT NULL AND v_policy.critical_high IS NOT NULL AND p_value_quantity > v_policy.critical_high THEN
        v_interp := 'HH';
      ELSIF v_policy.id IS NOT NULL AND v_policy.critical_low IS NOT NULL AND p_value_quantity < v_policy.critical_low THEN
        v_interp := 'LL';
      END IF;
    END IF;
  END IF;

  -- ── Upsert the draft result line (status 'preliminary'). Key = (report, code) when a LOINC is present;
  --    I-9: a free-text (NULL code) line with a display is keyed on (report, code_display) so a re-save
  --    UPDATEs the same line instead of appending a duplicate; a display-less free-text line stays
  --    append-only (nothing stable to key on). The org is the LAB's (D5 §6). ────────────────────────────
  IF p_code IS NOT NULL THEN
    SELECT o.id INTO v_obs
    FROM public.observations o
    WHERE o.diagnostic_report_id = p_diagnostic_report_id
      AND o.code_system IS NOT DISTINCT FROM p_code_system
      AND o.code_code   IS NOT DISTINCT FROM p_code
    LIMIT 1;
  ELSIF p_code_display IS NOT NULL THEN
    SELECT o.id INTO v_obs
    FROM public.observations o
    WHERE o.diagnostic_report_id = p_diagnostic_report_id
      AND o.code_code IS NULL
      AND o.code_display IS NOT DISTINCT FROM p_code_display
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
$function$;
REVOKE ALL ON FUNCTION authz.api_upsert_lab_result_unlocked_00237(uuid, uuid, text, text, text, text, numeric, text, boolean, integer, text, text, text, text, numeric, numeric, text, boolean, text, text) FROM PUBLIC, anon, authenticated;
