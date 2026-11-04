-- Migration 090 (Phase 5, Plan 05-11) — DRAFT RE-HYDRATION READ (LAB-03, draft-restart survival).
--
-- api_get_lab_result_draft(p_diagnostic_report_id) — the READ side of result entry. Returns every
-- observation the holding lab has ALREADY entered for a draft report, so a re-opened draft (after a
-- full app restart, when the notifier's in-memory grid state is gone) re-hydrates its values, units,
-- ranges, interpretations, per-analyte notes AND any manually-added (non-panel) analytes. There is NO
-- data loss today — every keystroke already write-throughs via api_upsert_result_observation (…0082, a
-- 'preliminary' observation) — but loadDraft only re-seeds rows from panel_components (…0082 C4), so the
-- entered values were invisible on the grid after a restart. This RPC closes that read gap; the client
-- (loadDraft) merges these rows back onto the panel seed.
--
-- ── Authz = the WRITE side's gate, mirrored (…0082 / …0078 / …0085) ──────────────────────────────────
-- The caller's ACTIVE lab membership org MUST equal the report's HOLDING lab (the report's order's
-- accepted_by_org). A non-holding lab / a non-lab caller → not_authorized (DF-49 "test the bypass, not
-- the mechanism" — the DENY is pgTAP-proven). It is the SAME order-holding predicate
-- api_upsert_result_observation writes with, so a lab reads back EXACTLY the draft it can write.
--
-- ── Own-draft read → NO audited-read bracket (contrast …0078) ────────────────────────────────────────
-- Every observation returned was AUTHORED by THIS holding lab via the …0082 upsert (only the holder can
-- write them), so this is the lab re-reading its OWN in-progress work — NOT a cross-actor patient-record
-- disclosure. The audited cross-actor read already fired when the lab OPENED the order
-- (api_get_lab_order_detail, …0078); re-hydrating the grid on every screen open / app restart must not
-- flood the audit log. So NO authz.audit_log READ row here (mirrors …0088 api_get_lab_results, the
-- sibling lab read). The per-analyte note IS decrypted (authz.decrypt_phi) because the row's own author
-- is reading it back.
--
-- ── No bypass flag needed (mirrors …0082/…0085) ──────────────────────────────────────────────────────
-- This DEFINER RPC runs as the migration owner, which owns public.observations / service_requests /
-- diagnostic_reports (no table FORCEs RLS), so it reads past their RLS exactly as the …0082 upsert
-- reads/writes observations + the …0085 publish reads patients/observations — WITHOUT setting
-- wumi.bypass_audit_lock (that flag's only effect is the observations/patients self-or-bypass RLS SELECT
-- branch, which the owner does not need). The observations SELECT is scoped to the single report id.
--
-- ── Column mapping (the client JSON keys ← the REAL observation columns, …0033/…0080) ────────────────
--   'code'      ← o.code_code            'unit'       ← o.value_unit
--   'range_low' ← o.reference_range_low  'range_high' ← o.reference_range_high
--   'range_unit'← o.reference_range_unit 'note'       ← authz.decrypt_phi(o.note_cipher)
-- interpretation_overridden is emitted too so the client re-hydrates a MANUAL override faithfully (an
-- auto recompute would otherwise mis-mark it); id is emitted so a re-hydrated row can later amend.
--
-- Depends on: 008 (authz.is_active), 017 (authz.decrypt_phi — the note_cipher; DEFINER-only, callable
-- here as owner), 031/075 (service_requests — accepted_by_org / fulfillment_actor), 032 (diagnostic_
-- reports — the patient/order link), 033/080 (observations — the typed value + range/interp/link + note
-- columns), 004/019 (facility_memberships — the holding-org membership check). Portable standard SQL
-- (D-02): idempotent (CREATE OR REPLACE); no secrets; no forward reference; applies on top of …0089.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- public.api_get_lab_result_draft — gate (holding lab only) → jsonb_agg the report's observations.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_lab_result_draft(
  p_diagnostic_report_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid     uuid;
  v_sr      uuid;
  v_lab_org uuid;
  v_out     jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the report → its order (a missing report → not_authorized: no existence oracle for a caller
  -- with nothing to act on — the …0085 publish_report 0-leak convention).
  SELECT dr.service_request_id INTO v_sr
  FROM public.diagnostic_reports dr
  WHERE dr.id = p_diagnostic_report_id;
  IF v_sr IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- The order must be a LAB order; resolve its accepting (holding) org.
  SELECT sr.accepted_by_org INTO v_lab_org
  FROM public.service_requests sr
  WHERE sr.id = v_sr AND sr.fulfillment_actor = 'lab';

  -- Order-holding gate (the SAME predicate api_upsert_result_observation writes with, …0082): the caller
  -- must be a lab_technician/lab_admin at the report's holding org. A non-holding lab / a non-lab caller
  -- → not_authorized BEFORE any projection (DF-49 "test the bypass", threat T-05-26).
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

  -- Project every already-entered observation for the report, with ALL the fields the grid needs to
  -- re-hydrate a row (typed value + confirmed unit + per-observation range + interpretation + the
  -- overridden marker + the DECRYPTED per-analyte note + the observation id for a later amend). '[]' when
  -- the report has no observations yet (a fresh draft) — never NULL, never an error (no-regression).
  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'id',                        o.id,
             'code_system',               o.code_system,
             'code',                      o.code_code,
             'code_display',              o.code_display,
             'value_type',                o.value_type,
             'value_quantity',            o.value_quantity,
             'value_string',              o.value_string,
             'value_boolean',             o.value_boolean,
             'value_integer',             o.value_integer,
             'value_codeable_system',     o.value_codeable_system,
             'value_codeable_code',       o.value_codeable_code,
             'value_codeable_display',    o.value_codeable_display,
             'unit',                      o.value_unit,
             'range_low',                 o.reference_range_low,
             'range_high',                o.reference_range_high,
             'range_unit',                o.reference_range_unit,
             'interpretation',            o.interpretation,
             'interpretation_overridden', o.interpretation_overridden,
             'note',                      authz.decrypt_phi(o.note_cipher),
             'status',                    o.status
           )
           ORDER BY o.created_at
         ), '[]'::jsonb)
  INTO v_out
  FROM public.observations o
  WHERE o.diagnostic_report_id = p_diagnostic_report_id;

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_lab_result_draft(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_lab_result_draft(uuid) TO authenticated;
