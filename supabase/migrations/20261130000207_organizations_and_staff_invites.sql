-- =============================================================================
-- Migration: 20261130000207_organizations_and_staff_invites.sql
-- Purpose:   Legal Organization hierarchy (public.organizations -> 1:N
--            public.facilities -> 1:N public.facility_memberships) and
--            facility-scoped staff invites (public.staff_invites), plus
--            6 SECURITY DEFINER RPCs for onboarding, verification, and
--            staff invite lifecycle.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. public.organizations
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.organizations (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name                  text NOT NULL,
  legal_registration_no text NOT NULL,
  country_code          text NOT NULL DEFAULT 'PK',
  city                  text,
  verification_status   text NOT NULL DEFAULT 'pending'
                          CHECK (verification_status IN ('pending', 'verified', 'rejected', 'suspended')),
  verification_docs     jsonb NOT NULL DEFAULT '[]'::jsonb,
  submitted_by          uuid REFERENCES auth.users(id),
  verified_by           uuid REFERENCES auth.users(id),
  verified_at           timestamptz,
  rejection_reason      text,
  created_at            timestamptz NOT NULL DEFAULT now(),
  updated_at            timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_organizations_status_created
  ON public.organizations (verification_status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_organizations_submitted_by
  ON public.organizations (submitted_by);

ALTER TABLE public.organizations ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.organizations FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.organizations TO authenticated;

-- -----------------------------------------------------------------------------
-- 2. Link public.facilities -> public.organizations & backfill default org
-- -----------------------------------------------------------------------------
ALTER TABLE public.facilities
  ADD COLUMN IF NOT EXISTS organization_id uuid REFERENCES public.organizations(id);

CREATE INDEX IF NOT EXISTS idx_facilities_organization_id
  ON public.facilities (organization_id);

INSERT INTO public.organizations (
  id,
  name,
  legal_registration_no,
  country_code,
  verification_status,
  verified_at
) VALUES (
  '00000000-0000-0000-0000-0000000000a0',
  'Wumi Health Network',
  'WUMI-DEV-ORG-001',
  'PK',
  'verified',
  now()
)
ON CONFLICT (id) DO NOTHING;

UPDATE public.facilities
   SET organization_id = '00000000-0000-0000-0000-0000000000a0'
 WHERE organization_id IS NULL;

-- SELECT RLS policy on public.organizations (after facilities.organization_id exists)
DROP POLICY IF EXISTS organizations_select ON public.organizations;
CREATE POLICY organizations_select ON public.organizations
  FOR SELECT TO authenticated
  USING (
    submitted_by = (SELECT auth.uid())
    OR EXISTS (
      SELECT 1
      FROM public.facilities f
      JOIN public.facility_memberships fm
        ON fm.facility_id = f.id
      WHERE f.organization_id = organizations.id
        AND fm.user_id = (SELECT auth.uid())
        AND fm.valid_from <= now()
        AND (fm.valid_until IS NULL OR fm.valid_until > now())
    )
    OR (
      (SELECT authz.is_active((SELECT auth.uid())))
      AND EXISTS (
        SELECT 1
        FROM public.facility_memberships fm
        WHERE fm.user_id = (SELECT auth.uid())
          AND fm.facility_id IS NULL
          AND fm.role = 'super_admin'
          AND fm.valid_from <= now()
          AND (fm.valid_until IS NULL OR fm.valid_until > now())
      )
    )
  );

DROP TRIGGER IF EXISTS organizations_audit ON public.organizations;
CREATE TRIGGER organizations_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.organizations
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

DROP TRIGGER IF EXISTS rate_limit_write ON public.organizations;
CREATE TRIGGER rate_limit_write
  BEFORE INSERT OR UPDATE ON public.organizations
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

-- -----------------------------------------------------------------------------
-- 3. public.staff_invites
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.staff_invites (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id     uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  organization_id uuid REFERENCES public.organizations(id),
  role            text NOT NULL
                    CHECK (role IN (
                      'doctor', 'nurse', 'lab_technician', 'lab_admin',
                      'pharmacist', 'clinic_admin', 'hospital_admin'
                    )),
  invited_email   text,
  invite_code     text NOT NULL UNIQUE,
  status          text NOT NULL DEFAULT 'active'
                    CHECK (status IN ('active', 'accepted', 'revoked', 'expired')),
  invited_by      uuid NOT NULL REFERENCES auth.users(id),
  accepted_by     uuid REFERENCES auth.users(id),
  accepted_at     timestamptz,
  expires_at      timestamptz NOT NULL,
  created_at      timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_staff_invites_facility_created
  ON public.staff_invites (facility_id, created_at DESC);

ALTER TABLE public.staff_invites ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.staff_invites FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS staff_invites_audit ON public.staff_invites;
CREATE TRIGGER staff_invites_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.staff_invites
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

DROP TRIGGER IF EXISTS rate_limit_write ON public.staff_invites;
CREATE TRIGGER rate_limit_write
  BEFORE INSERT OR UPDATE ON public.staff_invites
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

-- -----------------------------------------------------------------------------
-- 4. RPC 1: public.api_submit_organization_application
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_submit_organization_application(
  p_org_name              text,
  p_legal_registration_no text,
  p_facility_name         text,
  p_facility_type         text,
  p_city                  text DEFAULT NULL,
  p_booking_mode          text DEFAULT 'appointments',
  p_verification_docs     jsonb DEFAULT '[]'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid         uuid := (SELECT auth.uid());
  v_org_name    text := NULLIF(btrim(COALESCE(p_org_name, '')), '');
  v_reg_no      text := NULLIF(btrim(COALESCE(p_legal_registration_no, '')), '');
  v_fac_name    text := NULLIF(btrim(COALESCE(p_facility_name, '')), '');
  v_city        text := NULLIF(btrim(COALESCE(p_city, '')), '');
  v_docs        jsonb := COALESCE(p_verification_docs, '[]'::jsonb);
  v_org_id      uuid;
  v_facility_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF v_org_name IS NULL OR v_reg_no IS NULL OR v_fac_name IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = 'P0001';
  END IF;

  IF p_facility_type IS NULL
     OR p_facility_type NOT IN ('clinic', 'dental', 'hospital', 'lab', 'pharmacy') THEN
    RAISE EXCEPTION 'invalid_facility_type' USING ERRCODE = 'P0001';
  END IF;

  IF p_booking_mode IS NULL
     OR p_booking_mode NOT IN ('token', 'appointments', 'both') THEN
    RAISE EXCEPTION 'invalid_booking_mode' USING ERRCODE = 'P0001';
  END IF;

  IF jsonb_typeof(v_docs) <> 'array' THEN
    RAISE EXCEPTION 'invalid_verification_docs' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.organizations (
    name,
    legal_registration_no,
    city,
    verification_status,
    verification_docs,
    submitted_by
  ) VALUES (
    v_org_name,
    v_reg_no,
    v_city,
    'pending',
    v_docs,
    v_uid
  )
  RETURNING id INTO v_org_id;

  INSERT INTO public.facilities (
    name,
    type,
    status,
    booking_mode,
    organization_id,
    address
  ) VALUES (
    v_fac_name,
    p_facility_type,
    'inactive',
    p_booking_mode,
    v_org_id,
    CASE WHEN v_city IS NOT NULL THEN jsonb_build_object('city', v_city) ELSE NULL END
  )
  RETURNING id INTO v_facility_id;

  RETURN jsonb_build_object(
    'organization_id',     v_org_id,
    'facility_id',         v_facility_id,
    'verification_status', 'pending'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_submit_organization_application(text, text, text, text, text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_submit_organization_application(text, text, text, text, text, text, jsonb) TO authenticated;

-- -----------------------------------------------------------------------------
-- 5. RPC 2: public.api_list_organization_applications
-- -----------------------------------------------------------------------------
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
        'booking_mode',          pf.booking_mode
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

REVOKE ALL ON FUNCTION public.api_list_organization_applications(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_organization_applications(text) TO authenticated;

-- -----------------------------------------------------------------------------
-- 6. RPC 3: public.api_review_organization_application
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_review_organization_application(
  p_organization_id uuid,
  p_decision        text,
  p_reason          text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid := (SELECT auth.uid());
  v_org        public.organizations%ROWTYPE;
  v_fac_id     uuid;
  v_fac_type   text;
  v_admin_role text;
  v_reason     text := NULLIF(btrim(COALESCE(p_reason, '')), '');
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) OR NOT EXISTS (
    SELECT 1
    FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
      AND fm.facility_id IS NULL
      AND fm.role = 'super_admin'
      AND fm.valid_from <= now()
      AND (fm.valid_until IS NULL OR fm.valid_until > now())
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_decision IS NULL OR p_decision NOT IN ('approve', 'reject') THEN
    RAISE EXCEPTION 'invalid_decision' USING ERRCODE = 'P0001';
  END IF;

  SELECT *
    INTO v_org
  FROM public.organizations o
  WHERE o.id = p_organization_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'organization_not_found' USING ERRCODE = 'P0001';
  END IF;

  IF v_org.verification_status <> 'pending' THEN
    RAISE EXCEPTION 'application_not_pending' USING ERRCODE = 'P0001';
  END IF;

  IF p_decision = 'approve' THEN
    UPDATE public.organizations
       SET verification_status = 'verified',
           verified_by         = v_uid,
           verified_at         = now(),
           rejection_reason    = NULL,
           updated_at          = now()
     WHERE id = p_organization_id;

    UPDATE public.facilities
       SET status = 'active'
     WHERE organization_id = p_organization_id;

    SELECT f.id, f.type
      INTO v_fac_id, v_fac_type
    FROM public.facilities f
    WHERE f.organization_id = p_organization_id
    ORDER BY f.created_at ASC
    LIMIT 1;

    v_admin_role := CASE
      WHEN v_fac_type = 'hospital' THEN 'hospital_admin'
      WHEN v_fac_type = 'lab'      THEN 'lab_admin'
      ELSE 'clinic_admin'
    END;

    IF v_org.submitted_by IS NOT NULL AND v_fac_id IS NOT NULL THEN
      INSERT INTO public.facility_memberships (user_id, facility_id, role)
      VALUES (v_org.submitted_by, v_fac_id, v_admin_role)
      ON CONFLICT (user_id, facility_id, role) DO NOTHING;

      INSERT INTO authz.user_coarse_roles (
        user_id, role, status, requested_role, role_request_reason, updated_at
      ) VALUES (
        v_org.submitted_by, v_admin_role, 'active', NULL, NULL, now()
      )
      ON CONFLICT (user_id) DO UPDATE
        SET role                = EXCLUDED.role,
            status              = 'active',
            requested_role      = NULL,
            role_request_reason = NULL,
            perm_version        = authz.user_coarse_roles.perm_version + 1,
            updated_at          = now();
    END IF;

    RETURN jsonb_build_object(
      'organization_id',     p_organization_id,
      'verification_status', 'verified',
      'facility_id',         v_fac_id,
      'granted_role',        v_admin_role
    );
  ELSE
    IF v_reason IS NULL THEN
      RAISE EXCEPTION 'rejection_reason_required' USING ERRCODE = 'P0001';
    END IF;

    UPDATE public.organizations
       SET verification_status = 'rejected',
           verified_by         = v_uid,
           verified_at         = now(),
           rejection_reason    = v_reason,
           updated_at          = now()
     WHERE id = p_organization_id;

    RETURN jsonb_build_object(
      'organization_id',     p_organization_id,
      'verification_status', 'rejected',
      'rejection_reason',    v_reason
    );
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.api_review_organization_application(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_review_organization_application(uuid, text, text) TO authenticated;

-- -----------------------------------------------------------------------------
-- 7. RPC 4: public.api_create_staff_invite
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_create_staff_invite(
  p_facility_id      uuid,
  p_role             text,
  p_invited_email    text DEFAULT NULL,
  p_expires_in_hours int DEFAULT 72
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid := (SELECT auth.uid());
  v_org_id     uuid;
  v_email      text := lower(NULLIF(btrim(COALESCE(p_invited_email, '')), ''));
  v_code       text;
  v_id         uuid;
  v_expires_at timestamptz;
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

  SELECT f.organization_id
    INTO v_org_id
  FROM public.facilities f
  WHERE f.id = p_facility_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'facility_not_found' USING ERRCODE = 'P0001';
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
$$;

REVOKE ALL ON FUNCTION public.api_create_staff_invite(uuid, text, text, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_create_staff_invite(uuid, text, text, int) TO authenticated;

-- -----------------------------------------------------------------------------
-- 8. RPC 5: public.api_list_staff_invites
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_list_staff_invites(
  p_facility_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid := (SELECT auth.uid());
  v_result jsonb;
BEGIN
  PERFORM authz.rate_limit('perm_catalog', 3000, 3600);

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

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id',              si.id,
        'facility_id',     si.facility_id,
        'organization_id', si.organization_id,
        'role',            si.role,
        'invited_email',   si.invited_email,
        'invite_code',     si.invite_code,
        'status',          si.status,
        'invited_by',      si.invited_by,
        'accepted_by',     si.accepted_by,
        'accepted_at',     si.accepted_at,
        'expires_at',      si.expires_at,
        'created_at',      si.created_at
      )
      ORDER BY si.created_at DESC
    ),
    '[]'::jsonb
  )
  INTO v_result
  FROM public.staff_invites si
  WHERE si.facility_id = p_facility_id;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_staff_invites(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_staff_invites(uuid) TO authenticated;

-- -----------------------------------------------------------------------------
-- 9. RPC 6: public.api_accept_staff_invite
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_accept_staff_invite(
  p_invite_code text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid := (SELECT auth.uid());
  v_code       text := upper(NULLIF(btrim(COALESCE(p_invite_code, '')), ''));
  v_invite     public.staff_invites%ROWTYPE;
  v_user_email text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF v_code IS NULL THEN
    RAISE EXCEPTION 'invalid_invite_code' USING ERRCODE = 'P0001';
  END IF;

  SELECT *
    INTO v_invite
  FROM public.staff_invites si
  WHERE si.invite_code = v_code
    AND si.status = 'active'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'invite_not_found' USING ERRCODE = 'P0001';
  END IF;

  IF v_invite.expires_at <= now() THEN
    RAISE EXCEPTION 'invite_expired' USING ERRCODE = 'P0001';
  END IF;

  IF v_invite.invited_email IS NOT NULL THEN
    SELECT lower(u.email)
      INTO v_user_email
    FROM auth.users u
    WHERE u.id = v_uid;

    IF v_user_email IS NULL OR lower(btrim(v_invite.invited_email)) <> v_user_email THEN
      RAISE EXCEPTION 'invite_email_mismatch' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  INSERT INTO public.facility_memberships (user_id, facility_id, role)
  VALUES (v_uid, v_invite.facility_id, v_invite.role)
  ON CONFLICT (user_id, facility_id, role) DO NOTHING;

  INSERT INTO authz.user_coarse_roles (
    user_id, role, status, requested_role, role_request_reason, updated_at
  ) VALUES (
    v_uid, v_invite.role, 'active', NULL, NULL, now()
  )
  ON CONFLICT (user_id) DO UPDATE
    SET role                = EXCLUDED.role,
        status              = 'active',
        requested_role      = NULL,
        role_request_reason = NULL,
        perm_version        = authz.user_coarse_roles.perm_version + 1,
        updated_at          = now();

  UPDATE public.staff_invites
     SET status      = 'accepted',
         accepted_by = v_uid,
         accepted_at = now()
   WHERE id = v_invite.id;

  RETURN jsonb_build_object(
    'status',          'accepted',
    'facility_id',     v_invite.facility_id,
    'organization_id', v_invite.organization_id,
    'role',            v_invite.role
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_accept_staff_invite(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_accept_staff_invite(text) TO authenticated;
