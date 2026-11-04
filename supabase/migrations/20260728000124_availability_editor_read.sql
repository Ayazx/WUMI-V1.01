-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 124 (Phase 7 · plan 07-14) — THE AVAILABILITY EDITOR'S READ SEAM.
--
-- ONE audited-free read that answers everything `manage_availability_screen.dart` needs before
-- it can render a single row: the caller's TWO authority tiers, the practitioner's own label,
-- the facility zone + facility-local date, the weekly template, the per-day overrides, the
-- delegate list WITH NAMES, and a per-date count of appointments already booked.
-- (D7-01 · D7-35 · APPT-01)
--
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- ── WHY THIS EXISTS AT ALL — three things the client provably cannot reach ──────────────────
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- This plan is a Flutter plan. A migration was added only after establishing that each of the
-- three facts below has NO client path, measured against the shipped catalog rather than
-- assumed. Restating any of them in Dart would be two layers describing different things — the
-- exact failure incident M-004 records seven times.
--
--  1. THE TWO AUTHORITY TIERS.
--     `authz.can_edit_availability` and `authz.can_grant_availability_delegate` (`…0115`) are the
--     gates, and they are DIFFERENT: a delegate may edit the hours but must never appoint further
--     delegates. Both live in `authz`, which is absent from the PostgREST schema list
--     (`…0014`'s own header states this), so a client cannot call either. Their admin branch is
--     an EXISTS over the PRACTITIONER's memberships at a facility where the CALLER holds
--     `availability.write` — a doctor's client can see neither side of that.
--
--  2. THE DELEGATE NAMES.
--     `public.availability_delegates` stores `delegate_user_id` and nothing else. The name lives
--     in `public.profiles`, whose SELECT policy (`…0010:33`) admits another user's row ONLY with
--     `users.view` — which a doctor does not hold. Without this read the delegate list renders
--     raw uuids, which is not a shippable screen.
--
--  3. THE "CLOSING HOURS THAT ALREADY CONTAIN BOOKINGS" COUNT.
--     The editor must state, before saving, how many appointments already sit in the hours being
--     closed. The only shipped read that would answer it is `api_get_provider_schedule`
--     (`…0116`), which returns PHI and writes an audit row per call — wrong on both counts for a
--     configuration screen that would fire it on every switch flip. This returns COUNTS ONLY:
--     `{date -> n}`. No id, no patient, no time.
--
-- ── WHAT IT DELIBERATELY DOES NOT DO ────────────────────────────────────────────────────────
--   • No writes. The three `…0115` editor RPCs remain the only write path, each with its own
--     authority re-check and its own audit row. This read cannot be used to change anything.
--   • No audit row — the `…0115` / `…0045` stance for non-PHI configuration reads, applied to a
--     payload that carries no patient-identifying column at all. The COUNT branch reads
--     `public.appointments` under DEFINER rights; see the boundary note on it below.
--   • No new table, no new column, no new grant on any existing table.
--
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- ── THE READ BOUNDARY, STATED (M-003: what ELSE does this expose, and to whom?) ─────────────
-- ════════════════════════════════════════════════════════════════════════════════════════════
-- The function is SECURITY DEFINER, so it bypasses RLS and must carry its own gate. The gate is
-- the SAME disjunction `p_practitioner_availability_select` (`…0115:484`) already publishes —
-- `can_edit_availability(practitioner) OR has_facility_access(organization)` — so this read can
-- never disclose a template row that a direct `SELECT` would have refused. Three sub-payloads
-- are narrowed BELOW that gate rather than riding on it:
--
--   • `delegates` is emitted ONLY when can_edit_availability is true. A plain facility member
--     (the permission-denied state) gets `null`, not `[]` — an empty array would read as "nobody
--     can edit these times", which is a different and false statement. The UI omits the section.
--   • `booked_by_date` is emitted ONLY when can_edit_availability is true. It is a count, but it
--     is a count OF PATIENT ACTIVITY, so it goes to the people who may act on it.
--   • `practitioner_label` is a staff member's own name; every caller admitted by the gate is
--     either that practitioner, their delegate, an admin over them, or a co-member of their
--     facility — all of whom already see the name on the schedule surfaces.
--
-- plpgsql, never LANGUAGE sql: the planner INLINES a plain-SQL DEFINER function, stripping the
-- definer context and re-triggering RLS in the CALLER's context (ENGINEERING.md "What NOT to Use").
--
-- ── TIME KINDS (the `…0115` contract, unchanged) ─────────────────────────────────────────────
--   WALL TIME  starts_at_local / ends_at_local — emitted as `HH24:MI` TEXT, never as a timestamp.
--              A wall time crossing a zone conversion on its way to the client is the whole class
--              of bug `…0115` was written to prevent.
--   DATE       override_date, effective_from/to, today, and every `booked_by_date` key — emitted
--              as `YYYY-MM-DD` TEXT, resolved in the FACILITY's zone, never midnight-UTC.
--   DURATION   slot_minutes — an integer count of minutes.
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- ── The horizon the booked counts cover ─────────────────────────────────────────────────────
-- 90 facility-local days forward from the facility's own today. Long enough that closing a
-- weekday sees the bookings a patient could realistically already hold (the booking horizon
-- `AvailabilityRepository.horizonDays` is 14), short enough that the count is one index scan.
-- Past appointments are excluded deliberately: closing a day cannot affect an appointment that
-- has already happened, and counting them would inflate the warning into noise.

CREATE OR REPLACE FUNCTION public.api_get_availability_editor(
  p_practitioner_id uuid,
  p_organization_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_can_edit   boolean;
  v_can_grant  boolean;
  v_visible    boolean;
  v_zone       text;
  v_today      date;
  v_label      text;
  v_weekly     jsonb;
  v_overrides  jsonb;
  v_delegates  jsonb;
  v_booked     jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_practitioner_id IS NULL OR p_organization_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  v_can_grant := authz.can_grant_availability_delegate(p_practitioner_id);
  v_can_edit  := authz.can_edit_availability(p_practitioner_id);

  -- The gate, mirroring the table's own SELECT policy rather than inventing a second one.
  v_visible := v_can_edit OR authz.has_facility_access(p_organization_id);
  IF NOT v_visible THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- The practitioner's own name for the "· Dr {name}" title. NULL is a legitimate answer (a
  -- lazily-provisioned practitioner row carries no name yet) and the client falls back to the
  -- unqualified title rather than inventing one.
  SELECT NULLIF(btrim(COALESCE(pr.given_name, '') || ' ' || COALESCE(pr.family_name, '')), '')
    INTO v_label
  FROM public.practitioners pr
  WHERE pr.id = p_practitioner_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown_practitioner' USING ERRCODE = 'P0001';
  END IF;

  v_zone  := authz.facility_zone(p_organization_id);
  v_today := (now() AT TIME ZONE v_zone)::date;

  -- ── The weekly template. EVERY row, active or not, ordered so the editor's seven day rows
  --    read the same way every time. `active=false` rows are the "closed day" state: `…0115`
  --    ships no DELETE verb for a template rule, so deactivation IS how a day is closed, and an
  --    editor that hid them could never re-open one.
  SELECT COALESCE(jsonb_agg(r ORDER BY r->>'weekday', r->>'starts_at_local'), '[]'::jsonb)
    INTO v_weekly
  FROM (
    SELECT jsonb_build_object(
             'id',              a.id,
             'weekday',         a.weekday,
             'starts_at_local', to_char(a.starts_at_local, 'HH24:MI'),
             'ends_at_local',   to_char(a.ends_at_local,   'HH24:MI'),
             'slot_minutes',    a.slot_minutes,
             'effective_from',  to_char(a.effective_from, 'YYYY-MM-DD'),
             'effective_to',    to_char(a.effective_to,   'YYYY-MM-DD'),
             'active',          a.active
           ) AS r
    FROM public.practitioner_availability a
    WHERE a.practitioner_id = p_practitioner_id
      AND a.organization_id = p_organization_id
  ) rows;

  -- ── The overrides. PAST ones are returned too — the UI greys them with a "Past" marker
  --    (UI-SPEC surface 13 § Partial), and dropping them here would make that state unreachable.
  SELECT COALESCE(jsonb_agg(r ORDER BY r->>'override_date'), '[]'::jsonb)
    INTO v_overrides
  FROM (
    SELECT jsonb_build_object(
             'id',              o.id,
             'override_date',   to_char(o.override_date, 'YYYY-MM-DD'),
             'kind',            o.kind,
             'starts_at_local', to_char(o.starts_at_local, 'HH24:MI'),
             'ends_at_local',   to_char(o.ends_at_local,   'HH24:MI'),
             'slot_minutes',    o.slot_minutes,
             'reason',          o.reason
           ) AS r
    FROM public.practitioner_availability_overrides o
    WHERE o.practitioner_id = p_practitioner_id
      AND o.organization_id = p_organization_id
  ) rows;

  -- ── The delegates, with the names the client cannot read for itself. Only ACTIVE rows: a
  --    revoked delegate is not "someone who can edit my times", and listing them greyed would
  --    turn a permission record into a history log.
  IF v_can_edit THEN
    SELECT COALESCE(jsonb_agg(r ORDER BY r->>'label' NULLS LAST), '[]'::jsonb)
      INTO v_delegates
    FROM (
      SELECT jsonb_build_object(
               'user_id',    d.delegate_user_id,
               'label',      p.display_name,
               -- The RAW role token; the client localizes it. `api_search_consent_grantees`
               -- (`…0045:129`) publishes the identical shape, so the picker and the list cannot
               -- describe the same person two different ways.
               'role',       ucr.role,
               'granted_at', to_char(d.created_at AT TIME ZONE v_zone, 'YYYY-MM-DD')
             ) AS r
      FROM public.availability_delegates d
      LEFT JOIN public.profiles          p   ON p.id       = d.delegate_user_id
      LEFT JOIN authz.user_coarse_roles  ucr ON ucr.user_id = d.delegate_user_id
      WHERE d.practitioner_id = p_practitioner_id
        AND d.active
    ) rows;
  ELSE
    -- NULL, not []. See the boundary note: "[]" would assert something false.
    v_delegates := NULL;
  END IF;

  -- ── The booked counts, per FACILITY-LOCAL calendar date. Counts only.
  --    The status set is `…0114`'s own EXCLUDE predicate minus `fulfilled` (a finished visit
  --    cannot be disturbed by closing a future day), so the number the editor shows is the
  --    number of appointments that are actually still standing.
  IF v_can_edit THEN
    SELECT COALESCE(jsonb_object_agg(d.day, d.n), '{}'::jsonb)
      INTO v_booked
    FROM (
      SELECT to_char((a.start_time AT TIME ZONE v_zone)::date, 'YYYY-MM-DD') AS day,
             count(*) AS n
      FROM public.appointments a
      WHERE a.practitioner_id = p_practitioner_id
        AND a.organization_id = p_organization_id
        AND a.status IN ('booked', 'arrived')
        AND a.start_time IS NOT NULL
        AND (a.start_time AT TIME ZONE v_zone)::date >= v_today
        AND (a.start_time AT TIME ZONE v_zone)::date <  v_today + 90
      GROUP BY 1
    ) d;
  ELSE
    v_booked := NULL;
  END IF;

  RETURN jsonb_build_object(
    'can_edit',           v_can_edit,
    'can_grant_delegate', v_can_grant,
    'practitioner_label', v_label,
    'timezone',           v_zone,
    'today',              to_char(v_today, 'YYYY-MM-DD'),
    'weekly',             v_weekly,
    'overrides',          v_overrides,
    'delegates',          v_delegates,
    'booked_by_date',     v_booked
  );
END;
$$;

COMMENT ON FUNCTION public.api_get_availability_editor(uuid, uuid) IS
  'D7-35 — the availability editor''s single read: the caller''s TWO authority tiers '
  '(can_edit_availability / can_grant_availability_delegate), the practitioner label, the '
  'facility zone + facility-local today, the weekly template (active AND inactive rows), the '
  'per-day overrides (including past ones), the ACTIVE delegate list WITH names, and a '
  'count-only {date -> n} map of still-standing appointments over 90 facility-local days. '
  'Gated by the same disjunction p_practitioner_availability_select publishes; the delegate list '
  'and the counts are narrowed to can_edit_availability and are NULL (never []) below it. '
  'Read-only, no audit row, no PHI. plpgsql SECURITY DEFINER — never LANGUAGE sql.';

REVOKE ALL ON FUNCTION public.api_get_availability_editor(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_availability_editor(uuid, uuid) TO authenticated;
