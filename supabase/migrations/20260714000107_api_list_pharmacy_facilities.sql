-- Migration 107 (Phase 6, Plan 06-08) — READ RPC: list active PHARMACY facilities for the D6-01
-- prescription-visibility selector (the named-pharmacy targeting picker on the clinician prescribe form).
--
-- ══ WHY AN RPC (not a direct .select on public.facilities) ═══════════════════════════════════════════
-- Verbatim the …0087 api_list_lab_facilities rationale, and it holds identically here: the facilities
-- SELECT policy (…0010 `facilities_select`) gates on `authz.has_facility_access(id)` — a caller may only
-- see facilities they are a MEMBER of. A prescribing clinician (doctor/nurse) is NOT a member of the
-- pharmacies they want to address a prescription to, so a direct
-- `select id,name from facilities where type='pharmacy'` returns ZERO rows for them and the "Specific
-- pharmacies" picker would be permanently empty. `api_create_medication_request` already accepts
-- `p_visibility_scope`/`p_target_pharmacy_ids` (…0100); this RPC supplies the pickable set so the
-- selector is a real, working control (ENGINEERING.md §2 — no empty/stub picker).
--
-- A minimal, NON-PHI directory read: id + name of every ACTIVE `type='pharmacy'` facility, name-sorted.
-- SECURITY DEFINER so it reads past the member-scoped RLS, but gated on `authz.is_active` — only an
-- active authenticated user may list. NO write; NO PHI; returns a bare jsonb ARRAY.
--
-- ── DF-77: company/area grouping stays DEFERRED — this is the buildable half of D6-01 ────────────────
-- `facilities` carries no company/area metadata (the same finding labs recorded as DF-68), so this
-- ships the global + named-pharmacy slice ONLY. Do NOT invent a grouping column here.
--
-- ── Why listing every pharmacy is correct AND safe (the …0087 argument, re-verified for pharmacy) ────
-- Targeting only records addressed pharmacies in `medication_request_targets`; the pharmacy-scoped
-- boundary for who actually SEES a prescription is the masked `pharmacy_inbox_feed`'s SELECT policy
-- (…0100 / D6-39), which this RPC does not touch. A facility NAME + id is not PHI — it is the
-- shop on the corner. Contrast the drug name, which IS PHI (D6-28) and is nowhere near this file.
--
-- Depends on: migration 004 (public.facilities), 019 (facilities.type / status), 008 (authz.is_active).
-- Portable standard SQL (D-02): idempotent (CREATE OR REPLACE); no secrets; no forward reference.

CREATE OR REPLACE FUNCTION public.api_list_pharmacy_facilities()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_out jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(
           jsonb_agg(
             jsonb_build_object('id', f.id, 'name', f.name)
             ORDER BY f.name ASC
           ),
           '[]'::jsonb
         )
  INTO v_out
  FROM public.facilities f
  WHERE f.type = 'pharmacy'
    AND f.status = 'active';

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_pharmacy_facilities() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_pharmacy_facilities() TO authenticated;

COMMENT ON FUNCTION public.api_list_pharmacy_facilities() IS
  'D6-01 pharmacy directory for the prescribe-side visibility selector: id + name of every ACTIVE '
  'type=''pharmacy'' facility. DEFINER (it reads past the member-scoped facilities RLS, which would '
  'otherwise return 0 rows to a prescribing clinician) but gated on authz.is_active. NON-PHI. '
  'Company/area grouping is DEFERRED (DF-77) — facilities carries no such metadata.';
