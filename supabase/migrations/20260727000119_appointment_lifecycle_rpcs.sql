-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 119 (Phase 7 · plan 07-06) — THE APPOINTMENT LIFECYCLE: cancel · reschedule ·
-- arrive · no-show · the `fulfilled` close. (APPT-01 · D7-16 · D7-18 · D7-19 · D7-20 · D7-26)
--
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- ── 1. THE CORRECTNESS LANDMINE OF THIS FILE: RESCHEDULE ORDERING (RESEARCH LBF-10) ─────────
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- `07-RESEARCH.md:551`, verbatim, on the reschedule's two writes:
--
--   "…so a reschedule that loses the race leaves the original booking INTACT (do the INSERT
--    first, or make the cancel conditional on the INSERT succeeding; a naive cancel-then-insert
--    can lose the patient's slot entirely on 23P01). That ordering is a genuine correctness
--    detail, not a style choice."
--
-- ⚠ PL/pgSQL SUBTRANSACTION SEMANTICS — the reason the gate ordering below is MANDATORY and not
--   merely tidy. A `BEGIN … EXCEPTION` block is a SUBTRANSACTION. An **exception** rolls it back;
--   a normal **`RETURN` RELEASES it and RETAINS its work**. So a refusal such as
--       RETURN jsonb_build_object('rescheduled', false, 'reason', 'not_bookable', …)
--   placed AFTER the cancel would COMMIT the cancel and create no replacement — PERMANENTLY
--   DESTROYING the patient's appointment, with no race and no concurrency involved at all. A
--   pre-execution review of this plan found exactly that shape in an earlier revision.
--
-- THE TWO RULES THIS FILE OBEYS, and which any future editor must keep obeying:
--   (a) NO code path may cancel the original before the replacement is guaranteed.
--   (b) EVERY early exit — `not_reschedulable`, `bad_duration`, `overbook_staff_only`,
--       `overbook_reason_required`, `practitioner_not_at_facility`, `not_bookable`, and every
--       RAISE — is evaluated in steps 1-8, i.e. BEFORE the single `BEGIN … EXCEPTION` block in
--       step 9 that holds BOTH writes. Inside that block there is NO plain `RETURN` between the
--       cancel and the INSERT: the only way out of it is falling off the end (both writes stood)
--       or `exclusion_violation` (both writes are unwound and the original is still `booked`).
--   Proven behaviourally, not by inspection: `appointment_booking_test.sql` rows (18)-(21) and
--   (59)-(63) assert THE ORIGINAL ROW IS STILL status='booked' after EVERY refusal branch, and a
--   cancel-then-insert mutant turns them RED.
--
-- WHY CANCEL-THEN-INSERT *INSIDE* THE BLOCK IS NEVERTHELESS THE RIGHT ORDER (the sentence's
-- second limb, "make the cancel conditional on the INSERT succeeding"): the shared exception
-- block IS that conditionality — a `23P01` from the INSERT unwinds the cancel with it. And doing
-- the cancel FIRST is what makes a reschedule onto a window OVERLAPPING ITS OWN ORIGINAL succeed:
-- the original leaves the `…0114` predicate (`status IN ('booked','arrived','fulfilled')`) before
-- the replacement is offered to it. Insert-first would make the row collide with itself and
-- return a spurious `slot_taken` for the commonest reschedule there is (09:00-09:30 → 09:15-09:45).
--
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- ── 2. THE ONE WINDOW RULE — RESTATED FOR THE SIBLING WRITER (M-006) ────────────────────────
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- `…0117` §2 states it once: every writer of a NEW or MOVED booked window MUST validate that
-- window with `authz.is_bookable_window(...)`, and may skip it ONLY when
--     p_is_overbook = true  AND  a non-blank p_overbook_reason  AND  the caller is STAFF.
-- A reschedule MOVES a booked window, so the rule binds it identically. A gate added to one
-- writer and not its sibling is not a gate — it is a detour sign (M-006).
--
-- EVERY WRITER OF public.appointments AFTER THIS MIGRATION, enumerated in the same edit:
--   ┌────────────────────────────────────┬────────────────────────┬──────────────────────────┐
--   │ writer                             │ what it writes         │ window/overbook gate     │
--   ├────────────────────────────────────┼────────────────────────┼──────────────────────────┤
--   │ api_book_appointment    (…0117)    │ INSERT a booked window │ YES — the rule, verbatim │
--   │ api_reschedule_appointment (HERE)  │ MOVES a booked window  │ YES — the rule, verbatim │
--   │ api_cancel_appointment  (HERE)     │ status → cancelled     │ n/a — LEAVES the predicate│
--   │ api_arrive_appointment  (HERE)     │ status → arrived       │ n/a — predicate-neutral  │
--   │ api_mark_noshow         (HERE)     │ status → noshow        │ n/a — LEAVES the predicate│
--   │ the finalize→fulfilled trigger     │ status → fulfilled     │ n/a — predicate-neutral  │
--   │ direct client DML                  │ REVOKED by …0112       │ no such path             │
--   └────────────────────────────────────┴────────────────────────┴──────────────────────────┘
-- Only the first two create or MOVE a window, which is precisely the rule's scope. The other four
-- change a status on an EXISTING window and can never place an appointment somewhere the grid
-- does not allow; each is authority-gated instead, and each is `status`-scoped in its own WHERE
-- clause so it cannot resurrect or re-time a row.
--
-- THE STAFF PATH IS BROAD — that is why staff are window-gated too. `authz.has_facility_access`
-- (`…0008:140-146`) returns TRUE for ANY `facility_memberships` row with NO permission check (a
-- pharmacist qualifies), so "staff" is not a trust statement about the ROW. An `is_overbook=false`
-- row sits inside the `…0114` predicate no matter who wrote it, so an ungated staff reschedule
-- onto a whole-day window blankets a practitioner's calendar exactly as a patient's would.
--
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- ── 3. THE M-003 QUESTION FOR THE NET-NEW WRITE SURFACE: encounters.appointment_id ──────────
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- The `fulfilled` close hangs off `public.api_finalize_encounter` (`…0060:506-550`) through an
-- AFTER trigger. That makes `encounters.appointment_id` a POINTER FROM A CLIENT-WRITABLE TABLE
-- INTO THE RPC-ONLY appointments table, and it must be read as hostile:
--   • `public.encounters` carries a table-wide `GRANT SELECT, INSERT, UPDATE, DELETE … TO
--     authenticated` (`…0030:115`) and **no REVOKE exists anywhere** in supabase/migrations/.
--   • `p_encounters_update`'s USING/WITH CHECK validate only the ENCOUNTER'S OWN scope
--     (`has_permission('encounter.write', organization_id)` + `has_patient_access(patient_id)`).
--     A WITH CHECK validating the row's own scope does NOT constrain a client-supplied FK aimed
--     at SOMEONE ELSE'S row (M-003, verbatim).
--
--   ⚠ HOW REACHABLE IS THAT TODAY? MEASURED, not assumed (2026-07-28, local stack, rolled back),
--     because the answer changes what the guard is FOR and how its test must be written:
--       As `SET LOCAL ROLE authenticated` with a REAL clinician's claims — is_active=t,
--       has_permission('encounter.write', org)=t, has_patient_access(patient,'encounters')=t —
--       `UPDATE public.encounters SET appointment_id = <another patient's appointment> WHERE id =
--       <his own encounter>` affected **0 rows** and changed nothing. So did an UPDATE of an
--       ORDINARY column (`class_code`), which is the control that identifies the cause: it is not
--       this column, it is that the ROW IS NOT VISIBLE. `p_encounters_select` (`…0030`) is
--       self-or-bypass — `is_patient_self(patient_id) OR wumi.bypass_audit_lock='true'` — and an
--       UPDATE whose WHERE references a column must also satisfy the SELECT policy. A clinician is
--       neither, so the row cannot be found to be updated. The patient CAN see their own
--       encounters but holds no `encounter.write`, so their UPDATE fails the other limb.
--     ⇒ TODAY the direct-PostgREST path is already closed by Phase-3/4 RLS, and this guard is NOT
--       what closes it. Saying otherwise would be the M-001 failure of asserting a wall's reason
--       without removing the wall to see which one held.
--
--   ⇒ SO WHY BUILD THE GUARD AT ALL? Because the property must not depend on a policy written for
--     a different purpose, in another phase, that is already scheduled to change:
--       (a) it holds for the TABLE OWNER, i.e. for every SECURITY DEFINER function — which is the
--           class this file itself adds to, and the class RLS does not constrain (VERIFIED: the
--           same UPDATE run as owner RAISES `appointment_link_not_client_settable`, and so does an
--           attempt to CLEAR an existing link);
--       (b) any DEFINER path that sets `wumi.bypass_audit_lock='true'` makes these rows visible by
--           design — that flag is the project's standard cross-actor read bracket;
--       (c) DF-102 exists precisely to REVISE the grants/posture on this table in Phase 9, and a
--           guarantee that silently rests on today's SELECT policy would evaporate in that pass
--           with nothing going RED (M-048: a PASS is frozen at the version it read).
--     Without it, a finished encounter carrying a forged `appointment_id` would flip a stranger's
--     appointment to `fulfilled`, with the audit trail naming only the attacker's own, entirely
--     legitimate-looking, encounter.
--
--   ⚠ CONSEQUENCE FOR THE TEST (M-017/M-025 — a guard that cannot go RED is not a guard): row (24)
--     therefore exercises the guard as the OWNER, where the statement genuinely reaches the row.
--     An `authenticated` DENY row would pass with this trigger DELETED — 0 rows match either way —
--     which is a vacuous assertion wearing a security label.
--
-- TWO INDEPENDENT LAYERS, because either alone is a single point of failure:
--   LAYER 1 — the link is NOT CLIENT-SETTABLE. `authz.guard_encounter_appointment_link` (a BEFORE
--             INSERT OR UPDATE trigger) admits an `appointment_id` write ONLY when the transaction
--             carries the DEFINER marker `api_arrive_appointment` sets. The marker carries the
--             APPOINTMENT ID ITSELF rather than a bare boolean, so even a leaked marker authorises
--             exactly one appointment, not "any link write in this transaction".
--   LAYER 2 — the flip is EQUALITY-GUARDED. The AFTER trigger updates ONLY
--             `WHERE id = NEW.appointment_id AND patient_id = NEW.patient_id AND
--                    organization_id = NEW.organization_id AND status IN ('arrived','booked')`.
--             So even if layer 1 were defeated, a foreign `appointment_id` matches ZERO rows.
-- `appointment_booking_test.sql` row (24) proves layer 1 and row (23) proves layer 2 — row (23)
-- deliberately DEFEATS layer 1 (it sets the marker itself) so that layer 2 is measured on its own
-- rather than hidden behind its sibling.
--
-- WHY A TARGETED GUARD AND NOT A BLANKET REVOKE ON public.encounters. The blast radius of a
-- blanket REVOKE was RE-MEASURED at the start of this plan (not inherited from the plan text):
--     grep -rnE "from\(\s*'encounters'\s*\)" lib/        → 0 hits   (2026-07-28)
--     grep -rnE "\.from\(\s*[\"']encounters[\"']" lib/   → 0 hits   (the widened needle, M-038)
--     the FULL direct-table client surface in lib/ is 14 call sites, none of them `encounters`.
-- So a blanket REVOKE would be client-safe — but it is NOT taken here, deliberately: `encounters`
-- is shipped, founder-approved Phase-4 surface whose pgTAP suites `SET ROLE` to simulate
-- authenticated clinicians, so revoking its DML belongs with a re-run/repair of those suites
-- (M-011 do-no-harm). `appointment_id` is NET-NEW, so a guard on it has PROVABLY zero blast
-- radius. The broader un-revoked grant is registered as **DF-102** (target Phase 9).
--
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- ── 4. TYPED REFUSAL vs RAISE — restated from `…0117` because it is load-bearing HERE ───────
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- REQUEST-SHAPE problems (an off-grid window, a stale status, a blank overbook reason) RETURN a
-- typed payload; only IDENTITY/AUTHORITY failures RAISE P0001. A RAISE aborts the WHOLE PostgREST
-- transaction (the `…0042` lesson, restated by `…0102:5-10`), which would turn D7-13's
-- first-class recovery into an error toast. In THIS file that choice interacts with §1: a typed
-- RETURN retains subtransaction work, which is exactly why every one of them is evaluated before
-- any write. Each RPC below states, at its own gate list, which exits RETURN and which RAISE.
--
-- ── 5. AUDIT ────────────────────────────────────────────────────────────────────────────────
-- Each RPC writes exactly ONE `op` record (`cancel`/`reschedule`/`arrive`/`noshow`) filed against
-- the PATIENT (`table_name='patients'`, `row_pk=patient_id` — the `…0101`/07-08/`…0117` idiom), so
-- an action taken on a patient's behalf appears in THAT patient's access history naming the actor.
-- The table-level `appointments_audit` trigger (`…0018` authz.audit_row, attached by `…0037`)
-- independently records every ROW change; the two are different records and both are wanted. A
-- REFUSAL writes NEITHER — every gate returns or raises before the write.
-- No `wumi.bypass_audit_lock` is set: these functions are SECURITY DEFINER owned by the table
-- owner, for whom RLS is enabled but not FORCED (the `…0117` reasoning, unchanged).
--
-- Depends on: 008 (is_active / has_permission / has_facility_access / current_role_at), 018
-- (authz.audit_log), 024 (public.patient_relationships), 025 (authz.is_patient_self), 030
-- (public.encounters + its grant + policies), 037 (public.appointments + its audit trigger), 060
-- (api_finalize_encounter — the hook; NOT edited, append-only), 069 (api_start_treatment_encounter
-- — the DF-57 resume bootstrap; NOT edited, append-only), 112 (RPC-only writes + the overbook /
-- previous_appointment_id / cancellation_reason / timezone columns + the GENERATED wall-time
-- pair), 113 (facilities.timezone), 114 (the partial EXCLUDE + the 4 CHECKs), 115
-- (authz.facility_zone / authz.resolve_day_rules / authz.is_bookable_window), 117
-- (api_book_appointment + authz.advisory_next_free).
-- Portable standard SQL (D-02): idempotent (ADD COLUMN IF NOT EXISTS / DROP TRIGGER IF EXISTS
-- before CREATE / CREATE OR REPLACE FUNCTION); no secrets; no local-only settings; no PHI in any
-- logged string.
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) THE LINK COLUMN. Nullable and defaulted → no rewrite hazard, no data migration; every
--     existing encounter simply carries NULL (a walk-in, which the fulfilled trigger no-ops on).
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.encounters
  ADD COLUMN IF NOT EXISTS appointment_id uuid REFERENCES public.appointments(id);

