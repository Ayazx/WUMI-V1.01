-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 089 — FIX: auto-interpretation must handle ONE-SIDED reference ranges (LAB-03, D5-09).
--
-- BUG (found on-device UAT 2026-07-13, both client + server): the interpretation compute required BOTH a
-- reference_range_low AND a reference_range_high to be non-null (…0082 `v_unit_ok`, …0085 recompute CASE).
-- But a one-sided range is a COMPLETE clinical range — most lipids + inflammatory markers are upper-bound-
-- only (triglycerides <150, LDL <100, cholesterol <200, CRP <5) and HDL is lower-bound-only (>=40). So a
-- triglyceride of 200 (clearly HIGH) stored interpretation=NULL → the grid showed "Pending", never "High".
-- The …0081 catalog deliberately seeds these one-sided ranges, so the ENTIRE lipid panel never auto-flagged.
-- pgTAP/widget tests missed it (they only exercised two-sided CBC ranges). See the incident log 2026-07-13.
--
-- FIX (fix-everywhere, founder-approved): a SINGLE shared, one-sided-aware, unit-guarded helper
-- `authz.result_auto_interpretation(...)` — require a value, MATCHING units, and AT LEAST ONE bound; a
-- unit mismatch / no bound / null value still SHORT-CIRCUITS to NULL (footguns D5-11). Route BOTH server
-- compute sites through it (upsert + publish) so they can never diverge again; the Flutter client mirror
-- (`autoInterpretation`) is fixed to the identical logic in the same change.
-- Cloud-portable (pure SQL; CREATE OR REPLACE — no data migration). Advisors: helper is IMMUTABLE +
-- SET search_path=''; the two RPCs keep their existing SECURITY DEFINER/search_path/REVOKE/GRANT.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- ── (1) The shared one-sided-aware interpretation helper (the single source of truth) ─────────────────
CREATE OR REPLACE FUNCTION authz.result_auto_interpretation(
  p_value       numeric,
  p_range_low   numeric,
  p_range_high  numeric,
  p_value_unit  text,
  p_range_unit  text
)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
BEGIN
  -- Require: a numeric value, BOTH units present AND EQUAL (never compare mg/dL vs mmol/L), and AT LEAST
  -- ONE numeric bound. A one-sided range is complete; only NO bound at all / a unit mismatch → NULL.
  IF p_value IS NULL
     OR (p_range_low IS NULL AND p_range_high IS NULL)
     OR p_value_unit IS NULL
     OR p_range_unit IS NULL
     OR p_range_unit <> p_value_unit THEN
    RETURN NULL;
  END IF;
  IF p_range_high IS NOT NULL AND p_value > p_range_high THEN RETURN 'H'; END IF;
  IF p_range_low  IS NOT NULL AND p_value < p_range_low  THEN RETURN 'L'; END IF;
  RETURN 'N';
END;
$$;

REVOKE ALL ON FUNCTION authz.result_auto_interpretation(numeric, numeric, numeric, text, text) FROM PUBLIC, anon;

-- ── (2) api_upsert_result_observation — route the auto path + the one-sided-aware v_unit_ok gate ───────
--     Reproduced verbatim from …0082 EXCEPT the interpretation-compute block (the auto branch now calls
--     the helper; the manual-critical directional is one-sided-aware; v_unit_ok requires ≥1 bound).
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
  text, numeric, numeric, text, boolean, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_upsert_result_observation(
  uuid, uuid, text, text, text, text, numeric, text, boolean, integer, text, text, text,
  text, numeric, numeric, text, boolean, text, text) TO authenticated;

