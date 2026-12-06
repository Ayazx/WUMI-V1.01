-- 20261206000259_autonomous_automation_workers.sql
--
-- Wave 12 / Track 2: autonomous background workers for automation contracts A04, A09, A11, A12,
-- A14 and A18. Four facility-scoped sweepers turn the synchronous contracts into hourly jobs:
--
--   critical_lab_sla            (A09)       open critical lab alerts past the facility SLA -> escalated
--   dental_recalls_and_handoffs (A04, A11)  overdue dental recalls, at-risk dental lab cases and
--                                           comms handoffs unaddressed for 24h -> follow-up tasks
--   consultation_followups      (A12, A14)  signed consultations carrying a followUpDate -> follow-up task
--   downtime_and_stale_holds    (A18)       lapsed or stale pharmacy safety holds and post-unfreeze
--                                           downtime reconciliation -> follow-up tasks
--
-- Reliability rules every sweeper follows:
--   * pg_try_advisory_xact_lock on (job, facility): an overlapping trigger records `skipped_locked`
--     and does nothing, so two ticks can never double-escalate or double-create.
--   * Deterministic request_id = md5(job | source_type | source_id | source date bucket). The bucket
--     comes from the source row (its due date, its unfreeze time), never from "today", so re-runs on
--     later days still land on the same task. A partial unique index enforces it in the database.
--   * Every run (dry, real, skipped, failed) writes one immutable row to authz.automation_worker_runs.
--     A failed run rolls back its own work in a subtransaction and keeps only a short error code.
--   * A dry run reads the same candidates and counts what a real run would do; it writes nothing but
--     its own ledger row. items_acted on a dry run means "would act".
--   * Zero PHI: task titles are fixed strings, the ledger holds counts and codes, error codes are our
--     own snake_case codes or a SQLSTATE (never a message that could echo a value).
--   * A frozen facility (…0161) is skipped (`skipped_frozen`): an incident stops automation too.
--
-- Tasks created by a worker carry created_by NULL: no person created them. The run ledger records
-- who (or which scheduler) triggered the run.
--
-- Depends on: …0120 (pg_cron), …0161 (facility_freezes), …0211 (lab_critical_alerts, lab safety
-- policy), …0212 (medication_safety_holds), …0225/…0227 (dental stages, dental lab cases), …0240
-- (consultation_documents), …0256 (comms_handoff_queue, operational_follow_up_tasks).

INSERT INTO authz.permissions (permission, description) VALUES
  ('automation.sweep.run', 'View automation worker health and run facility automation sweeps')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('clinic_admin', 'automation.sweep.run'),
  ('hospital_admin', 'automation.sweep.run'),
  ('super_admin', 'automation.sweep.run')
ON CONFLICT (role, permission) DO NOTHING;

-- ── 1. Worker-created follow-up tasks (…0256 table) ─────────────────────────────────────────
ALTER TABLE authz.operational_follow_up_tasks ALTER COLUMN created_by DROP NOT NULL;

ALTER TABLE authz.operational_follow_up_tasks
  DROP CONSTRAINT operational_follow_up_tasks_source_type_check,
  ADD CONSTRAINT operational_follow_up_tasks_source_type_check CHECK (source_type IN (
    'consultation_note', 'dental_recall', 'lab_followup', 'referral', 'downtime_reconcile',
    'comms_handoff', 'pharmacy_hold'
  ));

-- The (facility_id, created_by, request_id) key treats NULL creators as distinct, so worker rows get
-- their own key: one task per deterministic request_id per facility, whoever triggered the run.
CREATE UNIQUE INDEX operational_follow_up_tasks_worker_request_uq
  ON authz.operational_follow_up_tasks (facility_id, request_id)
  WHERE created_by IS NULL;

CREATE INDEX operational_follow_up_tasks_source_idx
  ON authz.operational_follow_up_tasks (facility_id, source_type, source_id)
  WHERE status = 'open';

