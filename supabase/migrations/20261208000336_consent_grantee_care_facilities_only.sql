-- FB-D43: a patient could pick the platform organisation (Wumi Health HQ, no facility type) as a
-- record-sharing grantee. Only care facilities (typed) are offered or accepted.

CREATE OR REPLACE FUNCTION public.api_search_consent_grantees(p_query text, p_grantee_type text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid        uuid;
  v_calls      integer;
  v_q          text;
  v_like       text;
  v_is_email   boolean;
  v_providers  jsonb;
  v_facilities jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_grantee_type IS NOT NULL AND p_grantee_type NOT IN ('provider', 'facility') THEN
    RAISE EXCEPTION 'invalid_grantee_type' USING ERRCODE = 'P0001';
  END IF;

  -- ── Rate limit BEFORE any matching/length work, so rejected/short queries still consume
  -- budget (an enumerator cannot probe for free). Rolling 1-hour window: expired window →
  -- reset to (now, 1); live window → increment. Atomic under concurrency (ON CONFLICT on the
  -- PK, the …0042 probe_rate_limit pattern). ──────────────────────────────────────────────────
  INSERT INTO authz.grantee_search_rate_limit AS rl (user_id, window_start, call_count)
  VALUES (v_uid, now(), 1)
  ON CONFLICT (user_id) DO UPDATE
  SET window_start = CASE WHEN now() - rl.window_start > interval '1 hour'
                          THEN now() ELSE rl.window_start END,
      call_count   = CASE WHEN now() - rl.window_start > interval '1 hour'
                          THEN 1 ELSE rl.call_count + 1 END
  RETURNING call_count INTO v_calls;

  IF v_calls > 120 THEN
    RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001';
  END IF;

  v_q := trim(COALESCE(p_query, ''));
  v_is_email := position('@' IN v_q) > 0;
  -- Escape LIKE metacharacters so a wildcard-laden "query" ('%%%', '___') cannot bypass the
  -- min-3-chars rule and enumerate the directory (T-02-60).
  v_like := '%' || replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_') || '%';

  -- ── Provider branch — clinical staff ONLY ───────────────────────────────────────────────────
  -- The searchable-staff role list (constant): doctor, nurse, pharmacist, lab_technician,
  -- lab_admin. Admins (clinic_admin/hospital_admin/super_admin) are EXCLUDED — facility-level
  -- grants cover organizational access; patient-role accounts are NEVER searchable, which also
  -- prevents this RPC becoming a patient-existence oracle (T-02-62).
  IF p_grantee_type IS NULL OR p_grantee_type = 'provider' THEN
    IF v_is_email OR length(v_q) >= 3 THEN
      SELECT jsonb_agg(sub.obj) INTO v_providers
      FROM (
        SELECT jsonb_build_object(
                 'grantee_type', 'provider',
                 'id',           pr.id,
                 'label',        pr.display_name,
                 -- Raw role token as the sublabel — the client localizes it. NEVER
                 -- email/contact/PHI in the projection (Review M, T-02-61).
                 'sublabel',     ucr.role
               ) AS obj
        FROM public.profiles pr
        JOIN authz.user_coarse_roles ucr ON ucr.user_id = pr.id
        JOIN auth.users u ON u.id = pr.id
        WHERE ucr.status = 'active'
          AND ucr.role IN ('doctor', 'nurse', 'pharmacist', 'lab_technician', 'lab_admin')
          -- A staff account with no display name is not directory-resolvable (a NULL label is
          -- useless to the picker and ILIKE would never match it anyway).
          AND pr.display_name IS NOT NULL
          AND (
            -- Exact-email path: exact match ONLY (never partial), case-insensitive. Confirms
            -- nothing an out-of-band-shared address doesn't already prove (T-02-62).
            (v_is_email AND lower(u.email) = lower(v_q))
            -- Name path: >= 3 chars enforced above; wildcards escaped in v_like.
            OR (NOT v_is_email AND pr.display_name ILIKE v_like)
          )
        ORDER BY pr.display_name
        LIMIT 20
      ) sub;
    ELSIF p_grantee_type = 'provider' THEN
      -- An explicit provider search below the 3-char minimum is rejected loudly (T-02-60).
      RAISE EXCEPTION 'query_too_short' USING ERRCODE = 'P0001';
    END IF;
    -- p_grantee_type IS NULL with a short/empty query: the provider branch simply contributes
    -- no rows — the facility browse below is still legitimate.
  END IF;

  -- ── Facility branch — active facilities; browse (empty query) is legitimate ─────────────────
  IF p_grantee_type IS NULL OR p_grantee_type = 'facility' THEN
    SELECT jsonb_agg(sub.obj) INTO v_facilities
    FROM (
      SELECT jsonb_build_object(
               'grantee_type', 'facility',
               'id',           f.id,
               'label',        f.name,
               'sublabel',     f.type
             ) AS obj
      FROM public.facilities f
      WHERE f.status = 'active'
        AND f.type IS NOT NULL  -- the platform org (Wumi Health HQ) is not a care facility
        AND (v_q = '' OR f.name ILIKE v_like)
      ORDER BY f.name
      LIMIT 20
    ) sub;
  END IF;

  -- Providers first, then facilities; always a jsonb array (never null).
  RETURN COALESCE(v_providers, '[]'::jsonb) || COALESCE(v_facilities, '[]'::jsonb);
END;
$function$;

CREATE OR REPLACE FUNCTION public.api_grant_scoped_consent(p_patient_id uuid, p_grantee_type text, p_access_level text, p_grantee_user_id uuid DEFAULT NULL::uuid, p_grantee_facility_id uuid DEFAULT NULL::uuid, p_scope text DEFAULT 'whole'::text, p_category text DEFAULT NULL::text, p_expires_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
         WHERE f.id = p_grantee_facility_id AND f.status = 'active' AND f.type IS NOT NULL) THEN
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
$function$;
