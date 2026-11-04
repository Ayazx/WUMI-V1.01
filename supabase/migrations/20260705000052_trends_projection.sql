-- Migration 052 (Phase 3, Plan 03-05) — trends projection read RPCs (PAT-03):
--   public.api_get_my_trends()                       — one row per CHARTABLE metric
--     (a distinct (code_code, value_unit) with ≥2 quantity readings for the caller's
--     OWN patient), carrying band bounds resolved from public.reference_ranges.
--   public.api_get_my_trend_series(p_code, p_unit)    — the full ordered series for
--     one metric + its band bounds + low/avg/high aggregates.
--
-- ── The owner-decrypt building block, reused (mirror …0048) ──────────────────────────────────
-- These are read-side twins of api_get_my_record / api_get_my_timeline (…0048): the SAME
-- `plpgsql SECURITY DEFINER SET search_path=''` skeleton (never LANGUAGE sql — the planner
-- inlines a SQL DEFINER function, strips the DEFINER context, and re-triggers RLS recursion,
-- T-03-06); the not_authenticated / no_patient_record guards; the caller's OWN patient row
-- resolved from (SELECT auth.uid()) (NEVER a parameter — the owner can only read self); the
-- transaction-local set_config('wumi.bypass_audit_lock', …, true) open→project→close bracket
-- that admits the self-or-bypass RLS SELECT for JUST the projection (PostgREST gives each
-- request its own txn, so the flag never leaks past the RPC); the REVOKE ALL … FROM PUBLIC,
-- anon; GRANT EXECUTE … TO authenticated footer.
--
-- ── What is DIFFERENT from …0048 (deliberate) ────────────────────────────────────────────────
--   • NO audit READ row — self-reads are UNAUDITED by design (D2-15); a patient viewing their
--     own trends is not an access event.
--   • NO authz.decrypt_phi — vitals are NUMERIC (value_quantity), not encrypted narratives, so
--     there is nothing to decrypt here (the note_cipher column is NOT projected — a trend is a
--     number over time, never the free-text note). The bypass bracket is still needed so the
--     self-or-bypass SELECT policy on public.observations admits the projection.
--
-- ── Comparable-series correctness (Pitfall 5 — mixed unit / non-quantity) ────────────────────
-- observations.value[x] is polymorphic (typed columns + a value_type discriminator, …0033).
-- ONLY value_type='quantity' AND value_quantity IS NOT NULL rows are chartable; a string /
-- codeable / boolean observation is NOT a number and must never be plotted as one. Series are
-- grouped by (code_code, value_unit) so mg/dL glucose is never mixed with mmol/L, and a metric
-- surfaces only with ≥2 same-unit readings (a single point is not a trend — D3-18). This is the
-- T-03-17 integrity mitigation, asserted in trends_projection_test.sql.
--
-- ── Band bounds from the non-PHI reference_ranges lookup (…0050, Plan 03-01) ─────────────────
-- LEFT JOIN public.reference_ranges rr ON rr.loinc_code = o.code_code AND rr.unit = o.value_unit
-- attaches normal_low / normal_high (both NULLABLE — a series with no seeded band, e.g. body
-- weight LOINC 29463-7 which is deliberately trend-only, still surfaces and charts; it simply
-- has no reference annotation). reference_ranges holds ZERO patient data (a shared read-only
-- catalog), so joining it leaks nothing.
--
-- ── Vault-exclusion seam (added by Plan 03-10 …0055 — NOT here) ──────────────────────────────
-- The Vault plan appends `AND NOT authz.is_vault_blocked('observation', o.id, o.patient_id)` to
-- the observation scans below (the shared 7-table deny). Do NOT hard-code any Vault logic here —
-- this file leaves a clean seam (this comment) so the deny lands atomically and uniformly in
-- …0055 (a partial rollout is a hole, ENGINEERING.md §2.8 fix-everywhere).
--
-- Depends on: migration 020 (public.patients), migration 033 (public.observations — the typed
-- value[x] columns + idx_observations_patient_id + self-or-bypass RLS), migration 050
-- (public.reference_ranges — the band-bounds lookup). No crypto dependency (numerics are not
-- encrypted). Portable standard SQL (D-02): idempotent (CREATE OR REPLACE); no secrets.

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_get_my_trends() — one row per chartable metric for the caller's OWN patient.
--     A distinct (code_code, value_unit) with ≥2 quantity readings; carries the latest value +
--     time, the reading count, and the resolved band bounds (nullable).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_my_trends()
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

  -- Resolve the caller's OWN patient row (never a parameter — the owner reads self only).
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  -- Transaction-local bypass so the self-or-bypass RLS on public.observations admits the scan.
  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  -- One row per chartable metric. `metric` groups the caller's own quantity observations by
  -- (code_code, value_unit) and keeps only those with ≥2 readings (Pitfall 5 / D3-18). `latest`
  -- picks the newest reading per group (DISTINCT ON, ordered by effective_time DESC) for the
  -- card headline. `rr` (LEFT JOIN) attaches the seeded band bounds when one exists.
  -- Vault: …0055 appends AND NOT authz.is_vault_blocked('observation', o.id, o.patient_id).
  WITH metric AS (
    SELECT
      o.code_code                          AS code_code,
      max(o.code_display)                  AS code_display,
      o.value_unit                         AS value_unit,
      count(*)                             AS reading_count
    FROM public.observations o
    WHERE o.patient_id = v_patient_id
      AND o.value_type = 'quantity'
      AND o.value_quantity IS NOT NULL
    GROUP BY o.code_code, o.value_unit
    HAVING count(*) >= 2
  ),
  latest AS (
    SELECT DISTINCT ON (o.code_code, o.value_unit)
      o.code_code       AS code_code,
      o.value_unit      AS value_unit,
      o.value_quantity  AS latest_value,
      o.effective_time  AS latest_at
    FROM public.observations o
    WHERE o.patient_id = v_patient_id
      AND o.value_type = 'quantity'
      AND o.value_quantity IS NOT NULL
    ORDER BY o.code_code, o.value_unit, o.effective_time DESC NULLS LAST
  ),
  spark AS (
    -- The ordered readings per metric so the GRID card + the Home tiles can draw
    -- a real (dot-free) sparkline from ONE round-trip — without this the grid
    -- card would be a bare number (a stub, ENGINEERING.md §2). Ascending time so the
    -- client plots left→right; the full detail chart uses api_get_my_trend_series.
    SELECT
      o.code_code   AS code_code,
      o.value_unit  AS value_unit,
      jsonb_agg(
        jsonb_build_object('occurred_at', o.effective_time, 'value', o.value_quantity)
        ORDER BY o.effective_time ASC NULLS LAST
      )             AS recent_points
    FROM public.observations o
    WHERE o.patient_id = v_patient_id
      AND o.value_type = 'quantity'
      AND o.value_quantity IS NOT NULL
    GROUP BY o.code_code, o.value_unit
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'code_code',     m.code_code,
        'code_display',  m.code_display,
        'value_unit',    m.value_unit,
        'reading_count', m.reading_count,
        'latest_value',  l.latest_value,
        'latest_at',     l.latest_at,
        'normal_low',    rr.normal_low,
        'normal_high',   rr.normal_high,
        'recent_points', COALESCE(s.recent_points, '[]'::jsonb)
      )
      ORDER BY m.code_display ASC
    ),
    '[]'::jsonb
  )
  INTO v_out
  FROM metric m
  JOIN latest l
    ON l.code_code = m.code_code AND l.value_unit = m.value_unit
  LEFT JOIN spark s
    ON s.code_code = m.code_code AND s.value_unit = m.value_unit
  LEFT JOIN public.reference_ranges rr
    ON rr.loinc_code = m.code_code AND rr.unit = m.value_unit;

  -- Re-close the bypass immediately (defense-in-depth) — scope the window to the scans above.
  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_my_trends() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_trends() TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_get_my_trend_series(p_code text, p_unit text) — the full ordered series for one
