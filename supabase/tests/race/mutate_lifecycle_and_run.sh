#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════════════════════════════
# Phase-7 — THE COMMITTED MUTATION DRIVER for the LIFECYCLE (D7-16/18/19/20) and REMINDER
# (D7-22/23/24/25) proofs. This is DF-109's remedy.
#
#   bash supabase/tests/race/mutate_lifecycle_and_run.sh <mutant|all>
#   bash supabase/tests/race/mutate_lifecycle_and_run.sh L1
#   bash supabase/tests/race/mutate_lifecycle_and_run.sh all
#
# ── WHY THIS FILE EXISTS AT ALL (DF-109) ──────────────────────────────────────────────────────────
# Plans 07-06 and 07-10 each mutation-proved their suites with a harness that lived in the SESSION
# SCRATCHPAD and was never committed. The evidence was real, and then it evaporated: nothing re-runs
# it, so a future edit could reintroduce the exact defect the mutants exist to catch and the suite
# would stay green. That is not hypothetical — at the 07-16 close the SIBLING harness
# (`mutate_and_run.sh widen-predicate`) was found to have been silently un-appliable since 07-11,
# i.e. the same rot, one file over. A proof you cannot re-run is a proof you no longer have.
#
# ── HOW A MUTANT IS APPLIED, AND WHY IT NEVER CROSSES AN INTERPRETER BOUNDARY (M-044) ─────────────
# The whole apply step happens INSIDE ONE psql session: a DO block reads the live definition with
# `pg_get_functiondef`, performs ONE targeted `replace()`, and `EXECUTE`s the result. No file is
# written, no path is handed between Git Bash / Python / the container, so the class of failure that
# once made a Phase-6 mutation "pass" against an UNMUTATED function cannot occur here. The anchor is
# checked BEFORE the replace and the driver RAISEs if it is missing, so a fragment that drifts out of
# the source is a loud abort rather than a silent no-op.
#
# ── WHY THE SUITE IS RUN THROUGH psql AND NOT `supabase test db` (ledger M-025) ───────────────────
# `supabase test db` runs pg_prove in SUMMARY mode: it never prints a per-row `not ok`, so it cannot
# tell you WHICH assertion a mutant killed — and a driver that cannot name the row it turned RED is
# just asserting that something, somewhere, broke. Piping the suite straight into psql emits the raw
# TAP stream, so the driver can require the EXACT rows the mutant is supposed to falsify.
#
# ── WHAT "PASS" MEANS HERE ────────────────────────────────────────────────────────────────────────
# PASS = the mutation was proven applied from the catalog AND every row it is supposed to kill went
# RED. A mutant that applies and kills NOTHING is a FAIL (the assertions do not discriminate); a
# mutant that kills rows it was not supposed to touch is REPORTED, because that is information about
# coupling, not a pass on its own.
#
# Restore is ALWAYS a full `supabase db reset` — never a re-apply of "the owning migration", and
# never `git checkout --` (M-024). The owning-migration restore is what this file USED to do, and it
# was abandoned because it silently reverted a shipped fix: a function's owning file is not
# necessarily its LAST definition, and re-applying `…0121` DOWNGRADED `reminders_tick`, which
# `…0123` had redefined. `db reset` replays the committed chain in order, which is the only thing
# true by construction — and it rebuilds INDEXES too, which is what makes the two-part R4/R5 mutants
# safe to restore by the same mechanism. A checkout, meanwhile, would destroy uncommitted work and
# can silently revert your own implementation so the verdict flatters you. Full detail at restore().
# ═══════════════════════════════════════════════════════════════════════════════════════════════════
set -uo pipefail

MODE="${1:-}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DB_CONTAINER="${DB_CONTAINER:-supabase_db_wumi-health}"

MIG_LIFECYCLE="$REPO_ROOT/supabase/migrations/20260727000119_appointment_lifecycle_rpcs.sql"
MIG_REMINDERS="$REPO_ROOT/supabase/migrations/20260727000121_reminders.sql"
SUITE_BOOKING="$REPO_ROOT/supabase/tests/appointment_booking_test.sql"
SUITE_REMINDERS="$REPO_ROOT/supabase/tests/appointment_reminders_test.sql"

OUT_DIR="$REPO_ROOT/.scratch/lifecycle-mutation"
mkdir -p "$OUT_DIR"

# The cached 2.109.1 binary, invoked directly. `npx --no-install supabase` resolves the LATEST tag
# (2.110.0), which is not in the npx cache, so it dies before running anything (07-01 deviation 1).
SUPABASE="${SUPABASE_BIN:-supabase}"  # the Supabase CLI on PATH; set SUPABASE_BIN to use another binary

ALL_MUTANTS="L1 L2 L3 L4 L5 L6 L7 R1 R2 R3 R4 R5 R6 R7"

usage() {
  echo "usage: bash supabase/tests/race/mutate_lifecycle_and_run.sh <$(echo $ALL_MUTANTS | tr ' ' '|')|all>" >&2
  exit 64
}
[ -n "$MODE" ] || usage

