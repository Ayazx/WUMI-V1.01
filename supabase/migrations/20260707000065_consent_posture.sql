-- Migration 065 (Phase 4, Plan 04-09) — CONSENT POSTURE (ENC-03 / D4-13) — the phase's HIGHEST-STAKES
-- new privacy boundary. Adds a per-patient Private/Open record-sharing default + a per-item hide/reveal
-- blocklist (public.record_shares), folds the Open-posture branch into the ONE crown-jewel resolver
-- (authz.has_patient_access, branch 2b), and layers the per-item + vault exclusion into EVERY cross-actor
-- projection INCLUDING the signed-URL mint (api_get_report_signed_url) — the mint IS the file access
-- decision, not just the download (consensus HIGH #4, closes the FILE-02 gap). Also folds in the deferred
-- cross-actor patient-photo VIEW (DF-41 seam / DF-54) as a grant-gated, photo-folder-scoped storage read.
--
-- ── The fix-everywhere chokepoint (ENGINEERING §2 principle 8; RESEARCH §Pattern 4 / Pitfall 1/5) ──────────
-- Cross-actor reads NEVER hit the clinical tables' SELECT policies with a truthy result — those are
-- self-or-bypass, and the bypass is set only INSIDE the audited-read RPCs AFTER has_patient_access passes.
-- So the posture lives in TWO chokepoints, never sprinkled across table policies:
--   (A) authz.has_patient_access — the WHOLE-record entry gate: branch (2b) grants a TREATING provider
--       (the branch-2 in-progress-encounter + has_facility_access shape) whole access under Open. Posture
--       widens WHAT a treating provider sees, NOT WHO counts as treating — a non-treating app provider has
--       no in-progress encounter at their facility, so 2b (like branch 2) never fires for them.
--   (B) the cross-actor PROJECTIONS — api_get_clinician_summary (…0059), api_get_clinician_worklist
--       (…0064), and the signed-URL MINT (api_get_report_signed_url, …0053/…0056 cross-actor path):
--         • under Open (authz.has_open_posture_access) every category WIDENS to the whole cross-facility
--           record (Private keeps the …0059 active-facility scoping);
--         • authz.is_provider_hidden excludes, per row: a record_shares 'hidden' item (deny-wins) OR a
--           is_vault_blocked item UNLESS a record_shares 'revealed' row lifts it (Vault stays authoritative
--           in BOTH postures — D4-13 hard requirement; the ONLY lift is an explicit patient reveal).
--
-- ── The signed-URL mint IS the access decision (consensus HIGH #4 / T-04-51) ───────────────────────────
-- api_get_report_signed_url was patient-self only (…0053; a provider got no_patient_record). This migration
-- ADDs a cross-actor (provider) path: resolve the attachment's patient, gate is_active + has_patient_access,
-- AUDIT the mint (it is cross-actor PHI access), apply is_provider_hidden (hidden / vaulted-unless-revealed),
-- and return the path only if allowed (else not_authorized). The patient-self path stays UNCHANGED. So a
-- since-vaulted / patient-hidden attachment can no longer have bytes fetched by a stale grant.
--
-- ── No RLS recursion / advisor parity (Pitfall / ENGINEERING "What NOT to Use") ─────────────────────────────
-- Every helper/RPC here is `LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''`, fully-qualified —
-- NEVER `LANGUAGE sql` on the RLS-touching authz.has_patient_access / is_provider_hidden /
-- has_open_posture_access (a SQL DEFINER is INLINED, stripping the DEFINER context → RLS recursion). Every
-- auth.uid()/current_setting is initPlan-wrapped ((SELECT …)) so the cloud advisor stays clean (…0047 parity).
--
-- ── Step-up on the posture change (Review MEDIUM; DF-49 lesson) ──────────────────────────────────
-- The record-sharing posture is a GLOBAL PHI-sharing setting, so api_set_record_sharing_posture REQUIRES a
-- fresh step-up proof: it bcrypt-verifies the account password against auth.users (the exact api_verify_password
-- pattern …0016/…0056) and applies ONLY on a match (else RAISE step_up_required). The server ALWAYS verifies —
-- binding the proof to the mutation, not trusting a client-side gate (the DF-49 crown-jewel lesson).
--
-- ── Chosen shapes (documented per the output spec) ─────────────────────────────────────────────────────
--   • record_sharing_posture = a column on public.patients (1:1 non-PHI patient state, audited by the
--     existing patients trigger — RESEARCH A6). Default 'private' (PDPB opt-in) → NO backfill for existing rows.
--   • record_shares = the vault_items shape + a share_state('hidden'|'revealed') column; UNIQUE per
--     (patient, resource_type, resource_id) so an item is EITHER hidden OR revealed, never both.
--   • hide/reveal validate the resource exists AND belongs to the caller (Review MEDIUM → not_found).
--   • cross-actor photo VIEW (DF-41/DF-54): a photo-FOLDER-scoped storage.objects SELECT policy gated on
--     has_patient_access — a treating/consented provider may read the patient photo (respects posture via
--     has_patient_access); the general report read policy is NOT widened.
--
-- Depends on: migration 016 (public.api_verify_password — the bcrypt-vs-auth.users step-up pattern),
-- 018 (authz.audit_row / audit_log), 020 (public.patients — the posture column target + updated_at + the
-- patients_audit trigger), 025/038 (authz.has_patient_access — the resolver re-emitted here), 008
-- (authz.is_active / has_facility_access / current_role_at), 030/032/033/034/049 (the clinical tables the
-- hide/reveal ownership check + projections read), 053 (public.attachments + api_get_report_signed_url +
-- the reports bucket/storage.objects read policy), 055 (authz.is_vault_blocked — orthogonal vault deny),
-- 059 (api_get_clinician_summary + authz.has_category_consent), 063 (write-Storage photo pointer + the
-- storage.objects INSERT policy), 064 (api_get_clinician_worklist). This file is the RESERVED slot …0065;
-- it applies between …0064 and the independent …0066. Portable standard SQL (D-02): idempotent
-- (CREATE OR REPLACE / IF NOT EXISTS / DROP POLICY IF EXISTS / constraint-guarded ALTER); no secrets; NO
-- clinical/dev data (dev posture/hide/reveal rows live ONLY in seed.sql — T-03-23 dev-seed-leakage guard).

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.patients.record_sharing_posture — the per-patient Private/Open default (D4-13). Default
--     'private' (PDPB opt-in) covers every existing row with NO backfill. Non-PHI 1:1 patient state,
--     audited by the existing patients_audit trigger (…0020). CHECK constrains the closed vocabulary.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.patients
  ADD COLUMN IF NOT EXISTS record_sharing_posture text NOT NULL DEFAULT 'private'
    CHECK (record_sharing_posture IN ('private', 'open'));

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.record_shares — the per-item override/blocklist (D2-12 extended). vault_items shape (…0055)
--     + a share_state column. Self-scoped SELECT RLS + AFTER audit trigger; NO client write policy —
--     mutated ONLY by api_hide_record_from_providers / api_reveal_record_to_providers (DEFINER, owner-resolved).
--     UNIQUE(patient, type, id) → an item is EITHER 'hidden' OR 'revealed', never both (no conflict).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.record_shares (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id     uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  resource_type  text NOT NULL,   -- 'encounter'|'observation'|'diagnostic_report'|'medication_request'|'allergy'|'condition'|'attachment'
  resource_id    uuid NOT NULL,
  share_state    text NOT NULL CHECK (share_state IN ('hidden', 'revealed')),
  -- 'hidden'   = Open posture, patient revoked THIS item from providers (per-item blocklist, deny-wins).
  -- 'revealed' = patient exposed a specific VAULT item to providers (the reveal path; lifts is_vault_blocked).
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT record_shares_unique_resource UNIQUE (patient_id, resource_type, resource_id)
);

-- is_provider_hidden() probes by (resource_type, resource_id, patient_id); index that lookup so the
-- per-row projection predicate is an index scan, not a seq scan (matches idx_vault_items_resource).
CREATE INDEX IF NOT EXISTS idx_record_shares_resource
  ON public.record_shares (resource_type, resource_id);
CREATE INDEX IF NOT EXISTS idx_record_shares_patient_id
  ON public.record_shares (patient_id);

ALTER TABLE public.record_shares ENABLE ROW LEVEL SECURITY;

-- SELECT: the patient sees their OWN hide/reveal state (so the per-item UI can render it). initPlan-wrapped
-- for advisor parity (…0047). Mirrors p_vault_items_select (…0055).
DROP POLICY IF EXISTS p_record_shares_select ON public.record_shares;
CREATE POLICY p_record_shares_select ON public.record_shares
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.is_patient_self(patient_id))
  );

