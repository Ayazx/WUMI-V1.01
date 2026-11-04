-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 127 (Phase 7 · plan 07-16 close) — DF-112: an appointment can no longer be created
-- in a window that has ALREADY STARTED, and a passed window is no longer offered as free.
--
-- ── WHY ─────────────────────────────────────────────────────────────────────────────────────
-- REPRODUCED 2026-09-05 against the dev seed, inside a rolled-back transaction: with the grid
-- widened backwards so a past Friday window was genuinely published, the seeded patient called
-- `api_book_appointment` for `2026-09-04 09:00+05` — two days in the past — and the RPC answered
-- `"booked": true`, writing a `booked` row whose `start_time < now()`.
--
-- The cause is that NOTHING in the booking path consults the clock. The only temporal-looking
-- gate, `authz.is_bookable_window`, answers exactly one question — "is this window on the
-- published grid?" — and answered `true` for that past Friday, correctly, because it was.
--
-- The client already refuses to OFFER such a slot (`_HorizonView` in book_appointment_screen.dart
-- drops any slot whose start is not after `now`), and its own comment recorded the server gap.
-- But the client is not the authority: anything speaking to PostgREST could book yesterday.
--
-- ── WHY A NEW GATE, AND NOT A CLOCK INSIDE is_bookable_window ────────────────────────────────
-- `authz.is_bookable_window` is a NAMED, TESTED contract meaning "on the published grid", stated
-- in its own body comment and pinned by 15 assertions in `availability_test.sql` that ask it
-- about fixed calendar dates. Teaching it the clock would silently redefine what those 15
-- assertions mean, and would make a template question answer a temporal one. So the temporal
-- rule gets its own name instead, and the two compose at the call sites.
--
-- ── WHERE IT IS APPLIED, AND WHY THAT SET ───────────────────────────────────────────────────
-- The catalog — not the migration files — was asked which functions create an appointment:
--   `api_book_appointment`        INSERT
--   `api_reschedule_appointment`  INSERT + UPDATE   ← the sibling writer (M-006)
-- (`api_arrive_appointment`, `api_cancel_appointment`, `api_mark_noshow` and
-- `authz.close_appointment_on_encounter_finalize` only UPDATE a row that already exists; they
-- choose no window, so they are correctly out of scope.)
--
-- In BOTH writers the check sits with the inverted/zero-length window refusal — that is, BEFORE
-- the overbook branch, so it is UNCONDITIONAL. The D7-05 force-overbook is licensed to bypass
-- the ONE WINDOW RULE (capacity), and nothing more; it was never licensed to bypass time, and
-- leaving it exempt would leave the whole defect reachable through the one path built to skip
-- the gate (M-003 — test the bypass, not the mechanics of the allowed path). An overbook into
-- the past would also hand the reminder scheduler an alarm whose fire time has gone.
--
-- `api_get_available_slots` applies it too, so a passed window stops being offered as free. That
-- also reaches `authz.advisory_next_free`, which builds the slot-taken recovery card's
-- alternatives entirely from this RPC — so the recovery card can no longer suggest a time that
-- has already gone. The RPC's "MECHANIZED AGREEMENT" comment is updated in the same edit rather
-- than left asserting a property the code no longer has (M-042).
--
-- ── THE BOUNDARY IS THE CLIENT'S BOUNDARY, READ RATHER THAN RESTATED ─────────────────────────
-- The client keeps a slot only when `s.start.toUtc().isAfter(now.toUtc())` — i.e. it drops
-- `start <= now`. This gate is therefore `p_start <= now()`, NOT `< now()`, so the two layers
-- agree exactly on the instant a window stops being bookable instead of merely agreeing in
-- spirit (M-004 — a predicate you can state is not a predicate you read).
--
-- ── A NOTE FOR WHOEVER SEES THIS SUITE GO RED IN DECEMBER ────────────────────────────────────
-- `appointment_booking_test.sql` books at ~46 DELIBERATE absolute dates (specific weekdays, a
-- Christmas closed-override, DST boundaries, month ends) — they encode meaning and must not be
-- mechanically relativised. Once real time passes them, those rows will fail with the typed
-- `in_the_past` detail. That failure is correct and self-explaining: move the affected fixture
-- dates forward. Section (l) below adds a guard row that says so before the rest goes red.
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- ── THE TEMPORAL GATE ───────────────────────────────────────────────────────────────────────
-- One definition, three call sites. STABLE (not IMMUTABLE): it reads the transaction clock.
CREATE OR REPLACE FUNCTION authz.is_past_window(p_start timestamptz)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
  -- NULL is not "past" — argument validation belongs to the caller, which refuses NULL first
  -- with `invalid_arguments`. Answering `true` here would relabel a missing argument as a
  -- timing refusal and tell the user something untrue about their own request.
  SELECT p_start IS NOT NULL AND p_start <= now();
