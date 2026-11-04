-- Migration 060 (Phase 4, Plan 04-04) — ENCOUNTER DOCUMENTATION (ENC-02, D4-14..19).
-- The phase centerpiece write hub: the schema + the write/finalize/addendum/observation RPCs
-- that let a clinician document an encounter (coded class · hybrid encrypted note · multiple
-- ICD-10 diagnoses · configurable vitals) with a draft→finalize→append-only-addendum lifecycle,
-- and that establish the MANDATORY-ENCOUNTER container every child write attaches to.
--
-- ── Each RPC is the …0039 write template (…0058 shape), copied — never a direct client insert ─
-- plpgsql SECURITY DEFINER SET search_path='' · (SELECT auth.uid()) initPlan wrap · gate
-- is_active + has_permission (+ has_patient_access on the CREATE path) · encrypt narratives via
-- authz.encrypt_phi INSIDE the DEFINER RPC (authenticated has no authz USAGE — a direct client
-- insert could never write the cipher, D2-17/T-04-12) · REVOKE-FROM-PUBLIC,anon + GRANT-TO-
-- authenticated footer.
--
-- ── Authorization model (why FACILITY access, derived from the encounter) ─────────────────────
-- The …0038 branch-2 treatment grant (what has_patient_access returns true for a provider) is
-- tied to an IN-PROGRESS encounter and VANISHES the moment the encounter is finalized. So an
-- operation that references an EXISTING (possibly-finalized) encounter — a re-save, a child write,
-- finalize, an addendum — is gated on the caller's FACILITY authority at the encounter's own
-- organization (has_permission(perm, <org derived FROM the encounter>)), which is stable and is
-- exactly "caller facility access" (consensus HIGH #2, the D2-06/consensus-#4 facility-team
-- scoping — any active member of the encounter's facility is on its care team). Deriving org (and
-- patient) FROM the encounter_id — never a client param — is what makes a child un-attachable to a
-- patient/facility the caller can't reach (T-04-47). The CREATE path (NULL id) mints the grant by
-- creating the in-progress row (D4-08 physical-presence), so it gates facility permission only —
-- identical to the non-circular api_start_treatment_encounter bootstrap (…0058); it cannot require
-- a has_patient_access grant that does not exist yet.
--
-- ── Review corrections landed here (the highest-touch plan) ──────────────────────────────────
-- • Consensus HIGH #1 (child-write immutability): api_add_encounter_diagnosis AND
--   api_record_observation assert the linked encounter is still status='in-progress', RAISING
--   linked_encounter_locked_or_invalid (P0001) — a finalized encounter's children are immutable,
--   not just its own row (T-04-11).
-- • Consensus HIGH #2 (ownership derivation): every child write derives patient_id/organization_id
--   FROM the encounter_id, rejects a non-existent encounter, and requires caller facility access —
--   a child can never be attached to a patient/facility the caller can't reach (T-04-47).
-- • Review HIGH (addendum home): a dedicated public.encounter_addenda cipher table (provenance has
--   NO cipher column — verified …0036); the addendum note is encrypted there and the encounter
--   flips to 'amended' WITHOUT rewriting the existing note/assessment ciphers (append-only,
--   D4-18/D2-16, T-04-48).
-- • Review MEDIUM (D4-16): a fully-coded CONFIRMED encounter diagnosis also creates/links an active
--   public.conditions problem (source_encounter_id) so it surfaces in the clinician summary + FHIR
--   export.
-- • Review MEDIUM (D4-16): encounter_diagnoses composite-code FK to public.codes(system,code) (both
--   columns nullable) + CHECK ((code_system IS NULL) = (code_code IS NULL)) — a row is either fully
--   coded or a free-text fallback (NULL code + note), never half-coded (T-04-14).
-- • Consensus MEDIUM #7 (D4-14): the encounter class CHECK is added NOT VALID + a separate VALIDATE
--   (with a defensive backfill) + DEFAULT 'AMB' so it can't fail on existing Phase-2/3 rows.
-- • Review HIGH enabler (D4-35/36): api_save_encounter accepts p_part_of_encounter_id +
--   p_episode_of_care_id UP FRONT (nullable, set only from a visit) so Plan 11 forms care-threads
--   silently without re-emitting this RPC. episode_of_care_id is a plain uuid here (the
--   episode_of_care table is created in Plan 11, which adds the FK — no forward reference, D-02).
-- • Review LOW: encounter_not_found (wrong id) vs encounter_not_editable (already finalized).
--
-- Depends on: migration 008 (authz.is_active/has_permission/has_facility_access/current_role_at),
-- 017 (authz.encrypt_phi), 018 (authz.audit_row), 028 (public.codes — the diagnosis composite-FK
-- target), 030 (public.encounters — the table extended + the uniform new-table template), 033
-- (public.observations — the vitals write path), 036 (public.provenance — the addendum's who/when
-- row), 038 (has_patient_access branch 2 — the treatment grant these writes run under), 049
-- (public.conditions — the confirmed-diagnosis problem-list link). Portable standard SQL (D-02):
-- idempotent; no secrets; applies on top of …0059.

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.encounters — additive/nullable columns + the coded-class CHECK (NOT VALID → VALIDATE)
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.encounters
  ADD COLUMN IF NOT EXISTS class_display        text,
  ADD COLUMN IF NOT EXISTS assessment_cipher    bytea,   -- authz.encrypt_phi(assessment/plan) D4-15
  ADD COLUMN IF NOT EXISTS part_of_encounter_id uuid REFERENCES public.encounters(id),  -- follow-up→visit
  ADD COLUMN IF NOT EXISTS episode_of_care_id   uuid;    -- plain uuid; Plan 11 creates the table + FK