-- ── 2. Run ledger ───────────────────────────────────────────────────────────────────────────
CREATE TABLE authz.automation_worker_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  job text NOT NULL CHECK (job IN (
    'critical_lab_sla', 'dental_recalls_and_handoffs', 'consultation_followups', 'downtime_and_stale_holds'
  )),
  trigger_source text NOT NULL CHECK (trigger_source IN ('cron', 'scheduler', 'manual')),
  triggered_by uuid,
  dry_run boolean NOT NULL,
  status text NOT NULL CHECK (status IN ('succeeded', 'failed', 'skipped_locked', 'skipped_frozen')),
  items_scanned integer NOT NULL DEFAULT 0 CHECK (items_scanned >= 0),
  items_acted integer NOT NULL DEFAULT 0 CHECK (items_acted >= 0),
  error_code text CHECK (error_code IS NULL OR error_code ~ '^[a-z0-9_]{1,64}$'),
  started_at timestamptz NOT NULL,
  finished_at timestamptz NOT NULL,
  CHECK (finished_at >= started_at),
  CHECK ((status = 'failed') = (error_code IS NOT NULL)),
  CHECK (status = 'succeeded' OR items_acted = 0),
  CHECK ((trigger_source = 'manual') = (triggered_by IS NOT NULL))
);

CREATE INDEX automation_worker_runs_facility_idx
  ON authz.automation_worker_runs (facility_id, started_at DESC);
CREATE INDEX automation_worker_runs_job_idx
  ON authz.automation_worker_runs (facility_id, job, started_at DESC);

ALTER TABLE authz.automation_worker_runs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.automation_worker_runs FROM PUBLIC, anon, authenticated;

CREATE TRIGGER automation_worker_runs_audit
  AFTER INSERT ON authz.automation_worker_runs
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE FUNCTION authz.automation_worker_runs_immutable()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'automation_run_immutable' USING ERRCODE = 'P0001';
END;
$$;
REVOKE ALL ON FUNCTION authz.automation_worker_runs_immutable() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER automation_worker_runs_no_mutate
  BEFORE UPDATE OR DELETE ON authz.automation_worker_runs
  FOR EACH ROW EXECUTE FUNCTION authz.automation_worker_runs_immutable();
CREATE TRIGGER automation_worker_runs_no_truncate
  BEFORE TRUNCATE ON authz.automation_worker_runs
  FOR EACH STATEMENT EXECUTE FUNCTION authz.automation_worker_runs_immutable();

-- ── 3. Shared worker plumbing ───────────────────────────────────────────────────────────────
CREATE FUNCTION authz.is_service_role_caller()
RETURNS boolean LANGUAGE sql STABLE SET search_path = ''
AS $$
  -- PostgREST sets request.jwt.claims from a signed JWT; a client cannot forge it.
  SELECT COALESCE(
    nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role',
    current_setting('request.jwt.claim.role', true),
    '') = 'service_role';
$$;
REVOKE ALL ON FUNCTION authz.is_service_role_caller() FROM PUBLIC, anon, authenticated;

