-- FB-D53: a vaulted encounter is not readable through the visit RPC, even by its author.
CREATE OR REPLACE FUNCTION public.api_get_encounter_visit(p_encounter_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid         uuid := (SELECT auth.uid());
  v_e           public.encounters;
  v_out         jsonb;
  v_author_only boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  SELECT * INTO v_e FROM public.encounters WHERE id = p_encounter_id;
  IF NOT FOUND OR NOT (authz.has_patient_access(v_e.patient_id) OR authz.authored_encounter(p_encounter_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  -- FB-D53: the vault deny holds for every reader, the author included (0055); only a live vault grant lifts it.
  IF authz.is_vault_blocked('encounter', p_encounter_id, v_e.patient_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_author_only := authz.authored_encounter(p_encounter_id)
                   AND NOT authz.has_patient_access(v_e.patient_id);

  SELECT jsonb_build_object(
    'id',           v_e.id,
    'patient_id',   v_e.patient_id,
    'organization_id', v_e.organization_id,
    'status',       v_e.status,
    'class',        v_e.class_code,
    'period_start', v_e.period_start,
    'period_end',   v_e.period_end,
    'diagnosis',    COALESCE(v_e.diagnosis_display, (SELECT string_agg(btrim(d.code_code || ' ' || COALESCE(d.code_display, '')), '; ' ORDER BY d.rank, d.created_at) FROM public.encounter_diagnoses d WHERE d.encounter_id = v_e.id)),
    'note',         authz.decrypt_phi(v_e.note_cipher),
    'reason',       authz.decrypt_phi(v_e.reason_narrative_cipher),
    'recorded_by',  v_e.recorded_by,
    'is_author',    v_e.recorded_by = v_uid,
    'observations', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
               'code_system', o.code_system, 'code', o.code_code, 'display', o.code_display,
               'value_quantity', o.value_quantity, 'value_unit', o.value_unit,
               'value_string', o.value_string, 'interpretation', o.interpretation,
               'effective_time', o.effective_time) ORDER BY o.effective_time), '[]'::jsonb)
        FROM public.observations o
       WHERE o.encounter_id = p_encounter_id
         AND (NOT v_author_only OR o.organization_id = v_e.organization_id)
    ),
    'addenda', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
               'id', a.id, 'note', authz.decrypt_phi(a.note_cipher),
               'recorded_by', a.recorded_by, 'created_at', a.created_at)
             ORDER BY a.created_at), '[]'::jsonb)
        FROM public.encounter_addenda a
       WHERE a.encounter_id = p_encounter_id
         AND (NOT v_author_only OR a.recorded_by = v_e.recorded_by)
    )
  ) INTO v_out;

  RETURN v_out;
END;
$function$;
