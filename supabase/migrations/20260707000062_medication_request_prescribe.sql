-- Migration 062 (Phase 4, Plan 04-06) — E-PRESCRIBE (MedicationRequest, RX-01, D4-24..27).
-- A DOCTOR e-prescribes a medication from within an in-progress encounter: an RxNorm-generic /
-- local-formulary coded pick or a free-text fallback, STRUCTURED dosage (dose+unit / route /
-- frequency / duration / quantity / refills — stored PLAIN so the Phase-6 interaction checks can
-- read them), a free-text instructions narrative (encrypted), an allergy-aware write with a
-- PERSISTED override (an allergy_override flag + reason on the row — a real recorded override, not
-- UI-only), and the care-thread link params (prior_prescription_id for refills + part_of / episode)
-- accepted UP FRONT so Plan 11 threads them silently. A NURSE is DB-denied (medication_request.write
-- is doctor-only — seeded with no nurse grant, …0034).
--
-- ── The RPC is the …0039 write template (…0061 shape), copied — never a direct client insert ───────
-- plpgsql SECURITY DEFINER SET search_path='' · (SELECT auth.uid()) initPlan wrap · gate is_active +
-- has_permission('medication_request.write', <org derived FROM the encounter>) (DOCTOR-ONLY) +
-- has_patient_access · encrypt ONLY the free-text instructions via authz.encrypt_phi INSIDE the
-- DEFINER RPC (authenticated has no authz USAGE — a direct client insert could never write the cipher,
-- D2-17/T-04-21) · REVOKE-FROM-PUBLIC,anon + GRANT-TO-authenticated footer.
--
-- ── Review corrections landed here ────────────────────────────────────────────────────────────────
-- • Consensus HIGH #2 (ownership derivation, T-04-24): api_create_medication_request derives
--   patient_id + organization_id FROM the encounter_id — NEVER a client-supplied pid/org — so a
--   prescription can never be attached to a patient/facility the caller can't reach. A missing
--   encounter is encounter_not_found.
-- • Consensus HIGH #1 (child-write immutability, T-04-24): the linked encounter MUST still be
--   status='in-progress' — a prescription on a finalized/cancelled encounter RAISEs
--   linked_encounter_locked_or_invalid. Asserted BEFORE the treatment-grant gate so a finalized
--   encounter yields the SPECIFIC error, not a masked not_authorized (the …0060/…0061 ordering lesson:
--   the branch-2 grant vanishes at finalize).
-- • T-04-20 (doctor-only): has_permission('medication_request.write', <derived org>) — the seeded perm
--   has a 'doctor' role_permission and NO nurse grant (…0034), so a nurse fails the capability gate →
--   not_authorized. RLS INSERT deny is defence-in-depth over the never-used direct-table path.
-- • T-04-21 (dosage readability): the structured dosage columns are stored PLAIN (Pitfall 6 — encrypting
--   them would defeat the Phase-6 interaction checks that must READ them); only the free-text
--   instructions narrative is encrypted (dosage_instruction_narrative_cipher, …0034).
-- • Review MEDIUM / D4-26 (recorded override): allergy_override (boolean) + allergy_override_reason
--   (text) columns PERSIST the prescribe-time override — a real recorded override, never UI-only.
-- • Review HIGH enabler (D4-35/36): api_create_medication_request accepts prior_prescription_id
--   (refill → the original prescription) + part_of_encounter_id + episode_of_care_id UP FRONT (nullable,
--   set only from a visit) so Plan 11 forms care-threads silently without re-emitting the RPC.
--   episode_of_care_id is a plain uuid here (the episode_of_care table is created in Plan 11, which adds
--   the FK — no forward reference, matching …0060).
-- • Review LOW: encounter_not_found (wrong id) vs linked_encounter_locked_or_invalid (finalized).
--
-- Depends on: migration 008 (authz.is_active / has_permission), 017 (authz.encrypt_phi), 034
-- (public.medication_requests — the table ALTERed + its DOCTOR-ONLY INSERT policy + the dosage cipher),
-- 038 (authz.has_patient_access branch-2 treatment grant), 028 (public.codes — the medication composite
-- FK target), 060 (public.encounters — the ownership + in-progress source). Portable standard SQL
-- (D-02): idempotent (ADD COLUMN IF NOT EXISTS / CREATE OR REPLACE); no secrets; applies on top of …0061.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.medication_requests — additive columns.
--     Structured dosage stored PLAIN (Pitfall 6 / T-04-21 — interaction-check-ready); the refill link;
--     the care-thread link params; and the PERSISTED allergy override (D4-26 / Review MEDIUM).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.medication_requests
  ADD COLUMN IF NOT EXISTS dose_quantity          numeric,   -- e.g. 500 (PLAIN — Pitfall 6)
  ADD COLUMN IF NOT EXISTS dose_unit              text,      -- e.g. 'mg'
  ADD COLUMN IF NOT EXISTS route                  text,      -- e.g. 'oral'
  ADD COLUMN IF NOT EXISTS frequency              text,      -- e.g. 'BD' (twice daily)
  ADD COLUMN IF NOT EXISTS duration_days          int,       -- e.g. 7
  ADD COLUMN IF NOT EXISTS dispense_quantity      numeric,   -- e.g. 14 (tablets to dispense)
  ADD COLUMN IF NOT EXISTS refills_allowed        int,       -- numberOfRepeatsAllowed
  ADD COLUMN IF NOT EXISTS prior_prescription_id  uuid REFERENCES public.medication_requests(id),  -- refill→original (D4-36)
  ADD COLUMN IF NOT EXISTS part_of_encounter_id   uuid REFERENCES public.encounters(id),           -- follow-up→visit (D4-35)
  ADD COLUMN IF NOT EXISTS episode_of_care_id     uuid,      -- plain uuid; Plan 11 creates the table + FK
  ADD COLUMN IF NOT EXISTS allergy_override       boolean NOT NULL DEFAULT false,  -- PERSISTED override (D4-26)
  ADD COLUMN IF NOT EXISTS allergy_override_reason text;                            -- the recorded reason (D4-26)

