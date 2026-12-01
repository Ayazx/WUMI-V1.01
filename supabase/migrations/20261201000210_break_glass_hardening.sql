-- 20261201000210_break_glass_hardening.sql
--
-- Emergency break-glass: hardened grant, immutable evidence, and a mandatory review loop.
--
-- ── What …0027 already did ──────────────────────────────────────────────────────────────────
-- public.api_break_glass_access(patient, reason) checks break_glass.access, demands a reason of at
-- least 10 characters, rate-limits to 3 per actor per hour, writes a one-hour grant, a HIGH
-- audit_log row and a patient-targeted security event.
--
-- ── What it did not do, and this migration adds ─────────────────────────────────────────────
--   1. The grant row could be UPDATEd or DELETEd by anything running as the table owner — the
--      reason or the expiry of an emergency access could be rewritten after the fact. Grants are
--      now append-only at the trigger level (authz.audit_log itself was already immutable, …0018).
--   2. An unknown patient id surfaced as a raw foreign-key violation, which tells the caller which
--      ids exist. It now answers not_authorized, like every other 0-leak path here.
--   3. The facility on the grant was "any membership row", including one whose validity window had
--      closed. It is now the caller's currently-valid membership.
--   4. The justification is classified (reason_code) so a reviewer can triage, and the audit row
--      carries the facility, the expiry and a review_required marker.
--   5. Nobody was ever asked to look at an emergency access afterwards. Every grant now needs a
--      review by someone OTHER than the actor (public.break_glass_reviews, api_review_break_glass),
--      and the facility's managers are notified at the moment the glass is broken.
--
-- The RPC keeps its name and its first two parameters: PostgREST callers that send
-- {p_patient_id, p_reason} keep working, and the G-37 allow-list entry for it stays accurate.
--
-- Depends on: …0024 (break_glass_grants), …0027 (the RPC replaced here), …0077 (notifications).

-- ── 1. generic append-only guard ────────────────────────────────────────────────────────────
-- UPDATE is always refused. DELETE is refused when issued directly; a delete arriving through a
-- foreign-key cascade (pg_trigger_depth() > 1, e.g. removing a test patient) is let through, since
-- refusing it would turn "evidence is immutable" into "a patient row can never be removed".
CREATE OR REPLACE FUNCTION authz.append_only_guard()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'DELETE' AND pg_trigger_depth() > 1 THEN
    RETURN OLD;
  END IF;
  RAISE EXCEPTION '% is append-only', TG_TABLE_NAME USING ERRCODE = 'P0001';
END;
$$;

REVOKE ALL ON FUNCTION authz.append_only_guard() FROM PUBLIC, anon, authenticated;

-- ── 2. break_glass_grants: classification + immutability ────────────────────────────────────
ALTER TABLE public.break_glass_grants
  ADD COLUMN IF NOT EXISTS reason_code text NOT NULL DEFAULT 'emergency_treatment';

ALTER TABLE public.break_glass_grants DROP CONSTRAINT IF EXISTS break_glass_grants_reason_code_check;
ALTER TABLE public.break_glass_grants
  ADD CONSTRAINT break_glass_grants_reason_code_check CHECK (reason_code IN (
    'emergency_treatment',       -- acute presentation, treatment cannot wait for consent
    'patient_incapacitated',     -- unconscious / unable to consent
    'imminent_harm',             -- risk to the patient or to others
    'care_continuity',           -- urgent handover where the usual grantee is unreachable
    'other'                      -- the free-text justification must carry it
  ));

DROP TRIGGER IF EXISTS break_glass_grants_append_only ON public.break_glass_grants;
CREATE TRIGGER break_glass_grants_append_only
  BEFORE UPDATE OR DELETE ON public.break_glass_grants
  FOR EACH ROW EXECUTE FUNCTION authz.append_only_guard();