CREATE INDEX IF NOT EXISTS idx_encounters_appointment_id
  ON public.encounters (appointment_id);

COMMENT ON COLUMN public.encounters.appointment_id IS
  'D7-20: the appointment this encounter was opened FROM, stamped by api_arrive_appointment. '
  'NOT CLIENT-SETTABLE — the BEFORE trigger encounters_appointment_link_guard admits a write only '
  'when the transaction carries the DEFINER marker wumi.appointment_stamp holding this exact '
  'appointment id. NULL for a walk-in. The finalize -> fulfilled trigger additionally requires '
  'patient_id AND organization_id equality, so a forged link flips nothing (M-003).';

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) LAYER 1 — appointment_id is DEFINER-STAMP-ONLY.
--
--     `public.encounters` grants full DML to `authenticated` (`…0030:115`, never revoked —
--     DF-102) and its UPDATE policy never validates the appointment_id being written, so the FK
--     is attacker-choosable through `PATCH /rest/v1/encounters`. This trigger is what closes it.
--
--     THE MARKER CARRIES THE APPOINTMENT ID, not `true`. A boolean marker would authorise ANY
--     link write for the remainder of the transaction; this one authorises exactly the row
--     api_arrive_appointment is stamping. It is transaction-local (`set_config(…, true)`), it is
--     set immediately before the single UPDATE and cleared immediately after, and no client can
--     set it: `set_config` lives in `pg_catalog`, which PostgREST does not expose, and PostgREST
--     populates only `request.*` GUCs from the request. Same idiom, same threat model, as the
--     established `wumi.bypass_audit_lock`.
--
--     INSERT vs UPDATE are handled differently ON PURPOSE:
--       • INSERT — an unstamped non-NULL value is FORCED TO NULL rather than raising. No shipped
--         writer names this column (it is net-new), so nothing legitimate can hit this branch;
--         forcing NULL keeps a future clinical INSERT working instead of failing it over a field
--         it had no business setting, and the link is still not created.
--       • UPDATE — an unstamped CHANGE (including an attempt to CLEAR an existing link) RAISES.
--         Here the client is demonstrably reaching for an existing row's link, and silence would
--         be indistinguishable from success.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.guard_encounter_appointment_link()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_stamp      text;
  v_authorised boolean;
