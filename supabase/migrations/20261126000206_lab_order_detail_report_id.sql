-- Include diagnostic_report_id in api_get_lab_order_detail_unbudgeted so lab/[orderId]
-- can load provisional draft observations without querying diagnostic_reports directly
-- (whose SELECT RLS requires wumi.bypass_audit_lock = 'true' or patient_self), and preserve
-- the rate-limited wrapper on api_get_lab_order_detail.

CREATE OR REPLACE FUNCTION public.api_get_lab_order_detail_unbudgeted(
  p_order_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_pid          uuid;
  v_accepted_org uuid;
  v_out          jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT sr.patient_id, sr.accepted_by_org
    INTO v_pid, v_accepted_org
  FROM public.service_requests sr
  WHERE sr.id = p_order_id
    AND sr.fulfillment_actor = 'lab';
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF v_accepted_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_accepted_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'patients',
    v_pid,
    'READ',
    jsonb_build_object('op', 'lab_order_detail', 'service_request_id', p_order_id)
  );

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  SELECT jsonb_build_object(
    'id',                   sr.id,
    'patient_app_id',       pt.app_id,
    'code_system',          sr.code_system,
    'code_code',            sr.code_code,
    'code_display',         sr.code_display,
    'priority',             sr.priority,
    'status',               sr.status,
    'authored_on',          sr.authored_on,
    'accepted_by_org',      sr.accepted_by_org,
    'diagnostic_report_id', (
      SELECT dr.id
      FROM public.diagnostic_reports dr
      WHERE dr.service_request_id = sr.id
      LIMIT 1
    ),
    'reason',               authz.decrypt_phi(sr.reason_narrative_cipher),
    'patient_age',          CASE WHEN pt.birth_date IS NULL THEN NULL
                                 ELSE EXTRACT(YEAR FROM age(pt.birth_date))::int END,
    'patient_sex',          pt.gender
  )
  INTO v_out
  FROM public.service_requests sr
  JOIN public.patients pt ON pt.id = sr.patient_id
  WHERE sr.id = p_order_id;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_lab_order_detail_unbudgeted(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_get_lab_order_detail(
  p_order_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM authz.rate_limit('staff_detail', 600, 3600);
  RETURN public.api_get_lab_order_detail_unbudgeted(p_order_id);
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_lab_order_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_lab_order_detail(uuid) TO authenticated;