$function$;

REVOKE ALL ON FUNCTION authz.is_past_window(timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION authz.is_past_window(timestamptz) TO authenticated, service_role;

COMMENT ON FUNCTION authz.is_past_window(timestamptz) IS
  'DF-112: true when a window has already started (start <= now()). Composed with '
  'authz.is_bookable_window ("is it on the published grid?"), which deliberately knows no clock. '
  'The boundary matches the client''s _HorizonView filter exactly.';


-- ============================================================================================
-- api_book_appointment -- re-emitted from the CATALOG (pg_get_functiondef), with the temporal gate added.
-- ============================================================================================
CREATE OR REPLACE FUNCTION public.api_book_appointment(p_patient_id uuid, p_practitioner_id uuid, p_organization_id uuid, p_start_time timestamp with time zone, p_end_time timestamp with time zone, p_is_overbook boolean DEFAULT false, p_overbook_reason text DEFAULT NULL::text, p_description text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid          uuid;
  v_is_self      boolean := false;
  v_is_proxy     boolean := false;
  v_is_staff     boolean := false;
  v_overbook_ok  boolean := false;
  v_zone         text;
  v_wall         timestamp;
  v_date         date;
  v_minutes      numeric;
  v_day_windows  int;
  v_dur_windows  int;
  v_detail       text;
  v_owner_uid    uuid;
  v_taken        boolean := false;
  v_via          text;
  v_for_dependent boolean := false;
  v_row          public.appointments%ROWTYPE;
BEGIN
  -- ── 1. AUTHENTICATED ──────────────────────────────────────────────────────────────────────
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- ── 2. ACTIVE. A suspended user KEEPS every membership and relationship row, so this is the
  --       real gate — not the membership test below (the `…0069` bracket's reason, and the
  --       property appointment_booking_test row (40) measures for the read path).
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ── 3. ARGUMENTS. organization_id is NOT NULL on the table (D7-11) precisely so
  --       authz.has_facility_access(NULL) — TRUE for ANY facility member — is unreachable; a NULL
  --       here must therefore be refused BEFORE it is handed to that helper, not after.
  IF p_patient_id IS NULL OR p_practitioner_id IS NULL OR p_organization_id IS NULL
     OR p_start_time IS NULL OR p_end_time IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  -- An inverted or zero-length window is never valid for ANYONE, including an overbook: a
  -- zero-length tstzrange is EMPTY and overlaps nothing, so it would sit inside the EXCLUDE
  -- predicate while blocking no one, and `…0114`'s timed-bounds CHECK would answer with a raw
  -- 23514 instead of a typed result. Refused here, on every path, before the overbook branch.
  IF p_end_time <= p_start_time THEN
    RETURN jsonb_build_object(
      'booked', false, 'reason', 'not_bookable', 'detail', 'bad_duration', 'next_free', '[]'::jsonb);
  END IF;

  -- ── 3b. DF-112. A window that has ALREADY STARTED is refused here, beside the inverted-window
  --        rule and for the same reason: it is invalid for EVERYONE, so it must sit BEFORE the
  --        overbook branch. The D7-05 force-overbook buys a staff member out of the ONE WINDOW
  --        RULE — the capacity rule — and nothing else; it was never a licence to backdate the
  --        schedule, and exempting it would leave this whole defect reachable through the one
  --        path deliberately built to skip the window gate.
  --
  --        `next_free` is offered rather than an empty array because the common case is a
  --        patient tapping this morning's 09:00 in the afternoon: advisory_next_free reads the
  --        same facility day and — now that api_get_available_slots drops passed windows too —
  --        returns what is genuinely still open TODAY.
  IF authz.is_past_window(p_start_time) THEN
    RETURN jsonb_build_object(
      'booked',    false,
      'reason',    'not_bookable',
      'detail',    'in_the_past',
      'next_free', authz.advisory_next_free(p_practitioner_id, p_organization_id, p_start_time));
  END IF;

  -- ── 4. AUTHORITY (D7-06 self · D7-08 proxy · D7-07 staff) ─────────────────────────────────
  v_is_self := (SELECT authz.is_patient_self(p_patient_id));

  -- The proxy branch is read HERE rather than through authz.is_patient_self, which has no
  -- relationship branch (`…0025:34-49` is a bare patients.user_id test).
  v_is_proxy := EXISTS (
    SELECT 1
    FROM public.patient_relationships pr
    WHERE pr.patient_id    = p_patient_id
      AND pr.proxy_user_id = v_uid
      AND pr.status        = 'active'
  );

  -- BROAD BY DESIGN, and named as such: has_facility_access has NO permission check, so any
  -- member of this facility qualifies (the D7-07 receptionist seam, disclosed by
  -- appointment_booking_test row (42)). That breadth is exactly why step 7 gates staff too.
  v_is_staff := (SELECT authz.has_permission('appointment.write', p_organization_id))
                OR (SELECT authz.has_facility_access(p_organization_id));

  IF NOT (v_is_self OR v_is_proxy OR v_is_staff) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- WHICH branch admitted the caller, in priority order — recorded on the audit row and returned
  -- to the client. `for_dependent` is the D7-08 PROXY case ONLY (a guardian booking for their
  -- dependent), which is what the UI's dependent marker means; a STAFF booking is not "for a
  -- dependent" and must not raise that flag, or every reception-desk booking would render as one.
  v_via := CASE WHEN v_is_self THEN 'self' WHEN v_is_proxy THEN 'proxy' ELSE 'staff' END;
  v_for_dependent := (v_via = 'proxy');

  -- ── 5. OVERBOOK IS STAFF-ONLY (D7-05). This refusal is what stops a PATIENT from flag-flipping
  --       their way OUT of the `…0114` predicate: an is_overbook = true row is not seen by the
  --       EXCLUDE at all, so a patient who could set it could double-book the practitioner at
  --       will and APPT-02 — the phase's headline criterion — would be defeated with nothing more
  --       than an extra POST field.
  IF COALESCE(p_is_overbook, false) AND NOT v_is_staff THEN
    RETURN jsonb_build_object(
      'booked', false, 'reason', 'not_authorized', 'detail', 'overbook_staff_only');
  END IF;

  -- ── 6. THE VALIDATED FLAG. Computed once, and it is this value — never the raw parameter —
  --       that reaches the column in step 8.
  v_overbook_ok := COALESCE(p_is_overbook, false)
                   AND v_is_staff
                   AND p_overbook_reason IS NOT NULL
                   AND btrim(p_overbook_reason) <> '';

  -- A staff caller who set the flag but supplied a blank reason is REFUSED rather than silently
  -- falling through to the window gate as an ordinary booking: the reason IS the entire
  -- accountability story for leaving the predicate (`…0114`'s overbook_reason_chk), and a silent
  -- downgrade would turn a deliberate overbook into a confusing off-grid refusal.
  IF COALESCE(p_is_overbook, false) AND NOT v_overbook_ok THEN
    RETURN jsonb_build_object('booked', false, 'reason', 'overbook_reason_required');
  END IF;

  -- ── 6b. THE OVERBOOK BYPASS IS THE ONLY PATH THAT SKIPS THE WINDOW GATE, so the one thing the
  --        window gate was implicitly proving on every other path — that the practitioner
  --        actually works at this facility, since availability is published per
  --        (practitioner, organization) — has to be proven explicitly here. Without it a staff
  --        member of facility X could write appointments onto the calendar of ANY practitioner in
  --        the system. Mirrors api_upsert_availability_template's practitioner_not_at_facility
  --        test (`…0115`) exactly, including the global-membership (facility_id IS NULL) limb.
  IF v_overbook_ok THEN
    SELECT pr.user_id INTO v_owner_uid
    FROM public.practitioners pr
    WHERE pr.id = p_practitioner_id;

    IF v_owner_uid IS NULL THEN
      RAISE EXCEPTION 'unknown_practitioner' USING ERRCODE = 'P0001';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM public.facility_memberships fm
      WHERE fm.user_id = v_owner_uid
        AND (fm.facility_id = p_organization_id OR fm.facility_id IS NULL)
    ) THEN
      RETURN jsonb_build_object(
        'booked', false, 'reason', 'not_bookable', 'detail', 'practitioner_not_at_facility');
    END IF;
  END IF;

  -- ── 7. THE ONE WINDOW RULE. Unconditional except for v_overbook_ok — this is NOT wrapped in a
  --       `IF NOT v_is_staff` or any other actor test, and it must never become so (see §2).
  IF NOT v_overbook_ok THEN
    IF NOT authz.is_bookable_window(
             p_practitioner_id, p_organization_id, p_start_time, p_end_time) THEN

      -- Classify the refusal so the client can say something true instead of "no". The gate
      -- returns a bare boolean, so the reason is derived from the SAME derivation the gate uses
      -- (authz.resolve_day_rules) rather than from a second, drifting rule:
      --   zero windows that day      -> day_closed   (a `closed` override, or no template covers it)
      --   windows exist, none of this length -> bad_duration (incl. an oversized whole-day window,
      --                                          which is the availability-DoS attempt)
      --   otherwise                  -> off_template (not on a slot boundary, or it runs past the
      --                                          end of the window, or the DST round-trip failed)
      v_zone    := authz.facility_zone(p_organization_id);
      v_wall    := p_start_time AT TIME ZONE v_zone;
      v_date    := v_wall::date;
      v_minutes := EXTRACT(EPOCH FROM (p_end_time - p_start_time)) / 60.0;

      SELECT count(*), count(*) FILTER (WHERE w.win_slot_minutes = v_minutes)
      INTO v_day_windows, v_dur_windows
      FROM authz.resolve_day_rules(p_practitioner_id, p_organization_id, v_date) w;

      v_detail := CASE
                    WHEN v_day_windows = 0 THEN 'day_closed'
                    WHEN v_dur_windows = 0 THEN 'bad_duration'
                    ELSE 'off_template'
                  END;

      RETURN jsonb_build_object(
        'booked',    false,
        'reason',    'not_bookable',
        'detail',    v_detail,
        'next_free', authz.advisory_next_free(p_practitioner_id, p_organization_id, p_start_time));
    END IF;
  END IF;

  -- ── 8. THE WRITE. `timezone` is the ONLY wall-time column named (D7-26): start_time_local and
  --       end_time_local are GENERATED ALWAYS … STORED, and naming either raises 428C9.
  --
  --       The INSERT is the ONLY statement inside the exception block, and it is the FIRST and
  --       ONLY write this function performs — see the LBF-10 note in §2. On 23P01 the
  --       subtransaction rolls back and nothing survives it.
  v_zone := authz.facility_zone(p_organization_id);

  BEGIN
    INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status,
       start_time, end_time, timezone,
       is_overbook, overbook_reason, description, booked_by_uid)
    VALUES
      (p_patient_id, p_organization_id, p_practitioner_id, 'booked',
       p_start_time, p_end_time, v_zone,
       v_overbook_ok,                                                     -- the VALIDATED value
       CASE WHEN v_overbook_ok THEN btrim(p_overbook_reason) END,
       p_description, v_uid)
    RETURNING * INTO v_row;
  EXCEPTION
    WHEN exclusion_violation THEN                                          -- SQLSTATE 23P01
      v_taken := true;
  END;

  -- The LOSER RETURNs a typed result; it never RAISEs and never leaks a raw SQLSTATE to the
  -- client. A RAISE would abort the whole PostgREST transaction (the `…0042` Rule-1 lesson,
  -- restated by `…0102:5-10`), and D7-13 specifies a first-class recovery, not an error toast.
  IF v_taken THEN
    RETURN jsonb_build_object(
      'booked',    false,
      'reason',    'slot_taken',
      'next_free', authz.advisory_next_free(p_practitioner_id, p_organization_id, p_start_time));
  END IF;

  -- ── 9. ONE op='book' record, filed against the PATIENT so it lands in that patient's access
  --       history (see §4 — the table-level INSERT row is the trigger's, and is a different
  --       record). Nothing here is PHI: ids, a boolean and the staff-supplied overbook reason.
  INSERT INTO authz.audit_log
    (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(p_organization_id)),
    'patients',
    p_patient_id,
    'READ',
    jsonb_build_object(
      'op',              'book',
      'appointment_id',  v_row.id::text,
      'patient_id',      p_patient_id::text,
      'practitioner_id', p_practitioner_id::text,
      'organization_id', p_organization_id::text,
      'booked_by',       v_uid::text,
      'for_dependent',   v_for_dependent,
      'via',             v_via,
      'is_overbook',     v_overbook_ok,
      'overbook_reason', CASE WHEN v_overbook_ok THEN btrim(p_overbook_reason) END
    )
  );

  RETURN jsonb_build_object(
    'booked',           true,
    'id',               v_row.id,
    'status',           v_row.status,
    'patient_id',       v_row.patient_id,
    'practitioner_id',  v_row.practitioner_id,
    'organization_id',  v_row.organization_id,
    'start_time',       v_row.start_time,
    'end_time',         v_row.end_time,
    'timezone',         v_row.timezone,
    'start_time_local', v_row.start_time_local,
    'end_time_local',   v_row.end_time_local,
    'is_overbook',      v_row.is_overbook,
    'via',              v_via,
    'for_dependent',    v_for_dependent
  );
