-- BATCH-02: Privilege & Governance (BUG-05 G-41/G-52, BUG-06 G-85),
--           Export Hardening (BUG-09), Clinical Read Projections (BUG-12),
--           ADR-0012 Merge/Pointer Hardening (BUG-24), and Payment Idempotency (BUG-33).

-- ============================================================================
-- BUG-05 (G-41 & G-52): Super-admin break-glass grants & two-person approvals
-- ============================================================================
CREATE TABLE IF NOT EXISTS authz.super_admin_access (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_uid       uuid NOT NULL REFERENCES auth.users(id),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  reason          text NOT NULL CHECK (length(btrim(reason)) >= 10),
  ticket_ref      text NOT NULL CHECK (length(btrim(ticket_ref)) >= 3),
  granted_at      timestamptz NOT NULL DEFAULT now(),
  expires_at      timestamptz NOT NULL CHECK (expires_at > granted_at AND expires_at <= granted_at + interval '4 hours'),
  revoked_at      timestamptz,
  revoked_by      uuid REFERENCES auth.users(id)
);

REVOKE ALL ON TABLE authz.super_admin_access FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS authz.pending_approvals (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  action          text NOT NULL,
  organization_id uuid REFERENCES public.facilities(id),
  target_user_id  uuid REFERENCES auth.users(id),
  payload         jsonb NOT NULL DEFAULT '{}'::jsonb,
  requested_by    uuid NOT NULL REFERENCES auth.users(id),
  requested_at    timestamptz NOT NULL DEFAULT now(),
  approved_by     uuid REFERENCES auth.users(id),
  approved_at     timestamptz,
  status          text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected','executed')),
  CHECK (approved_by IS NULL OR approved_by <> requested_by)
);

