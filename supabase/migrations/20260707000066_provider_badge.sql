-- Migration 066 — the provider-badge surface (DF-45 / D4-06, Plan 04-10).
--
-- Folds the DF-45 "patient scans a provider's badge" grantee-selection mechanism into the
-- EXISTING Phase-2 consent-grant flow. A provider shows an opaque badge-token QR; a patient
-- scans it, the token resolves to the provider's minimal identity, and the patient grants a
-- consent-grantee relationship through the SAME api_grant_consent RPC (…0026) — this migration
-- adds NO new grant path (T-04-37).
--
-- Deliberately high-numbered (…066 > the current …059) so it applies LAST in timestamp order and
-- stays INDEPENDENT of the encounter/orders/rx migrations that land in later Phase-4 waves — it
-- depends ONLY on Phase-1/2/3 schema (+ …057–059): public.practitioners (…029), public.profiles
-- (…010), authz.user_coarse_roles (…003), public.facilities (…019), public.facility_memberships,
-- authz.is_active (…008), authz.audit_row (…018, the practitioners trigger), and pgcrypto
-- (extensions.gen_random_bytes). No dependency on encounters/orders/prescriptions.
--
-- ── (0) practitioners.badge_token — the NAMED home column (Review LOW) ───────────────────────
-- The badge token is an OPAQUE, stable, rotatable identifier carrying NO PHI — the exact
-- patients.card_token idiom (…0020), just on the STAFF-side FHIR Practitioner row. Giving it a
-- named column (rather than stuffing it into fhir_extensions) gives the table a real home for it
-- and lets the UNIQUE index be the collision backstop. NULLable: it is minted on first issue by
-- api_get_my_provider_badge (like card_token's DEFAULT), and a unique index over a nullable column
-- still permits many NULLs.
--
-- ── (1) api_get_my_provider_badge — issue/derive the caller's own badge (T-04-36) ────────────
-- Returns the OPAQUE badge token + the caller's minimal identity (name/role/facility — never PHI)
-- for the boarding-pass card. Gated to an ACTIVE clinical provider (the exact …0045 grantee set:
-- doctor/nurse/pharmacist/lab_technician/lab_admin) — a patient/admin/pending user has no badge.
-- Because public.practitioners is otherwise provisioned only by Phase-8 staff onboarding, this RPC
-- UPSERT-CREATES the caller's OWN practitioner self-row on first call (the …0039 upsert-create-
-- own-row idiom — never someone else's row) and mints the token then (like card_token's DEFAULT).
--
-- ── (2) api_regenerate_provider_badge_token — rotation + rate limit (T-04-52, Review LOW) ─
-- Rotates the caller's badge_token (mirrors api_regenerate_card_token, …0040): the OLD token stops
-- resolving the instant this commits. Low PHI risk (an opaque identifier) but hardened with a
-- 10-rotations / rolling-hour / caller rate limit (the …0045 atomic ON CONFLICT counter — no
-- count-then-insert TOCTOU) so a copied/compromised token can be retired without enabling abuse.
--
-- ── (3) api_resolve_provider_badge — the patient-side grantee resolver (T-04-38) ─────────────
-- Resolves a scanned badge token → the provider's minimal identity (name/role/facility +
-- grantee_user_id, mirroring api_search_consent_grantees's minimal-label projection) so the
-- patient-side confirm ("Share your record with Dr X?") can then call the STANDARD
-- api_grant_consent with that grantee_user_id. Discloses ONLY what the …0045 directory already
-- discloses (active clinical roles): a patient account is never resolvable, and a suspended/
-- pending provider's — or a rotated — token resolves to nothing (found=false, never PHI).
--
-- Portable standard SQL (D-02): idempotent (IF NOT EXISTS / CREATE OR REPLACE); no secrets. All
-- three RPCs are plpgsql SECURITY DEFINER SET search_path='' with the REVOKE-FROM-PUBLIC,anon +
-- GRANT-TO-authenticated footer and every auth.uid() wrapped (SELECT auth.uid()) (initPlan).

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (0) practitioners.badge_token — named, opaque, rotatable home column (mirror patients.card_token)
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.practitioners
  ADD COLUMN IF NOT EXISTS badge_token text;

