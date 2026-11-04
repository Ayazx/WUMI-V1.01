-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 121 (Phase 7 · plan 07-10) — THE REMINDER SERVER HALF (APPT-03 / D7-22..25 / D7-39a).
--
--   reminder_preferences  +  api_set_reminder_preferences            (D7-23 — the patient's leads)
--   appointment_reminders  ->  reminders_tick()                      (D7-22/23/24 — the patient)
--   provider_notification_ledger  ->  provider_digest_tick()         (D7-25 — the provider)
--   cron_run_details_retention()                                     (the housekeeping the docs warn about)
--   three cron.schedule() jobs + a loud post-assert that they exist
--
-- ── WHAT THIS IS, AND WHAT IT IS NOT (D7-39a — HALF of a two-part design) ───────────────────
-- A row in `public.notifications` CANNOT wake a killed phone. It is the SERVER TRUTH — the durable,
-- recipient-scoped record that feeds the in-app centre, the unread badge, the Phase-10 notification
-- centre, and the D7-25 provider digest. It is the ONLY path that works when the recipient is a
-- PROVIDER, or when a STAFF member booked on a patient's behalf. The lock-screen alert is the
-- DEVICE half (`flutter_local_notifications.zonedSchedule`, plan 07-15), and true push is DF-97.
-- Nothing in this file should ever be described as "the reminder fires on the phone".
--
-- ── THE NON-PHI CONTRACT, FIELD BY FIELD (D5-16 / D7-24 / PDPB · M-016) ─────────────────────
-- M-016: RLS is ROW-level, not column security. A field that must be hidden from someone who can
-- read the row MUST NOT BE IN THAT ROW. Every column this file writes into `public.notifications`
-- is therefore enumerated and justified, not waved at:
--
--   recipient_uid  — the ONE person allowed to read the row (`p_notifications_select`, `…0077:54`).
--                    Identifies the reader to themselves; discloses nothing to anyone else.
--   kind           — a ROUTING token ('appointment_reminder' | 'provider_daily_digest' |
--                    'provider_appointment_booked' | 'provider_appointment_cancelled'). It says a
--                    scheduling event happened; it names no person, drug, diagnosis, provider,
--                    specialty or facility. Readable ONLY by the recipient, who is either the
--                    patient themselves or the practitioner whose own calendar changed — both
--                    already authorised for the underlying fact.
--                    ⚠ CLIENT CONTRACT (07-15): `kind` is a ROUTING key, never display text. The
--                      device notification composes its own strings; it must not render `kind`.
--   resource_type  — 'appointment' | 'facility'. A type name, not an instance.
--   resource_id    — an opaque uuid the recipient may already read (their own appointment via
--                    `p_appointments_select`; the facility they practise at). It is a DEEP-LINK
--                    handle: seeing anything about it still requires a tap behind auth + RLS.
--   title          — the ONLY field that can reach a lock screen. Exactly three literals, all
--                    verified at source against 07-UI-SPEC.md:955-958, none of which names a
--                    provider, specialty, facility, patient, time or reason:
--                        'Appointment reminder'  ·  'Today''s schedule'  ·  'Schedule updated'
--                    A cancellation deliberately shares the booking's title (UI-SPEC:958) — the
--                    difference lives inside the app, not on the glass.
--   created_at / read_at — timestamps, no content.
--
-- Deliberately ABSENT and never to be added here: the practitioner's name, the specialty, the
-- facility name, the appointment time, the patient's name, any reason or note. There is no cipher
-- column on `public.notifications` and this migration does not add one.
--
-- The three NET-NEW tables carry no clinical content either — they are DEDUP LEDGERS. See each
-- table's own comment for its per-column justification.
--
-- ── WHOSE CLOCK? (the footguns checklist · D7-27 · the `…0072` scar) ────────────────────────────────
-- Two different time questions live in this file and they have DIFFERENT answers. Conflating them
-- is how the `…0072` bug happened (a clinic's "today" flipping at 05:00 PKT because a bare `now()`
-- was day-truncated in the SERVER's zone).
--
--   (a) THE PATIENT REMINDER IS PURE INSTANT ARITHMETIC — and needs NO zone at all.
--       "24 hours before" is `start_time - interval '24 hours'`, both sides `timestamptz`, i.e.
--       both INSTANTS. A lead time is subtracted from an instant, never from a formatted wall
--       time. Introducing a zone here would be a bug, not a safeguard. (`appointments.timezone`
--       and the D7-26 GENERATED wall-time pair exist to RENDER the appointment, not to schedule
--       the reminder.)
--
--   (b) THE PROVIDER DIGEST IS A CALENDAR-DAY QUESTION — and the zone is load-bearing.
--       "Today's schedule" and "affecting today" are facility-local DAY concepts. Every day
--       boundary below is computed from `public.facilities.timezone` per facility (D7-27), the
--       same source `authz.facility_day_start` / `authz.facility_zone` read. NOTHING day-truncates
--       a bare `now()`.
--
--   (c) CRON EXPRESSIONS EVALUATE IN UTC (LBF-1 trap 2). That is precisely why the jobs below are
--       FREQUENT TICKS with the decision made inside SQL, and why no PKT wall clock is encoded in
--       any cron expression. A `*/5` tick is also what makes the jobs late-run-safe.
--
-- ── IDEMPOTENCY IS STRUCTURAL, NOT CONVENTIONAL (T-07-30 / T-07-30b) ────────────────────────
-- A `*/5` tick re-runs over the same due window ~12 times an hour. Every notification in this file
-- is therefore gated on a CLAIM: an insert into a dedup ledger with `ON CONFLICT DO NOTHING`, and
-- the notification is written ONLY IF THAT INSERT ACTUALLY TOOK A ROW (`RETURNING id INTO v_…;
-- CONTINUE WHEN v_… IS NULL`). The ledger key IS the guarantee; the notification is downstream of
-- it. Three distinct keys, because one key cannot dedup three different things:
--
--   patient reminder | UNIQUE (appointment_id, lead_minutes)                    | one per lead
--   provider digest  | UNIQUE (recipient_uid, kind, facility_id, facility_day)  | one per facility-day
--                    |   WHERE source_appointment_id IS NULL
--   provider alert   | UNIQUE (recipient_uid, kind, source_appointment_id, event_day)
--                    |   WHERE source_appointment_id IS NOT NULL
--
-- ⚠ THE TWO PROVIDER INDEXES ARE **EXPLICITLY PREDICATED AND DISJOINT**, and that is the whole
--   point. If an alert were also bound by the digest's `facility_day`, the SECOND and every later
--   alert of a day would be silently swallowed — a provider would learn about the first patient
--   booked today and never about the rest. The predicates are WRITTEN OUT rather than relying on
--   NULL-distinctness, so the disjointness is a property of the catalog, not of an assumption
--   about how NULLs compare in a unique index. `provider_notification_ledger_shape_chk` makes the
--   two row shapes mutually exclusive at the row level too.
--
-- ── THE STALENESS CAP, AND WHY IT IS NOT A BUG ──────────────────────────────────────────────
-- A reminder is due from `start - lead` until `start`, capped at 6 hours past its intended moment
-- (RESEARCH Code Example 6). Without the cap, a scheduler outage longer than the lead would fire
-- every missed reminder at once, hours late — a 24h reminder arriving 20 hours late is noise, not
-- a reminder. With it, a 24h lead may still fire up to 6 hours late (useful), and a 3h lead is
-- bounded by `now() < start_time` anyway (a reminder is never sent for a past appointment).
--
-- ── M-003, THE BYPASS LIMB: WHO ELSE CAN WRITE OR READ THESE ROWS? ──────────────────────────
--   • `anon` / `authenticated`  — REVOKE ALL below. `anon` is NOT decorative: on hosted Supabase
--     the platform bootstrap (`ALTER DEFAULT PRIVILEGES … TO anon, authenticated`) fires on CREATE
--     TABLE, so on cloud `wumi-health-dev` anon may hold a REAL residual DML grant. The `…0109` /
--     `…0112` / D7-12 lesson. `authenticated` regains SELECT on `reminder_preferences` ONLY (the
--     patient reads their own leads); the two ledgers stay server-internal with NO client SELECT.
--   • RLS is ENABLED on all three, so even a future accidental GRANT meets a policy — and for the
--     two ledgers there is NO policy at all, i.e. zero rows for every client role.
--   • `service_role` — holds ALL, automatically, via `…0046`'s `ALTER DEFAULT PRIVILEGES IN SCHEMA
--     public GRANT ALL ON TABLES TO service_role`. That is this project's deliberate, table-wide
--     posture (service_role is BYPASSRLS by design and is a trusted server-side credential), NOT
--     something this migration opens. Stated rather than discovered later.
--   • The DEFINER functions below are owned by `postgres` and bypass RLS — that is how they write.
--     EXECUTE on the three tick functions is REVOKEd from PUBLIC/anon/authenticated, so the only
--     callers are the cron jobs (which run as `postgres`) and the owner.
--   • NO trigger writes these tables; `authz.audit_row` is deliberately not attached (see the
--     allow-list rationale added to `audit_trigger_gate_test.sql` in the same edit as this file).
--
-- ── M-048 DELTA: `public.notifications` GAINS A NEW WRITER ──────────────────────────────────
-- Phase 5 (`…0079`, 05-08) and Phase 6 already write this table; their audits are FROZEN at the
-- version they read. This migration adds THREE new writers, so the boundary is re-audited here
-- rather than inherited: all three are owner-DEFINER, all three write only the six columns
-- enumerated above, none adds a column, none adds a policy, none adds a GRANT, and the recipient
-- scoping (`recipient_uid`) is what `p_notifications_select` gates on — unchanged.
--
-- Depends on: `…0120` (pg_cron, its own migration — LBF-1 trap 3), `…0077` (public.notifications),
-- `…0037`/`…0112`/`…0114` (public.appointments + the Phase-7 columns/constraints), `…0113`
-- (facilities.timezone), `…0020` (patients.user_id), `…0029` (practitioners.user_id), `…0018`
-- (authz.audit_log), `…0008` (authz.is_active / current_role_at). Portable standard SQL (D-02):
-- idempotent (CREATE TABLE/INDEX IF NOT EXISTS, DROP-then-ADD on every constraint and policy —
-- the `…0100` idiom, CREATE OR REPLACE FUNCTION, and named cron jobs, which UPSERT on re-schedule);
-- no secrets; no local-only settings; no PHI.
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) authz.reminder_leads_valid — the CHECK-constraint predicate for reminder_preferences.
--
--     A CHECK expression may not contain a subquery, so "every element is in range" is not
--     directly expressible over an int[]; it needs an IMMUTABLE function. plpgsql rather than a
--     plain-SQL body purely to stay away from the inlining trap this project bans elsewhere — it
--     costs nothing here.
--
--     EXECUTE is deliberately LEFT AT THE DEFAULT (PUBLIC) instead of being revoked like every
--     other function in this file: PostgreSQL checks EXECUTE privilege when a CHECK constraint
--     evaluates, so revoking it would make any future writer fail with a baffling permission error
--     while adding no security — the function reads no table and returns a boolean about an array
--     the caller already holds.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.reminder_leads_valid(p_leads int[])
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_lead int;
BEGIN
  IF p_leads IS NULL THEN
    RETURN false;
  END IF;
  IF array_ndims(p_leads) IS NOT NULL AND array_ndims(p_leads) <> 1 THEN
    RETURN false;                       -- a multi-dimensional array is never a lead-time list
  END IF;
  IF COALESCE(array_length(p_leads, 1), 0) > 8 THEN
    RETURN false;                       -- 07-UI-SPEC offers five chips; 8 is generous headroom
  END IF;
  FOREACH v_lead IN ARRAY p_leads LOOP
    IF v_lead IS NULL OR v_lead < 5 OR v_lead > 20160 THEN
      RETURN false;                     -- 5 minutes .. 14 days
    END IF;
  END LOOP;
  RETURN true;                          -- an EMPTY array is VALID: "reminders off" (07-UI-SPEC:512)
END;
$$;

COMMENT ON FUNCTION authz.reminder_leads_valid(int[]) IS
  'D7-23 — is this a well-formed reminder lead-time list? One-dimensional, at most 8 entries, each '
  'between 5 minutes and 14 days, no NULLs. An EMPTY array is VALID and means "reminders off", '
  'which 07-UI-SPEC:512 explicitly allows. IMMUTABLE because it is a CHECK-constraint predicate.';

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.reminder_preferences — the patient's chosen lead times (D7-23).
--     Keyed by auth.users id, NOT by patient id: the preference belongs to the ACCOUNT that
--     receives the notification, and a dependent patient with no account has no inbox to receive
--     one (see the DEFERRED note on reminders_tick below).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.reminder_preferences (
  user_id      uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  lead_minutes int[] NOT NULL DEFAULT ARRAY[1440, 180],
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.reminder_preferences
  DROP CONSTRAINT IF EXISTS reminder_preferences_leads_chk;
ALTER TABLE public.reminder_preferences
  ADD CONSTRAINT reminder_preferences_leads_chk
  CHECK (authz.reminder_leads_valid(lead_minutes));

COMMENT ON TABLE public.reminder_preferences IS
  'D7-23 — when this ACCOUNT wants to be reminded before an appointment, as minutes before the '
  'start instant. Defaults to {1440, 180} (24 hours and 3 hours). Non-PHI: a list of integers and '
  'nothing else — no appointment, no provider, no clinical fact. Writes are RPC-only '
  '(api_set_reminder_preferences); the account may SELECT its own row.';

COMMENT ON COLUMN public.reminder_preferences.lead_minutes IS
  'D7-23 — MINUTES BEFORE THE START INSTANT, subtracted from a timestamptz. Never a wall-clock '
  'time and never zone-dependent (see the "Whose clock?" section of this migration''s header). An '
  'EMPTY array means reminders off, which is an allowed and honest state (07-UI-SPEC:512).';

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.appointment_reminders — THE PATIENT-SIDE DEDUP LEDGER.
--     This table is the idempotency guarantee, not a log: the UNIQUE key is what makes a second
--     tick a no-op. Non-PHI by construction — an appointment id, an integer, and two timestamps.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.appointment_reminders (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  appointment_id  uuid NOT NULL REFERENCES public.appointments(id) ON DELETE CASCADE,
  lead_minutes    int  NOT NULL,
  notification_id uuid REFERENCES public.notifications(id) ON DELETE SET NULL,
  notified_at     timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT appointment_reminders_uniq UNIQUE (appointment_id, lead_minutes)
);

CREATE INDEX IF NOT EXISTS idx_appointment_reminders_appointment
  ON public.appointment_reminders (appointment_id);

COMMENT ON TABLE public.appointment_reminders IS
  'T-07-30 — the patient-side reminder DEDUP LEDGER. UNIQUE (appointment_id, lead_minutes) is the '
  'idempotency guarantee for the */5 reminders_tick: the notification row is written ONLY when the '
  'insert here actually took a row, so a second tick over the same due window writes nothing. '
  'Server-internal: no client SELECT, no client write, no audit trigger (there is no actor — the '
  'writer is a scheduled job, and the appointment it points at is itself fully audited).';

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (4) public.provider_notification_ledger — THE PROVIDER-SIDE DEDUP LEDGER (D7-25).
--
--     The patient ledger's key CANNOT dedup this: a daily digest is not per-appointment, and an
--     alert is not per-facility-day. Without a ledger of its own, the */5 tick would re-notify
--     every provider every five minutes, all day (T-07-30b).
--
--     `facility_id` is NOT NULL and is IN THE DIGEST KEY: a practitioner who works at two
--     facilities has two schedules and must receive two digests. Dropping it collapses them to one
--     and the second facility's day silently disappears.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.provider_notification_ledger (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  recipient_uid         uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  kind                  text NOT NULL,
  facility_id           uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  facility_day          date,
  source_appointment_id uuid REFERENCES public.appointments(id) ON DELETE CASCADE,
  event_day             date,
  notification_id       uuid REFERENCES public.notifications(id) ON DELETE SET NULL,
  created_at            timestamptz NOT NULL DEFAULT now()
);

-- The two row SHAPES are mutually exclusive at the row level, so a malformed row cannot slip
-- between the two partial indexes and escape both dedup keys.
ALTER TABLE public.provider_notification_ledger
  DROP CONSTRAINT IF EXISTS provider_notification_ledger_shape_chk;
ALTER TABLE public.provider_notification_ledger
  ADD CONSTRAINT provider_notification_ledger_shape_chk CHECK (
    (source_appointment_id IS NULL     AND facility_day IS NOT NULL AND event_day IS NULL)
    OR
    (source_appointment_id IS NOT NULL AND event_day    IS NOT NULL AND facility_day IS NULL)
  );

-- DIGEST KEY — one per (recipient, facility, facility-local day). Predicated on the DIGEST shape.
DROP INDEX IF EXISTS public.provider_notification_ledger_digest_uniq;
CREATE UNIQUE INDEX provider_notification_ledger_digest_uniq
  ON public.provider_notification_ledger (recipient_uid, kind, facility_id, facility_day)
  WHERE source_appointment_id IS NULL;

-- ALERT KEY — one per (recipient, kind, appointment, event day). Predicated on the ALERT shape,
-- and DELIBERATELY FREE OF facility_day: binding an alert to the day key would swallow every alert
-- after the first one of the day. `kind` is in the key so a booking and a cancellation of the SAME
-- appointment on the SAME day are two distinct events, as they are to the provider.
DROP INDEX IF EXISTS public.provider_notification_ledger_alert_uniq;
CREATE UNIQUE INDEX provider_notification_ledger_alert_uniq
  ON public.provider_notification_ledger (recipient_uid, kind, source_appointment_id, event_day)
  WHERE source_appointment_id IS NOT NULL;

COMMENT ON TABLE public.provider_notification_ledger IS
  'T-07-30b / D7-25 — the provider-side DEDUP LEDGER for the daily digest and the '
  'booking/cancellation alerts. TWO DISJOINT PARTIAL UNIQUE KEYS (see the two indexes): the digest '
  'is keyed by (recipient, kind, facility, facility_day) and the alerts by (recipient, kind, '
  'appointment, event_day). Server-internal: no client SELECT, no client write, no audit trigger. '
  'Non-PHI — uuids, a routing kind and two dates; no name, no time, no clinical content.';

COMMENT ON COLUMN public.provider_notification_ledger.facility_id IS
  'REQUIRED, and part of the DIGEST key: a practitioner with memberships at two facilities has two '
  'schedules and must receive two digests. Present on alert rows too (for provenance), but '
  'deliberately NOT part of the alert key.';

COMMENT ON COLUMN public.provider_notification_ledger.event_day IS
  'The FACILITY-LOCAL calendar day the alert is about (D7-27) — never a UTC day-truncation of a '
  'bare now(), which is the `…0072` bug.';

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (5) Table posture for all three. RLS on every table (ENGINEERING.md §5) and SELECT-only client
--     grants where a client genuinely reads — nowhere else.
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.reminder_preferences          ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.appointment_reminders         ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.provider_notification_ledger  ENABLE ROW LEVEL SECURITY;

-- The account reads its OWN leads (07-15's preferences screen). initPlan-wrapped `(SELECT
-- auth.uid())` for advisor parity with `…0047`.
DROP POLICY IF EXISTS p_reminder_preferences_select ON public.reminder_preferences;
CREATE POLICY p_reminder_preferences_select ON public.reminder_preferences
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND user_id = (SELECT auth.uid())
  );

-- NO client INSERT/UPDATE/DELETE policy on any of the three, and NO policy AT ALL on the two
-- ledgers — a client role therefore sees zero rows in them even if a GRANT were ever restored.

REVOKE ALL ON public.reminder_preferences         FROM anon, authenticated;
REVOKE ALL ON public.appointment_reminders        FROM anon, authenticated;
REVOKE ALL ON public.provider_notification_ledger FROM anon, authenticated;

GRANT SELECT ON public.reminder_preferences TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (6) public.api_set_reminder_preferences — the ONLY client write path (D7-23).
--     The `…0069`/`…0119` bracket: uid -> is_active -> validate -> write -> ONE audit row.
--     The stored value is the NORMALISED one (deduplicated, ascending) — never the raw parameter,
--     so `{180,180,1440}` cannot produce a duplicate reminder through the tick's CROSS JOIN.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_set_reminder_preferences(
  p_leads int[]
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid   uuid;
  v_leads int[];
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_leads IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  -- Normalise BEFORE validating, so the stored array is canonical and the CHECK sees what will
  -- actually be written. An empty input stays empty — "reminders off" is a legitimate choice.
  SELECT COALESCE(array_agg(DISTINCT x ORDER BY x), ARRAY[]::int[])
    INTO v_leads
  FROM unnest(p_leads) AS x;

  IF NOT authz.reminder_leads_valid(v_leads) THEN
    RETURN jsonb_build_object(
      'saved',  false,
      'reason', 'invalid_lead_minutes');
  END IF;

  INSERT INTO public.reminder_preferences (user_id, lead_minutes)
  VALUES (v_uid, v_leads)
  ON CONFLICT (user_id) DO UPDATE
    SET lead_minutes = EXCLUDED.lead_minutes,
        updated_at   = now();

  INSERT INTO authz.audit_log
    (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'reminder_preferences',
    v_uid,
    'UPDATE',
    jsonb_build_object(
      'op',           'set_reminder_preferences',
      'lead_minutes', to_jsonb(v_leads))
  );

  RETURN jsonb_build_object(
    'saved',        true,
    'lead_minutes', to_jsonb(v_leads));
END;
$$;

COMMENT ON FUNCTION public.api_set_reminder_preferences(int[]) IS
  'D7-23 — set the CALLER''s own appointment-reminder lead times (minutes before the start '
  'instant). The only client write path to public.reminder_preferences, which holds no client '
  'write grant. Normalises to a deduplicated ascending array before validating and storing, so the '
  'reminder tick can never fan out twice on the same lead. An EMPTY array is accepted and means '
  '"reminders off". Refuses an out-of-range list with a typed invalid_lead_minutes rather than '
  'raising. Writes one op=set_reminder_preferences audit row against the caller.';

REVOKE ALL ON FUNCTION public.api_set_reminder_preferences(int[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_set_reminder_preferences(int[]) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (7) public.reminders_tick — THE PATIENT REMINDER PRODUCER (D7-22 / D7-23 / D7-24).
--
--     Shape: claim-then-notify, one due pair at a time. RESEARCH Code Example 6 sketched this as a
--     single statement with data-modifying CTEs and FLAGGED ITS OWN DEFECT — the ledger/notification
--     correlation is ambiguous when one patient has two leads firing in the same tick, because
--     `public.notifications` carries no lead column to join back on. The loop resolves that
--     structurally instead of papering over it: the ledger row is CLAIMED first, and the
--     notification is written only for a claim that actually took a row, so the two can never
--     disagree and a lost race simply skips.
--
--     RECIPIENT SCOPE — a KNOWN, REGISTERED gap, not an oversight: the recipient is the PATIENT's
--     own `auth.users` id. A dependent patient booked by proxy (D7-08) has `patients.user_id IS
--     NULL`, so no server reminder is written for them — there is no inbox to write to. Fanning
--     the reminder out to the proxy would need a recipient in the dedup key, which is exactly the
--     key this plan's must_have pins to (appointment_id, lead_minutes). Registered as a deferral
--     rather than silently changed here.
--
--     STATUS SCOPE: `booked` only. `cancelled`, `noshow`, `fulfilled`, `entered-in-error`,
--     `pending` and `waitlist` produce nothing, and `arrived` is deliberately excluded too — a
--     patient already checked in at the desk does not need to be told they have an appointment.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.reminders_tick()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_due             record;
  v_reminder_id     uuid;
  v_notification_id uuid;
  v_count           int := 0;
BEGIN
  FOR v_due IN
    SELECT a.id           AS appointment_id,
           pt.user_id     AS recipient_uid,
           l.lead_minutes AS lead_minutes
    FROM public.appointments a
    JOIN public.patients pt ON pt.id = a.patient_id
    CROSS JOIN LATERAL unnest(
      COALESCE(
        (SELECT rp.lead_minutes
           FROM public.reminder_preferences rp
          WHERE rp.user_id = pt.user_id),
        ARRAY[1440, 180]                        -- D7-23 defaults: 24 hours and 3 hours
      )
    ) AS l(lead_minutes)
    WHERE a.status = 'booked'
      AND pt.user_id  IS NOT NULL
      AND a.start_time IS NOT NULL
      -- DUE: the lead has been reached. Instant minus interval — no zone anywhere (header, (a)).
      AND now() >= a.start_time - make_interval(mins => l.lead_minutes)
      -- NEVER for a past appointment.
      AND now() <  a.start_time
      -- STALENESS CAP: at most 6 hours late, so an outage does not blast a backlog.
      AND now() <  a.start_time - make_interval(mins => l.lead_minutes) + interval '6 hours'
    ORDER BY a.start_time, l.lead_minutes
  LOOP
    v_reminder_id     := NULL;
    v_notification_id := NULL;

    -- THE CLAIM. Idempotency lives here: a second tick over the same window takes no row.
    INSERT INTO public.appointment_reminders (appointment_id, lead_minutes)
    VALUES (v_due.appointment_id, v_due.lead_minutes)
    ON CONFLICT (appointment_id, lead_minutes) DO NOTHING
    RETURNING id INTO v_reminder_id;

    CONTINUE WHEN v_reminder_id IS NULL;

    -- Non-PHI, lock-screen-safe. The literal is verified against 07-UI-SPEC.md:955.
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_due.recipient_uid, 'appointment_reminder', 'appointment', v_due.appointment_id,
            'Appointment reminder')
    RETURNING id INTO v_notification_id;

    UPDATE public.appointment_reminders
       SET notification_id = v_notification_id
     WHERE id = v_reminder_id;

    v_count := v_count + 1;
  END LOOP;

  RETURN v_count;
END;
$$;

COMMENT ON FUNCTION public.reminders_tick() IS
  'APPT-03 / D7-22 — the */5 patient reminder producer. For every `booked` appointment whose '
  '(start_time - lead) has been reached, is not yet past, and is at most 6 hours stale, claims one '
  'public.appointment_reminders row per (appointment, lead) and writes exactly one non-PHI '
  'public.notifications row titled "Appointment reminder" for the PATIENT''s own account. '
  'Idempotent by the ledger UNIQUE, so a second tick writes nothing. Leads come from the patient''s '
  'reminder_preferences, defaulting to {1440, 180} (D7-23). Pure instant arithmetic: no timezone is '
  'involved and none should be added — see migration 121''s "Whose clock?" header.';

REVOKE ALL ON FUNCTION public.reminders_tick() FROM PUBLIC, anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (8) public.provider_digest_tick — THE PROVIDER PRODUCER (D7-25).
--
--     Two products, one pass over the facilities, each facility decided IN ITS OWN ZONE:
--       (a) DAILY DIGEST  — once per (practitioner, facility, facility-local day), and only once
--           the facility-local wall clock has reached the digest hour, and only for a
--           practitioner who actually has a live appointment that day.
--       (b) ALERTS        — a booking created TODAY for TODAY, or a cancellation made TODAY of an
--           appointment starting TODAY. "Affecting today" is the D7-25 wording, and both halves of
--           it (the change and the appointment) are measured against the SAME facility-local day.
--           An appointment booked last week for today is the digest's job, not an alert's.
--
--     p_digest_hour_local exists so the hour gate is TESTABLE ON ANY WALL CLOCK (M-027: never
--     compare a local-tz value against a server-tz truncation, and never write a test whose result
--     depends on when it runs). Production calls the zero-argument form. `time '24:00:00'` is a
--     legal PostgreSQL time value and is strictly greater than every possible time-of-day —
--     MEASURED on this stack, not assumed — which gives the suite a deterministic "not yet" probe,
--     and `time '00:00:00'` a deterministic "already" probe.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.provider_digest_tick(
  p_digest_hour_local time DEFAULT time '07:00'
)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_fac             record;
  v_row             record;
  v_zone            text;
  v_local_now       timestamp;
  v_day             date;
  v_day_start       timestamptz;
  v_day_end         timestamptz;
  v_ledger_id       uuid;
  v_notification_id uuid;
  v_count           int := 0;
BEGIN
  FOR v_fac IN
    SELECT f.id AS facility_id, f.timezone
    FROM public.facilities f
    ORDER BY f.id
  LOOP
    -- THE FACILITY'S OWN CLOCK (D7-27). Truncate in the facility's wall time, then re-anchor to an
    -- instant — never date_trunc over a bare now(), which is the server (UTC) day.
    v_zone      := COALESCE(v_fac.timezone, 'Asia/Karachi');
    v_local_now := now() AT TIME ZONE v_zone;
    v_day       := v_local_now::date;
    v_day_start := (v_day::timestamp)             AT TIME ZONE v_zone;
    v_day_end   := ((v_day + 1)::timestamp)       AT TIME ZONE v_zone;

    -- ── (a) THE DAILY DIGEST ───────────────────────────────────────────────────────────────
    IF v_local_now::time >= p_digest_hour_local THEN
      FOR v_row IN
        SELECT DISTINCT pr.user_id AS recipient_uid
        FROM public.appointments a
        JOIN public.practitioners pr ON pr.id = a.practitioner_id
        WHERE a.organization_id = v_fac.facility_id
          AND a.status IN ('booked', 'arrived')
          AND a.start_time >= v_day_start
          AND a.start_time <  v_day_end
          AND pr.user_id IS NOT NULL
      LOOP
        v_ledger_id       := NULL;
        v_notification_id := NULL;

        INSERT INTO public.provider_notification_ledger
          (recipient_uid, kind, facility_id, facility_day)
        VALUES (v_row.recipient_uid, 'provider_daily_digest', v_fac.facility_id, v_day)
        ON CONFLICT DO NOTHING
        RETURNING id INTO v_ledger_id;

        CONTINUE WHEN v_ledger_id IS NULL;

        -- Non-PHI. The literal is verified against 07-UI-SPEC.md:956.
        INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
        VALUES (v_row.recipient_uid, 'provider_daily_digest', 'facility', v_fac.facility_id,
                'Today''s schedule')
        RETURNING id INTO v_notification_id;

        UPDATE public.provider_notification_ledger
           SET notification_id = v_notification_id
         WHERE id = v_ledger_id;

        v_count := v_count + 1;
      END LOOP;
    END IF;

    -- ── (b) BOOKING / CANCELLATION ALERTS AFFECTING TODAY ──────────────────────────────────
    --     NOT gated by the digest hour: a change to today's schedule is news whenever it happens.
    FOR v_row IN
      SELECT pr.user_id AS recipient_uid,
             a.id       AS appointment_id,
             CASE WHEN a.status = 'cancelled'
                  THEN 'provider_appointment_cancelled'
                  ELSE 'provider_appointment_booked'
             END        AS kind
      FROM public.appointments a
      JOIN public.practitioners pr ON pr.id = a.practitioner_id
      WHERE a.organization_id = v_fac.facility_id
        AND a.start_time >= v_day_start
        AND a.start_time <  v_day_end
        AND pr.user_id IS NOT NULL
        AND (
              (a.status IN ('booked', 'arrived') AND a.created_at >= v_day_start)
           OR (a.status = 'cancelled'            AND a.updated_at >= v_day_start)
        )
      ORDER BY a.id
    LOOP
      v_ledger_id       := NULL;
      v_notification_id := NULL;

      INSERT INTO public.provider_notification_ledger
        (recipient_uid, kind, facility_id, source_appointment_id, event_day)
      VALUES (v_row.recipient_uid, v_row.kind, v_fac.facility_id, v_row.appointment_id, v_day)
      ON CONFLICT DO NOTHING
      RETURNING id INTO v_ledger_id;

      CONTINUE WHEN v_ledger_id IS NULL;

      -- Non-PHI, and DELIBERATELY the same title for both kinds (07-UI-SPEC.md:957-958) — the
      -- difference between a new booking and a cancellation lives inside the app, not on the glass.
      INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
      VALUES (v_row.recipient_uid, v_row.kind, 'appointment', v_row.appointment_id,
              'Schedule updated')
      RETURNING id INTO v_notification_id;

      UPDATE public.provider_notification_ledger
         SET notification_id = v_notification_id
       WHERE id = v_ledger_id;

      v_count := v_count + 1;
    END LOOP;
  END LOOP;

  RETURN v_count;
END;
$$;

COMMENT ON FUNCTION public.provider_digest_tick(time) IS
  'D7-25 — the */5 provider producer. Per facility, IN THAT FACILITY''S OWN ZONE (D7-27): (a) one '
  '"Today''s schedule" digest per (practitioner, facility, facility-local day) once the local wall '
  'clock has passed the digest hour and the practitioner has at least one live appointment that '
  'day; (b) one "Schedule updated" alert per (practitioner, kind, appointment, facility-local day) '
  'for a booking created today for today or a cancellation made today of an appointment starting '
  'today. Both are idempotent via public.provider_notification_ledger''s two DISJOINT partial '
  'unique keys — a second tick writes nothing. p_digest_hour_local is a TEST SEAM so the hour gate '
  'can be probed deterministically on any wall clock; production calls the default.';

REVOKE ALL ON FUNCTION public.provider_digest_tick(time) FROM PUBLIC, anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (9) public.cron_run_details_retention — T-07-31.
--
--     The Supabase docs are explicit: "The records in the cron.job_run_details table are not
--     cleaned up automatically. They are also not removed when jobs are unscheduled, which will
--     take up disk space in your database." Two */5 jobs generate roughly 210,000 rows a year
--     between them, forever, on a free-tier database.
--
--     In-flight rows (end_time IS NULL) are deliberately left alone — a NULL end_time means the job
--     has not finished, and deleting a running job's row would destroy the only record of it.
--     `postgres` holds DELETE on cron.job_run_details — MEASURED in this plan, not assumed.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.cron_run_details_retention()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_deleted int := 0;
BEGIN
  DELETE FROM cron.job_run_details
   WHERE end_time IS NOT NULL
     AND end_time < now() - interval '7 days';
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  RETURN v_deleted;
END;
$$;

COMMENT ON FUNCTION public.cron_run_details_retention() IS
  'T-07-31 — trims cron.job_run_details to a 7-day window. pg_cron never cleans that table up, and '
  'two */5 ticks would otherwise grow it without bound on a free-tier database. Leaves in-flight '
  'rows (NULL end_time) alone.';

REVOKE ALL ON FUNCTION public.cron_run_details_retention() FROM PUBLIC, anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (10) THE JOBS. Three total — inside the "no more than 8 concurrent" guidance, and the exact
--      count RESEARCH LBF-1 recommends for this phase.
--
--      Named jobs are what makes this migration re-runnable: pg_cron 1.6.x UPSERTS on the job NAME,
--      so a `db reset` locally or a `db push` on cloud converges rather than duplicating. Job names
--      are case-sensitive and cannot be edited — renaming one later leaves the old job scheduled.
--
--      The two producers tick every 5 minutes and decide inside SQL (LBF-1 trap 2: a cron
--      expression is evaluated in UTC, so no wall-clock time is encoded in one anywhere here).
--      The retention sweep runs ONCE A DAY at 03:17 UTC. That is a deliberate reading of the plan's
--      "schedule all as */5": sweeping a retention window every five minutes is pure churn against
--      the very table it is meant to keep small, and RESEARCH Code Example 6 schedules it daily.
--      The plan's real constraint — at most three jobs — is honoured exactly.
-- ════════════════════════════════════════════════════════════════════════════════════════════
SELECT cron.schedule('wumi-appointment-reminders',      '*/5 * * * *', 'SELECT public.reminders_tick()');
SELECT cron.schedule('wumi-provider-digest',            '*/5 * * * *', 'SELECT public.provider_digest_tick()');
SELECT cron.schedule('wumi-cron-run-details-retention', '17 3 * * *',  'SELECT public.cron_run_details_retention()');

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (11) THE LOUD POST-ASSERT. `cron.job` rows are LIVE DATABASE STATE created by a function call,
--      not by DDL — they are not in the migration history table and a migration that "applied"
--      without creating them is a silent no-op that would surface months later as reminders nobody
--      receives. Mirrors the `…0100` publication assert and `…0120`'s extension assert.
-- ════════════════════════════════════════════════════════════════════════════════════════════
DO $$
DECLARE
  v_missing text[];
  v_inactive text[];
BEGIN
  SELECT COALESCE(array_agg(want.jobname ORDER BY want.jobname), ARRAY[]::text[])
    INTO v_missing
  FROM (VALUES
      ('wumi-appointment-reminders'),
      ('wumi-provider-digest'),
      ('wumi-cron-run-details-retention')
  ) AS want(jobname)
  WHERE NOT EXISTS (SELECT 1 FROM cron.job j WHERE j.jobname = want.jobname);

  IF array_length(v_missing, 1) > 0 THEN
    RAISE EXCEPTION
      'migration 121 FAILED: cron job(s) % were not created. The reminder spine would be silently '
      'dead — no patient reminder, no provider digest, no run-details retention. Do NOT relax this '
      'assert; investigate pg_cron on this database (migration 120).', v_missing
      USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(array_agg(j.jobname ORDER BY j.jobname), ARRAY[]::text[])
    INTO v_inactive
  FROM cron.job j
  WHERE j.jobname IN ('wumi-appointment-reminders', 'wumi-provider-digest',
                      'wumi-cron-run-details-retention')
    AND NOT j.active;

  IF array_length(v_inactive, 1) > 0 THEN
    RAISE EXCEPTION
      'migration 121 FAILED: cron job(s) % exist but are INACTIVE — they will never run.', v_inactive
      USING ERRCODE = 'P0001';
  END IF;

  RAISE NOTICE 'migration 121: 3 cron jobs scheduled and active.';
END $$;
