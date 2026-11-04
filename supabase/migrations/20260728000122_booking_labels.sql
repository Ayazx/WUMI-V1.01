-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration …0122 — THE TWO NARROW LABEL READS THE BOOKING FLOW NEEDS (plan 07-12).
--
--   (1) public.api_list_booking_subjects()   — D7-08 "Booking for…": the caller's OWN patient id
--                                              plus every ACTIVE proxy dependent, each with a name.
--   (2) public.api_get_appointment_labels()  — DF-111: WHO and WHERE for appointments the caller
--                                              can already see.
--
-- ── WHY THIS MIGRATION EXISTS AT ALL, GIVEN THE PHASE BACKEND WAS SEALED AT …0121 ───────────
-- (1) is not a nicety — it is a HARD PRECONDITION for booking. `public.api_book_appointment`
-- takes `p_patient_id`, and before this file there is NO read path that hands a proxy the
-- dependent's `patients.id` (`p_patients_select` is self-or-bypass, `…0025:34`), so the D7-08
-- proxy branch the booking RPC already implements was unreachable from any client. Without it
-- the "Booking for…" selector could only ever offer "You" — the affordance would read as built
-- and be structurally incapable of firing (M-045's exact shape).
--
-- (2) closes DF-111, registered by 07-11 after it measured that a patient's appointment rows can
-- disclose no practitioner or facility NAME. The founder-approved Phase-7 compositions carry a
-- provider header reading "Dr Ayesha Khan · Pediatrics · Wumi Clinic", so shipping name-less rows
-- would contradict the approved design.
--
-- ── THE DISCLOSURE ARGUMENT — MEASURED, NOT ASSERTED (M-003 / M-048) ────────────────────────
-- Neither function widens anything, on either axis:
--
--   A. THE LABELS ARE ALREADY READABLE. `public.api_search_providers` (`…0118:1146`) is
--      `GRANT EXECUTE … TO authenticated` and returns `profiles.display_name`, the specialty
--      DISPLAY strings, and `facilities.name` / `facilities.type` to ANY signed-in user — its own
--      header names "a patient browsing for a doctor" as the intended caller. (2) returns the
--      SAME four strings; it adds no field that a patient could not already obtain by typing the
--      doctor's name into the discovery search.
--
--   B. THE ROW SET IS THE POLICY'S OWN. (2) admits an appointment only when
--      `authz.is_patient_self(patient_id)` OR `authz.provider_sees_appointment(practitioner,
--      organization)` — which is `p_appointments_select`'s USING clause (`…0116:214-221`) minus
--      the txn-local bypass flag. So the ids it will label are exactly the ids the caller can
--      already `SELECT`. An id the caller cannot see is simply ABSENT from the result: the same
--      no-existence-oracle stance `api_get_appointment_detail` takes (`…0116:423`).
--
--   C. THE DEPENDENT SET IS ASKED, NOT RE-IMPLEMENTED. (1) admits a dependent only when
--      `authz.has_patient_access(p.id)` returns true — branch (4) of the resolver
--      (`…0025:105-113`), the ACTIVE proxy/guardian relationship. That same predicate already
--      admits this caller to the dependent's WHOLE clinical record through
--      `public.api_get_patient_record`, so returning a given name is strictly narrower than a
--      door that is already open. Asking the resolver rather than re-writing its EXISTS is what
--      stops the two drifting apart (M-006's "one gate, every writer" applied to a read).
--
-- ── WHY (2) TAKES AN ID ARRAY RATHER THAN SCANNING ─────────────────────────────────────────
-- A no-argument "label everything I can see" form would scan `public.appointments` and evaluate
-- two DEFINER predicates per row — unbounded as the table grows, for a labelling concern. The
-- caller has just read its rows and knows their ids, so the bounded form is both cheaper (PK
-- lookups) and narrower. The array is capped at 200; over that it RAISEs rather than silently
-- truncating, because a silently short answer would render as "this appointment has no doctor".
--
-- ── NO AUDIT ROW, DELIBERATELY ─────────────────────────────────────────────────────────────
-- Neither function crosses a PHI boundary: a practitioner's directory name, their specialty
-- display, a clinic's name and type, and — for (1) — a name the caller is already the guardian
-- of. The same reasoning, stated the same way, as `…0045:44` (grantee search),
-- `…0115` api_get_available_slots and `…0118` api_search_providers. The AUDITED read of an
-- appointment remains `api_get_appointment_detail`, which is unchanged by this file.
--
-- Depends on: `…0024` (patient_relationships), `…0025` (is_patient_self / has_patient_access),
-- `…0037` (appointments), `…0116` (provider_sees_appointment), `…0118` (specialties +
-- practitioner_specialties). Adds NO table, NO column, NO policy, NO trigger, and no grant to any
-- client role beyond EXECUTE on the two functions below.
-- Portable standard SQL (D-02): idempotent (CREATE OR REPLACE); no secrets; no local-only
-- settings; no PHI in any returned or logged string.
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_list_booking_subjects — the D7-08 "Booking for…" option list.
--
--     Returns a jsonb ARRAY, always — never null, never an object (`…0045:184`), so the client
--     has no empty-vs-error ambiguity. The SELF row is always first when it exists; a caller with
--     no `patients` row (a staff account opening the patient booking route) gets an array without
--     one, and the UI says so rather than inventing a subject.
--
--     `label` is NULL rather than a placeholder when both name parts are blank — the screen then
--     falls back to the relationship word. A fabricated "Family member" stored server-side would
--     be indistinguishable from a real name downstream (ENGINEERING.md §2.1).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_list_booking_subjects()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_result jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(sub.obj ORDER BY sub.is_self DESC, sub.label NULLS LAST), '[]'::jsonb)
  INTO v_result
  FROM (
    -- (a) the caller themselves
    SELECT
      true AS is_self,
      NULLIF(btrim(COALESCE(p.given_name, '') || ' ' || COALESCE(p.family_name, '')), '') AS label,
      jsonb_build_object(
        'patient_id',   p.id,
        'label',        NULLIF(btrim(COALESCE(p.given_name, '') || ' '
                                     || COALESCE(p.family_name, '')), ''),
        'relationship', NULL::text,
        'is_self',      true
      ) AS obj
    FROM public.patients p
    WHERE p.user_id = v_uid

    UNION ALL

    -- (b) every ACTIVE proxy dependent the consent resolver admits. The relationship row is the
    --     CANDIDATE; authz.has_patient_access is the AUTHORITY — asked, never re-implemented.
    SELECT
      false AS is_self,
      NULLIF(btrim(COALESCE(p.given_name, '') || ' ' || COALESCE(p.family_name, '')), '') AS label,
      jsonb_build_object(
        'patient_id',   p.id,
        'label',        NULLIF(btrim(COALESCE(p.given_name, '') || ' '
                                     || COALESCE(p.family_name, '')), ''),
        'relationship', r.relationship,
        'is_self',      false
      ) AS obj
    FROM public.patient_relationships r
    JOIN public.patients p ON p.id = r.patient_id
    WHERE r.proxy_user_id = v_uid
      AND r.status = 'active'
      AND p.user_id IS DISTINCT FROM v_uid          -- never list the caller twice
      AND (SELECT authz.has_patient_access(p.id))
  ) sub;

  RETURN COALESCE(v_result, '[]'::jsonb);
END;
$$;

COMMENT ON FUNCTION public.api_list_booking_subjects() IS
  'APPT-01 / D7-08 — the "Booking for…" option list: the caller''s own patient id plus every '
  'ACTIVE proxy dependent, each with a display label and the relationship word. A dependent is '
  'admitted ONLY by authz.has_patient_access (branch 4, the active guardian relationship), which '
  'already opens that patient''s whole record to this caller — so no disclosure is widened. '
  'Required for booking at all: api_book_appointment takes p_patient_id and no other read path '
  'gives a proxy the dependent''s patients.id. Always returns a jsonb ARRAY.';

REVOKE ALL ON FUNCTION public.api_list_booking_subjects() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_booking_subjects() TO authenticated;


-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_get_appointment_labels — DF-111: WHO and WHERE, for rows already visible.
--
--     Returns a jsonb OBJECT keyed by appointment id:
--       { "<uuid>": { "practitioner_label": "Ayesha Khan",
--                     "practitioner_specialty": "Pediatrics",
--                     "facility_label": "Wumi Dev Clinic",
--                     "facility_type":  "clinic" }, … }
--
--     Keyed rather than an array so the client joins by id with no ordering assumption, and so an
--     id the caller may NOT see is simply missing rather than present-with-nulls (which would be
--     an existence oracle wearing a null's clothes).
--
--     `practitioner_specialty` is the PRIMARY specialty display when one is recorded, else the
--     first alphabetically, else NULL — the same ordering `api_search_providers` uses for its
--     `specialties` array, so the two never disagree about which one leads.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_appointment_labels(p_appointment_ids uuid[])
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_result jsonb;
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

  -- RAISE rather than truncate: a silently short answer renders as "this appointment has no
  -- doctor", which is a lie the caller cannot detect.
  IF cardinality(p_appointment_ids) > 200 THEN
    RAISE EXCEPTION 'too_many_ids' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_object_agg(sub.id::text, sub.obj), '{}'::jsonb)
  INTO v_result
  FROM (
    SELECT
      a.id,
      jsonb_build_object(
        'practitioner_label',     pf.display_name,
        'practitioner_specialty', (
          SELECT s.display
          FROM public.practitioner_specialties ps
          JOIN public.specialties s ON s.code = ps.specialty_code
          WHERE ps.practitioner_id = a.practitioner_id
          ORDER BY ps.is_primary DESC, s.display
          LIMIT 1
        ),
        'facility_label',         f.name,
        'facility_type',          f.type
      ) AS obj
    FROM public.appointments a
    LEFT JOIN public.practitioners pr ON pr.id = a.practitioner_id
    LEFT JOIN public.profiles     pf ON pf.id = pr.user_id
    LEFT JOIN public.facilities    f ON f.id = a.organization_id
    WHERE a.id = ANY (p_appointment_ids)
      -- p_appointments_select's own USING clause (…0116:214-221), minus the bypass flag: the ids
      -- this labels are EXACTLY the ids the caller can already SELECT.
      AND (
            (SELECT authz.is_patient_self(a.patient_id))
            OR (SELECT authz.provider_sees_appointment(a.practitioner_id, a.organization_id))
          )
  ) sub;

  RETURN COALESCE(v_result, '{}'::jsonb);
END;
$$;

COMMENT ON FUNCTION public.api_get_appointment_labels(uuid[]) IS
  'DF-111 — the practitioner and facility LABELS for appointments the caller can already see. '
  'Row set = p_appointments_select''s own predicate (is_patient_self OR provider_sees_appointment), '
  'so it labels exactly the rows the caller can SELECT; an unseeable id is ABSENT from the result '
  '(no existence oracle). The four strings it returns are the same non-PHI labels '
  'public.api_search_providers already discloses to any authenticated user, so nothing is widened. '
  'Bounded at 200 ids — over that it RAISEs rather than silently truncating. Writes no audit row: '
  'the AUDITED appointment read remains api_get_appointment_detail.';

REVOKE ALL ON FUNCTION public.api_get_appointment_labels(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_appointment_labels(uuid[]) TO authenticated;