-- Index the refill + care-thread links so Plan 11's per-thread lookups are index scans.
CREATE INDEX IF NOT EXISTS idx_medication_requests_prior_prescription_id
  ON public.medication_requests (prior_prescription_id);
CREATE INDEX IF NOT EXISTS idx_medication_requests_part_of_encounter_id
  ON public.medication_requests (part_of_encounter_id);

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_create_medication_request — e-prescribe from within an in-progress encounter.
--     Ownership is DERIVED FROM the encounter (never a trusted client pid/org). DOCTOR-ONLY at the DB.
--     The structured dosage is stored PLAIN; only the instructions narrative is encrypted. The allergy
--     override is PERSISTED. Returns the new medication_request id.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_create_medication_request(
  p_encounter_id           uuid,
  p_system                 text,
  p_code                   text,
  p_display                text,
  p_dose_quantity          numeric,
  p_dose_unit              text,
  p_route                  text,
  p_frequency              text,
  p_duration_days          int,
  p_dispense_quantity      numeric,
  p_refills_allowed        int,
  p_instructions           text,
  p_prior_prescription_id  uuid    DEFAULT NULL,
  p_part_of_encounter_id   uuid    DEFAULT NULL,
  p_episode_of_care_id     uuid    DEFAULT NULL,
  p_allergy_override       boolean DEFAULT false,
  p_allergy_override_reason text   DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid;
  v_pid      uuid;
  v_org      uuid;
  v_status   text;
  v_override boolean;
  v_id       uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  v_override := COALESCE(p_allergy_override, false);

  -- Derive patient_id + organization_id + status FROM the encounter — never trust a client-supplied
  -- pid/org (consensus HIGH #2, T-04-24). A missing encounter is not_found.
  SELECT e.patient_id, e.organization_id, e.status INTO v_pid, v_org, v_status
  FROM public.encounters e WHERE e.id = p_encounter_id;
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- Caller capability + facility access: an active provider with medication_request.write at the
  -- encounter's facility. medication_request.write is DOCTOR-ONLY (…0034 seeds only the doctor role
  -- permission, no nurse grant), so a nurse — and a cross-facility caller — fails here → not_authorized
  -- (T-04-20). This is the stable facility-authority gate (it does NOT vanish at finalize).
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('medication_request.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Child-write immutability (consensus HIGH #1, T-04-24): a prescription attaches only to an
  -- IN-PROGRESS encounter. Asserted BEFORE the treatment-grant gate so a FINALIZED encounter yields the
  -- specific linked_encounter_locked_or_invalid, not a masked not_authorized (the …0060/…0061 ordering).
  IF v_status <> 'in-progress' THEN
    RAISE EXCEPTION 'linked_encounter_locked_or_invalid' USING ERRCODE = 'P0001';
  END IF;

  -- Treatment-grant gate (…0038 branch 2 — live because the encounter is in-progress): matches the
  -- …0034 medication_requests INSERT policy exactly (defence-in-depth over the never-used direct path).
  IF NOT (SELECT authz.has_patient_access(v_pid, 'prescriptions')) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Insert the prescription. The composite-code FK (…0034 medication_requests_code_fk) rejects an
  -- unseeded/typo'd rxnorm/formulary code (23503); the free-text fallback is a NULL code + a display.
  -- The STRUCTURED dosage is stored PLAIN (Pitfall 6 / T-04-21 — the Phase-6 interaction checks read
  -- it); only the free-text instructions narrative is encrypted. The allergy override is PERSISTED
  -- (allergy_override + reason). prescriber_id is NULL — practitioners is empty until Phase 8 (the
  -- …0061 requester_id precedent); "who prescribed" is the AFTER audit trigger's actor_uid, never a
  -- fabricated FK.
  INSERT INTO public.medication_requests
    (patient_id, organization_id, encounter_id, prescriber_id, status, intent,
     medication_code_system, medication_code_code, medication_code_display,
     dose_quantity, dose_unit, route, frequency, duration_days, dispense_quantity, refills_allowed,
     dosage_instruction_narrative_cipher,
     prior_prescription_id, part_of_encounter_id, episode_of_care_id,
     allergy_override, allergy_override_reason)
  VALUES
    (v_pid, v_org, p_encounter_id, NULL, 'active', 'order',
     p_system, p_code, p_display,
     p_dose_quantity, p_dose_unit, p_route, p_frequency, p_duration_days, p_dispense_quantity,
     p_refills_allowed,
     authz.encrypt_phi(p_instructions),
     p_prior_prescription_id, p_part_of_encounter_id, p_episode_of_care_id,
     v_override, CASE WHEN v_override THEN p_allergy_override_reason ELSE NULL END)
  RETURNING id INTO v_id;

  -- The AFTER audit trigger on public.medication_requests records the write (+ the actor) automatically.
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_create_medication_request(
  uuid, text, text, text, numeric, text, text, text, int, numeric, int, text,
  uuid, uuid, uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_create_medication_request(
  uuid, text, text, text, numeric, text, text, text, int, numeric, int, text,
  uuid, uuid, uuid, boolean, text) TO authenticated;