BEGIN
  v_stamp := COALESCE(current_setting('wumi.appointment_stamp', true), '');

  -- Authorised only for the EXACT appointment the DEFINER marker names.
  v_authorised := v_stamp <> ''
                  AND NEW.appointment_id IS NOT NULL
                  AND NEW.appointment_id::text = v_stamp;

  IF TG_OP = 'INSERT' THEN
    IF NEW.appointment_id IS NOT NULL AND NOT v_authorised THEN
      NEW.appointment_id := NULL;
    END IF;
    RETURN NEW;
  END IF;

  -- TG_OP = 'UPDATE'
  IF NEW.appointment_id IS DISTINCT FROM OLD.appointment_id AND NOT v_authorised THEN
    RAISE EXCEPTION 'appointment_link_not_client_settable' USING ERRCODE = 'P0001';
  END IF;

  RETURN NEW;
END;
$$;

COMMENT ON FUNCTION authz.guard_encounter_appointment_link() IS
  'LAYER 1 of the D7-20 cross-patient defence: encounters.appointment_id may be written only by a '
  'transaction carrying the wumi.appointment_stamp DEFINER marker holding that exact appointment '
  'id (api_arrive_appointment). public.encounters grants full DML to authenticated (…0030:115, '
  'DF-102) and p_encounters_update''s WITH CHECK never validates this FK, so without this trigger '
  'the link is attacker-choosable. LAYER 2 is the equality-guarded fulfilled trigger.';

