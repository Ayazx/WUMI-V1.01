-- Migration 076 (Phase 5, Plan 05-02) — LAB-SCOPED SELECT BOUNDARY + REALTIME PUBLICATION (LAB-02,
-- D5-01/02/05). THE security-critical core of the phase: Postgres Changes evaluates the
-- public.service_requests SELECT policy PER-SUBSCRIBER, so this lab-scoped SELECT branch IS the entire
-- realtime authorization boundary — over-deliver here and orders leak across labs.
--
-- Four things land here:
--   (1) authz.lab_sees_service_request(order_id, visibility_scope, accepted_by_org, fulfillment_actor,
--       status) — the boundary predicate. plpgsql STABLE SECURITY DEFINER SET search_path='' (the
--       …0065 authz.is_provider_hidden shape; NEVER LANGUAGE sql — a SQL DEFINER is inlined, stripping
--       the DEFINER context → RLS recursion, ENGINEERING.md "What NOT to Use" / T-05-05). A lab sees: an
--       order its org already accepted (In-progress lane); OR an UNCLAIMED active order that is global,
--       or targeted/named to a facility it belongs to. Patient-fulfillable orders are hard-excluded
--       (D5-05).
--   (2) p_service_requests_select re-created (DROP + CREATE) preserving is_active + is_patient_self +
--       the bypass bracket and ADDING the lab OR-branch — every auth.uid()/current_setting
--       initPlan-wrapped (SELECT …) for advisor parity (…0047; the C3-MISREAD note in the plan — the
--       wrap is mandated, not per-row re-eval).
--   (3) ALTER PUBLICATION supabase_realtime ADD TABLE public.service_requests — guarded idempotent so
--       the table is realtime-enabled on BOTH local AND cloud (publications are per-database; a
--       migration line, never config-only — RESEARCH §1a / Assumption A1).
--   (4) api_create_service_request gains optional p_visibility_scope + p_target_facility_ids (defaults
--       global → existing callers unaffected); a non-global scope inserts service_request_targets rows
--       (only target_type='lab' this phase). DROP+CREATE the …0061 8-arg function → the 10-arg version
--       (added trailing defaults would otherwise create an ambiguous overload).
--   (5) api_get_lab_inbox — the DEFINER reconcile-list read the client mounts alongside the realtime
--       channel. Returns MINIMAL pre-claim fields ONLY (order id · patient App-ID · LOINC · priority ·
--       time · status · accepted flag) — NO name, NO decrypted reason (D5-31). The audited decrypt of
--       the clinical reason + age/sex is on order-detail OPEN (Plan 05-03), never here.
--
-- Realtime claim-transition behaviour this policy produces (RESEARCH §1b): the accepting lab keeps
-- visibility (branch a) → live Available→In-progress; OTHER labs lose it and receive NO removal event →
-- reconciled by refetch-on-(re)subscribe + the atomic claim RPC's idempotent loser (Plan 05-03). Both
-- are correct.
--
-- Depends on: migration 075 (accepted_by* / visibility_scope columns + service_request_targets), 031
-- (the SELECT policy re-created + the service_requests_code_fk), 061 (api_create_service_request — the
-- 8-arg body re-emitted verbatim + extended), 008 (authz.is_active), 004/019 (public.facilities /
-- facility_memberships — the lab-membership lookup), 020 (public.patients — the inbox App-ID join), 017
-- (authz.encrypt_phi — the reason cipher inside the create RPC). Portable standard SQL (D-02): idempotent
-- (CREATE OR REPLACE / DROP POLICY IF EXISTS / guarded ALTER PUBLICATION); no secrets.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) authz.lab_sees_service_request — THE realtime boundary predicate (the …0065 is_provider_hidden
--     plpgsql DEFINER shape). Returns false for anon and for any non-lab order (D5-05).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.lab_sees_service_request(
  p_order_id          uuid,
  p_visibility_scope  text,
  p_accepted_by_org   uuid,
  p_fulfillment_actor text,
  p_status            text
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
  -- Anon, or a patient-fulfillable order → a lab never sees it (D5-05 hard-exclude).
  IF v_uid IS NULL OR p_fulfillment_actor IS DISTINCT FROM 'lab' THEN
    RETURN false;
  END IF;

  -- (a) An order THIS lab already accepted stays visible to that org's lab staff (their In-progress
  --     lane). This is the branch that keeps the claiming lab subscribed to its own claim UPDATE.
  IF p_accepted_by_org IS NOT NULL THEN
    RETURN EXISTS (
      SELECT 1 FROM public.facility_memberships fm
      WHERE fm.user_id = v_uid
        AND fm.facility_id = p_accepted_by_org
        AND fm.role IN ('lab_technician', 'lab_admin')
    );
  END IF;

  -- (b) An UNCLAIMED order is visible only while still active.
  IF p_status IS DISTINCT FROM 'active' THEN
    RETURN false;
  END IF;

  -- global → any lab-member caller.
  IF p_visibility_scope = 'global' THEN
    RETURN EXISTS (
      SELECT 1 FROM public.facility_memberships fm
      WHERE fm.user_id = v_uid
        AND fm.role IN ('lab_technician', 'lab_admin')
    );
  END IF;

  -- targeted/named → the caller's lab facility is a 'lab' target of this order.
  RETURN EXISTS (
    SELECT 1
    FROM public.facility_memberships fm
    JOIN public.service_request_targets t
      ON t.service_request_id = p_order_id
     AND t.target_type = 'lab'
     AND t.target_id = fm.facility_id
    WHERE fm.user_id = v_uid
      AND fm.role IN ('lab_technician', 'lab_admin')
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.lab_sees_service_request(uuid, text, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.lab_sees_service_request(uuid, text, uuid, text, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) p_service_requests_select — DROP + re-CREATE preserving self-or-bypass and ADDING the lab branch.
--     The …0047 advisor idiom: every auth.uid()/current_setting is initPlan-wrapped (SELECT …).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DROP POLICY IF EXISTS p_service_requests_select ON public.service_requests;
CREATE POLICY p_service_requests_select ON public.service_requests
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
      OR (SELECT authz.lab_sees_service_request(
             id, visibility_scope, accepted_by_org, fulfillment_actor, status))
    )
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) Realtime enablement — add service_requests to supabase_realtime (guarded idempotent; cloud-portable).
--     Postgres Changes then delivers INSERT/UPDATE gated by the SELECT policy above (the whole boundary).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'service_requests'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.service_requests;
  END IF;
