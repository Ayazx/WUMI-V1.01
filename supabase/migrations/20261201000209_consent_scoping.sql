-- 20261201000209_consent_scoping.sql
--
-- Granular consent scoping: read_only vs read_write, validated expiry, stamped revocation.
--
-- ── What was true before this migration ─────────────────────────────────────────────────────
-- A consent row (…0024) carried WHO (provider/facility), WHAT (whole / one category) and UNTIL
-- (expires_at), but not HOW MUCH. authz.has_patient_access() answered every caller the same way,
-- and six write RPCs plus the encounter-family RLS write policies asked that same question — so a
-- grant the patient thought of as "let this clinic see my labs" also let that clinic ADD to the
-- record. Nothing recorded when, or by whom, a grant was withdrawn.
--
-- ── What this migration adds ────────────────────────────────────────────────────────────────
--   1. consents.access_level ('read_only' | 'read_write') + revoked_at / revoked_by /
--      revocation_reason. Existing rows — and any row written by the legacy api_grant_consent —
--      are 'read_write', because that is the reach they ALREADY had; narrowing them silently in a
--      migration would break in-flight care. Every NEW scoped grant must name its level.
--   2. authz.has_patient_write_access(): has_patient_access() minus one case — a caller whose ONLY
--      basis is a read_only consent. Treating relationship, read_write consent, break-glass, proxy
--      and the patient themselves are unchanged.
--   3. The write paths that asked has_patient_access() now ask has_patient_write_access().
--   4. api_grant_scoped_consent / api_update_consent_scope / api_revoke_all_consents.
--   5. A BEFORE UPDATE trigger stamps revoked_at / revoked_by on EVERY path that withdraws a
--      grant, including the pre-existing api_revoke_consent, so no revoke is unattributed.
--
-- ── Immediacy (CONSENT-02) is unchanged ─────────────────────────────────────────────────────
-- Every resolver here reads public.consents LIVE. There is no cached claim, so a revoke, a
-- narrowing to read_only, or an expiry takes effect on the very next statement.
--
-- Depends on: …0024 (consents), …0025/…0038/…0065 (has_patient_access + helpers), …0026
-- (api_grant_consent). Idempotent where the statement allows it; no secrets.

-- ── 1. columns ──────────────────────────────────────────────────────────────────────────────
ALTER TABLE public.consents
  ADD COLUMN IF NOT EXISTS access_level      text NOT NULL DEFAULT 'read_write',
  ADD COLUMN IF NOT EXISTS revoked_at        timestamptz,
  ADD COLUMN IF NOT EXISTS revoked_by        uuid,
  ADD COLUMN IF NOT EXISTS revocation_reason text;

ALTER TABLE public.consents DROP CONSTRAINT IF EXISTS consents_access_level_check;
ALTER TABLE public.consents
  ADD CONSTRAINT consents_access_level_check CHECK (access_level IN ('read_only', 'read_write'));

COMMENT ON COLUMN public.consents.access_level IS
  'read_only = the grantee may view; read_write = the grantee may also add to the record. '
  'Rows that pre-date …0209 are read_write because that was their effective reach.';

-- ── 2. revocation stamp ─────────────────────────────────────────────────────────────────────
-- One trigger rather than a line in each RPC: a revoke that forgets to stamp is a revoke nobody
-- can attribute, and there are already two writers of status (…0026 and …0043).
CREATE OR REPLACE FUNCTION authz.consents_stamp_revocation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF OLD.status IN ('active', 'proposed')
     AND NEW.status IN ('inactive', 'rejected', 'entered-in-error') THEN
    NEW.revoked_at := COALESCE(NEW.revoked_at, now());
    NEW.revoked_by := COALESCE(NEW.revoked_by, (SELECT auth.uid()));
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION authz.consents_stamp_revocation() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS consents_stamp_revocation ON public.consents;
CREATE TRIGGER consents_stamp_revocation
  BEFORE UPDATE OF status ON public.consents
  FOR EACH ROW EXECUTE FUNCTION authz.consents_stamp_revocation();

-- ── 3. resolvers ────────────────────────────────────────────────────────────────────────────
-- The two non-consent bases has_patient_access() evaluates inline (…0065 branches 2 and 3), named
-- so the write resolver below and the longitudinal timeline (…0214) share one definition each.
CREATE OR REPLACE FUNCTION authz.has_treating_relationship(p_patient_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.encounters e
    WHERE e.patient_id = p_patient_id
      AND e.status = 'in-progress'
      AND (SELECT authz.has_facility_access(e.organization_id))
  );
$$;

