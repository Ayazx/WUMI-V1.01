-- Migration 045 — api_search_consent_grantees: enumeration-resistant grantee-directory lookup
-- (Plan 02-10 Task 1 — closes the backend half of the SC3 verification gap / CR-02)
--
-- WHY THIS EXISTS: the CR-02 review fix removed the patient-initiated "Grant access" flow
-- because no grantee-lookup mechanism existed — a free-text target produced inert
-- `grantee_user_id = NULL` grants that authorized nobody. A grant can only work if it targets a
-- concrete `auth.users.id` / `facilities.id`; this RPC is the resolution mechanism the Plan-11
-- grant sheet consumes (via ConsentRepository.searchGrantees → api_grant_consent).
--
-- ── Why profiles + user_coarse_roles is the Phase-2 provider directory ───────────────────────
-- `public.practitioners` is EMPTY until the Phase-8 staff-onboarding RPC provisions it — Phase 2
-- has no path that writes a practitioners row for a real staff account. The live, always-current
-- staff identity surface in Phase 2 is `public.profiles` (display_name, written by the signup
-- trigger) joined to `authz.user_coarse_roles` (role + active/pending status — the same source
-- of truth the access-token hook reads). When Phase 8 provisions practitioners, this RPC can
-- graduate to that table WITHOUT a contract change (the projection stays
-- grantee_type/id/label/sublabel; only the FROM clause moves).
--
-- ── Minimal projection (Review M stance, T-02-61) ─────────────────────────────────────────────
-- Each result object carries EXACTLY four keys: grantee_type / id / label / sublabel. The label
-- is the same display-name string `api_list_my_consents` (…0040) already discloses to
-- consent-holding patients; the sublabel is the raw role token (client localizes) or the
-- facility type. NEVER email, phone, CNIC, or any PHI/contact field — the exact-email match
-- path confirms a match by RETURNING THE NAME, never by echoing the email back.
--
-- ── Enumeration resistance (T-02-60/62/63) ───────────────────────────────────────────────────
--   1. Clinical staff ONLY (doctor/nurse/pharmacist/lab_technician/lab_admin — see the constant
--      list below). Patient-role accounts are NEVER searchable, so the RPC cannot become a
--      patient-existence oracle; admins are excluded because facility-level grants cover
--      organizational access.
--   2. Provider name queries require >= 3 chars (query_too_short below that); LIKE wildcards in
--      the query are ESCAPED so '%%%' cannot enumerate the directory.
--   3. The email path is EXACT match only (lower() = lower()) — never partial/ILIKE — so it
--      confirms nothing an out-of-band-shared address doesn't already prove, and a PATIENT's
--      email resolves nothing (staff-role join applies to both paths).
--   4. LIMIT 20 per branch; per-caller rolling-hour rate limit (see below).
--   5. Facilities are a small, public-directory-ish set — browse (NULL/empty query → full
--      active list) is legitimate and not an enumeration concern.
--
-- ── Rate limit: 120 calls / rolling hour / caller (T-02-63) ──────────────────────────────────
-- 120/hr allows a debounced type-ahead session (Plan 11 debounces at ~350 ms with a 3-char
-- minimum, so a heavy interactive session stays well inside the cap) but makes bulk
-- prefix-enumeration of the directory impractical. The counter table itself is the forensic
-- signal — no per-search audit_log row is written, because nothing crosses a PHI boundary (the
-- projection is the same display-name label api_list_my_consents already discloses).
-- Mirrors the …0042 probe_rate_limit shape (atomic INSERT ... ON CONFLICT upsert, no
-- count-then-insert TOCTOU); lives in `authz` (not PostgREST-exposed, clients REVOKEd).
--
-- Depends on: migration 003 (authz.user_coarse_roles + the 9-role catalog), migration 008
-- (authz.is_active), migration 010 (public.profiles), migration 019 (public.facilities
-- type/status columns). Portable standard SQL (D-02): idempotent (CREATE OR REPLACE /
-- IF NOT EXISTS); no secrets.

-- ── authz.grantee_search_rate_limit — per-caller rolling-window counter ──────────────────────
CREATE TABLE IF NOT EXISTS authz.grantee_search_rate_limit (
  user_id      uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  window_start timestamptz NOT NULL DEFAULT now(),
  call_count   integer NOT NULL DEFAULT 0
);