-- Sensible default so a single-tap fast-path encounter (Pitfall 4) needs no explicit class.
ALTER TABLE public.encounters ALTER COLUMN class_code SET DEFAULT 'AMB';

-- The append-only-addendum lifecycle (D4-18) adds a post-finalize 'amended' state to the …0030
-- status set (draft 'in-progress' → 'finished' → 'amended'). Relax the status CHECK additively
-- (all prior values retained + 'amended') so api_add_encounter_addendum's flip is legal. The
-- inline …0030 CHECK is auto-named encounters_status_check (deterministic); re-emit it here.
ALTER TABLE public.encounters DROP CONSTRAINT IF EXISTS encounters_status_check;
ALTER TABLE public.encounters
  ADD CONSTRAINT encounters_status_check
  CHECK (status IN (
    'planned', 'arrived', 'triaged', 'in-progress', 'onleave',
    'finished', 'cancelled', 'entered-in-error', 'unknown', 'amended'
  ));

-- Coded class constraint (D4-14): AMB (outpatient) · EMER (emergency) · IMP (inpatient) · VR
-- (telehealth) — the HL7 v3 ActEncounterCode subset D4-14 needs. Added NOT VALID (consensus
-- MEDIUM #7) so it can NEVER fail on an existing Phase-2/3 row; a defensive backfill normalizes
-- any legacy free-text class (the only prior writer, …0058, writes 'AMB') before VALIDATE re-checks.
UPDATE public.encounters
  SET class_code = 'AMB'
  WHERE class_code IS NOT NULL AND class_code NOT IN ('AMB', 'EMER', 'IMP', 'VR');

ALTER TABLE public.encounters DROP CONSTRAINT IF EXISTS encounters_class_code_check;
ALTER TABLE public.encounters
  ADD CONSTRAINT encounters_class_code_check
  CHECK (class_code IS NULL OR class_code IN ('AMB', 'EMER', 'IMP', 'VR')) NOT VALID;
ALTER TABLE public.encounters VALIDATE CONSTRAINT encounters_class_code_check;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.encounter_diagnoses — the multi-dx link table (…0030 uniform clinical-table template)
--     Composite-code FK to public.codes (both columns nullable) + the fully-coded-OR-free-text
--     CHECK: a row is either a validated ICD-10 pick OR a free-text fallback (NULL code + a note),
--     never half-coded (Review MEDIUM, T-04-14).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.encounter_diagnoses (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  encounter_id  uuid NOT NULL REFERENCES public.encounters(id) ON DELETE CASCADE,
  patient_id    uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  code_system   text,
  code_code     text,
  code_display  text,
  rank          int,
  note_cipher   bytea,   -- authz.encrypt_phi(free-text note) — the fallback substance / annotation
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT encounter_diagnoses_code_fk
    FOREIGN KEY (code_system, code_code)
    REFERENCES public.codes (system, code),
  -- Fully-coded XOR free-text: both code columns set (a validated pick) OR both NULL (free note).
  CONSTRAINT encounter_diagnoses_code_pairing
    CHECK ((code_system IS NULL) = (code_code IS NULL))
);

CREATE INDEX IF NOT EXISTS idx_encounter_diagnoses_encounter_id
  ON public.encounter_diagnoses (encounter_id);
CREATE INDEX IF NOT EXISTS idx_encounter_diagnoses_patient_id
  ON public.encounter_diagnoses (patient_id);

ALTER TABLE public.encounter_diagnoses ENABLE ROW LEVEL SECURITY;

-- SELECT: self-or-bypass (owner sees own; a cross-actor read goes through the audited RPC that
-- sets wumi.bypass_audit_lock). initPlan-wrapped current_setting (matches the …0047 hardening).
DROP POLICY IF EXISTS p_encounter_diagnoses_select ON public.encounter_diagnoses;
CREATE POLICY p_encounter_diagnoses_select ON public.encounter_diagnoses
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- Clinician-authored write, gated by has_patient_access; NO patient write policy. (The RPC is the
-- real chokepoint; this policy is defence-in-depth for the never-used direct-table path.)
DROP POLICY IF EXISTS p_encounter_diagnoses_insert ON public.encounter_diagnoses;
CREATE POLICY p_encounter_diagnoses_insert ON public.encounter_diagnoses
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  );

