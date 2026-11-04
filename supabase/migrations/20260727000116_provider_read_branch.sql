-- Migration 116 (Phase 7, Plan 07-08) — THE PROVIDER READ PATH (D7-33 / APPT-01):
-- authz.provider_sees_appointment + a re-emitted p_appointments_select carrying a THIRD branch
-- + public.appointments in supabase_realtime + the two AUDITED read RPCs.
--
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- READ THIS BEFORE YOU BELIEVE THE POLICY AUDITS ANYTHING. IT DOES NOT.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- There are now TWO provider read paths onto public.appointments, and they have DIFFERENT properties:
--
--   (A) THE POLICY BRANCH (added below) — a scoped, UNAUDITED read. It exists because Postgres
--       Changes evaluates the TABLE's RLS PER SUBSCRIBER: a realtime subscription cannot route
--       through an RPC, and `wumi.bypass_audit_lock` is transaction-local so it is never set on a
--       replication connection. Without this branch the provider's today-view receives NOTHING.
--       D7-33 says realtime is TODAY-ONLY, but a SELECT policy cannot be cheaply time-scoped without
--       breaking every future-date read, so the honest split is: the POLICY grants the
--       practitioner/facility-scoped read, and the CLIENT subscribes with a today filter.
--       => A read that arrives through this branch writes NO audit row. Do not read the policy and
--          conclude otherwise. (RESEARCH LBF-8 required this sentence to be written here.)
--
--   (B) THE AUDITED RPCs (added below) — api_get_provider_schedule / api_get_appointment_detail, on
--       the …0069 bracket: gate -> re-check authority INSIDE -> write exactly ONE authz.audit_log
--       READ row -> bypass -> project -> re-close. This is the path every UI surface must call. The
--       detail OPEN in particular is an audited event (D4-10's purpose-carrying READ family).
--
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- WHY A SCOPED BRANCH ON THE BASE TABLE AND NOT A MASKED PROJECTION (the M-016 / D6-39 question)
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- Phase 6 deliberately did NOT add a pharmacy branch to public.medication_requests; it built the
-- masked public.pharmacy_inbox_feed instead (…0099/…0100), because RLS is ROW-level and a base-table
-- branch would have handed any pharmacist the DRUG NAME pre-claim with one PostgREST call. The same
-- question has to be asked here, and answering it "RESEARCH said no projection is needed" is not
-- answering it — RESEARCH reasoned about …0037's ELEVEN columns, and …0112 has since added NINE more.
-- So the LIVE column list was enumerated from pg_attribute (2026-07-28, 20 columns) and each one was
-- checked against the actor set this branch admits:
--
--   id · patient_id · organization_id · practitioner_id · status · start_time · end_time ·
--   created_at · updated_at · is_overbook · timezone · previous_appointment_id · booked_by_uid ·
--   desired_date · start_time_local · end_time_local
--        -> operational scheduling facts. Every one of them is something the practitioner running the
--           clinic, or the staff member booking into it, must see to do the job. patient_id is an
--           opaque uuid: public.patients' own SELECT policy is self-or-bypass (measured), so it does
--           NOT resolve to a name through this branch — identity still costs an audited RPC.
--   description
--        -> …0037:43-46 states IN SOURCE that this is "a short appointment purpose label — NOT a
--           clinical narrative", and D2-17's encryption scope deliberately excludes it.
--   overbook_reason
--        -> a staff-authored justification whose entire purpose is staff accountability (D7-05, and
--           07-14 captures it with a CODED PICKER, not a free-text box). Its audience IS this one.
--
-- TWO residual columns are named here rather than waved past, because they are the ones that could
-- turn this branch into a PHI leak later. Neither is one today — MEASURED: 0 non-NULL rows for both,
-- and a repo-wide grep finds no writer of either:
--   fhir_extensions     — free-form jsonb with NO writer anywhere in supabase/migrations/.
--   cancellation_reason — the ONLY writer in the whole phase is 07-06, which sets the server-side
--                         literal 'rescheduled'.
-- FORWARD CONSTRAINT (binding on 07-06 and on every later writer): neither column may be given a
-- client-supplied free-text value. The moment a patient or a clinician can type a clinical reason
-- into either, this table is carrying a narrative and the D6-39 masked-projection answer becomes the
-- right one for the provider read. Widening either without re-scoping this branch is a regression.
--
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- THE AUTHORITY SHAPE, AND WHAT IT DELIBERATELY DOES NOT CALL
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- D7-07 locks provider-side appointment authority as SHIPPED in …0037: `appointment.write` (doctor,
-- nurse, clinic_admin, hospital_admin) PLUS any active facility member — the D2-11 receptionist seam.
-- 07-05 and 07-06 gate their STAFF-PATH on exactly that pair, so this read branch mirrors the write
-- authority rather than inventing a second, divergent one.
--
-- It does NOT call authz.has_facility_access, and that is structural, not stylistic. That helper
-- returns TRUE FOR ANY MEMBERSHIP when its argument is NULL (…0008:140-146) — the widening RESEARCH
-- LBF-5 found live on this very table. appointment_write_boundary_test.sql (19) asserts, as an
-- invariant, that NO policy on public.appointments reaches that helper; routing this branch through
-- it would have left that row green while quietly making the claim false. Instead:
--   * p_organization_id IS NULL returns false BEFORE any lookup, and
--   * the membership test is written inline as `fm.facility_id = p_organization_id`,
-- so the NULL-argument widening does not exist in this predicate rather than being guarded against.
-- (RESEARCH Code Example 5 specifies exactly this, with the comment `-- NOT has_facility_access`.)
--
-- CONSEQUENCE, STATED SO IT IS A DECISION AND NOT AN ACCIDENT: the inline form also drops
-- has_facility_access's OTHER limb, `fm.facility_id IS NULL` ("a global membership grants access to
-- any facility" — how super_admin works). A super_admin therefore reads NO appointments through this
-- branch. That is CONSISTENT with every other clinical table in the repo, all of which are
-- self-or-bypass with no admin branch (measured across patients / encounters / observations /
-- diagnostic_reports / medication_requests / provenance / service_requests / consents), so it opens
-- no gap — it declines to open a new one. It is also what keeps DF-105 (below) out of this table.
--
-- ── DF-105: the escalation this branch sits DOWNSTREAM of, surfaced rather than buried ─────────────
-- public.facility_memberships GRANTs INSERT to `authenticated` and its WITH CHECK is
-- has_permission('staff.manage', facility_id). Passing facility_id = NULL turns that into a GLOBAL
-- permission check, which resolves the caller's role from ANY membership — so it PASSES. Measured
-- behaviourally on this stack (2026-07-28): a clinic_admin inserted (self, NULL, 'clinic_admin') as
-- `authenticated`, after which has_facility_access(<the diagnostic lab>) flipped f -> t AND
-- has_permission('appointment.write', <the lab>) flipped f -> t. That is a live, pre-existing,
-- repo-wide privilege escalation on Phase-1 surface — it already grants BOOKING authority everywhere,
-- so it is not created here. Branch 3 below is immune (a NULL facility_id never equals a non-NULL
-- org), but Branch 2 rides has_permission and therefore inherits it. Registered as DF-105, targeted
-- at the Phase-9 write-boundary pass alongside DF-102 / DF-104. NOT fixed here: constraining
-- facility_memberships' write policies is another phase's shipped surface and needs its own
-- regression pass over the Phase-1..6 pgTAP (implementer Rule 4 / M-011).
--
-- Depends on: …0008 (is_active / has_permission / current_role_at), …0018 (authz.audit_log),
-- …0025 (is_patient_self), …0029 (public.practitioners), …0037 (public.appointments), …0047 (the
-- LIVE p_appointments_select being re-emitted — NEVER edited; append-only), …0069 (the audited-read
-- bracket), …0100 (the DROP-then-ADD publication guard + loud post-assert), …0112 (organization_id
-- NOT NULL + the RPC-only write boundary), …0113 (authz.facility_day_start).
-- Portable standard SQL (D-02): idempotent (CREATE OR REPLACE / DROP … IF EXISTS / guarded ALTER
-- PUBLICATION); no secrets; no local-only setting. The ALTER PUBLICATION is PER-DATABASE — the
-- post-assert below is what re-proves it on wumi-health-dev at the phase-close cloud pass.


-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) authz.provider_sees_appointment — THE boundary predicate.
--
--     plpgsql, and NEVER declared with the plain-SQL procedural language: the planner INLINES a
--     plain-SQL function, which strips the DEFINER context, so the helper re-enters RLS in the
--     caller's context and the policy recurses into itself (ENGINEERING.md "What NOT to Use"; the …0076 /
--     …0100 helpers carry the same note). The forbidden two-word declaration is deliberately NOT
--     written out anywhere in this file: a gate whose needle can match its own documentation reports
--     a FALSE RED, which is exactly what happened to 07-04's grep gate (incident M-025).
--
--     SECURITY DEFINER because it reads public.practitioners and public.facility_memberships, whose
--     own policies would otherwise be evaluated as the caller inside a policy evaluation.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.provider_sees_appointment(
  p_practitioner_id uuid,
  p_organization_id uuid
)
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

  -- Two structural refusals, before any lookup.
  --   * anon has no uid.
  --   * a NULL org is the …0008 widening; it is refused here rather than passed onward. It is also
  --     unreachable from the policy (…0112 made organization_id NOT NULL) — two independent walls.
  IF v_uid IS NULL OR p_organization_id IS NULL THEN
    RETURN false;
  END IF;

  -- The suspended-provider gate (…0069's note): a suspended user KEEPS their facility_memberships
  -- row, so a membership/permission test alone would still admit them. is_active is the real gate.
  -- The policy checks this too; the RPCs call this helper directly, so it must self-gate.
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RETURN false;
  END IF;

  -- BRANCH 1 — the caller IS the appointment's practitioner. NULL-guarded: a row with no
  -- practitioner (proposed / waitlist) must not match a caller who is not a practitioner at all.
  IF p_practitioner_id IS NOT NULL AND EXISTS (
       SELECT 1
       FROM   public.practitioners pr
       WHERE  pr.id      = p_practitioner_id
         AND  pr.user_id = v_uid
     ) THEN
    RETURN true;
  END IF;

  -- BRANCH 2 — D7-07: an `appointment.write` holder AT THIS FACILITY (doctor / nurse / clinic_admin
  -- / hospital_admin per …0037's role seed). Scoped: has_permission resolves no role for a caller
  -- with no membership at p_organization_id, so a hospital_admin who holds the permission at their
  -- OWN facility is refused here for another facility's appointments.
  IF (SELECT authz.has_permission('appointment.write', p_organization_id)) THEN
    RETURN true;
  END IF;

  -- BRANCH 3 — D7-07 / D2-11: any active member of THIS facility (the receptionist seam). Inline on
  -- purpose (see the header): `= p_organization_id` matches neither a NULL argument nor a NULL
  -- membership row, so neither limb of the …0008 widening is reachable from here.
  RETURN EXISTS (
    SELECT 1
    FROM   public.facility_memberships fm
    WHERE  fm.user_id     = v_uid
      AND  fm.facility_id = p_organization_id
  );
END;
$$;

COMMENT ON FUNCTION authz.provider_sees_appointment(uuid, uuid) IS
  'D7-33/D7-07 boundary predicate for the provider read of public.appointments: TRUE for the row''s '
  'own practitioner, for an appointment.write holder at the row''s facility, or for an active member '
  'of that facility. Refuses a NULL org outright and never calls has_facility_access (…0008''s '
  'NULL-widening). Gates the third branch of p_appointments_select AND is re-checked inside '
  'api_get_provider_schedule / api_get_appointment_detail.';

REVOKE ALL ON FUNCTION authz.provider_sees_appointment(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.provider_sees_appointment(uuid, uuid) TO authenticated;


-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) p_appointments_select — RE-EMITTED with a THIRD branch.
--
--     The first two branches are …0047:199-209 VERBATIM (that file is append-only and is never
--     edited). Only the third line is new. The outer is_active AND still gates every branch, so a
--     suspended facility member is refused by the policy as well as by the helper.
--
--     WRITES ARE UNAFFECTED. …0112 REVOKEd INSERT/UPDATE/DELETE from anon+authenticated and dropped
--     all three write policies, so there is no client DML for a widened SELECT to make reachable —
--     an UPDATE … WHERE cannot read its target through this policy because it cannot run at all
--     (42501 fires before RLS is consulted). That is the Phase-6 lesson (a SELECT policy is
--     load-bearing for WRITES) discharged by measurement rather than by assumption; the grant list is
--     re-asserted by appointment_write_boundary_test.sql (1) and behaviourally by (11)/(13)/(15).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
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
    )
  );