-- ── 3. break_glass_reviews ──────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.break_glass_reviews (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  grant_id         uuid NOT NULL UNIQUE REFERENCES public.break_glass_grants(id) ON DELETE CASCADE,
  facility_id      uuid REFERENCES public.facilities(id) ON DELETE SET NULL,
  reviewer_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  outcome          text NOT NULL CHECK (outcome IN ('justified', 'unjustified', 'needs_follow_up')),
  note_cipher      bytea NOT NULL,
  reviewed_at      timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_break_glass_reviews_facility
  ON public.break_glass_reviews (facility_id, reviewed_at DESC);

ALTER TABLE public.break_glass_reviews ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.break_glass_reviews FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.break_glass_reviews TO authenticated;

-- The patient sees the outcome of a review of access to THEIR record; the clinician sees the review
-- of their OWN access; the facility's managers see their facility's. Nobody else.
DROP POLICY IF EXISTS p_break_glass_reviews_select ON public.break_glass_reviews;
CREATE POLICY p_break_glass_reviews_select ON public.break_glass_reviews
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      EXISTS (
        SELECT 1
        FROM public.break_glass_grants g
        LEFT JOIN public.patients p ON p.id = g.patient_id
        WHERE g.id = break_glass_reviews.grant_id
          AND (g.actor_user_id = (SELECT auth.uid()) OR p.user_id = (SELECT auth.uid()))
      )
      OR (facility_id IS NOT NULL
          AND (SELECT authz.has_permission('staff.manage', break_glass_reviews.facility_id)))
    )
  );

-- A clinician could not previously see their own grants (…0024 gave SELECT to the patient only), so
-- "is my emergency access still live?" had no answer. The row is theirs to see.
DROP POLICY IF EXISTS p_break_glass_select_actor ON public.break_glass_grants;
CREATE POLICY p_break_glass_select_actor ON public.break_glass_grants
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND actor_user_id = (SELECT auth.uid())
  );

DROP TRIGGER IF EXISTS break_glass_reviews_audit ON public.break_glass_reviews;
CREATE TRIGGER break_glass_reviews_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.break_glass_reviews
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

DROP TRIGGER IF EXISTS rate_limit_write ON public.break_glass_reviews;
CREATE TRIGGER rate_limit_write
  BEFORE INSERT OR UPDATE ON public.break_glass_reviews
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

DROP TRIGGER IF EXISTS break_glass_reviews_append_only ON public.break_glass_reviews;
CREATE TRIGGER break_glass_reviews_append_only
  BEFORE UPDATE OR DELETE ON public.break_glass_reviews
  FOR EACH ROW EXECUTE FUNCTION authz.append_only_guard();

DROP TRIGGER IF EXISTS trg_break_glass_reviews_bind_note ON public.break_glass_reviews;
CREATE TRIGGER trg_break_glass_reviews_bind_note
  BEFORE INSERT OR UPDATE OF note_cipher ON public.break_glass_reviews
  FOR EACH ROW EXECUTE FUNCTION authz.bind_row_cipher('note_cipher');

-- ── 4. who is told ──────────────────────────────────────────────────────────────────────────
-- The people able to review at a facility. Used for the "glass was broken" notification.
CREATE OR REPLACE FUNCTION authz.facility_manager_uids(p_facility_id uuid)
RETURNS SETOF uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT DISTINCT fm.user_id
  FROM public.facility_memberships fm
  JOIN authz.role_permissions rp ON rp.role = fm.role AND rp.permission = 'staff.manage'
  WHERE fm.facility_id = p_facility_id
    AND fm.valid_from <= now()
    AND (fm.valid_until IS NULL OR fm.valid_until > now());
$$;

REVOKE ALL ON FUNCTION authz.facility_manager_uids(uuid) FROM PUBLIC, anon, authenticated;

-- ── 5. api_break_glass_access (hardened) ────────────────────────────────────────────────────
DROP FUNCTION IF EXISTS public.api_break_glass_access(uuid, text);