DROP TRIGGER IF EXISTS encounters_appointment_link_guard ON public.encounters;
CREATE TRIGGER encounters_appointment_link_guard
  BEFORE INSERT OR UPDATE ON public.encounters
  FOR EACH ROW EXECUTE FUNCTION authz.guard_encounter_appointment_link();

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) LAYER 2 — THE `fulfilled` PRODUCER (D7-20), EQUALITY-GUARDED.
--
--     Fires when a linked encounter reaches a terminal documentation state. `amended` is included
--     alongside `finished` because `api_add_encounter_addendum` (`…0060`) moves a finished
--     encounter to `amended`; an encounter that is finalized and THEN amended must still close its
--     appointment, and an appointment already `fulfilled` is simply not matched by the WHERE.
--
--     THE EQUALITY IS THE WHOLE POINT. Without `patient_id = NEW.patient_id AND organization_id =
--     NEW.organization_id`, a finished encounter carrying a FORGED appointment_id would flip an
--     ARBITRARY cross-patient / cross-facility appointment, and the only audit trail would point
--     at the attacker's own, perfectly legitimate, encounter.
--
--     `encounters.organization_id` is NULLABLE with no CHECK (DF-104). That fails CLOSED here: a
--     NULL org makes `a.organization_id = NEW.organization_id` NULL — never TRUE — so nothing is
--     flipped. Do not "fix" that with IS NOT DISTINCT FROM; a NULL-org encounter must not be able
--     to close an appointment at a named facility.
--
--     `status IN ('arrived','booked')` is what stops a resurrection: a `cancelled` or `noshow`
--     appointment is history, and finalizing an encounter that once pointed at it must not bring
--     it back. `fulfilled` STAYS inside the `…0114` EXCLUDE predicate, so this flip deliberately
--     does NOT free the slot — a completed visit must keep blocking a retro-booking of its window.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.close_appointment_on_encounter_finalize()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.appointments a
     SET status     = 'fulfilled',
         updated_at = now()
   WHERE a.id              = NEW.appointment_id
     AND a.patient_id      = NEW.patient_id          -- the equality that makes a forged link inert
     AND a.organization_id = NEW.organization_id     -- …and keeps it inside one facility
     AND a.status IN ('arrived', 'booked');

  RETURN NULL;   -- AFTER trigger: the return value is ignored