-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) Realtime enablement (D7-33).
--
--     The guard is an explicit DROP-then-ADD, not `IF NOT EXISTS … ADD` (the …0076 labs form): a bare
--     ADD against an already-present table silently fails to re-scope it, so a re-run could leave a
--     stale definition in place. DROP+ADD converges on the intended state (…0100's improvement).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'appointments'
  ) THEN
    ALTER PUBLICATION supabase_realtime DROP TABLE public.appointments;
  END IF;
  ALTER PUBLICATION supabase_realtime ADD TABLE public.appointments;
END $$;

-- Fail the migration LOUDLY if the publication did not take. The boundary is only real if realtime
-- can actually deliver it, and publications are PER-DATABASE — so this post-assert is also the
-- cloud-pass proof when …0116 runs against wumi-health-dev at the phase gate.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'appointments'
  ) THEN
    RAISE EXCEPTION 'public.appointments is not in supabase_realtime after ALTER PUBLICATION';
  END IF;

  -- The branch is only as narrow as the helper it calls. If a future edit re-emits the policy
  -- without it, realtime silently delivers nothing (or, worse, the policy is widened some other
  -- way) — so pin the shape here, where a `db reset` runs it.
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'appointments'
      AND policyname = 'p_appointments_select'
      AND qual LIKE '%provider_sees_appointment%'
  ) THEN
    RAISE EXCEPTION 'p_appointments_select does not carry the provider_sees_appointment branch';
  END IF;
