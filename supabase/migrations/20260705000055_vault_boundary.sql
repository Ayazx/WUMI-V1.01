-- Migration 055 (Phase 3, Plan 03-10) — Vault SERVER-SIDE ENFORCEMENT (AUTH-12 / DF-09 / DF-33).
--
-- The ONLY new security boundary in Phase 3: a vault-flagged clinical row is DENIED at the
-- database (RLS) in EVERY read path (timeline / trends / reports / medical-info) UNLESS a live,
-- server-verified expiring grant exists — even for the OWNER. After api_vault_unlock mints a
-- short grant the row appears for the window; on the grant's expiry it re-locks (no explicit
-- revoke). "A router overlay is not a data boundary" (D3-09) — the deny lives in RLS, not the UI.
--
-- This file delivers, in ONE atomic migration:
--   • public.vault_items   — WHAT is vaulted (patient_id, resource_type, resource_id) + self RLS + audit.
--   • public.vault_grants  — the short-lived unlock grant (break_glass_grants shape) + patient-read RLS
--                            + audit. NO client write policy — grants are minted ONLY by api_vault_unlock.
--   • public.vault_pin     — the server-side bcrypt PIN credential (REVOKE'd from clients; write-only via
--                            the RPCs, exactly like authz.security_events).
--   • authz.has_live_vault_grant(uuid)                 — is there an unexpired grant for this patient?
--   • authz.is_vault_blocked(text, uuid, uuid)         — the ONE shared deny helper (fix-everywhere,
--                            ENGINEERING §2.8): the row is vaulted AND there is NO live grant. Appended
--                            IDENTICALLY to ALL 7 vaultable tables' SELECT policies below.
--   • public.api_vault_unlock(text)                    — mint a short grant + record the step-up event.
--   • public.api_add_to_vault / api_remove_from_vault  — curation, each RE-VERIFIES a live grant before
--                            mutating vault_items (D3-11 — every add/remove is itself step-up-gated).
--   • public.api_set_vault_pin(text) / api_verify_vault_pin(text) — bcrypt set/verify with an attempt
--                            counter + lockout; NEVER verified client-side, NEVER stored plaintext.
--   • the 7-table SELECT-policy ALTER (encounters, diagnostic_reports, observations,
--     medication_requests, allergy_intolerances, conditions, attachments) appending the vault-deny.
--   • the api_get_my_timeline (…0048) masked-placeholder seam (vaulted rows surface as a masked
--     'Protected record' placeholder — content excluded, never silently dropped, D3-07).
--
-- ── The fix-everywhere chokepoint (ENGINEERING §2 principle 8 — HARD RULE; RESEARCH.md Pitfall 3) ──────────
-- The 7 vaultable clinical tables each keep their EXISTING self-or-bypass SELECT predicate; this file
-- ONLY appends `AND NOT authz.is_vault_blocked('<type>', <table>.id, patient_id)` to each. ONE shared
-- helper, referenced identically everywhere → a partial rollout (some tables gated, others not) is a
-- Vault privacy leak, so a per-table pgTAP assertion proves the deny on EACH of the 7 tables.
--
-- ── The bypass interaction (why the deny holds even for a cross-actor audited read) ──────────────────
-- The vault-deny is ANDed at the TOP level of each USING clause, AFTER the `(is_patient_self OR bypass)`
-- group. So even when api_get_patient_record (…0027) / api_get_my_* (…0048/…0051) set the txn-local
-- wumi.bypass_audit_lock flag, a vaulted row with no live grant is STILL denied (`… AND NOT
-- is_vault_blocked(...)`). This is the D3-09 requirement — the deny holds even for the owner and even
-- for an otherwise-authorized cross-actor read; only a live vault_grant lifts it. vault_boundary_test
-- asserts this on every table.
--
-- ── No RLS recursion (Pitfall 4 / ENGINEERING "What NOT to Use") ───────────────────────────────────────────
-- Every helper/RPC here is `LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''`, fully-qualified —
-- NEVER `LANGUAGE sql` on the RLS-touching is_vault_blocked / has_live_vault_grant (a SQL DEFINER
-- function is INLINED by the planner, stripping the DEFINER context and re-triggering RLS recursion).
-- Every existing initPlan wrapping ((SELECT auth.uid()) / (SELECT current_setting(...))) is preserved so
-- the cloud advisor stays clean (…0047 parity); the attachments SELECT GUC (bare in …0053) is
-- initPlan-wrapped here at the same time (advisor parity — a semantics-preserving improvement).
--
-- ── Chosen parameters (documented per the plan's output spec) ────────────────────────────────────────
--   • Grant window   = 5 minutes  (D3-09 "short window"; the whole Vault opens for one step-up then re-locks).
--   • PIN lockout    = 5 failed attempts → locked_until = now() + 15 minutes cooldown; a success resets the counter.
--
-- Depends on: migration 013 (authz.security_events / record_security_event + the event_type CHECK this
-- file extends), migration 017 (extensions pgcrypto — crypt/gen_salt('bf') — schema `extensions`),
-- migration 018 (authz.audit_row — the audit trigger), migration 020 (public.patients FK target),
-- migration 024 (public.break_glass_grants — the expiring-grant SHAPE copied for vault_grants),
-- migration 025 (authz.is_active / is_patient_self — the self-or-bypass predicate the 7 ALTERs preserve),
-- migrations 030/032/033/034 + 047 (the clinical tables' hardened self-or-bypass SELECT policies),
-- migration 048 (api_get_my_timeline — the masked-placeholder seam), migration 049
-- (allergy_intolerances / conditions), migration 053 (attachments). Portable standard SQL (D-02):
-- idempotent (IF NOT EXISTS / CREATE OR REPLACE / DROP POLICY IF EXISTS / constraint-guarded ALTER);
-- no secrets; NO clinical/dev data (the vaulted dev rows + seeded PIN live ONLY in seed.sql).

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.vault_items — WHAT is vaulted (membership). Self-scoped RLS + audit trigger (clinical-table
--     template). NO client write policy: curation goes through the step-up-gated api_add/remove_to_vault
--     DEFINER RPCs (D3-11) so a bare client INSERT can never vault/unvault without a live grant.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.vault_items (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id     uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  resource_type  text NOT NULL,   -- 'encounter'|'diagnostic_report'|'observation'|'medication_request'|'allergy'|'condition'|'attachment'
  resource_id    uuid NOT NULL,
  added_at       timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT vault_items_unique_resource UNIQUE (patient_id, resource_type, resource_id)
);

-- is_vault_blocked() probes by (resource_type, resource_id); index that lookup so the per-row RLS
-- predicate is an index scan, not a seq scan of every vaulted row.
CREATE INDEX IF NOT EXISTS idx_vault_items_resource
  ON public.vault_items (resource_type, resource_id);
CREATE INDEX IF NOT EXISTS idx_vault_items_patient_id
  ON public.vault_items (patient_id);

ALTER TABLE public.vault_items ENABLE ROW LEVEL SECURITY;

-- SELECT: the patient sees their OWN vault membership (so the curated-list UI can render it behind a
-- live grant). initPlan-wrapped for advisor parity (…0047).
DROP POLICY IF EXISTS p_vault_items_select ON public.vault_items;
CREATE POLICY p_vault_items_select ON public.vault_items
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.is_patient_self(patient_id))
  );

