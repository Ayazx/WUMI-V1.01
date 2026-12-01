-- 20261202000216_clinical_referrals.sql
--
-- Cross-facility clinical referrals backend.
--
-- Security invariants:
--   1. public.clinical_referrals has RLS ENABLED + FORCE ROW LEVEL SECURITY.
--      Only authenticated SELECT is granted (fail-closed policy: active user who
--      is patient self OR has facility access to from_facility_id or to_facility_id).
--      All mutations happen exclusively via SECURITY DEFINER RPCs.
--   2. Immutable audit trigger (authz.audit_row()) and write rate-limit trigger
--      (authz.rate_limit_write()) attached to public.clinical_referrals.
--   3. All 4 RPCs are VOLATILE SECURITY DEFINER SET search_path = '', invoke
--      PERFORM authz.rate_limit(...) directly in their bodies, revoke PUBLIC/anon
--      EXECUTE, grant EXECUTE to authenticated, and enforce 0-leak authority-first
--      authorization checks.

-- ── 1. Table & Indexes ───────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.clinical_referrals (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id        uuid NOT NULL REFERENCES public.patients(id),
  encounter_id      uuid REFERENCES public.encounters(id),
  from_facility_id  uuid NOT NULL REFERENCES public.facilities(id),
  to_facility_id    uuid REFERENCES public.facilities(id),
  referring_user_id uuid NOT NULL REFERENCES auth.users(id),
  target_specialty  text NOT NULL CHECK (char_length(btrim(target_specialty)) > 0),
  priority          text NOT NULL DEFAULT 'routine'
                      CHECK (priority IN ('routine', 'urgent', 'stat')),
  status            text NOT NULL DEFAULT 'pending'
                      CHECK (status IN ('pending', 'accepted', 'completed', 'declined', 'cancelled')),
  reason_text       text NOT NULL CHECK (char_length(btrim(reason_text)) >= 10),
  clinical_notes    text,
  response_note     text,
  responded_by      uuid REFERENCES auth.users(id),
  responded_at      timestamptz,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_clinical_referrals_patient_created
  ON public.clinical_referrals (patient_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_clinical_referrals_from_status_created
  ON public.clinical_referrals (from_facility_id, status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_clinical_referrals_to_status_created
  ON public.clinical_referrals (to_facility_id, status, created_at DESC);

-- ── 2. RLS, Grants & Triggers ────────────────────────────────────────────────
ALTER TABLE public.clinical_referrals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.clinical_referrals FORCE ROW LEVEL SECURITY;

REVOKE ALL ON public.clinical_referrals FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.clinical_referrals TO authenticated;

DROP POLICY IF EXISTS p_clinical_referrals_select ON public.clinical_referrals;
CREATE POLICY p_clinical_referrals_select ON public.clinical_referrals
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(clinical_referrals.patient_id))
      OR (SELECT authz.has_facility_access(clinical_referrals.from_facility_id))
      OR (
        clinical_referrals.to_facility_id IS NOT NULL
        AND (SELECT authz.has_facility_access(clinical_referrals.to_facility_id))
      )
    )
  );

DROP TRIGGER IF EXISTS clinical_referrals_audit ON public.clinical_referrals;
CREATE TRIGGER clinical_referrals_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.clinical_referrals
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

DROP TRIGGER IF EXISTS rate_limit_write ON public.clinical_referrals;
CREATE TRIGGER rate_limit_write
  BEFORE INSERT OR UPDATE ON public.clinical_referrals
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