psql_run() { docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -qtAX; }
psql_tap() { docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -qtAX; }

# ── Per-mutant metadata. `SUBS` is emitted by emit_subs() as a psql DO block. ──────────────────────
# EXPECTED_RED is the row-number list the mutant MUST kill (from 07-06-SUMMARY / 07-10-SUMMARY).
mutant_meta() {
  case "$1" in
    L1) FN=api_reschedule_appointment; SUITE="$SUITE_BOOKING";   MIG="$MIG_LIFECYCLE"; EXPECTED_RED="20 21 64 68"
        DESC="the window gate moved BELOW the cancel, refusing with a plain RETURN (the LBF-10 destruction ordering)" ;;
    L2) FN=api_reschedule_appointment; SUITE="$SUITE_BOOKING";   MIG="$MIG_LIFECYCLE"; EXPECTED_RED="21 59"
        DESC="overbook is no longer staff-only on the reschedule writer" ;;
    L3) FN=api_reschedule_appointment; SUITE="$SUITE_BOOKING";   MIG="$MIG_LIFECYCLE"; EXPECTED_RED="20"
        DESC="the window gate becomes patient-only (staff skip it)" ;;
    L4) FN=close_appointment_on_encounter_finalize; SUITE="$SUITE_BOOKING"; MIG="$MIG_LIFECYCLE"; EXPECTED_RED="23 67"
        DESC="the fulfilled trigger loses its organization_id equality" ;;
    L5) FN=close_appointment_on_encounter_finalize; SUITE="$SUITE_BOOKING"; MIG="$MIG_LIFECYCLE"; EXPECTED_RED="23 67"
        DESC="the fulfilled trigger loses its patient_id equality" ;;
    L6) FN=guard_encounter_appointment_link; SUITE="$SUITE_BOOKING"; MIG="$MIG_LIFECYCLE"; EXPECTED_RED="24"
        DESC="the encounters.appointment_id link guard stops refusing" ;;
    L7) FN=api_cancel_appointment;     SUITE="$SUITE_BOOKING";   MIG="$MIG_LIFECYCLE"; EXPECTED_RED="19"
        DESC="the eligible-status precondition on cancel never fires" ;;
    R1) FN=reminders_tick;             SUITE="$SUITE_REMINDERS"; MIG="$MIG_REMINDERS";  EXPECTED_RED="3"
        DESC="the tick no longer gates on the appointment being live" ;;
    R2) FN=reminders_tick;             SUITE="$SUITE_REMINDERS"; MIG="$MIG_REMINDERS";  EXPECTED_RED="1 2 3 9"
        DESC="the past guard is removed (a past appointment still reminds)" ;;
    R3) FN=reminders_tick;             SUITE="$SUITE_REMINDERS"; MIG="$MIG_REMINDERS";  EXPECTED_RED="12 13"
        DESC="the provider surname is injected into the notification title (D7-24 PHI leak)" ;;
    # R4 and R5 are TWO-PART mutants — the function AND the index it writes through — and that is
    # not thoroughness, it is the only shape in which they can be complete. Row (24) asserts the
    # SHAPE OF THE TWO UNIQUE INDEXES (`provider_notification_ledger_digest_uniq` / `_alert_uniq`)
    # and for a dedup ledger the KEY *IS* the index, so no edit to a FUNCTION can ever falsify it.
    # Shipped function-only they reproduced everything in the 07-10 record EXCEPT (24) — R4 -> RED
    # 17 18 22, R5 -> RED 20 21 22 23 — and EXPECTED_RED was deliberately NOT trimmed to make them
    # green, because fitting the guard to the result is the exact anti-pattern this file exists to
    # prevent. Each now re-keys its OWN index to say the same thing its function mutation says, so
    # (24) goes red because the SHAPE CHANGED and not because the object vanished.
    #   ⚠ R5 also kills (23), which the 07-10 record does not list: pinning every digest to one
    #     arbitrary facility moves those rows out of row (23)'s facility filter. That is real
    #     coupling and is REPORTED, never trimmed away — see "WHAT PASS MEANS HERE".
    R4) FN=provider_digest_tick;       SUITE="$SUITE_REMINDERS"; MIG="$MIG_REMINDERS";  EXPECTED_RED="17 18 22 24"
        DESC="the per-appointment alert key is bound to the facility-day instead (function + alert index)" ;;
    R5) FN=provider_digest_tick;       SUITE="$SUITE_REMINDERS"; MIG="$MIG_REMINDERS";  EXPECTED_RED="20 21 22 24"
        DESC="the digest key loses facility_id (function + digest index)" ;;
    R6) FN=provider_digest_tick;       SUITE="$SUITE_REMINDERS"; MIG="$MIG_REMINDERS";  EXPECTED_RED="16"
        DESC="the digest hour gate always fires" ;;
    R7) FN=api_set_reminder_preferences; SUITE="$SUITE_REMINDERS"; MIG="$MIG_REMINDERS"; EXPECTED_RED="29"
        DESC="reminder preferences accept another user's rows" ;;
    *) usage ;;
  esac
}