CREATE OR REPLACE FUNCTION public.api_break_glass_access(
  p_patient_id  uuid,
  p_reason      text,
  p_reason_code text DEFAULT 'emergency_treatment'
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid             uuid;
  v_facility_id     uuid;
  v_recent_count    int;
  v_grant_id        uuid;
  v_expires_at      timestamptz;
  v_patient_user_id uuid;
  v_basis_before    boolean;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.has_permission('break_glass.access', NULL)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- The clinical justification is mandatory and must say something.
  IF p_reason IS NULL OR length(btrim(p_reason)) < 10 THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;
  IF p_reason_code IS NULL OR p_reason_code NOT IN (
       'emergency_treatment', 'patient_incapacitated', 'imminent_harm', 'care_continuity', 'other') THEN
    RAISE EXCEPTION 'invalid_reason_code' USING ERRCODE = 'P0001';
  END IF;

  -- 0-leak: an id that names no patient answers exactly like a refusal. Checked AFTER the
  -- permission gate so only a caller entitled to break glass can even ask.
  SELECT p.user_id INTO v_patient_user_id FROM public.patients p WHERE p.id = p_patient_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Rate limit: at most 3 break-glass grants per actor per rolling hour.
  SELECT count(*) INTO v_recent_count
  FROM public.break_glass_grants
  WHERE actor_user_id = v_uid
    AND started_at > now() - interval '1 hour';

  IF v_recent_count >= 3 THEN
    RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001';
  END IF;

  -- The caller's CURRENTLY VALID facility context (NULL for a global role).
  SELECT fm.facility_id INTO v_facility_id
  FROM public.facility_memberships fm
  WHERE fm.user_id = v_uid
    AND fm.valid_from <= now()
    AND (fm.valid_until IS NULL OR fm.valid_until > now())
  ORDER BY fm.facility_id NULLS LAST
  LIMIT 1;

  -- Recorded for the reviewer: did the actor already have a way in before breaking the glass?
  v_basis_before := (SELECT authz.has_patient_access(p_patient_id, NULL));
  v_expires_at   := now() + interval '1 hour';

  INSERT INTO public.break_glass_grants (patient_id, actor_user_id, facility_id, reason, reason_code, expires_at)
  VALUES (p_patient_id, v_uid, v_facility_id, btrim(p_reason), p_reason_code, v_expires_at)
  RETURNING id INTO v_grant_id;

  -- The high-priority audit event. authz.audit_log refuses UPDATE, DELETE and TRUNCATE (…0018), so
  -- this row — and the grant it describes — cannot be amended afterwards by anyone.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'break_glass_grants',
    v_grant_id,
    'INSERT',
    jsonb_build_object(
      'severity',             'HIGH',
      'event',                'break_glass_access',
      'patient_id',           p_patient_id,
      'facility_id',          v_facility_id,
      'reason',               btrim(p_reason),
      'reason_code',          p_reason_code,
      'expires_at',           v_expires_at,
      'had_access_before',    v_basis_before,
      'review_required',      true)
  );

  -- The patient is told (security event since …0027; the in-app notification is new). An unclaimed
  -- record has nobody to tell yet — the audit row above stands regardless.
  IF v_patient_user_id IS NOT NULL THEN
    PERFORM authz.record_security_event(
      'break_glass_access',
      jsonb_build_object('patient_id', p_patient_id, 'grant_id', v_grant_id, 'reason', btrim(p_reason)),
      NULL,
      v_patient_user_id
    );
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_patient_user_id, 'break_glass_access', 'break_glass_grant', v_grant_id,
            'Emergency access to your record was used');
  END IF;

  -- The facility's managers are told there is an emergency access to review. No patient name and
  -- no reason in the title: it lands on a lock screen.
  IF v_facility_id IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    SELECT m, 'break_glass_review_required', 'break_glass_grant', v_grant_id,
           'An emergency record access needs review'
    FROM authz.facility_manager_uids(v_facility_id) AS m
    WHERE m <> v_uid;
  END IF;

  RETURN v_grant_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_break_glass_access(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_break_glass_access(uuid, text, text) TO authenticated;

-- ── 6. api_review_break_glass ───────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_review_break_glass(
  p_grant_id    uuid,
  p_facility_id uuid,
  p_outcome     text,
  p_note        text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_actor  uuid;
  v_review uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid))
     OR p_facility_id IS NULL
     OR NOT (SELECT authz.has_permission('staff.manage', p_facility_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- The grant must belong to the facility the reviewer manages. A grant from elsewhere, and a grant
  -- that does not exist, answer identically.
  SELECT g.actor_user_id INTO v_actor
  FROM public.break_glass_grants g
  WHERE g.id = p_grant_id AND g.facility_id = p_facility_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Nobody signs off their own emergency access.
  IF v_actor = v_uid THEN
    RAISE EXCEPTION 'self_review_forbidden' USING ERRCODE = 'P0001';
  END IF;

  IF p_outcome IS NULL OR p_outcome NOT IN ('justified', 'unjustified', 'needs_follow_up') THEN
    RAISE EXCEPTION 'invalid_outcome' USING ERRCODE = 'P0001';
  END IF;
  IF p_note IS NULL OR length(btrim(p_note)) < 10 THEN
    RAISE EXCEPTION 'note_required' USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (SELECT 1 FROM public.break_glass_reviews r WHERE r.grant_id = p_grant_id) THEN
    RAISE EXCEPTION 'already_reviewed' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.break_glass_reviews (grant_id, facility_id, reviewer_user_id, outcome, note_cipher)
  VALUES (p_grant_id, p_facility_id, v_uid, p_outcome, authz.encrypt_phi(btrim(p_note)))
  RETURNING id INTO v_review;

  INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
  VALUES (v_actor, 'break_glass_reviewed', 'break_glass_grant', p_grant_id,
          'Your emergency record access has been reviewed');

  RETURN jsonb_build_object(
    'reviewed',  true,
    'review_id', v_review,
    'grant_id',  p_grant_id,
    'outcome',   p_outcome
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_review_break_glass(uuid, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_review_break_glass(uuid, uuid, text, text) TO authenticated;

-- ── 7. api_list_break_glass_events ──────────────────────────────────────────────────────────
-- The facility's review queue. The patient is identified by App-ID only: a manager reviewing an
-- access does not need — and is not given — the patient's name or any clinical content.
CREATE OR REPLACE FUNCTION public.api_list_break_glass_events(
  p_facility_id uuid,
  p_days        integer DEFAULT 30
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_since  timestamptz;
  v_events jsonb;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid))
     OR p_facility_id IS NULL
     OR NOT (SELECT authz.has_permission('staff.manage', p_facility_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_since := now() - make_interval(days => LEAST(GREATEST(COALESCE(p_days, 30), 1), 365));

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'grant_id',       g.id,
           'patient_app_id', p.app_id,
           'actor_user_id',  g.actor_user_id,
           'actor_name',     pr.display_name,
           'reason_code',    g.reason_code,
           'reason',         g.reason,
           'started_at',     g.started_at,
           'expires_at',     g.expires_at,
           'is_live',        g.expires_at > now(),
           'review',         CASE WHEN r.id IS NULL THEN NULL ELSE jsonb_build_object(
                               'outcome',       r.outcome,
                               'reviewer_name', rp.display_name,
                               'reviewed_at',   r.reviewed_at,
                               'note',          authz.decrypt_phi(r.note_cipher)) END
         ) ORDER BY g.started_at DESC), '[]'::jsonb)
  INTO v_events
  FROM public.break_glass_grants g
  JOIN public.patients p              ON p.id = g.patient_id
  LEFT JOIN public.profiles pr        ON pr.id = g.actor_user_id
  LEFT JOIN public.break_glass_reviews r ON r.grant_id = g.id
  LEFT JOIN public.profiles rp        ON rp.id = r.reviewer_user_id
  WHERE g.facility_id = p_facility_id
    AND g.started_at >= v_since;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(p_facility_id)), 'break_glass_grants', NULL, 'READ',
          jsonb_build_object('op', 'list_break_glass_events', 'facility_id', p_facility_id));

  RETURN jsonb_build_object(
    'facility_id',    p_facility_id,
    'since',          v_since,
    'total',          jsonb_array_length(v_events),
    'pending_review', (SELECT count(*) FROM jsonb_array_elements(v_events) e WHERE e -> 'review' = 'null'::jsonb),
    'events',         v_events
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_break_glass_events(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_break_glass_events(uuid, integer) TO authenticated;