-- NO client INSERT/UPDATE/DELETE policy — vault_items is mutated ONLY by api_add_to_vault /
-- api_remove_from_vault (DEFINER), which re-verify a live grant first (D3-11 step-up-gated curation).
GRANT SELECT ON public.vault_items TO authenticated;

DROP TRIGGER IF EXISTS vault_items_audit ON public.vault_items;
CREATE TRIGGER vault_items_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.vault_items
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.vault_grants — the short-lived unlock grant (COPY break_glass_grants, …0024 lines 117–152).
--     Minted ONLY by api_vault_unlock (DEFINER). Patient-read RLS (own rows) + audit trigger. NO client
--     write policy → a client can never forge a grant. Re-locks on expiry (no explicit revoke).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.vault_grants (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id  uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  granted_at  timestamptz NOT NULL DEFAULT now(),
  expires_at  timestamptz NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_vault_grants_patient_expiry
  ON public.vault_grants (patient_id, expires_at);

ALTER TABLE public.vault_grants ENABLE ROW LEVEL SECURITY;

-- SELECT: the patient can see their own live/expired grants (Vault-status UI). Mirrors
-- p_break_glass_select_patient (…0024). initPlan-wrapped.
DROP POLICY IF EXISTS p_vault_grants_select_patient ON public.vault_grants;
CREATE POLICY p_vault_grants_select_patient ON public.vault_grants
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND EXISTS (
      SELECT 1 FROM public.patients p
      WHERE p.id = vault_grants.patient_id
        AND p.user_id = (SELECT auth.uid())
    )
  );