# ── The substitution bodies. Each emits a complete psql script on stdout. ──────────────────────────
# Dollar-quoted with unique tags so the fragments (which contain quotes, and in some cases `$$`)
# survive verbatim. The anchor check is INSIDE the DO block: a drifted fragment RAISEs.
#
# Each branch also sets the globals run_one proves the mutation from:
#   APPLIED_NEEDLE — the marker `pg_proc.prosrc` must carry (or `__policy__` for the RLS mutant).
#   APPLIED_INDEX  — TWO-PART mutants only: `<index name>|<the key + predicate the catalog must
#                    now render>`. Empty for every mutant that touches no index.
emit_subs() {
  # Cleared per call so a two-part mutant's index proof can never leak into the NEXT mutant in
  # `all` mode and be reported as proof about something it never touched.
  APPLIED_INDEX=''
  case "$1" in
  L1) cat <<'SQL'
DO $mut$
DECLARE d text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO d FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='api_reschedule_appointment';
  IF d IS NULL THEN RAISE EXCEPTION 'L1: function not found'; END IF;
  IF position($o1$  IF NOT v_overbook_ok THEN$o1$ in d) = 0 THEN RAISE EXCEPTION 'L1: anchor A missing'; END IF;
  IF position($o2$    INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status,$o2$ in d) = 0 THEN RAISE EXCEPTION 'L1: anchor B missing'; END IF;
  d := replace(d, $o1$  IF NOT v_overbook_ok THEN$o1$, $n1$  IF false THEN$n1$);
  d := replace(d,
    $o2$    INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status,$o2$,
    $n2$    IF NOT v_overbook_ok AND NOT authz.is_bookable_window(
             v_appt.practitioner_id, v_appt.organization_id, p_new_start, p_new_end) THEN
      RETURN jsonb_build_object('rescheduled', false, 'reason', 'not_bookable',
                                'detail', 'mutant_L1_gate_below_the_cancel');
    END IF;
    INSERT INTO public.appointments
      (patient_id, organization_id, practitioner_id, status,$n2$);
  EXECUTE d;
END $mut$;
SQL
    APPLIED_NEEDLE='mutant_L1_gate_below_the_cancel' ;;

  L2) cat <<'SQL'
DO $mut$
DECLARE d text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO d FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='api_reschedule_appointment';
  IF position($o1$  IF COALESCE(p_is_overbook, false) AND NOT v_is_staff THEN$o1$ in d) = 0
    THEN RAISE EXCEPTION 'L2: anchor missing'; END IF;
  d := replace(d, $o1$  IF COALESCE(p_is_overbook, false) AND NOT v_is_staff THEN$o1$,
                  $n1$  IF false THEN  -- mutant_L2_overbook_not_staff_only$n1$);
  EXECUTE d;
END $mut$;
SQL
    APPLIED_NEEDLE='mutant_L2_overbook_not_staff_only' ;;

  L3) cat <<'SQL'
DO $mut$
DECLARE d text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO d FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='api_reschedule_appointment';
  IF position($o1$  IF NOT v_overbook_ok THEN$o1$ in d) = 0
    THEN RAISE EXCEPTION 'L3: anchor missing'; END IF;
  d := replace(d, $o1$  IF NOT v_overbook_ok THEN$o1$,
                  $n1$  IF NOT v_overbook_ok AND NOT v_is_staff THEN  -- mutant_L3_window_gate_patient_only$n1$);
  EXECUTE d;
END $mut$;
SQL
    APPLIED_NEEDLE='mutant_L3_window_gate_patient_only' ;;

  L4) cat <<'SQL'
DO $mut$
DECLARE d text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO d FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='authz' AND p.proname='close_appointment_on_encounter_finalize';
  IF position($o1$     AND a.organization_id = NEW.organization_id$o1$ in d) = 0
    THEN RAISE EXCEPTION 'L4: anchor missing'; END IF;
  d := replace(d, $o1$     AND a.organization_id = NEW.organization_id$o1$,
                  $n1$     AND true -- mutant_L4_no_org_equality$n1$);
  EXECUTE d;
END $mut$;
SQL
    APPLIED_NEEDLE='mutant_L4_no_org_equality' ;;

  L5) cat <<'SQL'
DO $mut$
DECLARE d text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO d FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='authz' AND p.proname='close_appointment_on_encounter_finalize';
  IF position($o1$     AND a.patient_id      = NEW.patient_id$o1$ in d) = 0
    THEN RAISE EXCEPTION 'L5: anchor missing'; END IF;
  d := replace(d, $o1$     AND a.patient_id      = NEW.patient_id$o1$,
                  $n1$     AND true -- mutant_L5_no_patient_equality$n1$);
  EXECUTE d;
END $mut$;
SQL
    APPLIED_NEEDLE='mutant_L5_no_patient_equality' ;;

  L6) cat <<'SQL'