DROP POLICY IF EXISTS p_encounter_diagnoses_update ON public.encounter_diagnoses;
CREATE POLICY p_encounter_diagnoses_update ON public.encounter_diagnoses
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  )
  WITH CHECK (
    (SELECT authz.has_patient_access(patient_id, 'encounters'))
  );

DROP POLICY IF EXISTS p_encounter_diagnoses_delete ON public.encounter_diagnoses;
CREATE POLICY p_encounter_diagnoses_delete ON public.encounter_diagnoses
  FOR DELETE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  );

GRANT SELECT, INSERT, UPDATE, DELETE ON public.encounter_diagnoses TO authenticated;

CREATE TRIGGER encounter_diagnoses_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.encounter_diagnoses
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.encounter_addenda — the append-only addendum CIPHER table (Review HIGH, T-04-48).
--     provenance (…0036) has NO note_cipher column, so the sanctioned post-finalize append needs
--     its own encrypted home. The encounter flips to 'amended' + a provenance who/when row is
--     written; the ORIGINAL note/assessment ciphers are NEVER rewritten (append-only, D4-18).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.encounter_addenda (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  encounter_id  uuid NOT NULL REFERENCES public.encounters(id) ON DELETE CASCADE,
  patient_id    uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  recorded_by   uuid REFERENCES auth.users(id),
  note_cipher   bytea,   -- authz.encrypt_phi(addendum text) — the encrypted addition
  created_at    timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_encounter_addenda_encounter_id
  ON public.encounter_addenda (encounter_id);

ALTER TABLE public.encounter_addenda ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS p_encounter_addenda_select ON public.encounter_addenda;
CREATE POLICY p_encounter_addenda_select ON public.encounter_addenda
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

DROP POLICY IF EXISTS p_encounter_addenda_insert ON public.encounter_addenda;
CREATE POLICY p_encounter_addenda_insert ON public.encounter_addenda
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  );

-- NO UPDATE/DELETE client policy — an addendum is append-only by nature (mirrors provenance's
-- immutability intent, D2-16); a correction is a NEW addendum row, never an edit of a past one.
GRANT SELECT, INSERT ON public.encounter_addenda TO authenticated;

