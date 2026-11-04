-- Migration 074 (Phase 4, Plan 04-12 close — founder Option 1, 2026-07-10) — EXPLICIT VAULT RE-LOCK.
--
-- ── Why ─────────────────────────────────────────────────────────────────────────────────────────────
-- The Vault grant (…0055/…0056) auto-expires after 5 minutes and had NO explicit revoke ("Re-locks on
-- expiry (no explicit revoke)", …0056). Founder on-device UAT (2026-07-10) asked to be able to re-lock
-- the Vault ON DEMAND — so that after viewing one protected record, the rest can't be opened without the
-- PIN again before the 5-minute window elapses. This adds `api_vault_lock()`: the owner revokes their own
-- live grant(s), and the RLS deny on the 7 vaulted tables comes straight back up on the next read.
--
-- ── Shape (mirrors api_vault_unlock, …0056) ─────────────────────────────────────────────────────────
-- plpgsql SECURITY DEFINER SET search_path='' · derive the caller's OWN patient_id FROM auth.uid()
-- (never a client-supplied id — the owner can only lock their own Vault) · DELETE the caller's live
-- grants (idempotent — a no-op when nothing is live; the AFTER trigger `vault_grants_audit` records the
-- DELETE immutably) · record a 'vault_locked' security event (an allowed type, …0027 4-arg overload) ·
-- REVOKE-FROM-PUBLIC,anon + GRANT-TO-authenticated footer.
--
-- Depends on: 055 (public.vault_grants + has_live_vault_grant), 027 (authz.record_security_event).
-- Portable standard SQL (D-02): idempotent (CREATE OR REPLACE); no secrets; applies on top of …0073.

CREATE OR REPLACE FUNCTION public.api_vault_lock()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- The owner can only lock their OWN Vault (mirrors api_vault_unlock's derivation).
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  -- Revoke every currently-live grant for this patient so the Vault re-locks immediately (the RLS deny
  -- on the 7 vaulted tables returns on the next read). Idempotent — a no-op when nothing is live. The
  -- AFTER trigger vault_grants_audit records each DELETE in the immutable audit log.
  DELETE FROM public.vault_grants
  WHERE patient_id = v_patient_id
    AND expires_at > now();

  -- Record the self-reported re-lock in the security-events feed ('vault_locked' is an allowed type).
  PERFORM authz.record_security_event(
    'vault_locked',
    jsonb_build_object('reason', 'user_lock'),
    NULL,
    NULL
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_vault_lock() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_vault_lock() TO authenticated;