DO $mut$
DECLARE d text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO d FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='authz' AND p.proname='guard_encounter_appointment_link';
  IF d IS NULL THEN RAISE EXCEPTION 'L6: function not found'; END IF;
  IF position($o1$    IF NEW.appointment_id IS NOT NULL AND NOT v_authorised THEN$o1$ in d) = 0
    THEN RAISE EXCEPTION 'L6: anchor A missing'; END IF;
  IF position($o2$  IF NEW.appointment_id IS DISTINCT FROM OLD.appointment_id AND NOT v_authorised THEN$o2$ in d) = 0
    THEN RAISE EXCEPTION 'L6: anchor B missing'; END IF;
  d := replace(d, $o1$    IF NEW.appointment_id IS NOT NULL AND NOT v_authorised THEN$o1$,
                  $n1$    IF false THEN  -- mutant_L6_link_guard_neutered$n1$);
  d := replace(d, $o2$  IF NEW.appointment_id IS DISTINCT FROM OLD.appointment_id AND NOT v_authorised THEN$o2$,
                  $n2$  IF false THEN  -- mutant_L6b$n2$);
  EXECUTE d;
END $mut$;
SQL
    APPLIED_NEEDLE='mutant_L6_link_guard_neutered' ;;

  L7) cat <<'SQL'
DO $mut$
DECLARE d text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO d FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='api_cancel_appointment';
  IF position($o1$  IF v_appt.status NOT IN ('booked', 'arrived', 'pending') THEN$o1$ in d) = 0
    THEN RAISE EXCEPTION 'L7: anchor A missing'; END IF;
  IF position($o2$   WHERE id = p_appointment_id
     AND status IN ('booked', 'arrived', 'pending')
  RETURNING * INTO v_appt;$o2$ in d) = 0
    THEN RAISE EXCEPTION 'L7: anchor B missing'; END IF;
  -- BOTH halves, or the mutant is inert. The precondition is only the FIRST guard: the UPDATE
  -- carries the SAME status set in its own WHERE, so neutering the precondition alone still
  -- matches zero rows and the function still refuses. Row (19) stays GREEN and the mutant proves
  -- nothing — which is exactly what this driver reported the first time it was run with only
  -- half of M7 implemented. Defence in depth is why one substitution was not enough.
  d := replace(d, $o1$  IF v_appt.status NOT IN ('booked', 'arrived', 'pending') THEN$o1$,
                  $n1$  IF false THEN  -- mutant_L7_no_eligible_status$n1$);
  d := replace(d, $o2$   WHERE id = p_appointment_id
     AND status IN ('booked', 'arrived', 'pending')
  RETURNING * INTO v_appt;$o2$,
                  $n2$   WHERE id = p_appointment_id
  RETURNING * INTO v_appt;$n2$);
  EXECUTE d;
END $mut$;
SQL
    APPLIED_NEEDLE='mutant_L7_no_eligible_status' ;;

  R1) cat <<'SQL'
DO $mut$
DECLARE d text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO d FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='reminders_tick';
  IF position($o1$    CONTINUE WHEN v_reminder_id IS NULL;$o1$ in d) = 0
    THEN RAISE EXCEPTION 'R1: anchor missing'; END IF;
  d := replace(d, $o1$    CONTINUE WHEN v_reminder_id IS NULL;$o1$,
                  $n1$    -- mutant_R1_claim_no_longer_gates_notify$n1$);
  EXECUTE d;
END $mut$;
SQL
    APPLIED_NEEDLE='mutant_R1_claim_no_longer_gates_notify' ;;

  R2) cat <<'SQL'
DO $mut$
DECLARE d text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO d FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='reminders_tick';
  -- The anchor carries the FOLLOWING comment line so it cannot also match the staleness cap,
  -- which begins with the identical `AND now() <  a.start_time` prefix.
  IF position($o1$      AND now() <  a.start_time
      -- STALENESS CAP$o1$ in d) = 0 THEN RAISE EXCEPTION 'R2: anchor missing'; END IF;
  d := replace(d, $o1$      AND now() <  a.start_time
      -- STALENESS CAP$o1$,
                  $n1$      AND true -- mutant_R2_past_guard_removed
      -- STALENESS CAP$n1$);
  EXECUTE d;
END $mut$;
SQL
    APPLIED_NEEDLE='mutant_R2_past_guard_removed' ;;

  R3) cat <<'SQL'
DO $mut$
DECLARE d text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO d FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='reminders_tick';
  IF position($o1$            'Appointment reminder')$o1$ in d) = 0
    THEN RAISE EXCEPTION 'R3: anchor missing'; END IF;
  -- Injects the REAL practitioner display name into the lock-screen title: the D7-24 leak, not a
  -- synthetic token, so rows (12)/(13) are exercised against the name they actually search for.
  -- The SURNAME specifically, from `practitioners.family_name` — not a display_name. Row (13)'s
  -- needle is aimed at the seeded practitioner's given/family name, so injecting anything else
  -- trips only row (12)'s exact-title check and leaves (13) green, which is a weaker mutant than
  -- the one 07-10 recorded ("provider surname injected into the notification title").
  d := replace(d, $o1$            'Appointment reminder')$o1$,
                  $n1$            'Appointment reminder with Dr ' ||   -- mutant_R3_provider_name_in_title
            COALESCE((SELECT pr2.family_name FROM public.appointments a2
                        JOIN public.practitioners pr2 ON pr2.id = a2.practitioner_id
                       WHERE a2.id = v_due.appointment_id), 'Unknown'))$n1$);
  EXECUTE d;
