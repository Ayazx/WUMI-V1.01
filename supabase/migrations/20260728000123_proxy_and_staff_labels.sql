-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 123 (Phase 7, plan 07-17) — THE FOUNDER-DIRECTED GAP CLOSURE (decisions 2026-07-28).
--
--   (1) authz.is_patient_proxy           — the ONE "this caller holds an ACTIVE relationship to
--                                          this patient" predicate.
--   (2) authz.patient_notice_recipient   — WHO a patient's server-side notice actually reaches.
--   (3) p_appointments_select            — re-emitted carrying a FOURTH, proxy branch.
--   (4) public.api_get_appointment_detail — re-emitted so the proxy's AUDITED open works too.
--   (5) public.reminders_tick            — re-emitted to resolve its recipient through (2).
--   (6) public.api_get_appointment_patient_labels
--                                        — DF-114: the AUDITED patient-name read for providers.
--
-- ── THE GAP THIS CLOSES, MEASURED BEFORE IT WAS FIXED (DF-110) ──────────────────────────────
-- `api_book_appointment` has a D7-08 proxy branch, and `…0122` gave a guardian a way to LEARN a
-- dependent's `patients.id`, so "Booking for… my child" works end to end. What did NOT work is
-- everything after the booking:
--
--   * `p_appointments_select` (`…0116:214-221`) gates the patient limb on
--     `authz.is_patient_self(patient_id)` — strictly `patients.user_id = auth.uid()` (`…0025:42-46`).
--     A dependent has `user_id IS NULL`, so the appointment the parent just booked was in NO list
--     the parent could read: not the app's, not a PostgREST call's, not a realtime subscriber's.
--   * `reminders_tick` (`…0121:443-457`) resolved the recipient as `patients.user_id` and skipped
--     the row entirely when it was NULL, so the same appointment produced NO reminder at any lead.
--
-- The result was an affordance that reads as built and is structurally incapable of delivering
-- anything (M-045's shape): the parent books, and then nobody — parent or child — can see or is
-- told about it. `appointment_reminders_test` row (10) PINNED the reminder half as a deliberate
-- gap; that row now asserts the new behaviour instead of the absence.
--
-- ── WHY THIS IS SCOPED TO ACTIVE `patient_relationships` AND NOTHING ELSE ────────────────────
-- The obvious "reuse" would be `authz.has_patient_access(patient_id)` — `…0122` asks exactly that
-- for the "Booking for…" list. **It is the wrong predicate for a SELECT policy on this table**, and
-- the difference is the whole point of writing (1):
--
--   has_patient_access folds FOUR branches — self, an explicit `consents` grant, a live
--   break-glass grant, and the proxy relationship (`…0025:72-114`, plus the active-encounter
--   treatment branch `…0038` adds). Putting it in the policy would hand a DIRECT, UNAUDITED
--   base-table read of `public.appointments` to every consent grantee and every clinician holding
--   a live encounter grant — actor classes the founder's decision does not mention and which have
--   never held a direct read of this table. That is a far wider widening than the one asked for,
--   arriving by inheritance rather than by decision.
--
-- So (1) is EXACTLY branch (4) of that resolver, alone: an ACTIVE row in
-- `public.patient_relationships` for this caller. An `inactive` row grants nothing — the same
-- honesty rule `…0122`'s selector already follows (an inactive dependent is not listed, so access
-- is never advertised that the patient has not granted).
--
-- The anti-drift guarantee is BEHAVIOURAL, not a shared symbol, and deliberately so:
-- `authz.has_patient_access` is a multi-phase function that `…0038` CREATE-OR-REPLACEd to add the
-- encounter branch, so re-emitting it here to route through (1) would mean re-transcribing a
-- branch this plan has no business touching (M-024/M-049: never edit correctness-critical shipped
-- code as a by-product of something else). Instead `appointment_booking_test` asserts, on one
-- fixture, that (1) and branch (4) admit the SAME set — active TRUE/TRUE, inactive FALSE/FALSE,
-- stranger FALSE/FALSE — so a future edit that moves one and not the other turns a row RED.
--
-- ── THE M-016 / D6-39 QUESTION, ASKED RATHER THAN ASSUMED ───────────────────────────────────
-- RLS is ROW-level, not column security: a branch on the base table publishes ALL 20 of this
-- table's columns to the actor it admits. Phase 6 answered the same question with a masked
-- projection because a pharmacist had NO prior access to the drug name. Here the answer is
-- different, and it is different for a reason that can be stated:
--
--   the caller this branch admits is a guardian whom `authz.has_patient_access` ALREADY admits to
--   the dependent's WHOLE clinical record through `public.api_get_patient_record` (`…0027`) —
--   encounters, observations, reports, the lot. An appointment row (time, status, purpose label,
--   overbook flag and reason, two opaque uuids) is strictly NARROWER than a door already open. It
--   is the same argument `…0122:39-45` makes for returning the dependent's given name.
--
-- Two columns were named in `…0116:50-59` as the ones that could turn this table into a PHI
-- narrative later — `fhir_extensions` and `cancellation_reason`. That forward constraint binds
-- this branch too, identically: the moment either becomes client-supplied free text, the provider
-- branch AND this one both need re-scoping.
--
-- ── WHAT IS AUDITED, AND WHAT IS NOT. READ THIS BEFORE BELIEVING THE POLICY AUDITS ANYTHING ──
-- It does not. A SELECT policy cannot write a row, and `wumi.bypass_audit_lock` is transaction-
-- local so it is never set on a replication connection — the same split `…0116:6-24` had to write
-- down for the provider branch, restated here rather than inherited:
--
--   (A) THE POLICY BRANCH (3) — a scoped, UNAUDITED read. It has to exist: the patient list is a
--       direct `.select()` (`appointment_repository.dart:388`), and a realtime subscription
--       evaluates the TABLE's RLS per subscriber and cannot route through an RPC.
--   (B) THE AUDITED OPEN (4) — `api_get_appointment_detail` now admits the proxy, and files its
--       ONE `authz.audit_log` READ row against the DEPENDENT (`…0116:472`'s idiom). So a guardian
--       opening their child's appointment appears in THAT CHILD's own access history, naming the
--       guardian — which is what D4-10 means by recording a record access.
--
-- ── NO ACTOR GAINS ACCESS THEY DID NOT HOLD, STATED PER ACTOR CLASS ─────────────────────────
--   the patient themselves        — branch 1, unchanged.
--   a scoped provider             — branch 3 (`…0116`), unchanged.
--   an ACTIVE proxy               — GAINS the direct read of their dependent's appointment rows.
--                                   Already held the dependent's whole record via `…0027`.
--   an INACTIVE / former proxy    — GAINS NOTHING. `status = 'active'` is in the predicate and is
--                                   DENY-tested behaviourally, as the scoped role.
--   a consent grantee             — GAINS NOTHING (see the scoping argument above).
--   a break-glass holder          — GAINS NOTHING, same reason.
--   an unrelated patient / anon   — GAINS NOTHING.
--
-- ── WRITES ARE UNAFFECTED — RE-READ FROM THE CATALOG, NOT INHERITED (M-048) ─────────────────
-- A SELECT policy is load-bearing for WRITES (an `UPDATE … WHERE` must read its target). `…0112`
-- REVOKEd INSERT/UPDATE/DELETE from anon+authenticated and dropped all three write policies, so
-- 42501 fires before RLS is consulted. `appointment_booking_test` re-asserts that from
-- `information_schema.role_table_grants` and `pg_policies` AFTER this widening, and behaviourally
-- as the proxy — the claim is measured on the new read surface, not assumed to have survived.
--
-- ── THE REMINDER RECIPIENT: EXACTLY ONE, DERIVED SERVER-SIDE (T-07-10) ──────────────────────
-- (2) answers "who is told about this patient's appointment" with ONE uid or NULL — never a list,
-- never a client argument. `COALESCE`-shaped by construction: the patient's OWN account when they
-- have one, otherwise the ACTIVE proxy. So a dependent who later claims their own account does not
-- start receiving two reminders; the resolver simply stops choosing the proxy.
--
-- The dedup key `UNIQUE (appointment_id, lead_minutes)` is therefore UNCHANGED, and that bounds
-- what this migration fixes: with TWO active guardians the resolver picks the earliest-created
-- relationship deterministically and the second guardian is not notified. Fanning ONE appointment
-- out to MANY recipients needs `recipient_uid` in that key — the schema decision DF-110 defers to
-- the phase that owns notification routing. The gap this closes is "nobody is reminded at all";
-- the remaining limb is "only one guardian is", and it is registered rather than silently shipped.
--
-- Lead times come from the RESOLVED RECIPIENT's `reminder_preferences`, which is what that table
-- already says it is keyed by — "the ACCOUNT that receives the notification" (`…0121:184-186`) —
-- not from the dependent, who has no account and therefore no preferences.
--
-- Depends on: `…0008` (is_active / current_role_at), `…0018` (authz.audit_log), `…0024`
-- (patient_relationships + its (patient_id, proxy_user_id) index), `…0025` (is_patient_self /
-- has_patient_access), `…0037`/`…0112` (public.appointments + the RPC-only write boundary),
-- `…0047`/`…0116` (the LIVE p_appointments_select being re-emitted — `…0047` is append-only and is
-- never edited), `…0116` (provider_sees_appointment + the detail RPC being re-emitted), `…0121`
-- (reminder_preferences / appointment_reminders / reminders_tick).
-- Portable standard SQL (D-02): idempotent (CREATE OR REPLACE / DROP … IF EXISTS); no secrets; no
-- local-only settings; adds NO table, NO column, NO trigger, NO client GRANT beyond EXECUTE on the
-- two helpers below; no PHI in any returned or logged string.
-- ════════════════════════════════════════════════════════════════════════════════════════════


-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) authz.is_patient_proxy — does the CALLER hold an ACTIVE relationship to this patient?
--
--     plpgsql, and never the procedural language whose functions the planner INLINES: inlining
--     strips the DEFINER context, so the helper would re-enter RLS in the caller's context and a
--     policy calling it would recurse into itself. The forbidden declaration is described here
--     rather than spelled, because a file that contains a gate's own needle turns that gate
--     FALSE-RED (M-025's inverse limb, five times in this phase alone).
--
--     SECURITY DEFINER because `public.patient_relationships` has its own SELECT policy, which
--     would otherwise be evaluated inside a policy evaluation. STABLE because a policy calls it
--     once per row.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.is_patient_proxy(p_patient_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
BEGIN
  v_uid := (SELECT auth.uid());

  -- Two structural refusals before any lookup: anon has no uid, and a NULL patient must never
  -- match a row (`patient_id` is NOT NULL on this table, so a NULL argument can only come from a
  -- caller probing).
  IF v_uid IS NULL OR p_patient_id IS NULL THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM   public.patient_relationships r
    WHERE  r.patient_id    = p_patient_id
      AND  r.proxy_user_id = v_uid
      AND  r.status        = 'active'
  );
END;
$$;

COMMENT ON FUNCTION authz.is_patient_proxy(uuid) IS
  'D7-08 — TRUE when the calling user holds an ACTIVE public.patient_relationships row for this '
  'patient. Exactly branch (4) of authz.has_patient_access and NOTHING else: it deliberately does '
  'NOT admit consent grantees, break-glass holders or encounter-grant clinicians, because it gates '
  'a DIRECT base-table read of public.appointments and inheriting those branches would widen far '
  'past the decision that asked for it. An inactive/former relationship grants nothing.';

REVOKE ALL ON FUNCTION authz.is_patient_proxy(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.is_patient_proxy(uuid) TO authenticated;


-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) authz.patient_notice_recipient — the ONE account a patient's server notice reaches.
--
--     Returns ONE uid or NULL, never a set. The ordering is not decoration: with two active
--     guardians the answer must be the SAME on every tick, or a `*/5` job would alternate
--     recipients and the dedup ledger would silently keep whichever one won the first race.
--     `created_at` then `proxy_user_id` is total (the second is a PK-backed uuid), so the choice is
--     deterministic even for two relationships created in the same statement.
--
--     NOT gated on auth.uid(): this runs inside a cron-driven producer where there is no caller.
--     It is REVOKEd from every client role for exactly that reason — it answers a question about
--     someone else's account and no client has any business asking it.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.patient_notice_recipient(p_patient_id uuid)
RETURNS uuid
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
BEGIN
  IF p_patient_id IS NULL THEN
    RETURN NULL;
  END IF;

  -- The patient's OWN account wins whenever it exists. This is what makes "exactly one, never
  -- two" structural rather than conventional: a dependent who later claims an account simply
  -- stops resolving to the proxy.
  SELECT p.user_id INTO v_uid
  FROM   public.patients p
  WHERE  p.id = p_patient_id;

  IF v_uid IS NOT NULL THEN
    RETURN v_uid;
  END IF;

  SELECT r.proxy_user_id INTO v_uid
  FROM   public.patient_relationships r
  WHERE  r.patient_id = p_patient_id
    AND  r.status     = 'active'
  ORDER  BY r.created_at, r.proxy_user_id
  LIMIT  1;

  RETURN v_uid;
END;
$$;

COMMENT ON FUNCTION authz.patient_notice_recipient(uuid) IS
  'DF-110 / T-07-10 — the ONE auth.users id a server-side notice about this patient reaches: the '
  'patient''s own account when they have one, else the earliest-created ACTIVE proxy relationship, '
  'else NULL. Exactly one recipient by construction, so a dependent who later claims an account '
  'cannot start receiving two reminders. Derived server-side and never from a client argument. '
  'With two active guardians only the first is chosen — fanning one appointment out to several '
  'recipients needs recipient_uid in the appointment_reminders dedup key, which is DF-110''s '
  'remaining, registered limb. No client role may EXECUTE this.';

REVOKE ALL ON FUNCTION authz.patient_notice_recipient(uuid) FROM PUBLIC, anon, authenticated;


-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) p_appointments_select — RE-EMITTED with a FOURTH branch.
--
--     The first three lines are `…0116:214-221` VERBATIM. Only the last is new, and it is LAST on
--     purpose: `OR` is evaluated left to right, so the two common cases (the patient themselves,
--     the txn-local bypass) short-circuit before either DEFINER predicate runs, and the rarest
--     one — a proxy — is asked only when nothing else matched.
-- ════════════════════════════════════════════════════════════════════════════════════════════
DROP POLICY IF EXISTS p_appointments_select ON public.appointments;
CREATE POLICY p_appointments_select ON public.appointments
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
      OR (SELECT authz.provider_sees_appointment(practitioner_id, organization_id))
      OR (SELECT authz.is_patient_proxy(patient_id))
    )
  );