END;
$$;

COMMENT ON FUNCTION authz.close_appointment_on_encounter_finalize() IS
  'D7-20: closes the appointment a finalized/amended encounter was opened from. LAYER 2 of the '
  'cross-patient defence — the UPDATE requires patient_id AND organization_id equality with the '
  'encounter, so a forged encounters.appointment_id matches ZERO rows. Scoped to status IN '
  '(arrived, booked) so a cancelled or no-show appointment is never resurrected. fulfilled stays '
  'INSIDE the …0114 EXCLUDE predicate, so the close does not free the slot.';

DROP TRIGGER IF EXISTS encounters_close_appointment ON public.encounters;
CREATE TRIGGER encounters_close_appointment
  AFTER UPDATE OF status ON public.encounters
  FOR EACH ROW
  WHEN (
    OLD.status IS DISTINCT FROM NEW.status
    AND NEW.status IN ('finished', 'amended')
    AND NEW.appointment_id IS NOT NULL
  )
  EXECUTE FUNCTION authz.close_appointment_on_encounter_finalize();

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (4) public.api_cancel_appointment — D7-18, cancel at ANY time, no cut-off.
--
--     Gate order (each step a refusal that writes nothing):
--       1  authenticated?                         -> RAISE not_authenticated  (P0001)
--       2  active account?                        -> RAISE not_authorized     (P0001)
--       3  argument present + appointment exists  -> RAISE invalid_arguments / appointment_not_found
--       4  authority: self | proxy | staff at org -> RAISE not_authorized     (P0001)
--       5  ELIGIBLE STATUS (booked|arrived|pending) -> typed not_cancellable
--       6  the flip, scoped by status in its own WHERE (belt-and-braces against a concurrent flip)
--       7  ONE op='cancel' audit row
--
--     Step 5 exists because a `fulfilled` row is a COMPLETED CLINICAL VISIT. Without the
--     precondition a patient could "cancel" a visit that demonstrably happened, erasing it from
--     the occupying set and freeing a window that history says was used.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_cancel_appointment(
  p_appointment_id uuid,
  p_reason         text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid       uuid;
  v_appt      public.appointments%ROWTYPE;
  v_is_self   boolean := false;
  v_is_proxy  boolean := false;
  v_is_staff  boolean := false;
  v_via       text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_appointment_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_appt FROM public.appointments WHERE id = p_appointment_id;
  IF v_appt.id IS NULL THEN
    RAISE EXCEPTION 'appointment_not_found' USING ERRCODE = 'P0001';
  END IF;

  v_is_self  := (SELECT authz.is_patient_self(v_appt.patient_id));
  v_is_proxy := EXISTS (
    SELECT 1 FROM public.patient_relationships pr
    WHERE pr.patient_id    = v_appt.patient_id
      AND pr.proxy_user_id = v_uid
      AND pr.status        = 'active'
  );
  v_is_staff := (SELECT authz.has_permission('appointment.write', v_appt.organization_id))
                OR (SELECT authz.has_facility_access(v_appt.organization_id));

  IF NOT (v_is_self OR v_is_proxy OR v_is_staff) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_via := CASE WHEN v_is_self THEN 'self' WHEN v_is_proxy THEN 'proxy' ELSE 'staff' END;

  -- ELIGIBLE-STATUS PRECONDITION — a completed visit is not cancellable.
  IF v_appt.status NOT IN ('booked', 'arrived', 'pending') THEN
    RETURN jsonb_build_object(
      'cancelled', false, 'reason', 'not_cancellable',
      'id', v_appt.id, 'status', v_appt.status);
  END IF;

  -- The flip. `cancelled` leaves the …0114 EXCLUDE predicate, so the window is free IMMEDIATELY —
  -- no sweep, no bookkeeping, no vacuum wait (D7-18). Bounds and timezone are KEPT: the row stays
  -- renderable history, and appointments_timed_bounds_chk / _wall_time_chk still cover `cancelled`.
  -- Neither GENERATED wall-time column is named (naming one raises 428C9 — D7-26).
  UPDATE public.appointments
     SET status              = 'cancelled',
         cancellation_reason = COALESCE(NULLIF(btrim(COALESCE(p_reason, '')), ''), 'cancelled'),
         updated_at          = now()
   WHERE id = p_appointment_id
     AND status IN ('booked', 'arrived', 'pending')
  RETURNING * INTO v_appt;

  IF v_appt.id IS NULL THEN
    -- Lost a race with a concurrent lifecycle write; report the shape, do not guess.
    RETURN jsonb_build_object('cancelled', false, 'reason', 'not_cancellable');
  END IF;

  INSERT INTO authz.audit_log
    (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(v_appt.organization_id)),
    'patients',
    v_appt.patient_id,
    'READ',
    jsonb_build_object(
      'op',                  'cancel',
      'appointment_id',      v_appt.id::text,
      'patient_id',          v_appt.patient_id::text,
      'organization_id',     v_appt.organization_id::text,
      'cancelled_by',        v_uid::text,
      'via',                 v_via,
      'cancellation_reason', v_appt.cancellation_reason
    )
  );

  RETURN jsonb_build_object(
    'cancelled', true,
    'id',        v_appt.id,
    'status',    v_appt.status,
    'via',       v_via);