END $mut$;
SQL
    APPLIED_NEEDLE='mutant_R3_provider_name_in_title' ;;

  R4) cat <<'SQL'
DO $mut$
DECLARE d text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO d FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='provider_digest_tick';
  IF position($o1$        (recipient_uid, kind, facility_id, source_appointment_id, event_day)$o1$ in d) = 0
    THEN RAISE EXCEPTION 'R4: anchor missing'; END IF;
  -- Re-keys the per-APPOINTMENT alert on the facility DAY, so a second booking for the same
  -- provider on the same day is swallowed as a duplicate.
  d := replace(d, $o1$        (recipient_uid, kind, facility_id, source_appointment_id, event_day)
      VALUES (v_row.recipient_uid, v_row.kind, v_fac.facility_id, v_row.appointment_id, v_day)$o1$,
                  $n1$        (recipient_uid, kind, facility_id, facility_day)  -- mutant_R4_alert_key_facility_day
      VALUES (v_row.recipient_uid, v_row.kind, v_fac.facility_id, v_day)$n1$);
  EXECUTE d;
END $mut$;

-- …AND THE ALERT KEY ITSELF — the second half of the mutant, without which R4 is not R4. Row (24)
-- reads the SHAPE OF THE INDEX out of the catalog, and for a dedup ledger the KEY *IS* the index,
-- so the function edit above cannot falsify it however thoroughly it breaks the behaviour. The key
-- loses `source_appointment_id` and NOTHING else: one alert per (recipient, kind, facility-local
-- day) is exactly "bound to the facility-day instead of to the appointment" — the same sentence the
-- function half now writes, and the property row (18) counts and row (24) reads. UNIQUE-ness and
-- the partial predicate are left intact ON PURPOSE, so the index still covers exactly the alert
-- shape: this RE-KEYS the key, it does not delete it, and (24) therefore fails because the shape
-- CHANGED rather than because the object vanished.
--
-- The ledger is emptied first because the NARROWED key cannot be built over rows the live */5 cron
-- may have committed since clear_cron_residue() ran — two bookings for one provider on one day are
-- one row too many for it, and the CREATE would abort as a broken mutant rather than a verdict.
-- Same table, same reason and same wholesale DELETE as clear_cron_residue(): server-internal dedup
-- state, recreated by the suite's own ticks inside its own transaction, and rebuilt for real by
-- restore()'s db reset.
DELETE FROM public.provider_notification_ledger;
DROP INDEX IF EXISTS public.provider_notification_ledger_alert_uniq;
CREATE UNIQUE INDEX provider_notification_ledger_alert_uniq
  ON public.provider_notification_ledger (recipient_uid, kind, event_day)
  WHERE source_appointment_id IS NOT NULL;
SQL
    APPLIED_NEEDLE='mutant_R4_alert_key_facility_day'
    APPLIED_INDEX='provider_notification_ledger_alert_uniq|(recipient_uid, kind, event_day) WHERE (source_appointment_id IS NOT NULL)' ;;

  R5) cat <<'SQL'
DO $mut$
DECLARE d text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO d FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='provider_digest_tick';
  IF position($o1$        VALUES (v_row.recipient_uid, 'provider_daily_digest', v_fac.facility_id, v_day)$o1$ in d) = 0
    THEN RAISE EXCEPTION 'R5: anchor missing'; END IF;
  -- Makes the DIGEST key facility-BLIND by pinning every row to one arbitrary (FK-valid) facility,
  -- so a provider working at two facilities dedups down to a single digest.
  d := replace(d, $o1$        VALUES (v_row.recipient_uid, 'provider_daily_digest', v_fac.facility_id, v_day)$o1$,
                  $n1$        VALUES (v_row.recipient_uid, 'provider_daily_digest',  -- mutant_R5_digest_key_facility_blind
                (SELECT f9.id FROM public.facilities f9 ORDER BY f9.id LIMIT 1), v_day)$n1$);
  EXECUTE d;
END $mut$;

