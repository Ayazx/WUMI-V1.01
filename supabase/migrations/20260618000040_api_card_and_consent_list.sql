-- Migration 040 — api_regenerate_card_token (invalidates old) + api_list_my_consents
-- (minimal grantee labels) (Plan 06, REC-04/AUTH-06, CONSENT-01/02)
--
-- ── api_regenerate_card_token: rotate the caller's own card_token (D2-04) ──────────────────
-- A lost/compromised printed health card must stop working once regenerated. This RPC
-- resolves the caller's OWN patients row (`user_id = (SELECT auth.uid())`) and overwrites
-- card_token with a fresh high-entropy value — the OLD token no longer matches any row, so
-- `public.api_resolve_card_token(<old_token>)` returns null/empty immediately after
-- (Review #21 — proven by the pgTAP/widget-adjacent assertion in this plan's acceptance
-- criteria). app_id is NEVER touched (card_token rotates independently of the App ID, D2-04).
--
-- ── api_list_my_consents: the patient's own consent list (CONSENT-01/02 UI surface) ────────
-- Returns the caller's own `public.consents` rows (any status, including pending
-- 'proposed' provider-requests — the same self-scope the existing
-- p_consents_select_patient RLS policy already grants, migration …0024) PLUS a MINIMAL
-- grantee label (Review M review adjudication): the provider's/facility's display NAME only,
-- via an RLS-safe join to `public.profiles` (provider) or `public.facilities` (facility) —
-- NEVER the grantee's contact info, email, phone, or any other PHI/sensitive field. The join
-- is RLS-safe because it is scoped to grantee rows the patient's OWN consents table already
-- names (the patient is not probing an arbitrary profile/facility row) and because this is a
-- SECURITY DEFINER function reading with elevated rights — the same audited-projection shape
-- as `api_get_patient_record` (…0027), just for the (non-PHI) consent-list surface.
--
-- Depends on: migration 020 (public.patients — card_token column), migration 024
-- (public.consents — the table this reads), migration 027 (public.api_resolve_card_token —
-- the resolver the regenerate acceptance-criterion asserts against), migration 010
-- (public.profiles — provider display-name join target). Portable standard SQL (D-02):
-- idempotent (CREATE OR REPLACE); no secrets.

-- ── api_regenerate_card_token ────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_regenerate_card_token()
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid       uuid;
  v_new_token text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Fresh high-entropy opaque token (matches the patients.card_token DEFAULT expression,
  -- migration …0020) — collision is astronomically unlikely (24 random bytes), and the
  -- column's own UNIQUE constraint is the final backstop.
  v_new_token := encode(extensions.gen_random_bytes(24), 'base64');

  UPDATE public.patients
  SET card_token = v_new_token,
      updated_at = now()
  WHERE user_id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  RETURN v_new_token;
END;
$$;

REVOKE ALL ON FUNCTION public.api_regenerate_card_token() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_regenerate_card_token() TO authenticated;

-- ── api_list_my_consents ─────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_list_my_consents()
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

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'id',                  c.id,
             'grantee_type',        c.grantee_type,
             -- Minimal grantee LABEL only (Review M) — never the grantee's contact/PHI.
             'grantee_label',       CASE
                                      WHEN c.grantee_type = 'provider'
                                        THEN (SELECT pr.display_name FROM public.profiles pr
                                              WHERE pr.id = c.grantee_user_id)
                                      WHEN c.grantee_type = 'facility'
                                        THEN (SELECT f.name FROM public.facilities f
                                              WHERE f.id = c.grantee_facility_id)
                                      ELSE NULL
                                    END,
             'scope',               c.scope,
             'category',            c.category,
             'status',              c.status,
             'expires_at',          c.expires_at,
             'is_provider_request', (c.status = 'proposed'),
             'created_at',          c.created_at
           )
           ORDER BY c.created_at DESC
         ), '[]'::jsonb)
  INTO v_out
  FROM public.consents c
  WHERE EXISTS (
    SELECT 1 FROM public.patients p
    WHERE p.id = c.patient_id AND p.user_id = v_uid
  );

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_my_consents() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_my_consents() TO authenticated;