--     metric (for the featured detail chart) + its band bounds + low/avg/high aggregates.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_my_trend_series(
  p_code text,
  p_unit text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_points     jsonb;
  v_low        numeric;
  v_avg        numeric;
  v_high       numeric;
  v_norm_low   numeric;
  v_norm_high  numeric;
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

  -- The ordered series (ascending effective_time — the chart plots left→right in time). Only
  -- this metric's (code_code, value_unit) quantity readings for the caller's own patient.
  -- Vault: …0055 appends AND NOT authz.is_vault_blocked('observation', o.id, o.patient_id).
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object('occurred_at', o.effective_time, 'value', o.value_quantity)
      ORDER BY o.effective_time ASC NULLS LAST
    ),
    '[]'::jsonb
  ),
  min(o.value_quantity),
  round(avg(o.value_quantity), 2),
  max(o.value_quantity)
  INTO v_points, v_low, v_avg, v_high
  FROM public.observations o
  WHERE o.patient_id = v_patient_id
    AND o.value_type = 'quantity'
    AND o.value_quantity IS NOT NULL
    AND o.code_code = p_code
    AND o.value_unit = p_unit;

  -- The seeded reference band for this metric (NULL when none — the series still returns).
  SELECT rr.normal_low, rr.normal_high
  INTO v_norm_low, v_norm_high
  FROM public.reference_ranges rr
  WHERE rr.loinc_code = p_code AND rr.unit = p_unit;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  v_out := jsonb_build_object(
    'code_code',   p_code,
    'value_unit',  p_unit,
    'points',      v_points,
    'low',         v_low,
    'avg',         v_avg,
    'high',        v_high,
    'normal_low',  v_norm_low,
    'normal_high', v_norm_high
  );

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_my_trend_series(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_trend_series(text, text) TO authenticated;
