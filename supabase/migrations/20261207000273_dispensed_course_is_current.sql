-- A dispensed course is still a current medicine. Dispensing marks the prescription 'completed', so a patient
-- who left the pharmacy today with a 5-day antibiotic saw "Current medicines 0". A prescription now also counts
-- as current while a completed dispense of it is within its duration_days. (The patient medicines page applies
-- the same rule client-side to the rows it already reads.) Refills stay limited to active prescriptions.
create or replace function public.api_get_patient_health_analytics(p_patient_id uuid DEFAULT NULL::uuid, p_days integer DEFAULT 90)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid             uuid := (SELECT auth.uid());
  v_target_patient  uuid;
  v_root            uuid;
  v_family          uuid[];
  v_family_text     text[];
  v_is_self         boolean := false;
  v_is_proxy        boolean := false;
  v_active_facility uuid;
  v_org_count       integer := 0;
  v_days            integer;
  v_since           timestamptz;

  -- Summary counts
  v_encounters_count           integer := 0;
  v_active_medications_count   integer := 0;
  v_released_lab_reports_count integer := 0;
  v_upcoming_appts_count       integer := 0;
  v_active_consents_count      integer := 0;
  v_audited_reads_30d          integer := 0;

  -- Vitals & lab trends
  v_vitals       jsonb := '{}'::jsonb;
  v_lab_trends   jsonb := '[]'::jsonb;

  -- Privacy pulse
  v_posture                text := 'private';
  v_active_facility_grants integer := 0;
  v_active_provider_grants integer := 0;
  v_pending_requests       integer := 0;
  v_break_glass_90d        integer := 0;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_patient_id IS NULL THEN
    SELECT p.id INTO v_target_patient
    FROM public.patients p
    WHERE p.user_id = v_uid
      AND p.merged_into IS NULL
    ORDER BY p.created_at ASC
    LIMIT 1;

    IF v_target_patient IS NULL THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    -- 0-leak: missing patient and unauthorized caller answer identically.
    IF NOT EXISTS (SELECT 1 FROM public.patients p WHERE p.id = p_patient_id) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    v_target_patient := p_patient_id;
  END IF;

  v_root        := public.patient_root(v_target_patient);
  v_family      := public.patient_ids(v_target_patient);
  v_family_text := ARRAY(SELECT x::text FROM unnest(v_family) AS x);

  v_is_self  := (SELECT authz.is_patient_self(v_root));
  v_is_proxy := (SELECT authz.is_patient_proxy(v_root));

  IF NOT (
    v_is_self
    OR v_is_proxy
    OR (SELECT authz.has_patient_access(v_root, NULL))
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_days  := LEAST(GREATEST(COALESCE(p_days, 90), 7), 365);
  v_since := now() - make_interval(days => v_days);

  -- AUDIT-02: cross-actor reads emit ONE READ audit row on ('patients', v_root).
  IF NOT v_is_self THEN
    SELECT e.organization_id INTO v_active_facility
    FROM public.encounters e
    WHERE e.patient_id = ANY(v_family)
      AND e.status = 'in-progress'
      AND (SELECT authz.has_facility_access(e.organization_id))
    ORDER BY e.period_start DESC NULLS LAST
    LIMIT 1;

    IF v_active_facility IS NULL THEN
      SELECT COUNT(*)::int, (array_agg(fm.facility_id))[1]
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

    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (
      v_uid,
      (SELECT authz.current_role_at(v_active_facility)),
      'patients',
      v_root,
      'READ',
      jsonb_build_object(
        'op',              'patient_health_analytics',
        'organization_id', v_active_facility,
        'window_days',     v_days
      )
    );
  END IF;

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  BEGIN
    SELECT COALESCE(p.record_sharing_posture, 'private')
      INTO v_posture
    FROM public.patients p
    WHERE p.id = v_root;

    -- 1. Summary KPIs
    SELECT COUNT(*)::int
      INTO v_encounters_count
    FROM public.encounters e
    WHERE e.patient_id = ANY(v_family)
      AND e.status <> 'entered-in-error'
      AND COALESCE(e.period_start, e.created_at) >= v_since
      AND (
        CASE WHEN v_is_self
             THEN NOT authz.is_vault_blocked('encounter', e.id, v_root)
             ELSE NOT authz.is_provider_hidden('encounter', e.id, v_root) END
      );

    SELECT COUNT(*)::int
      INTO v_active_medications_count
    FROM public.medication_requests mr
    WHERE mr.patient_id = ANY(v_family)
      AND (mr.status = 'active' OR (mr.status = 'completed' AND mr.duration_days > 0 AND EXISTS (
        SELECT 1 FROM public.medication_dispenses md
        WHERE md.medication_request_id = mr.id AND md.status = 'completed'
          AND md.handed_over_at + make_interval(days => mr.duration_days) > now())))
      AND (
        CASE WHEN v_is_self
             THEN NOT authz.is_vault_blocked('medication_request', mr.id, v_root)
             ELSE NOT authz.is_provider_hidden('medication_request', mr.id, v_root) END
      );

    SELECT COUNT(*)::int
      INTO v_released_lab_reports_count
    FROM public.diagnostic_reports dr
    WHERE dr.patient_id = ANY(v_family)
      AND dr.status IN ('final', 'amended', 'corrected', 'appended')
      AND COALESCE(dr.effective_time, dr.issued_at, dr.created_at) >= v_since
      AND (
        CASE WHEN v_is_self
             THEN NOT authz.is_vault_blocked('diagnostic_report', dr.id, v_root)
             ELSE NOT authz.is_provider_hidden('diagnostic_report', dr.id, v_root) END
      );

    SELECT COUNT(*)::int
      INTO v_upcoming_appts_count
    FROM public.appointments a
    WHERE a.patient_id = ANY(v_family)
      AND a.status IN ('booked', 'pending', 'arrived', 'waitlist')
      AND (
        a.start_time >= now()
        OR (a.start_time IS NULL AND (a.desired_date IS NULL OR a.desired_date >= CURRENT_DATE))
      );

    SELECT
      COUNT(*) FILTER (WHERE c.status = 'active' AND (c.expires_at IS NULL OR c.expires_at > now()))::int,
      COUNT(*) FILTER (WHERE c.status = 'active' AND (c.expires_at IS NULL OR c.expires_at > now()) AND c.grantee_type = 'facility')::int,
      COUNT(*) FILTER (WHERE c.status = 'active' AND (c.expires_at IS NULL OR c.expires_at > now()) AND c.grantee_type = 'provider')::int,
      COUNT(*) FILTER (WHERE c.status = 'proposed')::int
    INTO
      v_active_consents_count,
      v_active_facility_grants,
      v_active_provider_grants,
      v_pending_requests
    FROM public.consents c
    WHERE c.patient_id = ANY(v_family)
      AND c.status <> 'entered-in-error';

    SELECT COUNT(*)::int
      INTO v_audited_reads_30d
    FROM authz.audit_log al
    WHERE al.action = 'READ'
      AND al.ts >= now() - interval '30 days'
      AND (
        (al.table_name = 'patients' AND al.row_pk = ANY(v_family))
        OR (al.new_data ->> 'patient_id') = ANY(v_family_text)
      );

    SELECT COUNT(*)::int
      INTO v_break_glass_90d
    FROM public.break_glass_grants g
    WHERE g.patient_id = ANY(v_family)
      AND g.started_at >= now() - interval '90 days';

    -- 2. Vitals multi-series trends (6 canonical vitals)
    WITH vital_defs(vital_key, codes, default_unit, ref_low, ref_high) AS (
      VALUES
        ('systolic_bp',  ARRAY['8480-6']::text[],          'mmHg',      90::numeric,   120::numeric),
        ('diastolic_bp', ARRAY['8462-4']::text[],          'mmHg',      60::numeric,   80::numeric),
        ('heart_rate',   ARRAY['8867-4']::text[],          'beats/min', 60::numeric,   100::numeric),
        ('spo2',         ARRAY['59408-5','2708-6']::text[], '%',        95::numeric,   100::numeric),
        ('temperature',  ARRAY['8310-5']::text[],          '°C',        36.1::numeric, 37.2::numeric),
        ('weight',       ARRAY['29463-7']::text[],         'kg',        NULL::numeric, NULL::numeric)
    ),
    visible_vitals AS (
      SELECT
        vd.vital_key,
        o.value_quantity,
        o.value_unit,
        COALESCE(o.effective_time, o.created_at) AS ts,
        ROW_NUMBER() OVER (
          PARTITION BY vd.vital_key
          ORDER BY COALESCE(o.effective_time, o.created_at) DESC, o.id DESC
        ) AS rn_desc
      FROM vital_defs vd
      JOIN public.observations o
        ON o.code_code = ANY(vd.codes)
      WHERE o.patient_id = ANY(v_family)
        AND o.diagnostic_report_id IS NULL
        AND o.status <> 'entered-in-error'
        AND o.value_quantity IS NOT NULL
        AND COALESCE(o.effective_time, o.created_at) >= v_since
        AND (
          CASE WHEN v_is_self
               THEN NOT authz.is_vault_blocked('observation', o.id, v_root)
               ELSE NOT authz.is_provider_hidden('observation', o.id, v_root) END
        )
    ),
    vital_agg AS (
      SELECT
        vd.vital_key,
        COALESCE(MAX(vv.value_unit) FILTER (WHERE vv.rn_desc = 1), vd.default_unit) AS unit,
        MAX(vv.value_quantity) FILTER (WHERE vv.rn_desc = 1) AS latest,
        MAX(vv.value_quantity) FILTER (WHERE vv.rn_desc = 2) AS previous,
        MIN(vv.value_quantity) AS min_val,
        MAX(vv.value_quantity) AS max_val,
        ROUND(AVG(vv.value_quantity), 2) AS avg_val,
        vd.ref_low,
        vd.ref_high,
        COALESCE(
          jsonb_agg(
            jsonb_build_object('ts', vv.ts, 'value', vv.value_quantity)
            ORDER BY vv.ts ASC
          ) FILTER (WHERE vv.ts IS NOT NULL),
          '[]'::jsonb
        ) AS points
      FROM vital_defs vd
      LEFT JOIN visible_vitals vv ON vv.vital_key = vd.vital_key
      GROUP BY vd.vital_key, vd.default_unit, vd.ref_low, vd.ref_high
    )
    SELECT jsonb_object_agg(
      va.vital_key,
      jsonb_build_object(
        'unit',     va.unit,
        'latest',   va.latest,
        'previous', va.previous,
        'delta',    CASE WHEN va.latest IS NOT NULL AND va.previous IS NOT NULL
                         THEN ROUND(va.latest - va.previous, 2)
                         ELSE NULL END,
        'min',      va.min_val,
        'max',      va.max_val,
        'avg',      va.avg_val,
        'ref_low',  va.ref_low,
        'ref_high', va.ref_high,
        'points',   va.points
      )
    )
    INTO v_vitals
    FROM vital_agg va;

    -- 3. Quantitative lab biomarker trends
    WITH lab_obs AS (
      SELECT
        o.code_code,
        o.code_display,
        o.value_unit,
        o.value_quantity,
        o.reference_range_low,
        o.reference_range_high,
        o.interpretation,
        COALESCE(o.effective_time, o.created_at) AS ts,
        ROW_NUMBER() OVER (
          PARTITION BY o.code_code, COALESCE(o.value_unit, '')
          ORDER BY COALESCE(o.effective_time, o.created_at) DESC, o.id DESC
        ) AS rn_desc
      FROM public.observations o
      WHERE o.patient_id = ANY(v_family)
        AND o.status <> 'entered-in-error'
        AND o.value_quantity IS NOT NULL
        AND o.code_code IS NOT NULL
        AND o.code_code NOT IN ('8480-6', '8462-4', '8867-4', '59408-5', '2708-6', '8310-5', '29463-7')
        AND (
          o.diagnostic_report_id IS NOT NULL
          OR o.code_code IN ('4548-4', '1558-6', '2345-7', '718-7', '2089-1', '2093-3', '2823-3', '2160-0', '3016-3', '2951-2')
        )
        AND COALESCE(o.effective_time, o.created_at) >= v_since
        AND (
          CASE WHEN v_is_self
               THEN NOT authz.is_vault_blocked('observation', o.id, v_root)
               ELSE NOT authz.is_provider_hidden('observation', o.id, v_root) END
        )
    )
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'code',     lt.code_code,
          'display',  lt.display,
          'unit',     lt.unit,
          'ref_low',  lt.ref_low,
          'ref_high', lt.ref_high,
          'points',   lt.points
        )
        ORDER BY lt.latest_ts DESC, lt.code_code ASC
      ),
      '[]'::jsonb
    )
    INTO v_lab_trends
    FROM (
      SELECT
        lo.code_code,
        COALESCE(MAX(lo.code_display) FILTER (WHERE lo.rn_desc = 1), lo.code_code) AS display,
        NULLIF(lo.value_unit, '') AS unit,
        MAX(lo.reference_range_low)  FILTER (WHERE lo.rn_desc = 1) AS ref_low,
        MAX(lo.reference_range_high) FILTER (WHERE lo.rn_desc = 1) AS ref_high,
        MAX(lo.ts) AS latest_ts,
        jsonb_agg(
          jsonb_build_object(
            'ts',             lo.ts,
            'value',          lo.value_quantity,
            'interpretation', lo.interpretation
          )
          ORDER BY lo.ts ASC
        ) AS points
      FROM lab_obs lo
      GROUP BY lo.code_code, COALESCE(lo.value_unit, ''), NULLIF(lo.value_unit, '')
    ) lt;

  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('wumi.bypass_audit_lock', 'false', true);
    RAISE;
  END;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN jsonb_build_object(
    'patient_id',  v_root,
    'window_days', v_days,
    'summary', jsonb_build_object(
      'encounters_count',            v_encounters_count,
      'active_medications_count',    v_active_medications_count,
      'released_lab_reports_count',  v_released_lab_reports_count,
      'upcoming_appointments_count', v_upcoming_appts_count,
      'active_consents_count',       v_active_consents_count,
      'audited_reads_30d',           v_audited_reads_30d
    ),
    'vitals',        COALESCE(v_vitals, '{}'::jsonb),
    'lab_trends',    COALESCE(v_lab_trends, '[]'::jsonb),
    'privacy_pulse', jsonb_build_object(
      'posture',                v_posture,
      'active_facility_grants', v_active_facility_grants,
      'active_provider_grants', v_active_provider_grants,
      'pending_requests',       v_pending_requests,
      'break_glass_events_90d', v_break_glass_90d
    )
  );
