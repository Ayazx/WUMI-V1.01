-- Matrix D94: "Approve with these terms" always failed: the scope update refused any consent
-- that was not yet active, so a patient could only approve a request on the clinician's terms.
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
  -- A pending request is the patient's to narrow before approving it (Matrix D94).
  IF v_row.id IS NULL OR v_row.status NOT IN ('active', 'proposed') THEN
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
