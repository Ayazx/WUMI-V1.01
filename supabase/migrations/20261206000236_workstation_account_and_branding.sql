-- Workstation preferences use the existing live membership and MFA boundaries.
CREATE TABLE authz.facility_branding (
  facility_id uuid PRIMARY KEY REFERENCES public.facilities(id) ON DELETE CASCADE,
  theme text CHECK (theme IN ('dark', 'light', 'sky', 'navy')),
  logo_png bytea CHECK (logo_png IS NULL OR octet_length(logo_png) BETWEEN 33 AND 131072),
  revision bigint NOT NULL DEFAULT 1
);
ALTER TABLE authz.facility_branding ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.facility_branding FROM PUBLIC, anon, authenticated;

CREATE TABLE authz.workstation_security_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL,
  subject_id uuid NOT NULL,
  action text NOT NULL CHECK (action IN (
    'email_changed', 'phone_changed', 'password_changed', 'authenticator_added',
    'authenticator_removed', 'session_revoked', 'branding_changed'
  )),
  occurred_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE authz.workstation_security_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.workstation_security_events FROM PUBLIC, anon, authenticated;
CREATE INDEX workstation_security_events_facility_time
  ON authz.workstation_security_events(facility_id, occurred_at DESC, id DESC);

CREATE FUNCTION authz.record_workstation_security_event(p_subject uuid, p_action text)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  INSERT INTO authz.workstation_security_events(facility_id,subject_id,action)
  SELECT DISTINCT m.facility_id,p_subject,p_action
  FROM public.facility_memberships m
  WHERE m.user_id = p_subject AND m.facility_id IS NOT NULL
    AND m.valid_from <= now() AND (m.valid_until IS NULL OR m.valid_until > now())
    AND authz.is_active(p_subject);
$$;

-- Observe the confirmed Auth write itself, including changes confirmed by a
-- link outside the workstation. Audit rows contain no secrets/destinations.
CREATE FUNCTION authz.audit_workstation_auth_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NEW.email IS DISTINCT FROM OLD.email THEN
    PERFORM authz.record_workstation_security_event(NEW.id,'email_changed');
  END IF;
  IF NEW.phone IS DISTINCT FROM OLD.phone THEN
    PERFORM authz.record_workstation_security_event(NEW.id,'phone_changed');
  END IF;
  IF NEW.encrypted_password IS DISTINCT FROM OLD.encrypted_password THEN
    PERFORM authz.record_workstation_security_event(NEW.id,'password_changed');
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER workstation_auth_user_changes
AFTER UPDATE OF email,phone,encrypted_password ON auth.users
FOR EACH ROW EXECUTE FUNCTION authz.audit_workstation_auth_change();

CREATE FUNCTION authz.audit_workstation_mfa_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.status = 'verified' THEN
      PERFORM authz.record_workstation_security_event(OLD.user_id,'authenticator_removed');
    END IF;
    RETURN OLD;
  END IF;
  IF NEW.status = 'verified' AND (TG_OP = 'INSERT' OR OLD.status <> 'verified') THEN
    PERFORM authz.record_workstation_security_event(NEW.user_id,'authenticator_added');
  ELSIF TG_OP = 'UPDATE' AND OLD.status = 'verified' AND NEW.status <> 'verified' THEN
    PERFORM authz.record_workstation_security_event(OLD.user_id,'authenticator_removed');
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER workstation_auth_mfa_changes
AFTER INSERT OR UPDATE OF status OR DELETE ON auth.mfa_factors
FOR EACH ROW EXECUTE FUNCTION authz.audit_workstation_mfa_change();

CREATE FUNCTION authz.audit_workstation_session_revocation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  -- Explicit Wumi RPC revocations have a caller identity. Scheduled Auth
  -- cleanup and ordinary browser logout are outside this activity report.
  IF auth.uid() IS NOT NULL THEN
    PERFORM authz.record_workstation_security_event(OLD.user_id,'session_revoked');
  END IF;
  RETURN OLD;
END;
$$;
CREATE TRIGGER workstation_auth_session_revocation
AFTER DELETE ON auth.sessions
FOR EACH ROW EXECUTE FUNCTION authz.audit_workstation_session_revocation();

CREATE FUNCTION public.api_workstation_account_access()
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT CASE
    WHEN auth.uid() IS NULL OR NOT authz.is_active(auth.uid()) THEN 'denied'
    WHEN authz.current_role_at(NULL) = 'super_admin' THEN
      CASE WHEN auth.jwt()->>'aal' = 'aal2' THEN 'staff' ELSE 'staff_setup' END
    WHEN EXISTS (SELECT 1 FROM public.facility_memberships m WHERE m.user_id = auth.uid())
      OR EXISTS (SELECT 1 FROM authz.user_coarse_roles r WHERE r.user_id = auth.uid() AND r.role <> 'patient') THEN
      CASE WHEN EXISTS (
        SELECT 1 FROM public.facility_memberships m
        WHERE m.user_id = auth.uid() AND m.facility_id IS NOT NULL AND m.valid_from <= now()
          AND (m.valid_until IS NULL OR m.valid_until > now())
      ) THEN CASE WHEN auth.jwt()->>'aal' = 'aal2' THEN 'staff' ELSE 'staff_setup' END ELSE 'denied' END
    ELSE 'patient'
  END;
$$;