END $$;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (4) public.api_create_service_request — the …0061 body re-emitted VERBATIM + optional visibility args.
--     DROP the 8-arg signature first (appending trailing DEFAULT params to CREATE OR REPLACE would create
--     an ambiguous overload); the 10-arg version accepts every prior positional call unchanged (the two
--     new params default → existing callers stamp visibility_scope='global' with 0 target rows).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DROP FUNCTION IF EXISTS public.api_create_service_request(uuid, text, text, text, text, text, text, uuid);

CREATE OR REPLACE FUNCTION public.api_create_service_request(
  p_encounter_id         uuid,
  p_system               text,
  p_code                 text,
  p_display              text,
  p_priority             text   DEFAULT 'routine',
  p_reason               text   DEFAULT NULL,
  p_fulfillment_actor    text   DEFAULT 'lab',
  p_part_of_encounter_id uuid   DEFAULT NULL,
  p_visibility_scope     text   DEFAULT 'global',
  p_target_facility_ids  uuid[] DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid       uuid;
  v_pid       uuid;
  v_org       uuid;
  v_status    text;
  v_priority  text;
  v_actor     text;
  v_scope     text;
  v_id        uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Validate the priority + fulfillment actor + visibility scope (also enforced by CHECKs; defaulted).
  v_priority := COALESCE(p_priority, 'routine');
  IF v_priority NOT IN ('routine', 'urgent', 'stat') THEN
    RAISE EXCEPTION 'invalid_priority' USING ERRCODE = 'P0001';
  END IF;
  v_actor := COALESCE(p_fulfillment_actor, 'lab');
  IF v_actor NOT IN ('lab', 'patient') THEN
    RAISE EXCEPTION 'invalid_fulfillment_actor' USING ERRCODE = 'P0001';
  END IF;
  v_scope := COALESCE(p_visibility_scope, 'global');
  IF v_scope NOT IN ('global', 'targeted', 'named') THEN
    RAISE EXCEPTION 'invalid_visibility_scope' USING ERRCODE = 'P0001';
  END IF;

  -- Derive patient_id + organization_id + status FROM the encounter — never trust a client-supplied
  -- pid/org (consensus HIGH #2, T-04-19). A missing encounter is not_found.
  SELECT e.patient_id, e.organization_id, e.status INTO v_pid, v_org, v_status
  FROM public.encounters e WHERE e.id = p_encounter_id;
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- Caller facility access: an active provider with service_request.write at the encounter's facility
  -- (doctor + nurse both hold it, …0031). A cross-facility caller fails here → not_authorized. The
  -- stable facility-authority gate (does NOT vanish at finalize, unlike the branch-2 grant).
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('service_request.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Child-write immutability (consensus HIGH #1, T-04-19): an order attaches only to an IN-PROGRESS
  -- encounter. Asserted BEFORE the treatment-grant gate so a FINALIZED encounter yields the specific
  -- linked_encounter_locked_or_invalid, not a masked not_authorized (the …0060 decision-#2 ordering).
  IF v_status <> 'in-progress' THEN
    RAISE EXCEPTION 'linked_encounter_locked_or_invalid' USING ERRCODE = 'P0001';
  END IF;

  -- Treatment-grant gate (…0038 branch 2 — live because the encounter is in-progress): matches the
  -- …0031 service_requests INSERT policy (defence-in-depth over the never-used direct-table path).
  IF NOT (SELECT authz.has_patient_access(v_pid, 'encounters')) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Insert the order. A panel is ONE row with the panel LOINC code (D4-21). The composite FK
  -- (service_requests_code_fk) rejects an unseeded/typo'd code (23503); the free-text fallback is a
  -- NULL code + a display. Unassigned (organization_id is the ordering facility; no lab FK). The reason
  -- is encrypted server-side; part_of_encounter_id rides up front for Plan 11 (care-threads);
  -- visibility_scope carries the D5-01 order-targeting default/selection.
  INSERT INTO public.service_requests
    (patient_id, organization_id, encounter_id, status, intent,
     code_system, code_code, code_display,
     reason_narrative_cipher, priority, fulfillment_actor, visibility_scope, fhir_extensions)
  VALUES
    (v_pid, v_org, p_encounter_id, 'active', 'order',
     p_system, p_code, p_display,
     authz.encrypt_phi(p_reason), v_priority, v_actor, v_scope,
     CASE WHEN p_part_of_encounter_id IS NULL THEN NULL
          ELSE jsonb_build_object('part_of_encounter_id', p_part_of_encounter_id) END)
  RETURNING id INTO v_id;

  -- Order-visibility targeting (D5-01): a non-global scope records the addressed labs. Only
  -- target_type='lab' is written this phase (company/area are schema-forward — DF-68/Phase-8). The
  -- DEFINER role writes past service_request_targets' no-client-write RLS. A NULL/empty array is a no-op.
  IF v_scope <> 'global' AND p_target_facility_ids IS NOT NULL THEN
    INSERT INTO public.service_request_targets (service_request_id, target_type, target_id)
    SELECT v_id, 'lab', fid
    FROM unnest(p_target_facility_ids) AS fid
    WHERE fid IS NOT NULL;
  END IF;

  -- The AFTER audit trigger on public.service_requests records the write (+ the actor) automatically.
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_create_service_request(uuid, text, text, text, text, text, text, uuid, text, uuid[])
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_create_service_request(uuid, text, text, text, text, text, text, uuid, text, uuid[])
  TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (5) public.api_get_lab_inbox — the MINIMAL pre-claim reconcile-list read (D5-31). A DEFINER list over
--     the lab's visible orders (via authz.lab_sees_service_request — the SAME boundary the realtime
--     channel honors), projecting App-ID + test + priority + time + status + accepted flag ONLY. NO
--     patient name, NO decrypted reason — the audited decrypt is on order-detail open (Plan 05-03).
--     Default triage order stat→urgent→routine, then oldest-first (D5-04). NOT audited: pre-claim minimal
--     ref is the same non-PHI surface realtime delivers raw; the audit fires only on detail open.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_lab_inbox(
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
        'id',             sr.id,
        'patient_app_id', pt.app_id,
        'code_system',    sr.code_system,
        'code_code',      sr.code_code,
        'code_display',   sr.code_display,
        'priority',       sr.priority,
        'status',         sr.status,
        'authored_on',    sr.authored_on,
        'accepted',       (sr.accepted_by IS NOT NULL)
      ) AS row,
      CASE sr.priority WHEN 'stat' THEN 0 WHEN 'urgent' THEN 1 WHEN 'routine' THEN 2 ELSE 3 END AS prio_rank,
      sr.authored_on AS authored_on
    FROM public.service_requests sr
    JOIN public.patients pt ON pt.id = sr.patient_id
    WHERE sr.fulfillment_actor = 'lab'
      AND (SELECT authz.lab_sees_service_request(
             sr.id, sr.visibility_scope, sr.accepted_by_org, sr.fulfillment_actor, sr.status))
    ORDER BY prio_rank, sr.authored_on ASC NULLS LAST
    LIMIT  GREATEST(p_limit, 0)
    OFFSET GREATEST(p_offset, 0)
  ) q;

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_lab_inbox(int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_lab_inbox(int, int) TO authenticated;