-- …AND THE DIGEST KEY ITSELF — the same two-part shape as R4 and for the same reason: row (24)
-- reads the index out of the catalog, so the function half alone can never turn it red. The key
-- loses `facility_id` and NOTHING else, which is precisely the property the migration's own comment
-- names ("a practitioner who works at two facilities has two schedules and must receive two
-- digests"), precisely what row (21) counts, and precisely the sentence the function half now
-- writes by pinning every digest to one facility. UNIQUE-ness and the partial predicate stay: the
-- key is RE-KEYED, not removed.
--
-- The ledger is emptied first for the same reason as R4 — the narrowed key cannot be built over
-- rows the live */5 cron may have committed since clear_cron_residue() ran, and a CREATE that
-- aborts is a broken mutant, not a verdict. Server-internal dedup state; restore()'s db reset
-- rebuilds the real index from the committed chain.
DELETE FROM public.provider_notification_ledger;
DROP INDEX IF EXISTS public.provider_notification_ledger_digest_uniq;
CREATE UNIQUE INDEX provider_notification_ledger_digest_uniq
  ON public.provider_notification_ledger (recipient_uid, kind, facility_day)
  WHERE source_appointment_id IS NULL;
SQL
    APPLIED_NEEDLE='mutant_R5_digest_key_facility_blind'
    APPLIED_INDEX='provider_notification_ledger_digest_uniq|(recipient_uid, kind, facility_day) WHERE (source_appointment_id IS NULL)' ;;

  R6) cat <<'SQL'
DO $mut$
DECLARE d text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO d FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='provider_digest_tick';
  IF position($o1$    IF v_local_now::time >= p_digest_hour_local THEN$o1$ in d) = 0
    THEN RAISE EXCEPTION 'R6: anchor missing'; END IF;
  d := replace(d, $o1$    IF v_local_now::time >= p_digest_hour_local THEN$o1$,
                  $n1$    IF true THEN  -- mutant_R6_digest_hour_gate_always_fires$n1$);
  EXECUTE d;
END $mut$;
SQL
    APPLIED_NEEDLE='mutant_R6_digest_hour_gate_always_fires' ;;

  R7) cat <<'SQL'
-- R7 mutates a POLICY, not a function: the recipient scoping on reminder_preferences lives in
-- p_reminder_preferences_select's USING clause. Widening it to `true` is the classic RLS mistake
-- (every signed-in account reads every account's preferences), which row (29) exists to catch.
DROP POLICY IF EXISTS p_reminder_preferences_select ON public.reminder_preferences;
CREATE POLICY p_reminder_preferences_select ON public.reminder_preferences
  FOR SELECT
  TO authenticated
  USING ( true );
SQL
    APPLIED_NEEDLE='__policy__' ;;
  esac
}

# ── Suite execution: raw TAP through psql, so RED rows can be NAMED. ───────────────────────────────
#
# A ROW'S IDENTITY IS THE SUITE'S OWN `(NN)` LABEL, NEVER ITS TAP ORDINAL.
#
# This function used to sed the ORDINAL out of `^not ok N`, while every EXPECTED_RED mapping
# (recorded in 07-06-SUMMARY / 07-10-SUMMARY) is written in the suites' `(NN)` labels. Those two
# numbers agreed on the day the mappings were recorded, so nothing looked wrong — and they diverge
# the moment a row is placed OUT of label order, which is not a violation of the suites'
# append-only discipline because that discipline governs the LABEL, not the execution position.
# Measured at the 07-16 close: the booking suite runs the row labelled (85) 52nd, so from ordinal
# 53 onward label = ordinal - 1.
#
# The damage was FOUR FALSE REDS in one run — L1, L2, L4, L5 — each of which reads exactly like a
# code regression (the first reading of L1/L2 was "DF-112 broke the reschedule proofs"). Re-read by
# label, all four had turned red on precisely their expected sets and nothing else. The same
# mis-identification produces a FALSE GREEN in the other direction, whenever an unrelated row
# happens to be red at the expected ordinal — which is the more dangerous half, because nobody
# investigates a pass. Labels are unique (95/95 distinct in the booking suite) and survive
# insertion; ordinals do not. Ledger M-025 — a guard is an artifact, not an oracle.
run_suite() {   # run_suite <suite-file> <out-file>; echoes the not-ok row LABELS
  psql_tap < "$1" > "$2" 2>&1
  # POSITIVE CONTROL ON THIS NEEDLE. A label matcher that silently skips unlabelled assertions
  # would report "killed nothing" for a mutant that killed plenty, so prove every REPORTED
  # assertion carries a label before believing the set below (M-025: validate the direction that
  # flatters you, not only the one you fear).
  local reported labelled
  reported="$(grep -cE '^(not ok|ok) [0-9]+' "$2")"
  labelled="$(grep -cE '^(not ok|ok) [0-9]+ - \([0-9]+\)' "$2")"
  if [ "$reported" -ne "$labelled" ]; then
    echo "  ⚠ UNLABELLED ASSERTIONS: $(( reported - labelled )) of $reported reported rows carry no (NN) label" >&2
    echo "    — those rows CANNOT be matched against EXPECTED_RED. Label them in the suite." >&2
  fi
  grep -E '^not ok [0-9]+ - \([0-9]+\)' "$2" | sed -E 's/^not ok [0-9]+ - \(([0-9]+)\).*/\1/' | tr '\n' ' '
}

