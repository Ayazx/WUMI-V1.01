-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- G-65 — two clinicians editing one encounter must not overwrite each other in silence.
--
-- api_save_encounter was last-write-wins: both read the draft, both save, and the second save quietly
-- replaced the first clinician's note. Nobody was told, and the audit log shows two ordinary updates.
--
-- Optimistic lock, no new column: the caller sends the `updated_at` it read, and the UPDATE only
-- matches that version. A miss raises `encounter_conflict`. The parameter is optional, so the Flutter
-- app keeps working unchanged until it is taught to send it — a lock nobody passes is not a lock, so
-- the workstation is updated in the same change.
--
-- Why updated_at and not a `version` counter: encounters already carry it, and every write sets it.
-- The trade-off is that `now()` is fixed for a whole transaction, so two saves inside ONE transaction
-- share an updated_at and would not conflict. A real conflict is only ever between two transactions,
-- which is how two people use the product.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

drop function if exists public.api_save_encounter(uuid, uuid, text, text, text, text, uuid, uuid, uuid);

CREATE OR REPLACE FUNCTION public.api_save_encounter(
  p_patient_id           uuid,
  p_organization_id      uuid,
  p_class_code           text DEFAULT 'AMB',
  p_reason               text DEFAULT NULL,
  p_note                 text DEFAULT NULL,
  p_assessment           text DEFAULT NULL,
  p_encounter_id         uuid DEFAULT NULL,
  p_part_of_encounter_id uuid DEFAULT NULL,
  p_episode_of_care_id   uuid DEFAULT NULL,
  -- G-65: the updated_at the caller READ. NULL keeps last-write-wins for callers not yet taught
  -- the lock (the Flutter app today), so this ships without breaking them.
  p_expected_updated_at  timestamptz DEFAULT NULL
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
        AND (p_expected_updated_at IS NULL OR updated_at = p_expected_updated_at)
    RETURNING id INTO v_id;

    -- The row exists and is editable (checked above), so an empty RETURNING can only mean the
    -- version moved: someone else saved this encounter between the read and this write. Refusing
    -- is the point — a silent overwrite loses a colleague's note and nobody finds out.
    IF v_id IS NULL THEN
      RAISE EXCEPTION 'encounter_conflict' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  -- The AFTER audit trigger on public.encounters records the write automatically.
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_save_encounter(uuid, uuid, text, text, text, text, uuid, uuid, uuid, timestamptz)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_save_encounter(uuid, uuid, text, text, text, text, uuid, uuid, uuid, timestamptz)
  TO authenticated