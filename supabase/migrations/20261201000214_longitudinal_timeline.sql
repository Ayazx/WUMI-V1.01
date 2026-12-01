-- 20261201000214_longitudinal_timeline.sql
--
-- Unified longitudinal patient timeline across encounters, vitals, lab orders,
-- lab results (with critical-value alert state), prescriptions (with pharmacy
-- safety-hold state), dispenses, and consent/break-glass events.
--
-- Security invariants:
--   1. Authority-first & 0-leak: missing patient and unauthorized caller raise
--      identical `not_authorized` (P0001) BEFORE any clinical table is touched.
--   2. Category-scoped consent projection: a caller with only a single-category
--      consent sees ONLY that consented category (no cross-category bleed).
--   3. Vault & record_shares boundary: cross-actor reads exclude every row where
--      authz.is_provider_hidden() is true; patient-self reads mask vaulted rows
--      while the vault is locked (authz.is_vault_blocked).
--   4. AUDIT-02 bracket: cross-actor reads write ONE 'READ' row on ('patients', v_root)
--      before setting wumi.bypass_audit_lock = 'true' and ALWAYS reset it to 'false'
--      (including on exception).
--   5. Rate-limited directly via authz.rate_limit('clinical_read', 600, 3600).
--
-- Depends on: ...0055 (vault), ...0065 (consent posture), ...0138/0141 (ordered_by_*),
-- ...0146/0147 (patient_root / patient_ids), ...0209 (consent scoping),
-- ...0210 (break_glass_reviews), ...0211 (lab_critical_alerts),
-- ...0212 (medication_safety_holds).

