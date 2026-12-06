-- ── wave-13 prelude v1 (frozen in WAVE13-CONTRACTS.md §2; do not edit in a track) ──
CREATE TABLE IF NOT EXISTS authz.feature_flags (
  id          uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  key         text PRIMARY KEY CHECK (key ~ '^[a-z][a-z0-9_]{2,62}$'),
  enabled     boolean NOT NULL DEFAULT false,
  description text NOT NULL CHECK (length(btrim(description)) BETWEEN 5 AND 300),
  updated_by  uuid REFERENCES auth.users(id),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE authz.feature_flags ADD COLUMN IF NOT EXISTS id uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE;
ALTER TABLE authz.feature_flags ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.feature_flags FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.feature_flags FROM PUBLIC, anon, authenticated;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'feature_flags_audit') THEN
    CREATE TRIGGER feature_flags_audit AFTER INSERT OR UPDATE OR DELETE ON authz.feature_flags
      FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
  END IF;
END $$;

CREATE OR REPLACE FUNCTION authz.feature_enabled(p_key text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT COALESCE((SELECT f.enabled FROM authz.feature_flags f WHERE f.key = p_key), false);
$$;
REVOKE ALL ON FUNCTION authz.feature_enabled(text) FROM PUBLIC, anon, authenticated;

-- Rate limit usable by anon callers (authz.rate_limit raises not_authenticated when auth.uid() is NULL).
CREATE TABLE IF NOT EXISTS authz.public_rate_limit_counters (
  actor_key     text NOT NULL,           -- 'uid:<uuid>' or 'anon:<sha256 hex of client key>' or 'anon:*'
  bucket        text NOT NULL,
  window_start  timestamptz NOT NULL,
  attempt_count integer NOT NULL DEFAULT 0,
  PRIMARY KEY (actor_key, bucket, window_start)
);
ALTER TABLE authz.public_rate_limit_counters ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.public_rate_limit_counters FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.public_rate_limit_counters FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.rate_limit_public(
  p_bucket text, p_client_key text, p_limit integer, p_window_seconds integer, p_anon_global_limit integer
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_window timestamptz := to_timestamp(floor(extract(epoch FROM now()) / p_window_seconds) * p_window_seconds);
  v_key text;
  v_count integer;
BEGIN
  IF v_uid IS NOT NULL THEN
    v_key := 'uid:' || v_uid::text;
  ELSE
    -- shortcut: the client key is caller-supplied (the Next.js server passes a hashed IP); a caller who rotates it
    -- is still bounded by the anon-global ceiling below. Upgrade to an edge limiter if abuse appears.
    v_key := 'anon:' || encode(extensions.digest(COALESCE(NULLIF(btrim(p_client_key), ''), 'none'), 'sha256'), 'hex');
    INSERT INTO authz.public_rate_limit_counters AS c (actor_key, bucket, window_start, attempt_count)
    VALUES ('anon:*', p_bucket, v_window, 1)
    ON CONFLICT (actor_key, bucket, window_start) DO UPDATE SET attempt_count = c.attempt_count + 1
    RETURNING attempt_count INTO v_count;
    IF v_count > p_anon_global_limit THEN RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001'; END IF;
  END IF;
  INSERT INTO authz.public_rate_limit_counters AS c (actor_key, bucket, window_start, attempt_count)
  VALUES (v_key, p_bucket, v_window, 1)
  ON CONFLICT (actor_key, bucket, window_start) DO UPDATE SET attempt_count = c.attempt_count + 1
  RETURNING attempt_count INTO v_count;
  IF v_count > p_limit THEN RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION authz.rate_limit_public(text, text, integer, integer, integer) FROM PUBLIC, anon, authenticated;
-- ── end wave-13 prelude v1 ──

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- Wave 13 · Track 8 — audit P0 remediation (T8-WORK-PACKAGES.md, WAVE13-CONTRACTS.md §3.8)
--
--   WP-3 (G-027) Operators see and switch the wave-13 feature flags. Super-admin on an aal2 session, a
--        reason on every change, an append-only change ledger (audited), unknown keys refused. Keys are
--        seeded only by migrations (each track seeds its own, §6); nothing here creates one.
--   WP-2 (G-026) api_change_membership_role keeps the account-level (coarse) role in step when the
--        membership it changes is the person's only staff role, so the staff list and the person's next
--        token show the role they now hold. Body otherwise unchanged from …0202.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- ── WP-3: change ledger ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS authz.feature_flag_changes (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  flag_key       text NOT NULL REFERENCES authz.feature_flags(key),
  enabled_before boolean NOT NULL,
  enabled_after  boolean NOT NULL,
  reason         text NOT NULL CHECK (length(btrim(reason)) BETWEEN 5 AND 500),
  changed_by     uuid NOT NULL REFERENCES auth.users(id),
  request_id     uuid NOT NULL,
  changed_at     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (changed_by, request_id)
);
CREATE INDEX IF NOT EXISTS feature_flag_changes_key_idx ON authz.feature_flag_changes (flag_key, changed_at DESC);
ALTER TABLE authz.feature_flag_changes ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.feature_flag_changes FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.feature_flag_changes FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS feature_flag_changes_audit ON authz.feature_flag_changes;
CREATE TRIGGER feature_flag_changes_audit AFTER INSERT OR UPDATE OR DELETE ON authz.feature_flag_changes
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- The ledger is history: it is never rewritten.
CREATE OR REPLACE FUNCTION authz.refuse_feature_flag_change_rewrite()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RAISE EXCEPTION 'append_only' USING ERRCODE = 'P0001';
END;
$$;
REVOKE ALL ON FUNCTION authz.refuse_feature_flag_change_rewrite() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS feature_flag_changes_append_only ON authz.feature_flag_changes;
CREATE TRIGGER feature_flag_changes_append_only BEFORE UPDATE OR DELETE ON authz.feature_flag_changes
  FOR EACH ROW EXECUTE FUNCTION authz.refuse_feature_flag_change_rewrite();

-- ── WP-3: guard (contract §3.8 codes: not_authorized, aal2_required) ───────────────────────────────
CREATE OR REPLACE FUNCTION authz.require_flag_operator()
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF authz.is_active(v_uid) IS NOT TRUE OR NOT EXISTS (
    SELECT 1 FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid AND fm.facility_id IS NULL AND fm.role = 'super_admin'
       AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF COALESCE(NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', '') <> 'aal2' THEN
    RAISE EXCEPTION 'aal2_required' USING ERRCODE = 'P0001';
  END IF;
  RETURN v_uid;
END;
$$;
REVOKE ALL ON FUNCTION authz.require_flag_operator() FROM PUBLIC, anon, authenticated;

-- ── WP-3: api_list_feature_flags ───────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_list_feature_flags()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_items jsonb;
BEGIN
  PERFORM authz.require_flag_operator();
  PERFORM authz.rate_limit('feature_flags_read', 600, 3600);

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'key',             f.key,
           'enabled',         f.enabled,
           'description',     f.description,
           'updated_at',      f.updated_at,
           'updated_by',      f.updated_by,
           'updated_by_name', COALESCE(NULLIF(btrim(pr.display_name), ''), au.email),
           'last_reason',     lc.reason
         ) ORDER BY f.key), '[]'::jsonb)
    INTO v_items
    FROM authz.feature_flags f
    LEFT JOIN auth.users au ON au.id = f.updated_by
    LEFT JOIN public.profiles pr ON pr.id = f.updated_by
    LEFT JOIN LATERAL (
      SELECT c.reason FROM authz.feature_flag_changes c
       WHERE c.flag_key = f.key ORDER BY c.changed_at DESC, c.id DESC LIMIT 1
    ) lc ON true;

  RETURN jsonb_build_object('items', v_items);
END;
$$;
REVOKE ALL ON FUNCTION public.api_list_feature_flags() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_feature_flags() TO authenticated;

-- ── WP-3: api_set_feature_flag ─────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_set_feature_flag(
  p_key text, p_enabled boolean, p_reason text, p_request_id uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid    uuid := authz.require_flag_operator();
  v_reason text := NULLIF(btrim(COALESCE(p_reason, '')), '');
  v_prior  authz.feature_flag_changes;
  v_flag   authz.feature_flags;
BEGIN
  PERFORM authz.rate_limit('feature_flags_write', 60, 3600);

  IF p_request_id IS NULL OR p_enabled IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  -- Idempotent replay: the same request returns what it did the first time and writes nothing.
  SELECT * INTO v_prior FROM authz.feature_flag_changes
   WHERE changed_by = v_uid AND request_id = p_request_id;
  IF FOUND THEN
    IF v_prior.flag_key IS DISTINCT FROM p_key OR v_prior.enabled_after IS DISTINCT FROM p_enabled THEN
      RAISE EXCEPTION 'idempotency_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('key', v_prior.flag_key, 'enabled', v_prior.enabled_after);
  END IF;

  IF v_reason IS NULL OR length(v_reason) < 5 THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;
  IF length(v_reason) > 500 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_flag FROM authz.feature_flags WHERE key = p_key FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown_flag' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.feature_flag_changes (flag_key, enabled_before, enabled_after, reason, changed_by, request_id)
  VALUES (v_flag.key, v_flag.enabled, p_enabled, v_reason, v_uid, p_request_id);

  UPDATE authz.feature_flags
     SET enabled = p_enabled, updated_by = v_uid, updated_at = now()
   WHERE key = v_flag.key;

  RETURN jsonb_build_object('key', v_flag.key, 'enabled', p_enabled);
END;
$$;
REVOKE ALL ON FUNCTION public.api_set_feature_flag(text, boolean, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_set_feature_flag(text, boolean, text, uuid) TO authenticated;

-- ── WP-2: api_change_membership_role keeps the coarse role in step ─────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_change_membership_role(
  p_membership_id uuid,
  p_role          text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_fm  public.facility_memberships;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_fm FROM public.facility_memberships WHERE id = p_membership_id;
  IF NOT FOUND OR NOT authz.has_permission('staff.manage', v_fm.facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF NOT authz.is_known_role(p_role) THEN
    RAISE EXCEPTION 'unknown_role' USING ERRCODE = 'P0001';
  END IF;

  IF v_fm.user_id = v_uid THEN
    RAISE EXCEPTION 'cannot_change_own_role' USING ERRCODE = 'P0001';
  END IF;

  IF p_role = 'super_admin' AND authz.current_role_at(NULL) IS DISTINCT FROM 'super_admin' THEN
    RAISE EXCEPTION 'cannot_grant_super_admin' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.facility_memberships SET role = p_role WHERE id = p_membership_id;

  -- wave13 T8: the coarse role follows when no other staff membership holds a different role
  -- ('patient' rows are not staff roles). Mixed-role staff keep theirs; perm_version always moves.
  UPDATE authz.user_coarse_roles ucr
     SET role = CASE
                  WHEN ucr.status = 'active' AND NOT EXISTS (
                    SELECT 1 FROM public.facility_memberships o
                     WHERE o.user_id = v_fm.user_id AND o.id <> p_membership_id
                       AND o.role NOT IN ('patient', p_role)
                       AND o.valid_from <= now() AND (o.valid_until IS NULL OR o.valid_until > now())
                  ) THEN p_role
                  ELSE ucr.role
                END,
         perm_version = ucr.perm_version + 1,
         updated_at   = now()
   WHERE ucr.user_id = v_fm.user_id;

  RETURN jsonb_build_object('membership_id', p_membership_id, 'role', p_role);
END;
$$;