-- NO client INSERT/UPDATE/DELETE policy — grants are minted ONLY by api_vault_unlock (DEFINER).
GRANT SELECT ON public.vault_grants TO authenticated;

DROP TRIGGER IF EXISTS vault_grants_audit ON public.vault_grants;
CREATE TRIGGER vault_grants_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.vault_grants
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.vault_pin — the server-side bcrypt PIN credential (DF-33). REVOKE'd from every client role
--     (like authz.security_events) — written/read ONLY inside the DEFINER RPCs. The client keeps only a
--     "PIN set?" boolean in flutter_secure_storage (Plan 11), never the hash.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- id uuid PK (+ user_id UNIQUE) — NOT a bare user_id PK — because the shared authz.audit_row()
-- trigger (…0018) records row_pk = COALESCE(NEW.id, OLD.id), i.e. it assumes every audited table
-- has an `id` column (every other PHI table does). Keeping the universal `id`-PK shape lets vault_pin
-- carry the same audit trigger as every other public table without special-casing the shared trigger.
-- The RPCs still key on user_id (one PIN row per user — the UNIQUE constraint enforces it + backs the
-- ON CONFLICT upsert).
CREATE TABLE IF NOT EXISTS public.vault_pin (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id        uuid NOT NULL UNIQUE REFERENCES auth.users(id) ON DELETE CASCADE,
  pin_hash       text NOT NULL,               -- extensions.crypt(pin, gen_salt('bf')) — bcrypt, never plaintext
  attempt_count  int  NOT NULL DEFAULT 0,     -- server-side wrong-PIN counter (the lockout mechanism)
  locked_until   timestamptz,                 -- while > now(), verifies are refused
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.vault_pin ENABLE ROW LEVEL SECURITY;
-- REVOKE from clients — no direct read/write; the RPCs (DEFINER) are the only access path (Pitfall 7).
-- (No policy is created → with RLS enabled and no grant, authenticated gets 0 rows / permission denied.)
REVOKE ALL ON public.vault_pin FROM anon, authenticated;

-- Audit trigger — a PIN set / reset / lockout is a security-relevant credential write, so it is
-- captured in the append-only immutable audit trail (D2-18), exactly like every other public table
-- (the catalog-derived audit_trigger_gate requires it; vault_pin is a credential, NOT a non-PHI
-- lookup/infra table, so it is audited rather than allow-listed). audit_log is REVOKE'd from all
-- clients, so the bcrypt hash the trigger records in new_data never leaves the DB; the actor is
-- captured server-side from auth.uid(). Mirrors the vault_items / vault_grants triggers above.
DROP TRIGGER IF EXISTS vault_pin_audit ON public.vault_pin;
CREATE TRIGGER vault_pin_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.vault_pin
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (4) authz.has_live_vault_grant(uuid) — is there an unexpired grant for this patient?
--     COPY of has_patient_access branch 3 (…0025) — the `EXISTS … expires_at > now()` shape.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.has_live_vault_grant(p_patient_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM public.vault_grants g
    WHERE g.patient_id = p_patient_id
      AND g.expires_at > now()
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.has_live_vault_grant(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.has_live_vault_grant(uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (5) authz.is_vault_blocked(resource_type, resource_id, patient_id) — the ONE shared deny helper.
--     TRUE  ⇒ the row is vaulted AND there is NO live grant → deny it (the SELECT policy ANDs NOT this).
--     FALSE ⇒ the row is not vaulted, OR a live grant exists → the row is visible.
--     plpgsql STABLE SECURITY DEFINER search_path='' — NEVER LANGUAGE sql (the inlining recursion trap).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.is_vault_blocked(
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
  RETURN EXISTS (
    SELECT 1 FROM public.vault_items vi
    WHERE vi.resource_type = p_resource_type
      AND vi.resource_id   = p_resource_id
  )
  AND NOT authz.has_live_vault_grant(p_patient_id);
END;
$$;

REVOKE ALL ON FUNCTION authz.is_vault_blocked(text, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.is_vault_blocked(text, uuid, uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (6) Extend authz.security_events.event_type with vault_grant_issued + vault_pin_reset (the SAME
--     DROP + re-ADD CHECK pattern …0027/…0042 used — ONE notification/audit seam, never a fork).
--     Carries forward the full existing value list (…0042) verbatim.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE authz.security_events DROP CONSTRAINT IF EXISTS security_events_event_type_check;
ALTER TABLE authz.security_events ADD CONSTRAINT security_events_event_type_check
  CHECK (event_type IN (
    'step_up_requested', 'step_up_granted', 'step_up_denied',
    'biometric_unlock', 'biometric_failure', 'mfa_enrolled',
    'mfa_challenge_passed', 'mfa_challenge_failed',
    'vault_accessed', 'vault_locked',
    'break_glass_access',
    'claim_admin_review',
    'vault_grant_issued', 'vault_pin_reset'
  ));

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (7) public.api_vault_unlock(p_method) — mint a short grant + record the step-up event.
--     COPY of api_break_glass_access's mint+record shape (…0027) MINUS the cross-actor authz/rate-limit
--     (the owner unlocking their OWN Vault needs no consent). The client calls this AFTER a successful
--     biometric / PIN step-up; the grant is what the RLS deny actually checks (a router overlay is not a
--     data boundary — D3-09). Window = 5 minutes (documented above).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_vault_unlock(p_method text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_grant_id   uuid;
  v_expires    timestamptz;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the caller's OWN patient row (the owner can only ever unlock their own Vault).
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  -- Mint the short grant (5-minute window — D3-09). Re-locks on expiry (no explicit revoke).
  v_expires := now() + interval '5 minutes';
  INSERT INTO public.vault_grants (patient_id, expires_at)
  VALUES (v_patient_id, v_expires)
  RETURNING id INTO v_grant_id;

  -- Record the step-up event (against the caller — a self-reported unlock, like biometric/MFA events).
  -- authz.record_security_event exists as BOTH (text, jsonb, inet) [.…0013] and (text, jsonb, inet,
  -- uuid) [.…0027]; a string literal is typed `unknown`, so even a 3-arg call stays "not unique". Pass
  -- ALL FOUR args (the EXACT convention api_break_glass_access/api_claim_with_code use) to pin the
  -- 4-arg overload; p_target_user_id = NULL means "record against the caller" (the owner here).
  PERFORM authz.record_security_event(
    'vault_grant_issued',
    jsonb_build_object('method', p_method, 'grant_id', v_grant_id),
    NULL,
    NULL
  );

  RETURN jsonb_build_object('grant_id', v_grant_id, 'expires_at', v_expires);
END;
$$;

REVOKE ALL ON FUNCTION public.api_vault_unlock(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_vault_unlock(text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (8) public.api_add_to_vault / api_remove_from_vault — curation, each step-up-gated (D3-11).
--     RE-VERIFY a live grant (authz.has_live_vault_grant) BEFORE mutating vault_items — never a bare
--     client INSERT/DELETE (there is no client write policy on vault_items). Resolve the caller's OWN
--     patient_id server-side so a patient can only ever vault/unvault their own rows.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_add_to_vault(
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
  v_item_id    uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  -- Step-up gate: every add is gated on a live grant (the same grant a read unlock mints).
  IF NOT authz.has_live_vault_grant(v_patient_id) THEN
    RAISE EXCEPTION 'vault_locked' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.vault_items (patient_id, resource_type, resource_id)
  VALUES (v_patient_id, p_resource_type, p_resource_id)
  ON CONFLICT (patient_id, resource_type, resource_id) DO UPDATE
    SET added_at = public.vault_items.added_at   -- no-op update so RETURNING yields the existing id (idempotent)
  RETURNING id INTO v_item_id;

  RETURN v_item_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_add_to_vault(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_add_to_vault(text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_remove_from_vault(
  p_resource_type text,
  p_resource_id   uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_found      boolean;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  -- Step-up gate: removing from the Vault is itself a Vault mutation → also gated on a live grant.
  IF NOT authz.has_live_vault_grant(v_patient_id) THEN
    RAISE EXCEPTION 'vault_locked' USING ERRCODE = 'P0001';
  END IF;

  DELETE FROM public.vault_items
  WHERE patient_id = v_patient_id
    AND resource_type = p_resource_type
    AND resource_id = p_resource_id;

  GET DIAGNOSTICS v_found = ROW_COUNT;
  IF NOT v_found THEN
    -- Not vaulted (or not the caller's) — surface a clean not_found (no leak of another patient's rows).
    RAISE EXCEPTION 'not_found' USING ERRCODE = 'P0001';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.api_remove_from_vault(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_remove_from_vault(text, uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (9) public.api_set_vault_pin(p_pin) / public.api_verify_vault_pin(p_pin) — bcrypt PIN (DF-33).
--     set  → upsert pin_hash = extensions.crypt(p_pin, extensions.gen_salt('bf')); reset attempt_count/
--            locked_until; record a vault_pin_reset event on a genuine reset (an existing row being replaced).
--     verify → compare pin_hash = extensions.crypt(p_pin, pin_hash); on success reset the counter + return
--            true; on failure increment the counter and set locked_until after 5 tries; while locked, RAISE
--            a lockout signal. NEVER verify client-side, NEVER store plaintext (Pitfall 7).
--     Lockout = 5 failed attempts → 15-minute cooldown (documented above).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_set_vault_pin(p_pin text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid       uuid;
  v_existed   boolean;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- A 6-digit numeric PIN (DF-33). Server never trusts the client's own validation.
  IF p_pin IS NULL OR p_pin !~ '^[0-9]{6}$' THEN
    RAISE EXCEPTION 'invalid_pin' USING ERRCODE = 'P0001';
  END IF;

  SELECT EXISTS (SELECT 1 FROM public.vault_pin WHERE user_id = v_uid) INTO v_existed;

  INSERT INTO public.vault_pin (user_id, pin_hash, attempt_count, locked_until, updated_at)
  VALUES (v_uid, extensions.crypt(p_pin, extensions.gen_salt('bf')), 0, NULL, now())
  ON CONFLICT (user_id) DO UPDATE
    SET pin_hash      = extensions.crypt(p_pin, extensions.gen_salt('bf')),
        attempt_count = 0,
        locked_until  = NULL,
        updated_at    = now();

  -- A genuine RESET (replacing an existing PIN, typically after an OTP) is a recordable security event;
  -- the very first set-up is not a "reset". The old PIN stops working the instant the hash is replaced.
  IF v_existed THEN
    -- All-4-args call to pin the 4-arg record_security_event overload (see api_vault_unlock note).
    PERFORM authz.record_security_event('vault_pin_reset', jsonb_build_object('reset', true), NULL, NULL);
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.api_set_vault_pin(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_set_vault_pin(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_verify_vault_pin(p_pin text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_row          public.vault_pin%ROWTYPE;
  v_matches      boolean;
  v_lock_after   constant int      := 5;                    -- lock after this many consecutive wrong tries
  v_lock_for     constant interval := interval '15 minutes'; -- cooldown once locked
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_row FROM public.vault_pin WHERE user_id = v_uid;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'pin_not_set' USING ERRCODE = 'P0001';
  END IF;

  -- While locked, refuse EVERY verify (even a correct PIN) until the cooldown clears (the lockout).
  IF v_row.locked_until IS NOT NULL AND v_row.locked_until > now() THEN
    RAISE EXCEPTION 'pin_locked' USING ERRCODE = 'P0001';
  END IF;

  -- bcrypt crypt-compare, server-side only. crypt(p_pin, stored_hash) re-derives the hash using the
  -- stored salt; it equals the stored hash iff p_pin is correct.
  v_matches := (v_row.pin_hash = extensions.crypt(p_pin, v_row.pin_hash));

  IF v_matches THEN
    -- Success resets the counter + clears any (already-expired) lock window.
    UPDATE public.vault_pin
      SET attempt_count = 0, locked_until = NULL, updated_at = now()
      WHERE user_id = v_uid;
    RETURN true;
  ELSE
    -- Failure increments the counter; the Nth consecutive failure sets the cooldown.
    UPDATE public.vault_pin
      SET attempt_count = attempt_count + 1,
          locked_until  = CASE WHEN attempt_count + 1 >= v_lock_after
                               THEN now() + v_lock_for ELSE locked_until END,
          updated_at    = now()
      WHERE user_id = v_uid;
    RETURN false;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.api_verify_vault_pin(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_verify_vault_pin(text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (10) FIX-EVERYWHERE — append the vault-deny to ALL 7 vaultable tables' SELECT policies (ENGINEERING §2.8).
--      Each policy below is its EXACT current definition (…0047-hardened self-or-bypass, or …0049 for the
--      patient-asserted tables, or …0053 for attachments) with ONE addition:
--        AND NOT authz.is_vault_blocked('<type>', <table>.id, patient_id)
--      appended at the TOP level (after the self-or-bypass group) so the deny holds even under the
--      wumi.bypass_audit_lock cross-actor bracket (D3-09 — even for the owner / an authorized cross-actor
--      read; only a live vault_grant lifts it). The original self-or-bypass predicate is PRESERVED
--      verbatim. resource_type strings: encounter / diagnostic_report / observation / medication_request /
--      allergy / condition / attachment. A per-table pgTAP assertion proves the deny on EACH table.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- 7.1 public.encounters
DROP POLICY IF EXISTS p_encounters_select ON public.encounters;
CREATE POLICY p_encounters_select ON public.encounters
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
    AND NOT authz.is_vault_blocked('encounter', encounters.id, patient_id)
  );

-- 7.2 public.diagnostic_reports
DROP POLICY IF EXISTS p_diagnostic_reports_select ON public.diagnostic_reports;
CREATE POLICY p_diagnostic_reports_select ON public.diagnostic_reports
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
    AND NOT authz.is_vault_blocked('diagnostic_report', diagnostic_reports.id, patient_id)
  );

-- 7.3 public.observations
DROP POLICY IF EXISTS p_observations_select ON public.observations;
CREATE POLICY p_observations_select ON public.observations
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
    AND NOT authz.is_vault_blocked('observation', observations.id, patient_id)
  );

-- 7.4 public.medication_requests
DROP POLICY IF EXISTS p_medication_requests_select ON public.medication_requests;
CREATE POLICY p_medication_requests_select ON public.medication_requests
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
    AND NOT authz.is_vault_blocked('medication_request', medication_requests.id, patient_id)
  );

-- 7.5 public.allergy_intolerances (…0049 self-or-bypass form preserved)
DROP POLICY IF EXISTS p_allergy_intolerances_select ON public.allergy_intolerances;
CREATE POLICY p_allergy_intolerances_select ON public.allergy_intolerances
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
    AND NOT authz.is_vault_blocked('allergy', allergy_intolerances.id, patient_id)
  );

-- 7.6 public.conditions (…0049 self-or-bypass form preserved)
DROP POLICY IF EXISTS p_conditions_select ON public.conditions;
CREATE POLICY p_conditions_select ON public.conditions
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
    AND NOT authz.is_vault_blocked('condition', conditions.id, patient_id)
  );

-- 7.7 public.attachments (…0053 self-or-bypass form; the bare GUC is initPlan-wrapped here for advisor parity)
DROP POLICY IF EXISTS p_attachments_select ON public.attachments;
CREATE POLICY p_attachments_select ON public.attachments
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
    AND NOT authz.is_vault_blocked('attachment', attachments.id, patient_id)
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (11) Timeline masked-placeholder seam — api_get_my_timeline (…0048), the ONE surface that shows a
--      masked placeholder for a vaulted row (D3-07; the Plan-03 UI renders the is_vaulted flag). The 4
--      normal UNION branches EXCLUDE vaulted rows (`AND NOT authz.is_vault_blocked(...)`); a 5th branch
--      re-adds them as MASKED placeholders (title='Protected record', is_vaulted=true, narrative NULL,
--      status/facility NULL) so they still APPEAR — content excluded, never silently dropped.
--
--      Trends / reports / medical-info are simply DENIED (the RLS deny in (10) is enough — they do NOT
--      show a masked row per UI-SPEC; the medical-info read (…0051) reads allergy/conditions through the
--      same self-or-bypass policies, so its vaulted rows are already excluded by the (10) deny above).
--      This CREATE OR REPLACE re-declares the whole function (idempotent), preserving the …0048 body and
--      adding ONLY the vault-exclusion predicate per branch + the masked-placeholder branch.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_my_timeline(
  p_types       text[]      DEFAULT NULL,
  p_from        timestamptz DEFAULT NULL,
  p_to          timestamptz DEFAULT NULL,
  p_facility_id uuid        DEFAULT NULL,
  p_limit       int         DEFAULT 50,
  p_offset      int         DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_out        jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  WITH feed AS (
    -- ── Encounters (vaulted rows EXCLUDED here — re-added masked below) ─────────────────────────
    SELECT
      'encounter'::text                                            AS entry_type,
      e.id                                                          AS resource_id,
      e.period_start                                                AS occurred_at,
      COALESCE(NULLIF(e.diagnosis_display, ''), e.class_code, 'Visit') AS title,
      authz.decrypt_phi(e.note_cipher)                              AS narrative,
      e.organization_id                                             AS facility_id,
      e.status                                                      AS status,
      false                                                         AS is_self_authored,
      false                                                         AS is_vaulted
    FROM public.encounters e
    WHERE e.patient_id = v_patient_id
      AND NOT authz.is_vault_blocked('encounter', e.id, v_patient_id)

    UNION ALL
    -- ── Diagnostic reports ──────────────────────────────────────────────────────────────────
    SELECT
      'diagnostic_report'::text,
      d.id,
      COALESCE(d.effective_time, d.issued_at),
      COALESCE(NULLIF(d.code_display, ''), 'Report'),
      authz.decrypt_phi(d.conclusion_cipher),
      d.organization_id,
      d.status,
      false,
      false
    FROM public.diagnostic_reports d
    WHERE d.patient_id = v_patient_id
      AND NOT authz.is_vault_blocked('diagnostic_report', d.id, v_patient_id)

    UNION ALL
    -- ── Medication requests (e-prescriptions) ───────────────────────────────────────────────
    SELECT
      'medication_request'::text,
      m.id,
      m.authored_on,
      COALESCE(NULLIF(m.medication_code_display, ''), 'Prescription'),
      authz.decrypt_phi(m.note_cipher),
      m.organization_id,
      m.status,
      false,
      false
    FROM public.medication_requests m
    WHERE m.patient_id = v_patient_id
      AND NOT authz.is_vault_blocked('medication_request', m.id, v_patient_id)

    UNION ALL
    -- ── Observations (vitals / labs) ────────────────────────────────────────────────────────
    SELECT
      'observation'::text,
      o.id,
      o.effective_time,
      COALESCE(NULLIF(o.code_display, ''), 'Observation'),
      authz.decrypt_phi(o.note_cipher),
      o.organization_id,
      o.status,
      false,
      false
    FROM public.observations o
    WHERE o.patient_id = v_patient_id
      AND NOT authz.is_vault_blocked('observation', o.id, v_patient_id)

    UNION ALL
    -- ── MASKED VAULTED PLACEHOLDERS (D3-07) — every vaulted row of the 4 timeline source types is
    --    re-added with its content STRIPPED (title='Protected record', narrative NULL, status/
    --    facility NULL) but its entry_type + occurred_at kept so it still sorts/appears in place.
    --    The client renders is_vaulted=true as a masked placeholder that taps through to /vault.
    --    Uses vault_items directly (NOT the self-or-bypass source tables, whose SELECT now denies a
    --    vaulted row) joined to each source ONLY for the timestamp; the join is under the same bypass
    --    bracket but is scoped to v_patient_id's own vaulted rows. ────────────────────────────────
    SELECT
      vi.resource_type                                              AS entry_type,
      vi.resource_id                                                AS resource_id,
      CASE vi.resource_type
        WHEN 'encounter'          THEN (SELECT e.period_start   FROM public.encounters e          WHERE e.id = vi.resource_id)
        WHEN 'diagnostic_report'  THEN (SELECT COALESCE(d.effective_time, d.issued_at) FROM public.diagnostic_reports d WHERE d.id = vi.resource_id)
        WHEN 'medication_request' THEN (SELECT m.authored_on    FROM public.medication_requests m WHERE m.id = vi.resource_id)
        WHEN 'observation'        THEN (SELECT o.effective_time FROM public.observations o         WHERE o.id = vi.resource_id)
        ELSE NULL
      END                                                           AS occurred_at,
      'Protected record'::text                                      AS title,
      NULL::text                                                    AS narrative,
      NULL::uuid                                                    AS facility_id,
      NULL::text                                                    AS status,
      false                                                         AS is_self_authored,
      true                                                          AS is_vaulted
    FROM public.vault_items vi
    WHERE vi.patient_id = v_patient_id
      AND vi.resource_type IN ('encounter', 'diagnostic_report', 'medication_request', 'observation')
      AND NOT authz.has_live_vault_grant(v_patient_id)   -- only mask WHILE locked; once unlocked the real rows show
  )
  SELECT COALESCE(jsonb_agg(row_to_json(f)::jsonb ORDER BY f.occurred_at DESC NULLS LAST), '[]'::jsonb)
  INTO v_out
  FROM (
    SELECT *
    FROM feed
    WHERE (p_types       IS NULL OR entry_type  = ANY(p_types))
      AND (p_from        IS NULL OR occurred_at >= p_from)
      AND (p_to          IS NULL OR occurred_at <= p_to)
      AND (p_facility_id IS NULL OR facility_id  = p_facility_id)
    ORDER BY occurred_at DESC NULLS LAST
    LIMIT  GREATEST(p_limit, 0)
    OFFSET GREATEST(p_offset, 0)
  ) f;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_my_timeline(text[], timestamptz, timestamptz, uuid, int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_timeline(text[], timestamptz, timestamptz, uuid, int, int) TO authenticated;