END;
$function$

;


-- ============================================================================================
-- api_reschedule_appointment -- re-emitted from the CATALOG (pg_get_functiondef), with the temporal gate added.
-- ============================================================================================
CREATE OR REPLACE FUNCTION public.api_reschedule_appointment(p_appointment_id uuid, p_new_start timestamp with time zone, p_new_end timestamp with time zone, p_is_overbook boolean DEFAULT false, p_overbook_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid          uuid;
  v_appt         public.appointments%ROWTYPE;
  v_is_self      boolean := false;
  v_is_proxy     boolean := false;
  v_is_staff     boolean := false;
  v_overbook_ok  boolean := false;
  v_owner_uid    uuid;
  v_zone         text;
  v_wall         timestamp;
  v_date         date;
  v_minutes      numeric;
  v_day_windows  int;
  v_dur_windows  int;
  v_detail       text;
  v_taken        boolean := false;
  v_via          text;
  v_new          public.appointments%ROWTYPE;
BEGIN
  -- ── 1. AUTHENTICATED ──────────────────────────────────────────────────────────────────────
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- ── 2. ACTIVE. A suspended user KEEPS every membership and relationship row.
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ── 3. ARGUMENTS + the original row ───────────────────────────────────────────────────────
  IF p_appointment_id IS NULL OR p_new_start IS NULL OR p_new_end IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_appt FROM public.appointments WHERE id = p_appointment_id;
  IF v_appt.id IS NULL THEN
    RAISE EXCEPTION 'appointment_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- ── 4. AUTHORITY (D7-06 self · D7-08 proxy · D7-07 staff), the SAME predicate as …0117 ────
  v_is_self  := (SELECT authz.is_patient_self(v_appt.patient_id));
  v_is_proxy := EXISTS (
    SELECT 1 FROM public.patient_relationships pr
    WHERE pr.patient_id    = v_appt.patient_id
      AND pr.proxy_user_id = v_uid
      AND pr.status        = 'active'
  );
  -- BROAD BY DESIGN and named as such: has_facility_access has NO permission check (…0008:143).
  -- That breadth is exactly why step 8 gates staff too.
  v_is_staff := (SELECT authz.has_permission('appointment.write', v_appt.organization_id))
                OR (SELECT authz.has_facility_access(v_appt.organization_id));

  IF NOT (v_is_self OR v_is_proxy OR v_is_staff) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_via := CASE WHEN v_is_self THEN 'self' WHEN v_is_proxy THEN 'proxy' ELSE 'staff' END;

  -- ── 5. ELIGIBLE-STATUS PRECONDITION. A step-(i) exit, so it stays BEFORE the cancel and does
  --       not disturb the §1 ordering. Without it a `fulfilled` clinical record — or an already
  --       `cancelled`/`noshow` row — could be flipped to `cancelled` by a reschedule, i.e. the
  --       destruction §1 exists to prevent, arriving through the eligibility door instead.
  --       `arrived` is STAFF-ONLY: the patient is physically at the clinic, and moving that
  --       appointment is a front-desk act, not a self-service one.
  IF NOT (
       v_appt.status IN ('booked', 'pending')
       OR (v_appt.status = 'arrived' AND v_is_staff)
     ) THEN
    RETURN jsonb_build_object(
      'rescheduled', false, 'reason', 'not_reschedulable',
      'id', v_appt.id, 'status', v_appt.status);
  END IF;

  -- ── 6. An inverted or zero-length window is never valid for ANYONE, including an overbook: a
  --       zero-length tstzrange is EMPTY, overlaps nothing, and would sit inside the EXCLUDE
  --       predicate while blocking no one. Refused on every path, before the overbook branch.
  IF p_new_end <= p_new_start THEN
    RETURN jsonb_build_object(
      'rescheduled', false, 'reason', 'not_bookable', 'detail', 'bad_duration',
      'next_free', '[]'::jsonb);
  END IF;

  -- ── 6b. DF-112, THE SIBLING-WRITER INSTANCE. This writer creates an appointment too, so the
  --        temporal rule has to arrive here in the SAME edit as the one above — a gate added to
  --        one writer and not the other is exactly the sibling-path defeat the round-3 review
  --        found on the staff-only overbook (M-006). Same position, same unconditionality: the
  --        overbook branch is below, and it does not exempt anyone from the clock.
  --
  --        Moving an appointment INTO the past is the sharper case of the two: it would take a
  --        live booking the patient still has and strand it at a time that cannot arrive, while
  --        cancelling the original — a destructive move dressed as a reschedule.
  IF authz.is_past_window(p_new_start) THEN
    RETURN jsonb_build_object(
      'rescheduled', false,
      'reason',      'not_bookable',
      'detail',      'in_the_past',
      'next_free',   authz.advisory_next_free(
                       v_appt.practitioner_id, v_appt.organization_id, p_new_start));
  END IF;

  -- ── 7. OVERBOOK IS STAFF-ONLY (D7-05) — ON THIS WRITER TOO. This is the sibling-path defeat
  --       the round-3 review found: without it a PATIENT reschedules with p_is_overbook=true,
  --       the replacement lands OUTSIDE the …0114 predicate, and APPT-02 is defeated with one
  --       extra POST field — through the writer nobody gated.
  IF COALESCE(p_is_overbook, false) AND NOT v_is_staff THEN
    RETURN jsonb_build_object(
      'rescheduled', false, 'reason', 'not_authorized', 'detail', 'overbook_staff_only');
  END IF;

  -- THE VALIDATED FLAG. Computed once; it is this value — never the raw parameter — that reaches
  -- the column in step 9.
  v_overbook_ok := COALESCE(p_is_overbook, false)
                   AND v_is_staff
                   AND p_overbook_reason IS NOT NULL
                   AND btrim(p_overbook_reason) <> '';

  -- A staff caller who set the flag with a blank reason is REFUSED rather than silently
  -- downgraded to an ordinary reschedule: the reason IS the accountability story for leaving the
  -- predicate (…0114's overbook_reason_chk).
  IF COALESCE(p_is_overbook, false) AND NOT v_overbook_ok THEN
    RETURN jsonb_build_object('rescheduled', false, 'reason', 'overbook_reason_required');
  END IF;

  -- The overbook bypass is the ONE path that skips the window gate, so the practitioner-works-here
  -- fact the grid implicitly provides everywhere else is proven explicitly. Mirrors …0117 step 6b
  -- including its global-membership (facility_id IS NULL) limb. The practitioner is inherited from
  -- the original row, so this can only refuse an appointment whose own practitioner has since left
  -- the facility — cheap, and it keeps the two writers' bypass paths identical (M-006).
  IF v_overbook_ok THEN
    SELECT pr.user_id INTO v_owner_uid
    FROM public.practitioners pr
    WHERE pr.id = v_appt.practitioner_id;

    IF v_owner_uid IS NULL THEN
      RAISE EXCEPTION 'unknown_practitioner' USING ERRCODE = 'P0001';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM public.facility_memberships fm
      WHERE fm.user_id = v_owner_uid
        AND (fm.facility_id = v_appt.organization_id OR fm.facility_id IS NULL)
    ) THEN
      RETURN jsonb_build_object(
        'rescheduled', false, 'reason', 'not_bookable',
        'detail', 'practitioner_not_at_facility');
    END IF;
  END IF;

  -- ── 8. THE ONE WINDOW RULE, verbatim from …0117 §2 and applied to the MOVED window.
  --       Unconditional except for v_overbook_ok — NOT wrapped in `IF NOT v_is_staff` or any other
  --       actor test, and it must never become so.
  IF NOT v_overbook_ok THEN
    IF NOT authz.is_bookable_window(
             v_appt.practitioner_id, v_appt.organization_id, p_new_start, p_new_end) THEN

      -- The typed detail is derived from the SAME derivation the gate uses
      -- (authz.resolve_day_rules), never from a second rule. …0117 carries the identical
      -- derivation for the BOOK path; appointment_booking_test row (64) asserts the two writers
      -- return the SAME detail for the same window, so the twins cannot drift apart silently.
      v_zone    := authz.facility_zone(v_appt.organization_id);
      v_wall    := p_new_start AT TIME ZONE v_zone;
      v_date    := v_wall::date;
      v_minutes := EXTRACT(EPOCH FROM (p_new_end - p_new_start)) / 60.0;

      SELECT count(*), count(*) FILTER (WHERE w.win_slot_minutes = v_minutes)
      INTO v_day_windows, v_dur_windows
      FROM authz.resolve_day_rules(v_appt.practitioner_id, v_appt.organization_id, v_date) w;

      v_detail := CASE
                    WHEN v_day_windows = 0 THEN 'day_closed'
                    WHEN v_dur_windows = 0 THEN 'bad_duration'
                    ELSE 'off_template'
                  END;

      RETURN jsonb_build_object(
        'rescheduled', false,
        'reason',      'not_bookable',
        'detail',      v_detail,
        'next_free',   authz.advisory_next_free(
                         v_appt.practitioner_id, v_appt.organization_id, p_new_start));
    END IF;
  END IF;

  -- ══════════════════════════════════════════════════════════════════════════════════════════
  -- ── 9. THE ONLY WRITES IN THIS FUNCTION. Everything above returned or raised WITHOUT writing.
  --
  --       ⚠ DO NOT ADD A PLAIN `RETURN` BETWEEN THE CANCEL AND THE INSERT, AND DO NOT MOVE ANY
  --         GATE BELOW THIS LINE. A `RETURN` releases the subtransaction and RETAINS the cancel,
  --         producing a cancelled appointment with no replacement — the patient's slot is gone
  --         (§1 / RESEARCH LBF-10). The ONLY exits from this block are: falling off the end (both
  --         writes stood) or `exclusion_violation` (both writes are unwound).
  --
  --       Cancel FIRST, inside the block, so the original leaves the …0114 predicate before the
  --       replacement is offered to it — which is what lets a reschedule onto a window overlapping
  --       ITS OWN original succeed instead of colliding with itself.
  -- ══════════════════════════════════════════════════════════════════════════════════════════
  v_zone := authz.facility_zone(v_appt.organization_id);

  BEGIN
    UPDATE public.appointments
       SET status              = 'cancelled',
           cancellation_reason = 'rescheduled',
           updated_at          = now()
     WHERE id = p_appointment_id
       AND status IN ('booked', 'arrived', 'pending');

    -- `timezone` is the ONLY wall-time column named (D7-26): start_time_local / end_time_local are
    -- GENERATED ALWAYS … STORED and naming either raises 428C9.
    INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status,
       start_time, end_time, timezone,
       is_overbook, overbook_reason, description, booked_by_uid, previous_appointment_id)
    VALUES
      (v_appt.patient_id, v_appt.organization_id, v_appt.practitioner_id, 'booked',
       p_new_start, p_new_end, v_zone,
       v_overbook_ok,                                                   -- the VALIDATED value
       CASE WHEN v_overbook_ok THEN btrim(p_overbook_reason) END,
       v_appt.description, v_uid, v_appt.id)
    RETURNING * INTO v_new;
  EXCEPTION
    WHEN exclusion_violation THEN                                       -- SQLSTATE 23P01
      v_taken := true;
  END;

  -- The LOSER RETURNs a typed result and NEVER raises. The subtransaction has already unwound the
  -- cancel, so the ORIGINAL IS STILL `booked` — the guarantee LBF-10 asks for.
  IF v_taken THEN
    RETURN jsonb_build_object(
      'rescheduled', false,
      'reason',      'slot_taken',
      'id',          v_appt.id,
      'next_free',   authz.advisory_next_free(
                       v_appt.practitioner_id, v_appt.organization_id, p_new_start));
  END IF;

  -- ── 10. ONE op='reschedule' record, filed against the PATIENT, naming BOTH rows. Deliberately
  --        NOT an op='book' record: the replacement is not an independent booking, and the link
  --        between the two ids is the thing worth auditing.
  INSERT INTO authz.audit_log
    (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(v_appt.organization_id)),
    'patients',
    v_appt.patient_id,
    'READ',
    jsonb_build_object(
      'op',                      'reschedule',
      'appointment_id',          v_new.id::text,
      'previous_appointment_id', v_appt.id::text,
      'patient_id',              v_appt.patient_id::text,
      'practitioner_id',         v_appt.practitioner_id::text,
      'organization_id',         v_appt.organization_id::text,
      'rescheduled_by',          v_uid::text,
      'via',                     v_via,
      'is_overbook',             v_overbook_ok,
      'overbook_reason',         CASE WHEN v_overbook_ok THEN btrim(p_overbook_reason) END
    )
  );

  RETURN jsonb_build_object(
    'rescheduled',             true,
    'id',                      v_new.id,
    'previous_appointment_id', v_new.previous_appointment_id,
    'status',                  v_new.status,
    'patient_id',              v_new.patient_id,
    'practitioner_id',         v_new.practitioner_id,
    'organization_id',         v_new.organization_id,
    'start_time',              v_new.start_time,
    'end_time',                v_new.end_time,
    'timezone',                v_new.timezone,
    'start_time_local',        v_new.start_time_local,
    'end_time_local',          v_new.end_time_local,
    'is_overbook',             v_new.is_overbook,
    'via',                     v_via);
