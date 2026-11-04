-- Migration 100 (Phase 6, Plan 06-03) — THE PHARMACY-SCOPED BOUNDARY: feed-maintenance trigger + the
-- feed's SELECT policy + the feed realtime publication + api_create visibility/targeting/ack + the masked
-- api_get_pharmacy_inbox (RX-03, D6-01/04/05/28/39, H7).
--
-- THE security-critical core of the phase. Postgres Changes evaluates a table's SELECT policy PER
-- SUBSCRIBER, so the policy created here IS the entire realtime authorization boundary — over-deliver and
-- prescriptions leak across pharmacies.
--
-- ── The ONE structural rule this migration exists to enforce (D6-39 / review C2) ─────────────────────
-- The base public.medication_requests SELECT policy (…0034:57-67 — patient-self OR the audit bypass) is
-- LEFT COMPLETELY UNTOUCHED. This migration deliberately creates NO policy on that table. A pharmacy
-- OR-branch there — which is what the labs analog (…0076:114-126) did for service_requests, and what a
-- realtime subscription on medication_requests would require — would hand any pharmacist the drug name
-- pre-claim via one direct PostgREST read, because RLS is row-level and …0034:103 grants SELECT
-- table-wide (see …0099's header for the full reasoning; incident M-016).
-- Pharmacies therefore read and subscribe ONLY to public.pharmacy_inbox_feed, which has no drug column.
--
-- Five things land here:
--   (1) authz.pharmacy_sees_medication_request(...) — the boundary predicate, cloned from
--       authz.lab_sees_service_request (…0076:46-108) as plpgsql STABLE SECURITY DEFINER SET
--       search_path=''. NEVER `LANGUAGE sql`: a SQL DEFINER is INLINED by the planner, which strips the
--       DEFINER context → the helper re-enters RLS → infinite recursion (ENGINEERING.md "What NOT to Use").
--       It gates the FEED's SELECT policy and the …0102 accept re-check — never the base table.
--   (2) authz.sync_pharmacy_inbox_feed() — the SECURITY DEFINER AFTER INSERT/UPDATE trigger that
--       maintains the masked projection, copying ONLY masked columns (never medication_code_*).
--   (3) The feed's SELECT policy (the whole per-subscriber realtime boundary) + the one-time backfill.
--   (4) ALTER PUBLICATION supabase_realtime for the FEED — with an explicit DROP-then-ADD guard.
--   (5) api_create_medication_request + api_get_pharmacy_inbox.
--
-- ── Why the trigger MUST be SECURITY DEFINER (not merely conventional) ───────────────────────────────
-- …0034:70-77 ships a CLIENT INSERT policy on medication_requests, so a doctor can insert a prescription
-- by direct PostgREST call, not only through the DEFINER RPC. In that path the trigger fires as
-- `authenticated`, which holds no write privilege on pharmacy_inbox_feed (…0099 grants SELECT only and
-- defines no write policy) — the feed row would silently never materialize and the script would appear in
-- NO pharmacy inbox. SECURITY DEFINER makes the trigger run as the owner in BOTH paths.
--
-- ── Deltas from the labs analog, verified against the live schema (M-004: the plan is a hypothesis) ──
--   D-1  No fulfillment_actor on medication_requests → inbox eligibility is
--        `intent='order' AND status IN ('active','on-hold')`.
--   D-2  The plan said to derive the feed's priority from the source encounter. public.encounters has NO
--        priority column (…0030's CREATE TABLE; no later migration adds one) — so …0099 added `priority`
--        to medication_requests via the …0061 idiom and this migration gives the create RPC a p_priority
--        param, making the D6-04 triage ordering real and writable instead of a dead constant.
--   D-3  authz.encrypt_phi RETURNS bytea (…0017:88-89) → prescribe_interaction_override_cipher is bytea.
--
-- Depends on: 099 (the columns + medication_request_targets + pharmacy_inbox_feed), 034 (the base table +
-- its UNTOUCHED SELECT policy), 062 (api_create_medication_request — the 17-arg body re-emitted verbatim
-- + extended), 017 (authz.encrypt_phi), 008 (authz.is_active / has_permission), 038
-- (authz.has_patient_access), 004/019 (facilities / facility_memberships), 020 (patients — the App-ID).
-- Portable standard SQL (D-02): idempotent (CREATE OR REPLACE / DROP … IF EXISTS / guarded ALTER
-- PUBLICATION); no secrets; no local-only setting. The ALTER PUBLICATION is PER-DATABASE — it must be
-- re-verified on wumi-health-dev at the phase-close cloud pass (06-13).

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) authz.pharmacy_sees_medication_request — THE boundary predicate (the …0076:46-108 shape).
--     Returns false for anon and for any non-order intent. Gates the FEED, never medication_requests.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.pharmacy_sees_medication_request(
  p_script_id        uuid,
  p_visibility_scope text,
  p_accepted_by_org  uuid,
  p_intent           text,
  p_status           text
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  -- Anon, or a non-order intent (a proposal/plan is not a dispensable script) → never pharmacy-visible.
  -- DELTA D-1: intent is the actor gate here; medication_requests has no fulfillment_actor column.
  IF v_uid IS NULL OR p_intent IS DISTINCT FROM 'order' THEN
    RETURN false;
  END IF;

  -- (a) A script THIS pharmacy already accepted stays visible to that org's pharmacists (their
  --     In-progress lane) — the branch that keeps the claiming pharmacy subscribed to its own claim.
  IF p_accepted_by_org IS NOT NULL THEN
    RETURN EXISTS (
      SELECT 1 FROM public.facility_memberships fm
      WHERE fm.user_id = v_uid
        AND fm.facility_id = p_accepted_by_org
        AND fm.role = 'pharmacist'
    );
  END IF;

  -- (b) An UNCLAIMED script is visible only while inbox-eligible (DELTA D-1).
  IF p_status IS DISTINCT FROM 'active' AND p_status IS DISTINCT FROM 'on-hold' THEN
    RETURN false;
  END IF;

  -- global → any pharmacist-member caller (D6-01 default).
  IF p_visibility_scope = 'global' THEN
    RETURN EXISTS (
      SELECT 1 FROM public.facility_memberships fm
      WHERE fm.user_id = v_uid
        AND fm.role = 'pharmacist'
    );
  END IF;

  -- targeted/named → the caller's pharmacy facility is a 'pharmacy' target of THIS script.
  RETURN EXISTS (
    SELECT 1
    FROM public.facility_memberships fm
    JOIN public.medication_request_targets t
      ON t.medication_request_id = p_script_id
     AND t.target_type = 'pharmacy'
     AND t.target_id = fm.facility_id
    WHERE fm.user_id = v_uid
      AND fm.role = 'pharmacist'
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.pharmacy_sees_medication_request(uuid, text, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.pharmacy_sees_medication_request(uuid, text, uuid, text, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) authz.sync_pharmacy_inbox_feed — the masked-projection maintenance trigger.
--     Copies ONLY masked columns. medication_code_system/_code/_display, the dosage columns and every
--     cipher are NEVER referenced here — that absence is the D6-28 mask, and pharmacy_inbox_feed has no
--     column to receive them even if this function tried (…0099).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.sync_pharmacy_inbox_feed()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.intent = 'order' AND NEW.status IN ('active', 'on-hold') THEN
    -- Inbox-eligible → UPSERT the masked row. patient_app_id is the opaque WMH-XXXXXXX App ID, joined
    -- from public.patients (never a name/CNIC). priority COALESCEs because …0099's column is
    -- NULL-tolerant for rows that predate it (the …0061 shape).
    INSERT INTO public.pharmacy_inbox_feed (
      medication_request_id, patient_app_id, pharmacy_display_category,
      priority, visibility_scope, status, accepted_by_org, authored_on, updated_at)
    SELECT
      NEW.id, p.app_id, NEW.pharmacy_display_category,
      COALESCE(NEW.priority, 'routine'), NEW.visibility_scope, NEW.status,
      NEW.accepted_by_org, NEW.authored_on, now()
    FROM public.patients p
    WHERE p.id = NEW.patient_id
    ON CONFLICT (medication_request_id) DO UPDATE SET
      pharmacy_display_category = EXCLUDED.pharmacy_display_category,
      priority                  = EXCLUDED.priority,
      visibility_scope          = EXCLUDED.visibility_scope,
      status                    = EXCLUDED.status,
      accepted_by_org           = EXCLUDED.accepted_by_org,
      authored_on               = EXCLUDED.authored_on,
      updated_at                = now();
  ELSE
    -- The script left the inbox (completed / cancelled / entered-in-error / draft / stopped / unknown,
    -- or the intent changed) → drop the masked row so it disappears from EVERY pharmacy inbox at once.
    -- Realtime does not RLS-filter DELETE events, but the payload is only the PK (an opaque uuid) — the
    -- projection has no sensitive column for that event to leak (…0099 header).
    DELETE FROM public.pharmacy_inbox_feed WHERE medication_request_id = NEW.id;
  END IF;
  RETURN NULL;  -- AFTER trigger: the return value is ignored.
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_pharmacy_inbox_feed ON public.medication_requests;
CREATE TRIGGER trg_sync_pharmacy_inbox_feed
  AFTER INSERT OR UPDATE ON public.medication_requests
  FOR EACH ROW EXECUTE FUNCTION authz.sync_pharmacy_inbox_feed();

-- One-time backfill of scripts that were already inbox-eligible before this migration.
-- (A DELETE of a base row cascades to the feed via …0099's FK, so no backfill-delete is needed.)
INSERT INTO public.pharmacy_inbox_feed (
  medication_request_id, patient_app_id, pharmacy_display_category,
  priority, visibility_scope, status, accepted_by_org, authored_on, updated_at)
SELECT
  mr.id, p.app_id, mr.pharmacy_display_category,
  COALESCE(mr.priority, 'routine'), mr.visibility_scope, mr.status,
  mr.accepted_by_org, mr.authored_on, now()
FROM public.medication_requests mr
JOIN public.patients p ON p.id = mr.patient_id
WHERE mr.intent = 'order'
  AND mr.status IN ('active', 'on-hold')
ON CONFLICT (medication_request_id) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) The FEED's SELECT policy — the entire pharmacy boundary, for both the reconcile read and every
--     realtime subscriber. NO client write policy (the DEFINER trigger above is the only writer).
--     The intent argument is the literal 'order' because the trigger only ever admits intent='order'
--     rows into the feed — the column is not carried, so it cannot drift.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DROP POLICY IF EXISTS p_pharmacy_inbox_feed_select ON public.pharmacy_inbox_feed;
CREATE POLICY p_pharmacy_inbox_feed_select ON public.pharmacy_inbox_feed
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.pharmacy_sees_medication_request(
       medication_request_id, visibility_scope, accepted_by_org, 'order', status))
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (4) Realtime enablement — publish the FEED, and ONLY the feed.
--     Whole-table publication is SAFE here precisely because the projection has no sensitive column
--     (…0099) — the column-scoped publication D6-39 superseded is neither needed nor sufficient.
--     The guard is an explicit DROP-then-ADD, not the labs' `IF NOT EXISTS … ADD` (…0076:132-142): a bare
--     ADD against an already-present table silently fails to re-scope it, so a re-run could leave a stale
--     definition in place (the Review-MEDIUM review finding). DROP+ADD converges on the intended state.
--     public.medication_requests is DELIBERATELY NEVER added to this publication (D6-39) — doing so would
--     force a pharmacy SELECT branch onto the base table and re-open the C2 leak.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'pharmacy_inbox_feed'
  ) THEN
    ALTER PUBLICATION supabase_realtime DROP TABLE public.pharmacy_inbox_feed;
  END IF;
  ALTER PUBLICATION supabase_realtime ADD TABLE public.pharmacy_inbox_feed;
END $$;

-- Fail the migration LOUDLY if the publication did not take (the boundary is only real if realtime can
-- actually deliver it). Asserted here rather than trusted — publications are per-database, so this also
-- becomes the cloud-pass proof when …0100 runs against wumi-health-dev (06-13).
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'pharmacy_inbox_feed'
  ) THEN
    RAISE EXCEPTION 'pharmacy_inbox_feed is not in supabase_realtime after ALTER PUBLICATION';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'medication_requests'
  ) THEN
    RAISE EXCEPTION 'medication_requests must NEVER be in supabase_realtime (D6-39 / C2 drug-name leak)';
  END IF;