-- Fail the migration LOUDLY if the re-emission lost a branch. `…0116` pins the provider branch the
-- same way, and re-emitting a policy is exactly where a branch goes missing without anyone
-- noticing — the read simply returns nothing, which reads as "there is nothing to see".
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'appointments'
      AND policyname = 'p_appointments_select'
      AND qual LIKE '%provider_sees_appointment%'
      AND qual LIKE '%is_patient_proxy%'
      AND qual LIKE '%is_patient_self%'
  ) THEN
    RAISE EXCEPTION
      'migration 123 FAILED: p_appointments_select does not carry all of the self, provider and '
      'proxy branches after re-emission. A missing branch is a SILENT read outage, not an error.'
      USING ERRCODE = 'P0001';
  END IF;

  -- The `…0116` invariant, re-proved on the new definition: no policy on this table may reach
  -- authz.has_facility_access, whose NULL argument grants access to ANY membership (`…0008:140`).
  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'appointments'
      AND (COALESCE(qual, '') || ' ' || COALESCE(with_check, '')) LIKE '%has_facility_access%'
  ) THEN
    RAISE EXCEPTION
      'migration 123 FAILED: a policy on public.appointments now reaches authz.has_facility_access '
      '— the NULL-argument widening RESEARCH LBF-5 found. Do NOT relax this assert.'
      USING ERRCODE = 'P0001';
  END IF;
