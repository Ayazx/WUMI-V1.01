-- ════════════════════════════════════════════════════════════════════════════════════════════
-- G-56 — a slot conflict carries its recovery options under the API-03 name.
--
-- WHY THIS EXISTS. api_book_appointment (…0117) already translates the …0114 EXCLUDE's
-- 23P01 into a typed `slot_taken` result and attaches `next_free`, projected by
-- authz.advisory_next_free FROM public.api_get_available_slots — the very same engine the
-- schedule renders. The workstation, however, only read `reason`/`detail`, so a loser saw a
-- bare `slot_taken` with nowhere to go: the ordinary front-desk dead end G-56 names.
--
-- WHAT IT DELIBERATELY DOES NOT DO. It does NOT reimplement "find me a free slot": the
-- alternatives array is the identical jsonb the engine already produced, mirrored under a
-- second key. It does NOT turn the refusal into a P0001 RAISE — the race harness
-- (tests/race/appointment_booking_race.sh) and appointment_booking_test.sql (51)/(85)
-- assert the TYPED loser result by name, and a RAISE would abort the PostgREST transaction
-- (…0042 Rule 1). `slot_taken` remains the stable snake_case refusal code; its human sentence
-- lives in apps/hospital-web/src/lib/errors.ts. It does NOT reserve anything: the array is
-- advisory, exactly as …0115/…0117 make it.
--
-- THE FAILURE IT PREVENTS. A second derivation of "free" would drift from the authoritative
-- window gate and hand a loser a slot the booking RPC would then refuse — the exact
-- advisory-vs-gate divergence …0115 was written to make mechanically impossible. Mirroring
-- the engine's own output keeps that property intact.
--
-- SHAPE. Rename the existing function and put a thin wrapper in front (the …0168 idiom):
-- nothing in the 260-line body is retyped, so it cannot be changed by accident. The internal
-- loses its client grant, so the rate-limit coverage counter still sees one client RPC.
-- Portable standard SQL (D-02): CREATE OR REPLACE + explicit REVOKE/GRANT; no secrets; no
-- local-only settings; no PHI in any returned or logged string.
-- ════════════════════════════════════════════════════════════════════════════════════════════

ALTER FUNCTION public.api_book_appointment(
  uuid, uuid, uuid, timestamptz, timestamptz, boolean, text, text)
  RENAME TO api_book_appointment_pre_alternatives;

REVOKE ALL ON FUNCTION public.api_book_appointment_pre_alternatives(
  uuid, uuid, uuid, timestamptz, timestamptz, boolean, text, text)
  FROM PUBLIC, anon, authenticated;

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
  v_result jsonb;
BEGIN
  v_result := public.api_book_appointment_pre_alternatives(
    p_patient_id, p_practitioner_id, p_organization_id, p_start_time, p_end_time,
    p_is_overbook, p_overbook_reason, p_description);

  -- One derivation, two names. `next_free` stays for every existing named-field reader;
  -- `alternatives` is the API-03 name the desk now consumes. Nothing is recomputed and
  -- nothing is held — a loser is handed somewhere to go, not a reservation.
  IF v_result ? 'next_free' THEN
    v_result := v_result || jsonb_build_object('alternatives', v_result -> 'next_free');
  END IF;

  RETURN v_result;
END;
$$;

COMMENT ON FUNCTION public.api_book_appointment(
  uuid, uuid, uuid, timestamptz, timestamptz, boolean, text, text) IS
  'APPT-02 / G-56 — unchanged atomic booking writer (…0117) with the engine''s own recovery '
  'payload also exposed as `alternatives` on every refusal that carries `next_free` '
  '(slot_taken and not_bookable). Typed result, never a RAISE: D7-13 first-class recovery, '
  'and the …0114 EXCLUDE remains the single authority.';

REVOKE ALL ON FUNCTION public.api_book_appointment(
  uuid, uuid, uuid, timestamptz, timestamptz, boolean, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_book_appointment(
  uuid, uuid, uuid, timestamptz, timestamptz, boolean, text, text)
  TO authenticated;