CREATE FUNCTION authz.can_run_automation(p_facility_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT p_facility_id IS NOT NULL
    AND authz.is_active((SELECT auth.uid())) IS TRUE
    AND authz.has_facility_access(p_facility_id) IS TRUE
    AND authz.has_permission('automation.sweep.run', p_facility_id) IS TRUE;
$$;
REVOKE ALL ON FUNCTION authz.can_run_automation(uuid) FROM PUBLIC, anon, authenticated;

-- Only our own snake_case codes are kept; anything else becomes its SQLSTATE so a constraint
-- message can never carry a value into the ledger.
CREATE FUNCTION authz.automation_error_code(p_sqlstate text, p_message text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = ''
AS $$
  SELECT CASE WHEN p_message ~ '^[a-z][a-z0-9_]{2,63}$' THEN p_message
              ELSE 'sqlstate_' || lower(COALESCE(p_sqlstate, 'xx000')) END;
$$;
REVOKE ALL ON FUNCTION authz.automation_error_code(text, text) FROM PUBLIC, anon, authenticated;

-- NULL = go ahead (the lock is now held until the transaction ends); otherwise the skip status.
CREATE FUNCTION authz.automation_gate(p_job text, p_facility_id uuid)
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtextextended('wumi.automation|' || p_job || '|' || p_facility_id::text, 259)) THEN
    RETURN 'skipped_locked';
  END IF;
  IF EXISTS (SELECT 1 FROM public.facility_freezes f WHERE f.organization_id = p_facility_id AND f.frozen) THEN
    RETURN 'skipped_frozen';
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION authz.automation_gate(text, uuid) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION authz.automation_record_run(
  p_job text, p_facility_id uuid, p_dry_run boolean, p_status text,
  p_scanned integer, p_acted integer, p_error_code text, p_started_at timestamptz
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_run authz.automation_worker_runs;
BEGIN
  INSERT INTO authz.automation_worker_runs (
    facility_id, job, trigger_source, triggered_by, dry_run, status,
    items_scanned, items_acted, error_code, started_at, finished_at
  ) VALUES (
    p_facility_id, p_job,
    CASE WHEN v_uid IS NOT NULL THEN 'manual'
         WHEN authz.is_service_role_caller() THEN 'scheduler'
         ELSE 'cron' END,
    v_uid, p_dry_run, p_status, p_scanned, p_acted, p_error_code, p_started_at, clock_timestamp()
  ) RETURNING * INTO v_run;

  RETURN jsonb_build_object(
    'run_id', v_run.id, 'job', v_run.job, 'facility_id', v_run.facility_id,
    'dry_run', v_run.dry_run, 'status', v_run.status, 'trigger_source', v_run.trigger_source,
    'items_scanned', v_run.items_scanned, 'items_acted', v_run.items_acted,
    'error_code', v_run.error_code, 'started_at', v_run.started_at, 'finished_at', v_run.finished_at);
END;
$$;
REVOKE ALL ON FUNCTION authz.automation_record_run(text, uuid, boolean, text, integer, integer, text, timestamptz)
  FROM PUBLIC, anon, authenticated;

CREATE FUNCTION authz.automation_request_id(p_job text, p_source_type text, p_source_id uuid, p_bucket text)
RETURNS uuid LANGUAGE sql IMMUTABLE SET search_path = ''
AS $$
  SELECT md5('wumi.automation|' || p_job || '|' || p_source_type || '|' || p_source_id::text || '|' || p_bucket)::uuid;
$$;
REVOKE ALL ON FUNCTION authz.automation_request_id(text, text, uuid, text) FROM PUBLIC, anon, authenticated;

-- The one idempotent writer for worker tasks. Returns true when a task was (or, dry, would be) created.
-- Skips when this request_id already exists (any creator) or an open task already covers the source.
CREATE FUNCTION authz.automation_ensure_follow_up(
  p_job text, p_facility_id uuid, p_source_type text, p_source_id uuid, p_bucket text,
  p_title text, p_assigned_to uuid, p_due_at timestamptz, p_dry_run boolean
)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_request uuid := authz.automation_request_id(p_job, p_source_type, p_source_id, p_bucket);
  v_rows integer;
BEGIN
  IF EXISTS (
    SELECT 1 FROM authz.operational_follow_up_tasks t
    WHERE t.facility_id = p_facility_id
      AND (t.request_id = v_request
           OR (t.source_type = p_source_type AND t.source_id = p_source_id AND t.status = 'open'))
  ) THEN
    RETURN false;
  END IF;
  IF p_dry_run THEN
    RETURN true;
  END IF;

  INSERT INTO authz.operational_follow_up_tasks (
    facility_id, source_type, source_id, title, assigned_to, created_by, due_at, request_id
  ) VALUES (
    p_facility_id, p_source_type, p_source_id, p_title, p_assigned_to, NULL, p_due_at, v_request
  )
  ON CONFLICT (facility_id, request_id) WHERE created_by IS NULL DO NOTHING;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN v_rows > 0;
END;
$$;
REVOKE ALL ON FUNCTION authz.automation_ensure_follow_up(text, uuid, text, uuid, text, text, uuid, timestamptz, boolean)
  FROM PUBLIC, anon, authenticated;

-- ── 4. Sweepers ─────────────────────────────────────────────────────────────────────────────
-- Each one: gate (lock + freeze) -> work in a subtransaction -> exactly one ledger row.
-- Each candidate source is capped per run so one tick stays bounded; the next tick takes the rest.

-- A09. Mirrors the level-1 step of authz.escalate_critical_alerts (…0211). Both only move rows they
-- hold FOR UPDATE and re-check status, so the */5 tick and this sweeper never escalate the same alert
-- twice: whichever commits first moves it, and the other no longer matches.
CREATE FUNCTION authz.sweep_critical_lab_sla_escalations(p_facility_id uuid, p_dry_run boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  c_job constant text := 'critical_lab_sla';
  v_started timestamptz := clock_timestamp();
  v_gate text;
  v_policy public.lab_safety_policies;
  v_alert public.lab_critical_alerts;
  v_scanned integer := 0;
  v_acted integer := 0;
  v_rows integer;
  v_state text;
  v_msg text;
BEGIN
  IF p_facility_id IS NULL OR p_dry_run IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_gate := authz.automation_gate(c_job, p_facility_id);
  IF v_gate IS NOT NULL THEN
    RETURN authz.automation_record_run(c_job, p_facility_id, p_dry_run, v_gate, 0, 0, NULL, v_started);
  END IF;

  BEGIN
    v_policy := authz.lab_safety_policy(p_facility_id);

    SELECT count(*) INTO v_scanned
    FROM public.lab_critical_alerts a
    WHERE a.organization_id = p_facility_id AND a.status = 'open';

    IF p_dry_run THEN
      SELECT count(*) INTO v_acted FROM (
        SELECT 1 FROM public.lab_critical_alerts a
        WHERE a.organization_id = p_facility_id AND a.status = 'open'
          AND LEAST(a.ack_due_at, a.flagged_at + make_interval(mins => v_policy.critical_ack_minutes)) <= now()
        LIMIT 100
      ) s;
    ELSE
      FOR v_alert IN
        SELECT a.* FROM public.lab_critical_alerts a
        WHERE a.organization_id = p_facility_id AND a.status = 'open'
          AND LEAST(a.ack_due_at, a.flagged_at + make_interval(mins => v_policy.critical_ack_minutes)) <= now()
        ORDER BY a.ack_due_at
        LIMIT 100
        FOR UPDATE SKIP LOCKED
      LOOP
        UPDATE public.lab_critical_alerts a
           SET status = 'escalated',
               escalation_level = a.escalation_level + 1,
               last_escalated_at = now(),
               next_escalation_at = CASE WHEN a.escalation_level + 1 >= v_policy.max_escalation_level THEN NULL
                                         ELSE now() + make_interval(mins => v_policy.escalation_interval_minutes) END
         WHERE a.id = v_alert.id AND a.status = 'open';
        GET DIAGNOSTICS v_rows = ROW_COUNT;
        CONTINUE WHEN v_rows = 0;

        -- Same recipients and lock-screen-safe title as the …0211 level-1 escalation.
        INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
        SELECT fm.user_id, 'result_critical_escalation', 'diagnostic_report', v_alert.diagnostic_report_id,
               'A critical lab result is still unacknowledged'
        FROM (
          SELECT DISTINCT m.user_id FROM public.facility_memberships m
          WHERE m.facility_id = p_facility_id AND m.role = 'doctor'
            AND m.valid_from <= now() AND (m.valid_until IS NULL OR m.valid_until > now())
        ) fm;

        INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
        VALUES ((SELECT auth.uid()), COALESCE(authz.current_role_at(p_facility_id), 'automation_worker'),
                'lab_critical_alerts', v_alert.id, 'UPDATE',
                jsonb_build_object('op', 'automation_sla_escalation', 'contract', 'A09',
                                   'escalation_level', v_alert.escalation_level + 1));
        v_acted := v_acted + 1;
      END LOOP;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    RETURN authz.automation_record_run(c_job, p_facility_id, p_dry_run, 'failed', v_scanned, 0,
                                       authz.automation_error_code(v_state, v_msg), v_started);
  END;

  RETURN authz.automation_record_run(c_job, p_facility_id, p_dry_run, 'succeeded', v_scanned, v_acted, NULL, v_started);
END;
$$;

-- A04 + A11.
CREATE FUNCTION authz.sweep_overdue_dental_recalls_and_handoffs(p_facility_id uuid, p_dry_run boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  c_job constant text := 'dental_recalls_and_handoffs';
  v_started timestamptz := clock_timestamp();
  v_gate text;
  v_today date;
  v_item record;
  v_scanned integer := 0;
  v_acted integer := 0;
  v_state text;
  v_msg text;
BEGIN
  IF p_facility_id IS NULL OR p_dry_run IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_gate := authz.automation_gate(c_job, p_facility_id);
  IF v_gate IS NOT NULL THEN
    RETURN authz.automation_record_run(c_job, p_facility_id, p_dry_run, v_gate, 0, 0, NULL, v_started);
  END IF;

  BEGIN
    v_today := (now() AT TIME ZONE authz.facility_zone(p_facility_id))::date;

    FOR v_item IN
      (SELECT 'dental_recall'::text AS source_type, s.id AS source_id, s.recall_due::text AS bucket,
              'Overdue dental recall'::text AS title, s.recall_owner_id AS assigned_to,
              now() + interval '1 day' AS due_at
         FROM public.dental_stages s
        WHERE s.organization_id = p_facility_id
          AND s.recall_due IS NOT NULL AND s.recall_completed_at IS NULL
          AND s.recall_due < v_today
        ORDER BY s.recall_due LIMIT 100)
      UNION ALL
      (SELECT 'lab_followup', c.id, extract(epoch FROM c.due_at)::bigint::text,
              'Dental lab case at risk of missing its due date', c.owner_id, c.due_at
         FROM public.dental_lab_cases c
        WHERE c.organization_id = p_facility_id
          AND c.status IN ('due', 'dispatched', 'remake')
          AND c.due_at <= now() + interval '24 hours'
        ORDER BY c.due_at LIMIT 100)
      UNION ALL
      (SELECT 'comms_handoff', h.id, h.created_at::date::text,
              'Communications handoff unaddressed for over 24 hours', NULL::uuid, now() + interval '4 hours'
         FROM authz.comms_handoff_queue h
        WHERE h.facility_id = p_facility_id
          AND h.status = 'open'
          AND h.created_at < now() - interval '24 hours'
        ORDER BY h.created_at LIMIT 100)
    LOOP
      v_scanned := v_scanned + 1;
      IF authz.automation_ensure_follow_up(c_job, p_facility_id, v_item.source_type, v_item.source_id,
           v_item.bucket, v_item.title, v_item.assigned_to, v_item.due_at, p_dry_run) THEN
        v_acted := v_acted + 1;
      END IF;
    END LOOP;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    RETURN authz.automation_record_run(c_job, p_facility_id, p_dry_run, 'failed', v_scanned, 0,
                                       authz.automation_error_code(v_state, v_msg), v_started);
  END;

  RETURN authz.automation_record_run(c_job, p_facility_id, p_dry_run, 'succeeded', v_scanned, v_acted, NULL, v_started);
END;
$$;

-- A12 + A14. Only consultations finalized since the last successful real run (one hour overlap,
-- 30 days on the first run) are decrypted, so each signed document is read about once. Only the
-- followUpDate is used; the owner text is never copied. The signer owns closing the loop.
CREATE FUNCTION authz.sweep_signed_consultation_followups(p_facility_id uuid, p_dry_run boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  c_job constant text := 'consultation_followups';
  v_started timestamptz := clock_timestamp();
  v_gate text;
  v_since timestamptz;
  v_zone text;
  v_row record;
  v_doc jsonb;
  v_date_text text;
  v_date date;
  v_scanned integer := 0;
  v_acted integer := 0;
  v_state text;
  v_msg text;
BEGIN
  IF p_facility_id IS NULL OR p_dry_run IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_gate := authz.automation_gate(c_job, p_facility_id);
  IF v_gate IS NOT NULL THEN
    RETURN authz.automation_record_run(c_job, p_facility_id, p_dry_run, v_gate, 0, 0, NULL, v_started);
  END IF;

  BEGIN
    v_zone := authz.facility_zone(p_facility_id);
    SELECT GREATEST(now() - interval '30 days', COALESCE(max(r.started_at) - interval '1 hour', '-infinity'))
      INTO v_since
    FROM authz.automation_worker_runs r
    WHERE r.facility_id = p_facility_id AND r.job = c_job AND r.status = 'succeeded' AND NOT r.dry_run;

    FOR v_row IN
      SELECT e.id, e.patient_id, d.document_cipher, d.recorded_by
      FROM public.encounters e
      JOIN authz.consultation_documents d ON d.encounter_id = e.id
      WHERE e.organization_id = p_facility_id
        AND e.status IN ('finished', 'amended')
        AND e.period_end >= v_since
        AND NOT EXISTS (
          SELECT 1 FROM authz.operational_follow_up_tasks t
          WHERE t.facility_id = p_facility_id AND t.source_type = 'consultation_note' AND t.source_id = e.id)
      ORDER BY e.period_end
      LIMIT 200
    LOOP
      v_scanned := v_scanned + 1;
      v_doc := authz.decrypt_phi_bound(v_row.document_cipher,
                 'consultation|' || v_row.id::text || '|' || v_row.patient_id::text)::jsonb;
      INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
      VALUES ((SELECT auth.uid()), 'automation_worker', 'encounters', v_row.id, 'READ',
              jsonb_build_object('op', 'automation_followup_scan', 'contract', 'A12'));

      SELECT btrim(f.value ->> 'value') INTO v_date_text
      FROM jsonb_array_elements(COALESCE(v_doc -> 'fields', '[]'::jsonb)) AS f(value)
      WHERE f.value ->> 'key' = 'followUpDate'
      LIMIT 1;
      CONTINUE WHEN v_date_text IS NULL OR v_date_text !~ '^\d{4}-\d{2}-\d{2}$';
      BEGIN
        v_date := v_date_text::date;
      EXCEPTION WHEN OTHERS THEN
        CONTINUE;
      END;

      IF authz.automation_ensure_follow_up(c_job, p_facility_id, 'consultation_note', v_row.id,
           v_date::text, 'Close the loop on a signed consultation follow-up', v_row.recorded_by,
           ((v_date + 1)::timestamp AT TIME ZONE v_zone), p_dry_run) THEN
        v_acted := v_acted + 1;
      END IF;
    END LOOP;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    RETURN authz.automation_record_run(c_job, p_facility_id, p_dry_run, 'failed', v_scanned, 0,
                                       authz.automation_error_code(v_state, v_msg), v_started);
  END;

  RETURN authz.automation_record_run(c_job, p_facility_id, p_dry_run, 'succeeded', v_scanned, v_acted, NULL, v_started);
END;
$$;

-- A18. Surfaces, never mutates: the hold itself stays under …0212's own lifecycle.
CREATE FUNCTION authz.sweep_downtime_and_stale_holds(p_facility_id uuid, p_dry_run boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  c_job constant text := 'downtime_and_stale_holds';
  v_started timestamptz := clock_timestamp();
  v_gate text;
  v_item record;
  v_scanned integer := 0;
  v_acted integer := 0;
  v_state text;
  v_msg text;
BEGIN
  IF p_facility_id IS NULL OR p_dry_run IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_gate := authz.automation_gate(c_job, p_facility_id);
  IF v_gate IS NOT NULL THEN
    RETURN authz.automation_record_run(c_job, p_facility_id, p_dry_run, v_gate, 0, 0, NULL, v_started);
  END IF;

  BEGIN
    FOR v_item IN
      (SELECT 'pharmacy_hold'::text AS source_type, h.id AS source_id,
              CASE WHEN h.status = 'overridden' THEN 'override_lapsed|' || extract(epoch FROM h.override_expires_at)::bigint
                   ELSE 'stale|' || h.placed_at::date END AS bucket,
              CASE WHEN h.status = 'overridden' THEN 'Pharmacy safety hold override lapsed without dispense'
                   ELSE 'Pharmacy safety hold unresolved for over 24 hours' END::text AS title,
              NULL::uuid AS assigned_to, now() + interval '1 day' AS due_at
         FROM public.medication_safety_holds h
        WHERE h.organization_id = p_facility_id
          AND ((h.status = 'overridden' AND h.override_expires_at < now())
               OR (h.status = 'active' AND h.placed_at < now() - interval '24 hours'))
        ORDER BY h.placed_at LIMIT 100)
      UNION ALL
      (SELECT 'downtime_reconcile', f.id, 'unfrozen|' || extract(epoch FROM f.unfrozen_at)::bigint,
              'Reconcile records captured during facility downtime', f.unfrozen_by, f.unfrozen_at + interval '1 day'
         FROM public.facility_freezes f
        WHERE f.organization_id = p_facility_id
          AND NOT f.frozen
          AND f.unfrozen_at IS NOT NULL
          AND f.unfrozen_at >= now() - interval '7 days')
    LOOP
      v_scanned := v_scanned + 1;
      IF authz.automation_ensure_follow_up(c_job, p_facility_id, v_item.source_type, v_item.source_id,
           v_item.bucket, v_item.title, v_item.assigned_to, v_item.due_at, p_dry_run) THEN
        v_acted := v_acted + 1;
      END IF;
    END LOOP;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    RETURN authz.automation_record_run(c_job, p_facility_id, p_dry_run, 'failed', v_scanned, 0,
                                       authz.automation_error_code(v_state, v_msg), v_started);
  END;

  RETURN authz.automation_record_run(c_job, p_facility_id, p_dry_run, 'succeeded', v_scanned, v_acted, NULL, v_started);
END;
$$;

REVOKE ALL ON FUNCTION authz.sweep_critical_lab_sla_escalations(uuid, boolean),
  authz.sweep_overdue_dental_recalls_and_handoffs(uuid, boolean),
  authz.sweep_signed_consultation_followups(uuid, boolean),
  authz.sweep_downtime_and_stale_holds(uuid, boolean)
FROM PUBLIC, anon, authenticated;

-- ── 5. Dispatch ─────────────────────────────────────────────────────────────────────────────
CREATE FUNCTION authz.run_automation_jobs(p_facility_id uuid, p_job text, p_dry_run boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_runs jsonb := '[]'::jsonb;
BEGIN
  IF p_job IN ('critical_lab_sla', 'all') THEN
    v_runs := v_runs || jsonb_build_array(authz.sweep_critical_lab_sla_escalations(p_facility_id, p_dry_run));
  END IF;
  IF p_job IN ('dental_recalls_and_handoffs', 'all') THEN
    v_runs := v_runs || jsonb_build_array(authz.sweep_overdue_dental_recalls_and_handoffs(p_facility_id, p_dry_run));
  END IF;
  IF p_job IN ('consultation_followups', 'all') THEN
    v_runs := v_runs || jsonb_build_array(authz.sweep_signed_consultation_followups(p_facility_id, p_dry_run));
  END IF;
  IF p_job IN ('downtime_and_stale_holds', 'all') THEN
    v_runs := v_runs || jsonb_build_array(authz.sweep_downtime_and_stale_holds(p_facility_id, p_dry_run));
  END IF;
  RETURN v_runs;
END;
$$;
REVOKE ALL ON FUNCTION authz.run_automation_jobs(uuid, text, boolean) FROM PUBLIC, anon, authenticated;

-- Manual (admin) and scheduler (service_role, e.g. the run-automation-sweep edge function) entry
-- point. A scheduler may pass p_facility_id NULL to sweep every active facility.
CREATE FUNCTION public.api_run_facility_automation_sweep(
  p_facility_id uuid,
  p_job text,
  p_dry_run boolean DEFAULT true
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_runs jsonb := '[]'::jsonb;
  v_facility uuid;
BEGIN
  IF v_uid IS NULL THEN
    IF NOT authz.is_service_role_caller() THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  ELSIF authz.can_run_automation(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_job IS NULL OR p_job NOT IN ('critical_lab_sla', 'dental_recalls_and_handoffs',
       'consultation_followups', 'downtime_and_stale_holds', 'all')
     OR p_dry_run IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF v_uid IS NOT NULL THEN
    PERFORM authz.rate_limit('automation_sweep', 30, 3600);
  END IF;

  IF p_facility_id IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.facilities f WHERE f.id = p_facility_id) THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END IF;
    v_runs := authz.run_automation_jobs(p_facility_id, p_job, p_dry_run);
  ELSE
    FOR v_facility IN SELECT f.id FROM public.facilities f WHERE f.status = 'active' ORDER BY f.id LOOP
      v_runs := v_runs || authz.run_automation_jobs(v_facility, p_job, p_dry_run);
    END LOOP;
  END IF;

  RETURN jsonb_build_object('ok', true, 'dry_run', p_dry_run, 'job', p_job, 'runs', v_runs);
END;
$$;

CREATE FUNCTION public.api_list_automation_worker_runs(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_jobs jsonb;
  v_runs jsonb;
BEGIN
  IF authz.can_run_automation(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('staff_inbox', 600, 3600);

  SELECT jsonb_agg(jsonb_build_object(
    'job', j.job,
    'last_run_at', last_run.started_at,
    'last_status', last_run.status,
    'last_dry_run', last_run.dry_run,
    'last_error_code', last_run.error_code,
    'last_success_at', (SELECT max(r.started_at) FROM authz.automation_worker_runs r
                        WHERE r.facility_id = p_facility_id AND r.job = j.job
                          AND r.status = 'succeeded' AND NOT r.dry_run),
    'runs_24h', (SELECT count(*) FROM authz.automation_worker_runs r
                 WHERE r.facility_id = p_facility_id AND r.job = j.job AND r.started_at > now() - interval '24 hours'),
    'failures_24h', (SELECT count(*) FROM authz.automation_worker_runs r
                     WHERE r.facility_id = p_facility_id AND r.job = j.job AND r.status = 'failed'
                       AND r.started_at > now() - interval '24 hours'),
    'acted_24h', (SELECT COALESCE(sum(r.items_acted), 0) FROM authz.automation_worker_runs r
                  WHERE r.facility_id = p_facility_id AND r.job = j.job AND NOT r.dry_run
                    AND r.started_at > now() - interval '24 hours')
  ) ORDER BY j.ord)
  INTO v_jobs
  FROM (VALUES (1, 'critical_lab_sla'), (2, 'dental_recalls_and_handoffs'),
               (3, 'consultation_followups'), (4, 'downtime_and_stale_holds')) AS j(ord, job)
  LEFT JOIN LATERAL (
    SELECT r.* FROM authz.automation_worker_runs r
    WHERE r.facility_id = p_facility_id AND r.job = j.job
    ORDER BY r.started_at DESC LIMIT 1
  ) last_run ON true;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', r.id, 'job', r.job, 'trigger_source', r.trigger_source, 'dry_run', r.dry_run,
    'status', r.status, 'items_scanned', r.items_scanned, 'items_acted', r.items_acted,
    'error_code', r.error_code, 'started_at', r.started_at, 'finished_at', r.finished_at
  ) ORDER BY r.started_at DESC), '[]'::jsonb)
  INTO v_runs
  FROM (
    SELECT * FROM authz.automation_worker_runs
    WHERE facility_id = p_facility_id
    ORDER BY started_at DESC
    LIMIT 100
  ) r;

  RETURN jsonb_build_object('ok', true, 'as_of', now(), 'jobs', v_jobs, 'runs', v_runs);
END;
$$;

REVOKE ALL ON FUNCTION public.api_run_facility_automation_sweep(uuid, text, boolean),
  public.api_list_automation_worker_runs(uuid)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_run_facility_automation_sweep(uuid, text, boolean) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.api_list_automation_worker_runs(uuid) TO authenticated;

-- ── 6. Autonomous schedule ──────────────────────────────────────────────────────────────────
-- Hourly real sweep of every active facility, run as the owner (no caller -> trigger_source 'cron').
-- Pause with: SELECT cron.unschedule('wumi-automation-sweep');
CREATE FUNCTION public.automation_sweep_tick()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_facility uuid;
  v_runs integer := 0;
BEGIN
  FOR v_facility IN SELECT f.id FROM public.facilities f WHERE f.status = 'active' ORDER BY f.id LOOP
    v_runs := v_runs + jsonb_array_length(authz.run_automation_jobs(v_facility, 'all', false));
  END LOOP;
  RETURN v_runs;
END;
$$;
REVOKE ALL ON FUNCTION public.automation_sweep_tick() FROM PUBLIC, anon, authenticated, service_role;

SELECT cron.schedule('wumi-automation-sweep', '17 * * * *', 'SELECT public.automation_sweep_tick()');

DO $assert$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM cron.job j WHERE j.jobname = 'wumi-automation-sweep') THEN
    RAISE EXCEPTION 'cron job wumi-automation-sweep was not scheduled';
  END IF;
END
$assert$;
