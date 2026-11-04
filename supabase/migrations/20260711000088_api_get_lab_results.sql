-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 088 — public.api_get_lab_results — the lab "My results" tab read (LAB-03, D5-27).
--
-- The Results tab is "every report THIS lab has touched, status-filtered" — a DEDICATED my-work read that
-- the pre-claim api_get_lab_inbox (visibility-scoped, unclaimed, over service_requests) does NOT cover.
-- This RPC returns one row per diagnostic_report whose order is HELD by the caller's lab
-- (service_requests.accepted_by_org ∈ the caller's lab_technician/lab_admin facility_memberships), projecting
-- report status + patient App-ID + test/panel + date — App-ID ONLY, NEVER a patient name (D5-31). It is a
-- PLAIN read (no PHI decrypt) → NO audited-read bracket (contrast api_get_lab_order_detail, which decrypts +
-- audits). A lab reads ONLY its own work: another lab's reports return 0 rows (DENY — DF-49 "test the
-- BYPASS"); a non-lab caller → not_a_lab_member.
--
-- Status GROUPS (the UI chips are Draft / Preliminary / Final, but diagnostic_reports.status is the FHIR
-- vocabulary registered|partial|preliminary|final|amended|… — …0032): a fresh draft report is 'registered'
-- (api_get_or_create_lab_diagnostic_report, …0082), a published one is 'final' (publish_report, …0085). The
-- optional p_status_filter takes a GROUP key and maps it to the underlying statuses:
--   'draft'       → status IN ('registered','partial')
--   'preliminary' → status = 'preliminary'
--   'final'       → status IN ('final','amended','corrected','appended')
--
-- Analog: api_get_lab_inbox (…0076:272-325 — the DEFINER list-read shape: auth+is_active gate, jsonb_agg
-- projection, App-ID join, REVOKE/GRANT footer) + publish_report (…0085:144-149 — the accepted_by_org ∈
-- caller-memberships guard). No new table → no audit-gate change. Cloud-portable (pure SQL/DDL).
-- Depends on: …0075 (accepted_by_org), 032 (diagnostic_reports), 020 (patients.app_id), 004/019
-- (facility_memberships). REC default: no new index (idx_diagnostic_reports_organization_id already covers
-- the org filter; the accepted_by_org join is on the indexed service_requests side).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.api_get_lab_results(
  p_status_filter text DEFAULT NULL,   -- NULL = all · 'draft' | 'preliminary' | 'final' (GROUP keys, mapped below)
  p_search        text DEFAULT NULL,   -- matches patient App-ID / test display / date (YYYY-MM-DD or "DD Mon YYYY")
  p_limit         int  DEFAULT 50,
  p_offset        int  DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_search text;
  v_out    jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- The caller MUST be a lab member (lab_technician/lab_admin at ≥1 facility) — else not_a_lab_member.
  -- (Mirrors the publish_report/accept membership guard; a non-lab caller gets a clear error, not silent 0.)
  IF NOT EXISTS (
    SELECT 1 FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
      AND fm.role IN ('lab_technician', 'lab_admin')
  ) THEN
    RAISE EXCEPTION 'not_a_lab_member' USING ERRCODE = 'P0001';
  END IF;

  v_search := NULLIF(btrim(COALESCE(p_search, '')), '');

  SELECT COALESCE(jsonb_agg(q.row ORDER BY q.sort_ts DESC NULLS LAST), '[]'::jsonb)
  INTO v_out
  FROM (
    SELECT
      jsonb_build_object(
        'id',                 dr.id,
        'service_request_id', dr.service_request_id,
        'patient_app_id',     pt.app_id,
        'status',             dr.status,
        'code_system',        COALESCE(dr.code_system, sr.code_system),
        'code_code',          COALESCE(dr.code_code, sr.code_code),
        'code_display',       COALESCE(dr.code_display, sr.code_display),
        'priority',           sr.priority,
        'issued_at',          dr.issued_at,
        'updated_at',         dr.updated_at
      ) AS row,
      COALESCE(dr.issued_at, dr.updated_at, dr.created_at) AS sort_ts
    FROM public.diagnostic_reports dr
    JOIN public.service_requests sr ON sr.id = dr.service_request_id
    JOIN public.patients          pt ON pt.id = dr.patient_id
    WHERE sr.accepted_by_org IN (
            SELECT fm.facility_id
            FROM public.facility_memberships fm
            WHERE fm.user_id = v_uid
              AND fm.role IN ('lab_technician', 'lab_admin')
          )
      AND (
        p_status_filter IS NULL
        OR (p_status_filter = 'draft'       AND dr.status IN ('registered', 'partial'))
        OR (p_status_filter = 'preliminary' AND dr.status = 'preliminary')
        OR (p_status_filter = 'final'       AND dr.status IN ('final', 'amended', 'corrected', 'appended'))
      )
      AND (
        v_search IS NULL
        OR pt.app_id ILIKE '%' || v_search || '%'
        OR COALESCE(dr.code_display, sr.code_display, '') ILIKE '%' || v_search || '%'
        OR to_char(COALESCE(dr.issued_at, dr.updated_at, dr.created_at), 'YYYY-MM-DD') ILIKE '%' || v_search || '%'
        OR to_char(COALESCE(dr.issued_at, dr.updated_at, dr.created_at), 'FMDD Mon YYYY') ILIKE '%' || v_search || '%'
      )
    ORDER BY sort_ts DESC NULLS LAST
    LIMIT  GREATEST(p_limit, 0)
    OFFSET GREATEST(p_offset, 0)
  ) q;

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_lab_results(text, text, int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_lab_results(text, text, int, int) TO authenticated;
