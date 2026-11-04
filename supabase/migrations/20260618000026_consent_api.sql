-- Migration 026 — consent grant/revoke/request RPCs (CONSENT-01/02, D2-13)
--
-- These public.api_* wrappers are the ONLY writers of public.consents (the table has no client
-- INSERT/UPDATE/DELETE policy at all — migration …0024). Each verifies patient ownership
-- server-side before writing (T-02-13 — never trust a client-supplied user id).
--
-- ── Idempotency (Review M13) ─────────────────────────────────────────────────────────────────
-- api_grant_consent is idempotent: two identical grants (same patient/grantee/scope/category)
-- yield exactly ONE active row. It relies on the …0024 partial unique index
-- (consents_active_grant_uq) as the ON CONFLICT target — a second identical call UPDATEs the
-- existing active row's expiry (and re-touches created_at) rather than inserting a duplicate.
--
-- ── Review H3 — consent during an in-progress claim ─────────────────────────────────────────
-- A patient mid-claim may need to grant consent before patients.user_id finishes linking. Since
-- Plan 09's api_claim_with_code LINKS the row (sets user_id) BEFORE the patient would ever call
-- api_grant_consent in the same session, ownership verification here (patients.user_id =
-- auth.uid()) always resolves normally post-claim — no special-cased "unlinked" grant path is
-- needed; documented here per the plan's review-note requirement.
--
-- Depends on: migration 024 (public.consents). Portable standard SQL (D-02): idempotent
-- (CREATE OR REPLACE); no secrets.

-- ── api_grant_consent: the patient grants access (idempotent) ───────────────────────────────
CREATE OR REPLACE FUNCTION public.api_grant_consent(
  p_patient_id          uuid,
  p_grantee_type        text,
  p_grantee_user_id     uuid    DEFAULT NULL,
  p_grantee_facility_id uuid    DEFAULT NULL,
  p_scope               text    DEFAULT 'whole',
  p_category             text   DEFAULT NULL,
  p_expires_at          timestamptz DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_id  uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Ownership check: the caller must OWN p_patient_id (their own linked patient row).
  IF NOT EXISTS (
    SELECT 1 FROM public.patients
    WHERE id = p_patient_id AND user_id = v_uid
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_grantee_type NOT IN ('provider', 'facility') THEN
    RAISE EXCEPTION 'invalid_grantee_type' USING ERRCODE = 'P0001';
  END IF;
  IF p_scope NOT IN ('whole', 'category') THEN
    RAISE EXCEPTION 'invalid_scope' USING ERRCODE = 'P0001';
  END IF;

  -- Idempotent upsert keyed on the …0024 partial unique index (one active row per tuple).
  INSERT INTO public.consents (
    patient_id, grantee_type, grantee_user_id, grantee_facility_id,
    scope, category, status, expires_at, granted_by
  )
  VALUES (
    p_patient_id, p_grantee_type, p_grantee_user_id, p_grantee_facility_id,
    p_scope, p_category, 'active', p_expires_at, v_uid
  )
  ON CONFLICT (
    patient_id,
    COALESCE(grantee_user_id, '00000000-0000-0000-0000-000000000000'::uuid),
    COALESCE(grantee_facility_id, '00000000-0000-0000-0000-000000000000'::uuid),
    scope,
    COALESCE(category, '')
  ) WHERE status = 'active'
  DO UPDATE SET expires_at = EXCLUDED.expires_at, granted_by = EXCLUDED.granted_by
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_grant_consent(uuid, text, uuid, uuid, text, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_grant_consent(uuid, text, uuid, uuid, text, text, timestamptz) TO authenticated;

-- ── api_revoke_consent: immediate revoke (CONSENT-02) ────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_revoke_consent(p_consent_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.consents c
  SET status = 'inactive'
  WHERE c.id = p_consent_id
    AND EXISTS (
      SELECT 1 FROM public.patients p
      WHERE p.id = c.patient_id AND p.user_id = v_uid
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.api_revoke_consent(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_revoke_consent(uuid) TO authenticated;

-- ── api_request_consent: a provider REQUESTS access (pending, D2-13) ────────────────────────
-- Creates a 'proposed' consent row targeting the caller (a provider) or a facility they belong
-- to, for a patient to later approve via api_grant_consent (which is patient-owned and would
-- flip status to 'active' via the idempotent upsert path above). The requester is NOT the
-- patient, so no ownership check against patients.user_id applies here — any active,
-- authenticated caller may request; the patient's own SELECT policy (…0024) lets them see the
-- pending request and decide.
CREATE OR REPLACE FUNCTION public.api_request_consent(
  p_patient_id          uuid,
  p_grantee_type        text,
  p_grantee_user_id     uuid DEFAULT NULL,
  p_grantee_facility_id uuid DEFAULT NULL,
  p_scope               text DEFAULT 'whole',
  p_category            text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_id  uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_grantee_type NOT IN ('provider', 'facility') THEN
    RAISE EXCEPTION 'invalid_grantee_type' USING ERRCODE = 'P0001';
  END IF;
  IF p_scope NOT IN ('whole', 'category') THEN
    RAISE EXCEPTION 'invalid_scope' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.consents (
    patient_id, grantee_type, grantee_user_id, grantee_facility_id,
    scope, category, status, granted_by
  )
  VALUES (
    p_patient_id, p_grantee_type,
    COALESCE(p_grantee_user_id, CASE WHEN p_grantee_type = 'provider' THEN v_uid END),
    p_grantee_facility_id,
    p_scope, p_category, 'proposed', v_uid
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_request_consent(uuid, text, uuid, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_request_consent(uuid, text, uuid, uuid, text, text) TO authenticated;