END;
$function$;


-- The patient logs doses for the same running course (it was refused as invalid_state once dispensed).
create or replace function public.api_log_medication_adherence(p_medication_request_id uuid, p_status text, p_taken_at timestamp with time zone DEFAULT now(), p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_rx_status text;
  v_note text;
  v_log public.medication_adherence_logs;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;

  -- Lock an authorized prescription so its status cannot change during this write.
  SELECT chart.root_id, mr.status INTO v_root, v_rx_status
  FROM public.medication_requests mr
  CROSS JOIN LATERAL (SELECT public.patient_root(mr.patient_id) AS root_id) chart
  WHERE mr.id = p_medication_request_id AND chart.root_id IS NOT NULL
    AND (authz.is_patient_self(chart.root_id) OR authz.is_patient_proxy(chart.root_id))
  FOR SHARE OF mr;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  IF v_rx_status IS DISTINCT FROM 'active' AND NOT (v_rx_status = 'completed' AND EXISTS (
    SELECT 1 FROM public.medication_requests r JOIN public.medication_dispenses md ON md.medication_request_id = r.id
    WHERE r.id = p_medication_request_id AND r.duration_days > 0 AND md.status = 'completed'
      AND md.handed_over_at + make_interval(days => r.duration_days) > now()))
  THEN RAISE EXCEPTION 'invalid_state'; END IF;

  v_note := nullif(btrim(p_note, E' \t\r\n\f\013'), '');
  IF p_status IS NULL OR p_status NOT IN ('taken', 'skipped', 'delayed')
     OR p_taken_at IS NULL OR p_taken_at NOT BETWEEN now() - interval '90 days' AND now() + interval '1 day'
     OR char_length(v_note) > 300 THEN
    RAISE EXCEPTION 'invalid_argument';
  END IF;

  INSERT INTO public.medication_adherence_logs
    (medication_request_id, patient_id, logged_by, status, taken_at, note_cipher)
  VALUES
    (p_medication_request_id, v_root, v_uid, p_status, p_taken_at,
     CASE WHEN v_note IS NOT NULL THEN authz.encrypt_phi(v_note) END)
  RETURNING * INTO v_log;

  RETURN jsonb_build_object(
    'id', v_log.id, 'medication_request_id', v_log.medication_request_id,
    'patient_id', v_log.patient_id, 'status', v_log.status, 'taken_at', v_log.taken_at,
    'note', v_note, 'created_at', v_log.created_at
  );
END;
$function$;