# ── How many assertions actually REPORTED. ────────────────────────────────────────────────────────
# This is the guard against the failure that bit this driver on its first reminder run: a mutant that
# makes the function RAISE (broken SQL, a missing column) aborts the suite's transaction, so pgTAP
# emits NO `ok`/`not ok` lines at all. Grepping only for `not ok` then returns EMPTY, which reads as
# "the mutant killed nothing" — a FAIL verdict — when the truth is "the suite never ran". A 0/0
# result is an UNRUN check, never a verdict (M-025). Callers must treat 0 as ABORT.
suite_row_count() {   # suite_row_count <tap-file>
  local ok notok
  ok="$(grep -cE '^ok [0-9]+' "$1")"
  notok="$(grep -cE '^not ok [0-9]+' "$1")"
  echo $(( ok + notok ))
}

# ── Restore is a FULL `db reset`, never a re-apply of "the owning migration". ─────────────────────
# Re-applying one migration looks cheaper and is WRONG: a function's owning file is not necessarily
# its LAST definition. Measured at the 07-16 close — `reminders_tick` is created in …0121 and
# REDEFINED in …0123 (07-17's DF-110 proxy-recipient fix), so re-applying …0121 silently DOWNGRADED
# the live function and left the database carrying a reverted fix. The suite then failed on rows
# 1/2/3/10 for a reason that had nothing to do with the mutant, and the driver — correctly —
# refused to report a verdict. `db reset` rebuilds from the committed chain in order, which is the
# only thing that is true by construction. Same rule as mutate_and_run.sh; never `git checkout --`
# (M-024).
restore() {     # restore <ignored — kept so callers read as "restore what this mutant touched">
  "$SUPABASE" db reset > "$OUT_DIR/restore.log" 2>&1
  echo "  RESTORE_EXIT=$? (full db reset from the committed migrations)"
}

# ── Quiesce the LIVE scheduler before a reminders baseline. ───────────────────────────────────────
# `…0120` schedules `wumi-appointment-reminders` at */5 and on a long-lived local stack pg_cron
# REALLY RUNS IT — measured at the 07-16 close: 216 job runs, which had written real ledger rows and
# notifications against the SEEDED appointments.
#
# Honest scope of this helper: that residue was NOT what turned the baseline red when this driver was
# first run (clearing it changed nothing; the real cause was a restore that downgraded the function —
# see restore()). The reminders suite scopes its assertions to its OWN `7e…` cohort, so it tolerates
# cron rows against the `f7…` seed fixtures. This is kept only so a baseline does not depend on how
# long the stack happens to have been up — it is cheap insurance, not a fix for a known failure.
clear_cron_residue() {
  printf '%s' "DELETE FROM public.notifications WHERE kind IN ('appointment_reminder','provider_daily_digest','provider_schedule_alert');
               DELETE FROM public.appointment_reminders;
               DELETE FROM public.provider_notification_ledger;" | psql_run > /dev/null 2>&1
}

