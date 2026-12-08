-- Final Boss run (FB-00): an approved organization could only ever have the one facility it applied
-- with, so a hospital could not run its own lab or pharmacy, and a lab network could not add a
-- collection branch. A Wumi super admin (aal2, as for the other platform switches) now adds a
-- facility to a verified organization; the organization's applicant administers it.

CREATE OR REPLACE FUNCTION public.api_add_organization_facility(
  p_organization_id uuid,
  p_facility_name   text,
  p_facility_type   text,
  p_city            text DEFAULT NULL,
  p_booking_mode    text DEFAULT 'appointments',
  p_reason          text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid    uuid := authz.require_flag_operator();
  v_org    public.organizations%ROWTYPE;
  v_name   text := NULLIF(btrim(COALESCE(p_facility_name, '')), '');
  v_city   text := NULLIF(btrim(COALESCE(p_city, '')), '');
  v_reason text := NULLIF(btrim(COALESCE(p_reason, '')), '');
  v_fac_id uuid;
  v_role   text;
BEGIN
  PERFORM authz.rate_limit('org_facility_write', 60, 3600);
  IF v_name IS NULL OR length(v_name) > 200 THEN RAISE EXCEPTION 'invalid_input' USING ERRCODE = 'P0001'; END IF;
  IF p_facility_type IS NULL OR p_facility_type NOT IN ('clinic', 'dental', 'hospital', 'lab', 'pharmacy') THEN
    RAISE EXCEPTION 'invalid_facility_type' USING ERRCODE = 'P0001';
  END IF;
  IF p_booking_mode IS NULL OR p_booking_mode NOT IN ('token', 'appointments', 'both') THEN
    RAISE EXCEPTION 'invalid_booking_mode' USING ERRCODE = 'P0001';
  END IF;
  IF v_reason IS NULL OR length(v_reason) < 5 THEN RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001'; END IF;

  SELECT * INTO v_org FROM public.organizations o WHERE o.id = p_organization_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'organization_not_found' USING ERRCODE = 'P0001'; END IF;
  IF v_org.verification_status <> 'verified' THEN RAISE EXCEPTION 'organization_not_verified' USING ERRCODE = 'P0001'; END IF;
  IF EXISTS (SELECT 1 FROM public.facilities f WHERE f.organization_id = p_organization_id AND lower(f.name) = lower(v_name)) THEN
    RAISE EXCEPTION 'facility_name_taken' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.facilities (name, type, status, booking_mode, organization_id, address)
  VALUES (v_name, p_facility_type, 'active', p_booking_mode, p_organization_id,
          CASE WHEN COALESCE(v_city, v_org.city) IS NOT NULL THEN jsonb_build_object('city', COALESCE(v_city, v_org.city)) END)
  RETURNING id INTO v_fac_id;

  v_role := CASE p_facility_type WHEN 'hospital' THEN 'hospital_admin' WHEN 'lab' THEN 'lab_admin' ELSE 'clinic_admin' END;
  IF v_org.submitted_by IS NOT NULL THEN
    INSERT INTO public.facility_memberships (user_id, facility_id, role)
    VALUES (v_org.submitted_by, v_fac_id, v_role)
    ON CONFLICT (user_id, facility_id, role) DO NOTHING;
    UPDATE authz.user_coarse_roles SET perm_version = perm_version + 1, updated_at = now()
     WHERE user_id = v_org.submitted_by;
  END IF;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, 'super_admin', 'facilities', v_fac_id, 'INSERT',
    jsonb_build_object('organization_id', p_organization_id, 'type', p_facility_type, 'admin_role', v_role, 'reason', v_reason));

  RETURN jsonb_build_object('facility_id', v_fac_id, 'organization_id', p_organization_id, 'admin_role', v_role);
END
$$;
REVOKE ALL ON FUNCTION public.api_add_organization_facility(uuid, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_add_organization_facility(uuid, text, text, text, text, text) TO authenticated;

-- The approvals list now names every facility of an organization, not only the first.
CREATE OR REPLACE FUNCTION public.api_list_organization_applications(
  p_status text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid := (SELECT auth.uid());
  v_is_super boolean;
  v_result   jsonb;
BEGIN
  PERFORM authz.rate_limit('perm_catalog', 3000, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_status IS NOT NULL
     AND p_status NOT IN ('pending', 'verified', 'rejected', 'suspended') THEN
    RAISE EXCEPTION 'invalid_status' USING ERRCODE = 'P0001';
  END IF;

  v_is_super := (SELECT authz.is_active(v_uid)) AND EXISTS (
    SELECT 1
    FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
      AND fm.facility_id IS NULL
      AND fm.role = 'super_admin'
      AND fm.valid_from <= now()
      AND (fm.valid_until IS NULL OR fm.valid_until > now())
  );

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id',                    o.id,
        'name',                  o.name,
        'legal_registration_no', o.legal_registration_no,
        'country_code',          o.country_code,
        'city',                  o.city,
        'verification_status',   o.verification_status,
        'verification_docs',     o.verification_docs,
        'submitted_by',          o.submitted_by,
        'verified_by',           o.verified_by,
        'verified_at',           o.verified_at,
        'rejection_reason',      o.rejection_reason,
        'created_at',            o.created_at,
        'updated_at',            o.updated_at,
        'facility_id',           pf.id,
        'facility_name',         pf.name,
        'facility_type',         pf.type,
        'facility_status',       pf.status,
        'booking_mode',          pf.booking_mode,
        'facilities',            (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'type', f.type, 'status', f.status)
                                    ORDER BY f.created_at), '[]'::jsonb)
                                  FROM public.facilities f WHERE f.organization_id = o.id)
      )
      ORDER BY o.created_at DESC
    ),
    '[]'::jsonb
  )
  INTO v_result
  FROM public.organizations o
  LEFT JOIN LATERAL (
    SELECT f.id, f.name, f.type, f.status, f.booking_mode
    FROM public.facilities f
    WHERE f.organization_id = o.id
    ORDER BY f.created_at ASC
    LIMIT 1
  ) pf ON true
  WHERE (p_status IS NULL OR o.verification_status = p_status)
    AND (v_is_super OR o.submitted_by = v_uid);

  RETURN v_result;
END;
$$;
