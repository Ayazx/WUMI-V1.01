-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 117 (Phase 7 · plan 07-05) — public.api_book_appointment: THE SINGLE ATOMIC WRITER
-- of a new booked appointment, and THE ONE WINDOW RULE it enforces on every path.
-- (APPT-02 / SC#2 · D7-04 · D7-05 · D7-06 · D7-08 · D7-13 · D7-26)
--
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- ── 1. WHAT THIS RPC IS, AND WHAT IT IS NOT ─────────────────────────────────────────────────
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- It is **UX over a constraint**, never the enforcement of one. `…0114`'s partial
-- `EXCLUDE USING gist` is the guarantee that one practitioner cannot hold two overlapping
-- occupying appointments; this function INSERTs UNCONDITIONALLY and CATCHES `23P01`
-- (`exclusion_violation`), translating it into D7-13's typed `slot_taken` result plus a fresh
-- advisory list of alternatives.
--
-- ⚠ IT MUST NEVER PRE-CHECK FOR A CONFLICTING BOOKING. "Is this slot free? … then INSERT" is a
--   race by construction and is the NAMED defect of the prior build (ENGINEERING.md §11: "RLS hole
--   letting any user hijack booking slots; non-atomic booking"). A plain SELECT takes no lock, so
--   two sessions both read "free" and both write. The proof that this file does not regress into
--   that shape is `supabase/tests/race/appointment_booking_race.sh` (two REAL sessions, session B
--   observed at `wait_event_type='Lock'` before either commits) and
--   `supabase/tests/race/mutate_and_run.sh` (which breaks the constraint on purpose and requires
--   the harness to go RED). Two sequential calls prove idempotency, NEVER locking.
--
-- The WINDOW gate below is a different thing and must not be confused with a conflict pre-check:
-- it validates the REQUEST against the practitioner's PUBLISHED AVAILABILITY. It never looks for
-- a conflicting booking, so it introduces no read-then-write race.
--
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- ── 2. THE ONE WINDOW RULE — stated ONCE, applied to EVERY path ─────────────────────────────
-- ════════════════════════════════════════════════════════════════════════════════════════════
--   Every writer of a NEW or MOVED booked window on public.appointments MUST validate that
--   window with authz.is_bookable_window(...), and may skip that validation ONLY when
--       p_is_overbook = true  AND  a non-blank p_overbook_reason  AND  the caller is STAFF.
--   There is no path — patient or staff — that reaches an INSERT with an unvalidated window and
--   is_overbook = false.
--
-- WHY THE RULE EXISTS AT ALL. `…0115` makes public.api_get_available_slots explicitly ADVISORY:
-- "the 07-05 booking RPC's INSERT is the authority". Advisory means CLIENT-SIDE, and a client-side
-- list constrains nothing — any authenticated caller can POST an arbitrary window straight to
-- `/rest/v1/rpc/api_book_appointment`. Without a server gate that buys two distinct attacks:
--   (a) ARBITRARY-WINDOW BOOKING — 03:00, a closed holiday, a 7-minute slot on a 30-minute grid.
--   (b) AVAILABILITY DENIAL OF SERVICE — an `is_overbook = false` row sits INSIDE the `…0114`
--       predicate (`WHERE (NOT is_overbook AND status IN (…))`), so ONE 09:00-21:00 self-booking
--       makes the per-practitioner EXCLUDE refuse every other booking that day. A patient can
--       blanket a doctor's calendar with a single legitimate-looking call.
--
-- WHY STAFF ARE GATED TOO, and this is the part that is easy to get wrong. The STAFF-PATH here is
-- BROAD: `authz.has_facility_access(p_facility_id)` (`…0008:140-146`) returns TRUE for ANY
-- `facility_memberships` row with NO permission check — a pharmacist at the clinic qualifies, and
-- `appointment_booking_test.sql` row (42) states that openly. Worse, staffhood changes NOTHING
-- about attack (b): a staff booking with `is_overbook = false` lands inside exactly the same
-- predicate, so an ungated staff whole-day row blankets the calendar exactly as a patient one
-- would. "Trusted role" is not a property of the ROW the EXCLUDE sees.
--
-- ⚠ ORDERING IS LOAD-BEARING FOR EVERY WRITER THAT COPIES THIS RULE (RESEARCH LBF-10).
--   Each refusal below is a typed `RETURN` and every one of them is evaluated BEFORE the single
--   INSERT — this function writes NOTHING before its refusals. A plpgsql `BEGIN … EXCEPTION` block
--   is a SUBTRANSACTION that RETAINS its work on a normal RETURN, so a writer that performed some
--   OTHER write first (07-06's reschedule cancels the original row) and only then RETURNed a
--   refusal would COMMIT that first write and never produce the replacement — destroying the
--   patient's appointment with no race involved. api_reschedule_appointment (07-06) must therefore
--   run this whole gate BEFORE it touches the original row.
--
-- D7-04 IS UNTOUCHED. The rule never inspects the patient's OTHER appointments, so a patient
-- holding two overlapping appointments with DIFFERENT practitioners stays ALLOWED — that is a
-- patient's own problem to manage, and the conflict key is practitioner × time (D7-03 / DF-93).
--
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- ── 3. THE M-003 QUESTION: every argument a client controls, and what stops it ───────────────
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- The table is RPC-only for clients (`…0112` REVOKEd INSERT/UPDATE/DELETE from anon+authenticated
-- and dropped the three write policies), so THIS FUNCTION IS THE WHOLE WRITE BOUNDARY. Every
-- parameter is attacker-chosen; each row states what refuses it:
--
--   p_patient_id      → another patient's id: self (authz.is_patient_self) OR an ACTIVE
--                       public.patient_relationships row OR staff at p_organization_id. Otherwise
--                       `not_authorized` (P0001). The audit row records booker AND subject.
--   p_organization_id → an org the caller has nothing to do with: a PATIENT may name any org, and
--                       the WINDOW gate is what refuses it — no availability is published for
--                       (practitioner, that org), so resolve_day_rules yields zero windows.
--                       A STAFF claim over that org requires a real membership/permission there.
--   p_practitioner_id → a practitioner who does not work at p_organization_id: refused by the
--                       window gate on every gated path (availability is per (practitioner, org)),
--                       and by an EXPLICIT membership check on the overbook bypass, which is the
--                       only path that skips the window gate.
--   p_is_overbook     → the escape from the EXCLUDE predicate. STAFF ONLY (D7-05); a non-staff
--                       caller passing it is refused `overbook_staff_only` and NO row is written.
--   p_overbook_reason → blank/whitespace: refused `overbook_reason_required`. The COLUMN receives
--                       the VALIDATED v_overbook_ok, never the raw parameter, so a staff caller
--                       cannot land outside the predicate with an empty audited justification.
--   p_start/p_end     → an inverted, zero-length, off-grid, wrong-duration or whole-day window:
--                       refused by the ordering guard + THE ONE WINDOW RULE, with a typed detail.
--   the wall-time cols→ start_time_local / end_time_local are GENERATED (`…0112`); naming them in
--                       an INSERT raises 428C9 (D7-26). This writer supplies `timezone` and only
--                       `timezone`, read from the facility through authz.facility_zone.
--
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- ── 4. AUDIT — what this function writes, stated exactly ────────────────────────────────────
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- TWO audit_log rows land per SUCCESSFUL booking, and they are deliberately different records:
--   • the `appointments_audit` TRIGGER (`…0018` authz.audit_row, attached by `…0037`) writes the
--     table-level `INSERT` row keyed on the appointment id — the immutable record of the ROW;
--   • THIS function writes exactly ONE additional `op = 'book'` READ-shaped record filed against
--     the **patient** (`table_name='patients'`, `row_pk = p_patient_id`, the `…0101` / 07-08
--     idiom), so a booking made ON A PATIENT'S BEHALF appears in THAT PATIENT'S access history
--     with the booker, the proxy flag and the overbook reason. The trigger row cannot serve that
--     purpose: it is filed against the appointment, and it carries no semantic op or proxy flag.
-- A REFUSAL writes NEITHER — every gate returns or raises before the INSERT, so a refused call
-- leaves no trace (the same property 07-08's rows 45/(43) assert for the read RPCs). A LOSER of
-- the race writes neither: its INSERT is rolled back with its subtransaction.
--
-- No `wumi.bypass_audit_lock` is set here, and that is deliberate rather than an omission: this
-- function is SECURITY DEFINER owned by the table owner, for whom RLS is enabled but not FORCED,
-- so it needs no bypass to read or write. Setting a bypass that is not needed widens a flag whose
-- whole value is being narrow.
--
-- Depends on: 008 (is_active / has_permission / has_facility_access / current_role_at), 018
-- (authz.audit_log), 024 (public.patient_relationships), 025 (authz.is_patient_self), 037
-- (public.appointments + its audit trigger), 112 (the overbook/booker/timezone columns + the
-- RPC-only write boundary), 113 (facilities.timezone), 114 (the partial EXCLUDE + the 4 CHECKs),
-- 115 (authz.facility_zone / authz.resolve_day_rules / authz.is_bookable_window /
-- public.api_get_available_slots).
-- Portable standard SQL (D-02): idempotent (CREATE OR REPLACE FUNCTION); no secrets; no
-- local-only settings; no PHI in any returned or logged string.
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) authz.advisory_next_free — the D7-13 recovery payload, from THE SAME derivation.
--
--     A loser must be handed somewhere to go, and that list must be the SAME one the UI renders,
--     or the recovery card offers slots the RPC would then refuse. It therefore projects
--     public.api_get_available_slots (which itself validates every candidate through
--     authz.is_bookable_window) and simply drops the taken ones — a second, independent
--     "find me a free slot" query is exactly how an advisory list and an authoritative gate drift
--     apart. Still ADVISORY: nothing is held, and the next caller may take any of these.
--
--     DEFINER-internal, no client EXECUTE: a client wanting this list calls
--     api_get_available_slots directly.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.advisory_next_free(
  p_practitioner_id uuid,
  p_organization_id uuid,
  p_from            timestamptz,
  p_limit           int DEFAULT 6
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_zone  text;
  v_date  date;
  v_slots jsonb;
BEGIN
  IF p_practitioner_id IS NULL OR p_organization_id IS NULL OR p_from IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  v_zone := authz.facility_zone(p_organization_id);
  v_date := (p_from AT TIME ZONE v_zone)::date;   -- the FACILITY's calendar date (D7-27)

  SELECT COALESCE(jsonb_agg(s.slot ORDER BY s.ord), '[]'::jsonb)
  INTO v_slots
  FROM (
    SELECT e.value AS slot, e.ordinality AS ord
    FROM jsonb_array_elements(
           public.api_get_available_slots(p_practitioner_id, p_organization_id, v_date)
         ) WITH ORDINALITY AS e(value, ordinality)
    WHERE (e.value->>'taken')::boolean IS NOT TRUE
    ORDER BY e.ordinality
    LIMIT COALESCE(p_limit, 6)
  ) s;

  RETURN v_slots;
END;
$$;

COMMENT ON FUNCTION authz.advisory_next_free(uuid, uuid, timestamptz, int) IS
  'D7-13 — the ADVISORY alternatives handed to a refused or losing booking caller, projected from '
  'public.api_get_available_slots (which validates every candidate through '
  'authz.is_bookable_window) so the recovery card can never offer a window the booking RPC would '
  'then refuse. Nothing is reserved. DEFINER-internal: no client EXECUTE.';

REVOKE ALL ON FUNCTION authz.advisory_next_free(uuid, uuid, timestamptz, int)
  FROM PUBLIC, anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_book_appointment — THE single atomic booking writer.
--
--     Gate order (each step is a REFUSAL that writes nothing):
--       1  authenticated?                        -> RAISE not_authenticated       (P0001)
--       2  active account?                       -> RAISE not_authorized          (P0001)
--       3  arguments present + window ordered    -> RAISE invalid_arguments / typed bad_duration
--       4  authority: self | proxy | staff       -> RAISE not_authorized          (P0001)
--       5  overbook flag from a non-staff caller -> typed overbook_staff_only
--       6  overbook flag with a blank reason     -> typed overbook_reason_required
--       6b overbook bypass: practitioner must actually work at p_organization_id
--       7  THE ONE WINDOW RULE (unless v_overbook_ok) -> typed not_bookable + detail
--       8  INSERT unconditionally; 23P01         -> typed slot_taken + next_free
--       9  ONE op='book' audit row (winner only)
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_book_appointment(
  p_patient_id      uuid,
  p_practitioner_id uuid,
  p_organization_id uuid,
  p_start_time      timestamptz,
  p_end_time        timestamptz,
  p_is_overbook     boolean DEFAULT false,
  p_overbook_reason text    DEFAULT NULL,
  p_description     text    DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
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
$$;

COMMENT ON FUNCTION public.api_book_appointment(
  uuid, uuid, uuid, timestamptz, timestamptz, boolean, text, text) IS
  'APPT-02 / SC#2 — the SINGLE atomic writer of a new booked appointment, and the only client '
  'write path to public.appointments for a new row (…0112 revoked client DML). Enforces THE ONE '
  'WINDOW RULE: authz.is_bookable_window runs on EVERY path — patient AND staff — and is bypassed '
  'ONLY when p_is_overbook = true AND the reason is non-blank AND the caller is staff (D7-05). '
  'Then INSERTs UNCONDITIONALLY and catches 23P01, returning D7-13''s typed slot_taken with '
  'advisory alternatives — it NEVER pre-checks for a conflicting booking (that is a race by '
  'construction; the …0114 EXCLUDE is the guarantee, this is UX over it). Writes one op=''book'' '
  'audit_log row against the patient; a refusal writes none.';

REVOKE ALL ON FUNCTION public.api_book_appointment(
  uuid, uuid, uuid, timestamptz, timestamptz, boolean, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_book_appointment(
  uuid, uuid, uuid, timestamptz, timestamptz, boolean, text, text) TO authenticated;