run_one() {
  local m="$1"
  mutant_meta "$m"
  echo
  echo "═══ MUTANT $m — $DESC"

  if [ "$SUITE" = "$SUITE_REMINDERS" ]; then
    clear_cron_residue
    echo "  (cleared the live */5 cron's committed residue before the baseline)"
  fi

  # 1. Baseline. A suite that is ALREADY red cannot prove anything about a mutant.
  local base_red
  base_red="$(run_suite "$SUITE" "$OUT_DIR/$m-baseline.tap")"
  if [ -n "${base_red// /}" ]; then
    echo "  ABORT: the suite is RED before the mutation (rows: $base_red) — fix that first"
    return 1
  fi
  echo "  baseline: 0 red rows"

  # 2. Apply, entirely inside psql (never across an interpreter boundary — M-044).
  emit_subs "$m" > "$OUT_DIR/$m-apply.sql"
  local needle="$APPLIED_NEEDLE"
  psql_run < "$OUT_DIR/$m-apply.sql" > "$OUT_DIR/$m-apply.log" 2>&1
  local apply_rc=$?
  if [ "$apply_rc" -ne 0 ]; then
    echo "  ABORT: the mutation DDL failed (exit $apply_rc):"
    sed 's/^/    | /' "$OUT_DIR/$m-apply.log"
    restore "$MIG"
    return 1
  fi

  # 3. MUTATION_APPLIED, proven from the CATALOG — never inferred from "the DDL returned 0".
  #    A POLICY mutant is not in pg_proc, so it is proven from pg_policies instead: the widened
  #    USING clause must be literally `true` AND the recipient scoping must be GONE. Checking only
  #    that `true` appeared would also pass on a policy that still carries the user_id equality.
  local applied
  if [ "$needle" = "__policy__" ]; then
    applied="$(printf "%s" "SELECT count(*) FROM pg_policies WHERE schemaname='public' AND tablename='reminder_preferences' AND policyname='p_reminder_preferences_select' AND qual = 'true' AND qual NOT LIKE '%user_id%';" | psql_run | tr -d '[:space:]')"
    [ "$applied" = "1" ] && echo "  MUTATION_APPLIED=1 (pg_policies: the USING clause is now bare true, recipient scoping gone)"
  else
    applied="$(printf "SELECT count(*) FROM pg_proc WHERE prosrc LIKE '%%%s%%';" "$needle" | psql_run | tr -d '[:space:]')"
    [ "$applied" = "1" ] && echo "  MUTATION_APPLIED=1 (pg_proc.prosrc carries $needle)"
  fi
  if [ "$applied" != "1" ]; then
    echo "  MUTATION_APPLIED=0 (catalog match count = $applied) — refusing to report a verdict"
    restore "$MIG"
    return 1
  fi

  # 3b. A TWO-PART mutant (R4/R5) also re-shapes an INDEX, and half a two-part mutant is not the
  #     mutant: proving only the function would let a silently-unapplied DROP/CREATE pass as a
  #     verdict about row (24), which reads NOTHING BUT the index. Read it back the way (24) does —
  #     `pg_indexes.indexdef` IS `pg_get_indexdef` — but BY NAME, so an index that failed to come
  #     back counts 0 instead of raising out of `::regclass` and losing the count in an error. The
  #     pattern pins the MUTATED key and is anchored at the end, so it cannot match the committed
  #     one; `UNIQUE INDEX` is required too, because a key that stopped being unique would be a
  #     different and much broader mutant than the one this claims to be.
  if [ -n "$APPLIED_INDEX" ]; then
    local ix_name="${APPLIED_INDEX%%|*}" ix_shape="${APPLIED_INDEX#*|}"
    applied="$(printf "SELECT count(*) FROM pg_indexes WHERE schemaname='public' AND indexname='%s' AND indexdef LIKE '%%UNIQUE INDEX%%%s';" "$ix_name" "$ix_shape" | psql_run | tr -d '[:space:]')"
    if [ "$applied" != "1" ]; then
      echo "  MUTATION_APPLIED=0 ($ix_name does not render as UNIQUE $ix_shape — catalog match count = $applied) — refusing to report a verdict"
      restore "$MIG"
      return 1
    fi
    echo "  MUTATION_APPLIED=1 (pg_indexes: $ix_name is now UNIQUE $ix_shape)"
  fi

  # 4. Run the suite against the MUTATED schema and NAME the rows that died.
  local red rows base_rows
  red="$(run_suite "$SUITE" "$OUT_DIR/$m-mutated.tap")"
  rows="$(suite_row_count "$OUT_DIR/$m-mutated.tap")"
  base_rows="$(suite_row_count "$OUT_DIR/$m-baseline.tap")"

  # A mutant that stops the suite REPORTING is not a mutant that killed nothing — it is a broken
  # mutant, and saying "FAIL: nothing went red" about it would be a false verdict about the CODE.
  if [ "$rows" -eq 0 ]; then
    echo "  ABORT: the suite emitted ZERO assertions under this mutant (baseline emitted $base_rows)."
    echo "         The mutation almost certainly RAISES and aborts the transaction — look for an"
    echo "         ERROR in $OUT_DIR/$m-mutated.tap. This is a broken MUTANT, not a verdict on the code."
    grep -m2 -E '^ERROR' "$OUT_DIR/$m-mutated.tap" | sed 's/^/         | /'
    restore "$MIG"
    return 1
  fi
  if [ "$rows" -lt "$base_rows" ]; then
    echo "  WARNING: the suite reported $rows assertions under the mutant but $base_rows at baseline —"
    echo "           it stopped EARLY, so rows after the abort point are unrun, not passing."
  fi
  echo "  RED rows: ${red:-<none>}  (assertions reported: $rows / baseline $base_rows)"

  # 5. Every expected row must be among them. A mutant that kills nothing is a FAIL: it means the
  #    assertions do not discriminate, which is the whole thing being tested here.
  local missing=""
  for r in $EXPECTED_RED; do
    case " $red " in *" $r "*) ;; *) missing="$missing $r" ;; esac
  done

  restore "$MIG"

  if [ -n "${missing// /}" ]; then
    echo "  RESULT: FAIL — expected rows$missing did NOT go red (expected: $EXPECTED_RED)"
    return 1
  fi
  echo "  RESULT: PASS — every expected row went RED (expected: $EXPECTED_RED)"
  return 0
}

# ── Driver ────────────────────────────────────────────────────────────────────────────────────────
echo "=== Phase-7 lifecycle/reminder mutation driver (DF-109) — mode: $MODE ==="
FAILED=""
PASSED=""
if [ "$MODE" = "all" ]; then
  for m in $ALL_MUTANTS; do
    if run_one "$m"; then PASSED="$PASSED $m"; else FAILED="$FAILED $m"; fi
  done
else
  if run_one "$MODE"; then PASSED="$PASSED $MODE"; else FAILED="$FAILED $MODE"; fi
fi

echo
echo "=== SUMMARY ==="
echo "  PASSED:$PASSED"
echo "  FAILED:${FAILED:- none}"
[ -z "${FAILED// /}" ] || exit 1
exit 0