END;
$$;

COMMENT ON FUNCTION public.api_cancel_appointment(uuid, text) IS
  'D7-18 — cancel at any time, no cut-off. Authority: the booking patient (self or an ACTIVE '
  'proxy relationship) OR staff at the appointment''s organization. Refuses any status outside '
  '(booked, arrived, pending) with a typed not_cancellable, so a fulfilled clinical visit cannot '
  'be erased. `cancelled` leaves the …0114 EXCLUDE predicate, so the window re-enters the bookable '
  'pool immediately with no sweep. Writes one op=''cancel'' audit row against the patient.';

REVOKE ALL ON FUNCTION public.api_cancel_appointment(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_cancel_appointment(uuid, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (5) public.api_reschedule_appointment — D7-16. THE FILE'S LANDMINE; read §1 before editing.
--
--     Gate order. STEPS 1-8 ARE ALL REFUSALS AND ALL PRECEDE THE FIRST WRITE. Step 9 is the ONLY
--     place this function writes, and it holds BOTH writes in ONE subtransaction.
--       1  authenticated?                           -> RAISE not_authenticated       (P0001)
--       2  active account?                          -> RAISE not_authorized          (P0001)
--       3  arguments present; appointment exists    -> RAISE invalid_arguments / appointment_not_found
--       4  authority: self | proxy | staff          -> RAISE not_authorized          (P0001)
--       5  ELIGIBLE STATUS (booked|pending, or arrived for STAFF) -> typed not_reschedulable
--       6  window ordered (end > start)             -> typed not_bookable/bad_duration
--       7  overbook flag from a non-staff caller    -> typed overbook_staff_only
--          overbook flag with a blank reason        -> typed overbook_reason_required
--          overbook bypass: practitioner works here -> typed practitioner_not_at_facility
--       8  THE ONE WINDOW RULE (unless v_overbook_ok) -> typed not_bookable + detail
--       ───────────────────────────── nothing above has written anything ─────────────────────
--       9  ONE exception block: cancel the original, INSERT the replacement.
--          23P01 -> BOTH are unwound, the original is still `booked` -> typed slot_taken
--      10  ONE op='reschedule' audit row
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_reschedule_appointment(
  p_appointment_id  uuid,
  p_new_start       timestamptz,
  p_new_end         timestamptz,
  p_is_overbook     boolean DEFAULT false,
  p_overbook_reason text    DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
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
$$;

COMMENT ON FUNCTION public.api_reschedule_appointment(
  uuid, timestamptz, timestamptz, boolean, text) IS
  'D7-16 — move an appointment to a new window, linking the replacement to the original through '
  'previous_appointment_id (FHIR R5 Appointment.previousAppointment). Carries THE ONE WINDOW RULE '
  'identically to api_book_appointment: authz.is_bookable_window on every path, bypassed only by '
  'staff + the flag + a non-blank reason (D7-05); a PATIENT passing p_is_overbook is REFUSED. '
  'ORDERING IS THE CORRECTNESS CONTRACT (RESEARCH LBF-10): every refusal is evaluated BEFORE the '
  'original is touched, and the cancel + INSERT share ONE exception block so a 23P01 unwinds both '
  'and leaves the original still booked. A plain RETURN between those two writes would destroy '
  'the patient''s appointment — a plpgsql BEGIN..EXCEPTION block RETAINS its work on a normal '
  'RETURN. Writes one op=''reschedule'' audit row against the patient.';

REVOKE ALL ON FUNCTION public.api_reschedule_appointment(
  uuid, timestamptz, timestamptz, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_reschedule_appointment(
  uuid, timestamptz, timestamptz, boolean, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (6) public.api_arrive_appointment — D7-20, the clinical hand-off.
--
--     Flips the appointment to `arrived`, opens (or RESUMES — DF-57) the treatment encounter
--     through the Phase-4 bootstrap, and stamps the link under the DEFINER marker.
--
--     RESUMES, NEVER DUPLICATES. `api_start_treatment_encounter` (`…0069`) reuses the CALLER'S OWN
--     still-open encounter for (patient, acting facility, recorded_by = me) — the DF-57 fix for a
--     worklist that had accumulated 16 draft encounters from one dev session. Marking arrived
--     twice must therefore leave ONE in-progress encounter, which is what row (22) measures.
--
--     ELIGIBLE STATUS is (booked, arrived) — `arrived` included so the call is IDEMPOTENT, which
--     is what makes the two-arrives test meaningful rather than an error path.
--
--     The bootstrap enforces its own `encounter.write` permission at the acting facility and
--     RAISEs P0001 if the caller lacks it. That RAISE aborts this whole function, so a caller who
--     passes the (broad) staff gate but cannot document clinically leaves NO half-state: the
--     `arrived` flip is rolled back with it. Deliberately not pre-empted with a duplicate check —
--     one owner for that rule (`…0069`), not two that can drift.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_arrive_appointment(
  p_appointment_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_appt       public.appointments%ROWTYPE;
  v_is_staff   boolean := false;
  v_resumed    boolean := false;
  v_bootstrap  jsonb;
  v_encounter  uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_appointment_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_appt FROM public.appointments WHERE id = p_appointment_id;
  IF v_appt.id IS NULL THEN
    RAISE EXCEPTION 'appointment_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- STAFF ONLY (D7-19/D7-20): arriving a patient is a front-desk / clinical act. A patient cannot
  -- mark themselves arrived, so `arrived` remains a statement the facility made.
  v_is_staff := (SELECT authz.has_permission('appointment.write', v_appt.organization_id))
                OR (SELECT authz.has_facility_access(v_appt.organization_id));

  IF NOT v_is_staff THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF v_appt.status NOT IN ('booked', 'arrived') THEN
    RETURN jsonb_build_object(
      'arrived', false, 'reason', 'not_arrivable',
      'id', v_appt.id, 'status', v_appt.status);
  END IF;

  -- Measured BEFORE the bootstrap runs, so `resumed` is an observation rather than an inference.
  v_resumed := EXISTS (
    SELECT 1 FROM public.encounters e
    WHERE e.patient_id      = v_appt.patient_id
      AND e.organization_id = v_appt.organization_id
      AND e.recorded_by     = v_uid
      AND e.status          = 'in-progress'
  );

  UPDATE public.appointments
     SET status = 'arrived', updated_at = now()
   WHERE id = p_appointment_id
     AND status IN ('booked', 'arrived')
  RETURNING * INTO v_appt;

  IF v_appt.id IS NULL THEN
    RETURN jsonb_build_object('arrived', false, 'reason', 'not_arrivable');
  END IF;

  -- The …0069 bracket: opens or RESUMES, mints the has_patient_access grant, writes its own
  -- purpose-carrying READ row, and returns {encounter_id, correlation_id, record}.
  v_bootstrap := public.api_start_treatment_encounter(
                   v_appt.patient_id, v_appt.organization_id, 'treatment');
  v_encounter := (v_bootstrap->>'encounter_id')::uuid;

  -- Stamp the link under the DEFINER marker, which names THIS appointment and nothing else. The
  -- BEFORE guard in section (2) is what refuses every other writer.
  PERFORM set_config('wumi.appointment_stamp', v_appt.id::text, true);

  UPDATE public.encounters
     SET appointment_id = v_appt.id,
         updated_at     = now()
   WHERE id = v_encounter;

  PERFORM set_config('wumi.appointment_stamp', '', true);

  INSERT INTO authz.audit_log
    (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(v_appt.organization_id)),
    'patients',
    v_appt.patient_id,
    'READ',
    jsonb_build_object(
      'op',              'arrive',
      'appointment_id',  v_appt.id::text,
      'patient_id',      v_appt.patient_id::text,
      'organization_id', v_appt.organization_id::text,
      'encounter_id',    v_encounter::text,
      'resumed',         v_resumed,
      'arrived_by',      v_uid::text
    )
  );

  RETURN jsonb_build_object(
    'arrived',        true,
    'id',             v_appt.id,
    'status',         v_appt.status,
    'encounter_id',   v_encounter,
    'correlation_id', v_bootstrap->>'correlation_id',
    'resumed',        v_resumed,
    'record',         v_bootstrap->'record');
END;
$$;

COMMENT ON FUNCTION public.api_arrive_appointment(uuid) IS
  'D7-20 — the clinical hand-off: flips the appointment to `arrived`, opens or RESUMES the '
  'caller''s treatment encounter through the …0069 bootstrap (DF-57 — two arrives yield ONE '
  'in-progress encounter), and stamps encounters.appointment_id under the transaction-local '
  'wumi.appointment_stamp DEFINER marker that names exactly this appointment. STAFF ONLY. '
  'Idempotent: `arrived` is an eligible input status. Writes one op=''arrive'' audit row against '
  'the patient (the bootstrap writes its own purpose-carrying READ row — they are different '
  'records).';

REVOKE ALL ON FUNCTION public.api_arrive_appointment(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_arrive_appointment(uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (7) public.api_mark_noshow — D7-19. STAFF, MANUALLY, ALWAYS.
--
--     There is deliberately NO automated sweep. A no-show is a clinical/administrative JUDGEMENT
--     ("the patient did not attend"), not a clock fact — a patient stuck in traffic who arrives at
--     09:40 for a 09:30 slot has not no-showed, and a cron job cannot tell the difference. An
--     automated sweep would also write rows with no actor, which is precisely what the immutable
--     audit trail exists to prevent. If a sweep is ever wanted it is a NEW deliberate decision,
--     not a convenience to be added here.
--
--     `noshow` LEAVES the …0114 predicate (the time has passed; the practitioner's past hour must
--     not stay blocked against a retro correction — LBF-9).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_mark_noshow(
  p_appointment_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid;
  v_appt     public.appointments%ROWTYPE;
  v_is_staff boolean := false;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_appointment_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_appt FROM public.appointments WHERE id = p_appointment_id;
  IF v_appt.id IS NULL THEN
    RAISE EXCEPTION 'appointment_not_found' USING ERRCODE = 'P0001';
  END IF;

  v_is_staff := (SELECT authz.has_permission('appointment.write', v_appt.organization_id))
                OR (SELECT authz.has_facility_access(v_appt.organization_id));

  IF NOT v_is_staff THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF v_appt.status NOT IN ('booked', 'arrived') THEN
    RETURN jsonb_build_object(
      'marked', false, 'reason', 'not_noshowable',
      'id', v_appt.id, 'status', v_appt.status);
  END IF;

  UPDATE public.appointments
     SET status = 'noshow', updated_at = now()
   WHERE id = p_appointment_id
     AND status IN ('booked', 'arrived')
  RETURNING * INTO v_appt;

  IF v_appt.id IS NULL THEN
    RETURN jsonb_build_object('marked', false, 'reason', 'not_noshowable');
  END IF;

  INSERT INTO authz.audit_log
    (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(v_appt.organization_id)),
    'patients',
    v_appt.patient_id,
    'READ',
    jsonb_build_object(
      'op',              'noshow',
      'appointment_id',  v_appt.id::text,
      'patient_id',      v_appt.patient_id::text,
      'organization_id', v_appt.organization_id::text,
      'marked_by',       v_uid::text
    )
  );

  RETURN jsonb_build_object(
    'marked', true,
    'id',     v_appt.id,
    'status', v_appt.status);
END;
$$;

COMMENT ON FUNCTION public.api_mark_noshow(uuid) IS
  'D7-19 — staff mark a no-show MANUALLY; there is deliberately no automated sweep (a no-show is a '
  'judgement, not a clock fact, and a cron job would write rows with no actor). STAFF ONLY, '
  'eligible from (booked, arrived). `noshow` leaves the …0114 EXCLUDE predicate so the past hour '
  'is not held against a retro correction. Writes one op=''noshow'' audit row against the patient.';

REVOKE ALL ON FUNCTION public.api_mark_noshow(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_mark_noshow(uuid) TO authenticated;
