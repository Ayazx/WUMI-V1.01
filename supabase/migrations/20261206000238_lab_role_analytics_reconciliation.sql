-- Reconcile the lab dashboard against the operational turnaround query.
-- Preserve the established role analytics authorization, rate limit and
-- non-laboratory payloads. The original function is no longer a client RPC.
ALTER FUNCTION public.api_get_role_analytics(uuid, text, integer)
  RENAME TO api_get_role_analytics_baseline;
REVOKE ALL ON FUNCTION public.api_get_role_analytics_baseline(uuid, text, integer)
  FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_get_role_analytics(
  p_organization_id uuid,
  p_role_view text DEFAULT 'clinic',
  p_days integer DEFAULT 14
)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  payload jsonb;
  lab_kpis jsonb;
  lab_days jsonb;
  lab_priorities jsonb;
  zone_name text;
  window_days integer := LEAST(GREATEST(COALESCE(p_days, 14), 7), 90);
  today date;
  first_day date;
  since_at timestamptz;
  previous_at timestamptz;
  as_of timestamptz := now();
BEGIN
  IF p_role_view = 'lab' THEN
    PERFORM authz.rate_limit('lab_role_analytics', 180, 3600);
  END IF;
  payload := public.api_get_role_analytics_baseline(p_organization_id, p_role_view, p_days);
  IF p_role_view <> 'lab' THEN
    RETURN payload;
  END IF;

  zone_name := COALESCE(authz.facility_zone(p_organization_id), 'Asia/Karachi');
  today := (as_of AT TIME ZONE zone_name)::date;
  first_day := today - (window_days - 1);
  since_at := first_day::timestamp AT TIME ZONE zone_name;
  previous_at := (first_day - window_days)::timestamp AT TIME ZONE zone_name;

  -- Current/previous cohorts use the same date basis and first release clock.
  -- A report issued before the order or after as_of never enters a duration
  -- or an SLA denominator. Keep that data quality exception visible.
  WITH scoped AS MATERIALIZED (
    SELECT r.*,
           CASE WHEN r.ordered_at >= since_at THEN since_at ELSE previous_at END AS period_begin,
           CASE WHEN r.ordered_at >= since_at THEN as_of ELSE since_at END AS period_end
    FROM authz.lab_tat_rows(p_organization_id, previous_at) r
    WHERE r.ordered_at < as_of
  ), measures AS MATERIALIZED (
    SELECT r.*,
           r.released_at >= r.ordered_at AND r.released_at < r.period_end AS eligible,
           r.released_at >= r.ordered_at AND r.released_at < r.period_end
             AND r.released_at <= r.ordered_at + make_interval(mins => r.target_minutes) AS on_time
    FROM scoped r
  ), current_period AS MATERIALIZED (
    SELECT * FROM measures WHERE period_begin = since_at
  ), totals AS (
    SELECT
      count(*) FILTER (WHERE period_begin = since_at) AS orders,
      count(*) FILTER (WHERE period_begin = previous_at) AS previous_orders,
      count(*) FILTER (WHERE period_begin = since_at AND eligible) AS releases,
      count(*) FILTER (WHERE period_begin = previous_at AND eligible) AS previous_releases,
      count(*) FILTER (WHERE period_begin = since_at AND on_time) AS within_target,
      count(*) FILTER (WHERE period_begin = since_at AND released_at IS NULL
        AND order_status IN ('active', 'on-hold') AND as_of > ordered_at + make_interval(mins => target_minutes)) AS overdue,
      count(*) FILTER (WHERE period_begin = since_at AND released_at IS NOT NULL AND NOT eligible) AS invalid_releases,
      round(avg(extract(epoch FROM (released_at - ordered_at)) / 60)
        FILTER (WHERE period_begin = since_at AND eligible), 1) AS mean_minutes
    FROM measures
  ), critical AS (
    SELECT count(*) FILTER (WHERE status IN ('open', 'escalated')) AS open_alerts,
      count(*) FILTER (WHERE status = 'acknowledged'
        AND flagged_at >= since_at AND acknowledged_at BETWEEN flagged_at AND as_of) AS acknowledged,
      round(avg(extract(epoch FROM (acknowledged_at - flagged_at)) / 60)
        FILTER (WHERE status = 'acknowledged' AND flagged_at >= since_at
          AND acknowledged_at BETWEEN flagged_at AND as_of), 1) AS mean_minutes
    FROM public.lab_critical_alerts
    WHERE organization_id = p_organization_id OR lab_organization_id = p_organization_id
  ), daily_orders AS (
    SELECT (ordered_at AT TIME ZONE zone_name)::date AS day, count(*) AS amount
    FROM current_period GROUP BY 1
  ), daily_releases AS (
    SELECT (released_at AT TIME ZONE zone_name)::date AS day, count(*) AS amount
    FROM current_period WHERE eligible GROUP BY 1
  ), priority_totals AS (
    SELECT priority, count(*) AS total, count(*) FILTER (WHERE eligible) AS released,
      count(*) FILTER (WHERE on_time) AS within_sla,
      round(avg(extract(epoch FROM (released_at - ordered_at)) / 60)
        FILTER (WHERE eligible), 1) AS avg_tat_minutes
    FROM current_period GROUP BY priority
  )
  SELECT
    jsonb_build_array(
      jsonb_build_object('key','tests_ordered','label','Lab orders placed','value',t.orders,'unit','count',
        'detail','Lab orders placed in the selected period.',
        'delta_pct',round(100.0 * (t.orders - t.previous_orders) / NULLIF(t.previous_orders, 0), 1)),
      jsonb_build_object('key','reports_released','label','Reports released','value',t.releases,'unit','count',
        'detail','First eligible releases from orders placed in this period.',
        'delta_pct',round(100.0 * (t.releases - t.previous_releases) / NULLIF(t.previous_releases, 0), 1)),
      jsonb_build_object('key','sla_compliance_pct','label','Reports released on time',
        'value',round(100.0 * t.within_target / NULLIF(t.releases, 0), 1),'unit','%',
        'detail',format('%s of %s eligible releases met the priority target.',t.within_target,t.releases)),
      jsonb_build_object('key','avg_tat_minutes','label','Average order-to-release time','value',t.mean_minutes,'unit','min',
        'detail',format('Based on %s eligible releases.',t.releases)),
      jsonb_build_object('key','critical_open','label','Critical alerts awaiting acknowledgement','value',c.open_alerts,'unit','count',
        'detail','Current open and escalated alerts across all dates.'),
      jsonb_build_object('key','avg_ack_minutes','label','Average critical alert acknowledgement time','value',c.mean_minutes,'unit','min',
        'detail',format('Based on %s acknowledged alerts flagged in this period.',c.acknowledged)),
      jsonb_build_object('key','lab_overdue','label','Open orders past target','value',t.overdue,'unit','count',
        'detail','Active or held orders in the selected period.'),
      jsonb_build_object('key','lab_invalid_release','label','Release timestamps to review','value',t.invalid_releases,'unit','count',
        'detail','Excluded from release counts and turnaround calculations.')
    ),
    (SELECT jsonb_agg(jsonb_build_object('date', to_char(d.day,'YYYY-MM-DD'),
      'primary',COALESCE(dr.amount,0),'secondary',COALESCE(od.amount,0),'revenue',0) ORDER BY d.day)
     FROM (SELECT first_day + offset_day AS day FROM generate_series(0,window_days-1) offset_day) d
     LEFT JOIN daily_orders od USING (day)
     LEFT JOIN daily_releases dr USING (day)),
    (SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY
      CASE p.priority WHEN 'stat' THEN 1 WHEN 'urgent' THEN 2 ELSE 3 END), '[]'::jsonb)
     FROM priority_totals p)
  INTO lab_kpis, lab_days, lab_priorities
  FROM totals t CROSS JOIN critical c;

  payload := jsonb_set(payload, '{breakdowns,lab_priorities}', lab_priorities);
  RETURN payload || jsonb_build_object('kpis',lab_kpis,'daily_series',lab_days);
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_role_analytics(uuid, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_role_analytics(uuid, text, integer) TO authenticated;
