-- Migration 093 (Phase 5 — 05-REVIEW W-3 fix) — AMEND must RECOMPUTE the interpretation flag.
--
-- BUG (W-3): api_amend_observation (…0082, the D5-18 correction primitive) changed only the value columns
-- + status='amended' and NEVER recomputed `interpretation`. Amending glucose 90→900 post-publish left the
-- stored interpretation at its old 'N' → the patient's final record shows 900 flagged NORMAL (a missed
-- critical); symmetrically a downward correction leaves a stale 'H'/'HH'. The upsert path recomputes; amend
-- did not.
--
-- FIX (fix-everywhere — the SAME shared one-sided-aware helper …0089 the upsert + publish-refresh use):
-- the amend UPDATE now recomputes `interpretation` for NON-overridden, NON-directional rows via
-- authz.result_auto_interpretation(new_value, range_low, range_high, value_unit, range_unit), and:
--   • PRESERVES a manual override      (interpretation_overridden = true       → keep interpretation);
--   • PRESERVES a directional critical (interpretation IN ('LL','HH')          → keep interpretation);
--   • else recomputes L/H/N from the NEW value + the row's stored range/units, COALESCE-ing to the prior
--     value only when the helper can't compute (unit mismatch / no bound) — mirroring publish_report (…0089)
--     exactly so the two paths can never diverge.
-- The SET expression references only OLD-row columns + the param (SQL evaluates SET against the old row),
-- so `COALESCE(p_value_quantity, value_quantity)` is the NEW value. Amend stays value-only in scope (no
-- status guard added — D5-18 amend is intentionally callable post-publish); NEVER a new row, NEVER a DELETE;
-- the AFTER trigger still captures old→new (now including the interpretation change).
--
-- The …0082 body is reproduced VERBATIM except the interpretation column in the UPDATE. No signature
-- change → plain CREATE OR REPLACE. Portable standard SQL (D-02); idempotent; no secrets; applies on …0092.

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
  --
  -- W-3: RECOMPUTE the interpretation from the NEW value so an amend can never leave a stale flag (the
  -- 90→900 missed-critical). Preserve a manual override + a directional LL/HH; otherwise recompute via the
  -- shared one-sided-aware helper (…0089) over the NEW value + the row's stored range/units, keeping the
  -- prior value only when the helper can't compute (mirrors publish_report). The SET is evaluated against
  -- the OLD row, so COALESCE(p_value_quantity, value_quantity) is the NEW value.
  UPDATE public.observations
     SET value_quantity         = COALESCE(p_value_quantity, value_quantity),
         value_string           = COALESCE(p_value_string, value_string),
         value_boolean          = COALESCE(p_value_boolean, value_boolean),
         value_integer          = COALESCE(p_value_integer, value_integer),
         value_codeable_system  = COALESCE(p_value_codeable_system, value_codeable_system),
         value_codeable_code    = COALESCE(p_value_codeable_code, value_codeable_code),
         value_codeable_display = COALESCE(p_value_codeable_display, value_codeable_display),
         interpretation         = CASE
           WHEN interpretation_overridden       THEN interpretation
           WHEN interpretation IN ('LL', 'HH')  THEN interpretation
           ELSE COALESCE(
                  authz.result_auto_interpretation(
                    COALESCE(p_value_quantity, value_quantity),
                    reference_range_low, reference_range_high,
                    value_unit, reference_range_unit),
                  interpretation)
         END,
         status                 = 'amended',
         updated_at             = now()
   WHERE id = p_observation_id
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_amend_observation(uuid, numeric, text, boolean, integer, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_amend_observation(uuid, numeric, text, boolean, integer, text, text, text) TO authenticated;