END $$;


-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (4) public.api_get_provider_schedule — THE AUDITED provider read (path B of the header).
--
--     The …0069 bracket, in order: gate -> re-check authority INSIDE (the RPC is DEFINER and bypasses
--     RLS, so the policy is not the gate here) -> write EXACTLY ONE authz.audit_log READ row -> open
--     the txn-local bypass -> project -> re-close -> REVOKE/GRANT footer.
--
--     WHY THE AUDIT ROW IS SHAPED DIFFERENTLY FROM api_get_appointment_detail'S. The house detail-read
--     idiom (…0101:106-115) files the READ against table_name='patients' with row_pk = the patient, so
--     it surfaces in THAT patient's access history (D4-10). A day schedule spans many patients and the
--     contract is EXACTLY ONE row per call, so a per-patient row is not available: this one is filed
--     against 'appointments' with row_pk = NULL and the full scope + result count in new_data. Stated
--     plainly so nobody later reads a patient's access history and concludes their schedule row was
--     never viewed — the per-patient audited events are the DETAIL open below and the …0069 encounter
--     open, which is what recording ACTUALLY reading the record looks like.
--
--     RANGE BOUND. p_from/p_to default to the FACILITY's local day (D7-27, authz.facility_day_start —
--     never the server's UTC day, the …0072 defect). The span is capped: this is a DEFINER read of a
--     clinical table, and an uncapped caller-supplied range is an unbounded query over every
--     appointment that facility has ever had.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_provider_schedule(
  p_practitioner_id uuid,
  p_organization_id uuid,
  p_from            timestamptz DEFAULT NULL,
  p_to              timestamptz DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid         uuid;
  v_from        timestamptz;
  v_to          timestamptz;
  v_correlation uuid;
  v_rows        jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Both scoping arguments are REQUIRED. A NULL org would be refused by the predicate anyway; a typed
  -- refusal is what stops a caller reading that denial as "this doctor has no appointments".
  IF p_practitioner_id IS NULL OR p_organization_id IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  -- Authority re-checked INSIDE (belt-and-suspenders — the SELECT policy re-checks the same, but this
  -- function is SECURITY DEFINER and therefore bypasses it entirely). is_active is inside the helper.
  IF NOT (SELECT authz.provider_sees_appointment(p_practitioner_id, p_organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- D7-27: "today" is the FACILITY's local day, resolved through its own IANA zone.
  v_from := COALESCE(p_from, (SELECT authz.facility_day_start(p_organization_id)));
  v_to   := COALESCE(p_to,   v_from + interval '1 day');

  IF v_to <= v_from THEN
    RAISE EXCEPTION 'invalid_range' USING ERRCODE = 'P0001';
  END IF;
  IF v_to - v_from > interval '62 days' THEN
    RAISE EXCEPTION 'range_too_large' USING ERRCODE = 'P0001';
  END IF;

  v_correlation := gen_random_uuid();

  -- EXACTLY ONE audited READ row, written BEFORE the projection bypass (the …0027 order), so the row
  -- exists regardless of what the projection returns. Every DENY above raises before reaching it, so
  -- a refused call writes NOTHING — the count is the discriminator the pgTAP asserts.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(p_organization_id)),
    'appointments',
    NULL,
    'READ',
    jsonb_build_object(
      'op',              'provider_schedule',
      'correlation_id',  v_correlation::text,
      'practitioner_id', p_practitioner_id::text,
      'organization_id', p_organization_id::text,
      'from',            v_from,
      'to',              v_to
    )
  );

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  -- The projection is an EXPLICIT column allow-list, never to_jsonb(a). public.appointments is an
  -- append-only column surface (…0112 added nine); an implicit projection would auto-publish the next
  -- one to every scoped provider without anyone re-asking the M-016 question about it.
  SELECT COALESCE(jsonb_agg(e ORDER BY e->>'start_time'), '[]'::jsonb)
  INTO v_rows
  FROM (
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
             'previous_appointment_id', a.previous_appointment_id
           ) AS e
    FROM public.appointments a
    WHERE a.practitioner_id = p_practitioner_id
      AND a.organization_id = p_organization_id
      AND a.start_time     >= v_from
      AND a.start_time      < v_to
  ) s;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN jsonb_build_object(
    'practitioner_id', p_practitioner_id,
    'organization_id', p_organization_id,
    'timezone',        (SELECT authz.facility_zone(p_organization_id)),
    'from',            v_from,
    'to',              v_to,
    'correlation_id',  v_correlation,
    'appointments',    v_rows
  );