CREATE TRIGGER encounter_addenda_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.encounter_addenda
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (4) public.api_save_encounter — create a draft (NULL id) OR update an in-progress draft.
--     The single-tap fast-path (NULL id + DEFAULT class 'AMB') is the minimal-encounter creator;
--     it returns the encounter_id so a retry reuses it (Pitfall 4). Creating the in-progress row
--     mints the …0038 branch-2 treatment grant (D4-08 physical presence).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_save_encounter(
  p_patient_id           uuid,
  p_organization_id      uuid,
  p_class_code           text DEFAULT 'AMB',
  p_reason               text DEFAULT NULL,
  p_note                 text DEFAULT NULL,
  p_assessment           text DEFAULT NULL,
  p_encounter_id         uuid DEFAULT NULL,
  p_part_of_encounter_id uuid DEFAULT NULL,
  p_episode_of_care_id   uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid     uuid;
  v_id      uuid;
  v_class   text;
  v_display text;
  v_org     uuid;
  v_status  text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Coded class (D4-14) — default AMB; reject anything outside the set (also enforced by the CHECK).
  v_class := COALESCE(p_class_code, 'AMB');
  IF v_class NOT IN ('AMB', 'EMER', 'IMP', 'VR') THEN
    RAISE EXCEPTION 'invalid_encounter_class' USING ERRCODE = 'P0001';
  END IF;
  v_display := CASE v_class
                 WHEN 'AMB'  THEN 'Outpatient'
                 WHEN 'EMER' THEN 'Emergency'
                 WHEN 'IMP'  THEN 'Inpatient'
                 WHEN 'VR'   THEN 'Telehealth'
               END;

  IF p_encounter_id IS NULL THEN
    -- CREATE the draft (in-progress). This INSERT mints the …0038 branch-2 treatment grant, so it
    -- gates FACILITY authority only (is_active + encounter.write at the acting facility) — it can
    -- NOT require a has_patient_access grant that does not exist yet (the …0058 non-circular shape).
    IF NOT (SELECT authz.is_active(v_uid))
       OR NOT (SELECT authz.has_permission('encounter.write', p_organization_id)) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;

    INSERT INTO public.encounters
      (patient_id, organization_id, status, class_code, class_display, period_start,
       reason_narrative_cipher, note_cipher, assessment_cipher,
       part_of_encounter_id, episode_of_care_id, recorded_by)
    VALUES
      (p_patient_id, p_organization_id, 'in-progress', v_class, v_display, now(),
       authz.encrypt_phi(p_reason), authz.encrypt_phi(p_note), authz.encrypt_phi(p_assessment),
       p_part_of_encounter_id, p_episode_of_care_id, v_uid)
    RETURNING id INTO v_id;
  ELSE
    -- UPDATE an existing draft. Derive the org FROM the encounter and gate the caller's facility
    -- authority there (consensus HIGH #2) — stable across the lifecycle, unlike the branch-2 grant.
    SELECT e.organization_id, e.status INTO v_org, v_status
    FROM public.encounters e WHERE e.id = p_encounter_id;
    IF v_status IS NULL THEN
      RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
    END IF;

    IF NOT (SELECT authz.is_active(v_uid))
       OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;

    -- Finalized encounters are read-only (T-04-11) — differentiate from a wrong id (Review LOW).
    IF v_status <> 'in-progress' THEN
      RAISE EXCEPTION 'encounter_not_editable' USING ERRCODE = 'P0001';
    END IF;

    UPDATE public.encounters
      SET class_code               = v_class,
          class_display            = v_display,
          reason_narrative_cipher  = authz.encrypt_phi(p_reason),
          note_cipher              = authz.encrypt_phi(p_note),
          assessment_cipher        = authz.encrypt_phi(p_assessment),
          part_of_encounter_id     = COALESCE(p_part_of_encounter_id, part_of_encounter_id),
          episode_of_care_id       = COALESCE(p_episode_of_care_id, episode_of_care_id),
          updated_at               = now()
      WHERE id = p_encounter_id AND status = 'in-progress'
    RETURNING id INTO v_id;
  END IF;

  -- The AFTER audit trigger on public.encounters records the write automatically.
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_save_encounter(uuid, uuid, text, text, text, text, uuid, uuid, uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_save_encounter(uuid, uuid, text, text, text, text, uuid, uuid, uuid)
  TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (5) public.api_add_encounter_diagnosis — a child write. Derives ownership FROM the encounter
--     (consensus HIGH #2), asserts the encounter is still in-progress (consensus HIGH #1), inserts
--     an encounter_diagnoses row (coded pick OR free-text fallback), and — for a fully-coded
--     CONFIRMED dx — creates/links an active conditions problem (Review MEDIUM, D4-16).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_add_encounter_diagnosis(
  p_encounter_id uuid,
  p_system       text DEFAULT NULL,
  p_code         text DEFAULT NULL,
  p_display      text DEFAULT NULL,
  p_rank         int  DEFAULT NULL,
  p_note         text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_pid    uuid;
  v_org    uuid;
  v_status text;
  v_id     uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Derive patient_id + organization_id + status FROM the encounter — never trust a client-supplied
  -- pid/org (consensus HIGH #2, T-04-47). A missing encounter is not_found.
  SELECT e.patient_id, e.organization_id, e.status INTO v_pid, v_org, v_status
  FROM public.encounters e WHERE e.id = p_encounter_id;
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- Caller facility access: an active provider with encounter.write at the encounter's facility.
  -- A child can never be attached to a patient/facility the caller can't reach (a non-member fails
  -- has_permission at the DERIVED org).
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Child-write immutability (consensus HIGH #1, T-04-11): a finalized encounter's diagnoses are
  -- immutable — only an in-progress encounter accepts new diagnoses.
  IF v_status <> 'in-progress' THEN
    RAISE EXCEPTION 'linked_encounter_locked_or_invalid' USING ERRCODE = 'P0001';
  END IF;

  -- Insert the diagnosis (the CHECK enforces fully-coded XOR free-text; the composite FK rejects an
  -- unseeded/typo'd ICD-10 code; the free-text fallback is NULL code + a note).
  INSERT INTO public.encounter_diagnoses
    (encounter_id, patient_id, code_system, code_code, code_display, rank, note_cipher)
  VALUES
    (p_encounter_id, v_pid, p_system, p_code, p_display, p_rank, authz.encrypt_phi(p_note))
  RETURNING id INTO v_id;

  -- A fully-coded CONFIRMED diagnosis mirrors an active problem on the longitudinal problem list
  -- (D4-16, Review MEDIUM) so it surfaces in the clinician summary + FHIR export. Deduped by
  -- (patient, code) so re-adding the same dx never spams the problem list.
  IF p_system IS NOT NULL AND p_code IS NOT NULL
     AND NOT EXISTS (
       SELECT 1 FROM public.conditions c
       WHERE c.patient_id = v_pid
         AND c.code_system = p_system
         AND c.code_code = p_code
         AND c.clinical_status = 'active'
     ) THEN
    INSERT INTO public.conditions
      (patient_id, code_system, code_code, code_display, clinical_status, verification_status,
       asserter, recorder_user_id, source_encounter_id)
    VALUES
      (v_pid, p_system, p_code, p_display, 'active', 'confirmed',
       'practitioner', v_uid, p_encounter_id);
  END IF;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_add_encounter_diagnosis(uuid, text, text, text, int, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_add_encounter_diagnosis(uuid, text, text, text, int, text)
  TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (6) public.api_record_observation — a child vitals write. Derives ownership FROM the encounter,
--     asserts in-progress, and writes a PLAIN typed value[x] observation (Pitfall 6 — vitals are
--     NOT encrypted; the free-text note IS). Vitals auto-flow into the Phase-3 trends via
--     public.observations (no extra wiring — the trends projection reads observations).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_record_observation(
  p_encounter_id   uuid,
  p_code_system    text,
  p_code_code      text,
  p_code_display   text,
  p_value_quantity numeric,
  p_value_unit     text,
  p_effective_time timestamptz DEFAULT NULL,
  p_note           text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_pid    uuid;
  v_org    uuid;
  v_status text;
  v_id     uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Derive patient_id + organization_id + status FROM the encounter (consensus HIGH #2, T-04-47).
  SELECT e.patient_id, e.organization_id, e.status INTO v_pid, v_org, v_status
  FROM public.encounters e WHERE e.id = p_encounter_id;
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- Active provider with observation.write at the encounter's facility (caller facility access).
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('observation.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Child-write immutability (consensus HIGH #1): vitals can only be recorded into an in-progress
  -- encounter — a finalized encounter's observations are immutable.
  IF v_status <> 'in-progress' THEN
    RAISE EXCEPTION 'linked_encounter_locked_or_invalid' USING ERRCODE = 'P0001';
  END IF;

  -- PLAIN typed value[x] (Pitfall 6): value_quantity + value_unit stay clear so the Phase-6
  -- interaction/trend logic can read them; only the free-text note is encrypted.
  INSERT INTO public.observations
    (patient_id, organization_id, encounter_id, status, code_system, code_code, code_display,
     value_type, value_quantity, value_unit, note_cipher, effective_time)
  VALUES
    (v_pid, v_org, p_encounter_id, 'final', p_code_system, p_code_code, p_code_display,
     'quantity', p_value_quantity, p_value_unit, authz.encrypt_phi(p_note),
     COALESCE(p_effective_time, now()))
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_record_observation(uuid, text, text, text, numeric, text, timestamptz, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_record_observation(uuid, text, text, text, numeric, text, timestamptz, text)
  TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (7) public.api_finalize_encounter — flip status→'finished' WHERE status='in-progress'. Post-
--     finalize the note/dx/vitals are read-only (their write RPCs raise above). Differentiates a
--     non-existent id from an already-finalized one.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_finalize_encounter(
  p_encounter_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_org    uuid;
  v_status text;
  v_id     uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT e.organization_id, e.status INTO v_org, v_status
  FROM public.encounters e WHERE e.id = p_encounter_id;
  IF v_status IS NULL THEN
    RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF v_status <> 'in-progress' THEN
    RAISE EXCEPTION 'encounter_not_editable' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.encounters
    SET status = 'finished', period_end = now(), updated_at = now()
    WHERE id = p_encounter_id AND status = 'in-progress'
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_finalize_encounter(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_finalize_encounter(uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (8) public.api_add_encounter_addendum — the sanctioned append path (D4-18). Encrypts the text
--     into a NEW encounter_addenda row, writes a provenance who/when row (activity='AMEND', …0027
--     idiom), and flips the encounter to 'amended' — the existing note/assessment ciphers are
--     NEVER rewritten (append-only, Review HIGH). Allowed only post-finalize (finished/amended).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_add_encounter_addendum(
  p_encounter_id uuid,
  p_text         text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_pid    uuid;
  v_org    uuid;
  v_status text;
  v_id     uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_text IS NULL OR length(trim(p_text)) = 0 THEN
    RAISE EXCEPTION 'addendum_text_required' USING ERRCODE = 'P0001';
  END IF;

  SELECT e.patient_id, e.organization_id, e.status INTO v_pid, v_org, v_status
  FROM public.encounters e WHERE e.id = p_encounter_id;
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- An addendum is the post-finalize append path (D4-18) — an in-progress draft is EDITED, not
  -- addended (edit via api_save_encounter instead).
  IF v_status = 'in-progress' THEN
    RAISE EXCEPTION 'encounter_not_finalized' USING ERRCODE = 'P0001';
  END IF;

  -- Append the encrypted addendum to its dedicated cipher table (never a note-cipher rewrite).
  INSERT INTO public.encounter_addenda (encounter_id, patient_id, recorded_by, note_cipher)
  VALUES (p_encounter_id, v_pid, v_uid, authz.encrypt_phi(p_text))
  RETURNING id INTO v_id;

  -- Provenance who/when for the amendment (…0027 idiom — an explicit, actor-attributed row).
  INSERT INTO public.provenance (patient_id, target_table, target_row_id, agent_user_id, activity)
  VALUES (v_pid, 'encounters', p_encounter_id, v_uid, 'AMEND');

  -- Flip the lifecycle to 'amended' — leaves the note/assessment ciphers untouched (append-only).
  UPDATE public.encounters
    SET status = 'amended', updated_at = now()
    WHERE id = p_encounter_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_add_encounter_addendum(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_add_encounter_addendum(uuid, text) TO authenticated;
