-- D137: emergency access opened the chart with no sign that it was emergency access or when it ends.
CREATE OR REPLACE FUNCTION public.api_get_clinician_summary(p_patient_id uuid, p_correlation_id uuid DEFAULT NULL::uuid, p_purpose text DEFAULT 'TREAT'::text, p_organization_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  IF p_organization_id IS NOT NULL AND authz.has_facility_access(p_organization_id) IS NOT TRUE THEN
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
         -- D66: a patient report a clinician has reconciled is shown once, as the clinician's copy
         AND NOT (a.asserter = 'patient' AND EXISTS (
           SELECT 1 FROM public.allergy_intolerances d
            WHERE d.derived_from_reported_id = a.id
              AND NOT authz.is_provider_hidden('allergy', d.id, p_patient_id)
              AND (v_consent_whole OR v_open
                   OR (SELECT e.organization_id FROM public.encounters e WHERE e.id = d.source_encounter_id) = v_active_facility)))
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
         -- D66: a patient report a clinician has reconciled is shown once, as the clinician's copy
         AND NOT (c.asserter = 'patient' AND EXISTS (
           SELECT 1 FROM public.conditions d
            WHERE d.derived_from_reported_id = c.id
              AND NOT authz.is_provider_hidden('condition', d.id, p_patient_id)
              AND (v_consent_whole OR v_open
                   OR (SELECT e.organization_id FROM public.encounters e WHERE e.id = d.source_encounter_id) = v_active_facility)))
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
      'consent_labs',           v_consent_labs,
      -- D133: a view-only grant reads the chart but cannot start or document a visit.
      'can_write',              authz.has_patient_write_access(p_patient_id, 'encounters') IS TRUE,
      -- D137: the chart names an emergency (break-glass) basis and when it ends.
      'break_glass_until',      (SELECT max(b.expires_at) FROM public.break_glass_grants b
                                  WHERE b.patient_id = p_patient_id
                                    AND b.actor_user_id = (SELECT auth.uid())
                                    AND b.expires_at > now())
    )
  );
END;
$function$;