CREATE FUNCTION authz.can_manage_workstation(p_facility_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT p_facility_id IS NOT NULL AND public.api_workstation_account_access() = 'staff'
    AND (SELECT authz.has_permission('staff.manage',p_facility_id))
    AND (authz.current_role_at(NULL) = 'super_admin' OR EXISTS (
      SELECT 1 FROM public.facility_memberships m
      WHERE m.facility_id = p_facility_id AND m.user_id = auth.uid()
        AND m.role IN ('clinic_admin','hospital_admin')
        AND m.valid_from <= now() AND (m.valid_until IS NULL OR m.valid_until > now())
    ));
$$;

CREATE FUNCTION public.api_get_facility_branding(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF p_facility_id IS NULL OR public.api_workstation_account_access() <> 'staff'
     OR NOT authz.has_facility_access(p_facility_id) THEN
    RETURN NULL;
  END IF;
  RETURN (
    SELECT jsonb_build_object('theme',b.theme,'has_logo',b.logo_png IS NOT NULL,'revision',b.revision)
    FROM authz.facility_branding b WHERE b.facility_id = p_facility_id
  );
END;
$$;

CREATE FUNCTION public.api_get_facility_logo(p_facility_id uuid, p_revision bigint)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT encode(b.logo_png,'base64') FROM authz.facility_branding b
  WHERE b.facility_id = p_facility_id AND b.revision = p_revision
    AND public.api_workstation_account_access() = 'staff' AND authz.has_facility_access(p_facility_id);
$$;

CREATE FUNCTION public.api_set_facility_branding(
  p_facility_id uuid,p_theme text,p_logo_action text,p_logo_base64 text DEFAULT NULL
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_logo bytea;
  v_revision bigint;
  v_width bigint;
  v_height bigint;
BEGIN
  IF NOT authz.can_manage_workstation(p_facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('facility_branding',30,3600);
  IF (p_theme IS NOT NULL AND p_theme NOT IN ('dark','light','sky','navy'))
     OR p_logo_action IS NULL OR p_logo_action NOT IN ('keep','replace','remove')
     OR (p_logo_base64 IS NOT NULL AND p_logo_action <> 'replace') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF p_logo_action = 'replace' THEN
    IF p_logo_base64 IS NULL OR char_length(p_logo_base64) > 174764 THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END IF;
    v_logo := decode(p_logo_base64,'base64');
    IF octet_length(v_logo) NOT BETWEEN 33 AND 131072
       OR substring(v_logo FROM 1 FOR 16) <> decode('89504e470d0a1a0a0000000d49484452','hex') THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END IF;
    v_width := ('x'||encode(substring(v_logo FROM 17 FOR 4),'hex'))::bit(32)::bigint;
    v_height := ('x'||encode(substring(v_logo FROM 21 FOR 4),'hex'))::bit(32)::bigint;
    IF v_width NOT BETWEEN 1 AND 512 OR v_height NOT BETWEEN 1 AND 512 THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  INSERT INTO authz.facility_branding AS current(facility_id,theme,logo_png)
  VALUES (p_facility_id,p_theme,v_logo)
  ON CONFLICT (facility_id) DO UPDATE SET
    theme = EXCLUDED.theme,
    logo_png = CASE WHEN p_logo_action = 'keep' THEN current.logo_png ELSE EXCLUDED.logo_png END,
    revision = current.revision + 1
  RETURNING revision INTO v_revision;
  INSERT INTO authz.workstation_security_events(facility_id,subject_id,action)
  VALUES(p_facility_id,auth.uid(),'branding_changed');
  RETURN v_revision;
END;
$$;

CREATE FUNCTION public.api_read_workstation_security_report(
  p_facility_id uuid,p_before uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_cursor timestamptz;
BEGIN
  IF NOT authz.can_manage_workstation(p_facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_before IS NOT NULL THEN
    SELECT occurred_at INTO v_cursor FROM authz.workstation_security_events
    WHERE id = p_before AND facility_id = p_facility_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001'; END IF;
  END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object('id',e.id,'occurred_at',e.occurred_at,'action',e.action,
      'name',p.display_name) ORDER BY e.occurred_at DESC,e.id DESC)
    FROM (
      SELECT id,occurred_at,action,subject_id FROM authz.workstation_security_events
      WHERE facility_id = p_facility_id AND (p_before IS NULL OR (occurred_at,id) < (v_cursor,p_before))
      ORDER BY occurred_at DESC,id DESC LIMIT 50
    ) e LEFT JOIN public.profiles p ON p.id = e.subject_id
  ),'[]'::jsonb);
END;
$$;

REVOKE ALL ON FUNCTION authz.record_workstation_security_event(uuid,text),
  authz.audit_workstation_auth_change(), authz.audit_workstation_mfa_change(),
  authz.audit_workstation_session_revocation(), authz.can_manage_workstation(uuid)
FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.api_workstation_account_access(), public.api_get_facility_branding(uuid),
  public.api_get_facility_logo(uuid,bigint), public.api_set_facility_branding(uuid,text,text,text),
  public.api_read_workstation_security_report(uuid,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_workstation_account_access(), public.api_get_facility_branding(uuid),
  public.api_get_facility_logo(uuid,bigint), public.api_set_facility_branding(uuid,text,text,text),
  public.api_read_workstation_security_report(uuid,uuid) TO authenticated;