-- UNIQUE over a nullable column (many NULLs allowed until a badge is issued) — the collision
-- backstop for the 24-random-byte token (astronomically unlikely to collide).
CREATE UNIQUE INDEX IF NOT EXISTS practitioners_badge_token_key
  ON public.practitioners (badge_token);

-- ── authz.provider_badge_rotation_rate_limit — per-caller rolling-window counter (T-04-52) ──
-- Rate-limit bookkeeping, not PHI/clinical data — no audit trigger (same stance as
-- authz.grantee_search_rate_limit, …0045). Written ONLY by the DEFINER RPC below; clients have no
-- path to it (authz is not PostgREST-exposed + explicit REVOKE).
CREATE TABLE IF NOT EXISTS authz.provider_badge_rotation_rate_limit (
  user_id      uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  window_start timestamptz NOT NULL DEFAULT now(),
  call_count   integer NOT NULL DEFAULT 0
);

REVOKE ALL ON authz.provider_badge_rotation_rate_limit FROM anon, authenticated;

-- ── authz.provider_badge_identity — the shared minimal-identity projection (no PHI) ──────────
-- The single projection both api_get_my_provider_badge and api_resolve_provider_badge use, so the
-- badge NEVER discloses anything beyond what the …0045 directory already does: display name +
-- raw role token (client localizes) + the active facility name. NEVER email/phone/CNIC/PHI.
-- authz-schema helper (not PostgREST-exposed, REVOKEd from every client) called only by the
-- DEFINER RPCs below.
CREATE OR REPLACE FUNCTION authz.provider_badge_identity(p_uid uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_out jsonb;
BEGIN
  SELECT jsonb_build_object(
           'label', pr.display_name,
           'role',  ucr.role,
           -- The caller's active facility (primary; a global NULL-facility membership yields no
           -- specific facility name — that is fine, it is an optional field). Never a second row.
           'facility_name', (
             SELECT f.name
             FROM public.facility_memberships fm
             JOIN public.facilities f ON f.id = fm.facility_id
             WHERE fm.user_id = p_uid AND f.status = 'active'
             ORDER BY f.name
             LIMIT 1
           )
         )
  INTO v_out
  FROM public.profiles pr
  JOIN authz.user_coarse_roles ucr ON ucr.user_id = pr.id
  WHERE pr.id = p_uid;

  RETURN COALESCE(v_out, '{}'::jsonb);
END;
$$;

