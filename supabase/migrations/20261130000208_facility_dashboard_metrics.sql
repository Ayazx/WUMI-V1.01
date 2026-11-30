-- Facility dashboard analytics RPC: aggregates daily clinic activity,
-- finance/rails totals, lab & pharmacy diagnostics, and governance posture
-- for a single concrete organization over a bounded rolling window (1..90 days).

CREATE OR REPLACE FUNCTION public.api_get_facility_dashboard_metrics(
  p_organization_id uuid,
  p_days int DEFAULT 14
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_days       int;
  v_tz         text;
  v_today      date;
  v_start_date date;
  v_since      timestamptz;

  v_daily_activity jsonb;

  v_total_billed      numeric := 0;
  v_total_collected   numeric := 0;
  v_total_outstanding numeric := 0;
  v_invoice_count     int     := 0;
  v_rails_volume      numeric := 0;
  v_rails_take        numeric := 0;

  v_lab_total          int := 0;
  v_lab_released       int := 0;
  v_lab_pending        int := 0;
  v_pharmacy_total     int := 0;
  v_pharmacy_dispensed int := 0;
  v_pharmacy_pending   int := 0;

  v_active_consents      int     := 0;
  v_audited_reads_window int     := 0;
  v_open_incidents       int     := 0;
  v_write_frozen         boolean := false;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('perm_catalog', 3000, 3600);

  -- Authority check FIRST (DB-11): concrete organization required, caller must
  -- hold facility access at p_organization_id or an active global super_admin row.
  IF p_organization_id IS NULL OR NOT (
    (SELECT authz.has_facility_access(p_organization_id))
    OR EXISTS (
      SELECT 1
      FROM public.facility_memberships fm
      WHERE fm.user_id = v_uid
        AND fm.facility_id IS NULL
        AND fm.role = 'super_admin'
        AND fm.valid_from <= now()
        AND (fm.valid_until IS NULL OR fm.valid_until > now())
    )
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_days := LEAST(GREATEST(COALESCE(p_days, 14), 1), 90);
  v_tz := COALESCE((SELECT authz.facility_zone(p_organization_id)), 'Asia/Karachi');
  v_today := (now() AT TIME ZONE v_tz)::date;
  v_start_date := v_today - (v_days - 1);
  v_since := (v_start_date::timestamp AT TIME ZONE v_tz);

  -- 1. Daily activity series (guaranteed one entry per calendar day in window).
  WITH days AS (
    SELECT gs::date AS d
    FROM generate_series(v_start_date, v_today, interval '1 day') AS gs
  ),
  appt_by_day AS (
    SELECT
      COALESCE(
        (a.start_time AT TIME ZONE v_tz)::date,
        a.desired_date,
        (a.created_at AT TIME ZONE v_tz)::date
      ) AS d,
      COUNT(*)::int AS appointments,
      COUNT(*) FILTER (WHERE a.status IN ('arrived', 'checked-in', 'fulfilled'))::int AS arrived
    FROM public.appointments a
    WHERE a.organization_id = p_organization_id
      AND a.status <> 'entered-in-error'
      AND COALESCE(
        (a.start_time AT TIME ZONE v_tz)::date,
        a.desired_date,
        (a.created_at AT TIME ZONE v_tz)::date
      ) BETWEEN v_start_date AND v_today
    GROUP BY 1
  ),
  enc_by_day AS (
    SELECT
      (COALESCE(e.period_start, e.created_at) AT TIME ZONE v_tz)::date AS d,
      COUNT(*)::int AS encounters
    FROM public.encounters e
    WHERE e.organization_id = p_organization_id
      AND e.status <> 'entered-in-error'
      AND (COALESCE(e.period_start, e.created_at) AT TIME ZONE v_tz)::date BETWEEN v_start_date AND v_today
    GROUP BY 1
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'day', to_char(days.d, 'YYYY-MM-DD'),
        'appointments', COALESCE(ab.appointments, 0),
        'arrived', COALESCE(ab.arrived, 0),
        'encounters', COALESCE(eb.encounters, 0)
      )
      ORDER BY days.d ASC
    ),
    '[]'::jsonb
  )
  INTO v_daily_activity
  FROM days
  LEFT JOIN appt_by_day ab ON ab.d = days.d
  LEFT JOIN enc_by_day eb ON eb.d = days.d;

  -- 2. Finance & rails totals in window.
  SELECT
    COALESCE(SUM(i.total), 0),
    COALESCE(SUM(i.amount_paid), 0),
    COALESCE(SUM(GREATEST(i.total - i.amount_paid, 0)), 0),
    COUNT(*)::int
  INTO
    v_total_billed,
    v_total_collected,
    v_total_outstanding,
    v_invoice_count
  FROM public.invoices i
  WHERE i.organization_id = p_organization_id
    AND i.status <> 'void'
    AND COALESCE(i.issued_at, i.created_at) >= v_since;

  SELECT
    COALESCE(SUM(CASE WHEN r.kind = 'rail_fee_reversal' THEN -r.base_amount ELSE r.base_amount END), 0),
    COALESCE(SUM(r.fee_amount), 0)
  INTO
    v_rails_volume,
    v_rails_take
  FROM public.rails_entries r
  WHERE r.organization_id = p_organization_id
    AND r.accrued_at >= v_since;

  -- 3. Diagnostics (labs & pharmacy) in window.
  SELECT
    COUNT(*)::int,
    COUNT(*) FILTER (
      WHERE sr.status = 'completed'
        OR EXISTS (
          SELECT 1
          FROM public.diagnostic_reports dr
          WHERE dr.service_request_id = sr.id
            AND dr.status IN ('final', 'amended', 'corrected', 'appended')
        )
    )::int,
    COUNT(*) FILTER (
      WHERE sr.status IN ('draft', 'active', 'on-hold')
        AND NOT EXISTS (
          SELECT 1
          FROM public.diagnostic_reports dr
          WHERE dr.service_request_id = sr.id
            AND dr.status IN ('final', 'amended', 'corrected', 'appended')
        )
    )::int
  INTO
    v_lab_total,
    v_lab_released,
    v_lab_pending
  FROM public.service_requests sr
  WHERE (sr.organization_id = p_organization_id OR sr.accepted_by_org = p_organization_id)
    AND sr.status NOT IN ('entered-in-error', 'revoked')
    AND COALESCE(sr.authored_on, sr.created_at) >= v_since;

  SELECT
    COUNT(*)::int,
    COUNT(*) FILTER (WHERE mr.status = 'completed')::int,
    COUNT(*) FILTER (WHERE mr.status IN ('draft', 'active', 'on-hold'))::int
  INTO
    v_pharmacy_total,
    v_pharmacy_dispensed,
    v_pharmacy_pending
  FROM public.medication_requests mr
  WHERE (mr.organization_id = p_organization_id OR mr.accepted_by_org = p_organization_id)
    AND mr.status NOT IN ('entered-in-error', 'cancelled', 'stopped')
    AND COALESCE(mr.authored_on, mr.created_at) >= v_since;

  -- 4. Governance posture.
  SELECT COUNT(*)::int
  INTO v_active_consents
  FROM public.consents c
  WHERE c.grantee_facility_id = p_organization_id
    AND c.status = 'active'
    AND (c.expires_at IS NULL OR c.expires_at > now());

  SELECT COUNT(*)::int
  INTO v_audited_reads_window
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

  RETURN jsonb_build_object(
    'organization_id', p_organization_id,
    'days', v_days,
    'daily_activity', v_daily_activity,
    'finance', jsonb_build_object(
      'total_billed', v_total_billed,
      'total_collected', v_total_collected,
      'total_outstanding', v_total_outstanding,
      'invoice_count', v_invoice_count,
      'rails_volume', v_rails_volume,
      'rails_take', v_rails_take
    ),
    'diagnostics', jsonb_build_object(
      'lab_total', v_lab_total,
      'lab_released', v_lab_released,
      'lab_pending', v_lab_pending,
      'pharmacy_total', v_pharmacy_total,
      'pharmacy_dispensed', v_pharmacy_dispensed,
      'pharmacy_pending', v_pharmacy_pending
    ),
    'governance', jsonb_build_object(
      'active_consents', v_active_consents,
      'audited_reads_window', v_audited_reads_window,
      'open_incidents', v_open_incidents,
      'write_frozen', v_write_frozen
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_facility_dashboard_metrics(uuid, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_facility_dashboard_metrics(uuid, int) TO authenticated;

COMMENT ON FUNCTION public.api_get_facility_dashboard_metrics(uuid, int) IS
  'Aggregated facility dashboard metrics (daily activity, finance/rails, diagnostics, governance) scoped to one concrete organization over 1..90 days.';
