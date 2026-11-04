-- Migration 068 (Phase 4, Plan 04-11) — CARE THREADS · FHIR EpisodeOfCare (D4-35/36).
-- The founder expansion: opening a visit reveals its WHOLE care thread — the same-topic
-- follow-ups, refills, ordered tests + results, and future/past encounters — each its own
-- navigable item, before ↓ / after ↑ the current visit. This migration lands the DB half:
--   (1) public.episode_of_care  — a durable, nameable topic (FHIR EpisodeOfCare) on the …0030
--       uniform clinical-table template.
--   (2) the episode_of_care_id FK WIRING — the columns were added as PLAIN uuid in Plans 04/06
--       (…0060 encounters, …0062 medication_requests) precisely so this plan can add the FK
--       once the table exists (no forward reference, D-02). part_of_encounter_id /
--       prior_prescription_id FKs already exist (…0060/…0062); order→result is already chained
--       via diagnostic_reports.service_request_id (…0032) — no new column.
--   (3) public.api_start_episode  — a clinician who can document (encounter.write) opens/names an
--       episode and optionally attaches an encounter (the "Name this episode" affordance).
--   (4) public.api_get_care_thread  — the AUDITED cross-actor projection: resolve the anchor
--       encounter's episode / part_of / prior_prescription chain and return the ordered same-topic
--       items (encounters, refills + originals, orders, results) with type + id + date + status.
--
-- ── Threads form ACTION-DRIVEN (Review HIGH — explicit handoff, no re-emit) ──────────────────────
-- The Plan-04/05/06 write RPCs ALREADY accept the link params up front —
-- api_save_encounter.p_part_of_encounter_id / p_episode_of_care_id (…0060),
-- api_create_service_request.p_part_of_encounter_id (…0061),
-- api_create_medication_request.p_prior_prescription_id / p_part_of_encounter_id / p_episode_of_care_id
-- (…0062). This plan does NOT re-emit any write RPC; the Flutter action entry points (Book-follow-up /
-- Order-test / Refill FROM a visit, Plan-11 Task 2) simply PASS those already-existing params so the
-- link is set silently. This migration only wires the episode FK + adds the read projection.
--
-- ── api_get_care_thread is SCOPE-SAFE (Review MEDIUM / T-04-39 — no cross-facility UNION leak) ────
-- The thread is a cross-actor PHI read, so it copies the …0027 audited bracket VERBATIM
-- (gate → log READ → txn-local bypass → project → re-close) and applies the SAME per-item exclusions
-- as api_get_clinician_summary (…0065): every UNION item is filtered by
--   • the Private per-category facility-scoping ((consent OR Open OR item.org = active_facility)) —
--     a cross-facility item the caller has no consent/Open access to is DROPPED, regardless that it
--     shares the episode; AND
--   • NOT authz.is_provider_hidden(<type>, <id>, patient) — a record_shares 'hidden' item (deny-wins)
--     or an is_vault_blocked item (unless explicitly revealed) is excluded (Vault authoritative in
--     BOTH postures, D4-13). So an item the provider cannot reach per-row cannot leak via the UNION.
--
-- ── No RLS recursion / advisor parity (Pitfall / ENGINEERING "What NOT to Use") ────────────────────────
-- Every RPC is `plpgsql SECURITY DEFINER SET search_path=''`, fully-qualified; every auth.uid()/
-- current_setting is initPlan-wrapped ((SELECT …)) so the cloud advisor stays clean (…0047 parity).
-- episode_of_care carries the AFTER authz.audit_row() trigger (the D2-18 catalog-derived audit gate
-- auto-requires it; audit_trigger_gate_test asserts the empty missing-trigger set) — who opened /
-- named an episode is audited (T-04-40).
--
-- Depends on: migration 008 (authz.is_active / has_permission / has_facility_access / current_role_at
-- / has_category_consent), 018 (authz.audit_row / audit_log), 020 (public.patients FK target), 019
-- (public.facilities — managingOrganization FK), 029 (public.practitioners — careManager FK), 030
-- (public.encounters — episode_of_care_id column + the uniform new-table template), 032
-- (public.diagnostic_reports.service_request_id — the order→result chain), 062
-- (public.medication_requests — episode_of_care_id / prior_prescription_id / part_of columns), 065
-- (authz.has_open_posture_access / is_provider_hidden — the posture-aware per-item exclusions). This
-- is slot …0068 (applies on top of …0067). Portable standard SQL (D-02): idempotent (CREATE OR
-- REPLACE / IF NOT EXISTS / DROP CONSTRAINT IF EXISTS); no secrets; NO clinical/dev data.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.episode_of_care — the durable, nameable topic (FHIR EpisodeOfCare) on the …0030 template.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.episode_of_care (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id       uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  organization_id  uuid REFERENCES public.facilities(id),        -- EpisodeOfCare.managingOrganization
  status           text NOT NULL CHECK (status IN (
                     'planned', 'waitlist', 'active', 'onhold', 'finished', 'cancelled',
                     'entered-in-error')),
  type_system      text,                                         -- EpisodeOfCare.type (coded; free/local ok)
  type_code        text,
  type_display     text,
  title            text,                                         -- the nameable topic ("Hypertension management")
  period_start     timestamptz,
  period_end       timestamptz,
  care_manager_id  uuid REFERENCES public.practitioners(id),     -- EpisodeOfCare.careManager
  fhir_extensions  jsonb,
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_episode_of_care_patient_id ON public.episode_of_care (patient_id);
-- NO GIN on fhir_extensions — not queried (REC default, deliberate).

ALTER TABLE public.episode_of_care ENABLE ROW LEVEL SECURITY;

-- SELECT: self-or-bypass (the owner sees own; a cross-actor read goes through api_get_care_thread which
-- sets wumi.bypass_audit_lock). initPlan-wrapped current_setting (…0047 advisor parity).
DROP POLICY IF EXISTS p_episode_of_care_select ON public.episode_of_care;
CREATE POLICY p_episode_of_care_select ON public.episode_of_care
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- INSERT/UPDATE/DELETE: clinician-authored, gated by encounter.write + has_patient_access. NO patient
-- write policy (a patient does not curate episodes — a clinician who can document opens/names one). The
-- RPC (api_start_episode) is the real chokepoint; these are defence-in-depth for the direct-table path.
DROP POLICY IF EXISTS p_episode_of_care_insert ON public.episode_of_care;
CREATE POLICY p_episode_of_care_insert ON public.episode_of_care
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('encounter.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  );

DROP POLICY IF EXISTS p_episode_of_care_update ON public.episode_of_care;
CREATE POLICY p_episode_of_care_update ON public.episode_of_care
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('encounter.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  )
  WITH CHECK (
    (SELECT authz.has_permission('encounter.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  );

DROP POLICY IF EXISTS p_episode_of_care_delete ON public.episode_of_care;
CREATE POLICY p_episode_of_care_delete ON public.episode_of_care
  FOR DELETE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('encounter.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  );

GRANT SELECT, INSERT, UPDATE, DELETE ON public.episode_of_care TO authenticated;

DROP TRIGGER IF EXISTS episode_of_care_audit ON public.episode_of_care;
CREATE TRIGGER episode_of_care_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.episode_of_care
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) FK WIRING — the columns were added as PLAIN uuid in Plans 04/06 so the FK is added HERE (now that
--     episode_of_care exists — no forward reference). part_of_encounter_id (…0060) + prior_prescription_id
--     (…0062) FKs already exist. Idempotent (DROP IF EXISTS → ADD).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.encounters DROP CONSTRAINT IF EXISTS encounters_episode_of_care_fk;
ALTER TABLE public.encounters
  ADD CONSTRAINT encounters_episode_of_care_fk
  FOREIGN KEY (episode_of_care_id) REFERENCES public.episode_of_care(id);

ALTER TABLE public.medication_requests DROP CONSTRAINT IF EXISTS medication_requests_episode_of_care_fk;
ALTER TABLE public.medication_requests
  ADD CONSTRAINT medication_requests_episode_of_care_fk
  FOREIGN KEY (episode_of_care_id) REFERENCES public.episode_of_care(id);

-- Index the episode links so Plan 11's per-thread episode lookups are index scans.
CREATE INDEX IF NOT EXISTS idx_encounters_episode_of_care_id
  ON public.encounters (episode_of_care_id);
CREATE INDEX IF NOT EXISTS idx_medication_requests_episode_of_care_id
  ON public.medication_requests (episode_of_care_id);

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.api_start_episode — a clinician (encounter.write) opens/names an episode and OPTIONALLY
--     attaches an encounter (the "Name this episode" affordance sets the anchor visit's episode_of_care_id).
--     Ownership is DERIVED FROM the encounter when p_encounter_id is given (never a trusted client org).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_start_episode(
  p_patient_id     uuid,
  p_title          text,
  p_type_system    text DEFAULT NULL,
  p_type_code      text DEFAULT NULL,
  p_type_display   text DEFAULT NULL,
  p_encounter_id   uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_org uuid;
  v_id  uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_title IS NULL OR length(trim(p_title)) = 0 THEN
    RAISE EXCEPTION 'episode_title_required' USING ERRCODE = 'P0001';
  END IF;

  -- Derive the facility from the anchor encounter when given (and verify it belongs to the patient —
  -- never trust a client-supplied pid/org, consensus HIGH #2). Otherwise use the caller's primary
  -- membership as the managingOrganization context.
  IF p_encounter_id IS NOT NULL THEN
    SELECT e.organization_id INTO v_org
    FROM public.encounters e
    WHERE e.id = p_encounter_id AND e.patient_id = p_patient_id;
    IF v_org IS NULL AND NOT EXISTS (
      SELECT 1 FROM public.encounters e WHERE e.id = p_encounter_id AND e.patient_id = p_patient_id
    ) THEN
      RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    SELECT fm.facility_id INTO v_org
    FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
    ORDER BY fm.facility_id NULLS LAST
    LIMIT 1;
  END IF;

  -- Active provider with encounter.write at that facility + a treatment/consent grant for the patient.
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.has_patient_access(p_patient_id, 'encounters')) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.episode_of_care
    (patient_id, organization_id, status, type_system, type_code, type_display, title, period_start)
  VALUES
    (p_patient_id, v_org, 'active', p_type_system, p_type_code, p_type_display, trim(p_title), now())
  RETURNING id INTO v_id;

  -- Attach the anchor encounter to the new episode (the linkage a "Name this episode" performs). This is
  -- curation (not clinical content), so it is allowed regardless of the encounter's finalize status.
  IF p_encounter_id IS NOT NULL THEN
    UPDATE public.encounters
      SET episode_of_care_id = v_id, updated_at = now()
      WHERE id = p_encounter_id AND patient_id = p_patient_id;
  END IF;

  -- The AFTER audit trigger on public.episode_of_care records who opened/named it (T-04-40).
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_start_episode(uuid, text, text, text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_start_episode(uuid, text, text, text, text, uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (4) public.api_get_care_thread — the AUDITED cross-actor before↓/after↑ projection. Resolves the anchor
--     encounter's episode / part_of chain, gathers the same-topic items, and returns them ordered by date
--     DESC (later above, current highlighted, earlier below — the founder's spine). SCOPE-SAFE: every item
--     is Private-facility-scoped + is_provider_hidden-excluded, exactly like api_get_clinician_summary.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_care_thread(p_encounter_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid              uuid;
  v_pid              uuid;
  v_org              uuid;
  v_episode          uuid;
  v_part_of          uuid;
  v_active_facility  uuid;
  v_open             boolean;
  v_consent_whole    boolean;
  v_consent_enc      boolean;
  v_consent_presc    boolean;
  v_consent_labs     boolean;
  v_items            jsonb;
  v_episode_json     jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Active-provider gate (a SUSPENDED provider keeps their membership → gate on is_active first, …0059/…0065 parity).
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the anchor encounter's patient + episode / part_of chain + facility.
  SELECT e.patient_id, e.episode_of_care_id, e.part_of_encounter_id, e.organization_id
  INTO v_pid, v_episode, v_part_of, v_org
  FROM public.encounters e
  WHERE e.id = p_encounter_id;
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- Whole-record entry gate (posture-aware via has_patient_access branch 2b). A non-treating,
  -- non-consented provider is refused here BEFORE any audit row is written.
  IF NOT (SELECT authz.has_patient_access(v_pid, NULL)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- AUDIT-02: log the cross-actor READ BEFORE the bypass flag is set (the …0027 bracket — this is the
  -- ONLY way a cross-actor read gets audited; Postgres has no SELECT trigger).
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'patients',
    v_pid,
    'READ',
    jsonb_build_object('op', 'care_thread', 'purpose', 'treatment', 'encounter_id', p_encounter_id)
  );

  -- Resolve the caller's ACTIVE FACILITY for the Private facility-scoping (the in-progress encounter's
  -- org, else their primary membership — …0059/…0065 idiom).
  SELECT e.organization_id INTO v_active_facility
  FROM public.encounters e
  WHERE e.patient_id = v_pid
    AND e.status = 'in-progress'
    AND (SELECT authz.has_facility_access(e.organization_id))
  ORDER BY e.period_start DESC NULLS LAST
  LIMIT 1;
  IF v_active_facility IS NULL THEN
    SELECT fm.facility_id INTO v_active_facility
    FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
    ORDER BY fm.facility_id NULLS LAST
    LIMIT 1;
  END IF;

  -- Open posture + per-category consent (identical to api_get_clinician_summary — one access model).
  v_open          := (SELECT authz.has_open_posture_access(v_pid));
  v_consent_whole := (SELECT authz.has_category_consent(v_pid, NULL));
  v_consent_enc   := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(v_pid, 'encounters'));
  v_consent_presc := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(v_pid, 'prescriptions'));
  v_consent_labs  := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(v_pid, 'labs'));

  -- Transaction-local bypass — enables the self-or-bypass RLS for the projection SELECTs only (a hidden /
  -- vaulted / cross-facility row is STILL excluded by the predicates ANDed after the bypass group).
  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  WITH thread_enc AS (
    -- The topic's encounters: the anchor, everything in its episode (if any), its follow-ups (part_of the
    -- anchor), and the visit the anchor itself follows.
    SELECT e.id, e.organization_id, e.period_start, e.status, e.class_code, e.class_display,
           e.diagnosis_display
    FROM public.encounters e
    WHERE e.patient_id = v_pid
      AND (
        e.id = p_encounter_id
        OR (v_episode IS NOT NULL AND e.episode_of_care_id = v_episode)
        OR e.part_of_encounter_id = p_encounter_id
        OR e.id = v_part_of
      )
  ),
  thread_meds AS (
    -- Prescriptions authored in a thread encounter, part_of one, or in the episode.
    SELECT m.id, m.encounter_id, m.organization_id, m.authored_on, m.medication_code_display, m.status,
           m.prior_prescription_id
    FROM public.medication_requests m
    WHERE m.patient_id = v_pid
      AND (
        m.encounter_id IN (SELECT id FROM thread_enc)
        OR m.part_of_encounter_id IN (SELECT id FROM thread_enc)
        OR (v_episode IS NOT NULL AND m.episode_of_care_id = v_episode)
      )
  ),
  origin_meds AS (
    -- The ORIGINAL prescriptions a thread refill points back to (refill→original, the "before" link).
    SELECT m.id, m.encounter_id, m.organization_id, m.authored_on, m.medication_code_display, m.status,
           m.prior_prescription_id
    FROM public.medication_requests m
    WHERE m.id IN (SELECT prior_prescription_id FROM thread_meds WHERE prior_prescription_id IS NOT NULL)
  ),
  all_meds AS (
    SELECT id, encounter_id, organization_id, authored_on, medication_code_display, status
    FROM (SELECT * FROM thread_meds UNION SELECT * FROM origin_meds) u
  ),
  thread_orders AS (
    -- Orders placed within a thread encounter (or part_of one via …0061's fhir_extensions link).
    SELECT sr.id, sr.encounter_id, sr.organization_id, sr.authored_on, sr.code_display, sr.status
    FROM public.service_requests sr
    WHERE sr.patient_id = v_pid
      AND (
        sr.encounter_id IN (SELECT id FROM thread_enc)
        OR (sr.fhir_extensions ->> 'part_of_encounter_id') IN (SELECT id::text FROM thread_enc)
      )
  ),
  thread_reports AS (
    -- Results chained from a thread order (order→result via …0032 service_request_id — lights up in Phase 5).
    SELECT d.id, d.service_request_id, d.organization_id,
           COALESCE(d.effective_time, d.issued_at) AS occurred_at, d.code_display, d.status
    FROM public.diagnostic_reports d
    WHERE d.service_request_id IN (SELECT id FROM thread_orders)
  ),
  items AS (
    -- ── Encounters ───────────────────────────────────────────────────────────────────────────────────
    SELECT 'encounter'::text AS entry_type,
           te.id             AS resource_id,
           te.id             AS encounter_id,
           te.period_start   AS occurred_at,
           COALESCE(NULLIF(te.diagnosis_display, ''), te.class_display, te.class_code, 'Visit') AS title,
           te.status         AS status,
           (te.id = p_encounter_id) AS is_current
    FROM thread_enc te
    WHERE NOT authz.is_provider_hidden('encounter', te.id, v_pid)
      AND (v_consent_enc OR te.organization_id = v_active_facility)

    UNION ALL
    -- ── Prescriptions + refills + originals ─────────────────────────────────────────────────────────
    SELECT 'medication_request'::text,
           m.id, m.encounter_id, m.authored_on,
           COALESCE(NULLIF(m.medication_code_display, ''), 'Prescription'),
           m.status, false
    FROM all_meds m
    WHERE NOT authz.is_provider_hidden('medication_request', m.id, v_pid)
      AND (v_consent_presc OR m.organization_id = v_active_facility)

    UNION ALL
    -- ── Orders (a hidden/vaulted parent encounter hides its order too — inherited visibility) ────────
    SELECT 'service_request'::text,
           sr.id, sr.encounter_id, sr.authored_on,
           COALESCE(NULLIF(sr.code_display, ''), 'Ordered test'),
           sr.status, false
    FROM thread_orders sr
    WHERE NOT authz.is_provider_hidden('encounter', sr.encounter_id, v_pid)
      AND (v_consent_enc OR sr.organization_id = v_active_facility)

    UNION ALL
    -- ── Results ─────────────────────────────────────────────────────────────────────────────────────
    SELECT 'diagnostic_report'::text,
           d.id,
           (SELECT sr.encounter_id FROM public.service_requests sr WHERE sr.id = d.service_request_id),
           d.occurred_at,
           COALESCE(NULLIF(d.code_display, ''), 'Result'),
           d.status, false
    FROM thread_reports d
    WHERE NOT authz.is_provider_hidden('diagnostic_report', d.id, v_pid)
      AND (v_consent_labs OR d.organization_id = v_active_facility)
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'entry_type',   entry_type,
           'resource_id',  resource_id,
           'encounter_id', encounter_id,
           'occurred_at',  occurred_at,
           'title',        title,
           'status',       status,
           'is_current',   is_current
         ) ORDER BY occurred_at DESC NULLS LAST), '[]'::jsonb)
  INTO v_items
  FROM items;

  -- The episode header (if the anchor belongs to a named episode) — the "Care thread · Hypertension" label.
  IF v_episode IS NOT NULL THEN
    SELECT jsonb_build_object(
      'id',           ep.id,
      'title',        ep.title,
      'status',       ep.status,
      'type_display', ep.type_display
    ) INTO v_episode_json
    FROM public.episode_of_care ep WHERE ep.id = v_episode;
  END IF;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN jsonb_build_object(
    'patient_id',           v_pid,
    'organization_id',      v_org,
    'anchor_encounter_id',  p_encounter_id,
    'episode',              v_episode_json,   -- null when the anchor has no episode yet
    'items',                v_items
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_care_thread(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_care_thread(uuid) TO authenticated;
