-- Migration 087 (Phase 5, Plan 05-05) — READ RPC: list active LAB facilities for the D5-01
-- order-visibility selector (the named-lab targeting picker on the clinician order form).
--
-- ══ WHY AN RPC (not a direct .select on public.facilities) ═══════════════════════════════════════════
-- The facilities SELECT policy (…0010 `facilities_select`) gates on `authz.has_facility_access(id)` —
-- a caller may only see facilities they are a MEMBER of. An ordering clinician (doctor/nurse) is NOT a
-- member of the lab facilities they want to address an order to, so a direct
-- `select id,name from facilities where type='lab'` returns ZERO rows for them and the "Specific labs"
-- picker would be permanently empty. `api_create_service_request` already accepts
-- `p_visibility_scope`/`p_target_facility_ids` (…0076); this RPC supplies the pickable set so the
-- selector is a real, working control (ENGINEERING.md §2 — no empty/stub picker).
--
-- A minimal, NON-PHI directory read: id + name of every ACTIVE `type='lab'` facility, name-sorted.
-- SECURITY DEFINER so it reads past the member-scoped RLS, but gated on `authz.is_active` — only an
-- active authenticated user may list. NO write; NO PHI; returns a bare jsonb ARRAY (the …0076
-- `api_get_lab_inbox` projection idiom). This is the buildable half of D5-01 (global + named-lab);
-- company/area grouping stays DEFERRED (DF-68 / Phase-8 — `facilities` carries no company/area metadata
-- yet). Listing all labs is correct + safe: targeting only records addressed labs in
-- `service_request_targets`; the lab-scoped SELECT policy (…0076) remains the boundary for who actually
-- SEES an order (threat T-05-17). Portable standard SQL (D-02): idempotent (CREATE OR REPLACE); no
-- secrets; no forward reference.
--
-- Depends on: migration 004 (public.facilities), 019 (facilities.type / status), 008 (authz.is_active).

CREATE OR REPLACE FUNCTION public.api_list_lab_facilities()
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
  WHERE f.type = 'lab'
    AND f.status = 'active';

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_lab_facilities() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_lab_facilities() TO authenticated;