END $$;


-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (4) public.api_get_appointment_detail — RE-EMITTED so the proxy's open is AUDITED.
--
--     `…0116:431-535` VERBATIM except for ONE added limb in the authority test. Without it the
--     guardian could see the row in their list (branch (3) above) and be refused when they tapped
--     it — a screen that lists something it cannot open.
--
--     The audit row is unchanged and is filed against the DEPENDENT (`row_pk = v_patient_id`), so
--     the guardian's open lands in the CHILD's access history naming the guardian. That is the
--     audited half of this migration; the policy branch above is the unaudited one, and the header
--     says so rather than letting a reader infer otherwise.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_appointment_detail(p_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid           uuid;
  v_patient_id    uuid;
  v_practitioner  uuid;
  v_org           uuid;
  v_correlation   uuid;
  v_row           jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_id IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the ROW first (this runs as the table owner, so RLS is not in play) — the authority
  -- below is then evaluated against the row's OWN scope, not against anything the caller supplied.
  SELECT a.patient_id, a.practitioner_id, a.organization_id
  INTO   v_patient_id, v_practitioner, v_org
  FROM   public.appointments a
  WHERE  a.id = p_id;

  IF v_patient_id IS NULL
     OR NOT (SELECT authz.is_active(v_uid))
     OR NOT (
          (SELECT authz.is_patient_self(v_patient_id))
          OR (SELECT authz.provider_sees_appointment(v_practitioner, v_org))
          OR (SELECT authz.is_patient_proxy(v_patient_id))
        ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_correlation := gen_random_uuid();

  -- EXACTLY ONE audited READ row, filed against the PATIENT (the `…0101` detail-read idiom) so it
  -- surfaces in that patient's own access history. Written before the projection bypass.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(v_org)),
    'patients',
    v_patient_id,
    'READ',
    jsonb_build_object(
      'op',             'appointment_detail',
      'correlation_id', v_correlation::text,
      'appointment_id', p_id::text
    )
  );

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  -- Explicit allow-list. cancellation_reason IS carried here (the detail view is where a cancelled
  -- appointment explains itself) and fhir_extensions is NOT — see `…0116`'s forward constraint on
  -- both columns, which this migration inherits unchanged.
  SELECT jsonb_build_object(
           'id',                      a.id,
           'patient_id',              a.patient_id,
           'practitioner_id',         a.practitioner_id,
           'organization_id',         a.organization_id,
           'status',                  a.status,
           'start_time',              a.start_time,
           'end_time',                a.end_time,
           'start_time_local',        a.start_time_local,
           'end_time_local',          a.end_time_local,
           'timezone',                a.timezone,
           'description',             a.description,
           'is_overbook',             a.is_overbook,
           'overbook_reason',         a.overbook_reason,
           'cancellation_reason',     a.cancellation_reason,
           'previous_appointment_id', a.previous_appointment_id,
           'booked_by_uid',           a.booked_by_uid,
           'desired_date',            a.desired_date,
           'created_at',              a.created_at,
           'updated_at',              a.updated_at
         )
  INTO v_row
  FROM public.appointments a
  WHERE a.id = p_id;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN jsonb_build_object(
    'correlation_id', v_correlation,
    'appointment',    v_row
  );
END;
$$;

COMMENT ON FUNCTION public.api_get_appointment_detail(uuid) IS
  'D7-33 — the AUDITED appointment detail open. Authority is evaluated against the FETCHED ROW''s '
  'own patient/practitioner/organization (never caller-supplied scope): the patient themselves, a '
  'provider authz.provider_sees_appointment admits, or (…0123, D7-08) an ACTIVE proxy of the '
  'patient. Absent and unauthorized both raise not_authorized — no existence oracle. Writes '
  'exactly one authz.audit_log READ row, filed against the patient, so a guardian opening a '
  'dependent''s appointment appears in the DEPENDENT''s access history naming the guardian.';

REVOKE ALL ON FUNCTION public.api_get_appointment_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_appointment_detail(uuid) TO authenticated;


-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (5) public.reminders_tick — RE-EMITTED with the recipient resolved through (2).
--
--     `…0121:430-493` with two changes and no others: the `JOIN public.patients` (which existed
--     only to read `user_id`) becomes a LATERAL call to the resolver, and `pt.user_id IS NOT NULL`
--     becomes `recipient_uid IS NOT NULL`. Every timing predicate — due, never-past, the 6-hour
--     staleness cap — is byte-for-byte the same, because none of them was ever the problem.
--
--     The claim-then-notify loop is untouched: the ledger row is claimed FIRST and the
--     notification is written only for a claim that actually took a row, so a `*/5` re-run over
--     the same window still writes nothing. The dedup key is unchanged, which is what bounds this
--     fix to one recipient per (appointment, lead) — see the header.
--
--     Still pure instant arithmetic. A lead is subtracted from a `timestamptz`; no zone is
--     involved and none should be added (`…0121`'s "Whose clock?" section, limb (a)).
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
    SELECT a.id             AS appointment_id,
           rc.recipient_uid AS recipient_uid,
           l.lead_minutes   AS lead_minutes
    FROM public.appointments a
    -- ONE recipient, derived server-side: the patient's own account, else their ACTIVE proxy.
    -- A LATERAL scalar always yields a row, so an unreachable patient is filtered below rather
    -- than dropped by a join and mistaken for "not due".
    CROSS JOIN LATERAL (
      SELECT (SELECT authz.patient_notice_recipient(a.patient_id)) AS recipient_uid
    ) rc
    CROSS JOIN LATERAL unnest(
      COALESCE(
        -- The leads belong to the ACCOUNT that receives the notice (`…0121:184-186`), which for a
        -- dependent is the proxy's — the dependent has no account and therefore no preferences.
        (SELECT rp.lead_minutes
           FROM public.reminder_preferences rp
          WHERE rp.user_id = rc.recipient_uid),
        ARRAY[1440, 180]                        -- D7-23 defaults: 24 hours and 3 hours
      )
    ) AS l(lead_minutes)
    WHERE a.status = 'booked'
      AND rc.recipient_uid IS NOT NULL
      AND a.start_time IS NOT NULL
      -- DUE: the lead has been reached. Instant minus interval — no zone anywhere.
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

    -- Non-PHI, lock-screen-safe. The literal is verified against 07-UI-SPEC.md:955. It is the SAME
    -- title for a proxy: "Appointment reminder" names no patient, so a guardian's lock screen
    -- discloses nothing about which dependent it is about.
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
  'APPT-03 / D7-22 / DF-110 — the */5 patient reminder producer. For every `booked` appointment '
  'whose (start_time - lead) has been reached, is not yet past, and is at most 6 hours stale, '
  'claims one public.appointment_reminders row per (appointment, lead) and writes exactly one '
  'non-PHI public.notifications row titled "Appointment reminder". The recipient is '
  'authz.patient_notice_recipient — the patient''s own account, else their ACTIVE proxy — so a '
  'dependent booked under D7-08 is no longer silently unreminded, and exactly one recipient '
  'resolves even after that dependent claims an account. Leads come from the RECIPIENT''s '
  'reminder_preferences, defaulting to {1440, 180}. Idempotent by the ledger UNIQUE. Pure instant '
  'arithmetic: no timezone is involved and none should be added.';

REVOKE ALL ON FUNCTION public.reminders_tick() FROM PUBLIC, anon, authenticated;


-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (6) public.api_get_appointment_patient_labels — DF-114: WHOSE appointment is this row?
--
-- ── THE GAP, MEASURED BY 07-13 BEFORE IT WAS FIXED ──────────────────────────────────────────
-- 07-UI-SPEC's surfaces 10/11 specify schedule rows reading "time · PATIENT · status chip", and
-- the D7-19 no-show confirmation is written around "{Patient} will be recorded as not attending".
-- Neither was reachable: `api_get_provider_schedule` projects `patient_id` as an opaque uuid
-- (`…0116:369`), `p_patients_select` is self-or-bypass (`…0025:128`) so no client can resolve it,
-- and `api_get_appointment_labels` (`…0122:206-231`) carries practitioner + facility only — it has
-- no patient field at all. So a doctor scanning their day could not tell who was who.
--
-- ── WHY A SEPARATE FUNCTION RATHER THAN A PATIENT LIMB ON `…0122` ───────────────────────────
-- Because the two have DIFFERENT contracts, and merging them would have degraded both:
--   * `api_get_appointment_labels` is STABLE and writes NO audit row — deliberately, because the
--     four strings it returns are the same non-PHI directory labels `api_search_providers` hands
--     any signed-in user (`…0122:22-30`). A patient's NAME is not in that class, so this read is
--     AUDITED, which makes it VOLATILE. Folding it in would make every patient labelling their own
--     appointment rows write audit noise for a disclosure that never happened.
--   * `…0122` is callable BY PATIENTS. The plan's own warning: a patient must not gain a
--     patient-name field for someone else's appointment. Keeping them separate makes that
--     structural rather than a condition inside a shared projection — this function has NO
--     is_patient_self limb at all, so a patient asking about their OWN appointment gets {} too.
--
-- ── THE DISCLOSURE ARGUMENT, AND THE WIDTH IT INHERITS — STATED, NOT BURIED ─────────────────
-- The row set is `authz.provider_sees_appointment(practitioner_id, organization_id)` — the SAME
-- predicate that already admits the caller to the appointment ROW (`…0116`). It adds no row; it
-- adds ONE STRING to rows the caller can already read. But that predicate has three branches, and
-- the third (D7-07 / D2-11) admits ANY active member of the facility — a receptionist, and also a
-- pharmacist working at that clinic (`appointment_booking_test` (42) discloses exactly this). So:
--
--   * a receptionist CAN read the names of patients booked at their own facility. That is the
--     point — they book those appointments, and D7-07 locks facility membership as the booking
--     authority. Narrowing this read to `appointment.write` would leave the receptionist seam
--     working for WRITES and blind for READS, which is not a coherent boundary.
--   * it is bounded to that facility's own appointments, one call at a time, capped at 200 ids,
--     and EVERY call that discloses anything writes an audit row naming the actor and the patients.
--
-- If that width is ever judged too wide, `provider_sees_appointment` is the ONE place to change it
-- and both the row read and this label read move together — which is the reason for asking the
-- predicate rather than re-implementing a narrower copy here (M-006's one-gate rule).
--
-- Relative to what a clinician can ALREADY obtain, this is narrow rather than novel:
-- `api_get_clinician_worklist` (`…0064:139-152`) projects given_name, family_name, gender,
-- birth_date AND app_id for the patients on their day, under one audited READ row filed the same
-- way. This function returns ONE string — the display name — and nothing else. No app_id, no
-- gender, no birth date, no CNIC, nothing clinical.
--
-- VAULT: `authz.is_vault_blocked` covers encounter / diagnostic_report / medication_request /
-- observation (`…0055`) — `appointment` is not a vaultable resource type, so there is no vault
-- predicate to honour here. Checked rather than assumed, and recorded so a future reader does not
-- read its absence as an oversight.
--
-- ── THE AUDIT ROW: EXACTLY ONE PER DISCLOSURE, NONE PER REFUSAL ─────────────────────────────
-- Shaped like `api_get_clinician_worklist`'s (`…0064:118-131`): table_name='patients', row_pk NULL
-- (a batch spans many patients, so no single row_pk is available), purpose='administrative' — a
-- schedule is a daily-planning surface, not a per-patient treatment open. The per-patient audited
-- event remains `api_get_appointment_detail`, filed against that patient.
--
-- The authorized id set is resolved BEFORE the audit row is written, and a call that discloses
-- NOTHING writes NOTHING. That is deliberate and it is what makes the audit count a
-- DISCRIMINATOR: a cross-facility caller's refusal is distinguishable from an allow in the trail,
-- which it would not be if every call logged. `…0116:341` takes the same stance by raising before
-- its INSERT.
--
-- No bypass flag is set for the projection: this function is owned by `postgres`, which owns
-- `public.patients`, and no table in this schema uses FORCE ROW LEVEL SECURITY (measured
-- repo-wide) — so the owner does not meet its own policy. `…0122` reads `public.patients` the same
-- way, without a bypass; `…0064` sets one because it also reads encounters and service_requests
-- under `is_vault_blocked`.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_appointment_patient_labels(p_appointment_ids uuid[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid         uuid;
  v_correlation uuid;
  v_ids         uuid[];
  v_patients    uuid[];
  v_result      jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_appointment_ids IS NULL OR cardinality(p_appointment_ids) = 0 THEN
    RETURN '{}'::jsonb;
  END IF;

  -- RAISE rather than truncate, for the same reason as `…0122:199`: a silently short answer
  -- renders as "this appointment has no patient", which the caller cannot detect.
  IF cardinality(p_appointment_ids) > 200 THEN
    RAISE EXCEPTION 'too_many_ids' USING ERRCODE = 'P0001';
  END IF;

  -- WHICH ids may this caller actually label? Resolved FIRST, from public.appointments alone —
  -- no name is read yet — so the audit row below can record what was DISCLOSED rather than what
  -- was ASKED FOR, and a caller who is authorized for none of them writes no audit row at all.
  SELECT COALESCE(array_agg(a.id ORDER BY a.id), ARRAY[]::uuid[]),
         COALESCE(array_agg(DISTINCT a.patient_id), ARRAY[]::uuid[])
  INTO   v_ids, v_patients
  FROM   public.appointments a
  WHERE  a.id = ANY (p_appointment_ids)
    AND  (SELECT authz.provider_sees_appointment(a.practitioner_id, a.organization_id));

  -- An id the caller may not see is ABSENT from the result rather than present-with-nulls, which
  -- would be an existence oracle wearing a null's clothes (`…0122:166`). Nothing disclosed means
  -- nothing logged.
  IF cardinality(v_ids) = 0 THEN
    RETURN '{}'::jsonb;
  END IF;

  v_correlation := gen_random_uuid();

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'patients',
    NULL,
    'READ',
    jsonb_build_object(
      'op',              'appointment_patient_labels',
      'purpose',         'administrative',
      'correlation_id',  v_correlation::text,
      'appointment_ids', to_jsonb(v_ids),
      'patient_ids',     to_jsonb(v_patients),
      'count',           cardinality(v_ids)
    )
  );

  -- The MINIMUM that makes a schedule row usable: a display name and nothing else. NULL rather
  -- than a placeholder when both parts are blank (`…0122:78`) — a fabricated "Patient" returned
  -- here would be indistinguishable from a real name downstream (ENGINEERING.md §2.1).
  SELECT COALESCE(jsonb_object_agg(sub.id::text, sub.obj), '{}'::jsonb)
  INTO v_result
  FROM (
    SELECT a.id,
           jsonb_build_object(
             'patient_label',
             NULLIF(btrim(COALESCE(pt.given_name, '') || ' '
                          || COALESCE(pt.family_name, '')), '')
           ) AS obj
    FROM public.appointments a
    JOIN public.patients pt ON pt.id = a.patient_id
    WHERE a.id = ANY (v_ids)
  ) sub;

  RETURN COALESCE(v_result, '{}'::jsonb);
END;
$$;

COMMENT ON FUNCTION public.api_get_appointment_patient_labels(uuid[]) IS
  'DF-114 — the AUDITED patient DISPLAY NAME for appointments a provider can already see. Row set '
  'is authz.provider_sees_appointment (the row''s own practitioner or an active member of the '
  'row''s facility — the D7-07 receptionist seam), so it adds one string to rows the caller can '
  'already SELECT and no row at all. Has NO is_patient_self limb: a patient gets an empty object '
  'even for their OWN appointment, so a patient can never obtain a name through it. Returns the '
  'display name and NOTHING else — no app_id, gender, birth date or clinical field. Bounded at 200 '
  'ids (RAISEs rather than truncating). Writes EXACTLY ONE authz.audit_log READ row per call that '
  'discloses anything, filed table_name=patients / row_pk NULL / purpose=administrative (the …0064 '
  'worklist idiom) and naming the appointment and patient ids disclosed; a call that discloses '
  'nothing writes nothing, so the audit count discriminates an allow from a refusal.';

REVOKE ALL ON FUNCTION public.api_get_appointment_patient_labels(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_appointment_patient_labels(uuid[]) TO authenticated;
