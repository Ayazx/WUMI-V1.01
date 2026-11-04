-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 126 (Phase 7 · plan 07-16 close) — DF-136: tell the CLINICIAN who booked the
-- appointment, with a server-computed flag rather than a second auth uid.
--
-- ── WHY ─────────────────────────────────────────────────────────────────────────────────────
-- DF-135 (2026-09-05, found by on-device UAT) : the appointment detail is ONE screen with a
-- role-resolved rail, and its "Booked by clinic staff" line was computed client-side as
-- `booked_by_uid != <the signed-in user>`. That answers "did staff book this?" only while the
-- signed-in user IS the patient. On the STAFF rail it inverted — measured against the database,
-- an appointment the PATIENT had booked told the doctor "Booked by clinic staff", and the one
-- that same doctor had just booked said nothing at all. Both directions wrong, on a clinical
-- provenance line.
--
-- The immediate fix scoped that line to the patient rail, which removed the false statement.
-- This migration is the other half the founder asked for: give the clinician the TRUE answer.
--
-- ── WHY A FLAG AND NOT THE PATIENT'S user_id ────────────────────────────────────────────────
-- The client cannot compute this itself. The row carries `booked_by_uid` (an auth uid, already
-- returned by this RPC since `…0116`) and `patient_id` (a `public.patients` row id) — and nothing
-- in the payload maps one to the other. The obvious shortcut, returning the patient's own
-- `user_id` so the client can compare, would hand every clinician who opens an appointment the
-- PATIENT'S AUTH UID — a durable cross-surface identifier the UI has no use for and that no other
-- read path discloses. So the comparison is done HERE, where both values already are, and only
-- the boolean crosses the wire. This is the `…0123` DF-114 precedent: compute the answer
-- server-side, ship the answer, never the ingredients.
--
-- ── WHAT CHANGES ────────────────────────────────────────────────────────────────────────────
-- EXACTLY ONE key is added to the projection: `booked_by_self`. Nothing else in this function
-- moves — the authority checks, the single audited READ row, the audit-bypass window and the
-- rest of the allow-list are reproduced verbatim from the live `…0123` definition (read from
-- `pg_get_functiondef`, not from a migration file — a function's OWNING migration is not its
-- LAST definition, M-038). No ordering is changed (M-049).
--
-- TRI-STATE, deliberately:
--   true   the patient booked it themselves
--   false  someone else did (clinic staff, or a proxy acting for a dependent)
--   NULL   unknowable — `booked_by_uid` is NULL (seeded/legacy rows), or the patient record has
--          no linked `user_id`. The UI renders NOTHING for NULL rather than guessing, because
--          "we don't know" and "staff booked it" are different statements and only one is true.
--
-- The allow-list stays an ALLOW-LIST: `fhir_extensions` remains excluded, per `…0116`'s forward
-- constraint, which this migration inherits unchanged.
-- ════════════════════════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.api_get_appointment_detail(p_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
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
           -- DF-136. The PATIENT's uid is joined here and compared here; only the answer leaves.
           -- NULL-safe by construction: an unknown `booked_by_uid` short-circuits to NULL, and an
           -- unlinked patient record makes the `=` yield NULL, which is the honest verdict.
           'booked_by_self',          CASE
                                        WHEN a.booked_by_uid IS NULL THEN NULL
                                        ELSE (a.booked_by_uid = p.user_id)
                                      END,
           'desired_date',            a.desired_date,
           'created_at',              a.created_at,
           'updated_at',              a.updated_at
         )
  INTO v_row
  FROM public.appointments a
  LEFT JOIN public.patients p ON p.id = a.patient_id
  WHERE a.id = p_id;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN jsonb_build_object(
    'correlation_id', v_correlation,
    'appointment',    v_row
  );
END;
$function$;

COMMENT ON FUNCTION public.api_get_appointment_detail(uuid) IS
  'Audited single-appointment read. Returns {correlation_id, appointment}. DF-136: the projection '
  'carries booked_by_self (true = the patient booked it, false = someone else did, NULL = '
  'unknowable), computed here so the patient''s auth uid never reaches the client.';