END;
$$;

COMMENT ON FUNCTION public.api_get_provider_schedule(uuid, uuid, timestamptz, timestamptz) IS
  'D7-33/D7-30: the AUDITED provider day/range schedule read. Defaults to the FACILITY-local day '
  '(D7-27). Writes exactly one authz.audit_log READ row per successful call; DENY paths raise before '
  'it. Rows with no start_time (waitlist / proposed — DF-99/DF-100) are outside a timed schedule and '
  'are not returned.';

REVOKE ALL ON FUNCTION public.api_get_provider_schedule(uuid, uuid, timestamptz, timestamptz)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_provider_schedule(uuid, uuid, timestamptz, timestamptz)
  TO authenticated;


-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (5) public.api_get_appointment_detail — the AUDITED detail open.
--
--     THE IDOR SHAPE THIS AVOIDS. p_id is caller-supplied, so the authority MUST be evaluated against
--     the FETCHED ROW's own practitioner_id / organization_id — never against caller-supplied scoping
--     parameters, which is the classic "authenticated but not authorized" hole (change the id, replay).
--
--     UNIFORM REFUSAL. An absent row and an unauthorized row both raise `not_authorized`. Splitting
--     them would turn this into an existence oracle for appointment ids; the id is only ever obtained
--     from a read the caller was already authorized to make, so the distinction buys nothing.
--
--     The patient branch is included deliberately: the patient can already SELECT their own row
--     directly, so it widens nothing — and routing their detail open through here makes it AUDITED,
--     which the direct read is not.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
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

  -- Resolve the ROW first (this runs as the table owner, so RLS is not in play) — the authority below
  -- is then evaluated against the row's OWN scope, not against anything the caller supplied.
  SELECT a.patient_id, a.practitioner_id, a.organization_id
  INTO   v_patient_id, v_practitioner, v_org
  FROM   public.appointments a
  WHERE  a.id = p_id;

  IF v_patient_id IS NULL
     OR NOT (SELECT authz.is_active(v_uid))
     OR NOT (
          (SELECT authz.is_patient_self(v_patient_id))
          OR (SELECT authz.provider_sees_appointment(v_practitioner, v_org))
        ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_correlation := gen_random_uuid();

  -- EXACTLY ONE audited READ row, filed against the PATIENT (the …0101 detail-read idiom) so it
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

  -- Explicit allow-list, for the same reason as (4). cancellation_reason IS carried here (the detail
  -- view is where a cancelled appointment explains itself) and fhir_extensions is NOT — see the
  -- header's forward constraint on both columns.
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
  'D7-33: the AUDITED appointment detail open. Authority is evaluated against the FETCHED ROW''s own '
  'practitioner/organization (never caller-supplied scope), for the patient themselves or a provider '
  'the authz.provider_sees_appointment predicate admits. Absent and unauthorized both raise '
  'not_authorized — no existence oracle. Writes exactly one authz.audit_log READ row, filed against '
  'the patient so it appears in their access history.';

REVOKE ALL ON FUNCTION public.api_get_appointment_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_appointment_detail(uuid) TO authenticated;
