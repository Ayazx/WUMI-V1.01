-- Migration 043 — api_approve_consent_request (CR-03 fix, 02-REVIEW.md)
--
-- ── The bug this migration fixes ─────────────────────────────────────────────────────────────
-- ConsentListNotifier.approveRequest (Flutter) called ConsentRepository.approveRequest, which
-- forwarded to grantConsent()/api_grant_consent WITHOUT the pending request row's
-- grantee_user_id/grantee_facility_id (ConsentGrant, the client-side domain model, never carried
-- those fields — only a display-only granteeLabel). api_grant_consent's idempotent upsert is keyed
-- on the …0024 partial unique index `consents_active_grant_uq`, which COALESCEs
-- grantee_user_id/grantee_facility_id to a sentinel zero-uuid when NULL — so calling it with NULL
-- grantee ids does NOT match the existing 'proposed' row (which has a REAL, non-null
-- grantee_user_id for a provider-type request). The result: a brand-new, separate, UNTARGETED
-- 'active' consents row is inserted, while the original 'proposed' request row is left untouched
-- forever (never flipped to 'active', still shown as pending on next load). Net effect: tapping
-- "Approve" on a provider's access request neither grants that provider real access nor resolves
-- the pending request.
--
-- ── The fix (02-REVIEW.md CR-03 "safest fix") ────────────────────────────────────────────────
-- A dedicated api_approve_consent_request(p_consent_id) RPC that takes the EXISTING 'proposed'
-- row's OWN id directly and flips ITS status to 'active' IN PLACE — no grantee ids ever need to
-- be exposed to or re-supplied by the client, and the SAME row is guaranteed to be the one
-- updated (no orphan duplicate can be created). Ownership is verified server-side exactly like
-- api_revoke_consent (the caller must own the patients row the request targets).
--
-- Depends on: migration 024 (public.consents — the table this reads/writes), migration 026
-- (api_grant_consent/api_revoke_consent — the sibling RPCs this mirrors). Portable standard SQL
-- (D-02): idempotent (CREATE OR REPLACE); no secrets.

CREATE OR REPLACE FUNCTION public.api_approve_consent_request(p_consent_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Flip the SAME row from 'proposed' to 'active' in place — only the patient who owns the
  -- targeted patients row may approve, and only a still-pending ('proposed') request can be
  -- approved (an already-active/revoked row is left untouched — no accidental re-activation of a
  -- denied/expired request via a stale client retry).
  UPDATE public.consents c
  SET status = 'active'
  WHERE c.id = p_consent_id
    AND c.status = 'proposed'
    AND EXISTS (
      SELECT 1 FROM public.patients p
      WHERE p.id = c.patient_id AND p.user_id = v_uid
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.api_approve_consent_request(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_approve_consent_request(uuid) TO authenticated;