CREATE OR REPLACE FUNCTION public.api_get_patient_longitudinal_timeline(
  p_patient_id      uuid,
  p_organization_id uuid    DEFAULT NULL,
  p_categories      text[]  DEFAULT NULL,
  p_limit           integer DEFAULT 100,
  p_offset          integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid                   uuid := (SELECT auth.uid());
  v_root                  uuid;
  v_family                uuid[];
  v_is_self               boolean;
  v_is_proxy              boolean;
  v_break_glass           boolean;
  v_treating              boolean;
  v_open                  boolean;
  v_consent_whole         boolean;
  v_consent_encounters    boolean;
  v_consent_labs          boolean;
  v_consent_prescriptions boolean;
  v_consent_imaging       boolean;
  v_wide_all              boolean;
  v_can_enc_wide          boolean;
  v_can_labs_wide         boolean;
  v_can_rx_wide           boolean;
  v_can_consent_events    boolean;
  v_active_facility       uuid;
  v_org_count             integer;
  v_limit                 integer;
  v_offset                integer;
  v_posture               text;
  v_vault_unlocked        boolean := false;
  v_total                 integer := 0;
  v_events                jsonb   := '[]'::jsonb;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- 0-leak: missing patient and unauthorized patient must answer identically.
  IF p_patient_id IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.patients p WHERE p.id = p_patient_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_root   := public.patient_root(p_patient_id);
  v_family := public.patient_ids(p_patient_id);

  -- Evaluate caller's access bases on the canonical root patient.
  v_is_self               := (SELECT authz.is_patient_self(v_root));
  v_is_proxy              := (SELECT authz.is_patient_proxy(v_root));
  v_break_glass           := (SELECT authz.has_live_break_glass(v_root));
  v_treating              := (SELECT authz.has_treating_relationship(v_root));
  v_open                  := (SELECT authz.has_open_posture_access(v_root));
  v_consent_whole         := (SELECT authz.has_consent_at_level(v_root, NULL, NULL));
  v_consent_encounters    := (SELECT authz.has_consent_at_level(v_root, 'encounters', NULL));
  v_consent_labs          := (SELECT authz.has_consent_at_level(v_root, 'labs', NULL));
  v_consent_prescriptions := (SELECT authz.has_consent_at_level(v_root, 'prescriptions', NULL));
  v_consent_imaging       := (SELECT authz.has_consent_at_level(v_root, 'imaging', NULL));

  -- Gate BEFORE any data read: require whole-record access OR any active category consent.
  IF NOT (
       (SELECT authz.has_patient_access(v_root, NULL))
       OR v_consent_encounters
       OR v_consent_labs
       OR v_consent_prescriptions
       OR v_consent_imaging
     ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve active facility context for treating-relationship scoping.
  IF p_organization_id IS NOT NULL THEN
    IF NOT (SELECT authz.has_facility_access(p_organization_id)) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    v_active_facility := p_organization_id;
  ELSIF NOT v_is_self THEN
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
  END IF;

  -- Per-category widening booleans.
  v_wide_all           := v_is_self OR v_is_proxy OR v_break_glass OR v_open OR v_consent_whole;
  v_can_enc_wide       := v_wide_all OR v_consent_encounters;
  v_can_labs_wide      := v_wide_all OR v_consent_labs;
  v_can_rx_wide        := v_wide_all OR v_consent_prescriptions;
  v_can_consent_events := v_is_self OR v_is_proxy OR v_break_glass OR v_treating OR v_open OR v_consent_whole;

  v_limit  := LEAST(GREATEST(COALESCE(p_limit, 100), 1), 200);
  v_offset := GREATEST(COALESCE(p_offset, 0), 0);

  IF v_is_self THEN
    v_vault_unlocked := (SELECT authz.has_live_vault_grant(v_root));
  END IF;

  -- AUDIT-02: write ONE READ row on ('patients', v_root) for cross-actor reads.
  IF NOT v_is_self THEN
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (
      v_uid,
      (SELECT authz.current_role_at(v_active_facility)),
      'patients',
      v_root,
      'READ',
      jsonb_build_object(
        'op',              'patient_longitudinal_timeline',
        'organization_id', v_active_facility,
        'categories',      p_categories,
        'break_glass',     v_break_glass
      )
    );
  END IF;

  SELECT p.record_sharing_posture INTO v_posture
    FROM public.patients p
   WHERE p.id = v_root;

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  BEGIN
    WITH raw_events AS (
      -- 1. Encounters
      SELECT
        e.id                                                                 AS id,
        'encounter'::text                                                    AS event_type,
        'encounters'::text                                                   AS category,
        COALESCE(e.period_start, e.created_at)                               AS occurred_at,
        CASE WHEN v_is_self AND authz.is_vault_blocked('encounter', e.id, v_root)
             THEN 'Protected record'
             ELSE COALESCE(NULLIF(e.diagnosis_display, ''), e.class_display, e.class_code, 'Visit') END AS title,
        CASE WHEN v_is_self AND authz.is_vault_blocked('encounter', e.id, v_root)
             THEN NULL ELSE e.status END                                     AS status,
        CASE WHEN v_is_self AND authz.is_vault_blocked('encounter', e.id, v_root)
             THEN NULL ELSE e.organization_id END                            AS facility_id,
        CASE WHEN v_is_self AND authz.is_vault_blocked('encounter', e.id, v_root)
             THEN NULL ELSE f.name END                                       AS facility_name,
        false                                                                AS is_provisional,
        (v_is_self AND authz.is_vault_blocked('encounter', e.id, v_root))    AS is_vaulted,
        CASE WHEN v_is_self AND authz.is_vault_blocked('encounter', e.id, v_root)
             THEN jsonb_build_object('vaulted', true)
             ELSE jsonb_build_object(
               'class_code',         e.class_code,
               'diagnosis_code',     e.diagnosis_code,
               'diagnosis_display',  e.diagnosis_display,
               'period_end',         e.period_end,
               'episode_of_care_id', e.episode_of_care_id
             ) END                                                           AS details
      FROM public.encounters e
      LEFT JOIN public.facilities f ON f.id = e.organization_id
      WHERE e.patient_id = ANY(v_family)
        AND e.status <> 'entered-in-error'
        AND (
          v_can_enc_wide
          OR (v_treating AND v_active_facility IS NOT NULL AND e.organization_id = v_active_facility)
        )
        AND (v_is_self OR NOT authz.is_provider_hidden('encounter', e.id, v_root))

      UNION ALL

      -- 2. Vitals (non-lab observations: diagnostic_report_id IS NULL)
      SELECT
        o.id                                                                 AS id,
        'vital'::text                                                        AS event_type,
        'encounters'::text                                                   AS category,
        COALESCE(o.effective_time, o.created_at)                             AS occurred_at,
        CASE WHEN v_is_self AND authz.is_vault_blocked('observation', o.id, v_root)
             THEN 'Protected record'
             ELSE COALESCE(NULLIF(o.code_display, ''), 'Vital') END          AS title,
        CASE WHEN v_is_self AND authz.is_vault_blocked('observation', o.id, v_root)
             THEN NULL ELSE o.status END                                     AS status,
        CASE WHEN v_is_self AND authz.is_vault_blocked('observation', o.id, v_root)
             THEN NULL ELSE o.organization_id END                            AS facility_id,
        CASE WHEN v_is_self AND authz.is_vault_blocked('observation', o.id, v_root)
             THEN NULL ELSE f.name END                                       AS facility_name,
        CASE WHEN v_is_self AND authz.is_vault_blocked('observation', o.id, v_root)
             THEN false ELSE (o.status IN ('registered', 'preliminary')) END AS is_provisional,
        (v_is_self AND authz.is_vault_blocked('observation', o.id, v_root))  AS is_vaulted,
        CASE WHEN v_is_self AND authz.is_vault_blocked('observation', o.id, v_root)
             THEN jsonb_build_object('vaulted', true)
             ELSE jsonb_build_object(
               'code',           o.code_code,
               'value_type',     o.value_type,
               'value_quantity', o.value_quantity,
               'value_unit',     o.value_unit,
               'value_string',   o.value_string,
               'interpretation', o.interpretation,
               'encounter_id',   o.encounter_id
             ) END                                                           AS details
      FROM public.observations o
      LEFT JOIN public.facilities f ON f.id = o.organization_id
      WHERE o.patient_id = ANY(v_family)
        AND o.diagnostic_report_id IS NULL
        AND o.status <> 'entered-in-error'
        AND (
          v_can_enc_wide
          OR (v_treating AND (
                (v_active_facility IS NOT NULL AND o.organization_id = v_active_facility)
                OR authz.ordered_by_caller(o.service_request_id)
              ))
        )
        AND (v_is_self OR NOT authz.is_provider_hidden('observation', o.id, v_root))

      UNION ALL

      -- 3. Lab orders (service_requests)
      SELECT
        sr.id                                                                AS id,
        'lab_order'::text                                                    AS event_type,
        'labs'::text                                                         AS category,
        COALESCE(sr.authored_on, sr.created_at)                              AS occurred_at,
        COALESCE(NULLIF(sr.code_display, ''), 'Lab order')                   AS title,
        sr.status                                                            AS status,
        sr.organization_id                                                   AS facility_id,
        f.name                                                               AS facility_name,
        (sr.status = 'draft')                                                AS is_provisional,
        false                                                                AS is_vaulted,
        jsonb_build_object(
          'code',              sr.code_code,
          'priority',          sr.priority,
          'fulfillment_actor', sr.fulfillment_actor,
          'encounter_id',      sr.encounter_id,
          'accepted_by_org',   sr.accepted_by_org,
          'accepted_at',       sr.accepted_at
        )                                                                    AS details
      FROM public.service_requests sr
      LEFT JOIN public.facilities f ON f.id = sr.organization_id
      WHERE sr.patient_id = ANY(v_family)
        AND sr.status <> 'entered-in-error'
        AND (
          v_can_labs_wide
          OR (v_treating AND (
                (v_active_facility IS NOT NULL AND (sr.organization_id = v_active_facility OR sr.accepted_by_org = v_active_facility))
                OR authz.ordered_by_caller(sr.id)
              ))
        )
        AND (
          sr.encounter_id IS NULL
          OR (CASE WHEN v_is_self
                   THEN NOT authz.is_vault_blocked('encounter', sr.encounter_id, v_root)
                   ELSE NOT authz.is_provider_hidden('encounter', sr.encounter_id, v_root) END)
        )

      UNION ALL

      -- 4. Lab results (diagnostic_reports + observations critical/abnormal flags + lab_critical_alerts)
      SELECT
        d.id                                                                 AS id,
        'lab_result'::text                                                   AS event_type,
        'labs'::text                                                         AS category,
        COALESCE(d.effective_time, d.issued_at, d.created_at)                AS occurred_at,
        CASE WHEN v_is_self AND authz.is_vault_blocked('diagnostic_report', d.id, v_root)
             THEN 'Protected record'
             ELSE COALESCE(NULLIF(d.code_display, ''), 'Lab report') END     AS title,
        CASE WHEN v_is_self AND authz.is_vault_blocked('diagnostic_report', d.id, v_root)
             THEN NULL ELSE d.status END                                     AS status,
        CASE WHEN v_is_self AND authz.is_vault_blocked('diagnostic_report', d.id, v_root)
             THEN NULL ELSE d.organization_id END                            AS facility_id,
        CASE WHEN v_is_self AND authz.is_vault_blocked('diagnostic_report', d.id, v_root)
             THEN NULL ELSE f.name END                                       AS facility_name,
        CASE WHEN v_is_self AND authz.is_vault_blocked('diagnostic_report', d.id, v_root)
             THEN false ELSE (d.status IN ('registered', 'partial', 'preliminary')) END AS is_provisional,
        (v_is_self AND authz.is_vault_blocked('diagnostic_report', d.id, v_root)) AS is_vaulted,
        CASE WHEN v_is_self AND authz.is_vault_blocked('diagnostic_report', d.id, v_root)
             THEN jsonb_build_object('vaulted', true)
             ELSE jsonb_build_object(
               'code',               d.code_code,
               'service_request_id', d.service_request_id,
               'issued_at',          d.issued_at,
               'collected_at',       d.collected_at,
               'has_critical',       COALESCE(obs.has_critical, false) OR (lca.id IS NOT NULL),
               'has_abnormal',       COALESCE(obs.has_abnormal, false),
               'critical_alert',     CASE WHEN lca.id IS NULL THEN NULL ELSE jsonb_build_object(
                                       'alert_id',         lca.id,
                                       'status',           lca.status,
                                       'critical_count',   lca.critical_count,
                                       'flagged_at',       lca.flagged_at,
                                       'ack_due_at',       lca.ack_due_at,
                                       'escalation_level', lca.escalation_level,
                                       'acknowledged_at',  lca.acknowledged_at
                                     ) END,
               'observations',       COALESCE(obs.items, '[]'::jsonb)
             ) END                                                           AS details
      FROM public.diagnostic_reports d
      LEFT JOIN public.facilities f ON f.id = d.organization_id
      LEFT JOIN LATERAL (
        SELECT
          bool_or(authz.is_critical_result(o.interpretation, o.interpretation_overridden)) AS has_critical,
          bool_or(o.interpretation IN ('L', 'H', 'LL', 'HH', 'A'))                         AS has_abnormal,
          jsonb_agg(jsonb_build_object(
            'id',             o.id,
            'code_display',   o.code_display,
            'value_quantity', o.value_quantity,
            'value_unit',     o.value_unit,
            'value_string',   o.value_string,
            'interpretation', o.interpretation,
            'is_critical',    authz.is_critical_result(o.interpretation, o.interpretation_overridden),
            'range_low',      o.reference_range_low,
            'range_high',     o.reference_range_high
          ) ORDER BY o.code_display, o.id) AS items
        FROM public.observations o
        WHERE o.diagnostic_report_id = d.id
          AND o.status <> 'entered-in-error'
          AND (
            CASE WHEN v_is_self
                 THEN NOT authz.is_vault_blocked('observation', o.id, v_root)
                 ELSE NOT authz.is_provider_hidden('observation', o.id, v_root) END
          )
      ) obs ON true
      LEFT JOIN LATERAL (
        SELECT a.id, a.status, a.critical_count, a.flagged_at, a.ack_due_at,
               a.escalation_level, a.acknowledged_at
        FROM public.lab_critical_alerts a
        WHERE a.diagnostic_report_id = d.id
        ORDER BY a.flagged_at DESC
        LIMIT 1
      ) lca ON true
      WHERE d.patient_id = ANY(v_family)
        AND d.status <> 'entered-in-error'
        AND (
          v_can_labs_wide
          OR (v_treating AND (
                (v_active_facility IS NOT NULL AND d.organization_id = v_active_facility)
                OR authz.ordered_by_caller(d.service_request_id)
                OR authz.ordered_by_report(d.id)
              ))
        )
        AND (v_is_self OR NOT authz.is_provider_hidden('diagnostic_report', d.id, v_root))

      UNION ALL

      -- 5. Prescriptions (medication_requests + medication_safety_holds status)
      SELECT
        m.id                                                                 AS id,
        'prescription'::text                                                 AS event_type,
        'prescriptions'::text                                                AS category,
        COALESCE(m.authored_on, m.created_at)                                AS occurred_at,
        CASE WHEN v_is_self AND authz.is_vault_blocked('medication_request', m.id, v_root)
             THEN 'Protected record'
             ELSE COALESCE(NULLIF(m.medication_code_display, ''), 'Prescription') END AS title,
        CASE WHEN v_is_self AND authz.is_vault_blocked('medication_request', m.id, v_root)
             THEN NULL ELSE m.status END                                     AS status,
        CASE WHEN v_is_self AND authz.is_vault_blocked('medication_request', m.id, v_root)
             THEN NULL ELSE m.organization_id END                            AS facility_id,
        CASE WHEN v_is_self AND authz.is_vault_blocked('medication_request', m.id, v_root)
             THEN NULL ELSE f.name END                                       AS facility_name,
        CASE WHEN v_is_self AND authz.is_vault_blocked('medication_request', m.id, v_root)
             THEN false ELSE (m.status = 'draft') END                        AS is_provisional,
        (v_is_self AND authz.is_vault_blocked('medication_request', m.id, v_root)) AS is_vaulted,
        CASE WHEN v_is_self AND authz.is_vault_blocked('medication_request', m.id, v_root)
             THEN jsonb_build_object('vaulted', true)
             ELSE jsonb_build_object(
               'code',          m.medication_code_code,
               'dose_quantity', m.dose_quantity,
               'dose_unit',     m.dose_unit,
               'route',         m.route,
               'frequency',     m.frequency,
               'duration_days', m.duration_days,
               'encounter_id',  m.encounter_id,
               'safety_hold',   CASE WHEN msh.id IS NULL THEN NULL ELSE jsonb_build_object(
                                  'hold_id',               msh.id,
                                  'status',                msh.status,
                                  'placed_at',             msh.placed_at,
                                  'override_coded_reason', msh.override_coded_reason,
                                  'overridden_at',         msh.overridden_at,
                                  'resolved_at',           msh.resolved_at
                                ) END
             ) END                                                           AS details
      FROM public.medication_requests m
      LEFT JOIN public.facilities f ON f.id = m.organization_id
      LEFT JOIN LATERAL (
        SELECT h.id, h.status, h.placed_at, h.override_coded_reason,
               h.overridden_at, h.resolved_at
        FROM public.medication_safety_holds h
        WHERE h.medication_request_id = m.id
        ORDER BY h.placed_at DESC
        LIMIT 1
      ) msh ON true
      WHERE m.patient_id = ANY(v_family)
        AND m.status <> 'entered-in-error'
        AND (
          v_can_rx_wide
          OR (v_treating AND v_active_facility IS NOT NULL
              AND (m.organization_id = v_active_facility OR m.accepted_by_org = v_active_facility))
        )
        AND (v_is_self OR NOT authz.is_provider_hidden('medication_request', m.id, v_root))

      UNION ALL

      -- 6. Dispenses (medication_dispenses; never decrypt pharmacist override cipher)
      SELECT
        md.id                                                                AS id,
        'dispense'::text                                                     AS event_type,
        'prescriptions'::text                                                AS category,
        COALESCE(md.handed_over_at, md.created_at)                           AS occurred_at,
        COALESCE(
          NULLIF(md.dispensed_brand_text, ''),
          NULLIF(md.dispensed_code_display, ''),
          NULLIF(mr.medication_code_display, ''),
          'Medication dispensed'
        )                                                                    AS title,
        md.status                                                            AS status,
        md.organization_id                                                   AS facility_id,
        f.name                                                               AS facility_name,
        false                                                                AS is_provisional,
        false                                                                AS is_vaulted,
        jsonb_build_object(
          'medication_request_id', md.medication_request_id,
          'quantity_value',        md.quantity_value,
          'quantity_unit',         md.quantity_unit,
          'fill_number',           md.fill_number
        )                                                                    AS details
      FROM public.medication_dispenses md
      LEFT JOIN public.medication_requests mr ON mr.id = md.medication_request_id
      LEFT JOIN public.facilities f ON f.id = md.organization_id
      WHERE md.patient_id = ANY(v_family)
        AND md.status <> 'entered-in-error'
        AND (
          v_can_rx_wide
          OR (v_treating AND v_active_facility IS NOT NULL
              AND (md.organization_id = v_active_facility OR mr.organization_id = v_active_facility))
        )
        AND (
          CASE WHEN v_is_self
               THEN NOT authz.is_vault_blocked('medication_request', md.medication_request_id, v_root)
               ELSE NOT authz.is_provider_hidden('medication_request', md.medication_request_id, v_root) END
        )

      UNION ALL

      -- 7a. Consent grants & revocations
      SELECT
        c.id                                                                 AS id,
        'consent'::text                                                      AS event_type,
        'consents'::text                                                     AS category,
        COALESCE(c.revoked_at, c.created_at)                                 AS occurred_at,
        CASE
          WHEN c.status = 'inactive' THEN 'Consent revoked'
          WHEN c.status = 'rejected' THEN 'Consent request declined'
          WHEN c.status = 'proposed' THEN 'Consent requested'
          ELSE 'Consent granted'
        END                                                                  AS title,
        c.status                                                             AS status,
        c.grantee_facility_id                                                AS facility_id,
        f.name                                                               AS facility_name,
        (c.status = 'proposed')                                              AS is_provisional,
        false                                                                AS is_vaulted,
        jsonb_build_object(
          'kind',                'consent',
          'access_level',        c.access_level,
          'scope',               c.scope,
          'category',            c.category,
          'grantee_type',        c.grantee_type,
          'grantee_user_id',     c.grantee_user_id,
          'grantee_facility_id', c.grantee_facility_id,
          'expires_at',          c.expires_at,
          'created_at',          c.created_at,
          'revoked_at',          c.revoked_at,
          'reason_code',         NULL
        )                                                                    AS details
      FROM public.consents c
      LEFT JOIN public.facilities f ON f.id = c.grantee_facility_id
      WHERE v_can_consent_events
        AND c.patient_id = ANY(v_family)
        AND c.status <> 'entered-in-error'

      UNION ALL

      -- 7b. Break-glass emergency access events
      SELECT
        g.id                                                                 AS id,
        'consent'::text                                                      AS event_type,
        'consents'::text                                                     AS category,
        g.started_at                                                         AS occurred_at,
        'Emergency break-glass access'::text                                 AS title,
        CASE WHEN g.expires_at > now() THEN 'active' ELSE 'expired' END      AS status,
        g.facility_id                                                        AS facility_id,
        f.name                                                               AS facility_name,
        false                                                                AS is_provisional,
        false                                                                AS is_vaulted,
        jsonb_build_object(
          'kind',           'break_glass',
          'access_level',   'read_write',
          'scope',          'whole',
          'category',       NULL,
          'expires_at',     g.expires_at,
          'revoked_at',     NULL,
          'reason_code',    g.reason_code,
          'reviewed',       (r.id IS NOT NULL),
          'review_outcome', r.outcome
        )                                                                    AS details
      FROM public.break_glass_grants g
      LEFT JOIN public.facilities f ON f.id = g.facility_id
      LEFT JOIN public.break_glass_reviews r ON r.grant_id = g.id
      WHERE v_can_consent_events
        AND g.patient_id = ANY(v_family)
    ),
    filtered AS (
      SELECT *
      FROM raw_events ev
      WHERE p_categories IS NULL
         OR cardinality(p_categories) = 0
         OR ev.event_type = ANY(p_categories)
         OR ev.category   = ANY(p_categories)
    ),
    paged AS (
      SELECT *
      FROM filtered
      ORDER BY occurred_at DESC NULLS LAST, id DESC
      LIMIT v_limit OFFSET v_offset
    )
    SELECT
      (SELECT count(*)::int FROM filtered),
      COALESCE((
        SELECT jsonb_agg(
          jsonb_build_object(
            'id',             p.id,
            'event_type',     p.event_type,
            'category',       p.category,
            'occurred_at',    p.occurred_at,
            'title',          p.title,
            'status',         p.status,
            'facility_id',    p.facility_id,
            'facility_name',  p.facility_name,
            'is_provisional', p.is_provisional,
            'is_vaulted',     p.is_vaulted,
            'details',        p.details
          ) ORDER BY p.occurred_at DESC NULLS LAST, p.id DESC
        )
        FROM paged p
      ), '[]'::jsonb)
    INTO v_total, v_events;
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('wumi.bypass_audit_lock', 'false', true);
    RAISE;
  END;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN jsonb_build_object(
    'patient_id', v_root,
    'access', jsonb_build_object(
      'posture',               v_posture,
      'is_self',               v_is_self,
      'is_proxy',              v_is_proxy,
      'break_glass',           v_break_glass,
      'treating',              v_treating,
      'open_widened',          v_open,
      'active_facility',       v_active_facility,
      'consent_whole',         v_consent_whole,
      'consent_encounters',    v_can_enc_wide,
      'consent_labs',          v_can_labs_wide,
      'consent_prescriptions', v_can_rx_wide,
      'consent_imaging',       v_wide_all OR v_consent_imaging,
      'vault_unlocked',        v_vault_unlocked
    ),
    'total',  v_total,
    'limit',  v_limit,
    'offset', v_offset,
    'events', v_events
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_patient_longitudinal_timeline(uuid, uuid, text[], integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_patient_longitudinal_timeline(uuid, uuid, text[], integer, integer) TO authenticated;

-- Thin convenience wrapper for single-argument callers; delegates to the
-- rate-limited, audited canonical RPC above.
CREATE OR REPLACE FUNCTION public.get_patient_longitudinal_timeline(
  p_patient_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN public.api_get_patient_longitudinal_timeline(p_patient_id, NULL, NULL, 100, 0);
END;
$$;

REVOKE ALL ON FUNCTION public.get_patient_longitudinal_timeline(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_patient_longitudinal_timeline(uuid) TO authenticated;