END $$;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (5a) public.api_create_medication_request — the …0062:80-183 body re-emitted VERBATIM + the additive
--      visibility / targeting / triage / prescribe-ack params (D6-01, H7).
--
--      DROP the 17-arg signature FIRST: appending trailing DEFAULT params via a bare CREATE OR REPLACE
--      would leave BOTH overloads resolvable and every client call would fail at RUNTIME with 42725
--      "function is not unique" — while `db reset` and every internal-callee test stayed green. That is
--      not hypothetical: it is this project's own 2026-07-12 api_record_security_event bug (…0086),
--      which 666 passing pgTAP missed because no test ever invoked the public wrapper (M-031). The
--      Task-3 test therefore invokes BOTH call shapes (M9).
--
--      Every new param is trailing + DEFAULTed, so all existing callers are unaffected: they stamp
--      visibility_scope='global' with 0 targets, priority='routine', and NULL ack/override.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DROP FUNCTION IF EXISTS public.api_create_medication_request(
  uuid, text, text, text, numeric, text, text, text, int, numeric, int, text,
  uuid, uuid, uuid, boolean, text);

CREATE OR REPLACE FUNCTION public.api_create_medication_request(
  p_encounter_id            uuid,
  p_system                  text,
  p_code                    text,
  p_display                 text,
  p_dose_quantity           numeric,
  p_dose_unit               text,
  p_route                   text,
  p_frequency               text,
  p_duration_days           int,
  p_dispense_quantity       numeric,
  p_refills_allowed         int,
  p_instructions            text,
  p_prior_prescription_id   uuid    DEFAULT NULL,
  p_part_of_encounter_id    uuid    DEFAULT NULL,
  p_episode_of_care_id      uuid    DEFAULT NULL,
  p_allergy_override        boolean DEFAULT false,
  p_allergy_override_reason text    DEFAULT NULL,
  -- ── new, all trailing + DEFAULTed (Plan 06-03) ──
  p_visibility_scope                text   DEFAULT 'global',   -- D6-01 pharmacy targeting
  p_target_pharmacy_ids             uuid[] DEFAULT NULL,       -- required for a non-global scope
  p_priority                        text   DEFAULT 'routine',  -- D6-04 triage (Delta D-2)
  p_prescribe_interaction_ack       jsonb  DEFAULT NULL,       -- H7/D6-10 structured ack
  p_prescribe_interaction_override  text   DEFAULT NULL        -- H7/D6-10 free-text reason → ENCRYPTED
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_pid          uuid;
  v_org          uuid;
  v_status       text;
  v_override     boolean;
  v_scope        text;
  v_priority     text;
  v_id           uuid;
  v_target_count int;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  v_override := COALESCE(p_allergy_override, false);

  -- Validate the visibility scope + priority (also enforced by the …0099 CHECKs; defaulted).
  v_scope := COALESCE(p_visibility_scope, 'global');
  IF v_scope NOT IN ('global', 'targeted', 'named') THEN
    RAISE EXCEPTION 'invalid_visibility_scope' USING ERRCODE = 'P0001';
  END IF;
  v_priority := COALESCE(p_priority, 'routine');
  IF v_priority NOT IN ('routine', 'urgent', 'stat') THEN
    RAISE EXCEPTION 'invalid_priority' USING ERRCODE = 'P0001';
  END IF;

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
  -- it); only free-text narratives are encrypted. The allergy override is PERSISTED. prescriber_id is
  -- NULL — practitioners is empty until Phase 8 (the …0061 requester_id precedent); "who prescribed" is
  -- the AFTER audit trigger's actor_uid, never a fabricated FK.
  --
  -- H7/D6-10: the structured ack rides as PLAIN jsonb (tier/pair codes — non-narrative, and 06-12 must
  -- query it); the free-text override reason is narrative PHI → authz.encrypt_phi, which returns bytea
  -- (…0017:88-89). Encrypting inside the DEFINER RPC is mandatory: `authenticated` has no authz USAGE, so
  -- a direct client insert could never write the cipher (D2-17/T-04-21). The reason is retained ONLY when
  -- an ack was actually recorded — mirroring …0062:170's allergy-override shape, so a stray reason can
  -- never be persisted against a prescription that acknowledged nothing.
  INSERT INTO public.medication_requests
    (patient_id, organization_id, encounter_id, prescriber_id, status, intent,
     medication_code_system, medication_code_code, medication_code_display,
     dose_quantity, dose_unit, route, frequency, duration_days, dispense_quantity, refills_allowed,
     dosage_instruction_narrative_cipher,
     prior_prescription_id, part_of_encounter_id, episode_of_care_id,
     allergy_override, allergy_override_reason,
     visibility_scope, priority,
     prescribe_interaction_ack, prescribe_interaction_override_cipher)
  VALUES
    (v_pid, v_org, p_encounter_id, NULL, 'active', 'order',
     p_system, p_code, p_display,
     p_dose_quantity, p_dose_unit, p_route, p_frequency, p_duration_days, p_dispense_quantity,
     p_refills_allowed,
     authz.encrypt_phi(p_instructions),
     p_prior_prescription_id, p_part_of_encounter_id, p_episode_of_care_id,
     v_override, CASE WHEN v_override THEN p_allergy_override_reason ELSE NULL END,
     v_scope, v_priority,
     p_prescribe_interaction_ack,
     CASE WHEN p_prescribe_interaction_ack IS NULL THEN NULL
          ELSE authz.encrypt_phi(p_prescribe_interaction_override) END)
  RETURNING id INTO v_id;

  -- D6-01 pharmacy targeting, with the …0092 W-2 target-validity guard cloned (Review-M): a non-global
  -- scope records the addressed pharmacies, FILTERED to REAL active `type='pharmacy'` facilities, so a
  -- typo'd / stale / non-pharmacy / inactive id is dropped rather than silently making the script
  -- undeliverable. A non-global scope resolving to ZERO valid targets is a HARD error → the RAISE rolls
  -- back the whole function (the orphan script, its feed row and its audit row), so an unroutable
  -- prescription is NEVER persisted while the prescriber believes it was dispatched. The DEFINER role
  -- writes past medication_request_targets' no-client-write RLS.
  IF v_scope <> 'global' THEN
    INSERT INTO public.medication_request_targets (medication_request_id, target_type, target_id)
    SELECT DISTINCT v_id, 'pharmacy', f.id
    FROM public.facilities f
    WHERE f.id = ANY (COALESCE(p_target_pharmacy_ids, ARRAY[]::uuid[]))
      AND f.type = 'pharmacy'
      AND f.status = 'active';

    GET DIAGNOSTICS v_target_count = ROW_COUNT;
    IF v_target_count = 0 THEN
      RAISE EXCEPTION 'no_valid_targets' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  -- The AFTER audit trigger on public.medication_requests records the write (+ the actor) automatically,
  -- and trg_sync_pharmacy_inbox_feed has already materialized the masked feed row.
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_create_medication_request(
  uuid, text, text, text, numeric, text, text, text, int, numeric, int, text,
  uuid, uuid, uuid, boolean, text, text, uuid[], text, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_create_medication_request(
  uuid, text, text, text, numeric, text, text, text, int, numeric, int, text,
  uuid, uuid, uuid, boolean, text, text, uuid[], text, jsonb, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (5b) public.medication_request_targets integrity trigger — the …0092:158-179 I-2 defence-in-depth
--      clone. A hard FK is avoided (target_type admits 'company'/'area' schema-forward rows, DF-77);
--      instead a BEFORE trigger asserts a target_type='pharmacy' row references a real type='pharmacy'
--      facility. company/area rows pass through (none are written this phase).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.medication_request_targets_validate()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.target_type = 'pharmacy' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.facilities f
      WHERE f.id = NEW.target_id AND f.type = 'pharmacy'
    ) THEN
      RAISE EXCEPTION 'target_not_a_pharmacy_facility' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_medication_request_targets_validate ON public.medication_request_targets;
CREATE TRIGGER trg_medication_request_targets_validate
  BEFORE INSERT OR UPDATE ON public.medication_request_targets
  FOR EACH ROW EXECUTE FUNCTION public.medication_request_targets_validate();

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (5c) public.api_get_pharmacy_inbox — the MINIMAL pre-claim reconcile-list read (D6-28), the …0076:272-325
--      shape. It reads public.pharmacy_inbox_feed — NEVER public.medication_requests — so it CANNOT
--      project a drug name even by mistake: the source relation has no such column.
--      Gated by the SAME helper the feed's SELECT policy and the realtime channel honor, so the wrapper
--      can never diverge from (widen past) the RLS boundary — the I-20 lab lesson.
--      Triage-ordered stat→urgent→routine, then oldest-first (D6-04). NOT audited: this is the same
--      minimal non-PHI surface realtime already delivers; the audited full-drug reveal is the post-claim
--      detail open (…0101), never here (D6-29).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_pharmacy_inbox(
  p_limit  int DEFAULT 50,
  p_offset int DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_out jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(q.row ORDER BY q.prio_rank, q.authored_on ASC NULLS LAST), '[]'::jsonb)
  INTO v_out
  FROM (
    SELECT
      jsonb_build_object(
        'id',                        f.medication_request_id,
        'patient_app_id',            f.patient_app_id,
        'pharmacy_display_category', f.pharmacy_display_category,
        'priority',                  f.priority,
        'status',                    f.status,
        'authored_on',               f.authored_on,
        'accepted',                  (f.accepted_by_org IS NOT NULL)
      ) AS row,
      CASE f.priority WHEN 'stat' THEN 0 WHEN 'urgent' THEN 1 WHEN 'routine' THEN 2 ELSE 3 END AS prio_rank,
      f.authored_on AS authored_on
    FROM public.pharmacy_inbox_feed f
    WHERE (SELECT authz.pharmacy_sees_medication_request(
             f.medication_request_id, f.visibility_scope, f.accepted_by_org, 'order', f.status))
    ORDER BY prio_rank, f.authored_on ASC NULLS LAST
    LIMIT  GREATEST(p_limit, 0)
    OFFSET GREATEST(p_offset, 0)
  ) q;

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_pharmacy_inbox(int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_pharmacy_inbox(int, int) TO authenticated;
