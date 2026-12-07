-- The adolescent lock button always read "Enable" and always sent lock=true, so a teen could never see that
-- the lock was on or turn it off: the caregiver list never returned the lock fields the page reads.
create or replace function public.api_list_my_family_care()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_dependents jsonb;
  v_caregivers jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;

  -- Analytics checks proxy membership on the root ID. An old link on a
  -- merged chart alone confers no right to see the surviving chart.
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'relationship_id', r.id, 'patient_id', p.id, 'app_id', p.app_id,
    'full_name', btrim(concat_ws(' ', p.given_name, p.family_name)),
    'given_name', p.given_name, 'family_name', p.family_name, 'gender', p.gender,
    'birth_date', p.birth_date, 'relationship', r.relationship, 'can_manage_consents', r.can_manage_consents,
    'status', r.status, 'created_at', r.created_at
  ) ORDER BY r.created_at DESC, r.id), '[]'::jsonb)
  INTO v_dependents
  FROM public.patient_relationships AS r JOIN public.patients AS p ON p.id = r.patient_id
  WHERE r.proxy_user_id = v_uid AND r.status = 'active' AND p.merged_into IS NULL;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'relationship_id', r.id, 'proxy_user_id', r.proxy_user_id,
    'caregiver_name', coalesce(nullif(btrim(pr.display_name), ''), 'Caregiver'),
    'relationship', r.relationship, 'can_manage_consents', r.can_manage_consents,
    'adolescent_confidentiality_lock', r.adolescent_confidentiality_lock, 'confidential_categories', r.confidential_categories,
    'status', r.status, 'created_at', r.created_at
  ) ORDER BY r.created_at DESC, r.id), '[]'::jsonb)
  INTO v_caregivers
  FROM public.patient_relationships AS r
  LEFT JOIN public.profiles AS pr ON pr.id = r.proxy_user_id
  WHERE r.status = 'active' AND r.patient_id = (
    SELECT p.id FROM public.patients AS p
    WHERE p.user_id = v_uid AND p.merged_into IS NULL
    ORDER BY p.created_at, p.id LIMIT 1
  );

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  SELECT v_uid, (SELECT authz.current_role_at(NULL::uuid)), 'patients', d.patient_id, 'READ',
         jsonb_build_object('op', 'list_my_family_care')
  FROM jsonb_to_recordset(v_dependents) AS d(patient_id uuid);
  RETURN jsonb_build_object('dependents', v_dependents, 'caregivers', v_caregivers);
END;
$function$;