-- NO client INSERT/UPDATE/DELETE policy — record_shares is mutated ONLY by the owner-resolved DEFINER RPCs.
GRANT SELECT ON public.record_shares TO authenticated;

DROP TRIGGER IF EXISTS record_shares_audit ON public.record_shares;
CREATE TRIGGER record_shares_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.record_shares
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) authz.has_open_posture_access(patient) — the ONE Open-posture predicate. TRUE iff the patient opted
--     Open AND the caller is a TREATING provider (the branch-2 in-progress-encounter + has_facility_access
--     shape). Reused BOTH in has_patient_access branch (2b) AND in the projection widening — one source of
--     truth for "this is an Open-posture treating read". plpgsql DEFINER search_path='' (NEVER LANGUAGE sql).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.has_open_posture_access(p_patient_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM public.patients p
    WHERE p.id = p_patient_id
      AND p.record_sharing_posture = 'open'
  )
  AND EXISTS (                                         -- caller is a treating provider (branch-2 shape)
    SELECT 1 FROM public.encounters e
    WHERE e.patient_id = p_patient_id
      AND e.status = 'in-progress'
      AND (SELECT authz.has_facility_access(e.organization_id))
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.has_open_posture_access(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.has_open_posture_access(uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (4) authz.is_provider_hidden(type, id, patient) — the ONE shared per-item cross-actor deny helper.
--     TRUE ⇒ hide the row from providers (the projections AND the mint AND NOT this):
--       • a record_shares 'hidden' row exists for it (Open-posture per-item blocklist — deny-wins), OR
--       • it is is_vault_blocked AND there is NO record_shares 'revealed' row (Vault stays hidden in BOTH
--         postures; the ONLY lift is an explicit patient reveal).
--     FALSE ⇒ the row is visible to the (already access-gated) provider read.
--     Used ONLY in the CROSS-ACTOR paths — the patient's own api_get_my_timeline keeps is_vault_blocked
--     directly (a patient hiding an item FROM PROVIDERS still sees it themselves). plpgsql DEFINER (never sql).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.is_provider_hidden(
  p_resource_type text,
  p_resource_id   uuid,
  p_patient_id    uuid
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN
    -- (a) per-item hidden → always deny (deny-wins, even over a vault reveal — the UNIQUE constraint means
    --     an item is never both, so this is a clean OR).
    EXISTS (
      SELECT 1 FROM public.record_shares rs
      WHERE rs.patient_id = p_patient_id
        AND rs.resource_type = p_resource_type
        AND rs.resource_id = p_resource_id
        AND rs.share_state = 'hidden'
    )
    OR (
      -- (b) vaulted AND not explicitly revealed → deny (Vault authoritative in both postures).
      authz.is_vault_blocked(p_resource_type, p_resource_id, p_patient_id)
      AND NOT EXISTS (
        SELECT 1 FROM public.record_shares rs
        WHERE rs.patient_id = p_patient_id
          AND rs.resource_type = p_resource_type
          AND rs.resource_id = p_resource_id
          AND rs.share_state = 'revealed'
      )
    );
END;
$$;

REVOKE ALL ON FUNCTION authz.is_provider_hidden(text, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.is_provider_hidden(text, uuid, uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (5) authz.resource_belongs_to_patient(type, id, patient) — the hide/reveal ownership check (Review
--     MEDIUM). TRUE iff the resource of that type exists AND its patient_id = p_patient_id. Per
--     resource_type → its source table. plpgsql DEFINER (reads the clinical tables under the definer role).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.resource_belongs_to_patient(
  p_resource_type text,
  p_resource_id   uuid,
  p_patient_id    uuid
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN CASE p_resource_type
    WHEN 'encounter'          THEN EXISTS (SELECT 1 FROM public.encounters          x WHERE x.id = p_resource_id AND x.patient_id = p_patient_id)
    WHEN 'observation'        THEN EXISTS (SELECT 1 FROM public.observations        x WHERE x.id = p_resource_id AND x.patient_id = p_patient_id)
    WHEN 'diagnostic_report'  THEN EXISTS (SELECT 1 FROM public.diagnostic_reports  x WHERE x.id = p_resource_id AND x.patient_id = p_patient_id)
    WHEN 'medication_request' THEN EXISTS (SELECT 1 FROM public.medication_requests x WHERE x.id = p_resource_id AND x.patient_id = p_patient_id)
    WHEN 'allergy'            THEN EXISTS (SELECT 1 FROM public.allergy_intolerances x WHERE x.id = p_resource_id AND x.patient_id = p_patient_id)
    WHEN 'condition'          THEN EXISTS (SELECT 1 FROM public.conditions          x WHERE x.id = p_resource_id AND x.patient_id = p_patient_id)
    WHEN 'attachment'         THEN EXISTS (SELECT 1 FROM public.attachments         x WHERE x.id = p_resource_id AND x.patient_id = p_patient_id)
    ELSE false
  END;
END;
$$;

REVOKE ALL ON FUNCTION authz.resource_belongs_to_patient(text, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.resource_belongs_to_patient(text, uuid, uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (6) authz.has_patient_access CREATE OR REPLACE — re-emit the …0038 body PLUS branch (2b) (Open posture),
--     inserted AFTER explicit-consent(1) + active-encounter(2), BEFORE break-glass(3). Branch 2b clones
--     branch 2's treating-provider shape + the Open flag via authz.has_open_posture_access — posture widens
--     WHAT (in the projection), not WHO. It never overrides vault (vault is enforced row-level in the
--     projections/mint via is_provider_hidden) and never widens a per-item 'hidden' row. plpgsql DEFINER
--     search_path='' (NEVER LANGUAGE sql); initPlan wraps + the REVOKE/GRANT footer preserved.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.has_patient_access(
  p_patient_id uuid,
  p_category   text DEFAULT NULL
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
  IF v_uid IS NULL THEN
    RETURN false;
  END IF;

  -- (0) The patient themselves.
  IF (SELECT authz.is_patient_self(p_patient_id)) THEN
    RETURN true;
  END IF;

  -- (1) Explicit consents grant: target = this provider OR a facility they're a member of;
  --     scope whole/category; must be active + unexpired.
  IF EXISTS (
    SELECT 1 FROM public.consents c
    WHERE c.patient_id = p_patient_id
      AND c.status = 'active'
      AND (c.expires_at IS NULL OR c.expires_at > now())
      AND (c.scope = 'whole' OR c.category = p_category)
      AND (
        (c.grantee_type = 'provider' AND c.grantee_user_id = v_uid)
        OR (c.grantee_type = 'facility' AND (SELECT authz.has_facility_access(c.grantee_facility_id)))
      )
  ) THEN
    RETURN true;
  END IF;

  -- (2) Active-encounter treatment grant (…0038, D2-06) — facility-team-scoped: the caller must be an
  --     ACTIVE member of the SAME facility as an in-progress encounter for this patient. This is the
  --     Private posture's behaviour (the projection then facility-scopes non-consented categories).
  IF EXISTS (
    SELECT 1 FROM public.encounters e
    WHERE e.patient_id = p_patient_id
      AND e.status = 'in-progress'
      AND (SELECT authz.has_facility_access(e.organization_id))
  ) THEN
    RETURN true;
  END IF;

  -- (2b) OPEN posture (NEW — this migration, D4-13): the patient opted their whole record open to TREATING
  --      providers only. authz.has_open_posture_access clones branch (2)'s treating shape + the Open flag,
  --      so posture widens WHAT a treating provider sees (whole record — enforced in the projection), NOT
  --      WHO counts as treating (a non-treating app provider has no in-progress encounter at their facility
  --      → this is false, exactly like branch 2). Ordered AFTER branch 2, BEFORE break-glass (consensus #3).
  IF (SELECT authz.has_open_posture_access(p_patient_id)) THEN
    RETURN true;
  END IF;

  -- (3) Live break-glass grant (D2-14): short, time-boxed, already HIGH-audited at creation.
  IF EXISTS (
    SELECT 1 FROM public.break_glass_grants b
    WHERE b.patient_id = p_patient_id
      AND b.actor_user_id = v_uid
      AND b.expires_at > now()
  ) THEN
    RETURN true;
  END IF;

  -- (4) Proxy/guardian relationship (modeled now; UI later, D2-13).
  IF EXISTS (
    SELECT 1 FROM public.patient_relationships r
    WHERE r.patient_id = p_patient_id
      AND r.proxy_user_id = v_uid
      AND r.status = 'active'
  ) THEN
    RETURN true;
  END IF;

  RETURN false;
END;
$$;

REVOKE ALL ON FUNCTION authz.has_patient_access(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.has_patient_access(uuid, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (7) public.api_set_record_sharing_posture(p_posture, p_stepup_password) — the STEP-UP-gated posture
--     change (Review MEDIUM). Owner-resolved; the server ALWAYS bcrypt-verifies the account password
--     against auth.users (the api_verify_password pattern) BEFORE applying — a wrong/absent proof RAISEs
--     step_up_required and changes NOTHING (DF-49: bind the proof to the mutation). Audited by patients_audit.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_set_record_sharing_posture(
  p_posture         text,
  p_stepup_password text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_pwd_hash   text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_posture IS NULL OR p_posture NOT IN ('private', 'open') THEN
    RAISE EXCEPTION 'invalid_posture' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the caller's OWN patient row (a patient can only ever set their own posture).
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  -- STEP-UP: re-prove the account password server-side (bcrypt-vs-auth.users, the api_verify_password
  -- pattern …0016/…0056). A global PHI-sharing change is a sensitive action; the server never trusts a
  -- client-only gate. A wrong / absent / no-password-credential (OAuth-only) proof → step_up_required.
  IF p_stepup_password IS NULL OR p_stepup_password = '' THEN
    RAISE EXCEPTION 'step_up_required' USING ERRCODE = 'P0001';
  END IF;
  SELECT encrypted_password INTO v_pwd_hash FROM auth.users WHERE id = v_uid;
  IF v_pwd_hash IS NULL OR v_pwd_hash = ''
     OR v_pwd_hash <> extensions.crypt(p_stepup_password, v_pwd_hash) THEN
    RAISE EXCEPTION 'step_up_required' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.patients
    SET record_sharing_posture = p_posture,
        updated_at = now()
    WHERE id = v_patient_id;
  -- The patients_audit AFTER trigger records the posture change (+ the actor) automatically (T-04-35).
END;
$$;

REVOKE ALL ON FUNCTION public.api_set_record_sharing_posture(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_set_record_sharing_posture(text, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (8) public.api_hide_record_from_providers / api_reveal_record_to_providers — owner-resolved DEFINER,
--     ON CONFLICT DO UPDATE idempotent (the api_add_to_vault shape). Each VALIDATES the resource exists AND
--     belongs to the caller (Review MEDIUM → not_found) via authz.resource_belongs_to_patient. NO step-up
--     (per-item curation is lower-stakes than the global posture switch; the patient can freely hide/reveal
--     their own items — mirrors api_add/remove_from_vault which is grant-gated, not password-gated).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_hide_record_from_providers(
  p_resource_type text,
  p_resource_id   uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_share_id   uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  -- The resource MUST exist AND belong to the caller (Review MEDIUM). A non-existent / another patient's
  -- id → not_found (0-leak — the caller never learns whether another patient's row exists).
  IF NOT (SELECT authz.resource_belongs_to_patient(p_resource_type, p_resource_id, v_patient_id)) THEN
    RAISE EXCEPTION 'not_found' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.record_shares (patient_id, resource_type, resource_id, share_state)
  VALUES (v_patient_id, p_resource_type, p_resource_id, 'hidden')
  ON CONFLICT (patient_id, resource_type, resource_id) DO UPDATE
    SET share_state = 'hidden', updated_at = now()
  RETURNING id INTO v_share_id;

  RETURN v_share_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_hide_record_from_providers(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_hide_record_from_providers(text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_reveal_record_to_providers(
  p_resource_type text,
  p_resource_id   uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_share_id   uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.resource_belongs_to_patient(p_resource_type, p_resource_id, v_patient_id)) THEN
    RAISE EXCEPTION 'not_found' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.record_shares (patient_id, resource_type, resource_id, share_state)
  VALUES (v_patient_id, p_resource_type, p_resource_id, 'revealed')
  ON CONFLICT (patient_id, resource_type, resource_id) DO UPDATE
    SET share_state = 'revealed', updated_at = now()
  RETURNING id INTO v_share_id;

  RETURN v_share_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_reveal_record_to_providers(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_reveal_record_to_providers(text, uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (9) public.api_get_clinician_summary CREATE OR REPLACE — the …0059 body + the posture widening + the
--     record_shares exclusion. TWO changes vs …0059:
--       • v_open := has_open_posture_access(patient) → OR'd into every category widen (Open shows the whole
--         cross-facility record to a treating provider; Private keeps the active-facility scoping);
--       • every source's `NOT is_vault_blocked(...)` becomes `NOT is_provider_hidden(...)` (per-item hidden
--         deny-wins + vaulted-unless-revealed). The audited-read bracket + gates are otherwise verbatim.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_clinician_summary(
  p_patient_id     uuid,
  p_correlation_id uuid DEFAULT NULL,
  p_purpose        text DEFAULT 'treatment'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid                    uuid;
  v_active_facility        uuid;
  v_open                   boolean;
  v_consent_whole          boolean;
  v_consent_encounters     boolean;
  v_consent_prescriptions  boolean;
  v_consent_labs           boolean;
  v_skip_audit             boolean := false;
  v_summary                jsonb;
  v_timeline               jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Active-provider gate (…0059): a SUSPENDED provider keeps their facility_membership, so has_patient_access
  -- branch-2 alone would let them log a READ + open the summary. is_active is the gate.
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Whole-record entry gate (posture-aware via has_patient_access branch 2b): whole-scope consent, the
  -- active-encounter treatment grant, the Open-posture treating branch, break-glass, or proxy. A
  -- category-only consent does NOT open the summary on its own.
  IF NOT (SELECT authz.has_patient_access(p_patient_id, NULL)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Correlation dedup (Review MEDIUM / D4-10): if THIS open's correlated READ already exists, do NOT write a
  -- second READ row.
  IF p_correlation_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM authz.audit_log al
    WHERE al.action = 'READ'
      AND al.table_name = 'patients'
      AND al.row_pk = p_patient_id
      AND al.new_data ->> 'correlation_id' = p_correlation_id::text
  ) THEN
    v_skip_audit := true;
  END IF;

  -- AUDIT-02: log the cross-actor READ BEFORE the bypass flag is set (regardless of posture). One open = one READ.
  IF NOT v_skip_audit THEN
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (
      v_uid,
      (SELECT authz.current_role_at(NULL)),
      'patients',
      p_patient_id,
      'READ',
      jsonb_build_object(
        'op',             'clinician_summary',
        'purpose',        p_purpose,
        'correlation_id', COALESCE(p_correlation_id, gen_random_uuid())::text
      )
    );
  END IF;

  -- Resolve the caller's ACTIVE FACILITY for the Private facility-scoping (the in-progress encounter's org,
  -- else their primary membership — …0058/…0059 idiom).
  SELECT e.organization_id INTO v_active_facility
  FROM public.encounters e
  WHERE e.patient_id = p_patient_id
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

  -- Open posture (D4-13): a treating provider under Open sees the WHOLE cross-facility record → widen every
  -- category. Private keeps the per-category consent / active-facility scoping below.
  v_open := (SELECT authz.has_open_posture_access(p_patient_id));

  -- Per-category explicit consent (Private → a NON-consented category is facility-scoped below; Open widens all).
  v_consent_whole         := (SELECT authz.has_category_consent(p_patient_id, NULL));
  v_consent_encounters    := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(p_patient_id, 'encounters'));
  v_consent_prescriptions := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(p_patient_id, 'prescriptions'));
  v_consent_labs          := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(p_patient_id, 'labs'));

  -- Transaction-local bypass — enables the self-or-bypass RLS for the projection SELECTs only (a hidden /
  -- vaulted row is STILL excluded by the is_provider_hidden predicate ANDed after the bypass group).
  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  -- ── The SAFETY SUMMARY (4 groups). Allergies feed the D4-26 prescribe check. ──────────────────────────
  SELECT jsonb_build_object(
    'allergies', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'id',                  a.id,
               'code_system',         a.code_system,
               'code_code',           a.code_code,
               'code_display',        a.code_display,
               'clinical_status',     a.clinical_status,
               'verification_status', a.verification_status,
               'asserter',            a.asserter,
               'recorded_date',       a.recorded_date
             ) ORDER BY a.recorded_date DESC), '[]'::jsonb)
      FROM public.allergy_intolerances a
      WHERE a.patient_id = p_patient_id
        AND NOT authz.is_provider_hidden('allergy', a.id, p_patient_id)
        AND (
          v_consent_whole
          OR v_open
          OR a.asserter = 'patient'
          OR (SELECT e.organization_id FROM public.encounters e WHERE e.id = a.source_encounter_id) = v_active_facility
        )
    ),
    'active_problems', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'id',                  c.id,
               'code_system',         c.code_system,
               'code_code',           c.code_code,
               'code_display',        c.code_display,
               'clinical_status',     c.clinical_status,
               'verification_status', c.verification_status,
               'asserter',            c.asserter,
               'recorded_date',       c.recorded_date
             ) ORDER BY c.recorded_date DESC), '[]'::jsonb)
      FROM public.conditions c
      WHERE c.patient_id = p_patient_id
        AND c.clinical_status IN ('active', 'recurrence', 'relapse')
        AND NOT authz.is_provider_hidden('condition', c.id, p_patient_id)
        AND (
          v_consent_encounters
          OR c.asserter = 'patient'
          OR (SELECT e.organization_id FROM public.encounters e WHERE e.id = c.source_encounter_id) = v_active_facility
        )
    ),
    'current_medications', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'id',                      m.id,
               'medication_code_system',  m.medication_code_system,
               'medication_code_code',    m.medication_code_code,
               'medication_code_display', m.medication_code_display,
               'status',                  m.status,
               'authored_on',             m.authored_on
             ) ORDER BY m.authored_on DESC), '[]'::jsonb)
      FROM public.medication_requests m
      WHERE m.patient_id = p_patient_id
        AND m.status = 'active'
        AND NOT authz.is_provider_hidden('medication_request', m.id, p_patient_id)
        AND (v_consent_prescriptions OR m.organization_id = v_active_facility)
    ),
    'recent_results', (
      SELECT COALESCE(jsonb_agg(item ORDER BY occurred_at DESC NULLS LAST), '[]'::jsonb)
      FROM (
        SELECT o.effective_time AS occurred_at,
               jsonb_build_object(
                 'kind',           'observation',
                 'id',             o.id,
                 'code_display',   o.code_display,
                 'value_type',     o.value_type,
                 'value_quantity', o.value_quantity,
                 'value_unit',     o.value_unit,
                 'value_string',   o.value_string,
                 'status',         o.status,
                 'effective_time', o.effective_time
               ) AS item
        FROM public.observations o
        WHERE o.patient_id = p_patient_id
          AND NOT authz.is_provider_hidden('observation', o.id, p_patient_id)
          AND (v_consent_labs OR o.organization_id = v_active_facility)
        UNION ALL
        SELECT COALESCE(d.effective_time, d.issued_at),
               jsonb_build_object(
                 'kind',           'diagnostic_report',
                 'id',             d.id,
                 'code_display',   d.code_display,
                 'status',         d.status,
                 'effective_time', COALESCE(d.effective_time, d.issued_at)
               )
        FROM public.diagnostic_reports d
        WHERE d.patient_id = p_patient_id
          AND NOT authz.is_provider_hidden('diagnostic_report', d.id, p_patient_id)
          AND (v_consent_labs OR d.organization_id = v_active_facility)
        ORDER BY occurred_at DESC NULLS LAST
        LIMIT 8
      ) recent
    )
  )
  INTO v_summary;

  -- ── The denser cross-facility TIMELINE feed — facility-scoped/posture-widened + per-item excluded. ────
  SELECT COALESCE(jsonb_agg(item ORDER BY occurred_at DESC NULLS LAST), '[]'::jsonb)
  INTO v_timeline
  FROM (
    SELECT e.period_start AS occurred_at,
           jsonb_build_object(
             'entry_type',  'encounter',
             'resource_id', e.id,
             'occurred_at', e.period_start,
             'title',       COALESCE(NULLIF(e.diagnosis_display, ''), e.class_code, 'Visit'),
             'facility_id', e.organization_id,
             'status',      e.status
           ) AS item
    FROM public.encounters e
    WHERE e.patient_id = p_patient_id
      AND NOT authz.is_provider_hidden('encounter', e.id, p_patient_id)
      AND (v_consent_encounters OR e.organization_id = v_active_facility)

    UNION ALL
    SELECT COALESCE(d.effective_time, d.issued_at),
           jsonb_build_object(
             'entry_type',  'diagnostic_report',
             'resource_id', d.id,
             'occurred_at', COALESCE(d.effective_time, d.issued_at),
             'title',       COALESCE(NULLIF(d.code_display, ''), 'Report'),
             'facility_id', d.organization_id,
             'status',      d.status
           )
    FROM public.diagnostic_reports d
    WHERE d.patient_id = p_patient_id
      AND NOT authz.is_provider_hidden('diagnostic_report', d.id, p_patient_id)
      AND (v_consent_labs OR d.organization_id = v_active_facility)

    UNION ALL
    SELECT m.authored_on,
           jsonb_build_object(
             'entry_type',  'medication_request',
             'resource_id', m.id,
             'occurred_at', m.authored_on,
             'title',       COALESCE(NULLIF(m.medication_code_display, ''), 'Prescription'),
             'facility_id', m.organization_id,
             'status',      m.status
           )
    FROM public.medication_requests m
    WHERE m.patient_id = p_patient_id
      AND NOT authz.is_provider_hidden('medication_request', m.id, p_patient_id)
      AND (v_consent_prescriptions OR m.organization_id = v_active_facility)

    UNION ALL
    SELECT o.effective_time,
           jsonb_build_object(
             'entry_type',  'observation',
             'resource_id', o.id,
             'occurred_at', o.effective_time,
             'title',       COALESCE(NULLIF(o.code_display, ''), 'Observation'),
             'facility_id', o.organization_id,
             'status',      o.status
           )
    FROM public.observations o
    WHERE o.patient_id = p_patient_id
      AND NOT authz.is_provider_hidden('observation', o.id, p_patient_id)
      AND (v_consent_labs OR o.organization_id = v_active_facility)

    ORDER BY occurred_at DESC NULLS LAST
    LIMIT 50
  ) feed;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  -- `access.posture` now reflects the real per-patient posture; `open_widened` tells the client the whole
  -- record is shown because of Open + treatment (so it can label the state honestly, no PHI leaked).
  RETURN jsonb_build_object(
    'summary',  v_summary,
    'timeline', v_timeline,
    'access',   jsonb_build_object(
      'posture',                (SELECT p.record_sharing_posture FROM public.patients p WHERE p.id = p_patient_id),
      'open_widened',           v_open,
      'active_facility',        v_active_facility,
      'consent_whole',          v_consent_whole,
      'consent_encounters',     v_consent_encounters,
      'consent_prescriptions',  v_consent_prescriptions,
      'consent_labs',           v_consent_labs
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_clinician_summary(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_clinician_summary(uuid, uuid, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (10) public.api_get_clinician_worklist CREATE OR REPLACE — the …0064 body with every
--      `NOT is_vault_blocked('encounter', e.id, e.patient_id)` swapped for
--      `NOT is_provider_hidden('encounter', e.id, e.patient_id)` (per-item hidden + vaulted-unless-revealed).
--      A patient-hidden encounter (and its orders/draft) drops from the worklist too — fix-everywhere.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_clinician_worklist(
  p_organization_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid              uuid;
  v_acting_facility  uuid;
  v_acting_name      text;
  v_membership_count int;
  v_today            jsonb;
  v_orders           jsonb;
  v_drafts           jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_organization_id IS NOT NULL AND (SELECT authz.has_facility_access(p_organization_id)) THEN
    v_acting_facility := p_organization_id;
  ELSE
    SELECT fm.facility_id INTO v_acting_facility
    FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
    ORDER BY fm.facility_id NULLS LAST
    LIMIT 1;
  END IF;

  SELECT count(*) INTO v_membership_count
  FROM public.facility_memberships fm WHERE fm.user_id = v_uid;

  IF v_acting_facility IS NOT NULL THEN
    SELECT f.name INTO v_acting_name FROM public.facilities f WHERE f.id = v_acting_facility;
  END IF;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'patients',
    NULL,
    'READ',
    jsonb_build_object(
      'op',       'clinician_worklist',
      'purpose',  'administrative',
      'facility', v_acting_facility
    )
  );

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  -- (a) Today's patients — DISTINCT patient from the clinician's OWN encounters in the server-tz day.
  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'id',          tp.id,
             'app_id',      tp.app_id,
             'given_name',  tp.given_name,
             'family_name', tp.family_name,
             'gender',      tp.gender,
             'birth_date',  tp.birth_date,
             'last_seen',   tp.last_seen
           ) ORDER BY tp.last_seen DESC NULLS LAST), '[]'::jsonb)
  INTO v_today
  FROM (
    SELECT DISTINCT ON (e.patient_id)
           e.patient_id      AS id,
           pt.app_id         AS app_id,
           pt.given_name     AS given_name,
           pt.family_name    AS family_name,
           pt.gender         AS gender,
           pt.birth_date     AS birth_date,
           e.period_start    AS last_seen
    FROM public.encounters e
    JOIN public.patients pt ON pt.id = e.patient_id
    WHERE e.recorded_by = v_uid
      AND e.period_start >= date_trunc('day', now())
      AND e.period_start <  date_trunc('day', now()) + interval '1 day'
      AND (v_acting_facility IS NULL OR e.organization_id = v_acting_facility)
      AND NOT authz.is_provider_hidden('encounter', e.id, e.patient_id)
    ORDER BY e.patient_id, e.period_start DESC NULLS LAST
  ) tp;

  -- (b) My open orders — service_requests on the clinician's OWN encounters, still open.
  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'id',                  o.id,
             'encounter_id',        o.encounter_id,
             'patient_id',          o.patient_id,
             'patient_given_name',  o.patient_given_name,
             'patient_family_name', o.patient_family_name,
             'patient_app_id',      o.patient_app_id,
             'code_display',        o.code_display,
             'priority',            o.priority,
             'status',              o.status,
             'fulfillment_actor',   o.fulfillment_actor,
             'authored_on',         o.authored_on
           ) ORDER BY o.authored_on DESC NULLS LAST), '[]'::jsonb)
  INTO v_orders
  FROM (
    SELECT sr.id,
           sr.encounter_id,
           sr.patient_id,
           pt.given_name  AS patient_given_name,
           pt.family_name AS patient_family_name,
           pt.app_id      AS patient_app_id,
           sr.code_display,
           sr.priority,
           sr.status,
           sr.fulfillment_actor,
           sr.authored_on
    FROM public.service_requests sr
    JOIN public.encounters e  ON e.id  = sr.encounter_id
    JOIN public.patients   pt ON pt.id = sr.patient_id
    WHERE e.recorded_by = v_uid
      AND sr.status IN ('active', 'draft', 'on-hold')
      AND (v_acting_facility IS NULL OR e.organization_id = v_acting_facility)
      AND NOT authz.is_provider_hidden('encounter', e.id, e.patient_id)
    ORDER BY sr.authored_on DESC NULLS LAST
    LIMIT 100
  ) o;

  -- (c) Draft encounters — the clinician's OWN in-progress encounters (resume targets).
  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'id',                  d.id,
             'patient_id',          d.patient_id,
             'patient_given_name',  d.patient_given_name,
             'patient_family_name', d.patient_family_name,
             'patient_app_id',      d.patient_app_id,
             'organization_id',     d.organization_id,
             'class_code',          d.class_code,
             'class_display',       d.class_display,
             'period_start',        d.period_start,
             'status',              d.status
           ) ORDER BY d.period_start DESC NULLS LAST), '[]'::jsonb)
  INTO v_drafts
  FROM (
    SELECT e.id,
           e.patient_id,
           pt.given_name  AS patient_given_name,
           pt.family_name AS patient_family_name,
           pt.app_id      AS patient_app_id,
           e.organization_id,
           e.class_code,
           e.class_display,
           e.period_start,
           e.status
    FROM public.encounters e
    JOIN public.patients pt ON pt.id = e.patient_id
    WHERE e.recorded_by = v_uid
      AND e.status = 'in-progress'
      AND (v_acting_facility IS NULL OR e.organization_id = v_acting_facility)
      AND NOT authz.is_provider_hidden('encounter', e.id, e.patient_id)
    ORDER BY e.period_start DESC NULLS LAST
    LIMIT 100
  ) d;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN jsonb_build_object(
    'acting_facility',      v_acting_facility,
    'acting_facility_name', v_acting_name,
    'membership_count',     COALESCE(v_membership_count, 0),
    'today_patients',       v_today,
    'open_orders',          v_orders,
    'draft_encounters',     v_drafts,
    'counts', jsonb_build_object(
      'today_patients',   jsonb_array_length(v_today),
      'open_orders',      jsonb_array_length(v_orders),
      'draft_encounters', jsonb_array_length(v_drafts)
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_clinician_worklist(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_clinician_worklist(uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (11) public.api_get_report_signed_url CREATE OR REPLACE — ADD the cross-actor (provider) path; the mint
--      IS the file access decision (consensus HIGH #4 / T-04-51). The patient-self path is UNCHANGED (the
--      owner reaches their own file, no exclusion). For a caller who does NOT own the attachment (a
--      provider, OR a patient who is also a provider viewing someone else's file), resolve the attachment's
--      patient, gate is_active + has_patient_access(patient,'labs') (posture-aware via branch 2b), apply
--      authz.is_provider_hidden (hidden / vaulted-unless-revealed → not_authorized), AUDIT the mint (cross-
--      actor PHI access), then return the path. A missing/other attachment → not_authorized (0-leak).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_report_signed_url(p_attachment_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_self_patient uuid;
  v_att_patient  uuid;
  v_path         text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- ── SELF path (UNCHANGED, …0053): the owner reaches their OWN attachment's path directly. ────────────
  SELECT p.id INTO v_self_patient FROM public.patients p WHERE p.user_id = v_uid;
  IF v_self_patient IS NOT NULL THEN
    SELECT a.storage_path INTO v_path
    FROM public.attachments a
    WHERE a.id = p_attachment_id
      AND a.patient_id = v_self_patient;
    IF v_path IS NOT NULL THEN
      RETURN v_path;   -- the owner's own file — no cross-actor exclusion applies (self read).
    END IF;
    -- Not the caller's own attachment → fall through to the cross-actor path (a provider who is ALSO a
    -- patient viewing SOMEONE ELSE's file is handled correctly there).
  END IF;

  -- ── CROSS-ACTOR (provider) path (NEW — the mint IS the access decision). ─────────────────────────────
  SELECT a.patient_id INTO v_att_patient
  FROM public.attachments a
  WHERE a.id = p_attachment_id;
  IF v_att_patient IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';   -- 0-leak: no such attachment / not reachable.
  END IF;

  -- Active-provider gate (a suspended provider keeps their membership → gate on is_active first, …0059 parity).
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Consent/treatment/posture gate (the SAME predicate the storage.objects policies use). A non-consented,
  -- non-treating provider is refused here.
  IF NOT (SELECT authz.has_patient_access(v_att_patient, 'labs')) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- The exclusion — the mint is the decision (T-04-51): a record_shares 'hidden' attachment, OR a vaulted
  -- attachment with no 'revealed' lift, is refused even to an otherwise-authorized treating provider. This
  -- closes the FILE-02 gap: a since-vaulted / patient-hidden file cannot have its bytes fetched by a grant.
  IF (SELECT authz.is_provider_hidden('attachment', p_attachment_id, v_att_patient)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- AUDIT-02: the cross-actor mint is a PHI access → log ONE 'READ' row BEFORE returning the path.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'attachments',
    p_attachment_id,
    'READ',
    jsonb_build_object('op', 'report_signed_url_mint', 'patient_id', v_att_patient)
  );

  SELECT a.storage_path INTO v_path
  FROM public.attachments a
  WHERE a.id = p_attachment_id;

  RETURN v_path;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_report_signed_url(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_report_signed_url(uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (12) Cross-actor patient-photo VIEW (DF-41 seam / DF-54, completing D4-09 set+view). A grant-gated,
--      PHOTO-FOLDER-SCOPED storage.objects SELECT policy: a treating/consented provider may read the patient
--      PHOTO object (path <pid>/photo/<uuid>.<ext> → foldername()[2] = 'photo') gated on has_patient_access
--      (so it respects consent + the Open posture, branch 2b) + is_active. The GENERAL report read policy
--      (p_reports_object_select, patient-self only) is NOT widened — this is scoped to the photo path only.
--      A non-granted provider fails has_patient_access → the object stays unreadable (never a fake image).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DROP POLICY IF EXISTS p_reports_object_select_photo ON storage.objects;
CREATE POLICY p_reports_object_select_photo ON storage.objects
  FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'reports'
    AND (storage.foldername(name))[2] = 'photo'
    AND (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_patient_access(((storage.foldername(name))[1])::uuid, 'labs'))
  );