-- ── 3. RPC 1: api_create_clinical_referral ───────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_create_clinical_referral(
  p_patient_id       uuid,
  p_from_facility_id uuid,
  p_target_specialty text,
  p_reason_text      text,
  p_priority         text DEFAULT 'routine',
  p_to_facility_id   uuid DEFAULT NULL,
  p_encounter_id     uuid DEFAULT NULL,
  p_clinical_notes   text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid  uuid := (SELECT auth.uid());
  v_root uuid;
  v_id   uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('clinical_write', 240, 60);

  IF NOT (SELECT authz.is_active(v_uid))
     OR p_from_facility_id IS NULL
     OR NOT (SELECT authz.has_facility_access(p_from_facility_id))
     OR NOT (SELECT authz.has_permission('encounter.write', p_from_facility_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- 0-leak: missing patient and unauthorized patient raise identical 'not_authorized'.
  IF p_patient_id IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.patients p WHERE p.id = p_patient_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_root := public.patient_root(p_patient_id);

  IF NOT (SELECT authz.has_patient_access(v_root, 'encounters')) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_encounter_id IS NOT NULL
     AND NOT EXISTS (
       SELECT 1
       FROM public.encounters e
       WHERE e.id = p_encounter_id
         AND e.patient_id = ANY(public.patient_ids(v_root))
         AND e.organization_id = p_from_facility_id
     ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_priority IS NULL OR p_priority NOT IN ('routine', 'urgent', 'stat') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  IF p_target_specialty IS NULL OR char_length(btrim(p_target_specialty)) = 0 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  IF p_reason_text IS NULL OR char_length(btrim(p_reason_text)) < 10 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  IF p_to_facility_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.facilities f WHERE f.id = p_to_facility_id) THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.clinical_referrals (
    patient_id,
    encounter_id,
    from_facility_id,
    to_facility_id,
    referring_user_id,
    target_specialty,
    priority,
    status,
    reason_text,
    clinical_notes
  )
  VALUES (
    v_root,
    p_encounter_id,
    p_from_facility_id,
    p_to_facility_id,
    v_uid,
    btrim(p_target_specialty),
    p_priority,
    'pending',
    btrim(p_reason_text),
    NULLIF(btrim(p_clinical_notes), '')
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_create_clinical_referral(uuid, uuid, text, text, text, uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_create_clinical_referral(uuid, uuid, text, text, text, uuid, uuid, text) TO authenticated;

-- ── 4. RPC 2: api_list_facility_referrals ────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_list_facility_referrals(
  p_facility_id uuid,
  p_direction   text DEFAULT 'all',
  p_status      text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid   uuid := (SELECT auth.uid());
  v_items jsonb := '[]'::jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  IF NOT (SELECT authz.is_active(v_uid))
     OR p_facility_id IS NULL
     OR NOT (SELECT authz.has_facility_access(p_facility_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_direction IS NULL OR p_direction NOT IN ('all', 'outgoing', 'incoming') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  IF p_status IS NOT NULL
     AND p_status NOT IN ('pending', 'accepted', 'completed', 'declined', 'cancelled') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id',                       r.id,
        'patient_id',               r.patient_id,
        'encounter_id',             r.encounter_id,
        'app_id',                   p.app_id,
        'full_name',                NULLIF(btrim(COALESCE(p.given_name, '') || ' ' || COALESCE(p.family_name, '')), ''),
        'from_facility_id',         r.from_facility_id,
        'from_facility_name',       ff.name,
        'to_facility_id',           r.to_facility_id,
        'to_facility_name',         tf.name,
        'referring_user_id',        r.referring_user_id,
        'referring_clinician_name', COALESCE(
                                      NULLIF(btrim(COALESCE(pr.given_name, '') || ' ' || COALESCE(pr.family_name, '')), ''),
                                      NULLIF(btrim(prof.display_name), ''),
                                      'Clinician'
                                    ),
        'target_specialty',         r.target_specialty,
        'priority',                 r.priority,
        'status',                   r.status,
        'reason_text',              r.reason_text,
        'clinical_notes',           r.clinical_notes,
        'response_note',            r.response_note,
        'responded_by',             r.responded_by,
        'created_at',               r.created_at,
        'responded_at',             r.responded_at,
        'updated_at',               r.updated_at,
        'direction',                CASE
                                      WHEN p_direction = 'incoming' THEN 'incoming'
                                      WHEN p_direction = 'outgoing' THEN 'outgoing'
                                      WHEN r.from_facility_id = p_facility_id THEN 'outgoing'
                                      ELSE 'incoming'
                                    END
      )
      ORDER BY
        CASE r.priority WHEN 'stat' THEN 1 WHEN 'urgent' THEN 2 ELSE 3 END ASC,
        r.created_at DESC,
        r.id DESC
    ),
    '[]'::jsonb
  )
  INTO v_items
  FROM public.clinical_referrals r
  JOIN public.patients p          ON p.id = r.patient_id
  JOIN public.facilities ff       ON ff.id = r.from_facility_id
  LEFT JOIN public.facilities tf  ON tf.id = r.to_facility_id
  LEFT JOIN public.practitioners pr ON pr.user_id = r.referring_user_id
  LEFT JOIN public.profiles prof    ON prof.id = r.referring_user_id
  WHERE (
          (p_direction = 'outgoing' AND r.from_facility_id = p_facility_id)
          OR (p_direction = 'incoming' AND r.to_facility_id = p_facility_id)
          OR (p_direction = 'all' AND (r.from_facility_id = p_facility_id OR r.to_facility_id = p_facility_id))
        )
    AND (p_status IS NULL OR r.status = p_status);

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(p_facility_id)),
    'clinical_referrals',
    NULL,
    'READ',
    jsonb_build_object(
      'op',          'list_facility_referrals',
      'facility_id', p_facility_id,
      'direction',   p_direction,
      'status',      p_status,
      'returned',    jsonb_array_length(v_items)
    )
  );

  RETURN v_items;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_facility_referrals(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_facility_referrals(uuid, text, text) TO authenticated;

-- ── 5. RPC 3: api_list_my_referrals ──────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_list_my_referrals()
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid := (SELECT auth.uid());
  v_patient_id uuid;
  v_family     uuid[];
  v_items      jsonb := '[]'::jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT p.id INTO v_patient_id
  FROM public.patients p
  WHERE p.user_id = v_uid
    AND p.merged_into IS NULL
  LIMIT 1;

  IF v_patient_id IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  v_family := public.patient_ids(v_patient_id);

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id',                       r.id,
        'patient_id',               r.patient_id,
        'encounter_id',             r.encounter_id,
        'from_facility_id',         r.from_facility_id,
        'from_facility_name',       ff.name,
        'to_facility_id',           r.to_facility_id,
        'to_facility_name',         tf.name,
        'referring_clinician_name', COALESCE(
                                      NULLIF(btrim(COALESCE(pr.given_name, '') || ' ' || COALESCE(pr.family_name, '')), ''),
                                      NULLIF(btrim(prof.display_name), ''),
                                      'Clinician'
                                    ),
        'target_specialty',         r.target_specialty,
        'priority',                 r.priority,
        'status',                   r.status,
        'reason_text',              r.reason_text,
        'clinical_notes',           r.clinical_notes,
        'response_note',            r.response_note,
        'created_at',               r.created_at,
        'responded_at',             r.responded_at,
        'updated_at',               r.updated_at
      )
      ORDER BY r.created_at DESC, r.id DESC
    ),
    '[]'::jsonb
  )
  INTO v_items
  FROM public.clinical_referrals r
  JOIN public.facilities ff         ON ff.id = r.from_facility_id
  LEFT JOIN public.facilities tf    ON tf.id = r.to_facility_id
  LEFT JOIN public.practitioners pr ON pr.user_id = r.referring_user_id
  LEFT JOIN public.profiles prof    ON prof.id = r.referring_user_id
  WHERE r.patient_id = ANY(v_family);

  RETURN v_items;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_my_referrals() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_my_referrals() TO authenticated;

-- ── 6. RPC 4: api_update_referral_status ─────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_update_referral_status(
  p_referral_id   uuid,
  p_facility_id   uuid,
  p_status        text,
  p_response_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid       uuid := (SELECT auth.uid());
  v_ref       public.clinical_referrals;
  v_updated   public.clinical_referrals;
  v_from_name text;
  v_to_name   text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('clinical_write', 240, 60);

  IF NOT (SELECT authz.is_active(v_uid))
     OR p_facility_id IS NULL
     OR NOT (SELECT authz.has_facility_access(p_facility_id))
     OR NOT (
       (SELECT authz.has_permission('encounter.write', p_facility_id))
       OR (SELECT authz.has_permission('staff.manage', p_facility_id))
     ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- 0-leak: missing referral or referral belonging to another facility raises 'not_authorized'.
  IF p_referral_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT r.* INTO v_ref
  FROM public.clinical_referrals r
  WHERE r.id = p_referral_id
    AND (r.from_facility_id = p_facility_id OR r.to_facility_id = p_facility_id)
  FOR UPDATE;

  IF v_ref.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_status IS NULL OR p_status NOT IN ('accepted', 'completed', 'declined', 'cancelled') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  -- Enforce facility-side transition authority.
  IF p_status = 'cancelled' THEN
    IF v_ref.from_facility_id <> p_facility_id THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    -- 'accepted' | 'declined' | 'completed' allowed by to_facility_id,
    -- or by from_facility_id when to_facility_id IS NULL (open specialty referral).
    IF NOT (
      (v_ref.to_facility_id IS NOT NULL AND v_ref.to_facility_id = p_facility_id)
      OR (v_ref.to_facility_id IS NULL AND v_ref.from_facility_id = p_facility_id)
    ) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  -- Terminal referrals cannot be transitioned again.
  IF v_ref.status IN ('completed', 'declined', 'cancelled') THEN
    RAISE EXCEPTION 'invalid_state_transition' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.clinical_referrals
     SET status        = p_status,
         response_note = COALESCE(NULLIF(btrim(p_response_note), ''), response_note),
         responded_by  = v_uid,
         responded_at  = now(),
         updated_at    = now()
   WHERE id = v_ref.id
  RETURNING * INTO v_updated;

  SELECT f.name INTO v_from_name FROM public.facilities f WHERE f.id = v_updated.from_facility_id;
  IF v_updated.to_facility_id IS NOT NULL THEN
    SELECT f.name INTO v_to_name FROM public.facilities f WHERE f.id = v_updated.to_facility_id;
  END IF;

  RETURN jsonb_build_object(
    'id',                 v_updated.id,
    'patient_id',         v_updated.patient_id,
    'encounter_id',       v_updated.encounter_id,
    'from_facility_id',   v_updated.from_facility_id,
    'from_facility_name', v_from_name,
    'to_facility_id',     v_updated.to_facility_id,
    'to_facility_name',   v_to_name,
    'referring_user_id',  v_updated.referring_user_id,
    'target_specialty',   v_updated.target_specialty,
    'priority',           v_updated.priority,
    'status',             v_updated.status,
    'reason_text',        v_updated.reason_text,
    'clinical_notes',     v_updated.clinical_notes,
    'response_note',      v_updated.response_note,
    'responded_by',       v_updated.responded_by,
    'responded_at',       v_updated.responded_at,
    'created_at',         v_updated.created_at,
    'updated_at',         v_updated.updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_update_referral_status(uuid, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_update_referral_status(uuid, uuid, text, text) TO authenticated;