-- ── (3) publish_report — route its final-refresh recompute through the same helper ────────────────────
--     Reproduced verbatim from …0085 EXCEPT the observations→final interpretation CASE: the both-bounds
--     inner CASE is replaced by COALESCE(authz.result_auto_interpretation(...), o.interpretation) so a
--     one-sided range is refreshed correctly (and an un-computable one keeps the stored value).
CREATE OR REPLACE FUNCTION public.publish_report(
  p_diagnostic_report_id uuid,
  p_stepup_password      text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_pwd_hash     text;
  v_pid          uuid;
  v_sr           uuid;
  v_lab_org      uuid;
  v_enc          uuid;
  v_has_value    boolean;
  v_has_file     boolean;
  v_id           uuid;
  v_critical     boolean;
  v_kind         text;
  v_title        text;
  v_patient_uid  uuid;
  v_provider_uid uuid;
  v_recipients   int := 0;
BEGIN
  -- (1) Auth + active.
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- (1b) C10 / AUTH-07 — server-verified re-auth BEFORE any write. Wrong / absent / OAuth-only → reauth_required.
  IF p_stepup_password IS NULL OR p_stepup_password = '' THEN
    RAISE EXCEPTION 'reauth_required' USING ERRCODE = 'P0001';
  END IF;
  SELECT u.encrypted_password INTO v_pwd_hash FROM auth.users u WHERE u.id = v_uid;
  IF v_pwd_hash IS NULL OR v_pwd_hash = ''
     OR v_pwd_hash <> extensions.crypt(p_stepup_password, v_pwd_hash) THEN
    RAISE EXCEPTION 'reauth_required' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the report → patient + order (0-leak: a missing report → not_authorized).
  SELECT dr.patient_id, dr.service_request_id
    INTO v_pid, v_sr
  FROM public.diagnostic_reports dr
  WHERE dr.id = p_diagnostic_report_id;
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- (2) Order-scoped publish authority (D5-34/35): the report's order must be a LAB order this caller HOLDS.
  SELECT sr.accepted_by_org, sr.encounter_id
    INTO v_lab_org, v_enc
  FROM public.service_requests sr
  WHERE sr.id = v_sr AND sr.fulfillment_actor = 'lab';

  IF v_lab_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_lab_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- (3) Capability gate: diagnostic_report.write at the lab org.
  IF NOT (SELECT authz.has_permission('diagnostic_report.write', v_lab_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- (4) C8 publish gate — ≥1 observation with a NON-NULL value for its value_type, OR ≥1 current attachment.
  v_has_value := EXISTS (
    SELECT 1 FROM public.observations o
    WHERE o.diagnostic_report_id = p_diagnostic_report_id
      AND (
        (o.value_type = 'quantity' AND o.value_quantity      IS NOT NULL)
        OR (o.value_type = 'string'   AND o.value_string        IS NOT NULL)
        OR (o.value_type = 'integer'  AND o.value_integer       IS NOT NULL)
        OR (o.value_type = 'boolean'  AND o.value_boolean       IS NOT NULL)
        OR (o.value_type = 'codeable' AND o.value_codeable_code IS NOT NULL)
      )
  );
  v_has_file := EXISTS (
    SELECT 1 FROM public.attachments a
    WHERE a.diagnostic_report_id = p_diagnostic_report_id
      AND a.status = 'current'
  );
  IF NOT (v_has_value OR v_has_file) THEN
    RAISE EXCEPTION 'empty_report' USING ERRCODE = 'P0001';
  END IF;

  -- (5) C9 idempotent flip + D5-19 episode auto-link (ONE atomic UPDATE).
  UPDATE public.diagnostic_reports dr
     SET status          = 'final',
         issued_at       = now(),
         effective_time  = COALESCE(dr.effective_time, dr.collected_at, now()),
         organization_id = v_lab_org,
         fhir_extensions = COALESCE(dr.fhir_extensions, '{}'::jsonb)
           || jsonb_strip_nulls(jsonb_build_object(
                'part_of_encounter_id',
                  (SELECT sr.encounter_id::text
                     FROM public.service_requests sr WHERE sr.id = dr.service_request_id),
                'part_of_episode_encounter_id',
                  (SELECT sr.fhir_extensions ->> 'part_of_encounter_id'
                     FROM public.service_requests sr WHERE sr.id = dr.service_request_id)
              )),
         updated_at      = now()
   WHERE dr.id = p_diagnostic_report_id
     AND dr.status <> 'final'
  RETURNING dr.id INTO v_id;

  IF v_id IS NULL THEN
    RETURN jsonb_build_object('published', false, 'reason', 'already_final');
  END IF;

  -- Observations → final, interpretation refreshed via the ONE-SIDED-AWARE helper (…0089):
  --   • interpretation_overridden → preserve; a directional LL/HH → preserve (auto never yields LL/HH);
  --   • else recompute L/H/N from value+range (one- or two-sided) via the helper; NULL → keep as stored.
  UPDATE public.observations o
     SET status = 'final',
         interpretation = CASE
           WHEN o.interpretation_overridden      THEN o.interpretation
           WHEN o.interpretation IN ('LL', 'HH') THEN o.interpretation
           ELSE COALESCE(
                  authz.result_auto_interpretation(
                    o.value_quantity, o.reference_range_low, o.reference_range_high,
                    o.value_unit, o.reference_range_unit),
                  o.interpretation)
         END,
         updated_at = now()
   WHERE o.diagnostic_report_id = p_diagnostic_report_id
     AND o.status <> 'final';

  -- The order is fulfilled → completed.
  UPDATE public.service_requests
     SET status = 'completed', updated_at = now()
   WHERE id = v_sr
     AND status <> 'completed';

  -- (6) C11 canonical critical marker + fan-out.
  v_critical := EXISTS (
    SELECT 1 FROM public.observations o
    WHERE o.diagnostic_report_id = p_diagnostic_report_id
      AND (o.interpretation IN ('LL', 'HH')
           OR (o.interpretation_overridden AND o.interpretation = 'A'))
  );
  v_kind  := CASE WHEN v_critical THEN 'result_critical'                ELSE 'result_ready'          END;
  v_title := CASE WHEN v_critical THEN 'A critical lab result is ready' ELSE 'New lab result ready'  END;

  -- Patient recipient (NULL-safe).
  SELECT p.user_id INTO v_patient_uid FROM public.patients p WHERE p.id = v_pid;
  IF v_patient_uid IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_patient_uid, v_kind, 'diagnostic_report', p_diagnostic_report_id, v_title);
    v_recipients := v_recipients + 1;
  END IF;

  -- Ordering-provider recipient via encounters.recorded_by (D5-14; NULL-safe, deduped vs the patient).
  IF v_enc IS NOT NULL THEN
    SELECT e.recorded_by INTO v_provider_uid FROM public.encounters e WHERE e.id = v_enc;
  END IF;
  IF v_provider_uid IS NOT NULL AND v_provider_uid IS DISTINCT FROM v_patient_uid THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_provider_uid, v_kind, 'diagnostic_report', p_diagnostic_report_id, v_title);
    v_recipients := v_recipients + 1;
  END IF;

  -- (7) Audit is automatic (AFTER triggers).
  RETURN jsonb_build_object(
    'published',          true,
    'report_id',          v_id,
    'service_request_id', v_sr,
    'critical',           v_critical,
    'kind',               v_kind,
    'recipients',         v_recipients
  );
END;
$$;

REVOKE ALL ON FUNCTION public.publish_report(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.publish_report(uuid, text) TO authenticated;