END;
$function$

;


-- ============================================================================================
-- api_get_available_slots -- re-emitted from the CATALOG (pg_get_functiondef), with the temporal gate added.
-- ============================================================================================
CREATE OR REPLACE FUNCTION public.api_get_available_slots(p_practitioner_id uuid, p_organization_id uuid, p_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid        uuid;
  v_zone       text;
  v_win_start  timestamp;
  v_win_end    timestamp;
  v_wall       timestamp;
  v_inst       timestamptz;
  v_slot_end   timestamptz;
  v_taken      boolean;
  v_slots      jsonb := '[]'::jsonb;
  v_n          int;
  w            record;
  -- `v_k` is plpgsql's AUTO loop variable — deliberately not declared (see resolve_day_rules).
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_practitioner_id IS NULL OR p_organization_id IS NULL OR p_date IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  v_zone := authz.facility_zone(p_organization_id);

  FOR w IN
    SELECT * FROM authz.resolve_day_rules(p_practitioner_id, p_organization_id, p_date)
  LOOP
    v_win_start := (p_date + w.win_start)::timestamp;
    v_win_end   := (p_date + w.win_end)::timestamp;

    v_n := floor(
             EXTRACT(EPOCH FROM (v_win_end - v_win_start)) / (w.win_slot_minutes * 60.0)
           )::int;

    FOR v_k IN 0 .. v_n - 1 LOOP
      -- Add the DURATION to the WALL clock, then resolve THROUGH the zone (LBF-7 footgun 5) —
      -- never a fixed interval added to a timestamptz.
      v_wall     := v_win_start + ((v_k * w.win_slot_minutes) || ' minutes')::interval;
      v_inst     := v_wall AT TIME ZONE v_zone;
      v_slot_end := v_inst + (w.win_slot_minutes || ' minutes')::interval;

      -- MECHANIZED AGREEMENT: emit ONLY what the writers themselves would accept. This is not
      -- belt-and-braces decoration — it is what makes "the list equals the gate" a property of the
      -- code rather than a claim in a comment.
      --
      -- That agreement is now TWO gates, because the writers apply two (DF-112): the window must
      -- be on the published grid AND must not have started yet. Both are re-stated here in the
      -- same order the writers apply them, so a slot that appears in this list is a slot that
      -- would actually book. Dropping the second would restore exactly the defect DF-112 names —
      -- this morning's 09:00 still offered as free at 5pm.
      CONTINUE WHEN NOT authz.is_bookable_window(
        p_practitioner_id, p_organization_id, v_inst, v_slot_end);

      CONTINUE WHEN authz.is_past_window(v_inst);

      SELECT EXISTS (
        SELECT 1
        FROM public.appointments a
        WHERE a.practitioner_id = p_practitioner_id
          AND NOT a.is_overbook
          AND a.status IN ('booked', 'arrived', 'fulfilled')
          AND a.start_time IS NOT NULL
          AND a.end_time   IS NOT NULL
          AND tstzrange(a.start_time, a.end_time, '[)')
              && tstzrange(v_inst, v_slot_end, '[)')
      ) INTO v_taken;

      v_slots := v_slots || jsonb_build_object(
        'start',        v_inst,
        'end',          v_slot_end,
        'start_local',  to_char(v_wall, 'HH24:MI'),
        'end_local',    to_char(v_wall + (w.win_slot_minutes || ' minutes')::interval, 'HH24:MI'),
        'date',         p_date,
        'timezone',     v_zone,
        'slot_minutes', w.win_slot_minutes,
        'source',       w.win_source,
        'taken',        v_taken
      );
    END LOOP;
  END LOOP;

  RETURN v_slots;
END;
$function$

;