CREATE OR REPLACE FUNCTION authz.has_live_break_glass(p_patient_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.break_glass_grants b
    WHERE b.patient_id = p_patient_id
      AND b.actor_user_id = (SELECT auth.uid())
      AND b.expires_at > now()
  );
$$;

-- has_category_consent (…0065) with the level made explicit. NULL p_level = any level.
CREATE OR REPLACE FUNCTION authz.has_consent_at_level(
  p_patient_id uuid,
  p_category   text,
  p_level      text
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT (SELECT auth.uid()) IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.consents c
    WHERE c.patient_id = p_patient_id
      AND c.status = 'active'
      AND (c.expires_at IS NULL OR c.expires_at > now())
      AND (c.scope = 'whole' OR c.category = p_category)
      AND (p_level IS NULL OR c.access_level = p_level)
      AND (
        (c.grantee_type = 'provider' AND c.grantee_user_id = (SELECT auth.uid()))
        OR (c.grantee_type = 'facility' AND (SELECT authz.has_facility_access(c.grantee_facility_id)))
      )
  );
$$;

-- The write resolver. Deliberately expressed as "read access, minus the one read-only case", so a
-- future branch added to has_patient_access() is inherited here rather than forgotten.
CREATE OR REPLACE FUNCTION authz.has_patient_write_access(
  p_patient_id uuid,
  p_category   text DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT (SELECT authz.has_patient_access(p_patient_id, p_category)) THEN
    RETURN false;
  END IF;

  -- A read_write grant covering this category settles it.
  IF (SELECT authz.has_consent_at_level(p_patient_id, p_category, 'read_write')) THEN
    RETURN true;
  END IF;

  -- No consent in play at all: access came from a basis consent levels do not govern.
  IF NOT (SELECT authz.has_consent_at_level(p_patient_id, p_category, NULL)) THEN
    RETURN true;
  END IF;

  -- Only a read_only consent matches. The caller may still write if an independent basis exists.
  RETURN (SELECT authz.is_patient_self(p_patient_id))
      OR (SELECT authz.is_patient_proxy(p_patient_id))
      OR (SELECT authz.has_treating_relationship(p_patient_id))
      OR (SELECT authz.has_live_break_glass(p_patient_id));
END;
$$;

REVOKE ALL ON FUNCTION authz.has_treating_relationship(uuid)        FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION authz.has_live_break_glass(uuid)             FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION authz.has_consent_at_level(uuid, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION authz.has_patient_write_access(uuid, text)   FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.has_treating_relationship(uuid)        TO authenticated;
GRANT EXECUTE ON FUNCTION authz.has_live_break_glass(uuid)             TO authenticated;
GRANT EXECUTE ON FUNCTION authz.has_consent_at_level(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION authz.has_patient_write_access(uuid, text)   TO authenticated;

-- ── 4. point the write paths at the write resolver ──────────────────────────────────────────
-- Each of these functions and policies gates a WRITE on authz.has_patient_access(). They are
-- re-pointed in place from the catalog rather than re-declared: copying six long bodies here would
-- fork them from their owning migrations, and this codebase has already lost a rate-limit wrapper
-- to exactly that kind of CREATE OR REPLACE (see the note inside api_revoke_consent).
-- The block fails loudly if any target is missing or no longer asks the question it is expected to.
DO $patch$
DECLARE
  v_targets text[] := ARRAY[
    'api_create_medication_request',
    'api_create_service_request',
    'api_create_upload_target',
    'api_save_attachment',
    'api_retract_observation',
    'api_start_episode'
  ];
  v_name text;
  v_fn   record;
  v_def  text;
  v_seen int;
  v_pol  record;
BEGIN
  FOREACH v_name IN ARRAY v_targets LOOP
    v_seen := 0;
    FOR v_fn IN
      SELECT p.oid
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
      WHERE n.nspname = 'public' AND p.proname = v_name
    LOOP
      v_def := pg_get_functiondef(v_fn.oid);
      IF position('authz.has_patient_access(' IN v_def) = 0 THEN
        RAISE EXCEPTION 'consent_scoping: % no longer calls authz.has_patient_access', v_name;
      END IF;
      EXECUTE replace(v_def, 'authz.has_patient_access(', 'authz.has_patient_write_access(');
      v_seen := v_seen + 1;
    END LOOP;
    IF v_seen = 0 THEN
      RAISE EXCEPTION 'consent_scoping: write RPC % not found', v_name;
    END IF;
  END LOOP;

  FOR v_pol IN
    SELECT pol.tablename, pol.policyname, pol.cmd, pol.qual, pol.with_check
    FROM pg_policies pol
    WHERE pol.schemaname = 'public'
      AND pol.cmd IN ('INSERT', 'UPDATE', 'DELETE')
      AND (COALESCE(pol.qual, '') || COALESCE(pol.with_check, '')) LIKE '%authz.has_patient_access(%'
  LOOP
    EXECUTE format(
      'ALTER POLICY %I ON public.%I %s %s',
      v_pol.policyname,
      v_pol.tablename,
      CASE WHEN v_pol.qual IS NOT NULL
           THEN 'USING (' || replace(v_pol.qual, 'authz.has_patient_access(', 'authz.has_patient_write_access(') || ')'
           ELSE '' END,
      CASE WHEN v_pol.with_check IS NOT NULL
           THEN 'WITH CHECK (' || replace(v_pol.with_check, 'authz.has_patient_access(', 'authz.has_patient_write_access(') || ')'
           ELSE '' END
    );
  END LOOP;

  IF EXISTS (
    SELECT 1 FROM pg_policies pol
    WHERE pol.schemaname = 'public'
      AND pol.cmd IN ('INSERT', 'UPDATE', 'DELETE')
      AND (COALESCE(pol.qual, '') || COALESCE(pol.with_check, '')) LIKE '%authz.has_patient_access(%'
  ) THEN
    RAISE EXCEPTION 'consent_scoping: a write policy still gates on the read resolver';
  END IF;
END
$patch$;

-- ── 5. shared validation ────────────────────────────────────────────────────────────────────
-- One place decides what a well-formed scope is, used by both the grant and the update RPC.
CREATE OR REPLACE FUNCTION authz.assert_consent_scope(
  p_access_level text,
  p_scope        text,
  p_category     text,
  p_expires_at   timestamptz
)
RETURNS void
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
BEGIN
  IF p_access_level IS NULL OR p_access_level NOT IN ('read_only', 'read_write') THEN
    RAISE EXCEPTION 'invalid_access_level' USING ERRCODE = 'P0001';
  END IF;
  IF p_scope IS NULL OR p_scope NOT IN ('whole', 'category') THEN
    RAISE EXCEPTION 'invalid_scope' USING ERRCODE = 'P0001';
  END IF;
  IF (p_scope = 'category') <> (p_category IS NOT NULL)
     OR (p_category IS NOT NULL
         AND p_category NOT IN ('labs', 'prescriptions', 'encounters', 'imaging')) THEN
    RAISE EXCEPTION 'invalid_category' USING ERRCODE = 'P0001';
  END IF;
  -- A grant that is already expired is a grant of nothing; refuse it rather than store it.
  IF p_expires_at IS NOT NULL AND p_expires_at <= now() THEN
    RAISE EXCEPTION 'invalid_expiry' USING ERRCODE = 'P0001';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION authz.assert_consent_scope(text, text, text, timestamptz) FROM PUBLIC, anon, authenticated;

-- ── 6. api_grant_scoped_consent ─────────────────────────────────────────────────────────────
-- Delegates the row write to api_grant_consent (…0026): the idempotent upsert and the patient
-- version bump live there and are not repeated. This function adds what that one never had —
-- a mandatory access level and a grantee/scope/expiry that are actually validated.
CREATE OR REPLACE FUNCTION public.api_grant_scoped_consent(
  p_patient_id          uuid,
  p_grantee_type        text,
  p_access_level        text,
  p_grantee_user_id     uuid        DEFAULT NULL,
  p_grantee_facility_id uuid        DEFAULT NULL,
  p_scope               text        DEFAULT 'whole',
  p_category            text        DEFAULT NULL,
  p_expires_at          timestamptz DEFAULT NULL
)
RETURNS jsonb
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

  -- Ownership before validation, so a non-owner learns nothing about what a valid call looks like.
  IF NOT EXISTS (
    SELECT 1 FROM public.patients p WHERE p.id = p_patient_id AND p.user_id = v_uid
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.assert_consent_scope(p_access_level, p_scope, p_category, p_expires_at);

  -- Exactly one grantee, of the declared kind, and it must exist.
  IF p_grantee_type = 'provider' THEN
    IF p_grantee_user_id IS NULL OR p_grantee_facility_id IS NOT NULL
       OR p_grantee_user_id = v_uid
       OR NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = p_grantee_user_id) THEN
      RAISE EXCEPTION 'invalid_grantee' USING ERRCODE = 'P0001';
    END IF;
  ELSIF p_grantee_type = 'facility' THEN
    IF p_grantee_facility_id IS NULL OR p_grantee_user_id IS NOT NULL
       OR NOT EXISTS (
         SELECT 1 FROM public.facilities f
         WHERE f.id = p_grantee_facility_id AND f.status = 'active') THEN
      RAISE EXCEPTION 'invalid_grantee' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    RAISE EXCEPTION 'invalid_grantee_type' USING ERRCODE = 'P0001';
  END IF;

  v_id := public.api_grant_consent(
    p_patient_id          := p_patient_id,
    p_grantee_type        := p_grantee_type,
    p_grantee_user_id     := p_grantee_user_id,
    p_grantee_facility_id := p_grantee_facility_id,
    p_scope               := p_scope,
    p_category            := p_category,
    p_expires_at          := p_expires_at
  );

  UPDATE public.consents SET access_level = p_access_level WHERE id = v_id;

  RETURN jsonb_build_object(
    'consent_id',   v_id,
    'access_level', p_access_level,
    'scope',        p_scope,
    'category',     p_category,
    'expires_at',   p_expires_at,
    'status',       'active'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_grant_scoped_consent(uuid, text, text, uuid, uuid, text, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_grant_scoped_consent(uuid, text, text, uuid, uuid, text, text, timestamptz) TO authenticated;

-- ── 7. api_update_consent_scope ─────────────────────────────────────────────────────────────
-- Narrow or widen an ACTIVE grant, or move/clear its expiry, without revoking and re-granting.
-- p_clear_expiry exists because NULL already means "leave the expiry alone".
CREATE OR REPLACE FUNCTION public.api_update_consent_scope(
  p_consent_id   uuid,
  p_access_level text        DEFAULT NULL,
  p_expires_at   timestamptz DEFAULT NULL,
  p_clear_expiry boolean     DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_row public.consents;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT c.* INTO v_row
  FROM public.consents c
  JOIN public.patients p ON p.id = c.patient_id AND p.user_id = v_uid
  WHERE c.id = p_consent_id
  FOR UPDATE OF c;

  -- Missing, someone else's, and no-longer-active all answer the same way (0-leak).
  IF v_row.id IS NULL OR v_row.status <> 'active' THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_access_level IS NULL AND p_expires_at IS NULL AND NOT COALESCE(p_clear_expiry, false) THEN
    RAISE EXCEPTION 'nothing_to_update' USING ERRCODE = 'P0001';
  END IF;
  IF p_expires_at IS NOT NULL AND COALESCE(p_clear_expiry, false) THEN
    RAISE EXCEPTION 'invalid_expiry' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.assert_consent_scope(
    COALESCE(p_access_level, v_row.access_level), v_row.scope, v_row.category, p_expires_at);

  UPDATE public.consents c
     SET access_level = COALESCE(p_access_level, c.access_level),
         expires_at   = CASE WHEN COALESCE(p_clear_expiry, false) THEN NULL
                             ELSE COALESCE(p_expires_at, c.expires_at) END
   WHERE c.id = p_consent_id
  RETURNING c.* INTO v_row;

  UPDATE public.patients SET updated_at = now() WHERE id = v_row.patient_id;

  RETURN jsonb_build_object(
    'consent_id',   v_row.id,
    'access_level', v_row.access_level,
    'scope',        v_row.scope,
    'category',     v_row.category,
    'expires_at',   v_row.expires_at,
    'status',       v_row.status
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_update_consent_scope(uuid, text, timestamptz, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_update_consent_scope(uuid, text, timestamptz, boolean) TO authenticated;

-- ── 8. api_revoke_all_consents ──────────────────────────────────────────────────────────────
-- The "stop sharing now" control: every active grant on the caller's own record is withdrawn in one
-- statement, and every pending request is rejected. Single revokes stay on api_revoke_consent.
CREATE OR REPLACE FUNCTION public.api_revoke_all_consents(
  p_patient_id uuid,
  p_reason     text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid;
  v_revoked  int;
  v_rejected int;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.patients p WHERE p.id = p_patient_id AND p.user_id = v_uid
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.consents c
     SET status = 'inactive',
         revocation_reason = NULLIF(btrim(COALESCE(p_reason, '')), '')
   WHERE c.patient_id = p_patient_id AND c.status = 'active';
  GET DIAGNOSTICS v_revoked = ROW_COUNT;

  UPDATE public.consents c
     SET status = 'rejected',
         revocation_reason = NULLIF(btrim(COALESCE(p_reason, '')), '')
   WHERE c.patient_id = p_patient_id AND c.status = 'proposed';
  GET DIAGNOSTICS v_rejected = ROW_COUNT;

  UPDATE public.patients SET updated_at = now() WHERE id = p_patient_id;

  RETURN jsonb_build_object(
    'revoked',           v_revoked,
    'requests_rejected', v_rejected,
    'revoked_at',        now()
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_revoke_all_consents(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_revoke_all_consents(uuid, text) TO authenticated;
