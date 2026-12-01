-- 20261201000211_lab_tat_and_critical_escalation.sql
--
-- Closed-loop lab safety: turnaround time, critical-value alerts, acknowledgment, escalation.
--
-- ── What existed ────────────────────────────────────────────────────────────────────────────
-- A lab technician can already mark a result critical (…0082: interpretation LL / HH, or an
-- overridden 'A'), and publish_report (…0085) sends the patient and the ordering clinician a
-- 'result_critical' notification. That is where the loop ended: a notification can be swiped away,
-- nothing recorded whether a clinician ever ACTED, and nothing chased an unanswered one. Order,
-- claim, collection and release timestamps were all stored, but nothing turned them into a
-- turnaround figure or compared it with a target.
--
-- ── What this migration adds ────────────────────────────────────────────────────────────────
--   1. public.lab_safety_policies — per-facility acknowledgment window, escalation cadence and
--      turnaround targets. These are OPERATING PARAMETERS, not clinical facts: the defaults below
--      are engineering placeholders a facility is expected to replace with figures its own lab
--      director has approved (the …0103 "pre-production clinical sign-off" stance).
--   2. public.lab_critical_alerts — one durable alert per released report that carries a critical
--      value. Raised by a trigger on observations, so it cannot be skipped by a writer that forgets.
--   3. public.api_acknowledge_critical_result — a clinician at the ORDERING facility records what
--      they did about it. The free-text action is PHI and is encrypted at rest.
--   4. authz.escalate_critical_alerts + a */5 cron tick — an alert nobody acknowledged inside the
--      window escalates: first to every doctor at the ordering facility, then to its managers too.
--   5. public.api_get_lab_tat_report — order→release turnaround per order, with a breach flag
--      against the facility's target, plus the critical-alert acknowledgment figures.
--
-- Depends on: …0031/…0032/…0033 (orders, reports, observations), …0077 (notifications), …0085
-- (publish_report), …0120 (pg_cron), …0210 (authz.facility_manager_uids).

-- ── 1. policy ───────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.lab_safety_policies (
  id                          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id             uuid NOT NULL UNIQUE REFERENCES public.facilities(id) ON DELETE CASCADE,
  critical_ack_minutes        integer NOT NULL CHECK (critical_ack_minutes BETWEEN 5 AND 1440),
  escalation_interval_minutes integer NOT NULL CHECK (escalation_interval_minutes BETWEEN 5 AND 1440),
  max_escalation_level        integer NOT NULL CHECK (max_escalation_level BETWEEN 1 AND 5),
  tat_target_stat_minutes     integer NOT NULL CHECK (tat_target_stat_minutes > 0),
  tat_target_urgent_minutes   integer NOT NULL CHECK (tat_target_urgent_minutes > 0),
  tat_target_routine_minutes  integer NOT NULL CHECK (tat_target_routine_minutes > 0),
  updated_by                  uuid,
  updated_at                  timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.lab_safety_policies ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.lab_safety_policies FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.lab_safety_policies TO authenticated;

DROP POLICY IF EXISTS p_lab_safety_policies_select ON public.lab_safety_policies;
CREATE POLICY p_lab_safety_policies_select ON public.lab_safety_policies
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_facility_access(lab_safety_policies.organization_id))
  );

DROP TRIGGER IF EXISTS lab_safety_policies_audit ON public.lab_safety_policies;
CREATE TRIGGER lab_safety_policies_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.lab_safety_policies
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

DROP TRIGGER IF EXISTS rate_limit_write ON public.lab_safety_policies;
CREATE TRIGGER rate_limit_write
  BEFORE INSERT OR UPDATE ON public.lab_safety_policies
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

-- The effective policy for a facility: its own row, else the placeholders. The placeholder values
-- live HERE and nowhere else, so there is one place to change them.
CREATE OR REPLACE FUNCTION authz.lab_safety_policy(p_organization_id uuid)
RETURNS public.lab_safety_policies
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_row public.lab_safety_policies;
BEGIN
  SELECT * INTO v_row FROM public.lab_safety_policies p WHERE p.organization_id = p_organization_id;
  IF v_row.id IS NULL THEN
    v_row.organization_id             := p_organization_id;
    v_row.critical_ack_minutes        := 30;
    v_row.escalation_interval_minutes := 30;
    v_row.max_escalation_level        := 3;
    v_row.tat_target_stat_minutes     := 60;
    v_row.tat_target_urgent_minutes   := 240;
    v_row.tat_target_routine_minutes  := 1440;
  END IF;
  RETURN v_row;