REVOKE ALL ON TABLE authz.pending_approvals FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.has_super_admin_access(
  p_uid         uuid,
  p_facility_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p_uid IS NOT NULL
     AND p_facility_id IS NOT NULL
     AND EXISTS (
       SELECT 1
         FROM authz.super_admin_access saa
        WHERE saa.actor_uid = p_uid
          AND saa.organization_id = p_facility_id
          AND saa.granted_at <= now()
          AND saa.expires_at > now()
          AND saa.revoked_at IS NULL
     );
$$;

REVOKE ALL ON FUNCTION authz.has_super_admin_access(uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.has_facility_access(p_facility_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
BEGIN
  v_user_id := (SELECT auth.uid());
  IF v_user_id IS NULL THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM public.facility_memberships fm
     WHERE fm.user_id = v_user_id
       AND (
         (p_facility_id IS NULL AND fm.facility_id IS NOT NULL)
         OR fm.facility_id IS NOT DISTINCT FROM p_facility_id
         OR (
           fm.facility_id IS NULL
           AND fm.role = 'super_admin'
           AND p_facility_id IS NOT NULL
           AND authz.has_super_admin_access(v_user_id, p_facility_id)
         )
       )
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now())
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.has_facility_access(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.has_facility_access(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION authz.current_role_at(p_facility_id uuid)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
  v_role    text;
BEGIN
  v_user_id := (SELECT auth.uid());
  IF v_user_id IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT fm.role
    INTO v_role
    FROM public.facility_memberships fm
   WHERE fm.user_id = v_user_id
     AND (
       (p_facility_id IS NULL AND fm.facility_id IS NOT NULL)
       OR fm.facility_id IS NOT DISTINCT FROM p_facility_id
       OR (
         fm.facility_id IS NULL
         AND fm.role = 'super_admin'
         AND p_facility_id IS NOT NULL
         AND authz.has_super_admin_access(v_user_id, p_facility_id)
       )
     )
     AND fm.valid_from <= now()
     AND (fm.valid_until IS NULL OR fm.valid_until > now())
   ORDER BY (fm.facility_id IS NOT DISTINCT FROM p_facility_id) DESC,
            fm.facility_id NULLS LAST
   LIMIT 1;

  RETURN coalesce(v_role, '');
END;
$$;

REVOKE ALL ON FUNCTION authz.current_role_at(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.current_role_at(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION authz.has_permission(p_permission text, p_facility_id uuid DEFAULT NULL)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id       uuid;
  v_role          text;
  v_has_role_perm boolean;
  v_has_grant     boolean;
  v_has_deny      boolean;
BEGIN
  v_user_id := (SELECT auth.uid());
  IF v_user_id IS NULL THEN
    RETURN false;
  END IF;

  SELECT fm.role
    INTO v_role
    FROM public.facility_memberships fm
   WHERE fm.user_id = v_user_id
     AND (
       (p_facility_id IS NULL AND fm.facility_id IS NOT NULL)
       OR fm.facility_id IS NOT DISTINCT FROM p_facility_id
       OR (
         fm.facility_id IS NULL
         AND fm.role = 'super_admin'
         AND p_facility_id IS NOT NULL
         AND authz.has_super_admin_access(v_user_id, p_facility_id)
       )
     )
     AND fm.valid_from <= now()
     AND (fm.valid_until IS NULL OR fm.valid_until > now())
   ORDER BY (fm.facility_id IS NOT DISTINCT FROM p_facility_id) DESC,
            fm.facility_id NULLS LAST
   LIMIT 1;

  IF v_role IS NULL THEN
    RETURN false;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM authz.role_permissions rp
     WHERE rp.role = v_role AND rp.permission = p_permission
  ) INTO v_has_role_perm;

  SELECT EXISTS (
    SELECT 1 FROM authz.user_permission_overrides o
     WHERE o.user_id = v_user_id
       AND o.permission = p_permission
       AND o.effect = 'grant'
       AND (o.facility_id IS NULL OR o.facility_id IS NOT DISTINCT FROM p_facility_id)
  ) INTO v_has_grant;

  SELECT EXISTS (
    SELECT 1 FROM authz.user_permission_overrides o
     WHERE o.user_id = v_user_id
       AND o.permission = p_permission
       AND o.effect = 'deny'
       AND (o.facility_id IS NULL OR o.facility_id IS NOT DISTINCT FROM p_facility_id)
  ) INTO v_has_deny;

  RETURN (v_has_role_perm OR v_has_grant) AND NOT v_has_deny;
END;
$$;

REVOKE ALL ON FUNCTION authz.has_permission(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.has_permission(text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION authz.can_admin_user(p_target_user_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
BEGIN
  v_user_id := (SELECT auth.uid());
  IF v_user_id IS NULL OR p_target_user_id IS NULL THEN
    RETURN false;
  END IF;

  -- Global super_admin requires an active break-glass grant for a concrete facility
  -- where the target user holds an active membership.
  IF EXISTS (
    SELECT 1
      FROM public.facility_memberships fm
      JOIN public.facility_memberships target_fm
        ON target_fm.user_id = p_target_user_id
       AND target_fm.facility_id IS NOT NULL
       AND target_fm.valid_from <= now()
       AND (target_fm.valid_until IS NULL OR target_fm.valid_until > now())
     WHERE fm.user_id = v_user_id
       AND fm.role = 'super_admin'
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now())
       AND (
         (fm.facility_id IS NULL AND authz.has_super_admin_access(v_user_id, target_fm.facility_id))
         OR fm.facility_id = target_fm.facility_id
       )
  ) THEN
    RETURN true;
  END IF;

  RETURN authz.has_permission('staff.manage', NULL)
     AND EXISTS (
       SELECT 1
         FROM public.facility_memberships caller_fm
         JOIN public.facility_memberships target_fm
           ON caller_fm.facility_id = target_fm.facility_id
        WHERE caller_fm.user_id = v_user_id
          AND target_fm.user_id = p_target_user_id
          AND caller_fm.facility_id IS NOT NULL
          AND caller_fm.valid_from <= now()
          AND (caller_fm.valid_until IS NULL OR caller_fm.valid_until > now())
          AND target_fm.valid_from <= now()
          AND (target_fm.valid_until IS NULL OR target_fm.valid_until > now())
     );
END;
$$;

REVOKE ALL ON FUNCTION authz.can_admin_user(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.can_admin_user(uuid) TO authenticated;

-- Break-glass & two-person approval RPCs
CREATE OR REPLACE FUNCTION public.api_grant_super_admin_access(
  p_organization_id uuid,
  p_reason          text,
  p_ticket_ref      text,
  p_ttl_minutes     int DEFAULT 60
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid := (SELECT auth.uid());
  v_aal        text;
  v_grant_id   uuid;
  v_expires_at timestamptz;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid))
     OR p_organization_id IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
        WHERE fm.user_id = v_uid
          AND fm.role = 'super_admin'
          AND fm.valid_from <= now()
          AND (fm.valid_until IS NULL OR fm.valid_until > now())
     ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_aal := coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', '');
  IF v_aal <> 'aal2' THEN
    RAISE EXCEPTION 'mfa_required' USING ERRCODE = 'P0001';
  END IF;

  IF p_reason IS NULL OR length(btrim(p_reason)) < 10 THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;
  IF p_ticket_ref IS NULL OR length(btrim(p_ticket_ref)) < 3 THEN
    RAISE EXCEPTION 'ticket_ref_required' USING ERRCODE = 'P0001';
  END IF;
  IF p_ttl_minutes IS NULL OR p_ttl_minutes < 1 OR p_ttl_minutes > 240 THEN
    RAISE EXCEPTION 'invalid_ttl' USING ERRCODE = 'P0001';
  END IF;

  v_expires_at := now() + make_interval(mins => p_ttl_minutes);

  INSERT INTO authz.super_admin_access
    (actor_uid, organization_id, reason, ticket_ref, expires_at)
  VALUES
    (v_uid, p_organization_id, btrim(p_reason), btrim(p_ticket_ref), v_expires_at)
  RETURNING id INTO v_grant_id;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, 'super_admin', 'super_admin_access', v_grant_id, 'INSERT',
          jsonb_build_object('organization_id', p_organization_id, 'ticket_ref', btrim(p_ticket_ref),
                             'expires_at', v_expires_at));

  RETURN jsonb_build_object('grant_id', v_grant_id, 'organization_id', p_organization_id, 'expires_at', v_expires_at);
END;
$$;

REVOKE ALL ON FUNCTION public.api_grant_super_admin_access(uuid, text, text, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_grant_super_admin_access(uuid, text, text, int) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_revoke_super_admin_access(p_grant_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_row authz.super_admin_access;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_row FROM authz.super_admin_access WHERE id = p_grant_id;
  IF NOT FOUND OR (v_row.actor_uid <> v_uid AND NOT EXISTS (
    SELECT 1 FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid AND fm.role = 'super_admin'
       AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
  )) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  UPDATE authz.super_admin_access
     SET revoked_at = now(), revoked_by = v_uid
   WHERE id = p_grant_id AND revoked_at IS NULL;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, 'super_admin', 'super_admin_access', p_grant_id, 'UPDATE',
          jsonb_build_object('revoked', true));

  RETURN jsonb_build_object('grant_id', p_grant_id, 'revoked', true);
END;
$$;

REVOKE ALL ON FUNCTION public.api_revoke_super_admin_access(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_revoke_super_admin_access(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_request_approval(
  p_action          text,
  p_organization_id uuid,
  p_target_user_id  uuid DEFAULT NULL,
  p_payload         jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_id  uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid))
     OR p_organization_id IS NULL
     OR NOT (SELECT authz.has_permission('staff.manage', p_organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_action IS NULL OR btrim(p_action) = '' THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.pending_approvals
    (action, organization_id, target_user_id, payload, requested_by)
  VALUES
    (btrim(p_action), p_organization_id, p_target_user_id, coalesce(p_payload, '{}'::jsonb), v_uid)
  RETURNING id INTO v_id;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(p_organization_id)), 'pending_approvals', v_id, 'INSERT',
          jsonb_build_object('action', btrim(p_action), 'organization_id', p_organization_id));

  RETURN jsonb_build_object('approval_id', v_id, 'status', 'pending');
END;
$$;

REVOKE ALL ON FUNCTION public.api_request_approval(text, uuid, uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_request_approval(text, uuid, uuid, jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_approve_pending_action(p_approval_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_row authz.pending_approvals;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_row FROM authz.pending_approvals WHERE id = p_approval_id FOR UPDATE;
  IF NOT FOUND OR NOT (SELECT authz.has_permission('staff.manage', v_row.organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_row.requested_by = v_uid THEN
    RAISE EXCEPTION 'cannot_self_approve' USING ERRCODE = 'P0001';
  END IF;
  IF v_row.status <> 'pending' THEN
    RAISE EXCEPTION 'approval_not_pending' USING ERRCODE = 'P0001';
  END IF;

  UPDATE authz.pending_approvals
     SET status = 'approved', approved_by = v_uid, approved_at = now()
   WHERE id = p_approval_id;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(v_row.organization_id)), 'pending_approvals', p_approval_id, 'UPDATE',
          jsonb_build_object('status', 'approved'));

  RETURN jsonb_build_object('approval_id', p_approval_id, 'status', 'approved');
END;
$$;

REVOKE ALL ON FUNCTION public.api_approve_pending_action(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_approve_pending_action(uuid) TO authenticated;

-- Update super_admin RPC bypasses to require concrete facility break-glass
CREATE OR REPLACE FUNCTION public.api_add_membership(
  p_user_id     uuid,
  p_facility_id uuid,
  p_role        text,
  p_valid_until timestamptz DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid := (SELECT auth.uid());
  v_id         uuid;
  v_is_super   boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_facility_id IS NULL THEN
    RAISE EXCEPTION 'facility_required' USING ERRCODE = 'P0001';
  END IF;

  v_is_super := authz.has_super_admin_access(v_uid, p_facility_id) AND EXISTS (
    SELECT 1 FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid AND fm.role = 'super_admin'
       AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
  );

  IF NOT (v_is_super OR authz.has_permission('staff.manage', p_facility_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF NOT authz.is_known_role(p_role) THEN
    RAISE EXCEPTION 'unknown_role' USING ERRCODE = 'P0001';
  END IF;

  IF p_role = 'super_admin' AND NOT v_is_super THEN
    RAISE EXCEPTION 'cannot_grant_super_admin' USING ERRCODE = 'P0001';
  END IF;

  IF p_valid_until IS NOT NULL AND p_valid_until <= now() THEN
    RAISE EXCEPTION 'membership_window_in_past' USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.facility_memberships fm
     WHERE fm.user_id = p_user_id
       AND fm.facility_id IS NOT DISTINCT FROM p_facility_id
  ) THEN
    RAISE EXCEPTION 'membership_exists' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.facility_memberships (user_id, facility_id, role, valid_from, valid_until)
  VALUES (p_user_id, p_facility_id, p_role, now(), p_valid_until)
  RETURNING id INTO v_id;

  RETURN jsonb_build_object('membership_id', v_id, 'role', p_role);
END;
$$;

REVOKE ALL ON FUNCTION public.api_add_membership(uuid, uuid, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_add_membership(uuid, uuid, text, timestamptz) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_revoke_user_sessions(
  p_user_id    uuid,
  p_session_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid := (SELECT auth.uid());
  v_allowed  boolean;
  v_count    integer;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_allowed := (v_uid = p_user_id)
    OR (
      (SELECT authz.has_permission('staff.manage', NULL))
      AND EXISTS (
        SELECT 1
          FROM public.facility_memberships actor_fm
          JOIN public.facility_memberships target_fm
            ON target_fm.facility_id = actor_fm.facility_id
         WHERE actor_fm.user_id = v_uid
           AND target_fm.user_id = p_user_id
           AND actor_fm.valid_from <= now()
           AND (actor_fm.valid_until IS NULL OR actor_fm.valid_until > now())
           AND target_fm.valid_from <= now()
           AND (target_fm.valid_until IS NULL OR target_fm.valid_until > now())
      )
    )
    OR (
      EXISTS (
        SELECT 1
          FROM public.facility_memberships actor_fm
          JOIN public.facility_memberships target_fm
            ON target_fm.user_id = p_user_id
         WHERE actor_fm.user_id = v_uid
           AND actor_fm.role = 'super_admin'
           AND actor_fm.valid_from <= now()
           AND (actor_fm.valid_until IS NULL OR actor_fm.valid_until > now())
           AND target_fm.facility_id IS NOT NULL
           AND target_fm.valid_from <= now()
           AND (target_fm.valid_until IS NULL OR target_fm.valid_until > now())
           AND authz.has_super_admin_access(v_uid, target_fm.facility_id)
      )
    );

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_session_id IS NULL THEN
    DELETE FROM auth.sessions WHERE user_id = p_user_id;
  ELSE
    DELETE FROM auth.sessions WHERE user_id = p_user_id AND id = p_session_id;
  END IF;

  GET DIAGNOSTICS v_count = ROW_COUNT;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(NULL), 'sessions', p_user_id, 'DELETE',
          jsonb_build_object('op', 'revoke_sessions', 'target_user', p_user_id,
                             'session_id', p_session_id, 'revoked_count', v_count));

  RETURN jsonb_build_object(
    'user_id', p_user_id,
    'revoked', v_count,
    'scope',   CASE WHEN p_session_id IS NULL THEN 'all' ELSE 'one' END,
    'note',    'access tokens already issued remain valid until they expire'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_revoke_user_sessions(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_revoke_user_sessions(uuid, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_get_my_dashboard_capabilities(p_organization_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid := (SELECT auth.uid());
  v_clinical boolean;
BEGIN
  PERFORM authz.rate_limit('perm_catalog', 3000, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_organization_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid
       AND (
             fm.facility_id = p_organization_id
             OR (
               fm.facility_id IS NULL
               AND fm.role = 'super_admin'
               AND authz.has_super_admin_access(v_uid, p_organization_id)
             )
           )
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now())
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_clinical :=
       (SELECT authz.has_permission('encounter.write', p_organization_id))
    OR (SELECT authz.has_permission('observation.write', p_organization_id));

  RETURN jsonb_build_object(
    'overview',   true,
    'reception',  (SELECT authz.has_permission('encounter.write', p_organization_id))
                    OR (SELECT authz.has_permission('patient.register', p_organization_id)),
    'queue',      (SELECT authz.has_permission('appointment.write', p_organization_id)),
    'schedule',   (SELECT authz.has_permission('availability.write', p_organization_id)
                      OR authz.has_permission('appointment.write', p_organization_id)),
    'worklist',   v_clinical,
    'patients',   v_clinical,
    'visits',     v_clinical,
    'billing',    (SELECT authz.has_permission('billing.manage', p_organization_id)),
    'rails',      (SELECT authz.has_permission('billing.manage', p_organization_id)),
    'lab',        EXISTS (
                    SELECT 1 FROM public.facility_memberships fm
                     WHERE fm.user_id = v_uid
                       AND fm.facility_id = p_organization_id
                       AND fm.role IN ('lab_technician', 'lab_admin')
                       AND fm.valid_from <= now()
                       AND (fm.valid_until IS NULL OR fm.valid_until > now())
                  ),
    'pharmacy',   EXISTS (
                    SELECT 1 FROM public.facility_memberships fm
                     WHERE fm.user_id = v_uid
                       AND fm.facility_id = p_organization_id
                       AND fm.role = 'pharmacist'
                       AND fm.valid_from <= now()
                       AND (fm.valid_until IS NULL OR fm.valid_until > now())
                  ),
    'merge',      (SELECT authz.has_permission('patient.merge', p_organization_id)),
    'operations', (SELECT authz.has_permission('staff.manage', p_organization_id)),
    'sessions',   true,
    'outbox',     true
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_my_dashboard_capabilities(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_dashboard_capabilities(uuid) TO authenticated;

-- G-52: Facility freeze/unfreeze separation of duties
ALTER TABLE public.facility_freezes ADD COLUMN IF NOT EXISTS frozen_by_role text;

CREATE OR REPLACE FUNCTION public.api_set_facility_freeze(
  p_organization_id uuid,
  p_frozen          boolean,
  p_reason          text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid           uuid := (SELECT auth.uid());
  v_is_super      boolean;
  v_is_fac_admin  boolean;
  v_existing      public.facility_freezes;
  v_aal           text;
  v_approval_id   uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) OR p_organization_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_is_super := authz.has_super_admin_access(v_uid, p_organization_id) AND EXISTS (
    SELECT 1 FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid AND fm.role = 'super_admin'
       AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
  );

  v_is_fac_admin := (SELECT authz.has_permission('staff.manage', p_organization_id)
                     AND authz.current_role_at(p_organization_id) IN ('clinic_admin', 'hospital_admin'));

  IF NOT (v_is_super OR v_is_fac_admin) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF NOT p_frozen THEN
    SELECT * INTO v_existing FROM public.facility_freezes WHERE organization_id = p_organization_id;
    IF FOUND AND v_existing.frozen AND v_existing.frozen_by_role = 'super_admin' THEN
      v_aal := coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', '');
      IF NOT v_is_super OR v_aal <> 'aal2' THEN
        RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
      END IF;
      SELECT pa.id INTO v_approval_id
        FROM authz.pending_approvals pa
       WHERE pa.action = 'unfreeze_facility'
         AND pa.organization_id = p_organization_id
         AND pa.status = 'approved'
       ORDER BY pa.approved_at DESC
       LIMIT 1;
      IF v_approval_id IS NULL THEN
        RAISE EXCEPTION 'approval_required' USING ERRCODE = 'P0001';
      END IF;
      UPDATE authz.pending_approvals SET status = 'executed' WHERE id = v_approval_id;
    END IF;
  END IF;

  IF p_frozen AND coalesce(length(trim(p_reason)), 0) = 0 THEN
    RAISE EXCEPTION 'freeze_reason_required' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.facility_freezes
    (organization_id, frozen, reason, frozen_by, frozen_by_role)
  VALUES
    (p_organization_id, p_frozen, p_reason, v_uid,
     CASE WHEN v_is_super THEN 'super_admin' ELSE authz.current_role_at(p_organization_id) END)
  ON CONFLICT (organization_id) DO UPDATE
    SET frozen         = excluded.frozen,
        reason         = excluded.reason,
        frozen_by      = CASE WHEN excluded.frozen THEN excluded.frozen_by ELSE public.facility_freezes.frozen_by END,
        frozen_by_role = CASE WHEN excluded.frozen THEN excluded.frozen_by_role ELSE public.facility_freezes.frozen_by_role END,
        frozen_at      = CASE WHEN excluded.frozen THEN now() ELSE public.facility_freezes.frozen_at END,
        unfrozen_at    = CASE WHEN excluded.frozen THEN NULL ELSE now() END,
        unfrozen_by    = CASE WHEN excluded.frozen THEN NULL ELSE v_uid END;

  RETURN jsonb_build_object('organization_id', p_organization_id, 'frozen', p_frozen);
END;
$$;

REVOKE ALL ON FUNCTION public.api_set_facility_freeze(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_set_facility_freeze(uuid, boolean, text) TO authenticated;

-- ============================================================================
-- BUG-06 (G-85): admin_set_override / api_admin_set_override / clear_override
-- ============================================================================
ALTER TABLE authz.user_permission_overrides ADD COLUMN IF NOT EXISTS reason text;

DROP FUNCTION IF EXISTS authz.admin_set_override(uuid, text, text, uuid);
DROP FUNCTION IF EXISTS public.api_admin_set_override(uuid, text, text, uuid);
DROP FUNCTION IF EXISTS public.api_admin_set_override_unbudgeted(uuid, text, text, uuid);

CREATE OR REPLACE FUNCTION authz.admin_set_override(
  p_target_user_id uuid,
  p_permission     text,
  p_effect         text,
  p_facility_id    uuid DEFAULT NULL,
  p_reason         text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid := (SELECT auth.uid());
  v_is_super boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_effect NOT IN ('grant', 'deny') THEN
    RAISE EXCEPTION 'invalid_effect' USING ERRCODE = 'P0001';
  END IF;

  IF p_effect = 'deny' THEN
    v_is_super := p_facility_id IS NOT NULL
      AND authz.has_super_admin_access(v_uid, p_facility_id)
      AND EXISTS (
        SELECT 1 FROM public.facility_memberships fm
         WHERE fm.user_id = v_uid AND fm.role = 'super_admin'
           AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
      );
    IF NOT v_is_super OR NOT authz.can_admin_user(p_target_user_id) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    IF p_reason IS NULL OR length(btrim(p_reason)) < 10 THEN
      RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
    END IF;
    IF NOT authz.has_permission(p_permission, p_facility_id) THEN
      RAISE EXCEPTION 'cannot_deny_unheld_permission' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF NOT authz.can_admin_user(p_target_user_id) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    IF NOT authz.has_permission(p_permission, p_facility_id) THEN
      RAISE EXCEPTION 'cannot_grant_unheld_permission' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  INSERT INTO authz.user_permission_overrides (user_id, permission, effect, facility_id, granted_by, reason)
  VALUES (p_target_user_id, p_permission, p_effect, p_facility_id, v_uid, nullif(btrim(p_reason), ''))
  ON CONFLICT (user_id, permission, COALESCE(facility_id, '00000000-0000-0000-0000-000000000000'::uuid))
  DO UPDATE SET effect = EXCLUDED.effect, granted_by = EXCLUDED.granted_by, reason = EXCLUDED.reason, created_at = now();

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(p_facility_id), 'user_permission_overrides', p_target_user_id, 'INSERT',
          jsonb_build_object('permission', p_permission, 'effect', p_effect,
                             'facility_id', p_facility_id, 'reason', nullif(btrim(p_reason), '')));
END;
$$;

REVOKE ALL ON FUNCTION authz.admin_set_override(uuid, text, text, uuid, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_admin_set_override(
  p_target_user_id uuid,
  p_permission     text,
  p_effect         text,
  p_facility_id    uuid DEFAULT NULL,
  p_reason         text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM authz.rate_limit('staff_state_change', 300, 3600);
  PERFORM authz.admin_set_override(p_target_user_id, p_permission, p_effect, p_facility_id, p_reason);
END;
$$;

REVOKE ALL ON FUNCTION public.api_admin_set_override(uuid, text, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_admin_set_override(uuid, text, text, uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_admin_clear_override(
  p_target_user_id uuid,
  p_permission     text,
  p_facility_id    uuid DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid := (SELECT auth.uid());
  v_effect   text;
  v_is_super boolean;
BEGIN
  PERFORM authz.rate_limit('staff_state_change', 300, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT o.effect INTO v_effect
    FROM authz.user_permission_overrides o
   WHERE o.user_id = p_target_user_id
     AND o.permission = p_permission
     AND COALESCE(o.facility_id,   '00000000-0000-0000-0000-000000000000'::uuid)
       = COALESCE(p_facility_id, '00000000-0000-0000-0000-000000000000'::uuid);

  IF v_effect = 'deny' THEN
    v_is_super := p_facility_id IS NOT NULL
      AND authz.has_super_admin_access(v_uid, p_facility_id)
      AND EXISTS (
        SELECT 1 FROM public.facility_memberships fm
         WHERE fm.user_id = v_uid AND fm.role = 'super_admin'
           AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
      );
    IF NOT v_is_super OR NOT authz.can_admin_user(p_target_user_id) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF NOT authz.can_admin_user(p_target_user_id) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  DELETE FROM authz.user_permission_overrides
   WHERE user_id    = p_target_user_id
     AND permission = p_permission
     AND COALESCE(facility_id,   '00000000-0000-0000-0000-000000000000'::uuid)
       = COALESCE(p_facility_id, '00000000-0000-0000-0000-000000000000'::uuid);
END;
$$;

REVOKE ALL ON FUNCTION public.api_admin_clear_override(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_admin_clear_override(uuid, text, uuid) TO authenticated;

-- ============================================================================
-- BUG-09: Harden api_export_patient_record (active, rate_limit, vault/hidden,
--         category consent & Private-posture active-facility scoping)
-- ============================================================================
DROP FUNCTION IF EXISTS public.api_export_patient_record_unbudgeted(uuid);

CREATE OR REPLACE FUNCTION public.api_export_patient_record(p_patient_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid                   uuid := (SELECT auth.uid());
  v_root                  uuid := public.patient_root(p_patient_id);
  v_family                uuid[] := public.patient_ids(p_patient_id);
  v_patient               public.patients;
  v_is_self               boolean;
  v_open                  boolean;
  v_consent_whole         boolean;
  v_consent_encounters    boolean;
  v_consent_prescriptions boolean;
  v_consent_labs          boolean;
  v_active_facility       uuid;
  v_org_count             int;
  v_bundle                jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('record_export', 30, 3600);

  IF v_root IS NULL OR NOT authz.has_patient_access(v_root, NULL) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_patient FROM public.patients WHERE id = v_root;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_is_self := (SELECT authz.is_patient_self(v_root));

  IF NOT v_is_self THEN
    SELECT e.organization_id INTO v_active_facility
      FROM public.encounters e
     WHERE e.patient_id = ANY(v_family)
       AND e.status = 'in-progress'
       AND (SELECT authz.has_facility_access(e.organization_id))
     ORDER BY e.period_start DESC NULLS LAST
     LIMIT 1;

    IF v_active_facility IS NULL THEN
      SELECT count(*)::int, (array_agg(fm.facility_id))[1]
        INTO v_org_count, v_active_facility
        FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id IS NOT NULL
         AND fm.valid_from <= now()
         AND (fm.valid_until IS NULL OR fm.valid_until > now());
      IF v_org_count <> 1 THEN
        v_active_facility := NULL;
      END IF;
    END IF;

    v_open                  := (SELECT authz.has_open_posture_access(v_root));
    v_consent_whole         := (SELECT authz.has_category_consent(v_root, NULL));
    v_consent_encounters    := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(v_root, 'encounters'));
    v_consent_prescriptions := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(v_root, 'prescriptions'));
    v_consent_labs          := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(v_root, 'labs'));
  END IF;

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  SELECT jsonb_build_object(
    'format',      'wumi.patient-record/1',
    'exported_at', now(),
    'exported_by', v_uid,
    'patient', jsonb_build_object(
      'id',          v_patient.id,
      'app_id',      v_patient.app_id,
      'given_name',  v_patient.given_name,
      'family_name', v_patient.family_name,
      'gender',      v_patient.gender,
      'birth_date',  v_patient.birth_date,
      'phone',       v_patient.phone,
      'merged_from', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
                 'id', p.id, 'app_id', p.app_id, 'merged_at', p.merged_at)), '[]'::jsonb)
          FROM public.patients p
         WHERE p.merged_into = v_root)
    ),
    'identifiers', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
               'type', i.type, 'system', i.system,
               'value', authz.decrypt_phi(i.value_cipher),
               'verification_status', i.verification_status,
               'verified_at', i.verified_at)
             ORDER BY i.created_at), '[]'::jsonb)
        FROM public.patient_identifiers i
       WHERE i.patient_id = ANY(v_family)
    ),
    'encounters', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
               'id', e.id, 'status', e.status, 'class', e.class_code,
               'period_start', e.period_start, 'period_end', e.period_end,
               'diagnosis_display', e.diagnosis_display,
               'note', authz.decrypt_phi(e.note_cipher),
               'reason', authz.decrypt_phi(e.reason_narrative_cipher))
             ORDER BY e.period_start), '[]'::jsonb)
        FROM public.encounters e
       WHERE e.patient_id = ANY(v_family)
         AND (
           (v_is_self AND NOT authz.is_vault_blocked('encounter', e.id, v_root))
           OR (
             NOT v_is_self
             AND NOT authz.is_vault_blocked('encounter', e.id, v_root)
             AND NOT authz.is_provider_hidden('encounter', e.id, v_root)
             AND (v_consent_encounters OR e.organization_id = v_active_facility)
           )
         )
    ),
    'observations', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
               'id', o.id, 'encounter_id', o.encounter_id, 'status', o.status,
               'code_system', o.code_system, 'code', o.code_code, 'display', o.code_display,
               'value_type', o.value_type,
               'value_quantity', o.value_quantity, 'value_unit', o.value_unit,
               'value_string', o.value_string, 'value_integer', o.value_integer,
               'value_boolean', o.value_boolean,
               'reference_range_low', o.reference_range_low,
               'reference_range_high', o.reference_range_high,
               'interpretation', o.interpretation,
               'effective_time', o.effective_time)
             ORDER BY o.effective_time), '[]'::jsonb)
        FROM public.observations o
       WHERE o.patient_id = ANY(v_family)
         AND o.status <> 'entered-in-error'
         AND (
           (v_is_self AND NOT authz.is_vault_blocked('observation', o.id, v_root))
           OR (
             NOT v_is_self
             AND NOT authz.is_vault_blocked('observation', o.id, v_root)
             AND NOT authz.is_provider_hidden('observation', o.id, v_root)
             AND (v_consent_labs OR o.organization_id = v_active_facility
                  OR authz.ordered_by_report(o.diagnostic_report_id))
           )
         )
    ),
    'service_requests', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
               'id', s.id, 'status', s.status,
               'code_system', s.code_system, 'code', s.code_code, 'display', s.code_display,
               'authored_on', s.authored_on,
               'note', authz.decrypt_phi(s.note_cipher))
             ORDER BY s.authored_on), '[]'::jsonb)
        FROM public.service_requests s
       WHERE s.patient_id = ANY(v_family)
         AND (
           v_is_self
           OR (v_consent_labs OR s.organization_id = v_active_facility)
         )
    ),
    'medication_requests', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
               'id', m.id, 'status', m.status,
               'code_system', m.medication_code_system,
               'code', m.medication_code_code, 'display', m.medication_code_display,
               'authored_on', m.authored_on,
               'dose_quantity', m.dose_quantity, 'dose_unit', m.dose_unit,
               'route', m.route, 'frequency', m.frequency, 'duration_days', m.duration_days,
               'instruction', authz.decrypt_phi(m.dosage_instruction_narrative_cipher))
             ORDER BY m.authored_on), '[]'::jsonb)
        FROM public.medication_requests m
       WHERE m.patient_id = ANY(v_family)
         AND (
           (v_is_self AND NOT authz.is_vault_blocked('medication_request', m.id, v_root))
           OR (
             NOT v_is_self
             AND NOT authz.is_vault_blocked('medication_request', m.id, v_root)
             AND NOT authz.is_provider_hidden('medication_request', m.id, v_root)
             AND (v_consent_prescriptions OR m.organization_id = v_active_facility)
           )
         )
    ),
    'invoices', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
               'id', v.id, 'number', v.number, 'status', v.status,
               'currency', v.currency, 'total', v.total,
               'amount_paid', v.amount_paid, 'issued_at', v.issued_at)
             ORDER BY v.issued_at), '[]'::jsonb)
        FROM public.invoices v
       WHERE v.patient_id = ANY(v_family)
         AND (v_is_self OR v.organization_id = v_active_facility)
    ),
    'consents', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
               'category', c.category, 'status', c.status, 'purpose', c.purpose,
               'granted_at', c.created_at, 'expires_at', c.expires_at)
             ORDER BY c.created_at), '[]'::jsonb)
        FROM public.consents c
       WHERE c.patient_id = ANY(v_family)
    ),
    'privacy_notice', (
      SELECT jsonb_build_object('version', pc.privacy_notice_version, 'consented_at', pc.consented_at)
        FROM public.pdpb_consents pc
       WHERE pc.user_id = v_patient.user_id
       ORDER BY pc.consented_at DESC
       LIMIT 1
    )
  ) INTO v_bundle;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(v_active_facility), 'patient_record_export', v_root, 'EXPORT',
          jsonb_build_object('op', 'export_patient_record', 'format', 'wumi.patient-record/1'));

  RETURN v_bundle;
