-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- G-80, second half: the ordering provider reads the VALUES of the result they ordered.
--
-- …0138 let the report through to the clinician who placed the order. Its analytes were still
-- filtered out: an observation carries the LAB's organization_id, so the same rule that admitted the
-- report did not admit the numbers inside it. The clinician saw "CBC panel" with no haemoglobin —
-- a report whose contents were invisible.
--
-- authz.ordered_by_report(report_id) is the same treatment relationship, reached through the report
-- instead of the order, so the rule still has one meaning. It admits only observations attached to a
-- report whose order hangs off an encounter this caller recorded. Nothing else widens.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create or replace function authz.ordered_by_report(p_diagnostic_report_id uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select exists (
    select 1
      from public.diagnostic_reports dr
      join public.service_requests sr on sr.id = dr.service_request_id
      join public.encounters e on e.id = sr.encounter_id
     where dr.id = p_diagnostic_report_id
       and e.recorded_by = (select auth.uid())
  );
$$;

revoke all on function authz.ordered_by_report(uuid) from public, anon;
grant execute on function authz.ordered_by_report(uuid) to authenticated;

CREATE OR REPLACE FUNCTION public.api_get_clinician_summary(
  p_patient_id     uuid,
  p_correlation_id uuid DEFAULT NULL,
  p_purpose        text DEFAULT 'treatment'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid                    uuid;
  v_active_facility        uuid;
  v_open                   boolean;
  v_consent_whole          boolean;
  v_consent_encounters     boolean;
  v_consent_prescriptions  boolean;
  v_consent_labs           boolean;
  v_skip_audit             boolean := false;
  v_summary                jsonb;
  v_timeline               jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Active-provider gate (…0059): a SUSPENDED provider keeps their facility_membership, so has_patient_access
  -- branch-2 alone would let them log a READ + open the summary. is_active is the gate.
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Whole-record entry gate (posture-aware via has_patient_access branch 2b): whole-scope consent, the
  -- active-encounter treatment grant, the Open-posture treating branch, break-glass, or proxy. A
  -- category-only consent does NOT open the summary on its own.
  IF NOT (SELECT authz.has_patient_access(p_patient_id, NULL)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Correlation dedup (Review MEDIUM / D4-10): if THIS open's correlated READ already exists, do NOT write a
  -- second READ row.
  IF p_correlation_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM authz.audit_log al
    WHERE al.action = 'READ'
      AND al.table_name = 'patients'
      AND al.row_pk = p_patient_id
      AND al.new_data ->> 'correlation_id' = p_correlation_id::text
  ) THEN
    v_skip_audit := true;
  END IF;

  -- AUDIT-02: log the cross-actor READ BEFORE the bypass flag is set (regardless of posture). One open = one READ.
  IF NOT v_skip_audit THEN
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (
      v_uid,
      (SELECT authz.current_role_at(NULL)),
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

  -- Resolve the caller's ACTIVE FACILITY for the Private facility-scoping (the in-progress encounter's org,
  -- else their primary membership — …0058/…0059 idiom).
  SELECT e.organization_id INTO v_active_facility
  FROM public.encounters e
  WHERE e.patient_id = p_patient_id
    AND e.status = 'in-progress'
    AND (SELECT authz.has_facility_access(e.organization_id))
  ORDER BY e.period_start DESC NULLS LAST
  LIMIT 1;

  IF v_active_facility IS NULL THEN
    SELECT fm.facility_id INTO v_active_facility
    FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
    ORDER BY fm.facility_id NULLS LAST
    LIMIT 1;
  END IF;

  -- Open posture (D4-13): a treating provider under Open sees the WHOLE cross-facility record → widen every
  -- category. Private keeps the per-category consent / active-facility scoping below.
  v_open := (SELECT authz.has_open_posture_access(p_patient_id));

  -- Per-category explicit consent (Private → a NON-consented category is facility-scoped below; Open widens all).
  v_consent_whole         := (SELECT authz.has_category_consent(p_patient_id, NULL));
  v_consent_encounters    := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(p_patient_id, 'encounters'));
  v_consent_prescriptions := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(p_patient_id, 'prescriptions'));
  v_consent_labs          := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(p_patient_id, 'labs'));

  -- Transaction-local bypass — enables the self-or-bypass RLS for the projection SELECTs only (a hidden /
  -- vaulted row is STILL excluded by the is_provider_hidden predicate ANDed after the bypass group).
  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  -- ── The SAFETY SUMMARY (4 groups). Allergies feed the D4-26 prescribe check. ──────────────────────────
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
                 'effective_time', o.effective_time
               ) AS item
        FROM public.observations o
        WHERE o.patient_id = p_patient_id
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
                 'effective_time', COALESCE(d.effective_time, d.issued_at)
               )
        FROM public.diagnostic_reports d
        WHERE d.patient_id = p_patient_id
          AND NOT authz.is_provider_hidden('diagnostic_report', d.id, p_patient_id)
          AND (v_consent_labs OR d.organization_id = v_active_facility
             OR authz.ordered_by_caller(d.service_request_id))
        ORDER BY occurred_at DESC NULLS LAST
        LIMIT 8
      ) recent
    )
  )
  INTO v_summary;

  -- ── The denser cross-facility TIMELINE feed — facility-scoped/posture-widened + per-item excluded. ────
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
             'entry_type',  'diagnostic_report',
             'resource_id', d.id,
             'occurred_at', COALESCE(d.effective_time, d.issued_at),
             'title',       COALESCE(NULLIF(d.code_display, ''), 'Report'),
             'facility_id', d.organization_id,
             'status',      d.status
           )
    FROM public.diagnostic_reports d
    WHERE d.patient_id = p_patient_id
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
             'entry_type',  'observation',
             'resource_id', o.id,
             'occurred_at', o.effective_time,
             'title',       COALESCE(NULLIF(o.code_display, ''), 'Observation'),
             'facility_id', o.organization_id,
             'status',      o.status
           )
    FROM public.observations o
    WHERE o.patient_id = p_patient_id
      AND NOT authz.is_provider_hidden('observation', o.id, p_patient_id)
      AND (v_consent_labs OR o.organization_id = v_active_facility
           OR authz.ordered_by_report(o.diagnostic_report_id))

    ORDER BY occurred_at DESC NULLS LAST
    LIMIT 50
  ) feed;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  -- `access.posture` now reflects the real per-patient posture; `open_widened` tells the client the whole
  -- record is shown because of Open + treatment (so it can label the state honestly, no PHI leaked).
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

REVOKE ALL ON FUNCTION public.api_get_clinician_summary(uuid, uuid, text) FROM PUBLIC, anon;
