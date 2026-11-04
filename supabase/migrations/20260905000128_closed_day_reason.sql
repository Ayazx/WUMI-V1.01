-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 128 (Phase 7 · plan 07-16 close) — DF-113 (patient limb): tell the PATIENT why a
-- day is closed, not merely that it is.
--
-- ── WHY ─────────────────────────────────────────────────────────────────────────────────────
-- 07-UI-SPEC surface 4's closed-day empty is specified as "{Fri, 31 Jul} — the clinic is closed."
-- PLUS the recorded reason when there is one ("Eid holiday"). The reason is stored on
-- `public.practitioner_availability_overrides.reason` and 07-12 rendered the empty WITHOUT it
-- rather than inventing one, because no shipped read path returned it:
-- `api_get_available_slots` answers a closed day with an empty array and nothing else.
--
-- The PROVIDER half was closed inside this phase by reading `api_get_availability_editor`, whose
-- gate is `can_edit_availability(practitioner) OR has_facility_access(organization)`. A booking
-- patient satisfies NEITHER — read from the live catalog, not assumed — so that path genuinely
-- cannot serve this half, and the registry's own prescription was an additive sibling read.
--
-- ── WHY A DATE RANGE AND NOT A DAY ──────────────────────────────────────────────────────────
-- The client builds its date strip by fanning out `api_get_available_slots` over `horizonDays + 2`
-- = 16 concurrent per-day calls, and `availability_repository.dart` carries an explicit note that
-- sequential round-trips "would make entering the time step feel broken on a Pakistani mobile
-- network". A per-day sibling would DOUBLE that fan-out. One ranged call answers the whole strip.
--
-- ── AUTHORIZATION: THE SAME GATE AS THE READ IT EXPLAINS ────────────────────────────────────
-- Deliberately identical to `api_get_available_slots` — authenticated AND `authz.is_active` — and
-- for a stated reason: this RPC answers "why is that day empty?" about a list the same caller can
-- already fetch. A gate that let someone see the empty day but not its explanation would be an
-- arbitrary seam, and a NARROWER gate would put the reason out of reach of exactly the actor the
-- UI-SPEC wrote it for. It is SECURITY DEFINER because the base table's SELECT policy is scoped to
-- editors and facility members (`…0115`), which is correct for the TABLE and wrong for this
-- question.
--
-- ⚠ DISCLOSURE, STATED PLAINLY BECAUSE IT IS A REAL ONE: `reason` is STAFF-AUTHORED FREE TEXT, and
-- this RPC makes it patient-visible. "Eid holiday" is the intended case; "Dr Khan is having
-- surgery" would also reach every patient who opens the booking strip. That is a product decision,
-- taken by the founder on 2026-09-05 ("show the reason, per spec") with the trade-off named. The
-- availability editor's own reason field is where a warning belongs if one is ever wanted.
--
-- ── SCOPE: `closed` ONLY ────────────────────────────────────────────────────────────────────
-- A `custom` override is not a closure — it is a different set of hours, and its slots are
-- returned normally by the slots RPC. Only `kind = 'closed'` produces the zero-window day this
-- empty state describes, so only `closed` rows are returned. Rows with a NULL or blank reason are
-- returned too, with a null reason: the DATE itself is the useful half (this day is closed by an
-- override rather than merely unpublished), and suppressing the row would make "no reason
-- recorded" indistinguishable from "not closed".
-- ════════════════════════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.api_get_closed_days(
  p_practitioner_id uuid,
  p_organization_id uuid,
  p_from            date,
  p_to              date)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_uid  uuid;
  v_days jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_practitioner_id IS NULL OR p_organization_id IS NULL
     OR p_from IS NULL OR p_to IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  -- An inverted range is a caller bug, not an empty answer: returning `[]` would let a client
  -- swap its arguments and quietly render every closed day as open.
  IF p_to < p_from THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  -- BOUNDED. The client asks for 16 days; 62 leaves generous headroom for a month view without
  -- letting a caller walk the whole table in one request.
  IF (p_to - p_from) > 62 THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'date',   o.override_date,
             -- Blank normalises to NULL so the client has ONE emptiness test rather than two.
             'reason', NULLIF(btrim(COALESCE(o.reason, '')), '')
           )
           ORDER BY o.override_date
         ), '[]'::jsonb)
  INTO v_days
  FROM public.practitioner_availability_overrides o
  WHERE o.practitioner_id = p_practitioner_id
    AND o.organization_id = p_organization_id
    AND o.kind            = 'closed'
    AND o.override_date  >= p_from
    AND o.override_date  <= p_to;

  RETURN v_days;
END;
$function$;

REVOKE ALL ON FUNCTION public.api_get_closed_days(uuid, uuid, date, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.api_get_closed_days(uuid, uuid, date, date)
  TO authenticated, service_role;

COMMENT ON FUNCTION public.api_get_closed_days(uuid, uuid, date, date) IS
  'DF-113: the closed-by-override dates in a range, with the recorded reason. Same gate as '
  'api_get_available_slots, because it explains that RPC''s empty answer. Returns `closed` '
  'overrides only; a custom override is different hours, not a closure.';