REVOKE ALL ON FUNCTION authz.provider_badge_identity(uuid) FROM PUBLIC, anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_get_my_provider_badge — issue/derive the caller's OWN opaque badge + identity
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_my_provider_badge()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid   uuid;
  v_role  text;
  v_pr_id uuid;
  v_token text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Clinical-provider gate: only an ACTIVE clinical staff member (the exact …0045 grantee set)
  -- has a badge — a patient/admin/pending user does not. is_active closes the suspended-provider
  -- gap (a suspended user could keep a coarse-role row otherwise).
  SELECT ucr.role INTO v_role
  FROM authz.user_coarse_roles ucr
  WHERE ucr.user_id = v_uid
    AND ucr.status = 'active'
    AND ucr.role IN ('doctor', 'nurse', 'pharmacist', 'lab_technician', 'lab_admin')
  LIMIT 1;

  IF v_role IS NULL OR NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve (or upsert-create) the caller's OWN practitioner self-row — the badge_token lives on
  -- practitioners (the named home). Mint the opaque token on first issue (like card_token's
  -- DEFAULT). Never touches another practitioner's row.
  SELECT pr.id, pr.badge_token INTO v_pr_id, v_token
  FROM public.practitioners pr
  WHERE pr.user_id = v_uid;

  IF v_pr_id IS NULL THEN
    v_token := encode(extensions.gen_random_bytes(24), 'base64');
    INSERT INTO public.practitioners (user_id, badge_token)
    VALUES (v_uid, v_token);
  ELSIF v_token IS NULL THEN
    v_token := encode(extensions.gen_random_bytes(24), 'base64');
    UPDATE public.practitioners
    SET badge_token = v_token, updated_at = now()
    WHERE id = v_pr_id;
  END IF;

  RETURN jsonb_build_object('badge_token', v_token)
         || authz.provider_badge_identity(v_uid);
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_my_provider_badge() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_provider_badge() TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_regenerate_provider_badge_token — rotate the caller's badge (rate-limited)
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_regenerate_provider_badge_token()
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid       uuid;
  v_role      text;
  v_calls     integer;
  v_new_token text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Same clinical-provider gate as issue.
  SELECT ucr.role INTO v_role
  FROM authz.user_coarse_roles ucr
  WHERE ucr.user_id = v_uid
    AND ucr.status = 'active'
    AND ucr.role IN ('doctor', 'nurse', 'pharmacist', 'lab_technician', 'lab_admin')
  LIMIT 1;

  IF v_role IS NULL OR NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ── Rate limit BEFORE the rotation, so a rejected call still consumes budget: 10 rotations /
  -- rolling hour / caller. Atomic under concurrency (ON CONFLICT on the PK, the …0045
  -- grantee_search_rate_limit pattern — no count-then-insert TOCTOU). ─────────────────────────
  INSERT INTO authz.provider_badge_rotation_rate_limit AS rl (user_id, window_start, call_count)
  VALUES (v_uid, now(), 1)
  ON CONFLICT (user_id) DO UPDATE
  SET window_start = CASE WHEN now() - rl.window_start > interval '1 hour'
                          THEN now() ELSE rl.window_start END,
      call_count   = CASE WHEN now() - rl.window_start > interval '1 hour'
                          THEN 1 ELSE rl.call_count + 1 END
  RETURNING call_count INTO v_calls;

  IF v_calls > 10 THEN
    RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001';
  END IF;

  -- Rotate (or create-and-set) the caller's badge_token. The OLD token stops resolving the
  -- instant this commits (api_resolve_provider_badge then finds no matching row).
  v_new_token := encode(extensions.gen_random_bytes(24), 'base64');
  INSERT INTO public.practitioners (user_id, badge_token)
  VALUES (v_uid, v_new_token)
  ON CONFLICT (user_id) DO UPDATE
  SET badge_token = EXCLUDED.badge_token, updated_at = now();

  RETURN v_new_token;
END;
$$;

REVOKE ALL ON FUNCTION public.api_regenerate_provider_badge_token() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_regenerate_provider_badge_token() TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.api_resolve_provider_badge — patient-side: token → provider grantee identity
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_resolve_provider_badge(p_token text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_provider_uid uuid;
  v_identity     jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- An empty/unknown/rotated token resolves to nothing — never an error the UI must special-case.
  IF p_token IS NULL OR length(trim(p_token)) = 0 THEN
    RETURN jsonb_build_object('found', false);
  END IF;

  SELECT pr.user_id INTO v_provider_uid
  FROM public.practitioners pr
  WHERE pr.badge_token = p_token
  LIMIT 1;

  IF v_provider_uid IS NULL THEN
    RETURN jsonb_build_object('found', false);
  END IF;

  -- The owner must be an ACTIVE clinical provider (T-04-38): a patient account is never
  -- resolvable (no badge exists for one), and a suspended/pending provider's badge stops
  -- resolving — discloses only what the …0045 directory already does.
  IF NOT EXISTS (
    SELECT 1 FROM authz.user_coarse_roles ucr
    WHERE ucr.user_id = v_provider_uid
      AND ucr.status = 'active'
      AND ucr.role IN ('doctor', 'nurse', 'pharmacist', 'lab_technician', 'lab_admin')
  ) THEN
    RETURN jsonb_build_object('found', false);
  END IF;

  v_identity := authz.provider_badge_identity(v_provider_uid);

  RETURN jsonb_build_object(
    'found',           true,
    'grantee_user_id', v_provider_uid,
    'label',           v_identity ->> 'label',
    'role',            v_identity ->> 'role',
    'facility_name',   v_identity ->> 'facility_name'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_resolve_provider_badge(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_resolve_provider_badge(text) TO authenticated;