-- Rate-limit bookkeeping, not PHI/clinical data — no audit trigger (same stance as
-- public.probe_rate_limit, …0041; the D2-18 catalog gate scans the public schema only).
-- Written ONLY by the DEFINER RPC below; clients have no path to it (authz is not
-- PostgREST-exposed + explicit REVOKE, matching authz.audit_log's belt-and-suspenders).
REVOKE ALL ON authz.grantee_search_rate_limit FROM anon, authenticated;

-- ── public.api_search_consent_grantees ───────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_search_consent_grantees(
  p_query        text,
  p_grantee_type text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_calls      integer;
  v_q          text;
  v_like       text;
  v_is_email   boolean;
  v_providers  jsonb;
  v_facilities jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_grantee_type IS NOT NULL AND p_grantee_type NOT IN ('provider', 'facility') THEN
    RAISE EXCEPTION 'invalid_grantee_type' USING ERRCODE = 'P0001';
  END IF;

  -- ── Rate limit BEFORE any matching/length work, so rejected/short queries still consume
  -- budget (an enumerator cannot probe for free). Rolling 1-hour window: expired window →
  -- reset to (now, 1); live window → increment. Atomic under concurrency (ON CONFLICT on the
  -- PK, the …0042 probe_rate_limit pattern). ──────────────────────────────────────────────────
  INSERT INTO authz.grantee_search_rate_limit AS rl (user_id, window_start, call_count)
  VALUES (v_uid, now(), 1)
  ON CONFLICT (user_id) DO UPDATE
  SET window_start = CASE WHEN now() - rl.window_start > interval '1 hour'
                          THEN now() ELSE rl.window_start END,
      call_count   = CASE WHEN now() - rl.window_start > interval '1 hour'
                          THEN 1 ELSE rl.call_count + 1 END
  RETURNING call_count INTO v_calls;

  IF v_calls > 120 THEN
    RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001';
  END IF;

  v_q := trim(COALESCE(p_query, ''));
  v_is_email := position('@' IN v_q) > 0;
  -- Escape LIKE metacharacters so a wildcard-laden "query" ('%%%', '___') cannot bypass the
  -- min-3-chars rule and enumerate the directory (T-02-60).
  v_like := '%' || replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_') || '%';

  -- ── Provider branch — clinical staff ONLY ───────────────────────────────────────────────────
  -- The searchable-staff role list (constant): doctor, nurse, pharmacist, lab_technician,
  -- lab_admin. Admins (clinic_admin/hospital_admin/super_admin) are EXCLUDED — facility-level
  -- grants cover organizational access; patient-role accounts are NEVER searchable, which also
  -- prevents this RPC becoming a patient-existence oracle (T-02-62).
  IF p_grantee_type IS NULL OR p_grantee_type = 'provider' THEN
    IF v_is_email OR length(v_q) >= 3 THEN
      SELECT jsonb_agg(sub.obj) INTO v_providers
      FROM (
        SELECT jsonb_build_object(
                 'grantee_type', 'provider',
                 'id',           pr.id,
                 'label',        pr.display_name,
                 -- Raw role token as the sublabel — the client localizes it. NEVER
                 -- email/contact/PHI in the projection (Review M, T-02-61).
                 'sublabel',     ucr.role
               ) AS obj
        FROM public.profiles pr
        JOIN authz.user_coarse_roles ucr ON ucr.user_id = pr.id
        JOIN auth.users u ON u.id = pr.id
        WHERE ucr.status = 'active'
          AND ucr.role IN ('doctor', 'nurse', 'pharmacist', 'lab_technician', 'lab_admin')
          -- A staff account with no display name is not directory-resolvable (a NULL label is
          -- useless to the picker and ILIKE would never match it anyway).
          AND pr.display_name IS NOT NULL
          AND (
            -- Exact-email path: exact match ONLY (never partial), case-insensitive. Confirms
            -- nothing an out-of-band-shared address doesn't already prove (T-02-62).
            (v_is_email AND lower(u.email) = lower(v_q))
            -- Name path: >= 3 chars enforced above; wildcards escaped in v_like.
            OR (NOT v_is_email AND pr.display_name ILIKE v_like)
          )
        ORDER BY pr.display_name
        LIMIT 20
      ) sub;
    ELSIF p_grantee_type = 'provider' THEN
      -- An explicit provider search below the 3-char minimum is rejected loudly (T-02-60).
      RAISE EXCEPTION 'query_too_short' USING ERRCODE = 'P0001';
    END IF;
    -- p_grantee_type IS NULL with a short/empty query: the provider branch simply contributes
    -- no rows — the facility browse below is still legitimate.
  END IF;

  -- ── Facility branch — active facilities; browse (empty query) is legitimate ─────────────────
  IF p_grantee_type IS NULL OR p_grantee_type = 'facility' THEN
    SELECT jsonb_agg(sub.obj) INTO v_facilities
    FROM (
      SELECT jsonb_build_object(
               'grantee_type', 'facility',
               'id',           f.id,
               'label',        f.name,
               'sublabel',     f.type
             ) AS obj
      FROM public.facilities f
      WHERE f.status = 'active'
        AND (v_q = '' OR f.name ILIKE v_like)
      ORDER BY f.name
      LIMIT 20
    ) sub;
  END IF;

  -- Providers first, then facilities; always a jsonb array (never null).
  RETURN COALESCE(v_providers, '[]'::jsonb) || COALESCE(v_facilities, '[]'::jsonb);
END;
$$;

REVOKE ALL ON FUNCTION public.api_search_consent_grantees(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_search_consent_grantees(text, text) TO authenticated;
