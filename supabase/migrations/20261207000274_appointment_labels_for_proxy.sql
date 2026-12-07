-- A parent who booked for a dependent saw "Assigned Clinician" and no clinic on that visit: appointment
-- labels mirrored p_appointments_select from before the proxy clause was added to it. They now include it.
create or replace function public.api_get_appointment_labels_unbudgeted(p_appointment_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid    uuid;
  v_result jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_appointment_ids IS NULL OR cardinality(p_appointment_ids) = 0 THEN
    RETURN '{}'::jsonb;
  END IF;

  -- RAISE rather than truncate: a silently short answer renders as "this appointment has no
  -- doctor", which is a lie the caller cannot detect.
  IF cardinality(p_appointment_ids) > 200 THEN
    RAISE EXCEPTION 'too_many_ids' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_object_agg(sub.id::text, sub.obj), '{}'::jsonb)
  INTO v_result
  FROM (
    SELECT
      a.id,
      jsonb_build_object(
        'practitioner_label',     pf.display_name,
        'practitioner_specialty', (
          SELECT s.display
          FROM public.practitioner_specialties ps
          JOIN public.specialties s ON s.code = ps.specialty_code
          WHERE ps.practitioner_id = a.practitioner_id
          ORDER BY ps.is_primary DESC, s.display
          LIMIT 1
        ),
        'facility_label',         f.name,
        'facility_type',          f.type
      ) AS obj
    FROM public.appointments a
    LEFT JOIN public.practitioners pr ON pr.id = a.practitioner_id
    LEFT JOIN public.profiles     pf ON pf.id = pr.user_id
    LEFT JOIN public.facilities    f ON f.id = a.organization_id
    WHERE a.id = ANY (p_appointment_ids)
      -- p_appointments_select's own USING clause (…0116:214-221), minus the bypass flag (proxy clause included): the ids
      -- this labels are EXACTLY the ids the caller can already SELECT.
      AND (
            (SELECT authz.is_patient_self(a.patient_id))
            OR (SELECT authz.provider_sees_appointment(a.practitioner_id, a.organization_id))
            OR (SELECT authz.is_patient_proxy(a.patient_id))
          )
  ) sub;

  RETURN COALESCE(v_result, '{}'::jsonb);
END;
$function$;

