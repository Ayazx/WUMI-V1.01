-- =============================================================================
-- Migration: 20261202000215_role_and_patient_analytics.sql
-- Purpose:   Role-tailored operational analytics, longitudinal patient health
--            analytics, and platform-wide network analytics RPCs.
--
-- Security invariants:
--   1. All 3 RPCs are LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
--   2. Direct PERFORM authz.rate_limit('clinical_read', 600, 3600) in body
--      (satisfies authz.rate_limit_coverage_gate()).
--   3. Authority-first & 0-leak (DB-11): missing/unauthorized raise identical
--      'not_authorized' (P0001) BEFORE any data table is touched.
--   4. Zero PHI / zero patient names in api_get_role_analytics and
--      api_get_platform_analytics.
--   5. Cross-actor calls to api_get_patient_health_analytics write ONE 'READ'
--      row to authz.audit_log, bracket reads with exception-safe
--      wumi.bypass_audit_lock, and exclude authz.is_provider_hidden(...) rows;
--      patient-self reads exclude authz.is_vault_blocked(...) rows.
--   6. REVOKE ALL ... FROM PUBLIC, anon; GRANT EXECUTE ... TO authenticated;
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. public.api_get_role_analytics
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_get_role_analytics(
  p_organization_id uuid,
  p_role_view       text    DEFAULT 'clinic',
  p_days            integer DEFAULT 14
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid := (SELECT auth.uid());
  v_is_super   boolean := false;
  v_can_view   boolean := false;
  v_can_fin    boolean := false;
  v_days       integer;
  v_tz         text;
  v_today      date;
  v_start_date date;
  v_since      timestamptz;
  v_prev_start date;
  v_prev_since timestamptz;

  v_lab_policy public.lab_safety_policies;

  -- Output components
  v_kpis                jsonb := '[]'::jsonb;
  v_daily_series        jsonb := '[]'::jsonb;
  v_payment_methods     jsonb := '[]'::jsonb;
  v_top_diagnoses       jsonb := '[]'::jsonb;
  v_lab_priorities      jsonb := '[]'::jsonb;
  v_top_lab_panels      jsonb := '[]'::jsonb;
  v_pharmacy_safety     jsonb := jsonb_build_object(
                          'clean_dispenses', 0,
                          'major_overrides', 0,
                          'contraindicated_blocks', 0,
                          'active_holds', 0
                        );
  v_top_medications     jsonb := '[]'::jsonb;
  v_hourly_queue        jsonb := '[]'::jsonb;
  v_settlement_summary  jsonb := jsonb_build_object(
                          'settled', 0,
                          'reconciled', 0,
                          'unbatched_accrued', 0,
                          'rails_take_total', 0,
                          'take_rate', 0.025
                        );

  -- Finance & clinic scalars
  v_billed              numeric := 0;
  v_collected           numeric := 0;
  v_prev_collected      numeric := 0;
  v_outstanding         numeric := 0;
  v_rails_take          numeric := 0;
  v_prev_rails_take     numeric := 0;
  v_take_rate           numeric := 0.025;
  v_settled_base        numeric := 0;
  v_reconciled_base     numeric := 0;
  v_unbatched_base      numeric := 0;

  -- Clinic / doctor / front_desk scalars
  v_appts_total         integer := 0;
  v_prev_appts          integer := 0;
  v_appts_arrived       integer := 0;
  v_prev_arrived        integer := 0;
  v_appts_fulfilled     integer := 0;
  v_appts_noshow        integer := 0;
  v_appts_cancelled     integer := 0;
  v_encs_total          integer := 0;
  v_prev_encs           integer := 0;
  v_encs_signed         integer := 0;
  v_prev_encs_signed    integer := 0;
  v_encs_draft          integer := 0;
  v_avg_doc_mins        numeric := 0;
  v_new_regs            integer := 0;
  v_claims_total        integer := 0;
  v_claims_redeemed     integer := 0;

  -- Lab scalars
  v_lab_ordered         integer := 0;
  v_prev_lab_ordered    integer := 0;
  v_lab_released        integer := 0;
  v_prev_lab_released   integer := 0;
  v_lab_within_sla      integer := 0;
  v_lab_avg_tat         numeric := 0;
  v_crit_open           integer := 0;
  v_crit_escalated      integer := 0;
  v_crit_acked          integer := 0;
  v_crit_avg_ack_mins   numeric := 0;

  -- Pharmacy scalars
  v_rx_written          integer := 0;
  v_rx_dispensed        integer := 0;
  v_prev_rx_dispensed   integer := 0;
  v_rx_pending          integer := 0;
  v_clean_dispenses     integer := 0;
  v_major_overrides     integer := 0;
  v_contra_blocks       integer := 0;
  v_active_holds        integer := 0;
  v_avg_fulfill_mins    numeric := 0;

  -- Governance scalars
  v_active_consents     integer := 0;
  v_audited_reads       integer := 0;
  v_bg_total            integer := 0;
  v_bg_unreviewed       integer := 0;
  v_open_incidents      integer := 0;
  v_write_frozen        boolean := false;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_is_super := EXISTS (
    SELECT 1
    FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
      AND fm.facility_id IS NULL
      AND fm.role = 'super_admin'
      AND fm.valid_from <= now()
      AND (fm.valid_until IS NULL OR fm.valid_until > now())
  );

  -- Authority-first (DB-11): concrete organization required + active facility access.
  IF p_organization_id IS NULL OR NOT (
    (SELECT authz.has_facility_access(p_organization_id))
    OR v_is_super
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_role_view IS NULL
     OR p_role_view NOT IN ('clinic', 'doctor', 'lab', 'pharmacy', 'front_desk') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  v_can_view := CASE p_role_view
    WHEN 'clinic' THEN
      v_is_super
      OR (SELECT authz.has_permission('billing.manage', p_organization_id))
      OR (SELECT authz.has_permission('staff.manage', p_organization_id))
      OR (SELECT authz.has_permission('encounter.write', p_organization_id))
    WHEN 'doctor' THEN
      v_is_super
      OR (SELECT authz.has_permission('encounter.write', p_organization_id))
      OR (SELECT authz.has_permission('staff.manage', p_organization_id))
    WHEN 'lab' THEN
      v_is_super
      OR (SELECT authz.has_permission('diagnostic_report.write', p_organization_id))
      OR (SELECT authz.has_permission('staff.manage', p_organization_id))
      OR (SELECT authz.has_permission('encounter.write', p_organization_id))
    WHEN 'pharmacy' THEN
      v_is_super
      OR (SELECT authz.has_permission('medication_dispense.write', p_organization_id))
      OR (SELECT authz.has_permission('staff.manage', p_organization_id))
    WHEN 'front_desk' THEN
      v_is_super
      OR (SELECT authz.has_permission('appointment.manage', p_organization_id))
      OR (SELECT authz.has_permission('appointment.write', p_organization_id))
      OR (SELECT authz.has_permission('patient.register', p_organization_id))
      OR (SELECT authz.has_permission('staff.manage', p_organization_id))
    ELSE false
  END;

  IF NOT v_can_view THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_can_fin := v_is_super
    OR (SELECT authz.has_permission('billing.manage', p_organization_id))
    OR (SELECT authz.has_permission('staff.manage', p_organization_id));

  v_days       := LEAST(GREATEST(COALESCE(p_days, 14), 7), 90);
  v_tz         := COALESCE((SELECT authz.facility_zone(p_organization_id)), 'Asia/Karachi');
  v_today      := (now() AT TIME ZONE v_tz)::date;
  v_start_date := v_today - (v_days - 1);
  v_since      := (v_start_date::timestamp AT TIME ZONE v_tz);
  v_prev_start := v_start_date - v_days;
  v_prev_since := (v_prev_start::timestamp AT TIME ZONE v_tz);

  -- ── Governance (shared across all role views, zero PHI) ───────────────────
  SELECT COUNT(*)::int
    INTO v_active_consents
  FROM public.consents c
  WHERE c.grantee_facility_id = p_organization_id
    AND c.status = 'active'
    AND (c.expires_at IS NULL OR c.expires_at > now());

  SELECT COUNT(*)::int
    INTO v_audited_reads
  FROM authz.audit_log al
  WHERE al.action = 'READ'
    AND al.ts >= v_since
    AND (
      (al.new_data ->> 'organization_id') = p_organization_id::text
      OR (
        (al.new_data ->> 'organization_id') IS NULL
        AND EXISTS (
          SELECT 1
          FROM public.facility_memberships fm
          WHERE fm.user_id = al.actor_uid
            AND fm.facility_id = p_organization_id
        )
      )
    );

  SELECT
    COUNT(*) FILTER (WHERE g.started_at >= v_since)::int,
    COUNT(*) FILTER (WHERE NOT EXISTS (
      SELECT 1 FROM public.break_glass_reviews r WHERE r.grant_id = g.id
    ))::int
  INTO v_bg_total, v_bg_unreviewed
  FROM public.break_glass_grants g
  WHERE g.facility_id = p_organization_id;

  SELECT COUNT(*)::int
    INTO v_open_incidents
  FROM public.incidents inc
  WHERE inc.organization_id = p_organization_id
    AND inc.resolved_at IS NULL;

  SELECT EXISTS (
    SELECT 1
    FROM public.facility_freezes ff
    WHERE ff.organization_id = p_organization_id
      AND ff.frozen IS TRUE
  )
  INTO v_write_frozen;

  -- ── Finance & Settlement Breakdowns (clinic view / finance-authorized) ────
  IF p_role_view = 'clinic' AND v_can_fin THEN
    SELECT
      COALESCE(SUM(i.total), 0),
      COALESCE(SUM(i.amount_paid), 0),
      COALESCE(SUM(GREATEST(i.total - i.amount_paid, 0)), 0)
    INTO v_billed, v_collected, v_outstanding
    FROM public.invoices i
    WHERE i.organization_id = p_organization_id
      AND i.status <> 'void'
      AND COALESCE(i.issued_at, i.created_at) >= v_since;

    SELECT COALESCE(SUM(pay.amount), 0)
      INTO v_prev_collected
    FROM public.payments pay
    WHERE pay.organization_id = p_organization_id
      AND pay.received_at >= v_prev_since
      AND pay.received_at < v_since;

    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'label',  pm.method,
          'count',  pm.cnt,
          'amount', pm.amt
        )
        ORDER BY pm.amt DESC, pm.method ASC
      ),
      '[]'::jsonb
    )
    INTO v_payment_methods
    FROM (
      SELECT
        pay.method,
        COUNT(*)::int AS cnt,
        COALESCE(SUM(pay.amount), 0) AS amt
      FROM public.payments pay
      WHERE pay.organization_id = p_organization_id
        AND pay.received_at >= v_since
      GROUP BY pay.method
    ) pm;

    SELECT COALESCE(
      (SELECT rr.rate FROM public.rail_rates rr WHERE rr.organization_id = p_organization_id),
      0.025
    ) INTO v_take_rate;

    SELECT
      COALESCE(SUM(CASE WHEN x.kind = 'rail_fee_reversal' THEN -x.base_amount ELSE x.base_amount END)
        FILTER (WHERE x.derived_status = 'settled'), 0),
      COALESCE(SUM(CASE WHEN x.kind = 'rail_fee_reversal' THEN -x.base_amount ELSE x.base_amount END)
        FILTER (WHERE x.derived_status = 'invoiced'), 0),
      COALESCE(SUM(CASE WHEN x.kind = 'rail_fee_reversal' THEN -x.base_amount ELSE x.base_amount END)
        FILTER (WHERE x.derived_status = 'accrued'), 0),
      COALESCE(SUM(x.fee_amount), 0)
    INTO v_settled_base, v_reconciled_base, v_unbatched_base, v_rails_take
    FROM (
      SELECT
        r.kind,
        r.base_amount,
        r.fee_amount,
        authz.rails_entry_status(r.payment_id, r.status) AS derived_status
      FROM public.rails_entries r
      WHERE r.organization_id = p_organization_id
        AND r.accrued_at >= v_since
    ) x;

    SELECT COALESCE(SUM(r.fee_amount), 0)
      INTO v_prev_rails_take
    FROM public.rails_entries r
    WHERE r.organization_id = p_organization_id
      AND r.accrued_at >= v_prev_since
      AND r.accrued_at < v_since;

    v_settlement_summary := jsonb_build_object(
      'settled',           v_settled_base,
      'reconciled',        v_reconciled_base,
      'unbatched_accrued', v_unbatched_base,
      'rails_take_total',  v_rails_take,
      'take_rate',         v_take_rate
    );
  END IF;

  -- ── Top Diagnoses (clinic & doctor views, zero PHI) ───────────────────────
  IF p_role_view IN ('clinic', 'doctor') THEN
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'code',    dx.diagnosis_code,
          'display', dx.diagnosis_display,
          'count',   dx.cnt
        )
        ORDER BY dx.cnt DESC, dx.diagnosis_code ASC
      ),
      '[]'::jsonb
    )
    INTO v_top_diagnoses
    FROM (
      SELECT
        e.diagnosis_code,
        COALESCE(MAX(NULLIF(btrim(e.diagnosis_display), '')), e.diagnosis_code) AS diagnosis_display,
        COUNT(*)::int AS cnt
      FROM public.encounters e
      WHERE e.organization_id = p_organization_id
        AND e.status <> 'entered-in-error'
        AND e.diagnosis_code IS NOT NULL
        AND COALESCE(e.period_start, e.created_at) >= v_since
      GROUP BY e.diagnosis_code
      ORDER BY cnt DESC, e.diagnosis_code ASC
      LIMIT 8
    ) dx;
  END IF;

  -- ── Hourly Queue Load (clinic & front_desk views, Asia/Karachi or facility TZ)
  IF p_role_view IN ('clinic', 'front_desk') THEN
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object('hour', hq.hr, 'count', hq.cnt)
        ORDER BY hq.hr ASC
      ),
      '[]'::jsonb
    )
    INTO v_hourly_queue
    FROM (
      SELECT
        EXTRACT(HOUR FROM (a.start_time AT TIME ZONE v_tz))::int AS hr,
        COUNT(*)::int AS cnt
      FROM public.appointments a
      WHERE a.organization_id = p_organization_id
        AND a.status <> 'entered-in-error'
        AND a.start_time IS NOT NULL
        AND (a.start_time AT TIME ZONE v_tz)::date BETWEEN v_start_date AND v_today
      GROUP BY 1
    ) hq;
  END IF;

  -- ── Lab Priority & SLA Breakdown (clinic & lab views) ─────────────────────
  IF p_role_view IN ('clinic', 'lab') THEN
    v_lab_policy := authz.lab_safety_policy(p_organization_id);

    WITH scoped_orders AS (
      SELECT
        sr.id,
        COALESCE(NULLIF(sr.priority, ''), 'routine') AS priority,
        sr.code_code,
        sr.code_display,
        COALESCE(sr.authored_on, sr.created_at) AS ordered_at,
        dr.issued_at,
        CASE COALESCE(NULLIF(sr.priority, ''), 'routine')
          WHEN 'stat'   THEN v_lab_policy.tat_target_stat_minutes
          WHEN 'urgent' THEN v_lab_policy.tat_target_urgent_minutes
          ELSE v_lab_policy.tat_target_routine_minutes
        END AS target_minutes
      FROM public.service_requests sr
      LEFT JOIN LATERAL (
        SELECT d.issued_at
        FROM public.diagnostic_reports d
        WHERE d.service_request_id = sr.id
          AND d.status IN ('final', 'amended', 'corrected', 'appended')
        ORDER BY d.issued_at DESC NULLS LAST, d.created_at DESC
        LIMIT 1
      ) dr ON true
      WHERE (sr.organization_id = p_organization_id OR sr.accepted_by_org = p_organization_id)
        AND sr.status NOT IN ('entered-in-error', 'revoked')
        AND COALESCE(sr.authored_on, sr.created_at) >= v_since
    ),
    prio_stats AS (
      SELECT
        so.priority,
        COUNT(*)::int AS total,
        COUNT(*) FILTER (
          WHERE so.issued_at IS NOT NULL
            AND (EXTRACT(EPOCH FROM (so.issued_at - so.ordered_at)) / 60.0) <= so.target_minutes
        )::int AS within_sla,
        ROUND(
          AVG(GREATEST(EXTRACT(EPOCH FROM (so.issued_at - so.ordered_at)) / 60.0, 0))
            FILTER (WHERE so.issued_at IS NOT NULL),
          1
        ) AS avg_tat_minutes
      FROM scoped_orders so
      GROUP BY so.priority
    )
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'priority',        ps.priority,
          'total',           ps.total,
          'within_sla',      ps.within_sla,
          'avg_tat_minutes', COALESCE(ps.avg_tat_minutes, 0)
        )
        ORDER BY CASE ps.priority WHEN 'stat' THEN 1 WHEN 'urgent' THEN 2 ELSE 3 END
      ),
      '[]'::jsonb
    )
    INTO v_lab_priorities
    FROM prio_stats ps;

    IF p_role_view = 'lab' THEN
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'code',    lp.code_code,
            'display', lp.code_display,
            'count',   lp.cnt
          )
          ORDER BY lp.cnt DESC, lp.code_display ASC
        ),
        '[]'::jsonb
      )
      INTO v_top_lab_panels
      FROM (
        SELECT
          COALESCE(sr.code_code, 'panel') AS code_code,
          COALESCE(MAX(NULLIF(btrim(sr.code_display), '')), COALESCE(sr.code_code, 'panel')) AS code_display,
          COUNT(*)::int AS cnt
        FROM public.service_requests sr
        WHERE (sr.organization_id = p_organization_id OR sr.accepted_by_org = p_organization_id)
          AND sr.status NOT IN ('entered-in-error', 'revoked')
          AND COALESCE(sr.authored_on, sr.created_at) >= v_since
        GROUP BY COALESCE(sr.code_code, 'panel')
        ORDER BY cnt DESC, code_display ASC
        LIMIT 8
      ) lp;
    END IF;
  END IF;

  -- ── Pharmacy Safety Posture (clinic & pharmacy views) ─────────────────────
  IF p_role_view IN ('clinic', 'pharmacy') THEN
    SELECT
      COUNT(*) FILTER (
        WHERE (md.interaction_ack IS NULL OR md.interaction_ack = '[]'::jsonb OR md.interaction_ack = 'null'::jsonb)
          AND NOT EXISTS (SELECT 1 FROM public.medication_safety_holds h WHERE h.dispense_id = md.id)
      )::int,
      COUNT(*) FILTER (
        WHERE (md.interaction_ack IS NOT NULL AND md.interaction_ack <> '[]'::jsonb AND md.interaction_ack <> 'null'::jsonb)
      )::int
    INTO v_clean_dispenses, v_major_overrides
    FROM public.medication_dispenses md
    LEFT JOIN public.medication_requests mr ON mr.id = md.medication_request_id
    WHERE (md.organization_id = p_organization_id OR mr.organization_id = p_organization_id)
      AND md.status <> 'entered-in-error'
      AND COALESCE(md.handed_over_at, md.created_at) >= v_since;

    SELECT
      v_major_overrides + COUNT(*) FILTER (WHERE h.status IN ('overridden', 'dispensed') AND h.placed_at >= v_since)::int,
      COUNT(*) FILTER (
        WHERE h.placed_at >= v_since
          AND EXISTS (
            SELECT 1
            FROM jsonb_array_elements(COALESCE(h.findings, '[]'::jsonb)) f
            WHERE f ->> 'tier' = 'contraindicated'
          )
      )::int,
      COUNT(*) FILTER (WHERE h.status = 'active')::int
    INTO v_major_overrides, v_contra_blocks, v_active_holds
    FROM public.medication_safety_holds h
    LEFT JOIN public.medication_requests mr ON mr.id = h.medication_request_id
    WHERE h.organization_id = p_organization_id
       OR mr.organization_id = p_organization_id;

    v_pharmacy_safety := jsonb_build_object(
      'clean_dispenses',        v_clean_dispenses,
      'major_overrides',        v_major_overrides,
      'contraindicated_blocks', v_contra_blocks,
      'active_holds',           v_active_holds
    );

    IF p_role_view = 'pharmacy' THEN
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'code',    tm.med_code,
            'display', tm.med_display,
            'count',   tm.cnt
          )
          ORDER BY tm.cnt DESC, tm.med_display ASC
        ),
        '[]'::jsonb
      )
      INTO v_top_medications
      FROM (
        SELECT
          COALESCE(md.dispensed_code_code, mr.medication_code_code, 'rx') AS med_code,
          COALESCE(
            MAX(NULLIF(btrim(md.dispensed_code_display), '')),
            MAX(NULLIF(btrim(mr.medication_code_display), '')),
            'Medication'
          ) AS med_display,
          COUNT(*)::int AS cnt
        FROM public.medication_dispenses md
        LEFT JOIN public.medication_requests mr ON mr.id = md.medication_request_id
        WHERE (md.organization_id = p_organization_id OR mr.organization_id = p_organization_id)
          AND md.status <> 'entered-in-error'
          AND COALESCE(md.handed_over_at, md.created_at) >= v_since
        GROUP BY COALESCE(md.dispensed_code_code, mr.medication_code_code, 'rx')
        ORDER BY cnt DESC, med_display ASC
        LIMIT 8
      ) tm;
    END IF;
  END IF;

  -- ── Per-View Daily Series & KPIs ──────────────────────────────────────────
  IF p_role_view = 'clinic' THEN
    SELECT
      COUNT(*)::int,
      COUNT(*) FILTER (WHERE a.status IN ('arrived', 'checked-in', 'fulfilled'))::int
    INTO v_appts_total, v_appts_arrived
    FROM public.appointments a
    WHERE a.organization_id = p_organization_id
      AND a.status <> 'entered-in-error'
      AND COALESCE((a.start_time AT TIME ZONE v_tz)::date, a.desired_date, (a.created_at AT TIME ZONE v_tz)::date)
          BETWEEN v_start_date AND v_today;

    SELECT COUNT(*)::int INTO v_prev_appts
    FROM public.appointments a
    WHERE a.organization_id = p_organization_id
      AND a.status <> 'entered-in-error'
      AND COALESCE((a.start_time AT TIME ZONE v_tz)::date, a.desired_date, (a.created_at AT TIME ZONE v_tz)::date)
          BETWEEN v_prev_start AND (v_start_date - 1);

    SELECT COUNT(*)::int INTO v_encs_total
    FROM public.encounters e
    WHERE e.organization_id = p_organization_id
      AND e.status <> 'entered-in-error'
      AND (COALESCE(e.period_start, e.created_at) AT TIME ZONE v_tz)::date BETWEEN v_start_date AND v_today;

    SELECT COUNT(*)::int INTO v_prev_encs
    FROM public.encounters e
    WHERE e.organization_id = p_organization_id
      AND e.status <> 'entered-in-error'
      AND (COALESCE(e.period_start, e.created_at) AT TIME ZONE v_tz)::date BETWEEN v_prev_start AND (v_start_date - 1);

    WITH days AS (
      SELECT gs::date AS d
      FROM generate_series(v_start_date, v_today, interval '1 day') AS gs
    ),
    appt_d AS (
      SELECT
        COALESCE((a.start_time AT TIME ZONE v_tz)::date, a.desired_date, (a.created_at AT TIME ZONE v_tz)::date) AS d,
        COUNT(*)::int AS cnt
      FROM public.appointments a
      WHERE a.organization_id = p_organization_id
        AND a.status <> 'entered-in-error'
        AND COALESCE((a.start_time AT TIME ZONE v_tz)::date, a.desired_date, (a.created_at AT TIME ZONE v_tz)::date)
            BETWEEN v_start_date AND v_today
      GROUP BY 1
    ),
    enc_d AS (
      SELECT
        (COALESCE(e.period_start, e.created_at) AT TIME ZONE v_tz)::date AS d,
        COUNT(*)::int AS cnt
      FROM public.encounters e
      WHERE e.organization_id = p_organization_id
        AND e.status <> 'entered-in-error'
        AND (COALESCE(e.period_start, e.created_at) AT TIME ZONE v_tz)::date BETWEEN v_start_date AND v_today
      GROUP BY 1
    ),
    pay_d AS (
      SELECT
        (pay.received_at AT TIME ZONE v_tz)::date AS d,
        COALESCE(SUM(pay.amount), 0) AS rev
      FROM public.payments pay
      WHERE v_can_fin
        AND pay.organization_id = p_organization_id
        AND (pay.received_at AT TIME ZONE v_tz)::date BETWEEN v_start_date AND v_today
      GROUP BY 1
    )
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'date',      to_char(days.d, 'YYYY-MM-DD'),
          'primary',   COALESCE(appt_d.cnt, 0),
          'secondary', COALESCE(enc_d.cnt, 0),
          'revenue',   COALESCE(pay_d.rev, 0)
        )
        ORDER BY days.d ASC
      ),
      '[]'::jsonb
    )
    INTO v_daily_series
    FROM days
    LEFT JOIN appt_d ON appt_d.d = days.d
    LEFT JOIN enc_d  ON enc_d.d = days.d
    LEFT JOIN pay_d  ON pay_d.d = days.d;

    v_kpis := jsonb_build_array(
      jsonb_build_object(
        'key', 'revenue_collected', 'label', 'Revenue collected',
        'value', v_collected, 'unit', 'PKR',
        'delta_pct', CASE WHEN v_prev_collected > 0 THEN ROUND(((v_collected - v_prev_collected) / v_prev_collected) * 100, 1) ELSE NULL END
      ),
      jsonb_build_object(
        'key', 'rails_take', 'label', 'Wumi Rails fee',
        'value', v_rails_take, 'unit', 'PKR',
        'delta_pct', CASE WHEN v_prev_rails_take > 0 THEN ROUND(((v_rails_take - v_prev_rails_take) / v_prev_rails_take) * 100, 1) ELSE NULL END
      ),
      jsonb_build_object(
        'key', 'collection_rate', 'label', 'Collection rate',
        'value', CASE WHEN v_billed > 0 THEN ROUND((v_collected / v_billed) * 100, 1) ELSE 0 END,
        'unit', '%', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'encounters_total', 'label', 'Encounters',
        'value', v_encs_total, 'unit', 'count',
        'delta_pct', CASE WHEN v_prev_encs > 0 THEN ROUND(((v_encs_total - v_prev_encs)::numeric / v_prev_encs) * 100, 1) ELSE NULL END
      ),
      jsonb_build_object(
        'key', 'appointments_total', 'label', 'Appointments',
        'value', v_appts_total, 'unit', 'count',
        'delta_pct', CASE WHEN v_prev_appts > 0 THEN ROUND(((v_appts_total - v_prev_appts)::numeric / v_prev_appts) * 100, 1) ELSE NULL END
      ),
      jsonb_build_object(
        'key', 'outstanding_balance', 'label', 'Outstanding AR',
        'value', v_outstanding, 'unit', 'PKR', 'delta_pct', NULL
      )
    );

  ELSIF p_role_view = 'doctor' THEN
    SELECT
      COUNT(*) FILTER (WHERE e.status = 'finished')::int,
      COUNT(*) FILTER (WHERE e.status IN ('in-progress', 'planned', 'arrived', 'triaged'))::int,
      COALESCE(ROUND(AVG(
        GREATEST(EXTRACT(EPOCH FROM (e.period_end - e.period_start)) / 60.0, 0)
      ) FILTER (WHERE e.status = 'finished' AND e.period_start IS NOT NULL AND e.period_end IS NOT NULL), 1), 0)
    INTO v_encs_signed, v_encs_draft, v_avg_doc_mins
    FROM public.encounters e
    WHERE e.organization_id = p_organization_id
      AND e.status <> 'entered-in-error'
      AND (COALESCE(e.period_start, e.created_at) AT TIME ZONE v_tz)::date BETWEEN v_start_date AND v_today;

    SELECT COUNT(*)::int INTO v_prev_encs_signed
    FROM public.encounters e
    WHERE e.organization_id = p_organization_id
      AND e.status = 'finished'
      AND (COALESCE(e.period_start, e.created_at) AT TIME ZONE v_tz)::date BETWEEN v_prev_start AND (v_start_date - 1);

    SELECT
      COUNT(*)::int,
      COUNT(*) FILTER (WHERE a.status = 'fulfilled')::int,
      COUNT(*) FILTER (WHERE a.status = 'noshow')::int
    INTO v_appts_total, v_appts_fulfilled, v_appts_noshow
    FROM public.appointments a
    WHERE a.organization_id = p_organization_id
      AND a.status <> 'entered-in-error'
      AND COALESCE((a.start_time AT TIME ZONE v_tz)::date, a.desired_date, (a.created_at AT TIME ZONE v_tz)::date)
          BETWEEN v_start_date AND v_today;

    SELECT COUNT(*)::int INTO v_lab_ordered
    FROM public.service_requests sr
    WHERE sr.organization_id = p_organization_id
      AND sr.status NOT IN ('entered-in-error', 'revoked')
      AND COALESCE(sr.authored_on, sr.created_at) >= v_since;

    SELECT COUNT(*)::int INTO v_crit_open
    FROM public.lab_critical_alerts lca
    WHERE lca.organization_id = p_organization_id
      AND lca.status IN ('open', 'escalated');

    SELECT
      COUNT(*)::int,
      COUNT(*) FILTER (WHERE mr.status = 'completed')::int
    INTO v_rx_written, v_rx_dispensed
    FROM public.medication_requests mr
    WHERE mr.organization_id = p_organization_id
      AND mr.status NOT IN ('entered-in-error', 'cancelled', 'stopped')
      AND COALESCE(mr.authored_on, mr.created_at) >= v_since;

    WITH days AS (
      SELECT gs::date AS d
      FROM generate_series(v_start_date, v_today, interval '1 day') AS gs
    ),
    enc_d AS (
      SELECT
        (COALESCE(e.period_start, e.created_at) AT TIME ZONE v_tz)::date AS d,
        COUNT(*) FILTER (WHERE e.status = 'finished')::int AS signed_cnt,
        COUNT(*) FILTER (WHERE e.status IN ('in-progress', 'planned', 'arrived', 'triaged'))::int AS open_cnt
      FROM public.encounters e
      WHERE e.organization_id = p_organization_id
        AND e.status <> 'entered-in-error'
        AND (COALESCE(e.period_start, e.created_at) AT TIME ZONE v_tz)::date BETWEEN v_start_date AND v_today
      GROUP BY 1
    )
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'date',      to_char(days.d, 'YYYY-MM-DD'),
          'primary',   COALESCE(enc_d.signed_cnt, 0),
          'secondary', COALESCE(enc_d.open_cnt, 0),
          'revenue',   0
        )
        ORDER BY days.d ASC
      ),
      '[]'::jsonb
    )
    INTO v_daily_series
    FROM days
    LEFT JOIN enc_d ON enc_d.d = days.d;

    v_kpis := jsonb_build_array(
      jsonb_build_object(
        'key', 'encounters_signed', 'label', 'Signed encounters',
        'value', v_encs_signed, 'unit', 'count',
        'delta_pct', CASE WHEN v_prev_encs_signed > 0 THEN ROUND(((v_encs_signed - v_prev_encs_signed)::numeric / v_prev_encs_signed) * 100, 1) ELSE NULL END
      ),
      jsonb_build_object(
        'key', 'open_drafts', 'label', 'Open drafts',
        'value', v_encs_draft, 'unit', 'count', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'completion_rate', 'label', 'Visit completion',
        'value', CASE WHEN v_appts_total > 0 THEN ROUND((v_appts_fulfilled::numeric / v_appts_total) * 100, 1) ELSE 0 END,
        'unit', '%', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'lab_orders_placed', 'label', 'Lab orders placed',
        'value', v_lab_ordered, 'unit', 'count', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'critical_alerts_pending', 'label', 'Pending critical alerts',
        'value', v_crit_open, 'unit', 'count', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'prescriptions_written', 'label', 'Prescriptions written',
        'value', v_rx_written, 'unit', 'count', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'dispensed_rate', 'label', 'Rx dispensed rate',
        'value', CASE WHEN v_rx_written > 0 THEN ROUND((v_rx_dispensed::numeric / v_rx_written) * 100, 1) ELSE 0 END,
        'unit', '%', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'avg_doc_minutes', 'label', 'Avg encounter duration',
        'value', v_avg_doc_mins, 'unit', 'min', 'delta_pct', NULL
      )
    );

  ELSIF p_role_view = 'lab' THEN
    WITH scoped_orders AS (
      SELECT
        sr.id,
        COALESCE(NULLIF(sr.priority, ''), 'routine') AS priority,
        COALESCE(sr.authored_on, sr.created_at) AS ordered_at,
        dr.issued_at,
        CASE COALESCE(NULLIF(sr.priority, ''), 'routine')
          WHEN 'stat'   THEN v_lab_policy.tat_target_stat_minutes
          WHEN 'urgent' THEN v_lab_policy.tat_target_urgent_minutes
          ELSE v_lab_policy.tat_target_routine_minutes
        END AS target_minutes
      FROM public.service_requests sr
      LEFT JOIN LATERAL (
        SELECT d.issued_at
        FROM public.diagnostic_reports d
        WHERE d.service_request_id = sr.id
          AND d.status IN ('final', 'amended', 'corrected', 'appended')
        ORDER BY d.issued_at DESC NULLS LAST, d.created_at DESC
        LIMIT 1
      ) dr ON true
      WHERE (sr.organization_id = p_organization_id OR sr.accepted_by_org = p_organization_id)
        AND sr.status NOT IN ('entered-in-error', 'revoked')
        AND COALESCE(sr.authored_on, sr.created_at) >= v_since
    )
    SELECT
      COUNT(*)::int,
      COUNT(*) FILTER (WHERE so.issued_at IS NOT NULL)::int,
      COUNT(*) FILTER (
        WHERE so.issued_at IS NOT NULL
          AND (EXTRACT(EPOCH FROM (so.issued_at - so.ordered_at)) / 60.0) <= so.target_minutes
      )::int,
      COALESCE(ROUND(AVG(
        GREATEST(EXTRACT(EPOCH FROM (so.issued_at - so.ordered_at)) / 60.0, 0)
      ) FILTER (WHERE so.issued_at IS NOT NULL), 1), 0)
    INTO v_lab_ordered, v_lab_released, v_lab_within_sla, v_lab_avg_tat
    FROM scoped_orders so;

    SELECT COUNT(*)::int INTO v_prev_lab_ordered
    FROM public.service_requests sr
    WHERE (sr.organization_id = p_organization_id OR sr.accepted_by_org = p_organization_id)
      AND sr.status NOT IN ('entered-in-error', 'revoked')
      AND COALESCE(sr.authored_on, sr.created_at) >= v_prev_since
      AND COALESCE(sr.authored_on, sr.created_at) < v_since;

    SELECT COUNT(*)::int INTO v_prev_lab_released
    FROM public.diagnostic_reports dr
    WHERE (
      dr.organization_id = p_organization_id
      OR EXISTS (
        SELECT 1 FROM public.service_requests sr
        WHERE sr.id = dr.service_request_id AND sr.organization_id = p_organization_id
      )
    )
      AND dr.status IN ('final', 'amended', 'corrected', 'appended')
      AND COALESCE(dr.issued_at, dr.created_at) >= v_prev_since
      AND COALESCE(dr.issued_at, dr.created_at) < v_since;

    SELECT
      COUNT(*) FILTER (WHERE lca.status = 'open')::int,
      COUNT(*) FILTER (WHERE lca.status = 'escalated')::int,
      COUNT(*) FILTER (WHERE lca.status = 'acknowledged' AND lca.flagged_at >= v_since)::int,
      COALESCE(ROUND(AVG(
        GREATEST(EXTRACT(EPOCH FROM (lca.acknowledged_at - lca.flagged_at)) / 60.0, 0)
      ) FILTER (WHERE lca.acknowledged_at IS NOT NULL AND lca.flagged_at >= v_since), 1), 0)
    INTO v_crit_open, v_crit_escalated, v_crit_acked, v_crit_avg_ack_mins
    FROM public.lab_critical_alerts lca
    WHERE lca.organization_id = p_organization_id
       OR lca.lab_organization_id = p_organization_id;

    WITH days AS (
      SELECT gs::date AS d
      FROM generate_series(v_start_date, v_today, interval '1 day') AS gs
    ),
    ord_d AS (
      SELECT
        (COALESCE(sr.authored_on, sr.created_at) AT TIME ZONE v_tz)::date AS d,
        COUNT(*)::int AS cnt
      FROM public.service_requests sr
      WHERE (sr.organization_id = p_organization_id OR sr.accepted_by_org = p_organization_id)
        AND sr.status NOT IN ('entered-in-error', 'revoked')
        AND (COALESCE(sr.authored_on, sr.created_at) AT TIME ZONE v_tz)::date BETWEEN v_start_date AND v_today
      GROUP BY 1
    ),
    rel_d AS (
      SELECT
        (COALESCE(dr.issued_at, dr.effective_time, dr.created_at) AT TIME ZONE v_tz)::date AS d,
        COUNT(*)::int AS cnt
      FROM public.diagnostic_reports dr
      WHERE (
        dr.organization_id = p_organization_id
        OR EXISTS (
          SELECT 1 FROM public.service_requests sr
          WHERE sr.id = dr.service_request_id AND sr.organization_id = p_organization_id
        )
      )
        AND dr.status IN ('final', 'amended', 'corrected', 'appended')
        AND (COALESCE(dr.issued_at, dr.effective_time, dr.created_at) AT TIME ZONE v_tz)::date
            BETWEEN v_start_date AND v_today
      GROUP BY 1
    )
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'date',      to_char(days.d, 'YYYY-MM-DD'),
          'primary',   COALESCE(rel_d.cnt, 0),
          'secondary', COALESCE(ord_d.cnt, 0),
          'revenue',   0
        )
        ORDER BY days.d ASC
      ),
      '[]'::jsonb
    )
    INTO v_daily_series
    FROM days
    LEFT JOIN rel_d ON rel_d.d = days.d
    LEFT JOIN ord_d ON ord_d.d = days.d;

    v_kpis := jsonb_build_array(
      jsonb_build_object(
        'key', 'tests_ordered', 'label', 'Lab orders',
        'value', v_lab_ordered, 'unit', 'count',
        'delta_pct', CASE WHEN v_prev_lab_ordered > 0 THEN ROUND(((v_lab_ordered - v_prev_lab_ordered)::numeric / v_prev_lab_ordered) * 100, 1) ELSE NULL END
      ),
      jsonb_build_object(
        'key', 'reports_released', 'label', 'Reports released',
        'value', v_lab_released, 'unit', 'count',
        'delta_pct', CASE WHEN v_prev_lab_released > 0 THEN ROUND(((v_lab_released - v_prev_lab_released)::numeric / v_prev_lab_released) * 100, 1) ELSE NULL END
      ),
      jsonb_build_object(
        'key', 'sla_compliance_pct', 'label', 'TAT SLA compliance',
        'value', CASE WHEN v_lab_released > 0 THEN ROUND((v_lab_within_sla::numeric / v_lab_released) * 100, 1) ELSE 100 END,
        'unit', '%', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'avg_tat_minutes', 'label', 'Avg turnaround',
        'value', v_lab_avg_tat, 'unit', 'min', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'critical_open', 'label', 'Open critical alerts',
        'value', v_crit_open + v_crit_escalated, 'unit', 'count', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'avg_ack_minutes', 'label', 'Avg critical ack',
        'value', v_crit_avg_ack_mins, 'unit', 'min', 'delta_pct', NULL
      )
    );

  ELSIF p_role_view = 'pharmacy' THEN
    SELECT
      COUNT(*)::int,
      COALESCE(ROUND(AVG(
        GREATEST(EXTRACT(EPOCH FROM (COALESCE(md.handed_over_at, md.created_at) - COALESCE(mr.authored_on, mr.created_at))) / 60.0, 0)
      ), 1), 0)
    INTO v_rx_dispensed, v_avg_fulfill_mins
    FROM public.medication_dispenses md
    LEFT JOIN public.medication_requests mr ON mr.id = md.medication_request_id
    WHERE (md.organization_id = p_organization_id OR mr.organization_id = p_organization_id)
      AND md.status <> 'entered-in-error'
      AND COALESCE(md.handed_over_at, md.created_at) >= v_since;

    SELECT COUNT(*)::int INTO v_prev_rx_dispensed
    FROM public.medication_dispenses md
    LEFT JOIN public.medication_requests mr ON mr.id = md.medication_request_id
    WHERE (md.organization_id = p_organization_id OR mr.organization_id = p_organization_id)
      AND md.status <> 'entered-in-error'
      AND COALESCE(md.handed_over_at, md.created_at) >= v_prev_since
      AND COALESCE(md.handed_over_at, md.created_at) < v_since;

    SELECT COUNT(*)::int INTO v_rx_pending
    FROM public.medication_requests mr
    WHERE (mr.organization_id = p_organization_id OR mr.accepted_by_org = p_organization_id)
      AND mr.status IN ('active', 'on-hold');

    WITH days AS (
      SELECT gs::date AS d
      FROM generate_series(v_start_date, v_today, interval '1 day') AS gs
    ),
    disp_d AS (
      SELECT
        (COALESCE(md.handed_over_at, md.created_at) AT TIME ZONE v_tz)::date AS d,
        COUNT(*)::int AS cnt
      FROM public.medication_dispenses md
      LEFT JOIN public.medication_requests mr ON mr.id = md.medication_request_id
      WHERE (md.organization_id = p_organization_id OR mr.organization_id = p_organization_id)
        AND md.status <> 'entered-in-error'
        AND (COALESCE(md.handed_over_at, md.created_at) AT TIME ZONE v_tz)::date BETWEEN v_start_date AND v_today
      GROUP BY 1
    ),
    req_d AS (
      SELECT
        (COALESCE(mr.accepted_at, mr.authored_on, mr.created_at) AT TIME ZONE v_tz)::date AS d,
        COUNT(*)::int AS cnt
      FROM public.medication_requests mr
      WHERE (mr.organization_id = p_organization_id OR mr.accepted_by_org = p_organization_id)
        AND mr.status <> 'entered-in-error'
        AND (COALESCE(mr.accepted_at, mr.authored_on, mr.created_at) AT TIME ZONE v_tz)::date
            BETWEEN v_start_date AND v_today
      GROUP BY 1
    )
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'date',      to_char(days.d, 'YYYY-MM-DD'),
          'primary',   COALESCE(disp_d.cnt, 0),
          'secondary', COALESCE(req_d.cnt, 0),
          'revenue',   0
        )
        ORDER BY days.d ASC
      ),
      '[]'::jsonb
    )
    INTO v_daily_series
    FROM days
    LEFT JOIN disp_d ON disp_d.d = days.d
    LEFT JOIN req_d  ON req_d.d = days.d;

    v_kpis := jsonb_build_array(
      jsonb_build_object(
        'key', 'dispenses_completed', 'label', 'Dispenses completed',
        'value', v_rx_dispensed, 'unit', 'count',
        'delta_pct', CASE WHEN v_prev_rx_dispensed > 0 THEN ROUND(((v_rx_dispensed - v_prev_rx_dispensed)::numeric / v_prev_rx_dispensed) * 100, 1) ELSE NULL END
      ),
      jsonb_build_object(
        'key', 'rx_pending', 'label', 'Pending queue',
        'value', v_rx_pending, 'unit', 'count', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'active_safety_holds', 'label', 'Active safety holds',
        'value', v_active_holds, 'unit', 'count', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'safety_clean_rate', 'label', 'Clean dispense rate',
        'value', CASE WHEN v_rx_dispensed > 0 THEN ROUND((v_clean_dispenses::numeric / v_rx_dispensed) * 100, 1) ELSE 100 END,
        'unit', '%', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'avg_fulfillment_minutes', 'label', 'Avg fulfillment time',
        'value', v_avg_fulfill_mins, 'unit', 'min', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'major_overrides', 'label', 'Safety overrides',
        'value', v_major_overrides, 'unit', 'count', 'delta_pct', NULL
      )
    );

  ELSIF p_role_view = 'front_desk' THEN
    SELECT
      COUNT(*)::int,
      COUNT(*) FILTER (WHERE a.status IN ('arrived', 'checked-in', 'fulfilled'))::int,
      COUNT(*) FILTER (WHERE a.status = 'noshow')::int,
      COUNT(*) FILTER (WHERE a.status = 'cancelled')::int
    INTO v_appts_total, v_appts_arrived, v_appts_noshow, v_appts_cancelled
    FROM public.appointments a
    WHERE a.organization_id = p_organization_id
      AND a.status <> 'entered-in-error'
      AND COALESCE((a.start_time AT TIME ZONE v_tz)::date, a.desired_date, (a.created_at AT TIME ZONE v_tz)::date)
          BETWEEN v_start_date AND v_today;

    SELECT
      COUNT(*)::int,
      COUNT(*) FILTER (WHERE a.status IN ('arrived', 'checked-in', 'fulfilled'))::int
    INTO v_prev_appts, v_prev_arrived
    FROM public.appointments a
    WHERE a.organization_id = p_organization_id
      AND a.status <> 'entered-in-error'
      AND COALESCE((a.start_time AT TIME ZONE v_tz)::date, a.desired_date, (a.created_at AT TIME ZONE v_tz)::date)
          BETWEEN v_prev_start AND (v_start_date - 1);

    SELECT COUNT(*)::int INTO v_new_regs
    FROM public.patients p
    WHERE p.merged_into IS NULL
      AND p.created_at >= v_since
      AND (
        p.managing_organization = p_organization_id
        OR EXISTS (SELECT 1 FROM public.appointments a WHERE a.patient_id = p.id AND a.organization_id = p_organization_id)
        OR EXISTS (SELECT 1 FROM public.encounters e WHERE e.patient_id = p.id AND e.organization_id = p_organization_id)
      );

    SELECT
      COUNT(*)::int,
      COUNT(*) FILTER (WHERE pcc.status = 'redeemed')::int
    INTO v_claims_total, v_claims_redeemed
    FROM public.patient_claim_codes pcc
    JOIN public.patients p ON p.id = pcc.patient_id
    WHERE pcc.created_at >= v_since
      AND (
        p.managing_organization = p_organization_id
        OR EXISTS (SELECT 1 FROM public.appointments a WHERE a.patient_id = p.id AND a.organization_id = p_organization_id)
        OR EXISTS (SELECT 1 FROM public.encounters e WHERE e.patient_id = p.id AND e.organization_id = p_organization_id)
      );

    WITH days AS (
      SELECT gs::date AS d
      FROM generate_series(v_start_date, v_today, interval '1 day') AS gs
    ),
    fd_d AS (
      SELECT
        COALESCE((a.start_time AT TIME ZONE v_tz)::date, a.desired_date, (a.created_at AT TIME ZONE v_tz)::date) AS d,
        COUNT(*) FILTER (WHERE a.status IN ('arrived', 'checked-in', 'fulfilled'))::int AS arrived_cnt,
        COUNT(*)::int AS total_cnt
      FROM public.appointments a
      WHERE a.organization_id = p_organization_id
        AND a.status <> 'entered-in-error'
        AND COALESCE((a.start_time AT TIME ZONE v_tz)::date, a.desired_date, (a.created_at AT TIME ZONE v_tz)::date)
            BETWEEN v_start_date AND v_today
      GROUP BY 1
    )
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'date',      to_char(days.d, 'YYYY-MM-DD'),
          'primary',   COALESCE(fd_d.arrived_cnt, 0),
          'secondary', COALESCE(fd_d.total_cnt, 0),
          'revenue',   0
        )
        ORDER BY days.d ASC
      ),
      '[]'::jsonb
    )
    INTO v_daily_series
    FROM days
    LEFT JOIN fd_d ON fd_d.d = days.d;

    v_kpis := jsonb_build_array(
      jsonb_build_object(
        'key', 'appointments_booked', 'label', 'Total appointments',
        'value', v_appts_total, 'unit', 'count',
        'delta_pct', CASE WHEN v_prev_appts > 0 THEN ROUND(((v_appts_total - v_prev_appts)::numeric / v_prev_appts) * 100, 1) ELSE NULL END
      ),
      jsonb_build_object(
        'key', 'arrivals_completed', 'label', 'Arrivals & check-ins',
        'value', v_appts_arrived, 'unit', 'count',
        'delta_pct', CASE WHEN v_prev_arrived > 0 THEN ROUND(((v_appts_arrived - v_prev_arrived)::numeric / v_prev_arrived) * 100, 1) ELSE NULL END
      ),
      jsonb_build_object(
        'key', 'noshow_rate', 'label', 'No-show rate',
        'value', CASE WHEN v_appts_total > 0 THEN ROUND((v_appts_noshow::numeric / v_appts_total) * 100, 1) ELSE 0 END,
        'unit', '%', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'cancelled_count', 'label', 'Cancelled visits',
        'value', v_appts_cancelled, 'unit', 'count', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'new_registrations', 'label', 'New registrations',
        'value', v_new_regs, 'unit', 'count', 'delta_pct', NULL
      ),
      jsonb_build_object(
        'key', 'claim_redemption_rate', 'label', 'Claim redemption rate',
        'value', CASE WHEN v_claims_total > 0 THEN ROUND((v_claims_redeemed::numeric / v_claims_total) * 100, 1) ELSE 0 END,
        'unit', '%', 'delta_pct', NULL
      )
    );
  END IF;

  RETURN jsonb_build_object(
    'organization_id', p_organization_id,
    'role_view',       p_role_view,
    'window_days',     v_days,
    'timezone',        v_tz,
    'kpis',            v_kpis,
    'daily_series',    v_daily_series,
    'breakdowns', jsonb_build_object(
      'payment_methods',    v_payment_methods,
      'top_diagnoses',      v_top_diagnoses,
      'lab_priorities',     v_lab_priorities,
      'top_lab_panels',     v_top_lab_panels,
      'pharmacy_safety',    v_pharmacy_safety,
      'top_medications',    v_top_medications,
      'hourly_queue',       v_hourly_queue,
      'settlement_summary', v_settlement_summary
    ),
    'governance', jsonb_build_object(
      'active_consents',        v_active_consents,
      'audited_reads',          v_audited_reads,
      'break_glass_total',      v_bg_total,
      'break_glass_unreviewed', v_bg_unreviewed,
      'open_incidents',         v_open_incidents,
      'write_frozen',           v_write_frozen
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_role_analytics(uuid, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_role_analytics(uuid, text, integer) TO authenticated;

COMMENT ON FUNCTION public.api_get_role_analytics(uuid, text, integer) IS
  'Role-tailored zero-PHI operational analytics (clinic, doctor, lab, pharmacy, front_desk) scoped to one concrete facility over 7..90 days.';


-- -----------------------------------------------------------------------------
-- 2. public.api_get_patient_health_analytics
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_get_patient_health_analytics(
  p_patient_id uuid    DEFAULT NULL,
  p_days       integer DEFAULT 90
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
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
      AND mr.status = 'active'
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
$$;

REVOKE ALL ON FUNCTION public.api_get_patient_health_analytics(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_patient_health_analytics(uuid, integer) TO authenticated;

COMMENT ON FUNCTION public.api_get_patient_health_analytics(uuid, integer) IS
  'Longitudinal patient health telemetry (summary KPIs, 6 vital trends, quantitative lab trends, privacy pulse) with self/proxy/clinician consent gating and AUDIT-02 cross-actor logging.';


-- -----------------------------------------------------------------------------
-- 3. public.api_get_platform_analytics
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_get_platform_analytics(
  p_days integer DEFAULT 30
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid := (SELECT auth.uid());
  v_days       integer;
  v_tz         CONSTANT text := 'Asia/Karachi';
  v_today      date;
  v_start_date date;
  v_since      timestamptz;

  v_organizations      jsonb;
  v_facilities_by_type jsonb;
  v_daily_activity     jsonb;

  v_net_encounters     integer := 0;
  v_net_lab_reports    integer := 0;
  v_net_dispenses      integer := 0;
  v_rails_gmv_total    numeric := 0;
  v_rails_fee_total    numeric := 0;
  v_total_batches      integer := 0;
  v_open_incidents     integer := 0;
  v_unreviewed_bg      integer := 0;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Exact super_admin gate from 20261130000207_organizations_and_staff_invites.sql
  IF NOT (SELECT authz.is_active(v_uid)) OR NOT EXISTS (
    SELECT 1
    FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
      AND fm.facility_id IS NULL
      AND fm.role = 'super_admin'
      AND fm.valid_from <= now()
      AND (fm.valid_until IS NULL OR fm.valid_until > now())
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_days       := LEAST(GREATEST(COALESCE(p_days, 30), 7), 90);
  v_today      := (now() AT TIME ZONE v_tz)::date;
  v_start_date := v_today - (v_days - 1);
  v_since      := (v_start_date::timestamp AT TIME ZONE v_tz);

  -- 1. Organization verification posture
  SELECT jsonb_build_object(
    'total',     COUNT(*)::int,
    'verified',  COUNT(*) FILTER (WHERE o.verification_status = 'verified')::int,
    'pending',   COUNT(*) FILTER (WHERE o.verification_status = 'pending')::int,
    'rejected',  COUNT(*) FILTER (WHERE o.verification_status = 'rejected')::int,
    'suspended', COUNT(*) FILTER (WHERE o.verification_status = 'suspended')::int
  )
  INTO v_organizations
  FROM public.organizations o;

  -- 2. Facilities by type
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'type',   ft.ftype,
        'total',  ft.total,
        'active', ft.active
      )
      ORDER BY ft.total DESC, ft.ftype ASC
    ),
    '[]'::jsonb
  )
  INTO v_facilities_by_type
  FROM (
    SELECT
      COALESCE(NULLIF(btrim(f.type), ''), 'clinic') AS ftype,
      COUNT(*)::int AS total,
      COUNT(*) FILTER (WHERE f.status = 'active')::int AS active
    FROM public.facilities f
    GROUP BY COALESCE(NULLIF(btrim(f.type), ''), 'clinic')
  ) ft;

  -- 3. Network daily activity series (zero PHI)
  WITH days AS (
    SELECT gs::date AS d
    FROM generate_series(v_start_date, v_today, interval '1 day') AS gs
  ),
  enc_d AS (
    SELECT
      (COALESCE(e.period_start, e.created_at) AT TIME ZONE v_tz)::date AS d,
      COUNT(*)::int AS cnt
    FROM public.encounters e
    WHERE e.status <> 'entered-in-error'
      AND (COALESCE(e.period_start, e.created_at) AT TIME ZONE v_tz)::date BETWEEN v_start_date AND v_today
    GROUP BY 1
  ),
  lab_d AS (
    SELECT
      (COALESCE(dr.issued_at, dr.effective_time, dr.created_at) AT TIME ZONE v_tz)::date AS d,
      COUNT(*)::int AS cnt
    FROM public.diagnostic_reports dr
    WHERE dr.status IN ('final', 'amended', 'corrected', 'appended')
      AND (COALESCE(dr.issued_at, dr.effective_time, dr.created_at) AT TIME ZONE v_tz)::date
          BETWEEN v_start_date AND v_today
    GROUP BY 1
  ),
  disp_d AS (
    SELECT
      (COALESCE(md.handed_over_at, md.created_at) AT TIME ZONE v_tz)::date AS d,
      COUNT(*)::int AS cnt
    FROM public.medication_dispenses md
    WHERE md.status <> 'entered-in-error'
      AND (COALESCE(md.handed_over_at, md.created_at) AT TIME ZONE v_tz)::date BETWEEN v_start_date AND v_today
    GROUP BY 1
  ),
  rails_d AS (
    SELECT
      (r.accrued_at AT TIME ZONE v_tz)::date AS d,
      COALESCE(SUM(CASE WHEN r.kind = 'rail_fee_reversal' THEN -r.base_amount ELSE r.base_amount END), 0) AS gmv
    FROM public.rails_entries r
    WHERE (r.accrued_at AT TIME ZONE v_tz)::date BETWEEN v_start_date AND v_today
    GROUP BY 1
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'date',      to_char(days.d, 'YYYY-MM-DD'),
        'encounters', COALESCE(enc_d.cnt, 0),
        'labs',       COALESCE(lab_d.cnt, 0),
        'dispenses',  COALESCE(disp_d.cnt, 0),
        'rails_gmv',  COALESCE(rails_d.gmv, 0)
      )
      ORDER BY days.d ASC
    ),
    '[]'::jsonb
  )
  INTO v_daily_activity
  FROM days
  LEFT JOIN enc_d   ON enc_d.d = days.d
  LEFT JOIN lab_d   ON lab_d.d = days.d
  LEFT JOIN disp_d  ON disp_d.d = days.d
  LEFT JOIN rails_d ON rails_d.d = days.d;

  -- 4. Aggregate window totals & governance posture
  SELECT COUNT(*)::int INTO v_net_encounters
  FROM public.encounters e
  WHERE e.status <> 'entered-in-error'
    AND COALESCE(e.period_start, e.created_at) >= v_since;

  SELECT COUNT(*)::int INTO v_net_lab_reports
  FROM public.diagnostic_reports dr
  WHERE dr.status IN ('final', 'amended', 'corrected', 'appended')
    AND COALESCE(dr.issued_at, dr.effective_time, dr.created_at) >= v_since;

  SELECT COUNT(*)::int INTO v_net_dispenses
  FROM public.medication_dispenses md
  WHERE md.status <> 'entered-in-error'
    AND COALESCE(md.handed_over_at, md.created_at) >= v_since;

  SELECT
    COALESCE(SUM(CASE WHEN r.kind = 'rail_fee_reversal' THEN -r.base_amount ELSE r.base_amount END), 0),
    COALESCE(SUM(r.fee_amount), 0)
  INTO v_rails_gmv_total, v_rails_fee_total
  FROM public.rails_entries r
  WHERE r.accrued_at >= v_since;

  SELECT COUNT(*)::int INTO v_total_batches
  FROM public.settlement_batches sb
  WHERE sb.status IN ('reconciled', 'settled');

  SELECT COUNT(*)::int INTO v_open_incidents
  FROM public.incidents inc
  WHERE inc.resolved_at IS NULL;

  SELECT COUNT(*)::int INTO v_unreviewed_bg
  FROM public.break_glass_grants g
  WHERE NOT EXISTS (
    SELECT 1 FROM public.break_glass_reviews r WHERE r.grant_id = g.id
  );

  RETURN jsonb_build_object(
    'window_days',              v_days,
    'timezone',                 v_tz,
    'organizations',            v_organizations,
    'facilities_by_type',       v_facilities_by_type,
    'network_daily_activity',   v_daily_activity,
    'network_totals', jsonb_build_object(
      'encounters',  v_net_encounters,
      'lab_reports', v_net_lab_reports,
      'dispenses',   v_net_dispenses
    ),
    'rails_gmv_total',          v_rails_gmv_total,
    'rails_fee_total',          v_rails_fee_total,
    'total_settlement_batches', v_total_batches,
    'open_incidents',           v_open_incidents,
    'unreviewed_break_glass',   v_unreviewed_bg
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_platform_analytics(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_platform_analytics(integer) TO authenticated;

COMMENT ON FUNCTION public.api_get_platform_analytics(integer) IS
  'Super-admin-only zero-PHI platform network analytics across organizations, facilities, clinical throughput, Wumi Rails GMV/fees, settlement batches, and governance posture.';