END;
$$;

REVOKE ALL ON FUNCTION public.api_export_patient_record(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_export_patient_record(uuid) TO authenticated;

-- ============================================================================
-- BUG-12 (SQL): Exclude entered-in-error & flag is_provisional in
--               api_get_clinician_summary and api_get_my_timeline; fix LIMIT 1.
-- ============================================================================
DROP FUNCTION IF EXISTS public.api_get_clinician_summary_unbudgeted(uuid, uuid, text);
DROP FUNCTION IF EXISTS public.api_get_clinician_summary(uuid, uuid, text);

CREATE OR REPLACE FUNCTION public.api_get_clinician_summary(
  p_patient_id      uuid,
  p_correlation_id  uuid DEFAULT NULL,
  p_purpose         text DEFAULT 'TREAT',
  p_organization_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid                   uuid := (SELECT auth.uid());
  v_skip_audit            boolean := false;
  v_active_facility       uuid;
  v_org_count             int;
  v_open                  boolean;
  v_consent_whole         boolean;
  v_consent_encounters    boolean;
  v_consent_prescriptions boolean;
  v_consent_labs          boolean;
  v_summary               jsonb;
  v_timeline              jsonb;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.has_patient_access(p_patient_id, NULL)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_correlation_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM authz.audit_log al
     WHERE al.action = 'READ'
       AND al.table_name = 'patients'
       AND al.row_pk = p_patient_id
       AND al.new_data ->> 'correlation_id' = p_correlation_id::text
  ) THEN
    v_skip_audit := true;
  END IF;

  IF NOT v_skip_audit THEN
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (
      v_uid,
      (SELECT authz.current_role_at(p_organization_id)),
      'patients',
      p_patient_id,
      'READ',
      jsonb_build_object(
        'op',             'clinician_summary',
        'purpose',        p_purpose,
        'correlation_id', COALESCE(p_correlation_id, gen_random_uuid())::text
      )
    );
  END IF;

  IF p_organization_id IS NOT NULL THEN
    v_active_facility := p_organization_id;
  ELSE
    SELECT e.organization_id INTO v_active_facility
      FROM public.encounters e
     WHERE e.patient_id = p_patient_id
       AND e.status = 'in-progress'
       AND (SELECT authz.has_facility_access(e.organization_id))
     ORDER BY e.period_start DESC NULLS LAST
     LIMIT 1;

    IF v_active_facility IS NULL THEN
      SELECT count(*)::int, (array_agg(fm.facility_id))[1]
        INTO v_org_count, v_active_facility
        FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id IS NOT NULL
         AND fm.valid_from <= now()
         AND (fm.valid_until IS NULL OR fm.valid_until > now());
      IF v_org_count <> 1 THEN
        v_active_facility := NULL;
      END IF;
    END IF;
  END IF;

  v_open                  := (SELECT authz.has_open_posture_access(p_patient_id));
  v_consent_whole         := (SELECT authz.has_category_consent(p_patient_id, NULL));
  v_consent_encounters    := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(p_patient_id, 'encounters'));
  v_consent_prescriptions := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(p_patient_id, 'prescriptions'));
  v_consent_labs          := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(p_patient_id, 'labs'));

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  SELECT jsonb_build_object(
    'allergies', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'id',                  a.id,
               'code_system',         a.code_system,
               'code_code',           a.code_code,
               'code_display',        a.code_display,
               'clinical_status',     a.clinical_status,
               'verification_status', a.verification_status,
               'asserter',            a.asserter,
               'recorded_date',       a.recorded_date
             ) ORDER BY a.recorded_date DESC), '[]'::jsonb)
        FROM public.allergy_intolerances a
       WHERE a.patient_id = p_patient_id
         AND NOT authz.is_provider_hidden('allergy', a.id, p_patient_id)
         AND (
           v_consent_whole
           OR v_open
           OR a.asserter = 'patient'
           OR (SELECT e.organization_id FROM public.encounters e WHERE e.id = a.source_encounter_id) = v_active_facility
         )
    ),
    'active_problems', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'id',                  c.id,
               'code_system',         c.code_system,
               'code_code',           c.code_code,
               'code_display',        c.code_display,
               'clinical_status',     c.clinical_status,
               'verification_status', c.verification_status,
               'asserter',            c.asserter,
               'recorded_date',       c.recorded_date
             ) ORDER BY c.recorded_date DESC), '[]'::jsonb)
        FROM public.conditions c
       WHERE c.patient_id = p_patient_id
         AND c.clinical_status IN ('active', 'recurrence', 'relapse')
         AND NOT authz.is_provider_hidden('condition', c.id, p_patient_id)
         AND (
           v_consent_encounters
           OR c.asserter = 'patient'
           OR (SELECT e.organization_id FROM public.encounters e WHERE e.id = c.source_encounter_id) = v_active_facility
         )
    ),
    'current_medications', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'id',                      m.id,
               'medication_code_system',  m.medication_code_system,
               'medication_code_code',    m.medication_code_code,
               'medication_code_display', m.medication_code_display,
               'status',                  m.status,
               'authored_on',             m.authored_on
             ) ORDER BY m.authored_on DESC), '[]'::jsonb)
        FROM public.medication_requests m
       WHERE m.patient_id = p_patient_id
         AND m.status = 'active'
         AND NOT authz.is_provider_hidden('medication_request', m.id, p_patient_id)
         AND (v_consent_prescriptions OR m.organization_id = v_active_facility)
    ),
    'recent_results', (
      SELECT COALESCE(jsonb_agg(item ORDER BY occurred_at DESC NULLS LAST), '[]'::jsonb)
      FROM (
        SELECT o.effective_time AS occurred_at,
               jsonb_build_object(
                 'kind',           'observation',
                 'id',             o.id,
                 'code_display',   o.code_display,
                 'value_type',     o.value_type,
                 'value_quantity', o.value_quantity,
                 'value_unit',     o.value_unit,
                 'value_string',   o.value_string,
                 'interpretation', o.interpretation,
                 'range_low',      o.reference_range_low,
                 'range_high',     o.reference_range_high,
                 'range_unit',     o.reference_range_unit,
                 'status',         o.status,
                 'is_provisional', (o.status IN ('registered', 'preliminary')),
                 'effective_time', o.effective_time
               ) AS item
          FROM public.observations o
         WHERE o.patient_id = p_patient_id
           AND o.status <> 'entered-in-error'
           AND NOT authz.is_provider_hidden('observation', o.id, p_patient_id)
           AND (v_consent_labs OR o.organization_id = v_active_facility
                OR authz.ordered_by_report(o.diagnostic_report_id))
        UNION ALL
        SELECT COALESCE(d.effective_time, d.issued_at),
               jsonb_build_object(
                 'kind',           'diagnostic_report',
                 'id',             d.id,
                 'code_display',   d.code_display,
                 'status',         d.status,
                 'is_provisional', (d.status IN ('registered', 'partial', 'preliminary')),
                 'effective_time', COALESCE(d.effective_time, d.issued_at)
               )
          FROM public.diagnostic_reports d
         WHERE d.patient_id = p_patient_id
           AND d.status <> 'entered-in-error'
           AND NOT authz.is_provider_hidden('diagnostic_report', d.id, p_patient_id)
           AND (v_consent_labs OR d.organization_id = v_active_facility
                OR authz.ordered_by_caller(d.service_request_id))
         ORDER BY occurred_at DESC NULLS LAST
         LIMIT 8
      ) recent
    )
  ) INTO v_summary;

  SELECT COALESCE(jsonb_agg(item ORDER BY occurred_at DESC NULLS LAST), '[]'::jsonb)
  INTO v_timeline
  FROM (
    SELECT e.period_start AS occurred_at,
           jsonb_build_object(
             'entry_type',  'encounter',
             'resource_id', e.id,
             'occurred_at', e.period_start,
             'title',       COALESCE(NULLIF(e.diagnosis_display, ''), e.class_code, 'Visit'),
             'facility_id', e.organization_id,
             'status',      e.status
           ) AS item
      FROM public.encounters e
     WHERE e.patient_id = p_patient_id
       AND NOT authz.is_provider_hidden('encounter', e.id, p_patient_id)
       AND (v_consent_encounters OR e.organization_id = v_active_facility)

    UNION ALL
    SELECT COALESCE(d.effective_time, d.issued_at),
           jsonb_build_object(
             'entry_type',     'diagnostic_report',
             'resource_id',    d.id,
             'occurred_at',    COALESCE(d.effective_time, d.issued_at),
             'title',          COALESCE(NULLIF(d.code_display, ''), 'Report'),
             'facility_id',    d.organization_id,
             'status',         d.status,
             'is_provisional', (d.status IN ('registered', 'partial', 'preliminary'))
           )
      FROM public.diagnostic_reports d
     WHERE d.patient_id = p_patient_id
       AND d.status <> 'entered-in-error'
       AND NOT authz.is_provider_hidden('diagnostic_report', d.id, p_patient_id)
       AND (v_consent_labs OR d.organization_id = v_active_facility
            OR authz.ordered_by_caller(d.service_request_id))

    UNION ALL
    SELECT m.authored_on,
           jsonb_build_object(
             'entry_type',  'medication_request',
             'resource_id', m.id,
             'occurred_at', m.authored_on,
             'title',       COALESCE(NULLIF(m.medication_code_display, ''), 'Prescription'),
             'facility_id', m.organization_id,
             'status',      m.status
           )
      FROM public.medication_requests m
     WHERE m.patient_id = p_patient_id
       AND NOT authz.is_provider_hidden('medication_request', m.id, p_patient_id)
       AND (v_consent_prescriptions OR m.organization_id = v_active_facility)

    UNION ALL
    SELECT o.effective_time,
           jsonb_build_object(
             'entry_type',     'observation',
             'resource_id',    o.id,
             'occurred_at',    o.effective_time,
             'title',          COALESCE(NULLIF(o.code_display, ''), 'Observation'),
             'facility_id',    o.organization_id,
             'status',         o.status,
             'is_provisional', (o.status IN ('registered', 'preliminary'))
           )
      FROM public.observations o
     WHERE o.patient_id = p_patient_id
       AND o.status <> 'entered-in-error'
       AND NOT authz.is_provider_hidden('observation', o.id, p_patient_id)
       AND (v_consent_labs OR o.organization_id = v_active_facility
            OR authz.ordered_by_report(o.diagnostic_report_id))

    ORDER BY occurred_at DESC NULLS LAST
    LIMIT 50
  ) feed;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN jsonb_build_object(
    'summary',  v_summary,
    'timeline', v_timeline,
    'access',   jsonb_build_object(
      'posture',                (SELECT p.record_sharing_posture FROM public.patients p WHERE p.id = p_patient_id),
      'open_widened',           v_open,
      'active_facility',        v_active_facility,
      'consent_whole',          v_consent_whole,
      'consent_encounters',     v_consent_encounters,
      'consent_prescriptions',  v_consent_prescriptions,
      'consent_labs',           v_consent_labs
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_clinician_summary(uuid, uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_clinician_summary(uuid, uuid, text, uuid) TO authenticated;

-- ============================================================================
-- BUG-24 (ADR-0012) + BUG-12: Timeline, lookup, merged-patient triggers, merge
-- ============================================================================
DROP FUNCTION IF EXISTS public.api_get_my_timeline_unbudgeted(text[], timestamptz, timestamptz, uuid, int, int);

CREATE OR REPLACE FUNCTION public.api_get_my_timeline(
  p_types       text[]      DEFAULT NULL,
  p_from        timestamptz DEFAULT NULL,
  p_to          timestamptz DEFAULT NULL,
  p_facility_id uuid        DEFAULT NULL,
  p_limit       int         DEFAULT 50,
  p_offset      int         DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_family     uuid[];
  v_out        jsonb;
BEGIN
  PERFORM authz.rate_limit('patient_self_read', 300, 3600);

  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT public.patient_root(p.id) INTO v_patient_id
    FROM public.patients p WHERE p.user_id = v_uid
   LIMIT 1;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;
  v_family := public.patient_ids(v_patient_id);

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  WITH feed AS (
    SELECT
      'encounter'::text                                            AS entry_type,
      e.id                                                          AS resource_id,
      e.period_start                                                AS occurred_at,
      COALESCE(NULLIF(e.diagnosis_display, ''), e.class_code, 'Visit') AS title,
      authz.decrypt_phi(e.note_cipher)                              AS narrative,
      e.organization_id                                             AS facility_id,
      e.status                                                      AS status,
      false                                                         AS is_provisional,
      false                                                         AS is_self_authored,
      false                                                         AS is_vaulted,
      EXISTS(SELECT 1 FROM public.vault_items vi
              WHERE vi.patient_id = ANY(v_family)
                AND vi.resource_type = 'encounter'
                AND vi.resource_id = e.id)                          AS is_vault_member
    FROM public.encounters e
    WHERE e.patient_id = ANY(v_family)
      AND NOT authz.is_vault_blocked('encounter', e.id, v_patient_id)

    UNION ALL
    SELECT
      'diagnostic_report'::text,
      d.id,
      COALESCE(d.effective_time, d.issued_at),
      COALESCE(NULLIF(d.code_display, ''), 'Report'),
      authz.decrypt_phi(d.conclusion_cipher),
      d.organization_id,
      d.status,
      (d.status IN ('registered', 'partial', 'preliminary')),
      false,
      false,
      EXISTS(SELECT 1 FROM public.vault_items vi
              WHERE vi.patient_id = ANY(v_family)
                AND vi.resource_type = 'diagnostic_report'
                AND vi.resource_id = d.id)
    FROM public.diagnostic_reports d
    WHERE d.patient_id = ANY(v_family)
      AND d.status <> 'entered-in-error'
      AND NOT authz.is_vault_blocked('diagnostic_report', d.id, v_patient_id)

    UNION ALL
    SELECT
      'medication_request'::text,
      m.id,
      m.authored_on,
      COALESCE(NULLIF(m.medication_code_display, ''), 'Prescription'),
      authz.decrypt_phi(m.note_cipher),
      m.organization_id,
      m.status,
      false,
      false,
      false,
      EXISTS(SELECT 1 FROM public.vault_items vi
              WHERE vi.patient_id = ANY(v_family)
                AND vi.resource_type = 'medication_request'
                AND vi.resource_id = m.id)
    FROM public.medication_requests m
    WHERE m.patient_id = ANY(v_family)
      AND NOT authz.is_vault_blocked('medication_request', m.id, v_patient_id)

    UNION ALL
    SELECT
      'observation'::text,
      o.id,
      o.effective_time,
      COALESCE(NULLIF(o.code_display, ''), 'Observation'),
      authz.decrypt_phi(o.note_cipher),
      o.organization_id,
      o.status,
      (o.status IN ('registered', 'preliminary')),
      false,
      false,
      EXISTS(SELECT 1 FROM public.vault_items vi
              WHERE vi.patient_id = ANY(v_family)
                AND vi.resource_type = 'observation'
                AND vi.resource_id = o.id)
    FROM public.observations o
    WHERE o.patient_id = ANY(v_family)
      AND o.status <> 'entered-in-error'
      AND NOT authz.is_vault_blocked('observation', o.id, v_patient_id)

    UNION ALL
    SELECT
      'service_request'::text,
      sr.id,
      sr.authored_on,
      COALESCE(NULLIF(sr.code_display, ''), 'Requested test'),
      NULL::text,
      sr.organization_id,
      sr.status,
      false,
      false,
      false,
      false
    FROM public.service_requests sr
    WHERE sr.patient_id = ANY(v_family)
      AND sr.fulfillment_actor = 'patient'
      AND sr.status IN ('active', 'draft', 'on-hold')

    UNION ALL
    SELECT
      'medication_dispense'::text,
      md.id,
      COALESCE(md.handed_over_at, md.created_at),
      COALESCE(NULLIF(md.dispensed_brand_text, ''),
               NULLIF(mr.medication_code_display, ''),
               'Medication dispensed'),
      NULL::text,
      md.organization_id,
      md.status,
      false,
      false,
      false,
      false
    FROM public.medication_dispenses md
    LEFT JOIN public.medication_requests mr ON mr.id = md.medication_request_id
    WHERE md.patient_id = ANY(v_family)
      AND md.status <> 'entered-in-error'
      AND NOT authz.is_vault_blocked('medication_request', md.medication_request_id, v_patient_id)

    UNION ALL
    SELECT
      vi.resource_type                                              AS entry_type,
      vi.resource_id                                                AS resource_id,
      CASE vi.resource_type
        WHEN 'encounter'          THEN (SELECT e.period_start   FROM public.encounters e          WHERE e.id = vi.resource_id)
        WHEN 'diagnostic_report'  THEN (SELECT COALESCE(d.effective_time, d.issued_at) FROM public.diagnostic_reports d WHERE d.id = vi.resource_id)
        WHEN 'medication_request' THEN (SELECT m.authored_on    FROM public.medication_requests m WHERE m.id = vi.resource_id)
        WHEN 'observation'        THEN (SELECT o.effective_time FROM public.observations o         WHERE o.id = vi.resource_id)
        ELSE NULL
      END                                                           AS occurred_at,
      'Protected record'::text                                      AS title,
      NULL::text                                                    AS narrative,
      NULL::uuid                                                    AS facility_id,
      NULL::text                                                    AS status,
      false                                                         AS is_provisional,
      false                                                         AS is_self_authored,
      true                                                          AS is_vaulted,
      true                                                          AS is_vault_member
    FROM public.vault_items vi
    WHERE vi.patient_id = ANY(v_family)
      AND vi.resource_type IN ('encounter', 'diagnostic_report', 'medication_request', 'observation')
      AND NOT authz.has_live_vault_grant(v_patient_id)
  )
  SELECT COALESCE(jsonb_agg(row_to_json(f)::jsonb ORDER BY f.occurred_at DESC NULLS LAST), '[]'::jsonb)
  INTO v_out
  FROM (
    SELECT *
    FROM feed
    WHERE (p_types       IS NULL OR entry_type  = ANY(p_types))
      AND (p_from        IS NULL OR occurred_at >= p_from)
      AND (p_to          IS NULL OR occurred_at <= p_to)
      AND (p_facility_id IS NULL OR facility_id  = p_facility_id)
    ORDER BY occurred_at DESC NULLS LAST
    LIMIT  GREATEST(p_limit, 0)
    OFFSET GREATEST(p_offset, 0)
  ) f;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_my_timeline(text[], timestamptz, timestamptz, uuid, int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_timeline(text[], timestamptz, timestamptz, uuid, int, int) TO authenticated;

-- Attach refuse_write_to_merged_patient() triggers to child clinical tables.
DROP TRIGGER IF EXISTS observations_refuse_merged_patient ON public.observations;
CREATE TRIGGER observations_refuse_merged_patient
  BEFORE INSERT OR UPDATE ON public.observations
  FOR EACH ROW EXECUTE FUNCTION authz.refuse_write_to_merged_patient();

DROP TRIGGER IF EXISTS diagnostic_reports_refuse_merged_patient ON public.diagnostic_reports;
CREATE TRIGGER diagnostic_reports_refuse_merged_patient
  BEFORE INSERT OR UPDATE ON public.diagnostic_reports
  FOR EACH ROW EXECUTE FUNCTION authz.refuse_write_to_merged_patient();

DROP TRIGGER IF EXISTS service_requests_refuse_merged_patient ON public.service_requests;
CREATE TRIGGER service_requests_refuse_merged_patient
  BEFORE INSERT OR UPDATE ON public.service_requests
  FOR EACH ROW EXECUTE FUNCTION authz.refuse_write_to_merged_patient();

DROP TRIGGER IF EXISTS medication_requests_refuse_merged_patient ON public.medication_requests;
CREATE TRIGGER medication_requests_refuse_merged_patient
  BEFORE INSERT OR UPDATE ON public.medication_requests
  FOR EACH ROW EXECUTE FUNCTION authz.refuse_write_to_merged_patient();

-- api_lookup_patient resolves patient_root()
DROP FUNCTION IF EXISTS public.api_lookup_patient_unbudgeted(text, text);

CREATE OR REPLACE FUNCTION public.api_lookup_patient(
  p_cnic       text DEFAULT NULL,
  p_card_token text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid := (SELECT auth.uid());
  v_org        uuid;
  v_org_count  int;
  v_patient_id uuid;
  v_root       uuid;
  v_out        jsonb;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT count(*)::int, (array_agg(fm.facility_id))[1]
    INTO v_org_count, v_org
    FROM public.facility_memberships fm
   WHERE fm.user_id = v_uid
     AND fm.valid_from <= now()
     AND (fm.valid_until IS NULL OR fm.valid_until > now());
  IF v_org_count = 1 THEN
    NULL;
  ELSE
    v_org := NULL;
  END IF;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF (p_cnic IS NULL AND p_card_token IS NULL)
     OR (p_cnic IS NOT NULL AND p_card_token IS NOT NULL) THEN
    RAISE EXCEPTION 'invalid_lookup_input' USING ERRCODE = 'P0001';
  END IF;

  IF p_cnic IS NOT NULL AND NOT (p_cnic ~ '^\d{13}$') THEN
    RAISE EXCEPTION 'invalid_cnic' USING ERRCODE = 'P0001';
  END IF;

  IF p_card_token IS NOT NULL THEN
    SELECT p.id INTO v_patient_id
      FROM public.patients p
     WHERE p.card_token = p_card_token
     LIMIT 1;
  ELSE
    SELECT pi.patient_id INTO v_patient_id
      FROM public.patient_identifiers pi
     WHERE pi.type = 'cnic'
       AND pi.value_bidx = authz.cnic_blind_index(p_cnic)
     LIMIT 1;
  END IF;

  IF v_patient_id IS NULL THEN
    RETURN jsonb_build_object('found', false);
  END IF;

  v_root := public.patient_root(v_patient_id);

  SELECT jsonb_build_object(
    'found',       true,
    'patient_id',  p.id,
    'app_id',      p.app_id,
    'given_name',  p.given_name,
    'family_name', p.family_name,
    'gender',      p.gender,
    'birth_date',  p.birth_date,
    'photo_path',  p.fhir_extensions ->> 'photo_path',
    'claim_state', CASE WHEN p.user_id IS NULL THEN 'unclaimed' ELSE 'already_active' END
  )
  INTO v_out
  FROM public.patients p
  WHERE p.id = v_root;

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_lookup_patient(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_lookup_patient(text, text) TO authenticated;

-- api_merge_patient: is_active + DB-11 + deterministic UUID FOR UPDATE locking
CREATE OR REPLACE FUNCTION public.api_merge_patient(
  p_duplicate_id uuid,
  p_survivor_id  uuid,
  p_reason       text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid   uuid := (SELECT auth.uid());
  v_first uuid;
  v_second uuid;
  v_dup   public.patients;
  v_surv  public.patients;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_duplicate_id IS NULL OR p_survivor_id IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF p_duplicate_id = p_survivor_id THEN
    RAISE EXCEPTION 'merge_self' USING ERRCODE = 'P0001';
  END IF;

  -- Deterministic lock order to prevent deadlocks under concurrent merge.
  v_first  := least(p_duplicate_id, p_survivor_id);
  v_second := greatest(p_duplicate_id, p_survivor_id);
  PERFORM 1 FROM public.patients WHERE id = v_first FOR UPDATE;
  PERFORM 1 FROM public.patients WHERE id = v_second FOR UPDATE;

  SELECT * INTO v_dup FROM public.patients WHERE id = p_duplicate_id;
  SELECT * INTO v_surv FROM public.patients WHERE id = p_survivor_id;

  IF v_dup.id IS NULL OR v_surv.id IS NULL OR NOT (
    (v_dup.managing_organization IS NOT NULL
       AND (SELECT authz.has_permission('patient.merge', v_dup.managing_organization))
       AND (v_surv.managing_organization IS NULL
            OR v_surv.managing_organization = v_dup.managing_organization))
    OR
    (v_surv.managing_organization IS NOT NULL
       AND (SELECT authz.has_permission('patient.merge', v_surv.managing_organization))
       AND (v_dup.managing_organization IS NULL
            OR v_dup.managing_organization = v_surv.managing_organization))
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF coalesce(btrim(p_reason), '') = '' THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;
  IF v_dup.merged_into IS NOT NULL OR v_surv.merged_into IS NOT NULL THEN
    RAISE EXCEPTION 'patient_merged' USING ERRCODE = 'P0001';
  END IF;
  IF v_dup.user_id IS NOT NULL AND v_surv.user_id IS NOT NULL AND v_dup.user_id <> v_surv.user_id THEN
    RAISE EXCEPTION 'merge_two_claimed_records' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.patients
     SET merged_into  = p_survivor_id,
         merged_at    = now(),
         merged_by    = v_uid,
         merge_reason = btrim(p_reason),
         updated_at   = now()
   WHERE id = p_duplicate_id;

  RETURN jsonb_build_object('merged', true, 'duplicate_id', p_duplicate_id, 'survivor_id', p_survivor_id);
END;
$$;

REVOKE ALL ON FUNCTION public.api_merge_patient(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_merge_patient(uuid, uuid, text) TO authenticated;

-- api_find_patient_for_merge: is_active + DB-11
DROP FUNCTION IF EXISTS public.api_find_patient_for_merge_unbudgeted(text);

CREATE OR REPLACE FUNCTION public.api_find_patient_for_merge(p_app_id text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_row public.patients;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF coalesce(btrim(p_app_id), '') = '' THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_row FROM public.patients WHERE app_id = btrim(p_app_id);
  IF NOT FOUND OR NOT (SELECT authz.has_permission('patient.merge', v_row.managing_organization)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'id',           v_row.id,
    'app_id',       v_row.app_id,
    'given_name',   v_row.given_name,
    'family_name',  v_row.family_name,
    'gender',       v_row.gender,
    'birth_date',   v_row.birth_date,
    'merged_into',  v_row.merged_into,
    'claimed',      v_row.user_id IS NOT NULL
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_find_patient_for_merge(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_find_patient_for_merge(text) TO authenticated;

-- api_list_merged_into: aligned with patient.merge permission
DROP FUNCTION IF EXISTS public.api_list_merged_into_unbudgeted(uuid);

CREATE OR REPLACE FUNCTION public.api_list_merged_into(p_patient_id uuid)
RETURNS TABLE (
  merged_id       uuid,
  app_id          text,
  given_name      text,
  family_name     text,
  merged_at       timestamptz,
  merge_reason    text,
  merged_by       uuid,
  encounter_count integer
)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid  uuid := (SELECT auth.uid());
  v_root uuid := public.patient_root(p_patient_id);
  v_surv public.patients;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_surv FROM public.patients WHERE id = v_root;
  IF NOT FOUND OR NOT (
    (SELECT authz.has_permission('patient.merge', v_surv.managing_organization))
    OR (SELECT authz.has_patient_access(v_root))
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  RETURN QUERY
    SELECT p.id, p.app_id, p.given_name, p.family_name,
           p.merged_at, p.merge_reason, p.merged_by,
           (SELECT count(*)::integer FROM public.encounters e WHERE e.patient_id = p.id)
      FROM public.patients p
     WHERE p.merged_into = v_root
     ORDER BY p.merged_at DESC;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_merged_into(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_merged_into(uuid) TO authenticated;

-- ============================================================================
-- BUG-33 (G-32 / API-09): payment_idempotency + mandatory UUID key & full
--                          payload fingerprint validation in api_record_payment
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.payment_idempotency (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id     uuid NOT NULL REFERENCES public.facilities(id),
  idempotency_key     uuid NOT NULL,
  payload_fingerprint text NOT NULL,
  payment_id          uuid NOT NULL REFERENCES public.payments(id),
  created_at          timestamptz NOT NULL DEFAULT now(),
  UNIQUE (organization_id, idempotency_key)
);

ALTER TABLE public.payment_idempotency ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.payment_idempotency FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS payment_idempotency_audit ON public.payment_idempotency;
CREATE TRIGGER payment_idempotency_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.payment_idempotency
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE OR REPLACE FUNCTION public.api_record_payment(
  p_invoice_id      uuid,
  p_amount          numeric,
  p_method          text,
  p_reference       text DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $fn$
DECLARE
  v_uid         uuid;
  v_invoice     public.invoices;
  v_payment     public.payments;
  v_existing    public.payments;
  v_idem        public.payment_idempotency;
  v_key_uuid    uuid;
  v_fingerprint text;
  v_outstanding numeric(12, 2);
  v_rail        public.rails_entries;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Authority check BEFORE acquiring FOR UPDATE or validating key format.
  SELECT * INTO v_invoice FROM public.invoices WHERE id = p_invoice_id;
  IF v_invoice.id IS NULL
     OR NOT (SELECT authz.has_permission('billing.manage', v_invoice.organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_idempotency_key IS NULL
     OR btrim(p_idempotency_key) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RAISE EXCEPTION 'idempotency_key_required' USING ERRCODE = 'P0001';
  END IF;
  v_key_uuid := btrim(p_idempotency_key)::uuid;

  v_fingerprint := encode(extensions.digest(concat_ws('|',
    p_invoice_id::text,
    coalesce(p_amount::text, ''),
    coalesce(p_method, ''),
    coalesce(p_reference, '')
  ), 'sha256'), 'hex');

  SELECT * INTO v_invoice FROM public.invoices WHERE id = p_invoice_id FOR UPDATE;

  SELECT * INTO v_idem
    FROM public.payment_idempotency
   WHERE organization_id = v_invoice.organization_id
     AND idempotency_key = v_key_uuid;

  IF FOUND THEN
    IF v_idem.payload_fingerprint IS DISTINCT FROM v_fingerprint THEN
      RAISE EXCEPTION 'idempotency_key_reused' USING ERRCODE = 'P0001';
    END IF;
    SELECT * INTO v_existing FROM public.payments WHERE id = v_idem.payment_id;
    RETURN jsonb_build_object(
      'recorded', true, 'replayed', true,
      'id', v_existing.id, 'invoice_id', v_existing.invoice_id,
      'amount', v_existing.amount,
      'amount_paid', v_invoice.amount_paid,
      'outstanding', v_invoice.total - v_invoice.amount_paid,
      'status', v_invoice.status);
  END IF;

  IF v_invoice.status IN ('draft', 'void') THEN
    RETURN jsonb_build_object('recorded', false, 'reason', 'invoice_not_payable', 'status', v_invoice.status);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'invalid_amount' USING ERRCODE = 'P0001';
  END IF;

  v_outstanding := v_invoice.total - v_invoice.amount_paid;
  IF p_amount > v_outstanding THEN
    RETURN jsonb_build_object('recorded', false, 'reason', 'exceeds_outstanding',
                              'outstanding', v_outstanding);
  END IF;

  INSERT INTO public.payments (invoice_id, organization_id, amount, method, reference, received_by, idempotency_key)
  VALUES (p_invoice_id, v_invoice.organization_id, p_amount, p_method, p_reference, v_uid, v_key_uuid::text)
  RETURNING * INTO v_payment;

  INSERT INTO public.payment_idempotency (organization_id, idempotency_key, payload_fingerprint, payment_id)
  VALUES (v_invoice.organization_id, v_key_uuid, v_fingerprint, v_payment.id);

  UPDATE public.invoices
     SET amount_paid = amount_paid + p_amount, updated_at = now()
   WHERE id = p_invoice_id
  RETURNING * INTO v_invoice;

  UPDATE public.invoices
     SET status = authz.invoice_status_for(v_invoice), updated_at = now()
   WHERE id = p_invoice_id
  RETURNING * INTO v_invoice;

  v_rail := authz.accrue_rail_fee(v_payment.id);

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(v_invoice.organization_id)), 'payments', v_payment.id,
          'INSERT', jsonb_build_object('op', 'record_payment', 'invoice_id', p_invoice_id,
                                       'amount', p_amount, 'method', p_method,
                                       'idempotency_key', v_key_uuid::text,
                                       'rail_fee', v_rail.fee_amount));

  RETURN jsonb_build_object('recorded', true, 'id', v_payment.id, 'invoice_id', p_invoice_id,
                            'amount', p_amount, 'amount_paid', v_invoice.amount_paid,
                            'outstanding', v_invoice.total - v_invoice.amount_paid,
                            'status', v_invoice.status,
                            'rail_fee', v_rail.fee_amount);
END;
$fn$;

REVOKE ALL ON FUNCTION public.api_record_payment(uuid, numeric, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_record_payment(uuid, numeric, text, text, text) TO authenticated;
