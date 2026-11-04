-- Migration 054 (Phase 3, Plan 03-07) — public.api_get_my_access_history:
--   the patient-facing "who accessed / changed MY record, and when" projection
--   (CONSENT-04, D3-21/22/23/24). A SECURITY DEFINER wrapper over the REVOKE'd,
--   append-only authz.audit_log (…0018) — the ONLY patient-facing read path into
--   it — returning ENRICHED, OWNER-SCOPED, reverse-chron receipts.
--
-- ── Why a DEFINER wrapper (D3-22, RESEARCH.md Pattern 3) ─────────────────────
-- authz.audit_log is REVOKE'd from anon/authenticated AND has RLS-with-no-policy
-- (…0018 immutability boundary) → a direct client SELECT returns 0 rows / errors
-- (permission denied for schema authz). So this RPC is the single window a
-- patient has onto their own access history. It mirrors the PROVEN owner-scope +
-- minimal-label shape of api_list_my_consents (…0040) — an owner-scoped EXISTS +
-- a CASE label-join that discloses a display NAME only — reading over audit_log
-- instead of consents.
--
-- ── Self-reads unaudited (D2-15) — do NOT log this read ──────────────────────
-- Reading one's OWN access history is not itself an access event; the owner-
-- decrypt read RPCs (…0048) deliberately write NO audit READ row for the owner,
-- and neither does this one. Writing a READ row here would (a) pollute the very
-- list the patient is looking at (a self-referential audit loop — the read shows
-- up as the newest entry every refresh) and (b) contradict the D2-15 model. This
-- RPC only SELECTs; it never INSERTs into authz.audit_log.
--
-- ── Owner scope (T-03-24, RESEARCH.md Open Q2 → approach (a)) ────────────────
-- audit_log.row_pk stores the AFFECTED row's PK — which for a clinical table is
-- the clinical row's id, NOT the patient. So "entries about MY records" is:
--   • direct: table_name IN ('patients','patient_identifiers','consents',
--     'break_glass_grants') whose row_pk / FK resolves to the caller's patient;
--   • per-table join: for each clinical table (encounters, diagnostic_reports,
--     observations, medication_requests, allergy_intolerances, conditions,
--     attachments) keep rows where row_pk = <table>.id AND patient_id =
--     v_patient_id.
-- Approach (a) (join-per-table) is fine for Phase-3's owner-centric seeded data;
-- write-time patient_id enrichment on the audit row is a Phase-4 improvement
-- (when clinicians write) — noted, NOT built here.
--
-- ── Coverage + break-glass flag (D3-21/24) ──────────────────────────────────
-- UNION the qualifying authz.audit_log rows (READ/INSERT/UPDATE/DELETE about the
-- patient's records — which already INCLUDES consent-change rows via table_name=
-- 'consents' and break-glass audit rows via table_name='break_glass_grants')
-- WITH the patient's own public.break_glass_grants rows (already patient-readable
-- via its own RLS, …0024 — this surfaces the grant's reason/window even though a
-- corresponding audit row also exists). is_break_glass = (table_name=
-- 'break_glass_grants' OR (new_data->>'severity')='HIGH') drives the D3-24
-- high-visibility banner. A friendly event_type (viewed/added/updated/removed/
-- break-glass/consent change) is derived from (table_name, action).
--
-- ── Enrichment (D3-23, T-03-25) — NAME + ROLE + FACILITY only ────────────────
-- actor_name = public.profiles.display_name for actor_uid; actor_role from the
-- audit row's own captured actor_role (authz.current_role_at at write time);
-- facility_name via the actor's public.facility_memberships → public.facilities.
-- NEVER the actor's contact info / email / phone or any record content (mirror
-- api_list_my_consents' minimal-label discipline).
--
-- ── Filter category buckets (p_type) + pagination ────────────────────────────
-- p_type ∈ {views, changes, emergency} maps to a category over event_type:
--   views     → 'viewed'
--   changes   → 'added' | 'updated' | 'removed' | 'consent change'
--   emergency → is_break_glass rows
-- NULL = all. ORDER BY ts DESC (the audit_log_ts_brin index, …0018, supports
-- this + time-range) with LIMIT p_limit OFFSET p_offset.
--
-- Depends on: migration 018 (authz.audit_log — REVOKE'd source), migration 020
-- (public.patients — owner resolve), migration 024 (public.break_glass_grants —
-- break-glass coverage), migration 010 (public.profiles — actor name join),
-- migration 004 (public.facility_memberships + public.facilities — actor
-- facility join). Portable standard SQL (D-02): idempotent (CREATE OR REPLACE);
-- no secrets.

CREATE OR REPLACE FUNCTION public.api_get_my_access_history(
  p_limit  int  DEFAULT 50,
  p_offset int  DEFAULT 0,
  p_type   text DEFAULT NULL   -- NULL = all; else 'views' | 'changes' | 'emergency'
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

  -- Resolve the caller's OWN patient row (never a parameter — the owner can only
  -- ever read the access history of SELF).
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  -- ── The owner-scoped receipt feed ──────────────────────────────────────────
  -- (1) authz.audit_log rows that resolve to a record the caller owns, UNION
  -- (2) the caller's own break_glass_grants rows (their reason/window). Read
  -- inside the DEFINER context (audit_log has no client grant); NO write occurs.
  WITH audit_receipts AS (
    SELECT
      a.ts                                                    AS ts,
      a.actor_uid                                             AS actor_uid,
      a.actor_role                                            AS actor_role,
      a.table_name                                            AS table_name,
      a.action                                                AS action,
      -- Always a clean boolean (never NULL): COALESCE the HIGH-severity probe so a
      -- row without a severity key flags false, not null (the D3-24 banner + the
      -- Flutter model consume a boolean). break_glass_grants audit rows are NOT
      -- projected here — the grant table itself is UNION'd below with richer data
      -- (its reason/window + actor), so they surface exactly once, enriched.
      COALESCE((a.new_data->>'severity') = 'HIGH', false)     AS is_break_glass
    FROM authz.audit_log a
    WHERE
      -- Direct-resolve tables: the row is (or FK-references) the caller's patient.
      (
        a.table_name = 'patients'            AND a.row_pk = v_patient_id
      )
      OR (
        a.table_name = 'patient_identifiers' AND EXISTS (
          SELECT 1 FROM public.patient_identifiers pi
          WHERE pi.id = a.row_pk AND pi.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'consents'            AND EXISTS (
          SELECT 1 FROM public.consents c
          WHERE c.id = a.row_pk AND c.patient_id = v_patient_id)
      )
      -- (break_glass_grants audit rows deliberately omitted — see bg_receipts below.)
      -- Clinical tables (approach (a), RESEARCH Open Q2): join row_pk → the
      -- table, keep only rows whose patient_id is the caller's.
      OR (
        a.table_name = 'encounters'          AND EXISTS (
          SELECT 1 FROM public.encounters t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'diagnostic_reports'  AND EXISTS (
          SELECT 1 FROM public.diagnostic_reports t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'observations'        AND EXISTS (
          SELECT 1 FROM public.observations t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'medication_requests' AND EXISTS (
          SELECT 1 FROM public.medication_requests t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'allergy_intolerances' AND to_regclass('public.allergy_intolerances') IS NOT NULL
        AND EXISTS (
          SELECT 1 FROM public.allergy_intolerances t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'conditions'          AND to_regclass('public.conditions') IS NOT NULL
        AND EXISTS (
          SELECT 1 FROM public.conditions t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'attachments'         AND to_regclass('public.attachments') IS NOT NULL
        AND EXISTS (
          SELECT 1 FROM public.attachments t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
  ),
  -- The patient's own break-glass grants (already patient-readable via …0024
  -- RLS) — surfaced directly so the reason/window is available even though a
  -- corresponding 'break_glass_grants' audit row also exists. actor_role is left
  -- NULL here (the grant row has no role column); the enrichment CASE below folds
  -- a NULL actor_role to the generic "clinician" label.
  bg_receipts AS (
    SELECT
      g.started_at    AS ts,
      g.actor_user_id AS actor_uid,
      NULL::text      AS actor_role,
      'break_glass_grants'::text AS table_name,
      'READ'::text    AS action,
      true            AS is_break_glass
    FROM public.break_glass_grants g
    WHERE g.patient_id = v_patient_id
  ),
  feed AS (
    SELECT * FROM audit_receipts
    UNION ALL
    SELECT * FROM bg_receipts
  ),
  enriched AS (
    SELECT
      f.ts,
      f.is_break_glass,
      -- Friendly, closed-vocabulary event_type derived from (table_name, action).
      CASE
        WHEN f.is_break_glass                       THEN 'break-glass'
        WHEN f.table_name = 'consents'              THEN 'consent change'
        WHEN f.action     = 'READ'                  THEN 'viewed'
        WHEN f.action     = 'INSERT'                THEN 'added'
        WHEN f.action     = 'UPDATE'                THEN 'updated'
        WHEN f.action     = 'DELETE'                THEN 'removed'
        ELSE 'viewed'
      END AS event_type,
      f.table_name,
      -- Actor NAME only (never contact/PHI) — mirror api_list_my_consents.
      (SELECT pr.display_name FROM public.profiles pr WHERE pr.id = f.actor_uid) AS actor_name,
      f.actor_role,
      -- Actor's facility NAME only (any active membership) — never contact/PHI.
      (SELECT fa.name
         FROM public.facility_memberships fm
         JOIN public.facilities fa ON fa.id = fm.facility_id
        WHERE fm.user_id = f.actor_uid
        ORDER BY fm.created_at
        LIMIT 1) AS facility_name
    FROM feed f
  ),
  categorised AS (
    SELECT
      e.*,
      CASE
        WHEN e.is_break_glass                 THEN 'emergency'
        WHEN e.event_type = 'viewed'          THEN 'views'
        ELSE 'changes'   -- added / updated / removed / consent change
      END AS category
    FROM enriched e
  )
  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'ts',            c.ts,
             'actor_name',    c.actor_name,
             'actor_role',    c.actor_role,
             'facility_name', c.facility_name,
             'event_type',    c.event_type,
             'table_name',    c.table_name,
             'is_break_glass', c.is_break_glass
           )
           ORDER BY c.ts DESC
         ), '[]'::jsonb)
  INTO v_out
  FROM (
    SELECT *
    FROM categorised
    WHERE (p_type IS NULL OR category = p_type)
    ORDER BY ts DESC
    LIMIT  GREATEST(p_limit, 0)
    OFFSET GREATEST(p_offset, 0)
  ) c;

  RETURN v_out;
END;
$$;

-- Client-callable only by a signed-in patient (never anon); the raw audit_log
-- stays REVOKE'd (this RPC is the only window).
REVOKE ALL ON FUNCTION public.api_get_my_access_history(int, int, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_access_history(int, int, text) TO authenticated;
