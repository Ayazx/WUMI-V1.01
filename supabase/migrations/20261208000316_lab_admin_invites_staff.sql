-- Matrix round 2: every facility admin can invite staff.
-- lab_admin gains staff.manage and staff.view (a lab owner had no way to add lab staff), and an invite
-- at a lab facility may only name a lab role.
INSERT INTO authz.role_permissions (role, permission)
VALUES ('lab_admin', 'staff.manage'), ('lab_admin', 'staff.view')
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION public.api_create_staff_invite(p_facility_id uuid, p_role text, p_invited_email text DEFAULT NULL::text, p_expires_in_hours integer DEFAULT 72)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid        uuid := (SELECT auth.uid());
  v_org_id     uuid;
  v_email      text := lower(NULLIF(btrim(COALESCE(p_invited_email, '')), ''));
  v_code       text;
  v_id         uuid;
  v_expires_at timestamptz;
  v_type       text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_facility_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (
    (SELECT authz.has_permission('staff.manage', p_facility_id))
    OR EXISTS (
      SELECT 1
      FROM public.facility_memberships fm
      WHERE fm.user_id = v_uid
        AND fm.facility_id IS NULL
        AND fm.role = 'super_admin'
        AND fm.valid_from <= now()
        AND (fm.valid_until IS NULL OR fm.valid_until > now())
    )
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_role IS NULL OR p_role NOT IN (
    'doctor', 'nurse', 'lab_technician', 'lab_admin',
    'pharmacist', 'clinic_admin', 'hospital_admin'
  ) THEN
    RAISE EXCEPTION 'invalid_role' USING ERRCODE = 'P0001';
  END IF;

  IF p_expires_in_hours IS NULL OR p_expires_in_hours < 1 OR p_expires_in_hours > 720 THEN
    RAISE EXCEPTION 'invalid_expiry' USING ERRCODE = 'P0001';
  END IF;

  SELECT f.organization_id, f.type
    INTO v_org_id, v_type
  FROM public.facilities f
  WHERE f.id = p_facility_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'facility_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- A laboratory only employs lab roles, so a lab admin cannot mint a doctor or hospital admin.
  IF v_type = 'lab' AND p_role NOT IN ('lab_technician', 'lab_admin') THEN
    RAISE EXCEPTION 'invalid_role' USING ERRCODE = 'P0001';
  END IF;

  v_code := 'WUMI-' || upper(substr(encode(extensions.gen_random_bytes(6), 'hex'), 1, 10));
  v_expires_at := now() + make_interval(hours => p_expires_in_hours);

  INSERT INTO public.staff_invites (
    facility_id,
    organization_id,
    role,
    invited_email,
    invite_code,
    status,
    invited_by,
    expires_at
  ) VALUES (
    p_facility_id,
    v_org_id,
    p_role,
    v_email,
    v_code,
    'active',
    v_uid,
    v_expires_at
  )
  RETURNING id INTO v_id;

  RETURN jsonb_build_object(
    'id',            v_id,
    'invite_code',   v_code,
    'facility_id',   p_facility_id,
    'role',          p_role,
    'invited_email', v_email,
    'expires_at',    v_expires_at,
    'status',        'active'
  );
END;
$function$;