END;
$$;

REVOKE ALL ON FUNCTION authz.lab_safety_policy(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_set_lab_safety_policy(
  p_organization_id             uuid,
  p_critical_ack_minutes        integer DEFAULT NULL,
  p_escalation_interval_minutes integer DEFAULT NULL,
  p_max_escalation_level        integer DEFAULT NULL,
  p_tat_target_stat_minutes     integer DEFAULT NULL,
  p_tat_target_urgent_minutes   integer DEFAULT NULL,
  p_tat_target_routine_minutes  integer DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_cur public.lab_safety_policies;
  v_new public.lab_safety_policies;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid))
     OR p_organization_id IS NULL
     OR NOT (SELECT authz.has_permission('staff.manage', p_organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_cur := authz.lab_safety_policy(p_organization_id);

  BEGIN
    INSERT INTO public.lab_safety_policies AS p (
      organization_id, critical_ack_minutes, escalation_interval_minutes, max_escalation_level,
      tat_target_stat_minutes, tat_target_urgent_minutes, tat_target_routine_minutes, updated_by)
    VALUES (
      p_organization_id,
      COALESCE(p_critical_ack_minutes,        v_cur.critical_ack_minutes),
      COALESCE(p_escalation_interval_minutes, v_cur.escalation_interval_minutes),
      COALESCE(p_max_escalation_level,        v_cur.max_escalation_level),
      COALESCE(p_tat_target_stat_minutes,     v_cur.tat_target_stat_minutes),
      COALESCE(p_tat_target_urgent_minutes,   v_cur.tat_target_urgent_minutes),
      COALESCE(p_tat_target_routine_minutes,  v_cur.tat_target_routine_minutes),
      v_uid)
    ON CONFLICT (organization_id) DO UPDATE
      SET critical_ack_minutes        = EXCLUDED.critical_ack_minutes,
          escalation_interval_minutes = EXCLUDED.escalation_interval_minutes,
          max_escalation_level        = EXCLUDED.max_escalation_level,
          tat_target_stat_minutes     = EXCLUDED.tat_target_stat_minutes,
          tat_target_urgent_minutes   = EXCLUDED.tat_target_urgent_minutes,
          tat_target_routine_minutes  = EXCLUDED.tat_target_routine_minutes,
          updated_by                  = EXCLUDED.updated_by,
          updated_at                  = now()
    RETURNING p.* INTO v_new;
  EXCEPTION WHEN check_violation THEN
    RAISE EXCEPTION 'invalid_policy' USING ERRCODE = 'P0001';
  END;

  RETURN to_jsonb(v_new) - 'id' - 'updated_by';
END;
$$;

REVOKE ALL ON FUNCTION public.api_set_lab_safety_policy(uuid, integer, integer, integer, integer, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_set_lab_safety_policy(uuid, integer, integer, integer, integer, integer, integer) TO authenticated;

-- ── 2. critical alerts ──────────────────────────────────────────────────────────────────────
-- organization_id is the facility that must ACT (the orderer); lab_organization_id is the lab that
-- raised it. A report with no order behind it is owned by the lab itself, so it is never orphaned.
CREATE TABLE IF NOT EXISTS public.lab_critical_alerts (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  diagnostic_report_id uuid NOT NULL REFERENCES public.diagnostic_reports(id) ON DELETE CASCADE,
  service_request_id   uuid REFERENCES public.service_requests(id) ON DELETE SET NULL,
  patient_id           uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  organization_id      uuid REFERENCES public.facilities(id) ON DELETE SET NULL,
  lab_organization_id  uuid REFERENCES public.facilities(id) ON DELETE SET NULL,
  ordering_user_id     uuid,
  critical_count       integer NOT NULL DEFAULT 1 CHECK (critical_count >= 1),
  status               text NOT NULL DEFAULT 'open'
                         CHECK (status IN ('open', 'escalated', 'acknowledged')),
  flagged_at           timestamptz NOT NULL DEFAULT now(),
  ack_due_at           timestamptz NOT NULL,
  next_escalation_at   timestamptz,
  escalation_level     integer NOT NULL DEFAULT 0 CHECK (escalation_level >= 0),
  last_escalated_at    timestamptz,
  acknowledged_at      timestamptz,
  acknowledged_by      uuid,
  ack_action_cipher    bytea,
  CONSTRAINT lab_critical_alerts_ack_complete CHECK (
    (status = 'acknowledged') = (acknowledged_at IS NOT NULL AND acknowledged_by IS NOT NULL
                                 AND ack_action_cipher IS NOT NULL))
);

-- One UNACKNOWLEDGED alert per report: a second critical analyte joins the open alert, while a
-- critical value amended in AFTER an acknowledgment raises a fresh one.
CREATE UNIQUE INDEX IF NOT EXISTS lab_critical_alerts_open_uq
  ON public.lab_critical_alerts (diagnostic_report_id) WHERE status <> 'acknowledged';
CREATE INDEX IF NOT EXISTS idx_lab_critical_alerts_org_status
  ON public.lab_critical_alerts (organization_id, status, flagged_at DESC);
CREATE INDEX IF NOT EXISTS idx_lab_critical_alerts_due
  ON public.lab_critical_alerts (next_escalation_at) WHERE status <> 'acknowledged';

ALTER TABLE public.lab_critical_alerts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.lab_critical_alerts FROM PUBLIC, anon, authenticated;
-- No direct client read: the row links a patient to "has a critical result", which is clinical
-- content. Reads go through api_list_critical_results, which checks a clinical permission and audits.

DROP TRIGGER IF EXISTS lab_critical_alerts_audit ON public.lab_critical_alerts;
CREATE TRIGGER lab_critical_alerts_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.lab_critical_alerts
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

DROP TRIGGER IF EXISTS rate_limit_write ON public.lab_critical_alerts;
CREATE TRIGGER rate_limit_write
  BEFORE INSERT OR UPDATE ON public.lab_critical_alerts
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

DROP TRIGGER IF EXISTS trg_lab_critical_alerts_bind_ack_action ON public.lab_critical_alerts;
CREATE TRIGGER trg_lab_critical_alerts_bind_ack_action
  BEFORE INSERT OR UPDATE OF ack_action_cipher ON public.lab_critical_alerts
  FOR EACH ROW EXECUTE FUNCTION authz.bind_row_cipher('ack_action_cipher');

-- ── 3. raising an alert ─────────────────────────────────────────────────────────────────────
-- The same definition of "critical" publish_report (…0085) uses for its notification.
CREATE OR REPLACE FUNCTION authz.is_critical_result(p_interpretation text, p_overridden boolean)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT COALESCE(
    p_interpretation IN ('LL', 'HH') OR (COALESCE(p_overridden, false) AND p_interpretation = 'A'),
    false);
$$;

CREATE OR REPLACE FUNCTION authz.flag_critical_result()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_sr      uuid;
  v_lab_org uuid;
  v_org     uuid;
  v_orderer uuid;
  v_policy  public.lab_safety_policies;
  v_count   integer;
BEGIN
  -- Only a RELEASED critical value on a lab report raises an alert. A draft the technician is
  -- still typing is not yet a result anyone should act on.
  IF NEW.diagnostic_report_id IS NULL
     OR NEW.status NOT IN ('final', 'amended', 'corrected')
     OR NOT authz.is_critical_result(NEW.interpretation, NEW.interpretation_overridden) THEN
    RETURN NEW;
  END IF;

  -- An already-released critical value that is merely touched again raises nothing new.
  IF TG_OP = 'UPDATE'
     AND OLD.status IN ('final', 'amended', 'corrected')
     AND authz.is_critical_result(OLD.interpretation, OLD.interpretation_overridden)
     AND NEW.interpretation IS NOT DISTINCT FROM OLD.interpretation
     AND NEW.value_quantity IS NOT DISTINCT FROM OLD.value_quantity
     AND NEW.value_string   IS NOT DISTINCT FROM OLD.value_string THEN
    RETURN NEW;
  END IF;

  SELECT dr.service_request_id, dr.organization_id
    INTO v_sr, v_lab_org
  FROM public.diagnostic_reports dr
  WHERE dr.id = NEW.diagnostic_report_id;

  SELECT COALESCE(e.organization_id, sr.organization_id), e.recorded_by
    INTO v_org, v_orderer
  FROM public.service_requests sr
  LEFT JOIN public.encounters e ON e.id = sr.encounter_id
  WHERE sr.id = v_sr;

  v_org    := COALESCE(v_org, v_lab_org);
  v_policy := authz.lab_safety_policy(v_org);

  SELECT count(*) INTO v_count
  FROM public.observations o
  WHERE o.diagnostic_report_id = NEW.diagnostic_report_id
    AND o.status IN ('final', 'amended', 'corrected')
    AND authz.is_critical_result(o.interpretation, o.interpretation_overridden);

  INSERT INTO public.lab_critical_alerts (
    diagnostic_report_id, service_request_id, patient_id, organization_id, lab_organization_id,
    ordering_user_id, critical_count, ack_due_at, next_escalation_at)
  VALUES (
    NEW.diagnostic_report_id, v_sr, NEW.patient_id, v_org, v_lab_org,
    v_orderer, GREATEST(v_count, 1),
    now() + make_interval(mins => v_policy.critical_ack_minutes),
    now() + make_interval(mins => v_policy.critical_ack_minutes))
  ON CONFLICT (diagnostic_report_id) WHERE status <> 'acknowledged'
  DO UPDATE SET critical_count = EXCLUDED.critical_count;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION authz.flag_critical_result() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_observations_flag_critical ON public.observations;
CREATE TRIGGER trg_observations_flag_critical
  AFTER INSERT OR UPDATE OF status, interpretation, interpretation_overridden, value_quantity, value_string
  ON public.observations
  FOR EACH ROW EXECUTE FUNCTION authz.flag_critical_result();

-- ── 4. acknowledgment ───────────────────────────────────────────────────────────────────────
-- Authority is the ORDERING facility's clinical staff (encounter.write: doctor, nurse). It is
-- deliberately NOT has_patient_access: by the time a result returns the visit is often closed, and
-- a critical value nobody is permitted to acknowledge is the failure this exists to prevent.
CREATE OR REPLACE FUNCTION public.api_acknowledge_critical_result(
  p_alert_id        uuid,
  p_organization_id uuid,
  p_action_taken    text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid   uuid;
  v_alert public.lab_critical_alerts;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid))
     OR p_organization_id IS NULL
     OR NOT (SELECT authz.has_permission('encounter.write', p_organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT a.* INTO v_alert
  FROM public.lab_critical_alerts a
  WHERE a.id = p_alert_id AND a.organization_id = p_organization_id
  FOR UPDATE;
  IF v_alert.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- A second tap, or a colleague arriving a moment later, is told the truth and changes nothing.
  IF v_alert.status = 'acknowledged' THEN
    RETURN jsonb_build_object(
      'acknowledged',         true,
      'already_acknowledged', true,
      'alert_id',             v_alert.id,
      'acknowledged_at',      v_alert.acknowledged_at,
      'acknowledged_by',      v_alert.acknowledged_by);
  END IF;

  IF p_action_taken IS NULL OR length(btrim(p_action_taken)) < 10 THEN
    RAISE EXCEPTION 'action_required' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.lab_critical_alerts SET
         status             = 'acknowledged',
         acknowledged_at    = now(),
         acknowledged_by    = v_uid,
         ack_action_cipher  = authz.encrypt_phi(btrim(p_action_taken)),
         next_escalation_at = NULL
   WHERE id = p_alert_id
  RETURNING * INTO v_alert;

  RETURN jsonb_build_object(
    'acknowledged',         true,
    'already_acknowledged', false,
    'alert_id',             v_alert.id,
    'diagnostic_report_id', v_alert.diagnostic_report_id,
    'acknowledged_at',      v_alert.acknowledged_at,
    'acknowledged_by',      v_uid,
    'minutes_to_acknowledge',
      floor(extract(epoch FROM (v_alert.acknowledged_at - v_alert.flagged_at)) / 60)::int,
    'within_window',        v_alert.acknowledged_at <= v_alert.ack_due_at,
    'escalation_level',     v_alert.escalation_level
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_acknowledge_critical_result(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_acknowledge_critical_result(uuid, uuid, text) TO authenticated;

-- ── 5. the clinician's worklist ─────────────────────────────────────────────────────────────
-- Readable by the ordering facility's clinicians (who must act) and by the lab that raised the
-- alert (who must know whether it landed). The critical VALUES are returned only to the clinical
-- side; the lab already holds its own results.
CREATE OR REPLACE FUNCTION public.api_list_critical_results(
  p_organization_id uuid,
  p_status          text    DEFAULT 'pending',
  p_limit           integer DEFAULT 50
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid;
  v_clinical boolean;
  v_lab      boolean;
  v_items    jsonb;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) OR p_organization_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_clinical := (SELECT authz.has_permission('encounter.write', p_organization_id));
  v_lab      := (SELECT authz.has_permission('diagnostic_report.write', p_organization_id))
                AND EXISTS (
                  SELECT 1 FROM public.facility_memberships fm
                  WHERE fm.user_id = v_uid AND fm.facility_id = p_organization_id
                    AND fm.role IN ('lab_technician', 'lab_admin'));
  IF NOT (v_clinical OR v_lab) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_status IS NULL OR p_status NOT IN ('pending', 'acknowledged', 'all') THEN
    RAISE EXCEPTION 'invalid_status' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(x.item ORDER BY x.flagged_at DESC), '[]'::jsonb)
  INTO v_items
  FROM (
    SELECT a.flagged_at,
           jsonb_build_object(
             'alert_id',             a.id,
             'diagnostic_report_id', a.diagnostic_report_id,
             'service_request_id',   a.service_request_id,
             'patient_id',           a.patient_id,
             'patient_app_id',       p.app_id,
             'patient_name',         CASE WHEN v_clinical
                                          THEN btrim(COALESCE(p.given_name, '') || ' ' || COALESCE(p.family_name, '')) END,
             'test',                 dr.code_display,
             'status',               a.status,
             'critical_count',       a.critical_count,
             'flagged_at',           a.flagged_at,
             'ack_due_at',           a.ack_due_at,
             'overdue',              a.status <> 'acknowledged' AND now() > a.ack_due_at,
             'escalation_level',     a.escalation_level,
             'acknowledged_at',      a.acknowledged_at,
             'acknowledged_by_name', (SELECT pr.display_name FROM public.profiles pr WHERE pr.id = a.acknowledged_by),
             'action_taken',         CASE WHEN v_clinical AND a.ack_action_cipher IS NOT NULL
                                          THEN authz.decrypt_phi(a.ack_action_cipher) END,
             'critical_values',      CASE WHEN v_clinical THEN (
                                       SELECT COALESCE(jsonb_agg(jsonb_build_object(
                                                'observation_id', o.id,
                                                'analyte',        o.code_display,
                                                'value',          COALESCE(o.value_quantity::text, o.value_string),
                                                'unit',           o.value_unit,
                                                'interpretation', o.interpretation,
                                                'range_low',      o.reference_range_low,
                                                'range_high',     o.reference_range_high
                                              ) ORDER BY o.code_display), '[]'::jsonb)
                                       FROM public.observations o
                                       WHERE o.diagnostic_report_id = a.diagnostic_report_id
                                         AND o.status IN ('final', 'amended', 'corrected')
                                         AND authz.is_critical_result(o.interpretation, o.interpretation_overridden)
                                     ) END
           ) AS item
    FROM public.lab_critical_alerts a
    JOIN public.patients p            ON p.id = a.patient_id
    JOIN public.diagnostic_reports dr ON dr.id = a.diagnostic_report_id
    WHERE ((v_clinical AND a.organization_id = p_organization_id)
           OR (v_lab AND a.lab_organization_id = p_organization_id))
      AND (p_status = 'all'
           OR (p_status = 'pending'      AND a.status <> 'acknowledged')
           OR (p_status = 'acknowledged' AND a.status =  'acknowledged'))
    ORDER BY a.flagged_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200)
  ) x;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(p_organization_id)), 'lab_critical_alerts', NULL, 'READ',
          jsonb_build_object('op', 'list_critical_results', 'organization_id', p_organization_id,
                             'status', p_status, 'returned', jsonb_array_length(v_items)));

  RETURN jsonb_build_object(
    'organization_id', p_organization_id,
    'status',          p_status,
    'count',           jsonb_array_length(v_items),
    'items',           v_items
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_critical_results(uuid, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_critical_results(uuid, text, integer) TO authenticated;

-- ── 6. escalation ───────────────────────────────────────────────────────────────────────────
-- Runs as the owner from pg_cron: there is no caller, so no actor is recorded on the alert itself
-- (the audit trigger still records the row change). Notification titles carry NO patient name and
-- NO value — they land on a lock screen (the …0085 / …0105 rule).
CREATE OR REPLACE FUNCTION authz.escalate_critical_alerts()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_alert  public.lab_critical_alerts;
  v_policy public.lab_safety_policies;
  v_level  integer;
  v_done   integer := 0;
BEGIN
  FOR v_alert IN
    SELECT a.*
    FROM public.lab_critical_alerts a
    WHERE a.status <> 'acknowledged'
      AND a.next_escalation_at IS NOT NULL
      AND a.next_escalation_at <= now()
    ORDER BY a.next_escalation_at
    FOR UPDATE SKIP LOCKED
  LOOP
    v_policy := authz.lab_safety_policy(v_alert.organization_id);
    v_level  := v_alert.escalation_level + 1;

    UPDATE public.lab_critical_alerts a
       SET status             = 'escalated',
           escalation_level   = v_level,
           last_escalated_at  = now(),
           -- At the ceiling the alert stays escalated and stops re-notifying; it never closes itself.
           next_escalation_at = CASE WHEN v_level >= v_policy.max_escalation_level THEN NULL
                                     ELSE now() + make_interval(mins => v_policy.escalation_interval_minutes) END
     WHERE a.id = v_alert.id;

    -- Level 1: every doctor at the ordering facility. Level 2 and above: its managers as well.
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    SELECT r.uid, 'result_critical_escalation', 'diagnostic_report', v_alert.diagnostic_report_id,
           'A critical lab result is still unacknowledged'
    FROM (
      SELECT fm.user_id AS uid
      FROM public.facility_memberships fm
      WHERE fm.facility_id = v_alert.organization_id
        AND fm.role = 'doctor'
        AND fm.valid_from <= now()
        AND (fm.valid_until IS NULL OR fm.valid_until > now())
      UNION
      SELECT m FROM authz.facility_manager_uids(v_alert.organization_id) AS m WHERE v_level >= 2
    ) r;

    v_done := v_done + 1;
  END LOOP;

  RETURN v_done;
END;
$$;

REVOKE ALL ON FUNCTION authz.escalate_critical_alerts() FROM PUBLIC, anon, authenticated;

-- The cron entry point, in public like the other ticks (…0121), and callable by nobody but the owner.
CREATE OR REPLACE FUNCTION public.critical_results_tick()
RETURNS integer
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$ SELECT authz.escalate_critical_alerts(); $$;

REVOKE ALL ON FUNCTION public.critical_results_tick() FROM PUBLIC, anon, authenticated;

SELECT cron.schedule('wumi-critical-result-escalation', '*/5 * * * *', 'SELECT public.critical_results_tick()');

DO $assert$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM cron.job j WHERE j.jobname = 'wumi-critical-result-escalation') THEN
    RAISE EXCEPTION 'cron job wumi-critical-result-escalation was not scheduled';
  END IF;
END
$assert$;

-- ── 7. turnaround time ──────────────────────────────────────────────────────────────────────
-- Turnaround = order placed (service_requests.authored_on) → result released (the report's
-- issued_at). The three legs are reported separately because they have different owners: claim is
-- the lab's intake, collection is phlebotomy, release is the bench. An order still open is measured
-- to NOW, so an order that has already blown its target shows as breached before it is released.
CREATE OR REPLACE FUNCTION authz.lab_tat_rows(p_organization_id uuid, p_since timestamptz)
RETURNS TABLE (
  service_request_id       uuid,
  test                     text,
  priority                 text,
  order_status             text,
  ordered_at               timestamptz,
  accepted_at              timestamptz,
  collected_at             timestamptz,
  released_at              timestamptz,
  order_to_accept_minutes  integer,
  accept_to_collect_minutes integer,
  collect_to_release_minutes integer,
  tat_minutes              integer,
  elapsed_minutes          integer,
  target_minutes           integer,
  breached                 boolean
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH pol AS (SELECT (authz.lab_safety_policy(p_organization_id)).*),
  base AS (
    SELECT sr.id, sr.code_display, COALESCE(sr.priority, 'routine') AS priority, sr.status,
           sr.authored_on, sr.accepted_at, rep.collected_at, rep.released_at
    FROM public.service_requests sr
    LEFT JOIN LATERAL (
      SELECT min(dr.collected_at) AS collected_at,
             min(dr.issued_at) FILTER (WHERE dr.status IN ('final', 'amended', 'corrected', 'appended'))
               AS released_at
      FROM public.diagnostic_reports dr
      WHERE dr.service_request_id = sr.id
        AND dr.status NOT IN ('cancelled', 'entered-in-error')
    ) rep ON true
    WHERE sr.fulfillment_actor = 'lab'
      AND sr.intent = 'order'
      AND sr.status NOT IN ('draft', 'revoked', 'entered-in-error')
      AND sr.authored_on >= p_since
      AND (sr.organization_id = p_organization_id OR sr.accepted_by_org = p_organization_id)
  )
  SELECT b.id,
         b.code_display,
         b.priority,
         b.status,
         b.authored_on,
         b.accepted_at,
         b.collected_at,
         b.released_at,
         (floor(extract(epoch FROM (b.accepted_at  - b.authored_on))  / 60))::int,
         (floor(extract(epoch FROM (b.collected_at - b.accepted_at))  / 60))::int,
         (floor(extract(epoch FROM (b.released_at  - b.collected_at)) / 60))::int,
         (floor(extract(epoch FROM (b.released_at  - b.authored_on))  / 60))::int,
         (floor(extract(epoch FROM (COALESCE(b.released_at, now()) - b.authored_on)) / 60))::int,
         t.target,
         (floor(extract(epoch FROM (COALESCE(b.released_at, now()) - b.authored_on)) / 60))::int > t.target
  FROM base b
  CROSS JOIN pol
  CROSS JOIN LATERAL (
    SELECT CASE b.priority WHEN 'stat'   THEN pol.tat_target_stat_minutes
                           WHEN 'urgent' THEN pol.tat_target_urgent_minutes
                           ELSE               pol.tat_target_routine_minutes END AS target
  ) t;
$$;

REVOKE ALL ON FUNCTION authz.lab_tat_rows(uuid, timestamptz) FROM PUBLIC, anon, authenticated;

-- Aggregate figures are NULL — never 0 — when there is nothing to measure. "0 minutes median" and
-- "100% within target" on an empty window would both be invented numbers.
CREATE OR REPLACE FUNCTION public.api_get_lab_tat_report(
  p_organization_id uuid,
  p_days            integer DEFAULT 14
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid;
  v_days     integer;
  v_since    timestamptz;
  v_policy   public.lab_safety_policies;
  v_summary  jsonb;
  v_priority jsonb;
  v_critical jsonb;
  v_orders   jsonb;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  -- Operational figures for the facility's own staff: no patient is identified in the output.
  IF NOT (SELECT authz.is_active(v_uid))
     OR p_organization_id IS NULL
     OR NOT (SELECT authz.has_facility_access(p_organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_days   := LEAST(GREATEST(COALESCE(p_days, 14), 1), 90);
  v_since  := now() - make_interval(days => v_days);
  v_policy := authz.lab_safety_policy(p_organization_id);

  SELECT jsonb_build_object(
           'orders',            count(*),
           'released',          count(*) FILTER (WHERE r.released_at IS NOT NULL),
           'pending',           count(*) FILTER (WHERE r.released_at IS NULL),
           'breached',          count(*) FILTER (WHERE r.breached),
           'breached_pending',  count(*) FILTER (WHERE r.breached AND r.released_at IS NULL),
           'within_target_pct', CASE WHEN count(*) FILTER (WHERE r.released_at IS NOT NULL) = 0 THEN NULL
                                     ELSE round(100.0 * count(*) FILTER (WHERE r.released_at IS NOT NULL AND NOT r.breached)
                                                / count(*) FILTER (WHERE r.released_at IS NOT NULL), 1) END,
           'median_tat_minutes', (percentile_cont(0.5) WITHIN GROUP (ORDER BY r.tat_minutes)
                                    FILTER (WHERE r.released_at IS NOT NULL))::numeric(12,1),
           'p90_tat_minutes',    (percentile_cont(0.9) WITHIN GROUP (ORDER BY r.tat_minutes)
                                    FILTER (WHERE r.released_at IS NOT NULL))::numeric(12,1))
  INTO v_summary
  FROM authz.lab_tat_rows(p_organization_id, v_since) r;

  SELECT COALESCE(jsonb_agg(g.item ORDER BY g.ord), '[]'::jsonb)
  INTO v_priority
  FROM (
    SELECT CASE r.priority WHEN 'stat' THEN 1 WHEN 'urgent' THEN 2 ELSE 3 END AS ord,
           jsonb_build_object(
             'priority',           r.priority,
             'target_minutes',     max(r.target_minutes),
             'orders',             count(*),
             'released',           count(*) FILTER (WHERE r.released_at IS NOT NULL),
             'breached',           count(*) FILTER (WHERE r.breached),
             'median_tat_minutes', (percentile_cont(0.5) WITHIN GROUP (ORDER BY r.tat_minutes)
                                      FILTER (WHERE r.released_at IS NOT NULL))::numeric(12,1)) AS item
    FROM authz.lab_tat_rows(p_organization_id, v_since) r
    GROUP BY r.priority
  ) g;

  SELECT jsonb_build_object(
           'flagged',      count(*),
           'acknowledged', count(*) FILTER (WHERE a.status = 'acknowledged'),
           'pending',      count(*) FILTER (WHERE a.status <> 'acknowledged'),
           'escalated',    count(*) FILTER (WHERE a.escalation_level > 0),
           'overdue',      count(*) FILTER (WHERE a.status <> 'acknowledged' AND now() > a.ack_due_at),
           'acknowledged_within_window_pct',
             CASE WHEN count(*) FILTER (WHERE a.status = 'acknowledged') = 0 THEN NULL
                  ELSE round(100.0 * count(*) FILTER (WHERE a.status = 'acknowledged' AND a.acknowledged_at <= a.ack_due_at)
                             / count(*) FILTER (WHERE a.status = 'acknowledged'), 1) END,
           'median_minutes_to_acknowledge',
             (percentile_cont(0.5) WITHIN GROUP (
                ORDER BY extract(epoch FROM (a.acknowledged_at - a.flagged_at)) / 60)
                FILTER (WHERE a.status = 'acknowledged'))::numeric(12,1))
  INTO v_critical
  FROM public.lab_critical_alerts a
  WHERE (a.organization_id = p_organization_id OR a.lab_organization_id = p_organization_id)
    AND a.flagged_at >= v_since;

  SELECT COALESCE(jsonb_agg(to_jsonb(o) ORDER BY o.ordered_at DESC), '[]'::jsonb)
  INTO v_orders
  FROM (
    SELECT * FROM authz.lab_tat_rows(p_organization_id, v_since) r
    ORDER BY r.ordered_at DESC
    LIMIT 200
  ) o;

  RETURN jsonb_build_object(
    'organization_id', p_organization_id,
    'window_days',     v_days,
    'since',           v_since,
    'targets', jsonb_build_object(
      'stat_minutes',         v_policy.tat_target_stat_minutes,
      'urgent_minutes',       v_policy.tat_target_urgent_minutes,
      'routine_minutes',      v_policy.tat_target_routine_minutes,
      'critical_ack_minutes', v_policy.critical_ack_minutes,
      'facility_configured',  v_policy.id IS NOT NULL),
    'summary',     v_summary,
    'by_priority', v_priority,
    'critical',    v_critical,
    'orders',      v_orders
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_lab_tat_report(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_lab_tat_report(uuid, integer) TO authenticated;
