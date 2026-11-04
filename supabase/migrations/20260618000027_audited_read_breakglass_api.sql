-- Migration 027 — audited cross-actor read (log→set-bypass→return) + card-token resolver +
-- authz-gated rate-limited break-glass RPC (CONSENT-05, AUDIT-02, D2-14/D2-15)
--
-- ── api_get_patient_record: the AUDIT-02 mechanism ──────────────────────────────────────────
-- Postgres has no SELECT triggers, so a plain RLS-gated SELECT can never be logged. This RPC is
-- the ONLY way a cross-actor read gets audited: it (1) checks authz.has_patient_access (the
-- CONSENT-03 gate — RAISEs not_authorized if absent), (2) INSERTs a 'READ' row into
-- authz.audit_log, (3) THEN — and only then — sets the transaction-local
-- wumi.bypass_audit_lock flag so the projection SELECT below (which itself runs under the same
-- self-or-bypass RLS policy as any client query) can actually read the row, (4) builds and
-- returns the decrypted projection. Because the flag is `set_config(..., true)` (transaction-
-- local), it never leaks past this call — a fresh client query in a new request never has it
-- set, so a direct `supabase.from('patients').select()` by a cross-actor caller is STILL 0 rows
-- even immediately after this RPC returns (proven by consent_rls_test.sql).
--
-- ── api_resolve_card_token: the QR-scan seam (Phase-4 consumes) ────────────────────────────
-- Resolves an opaque card_token to a patient_id AFTER authz+consent — never exposes the token
-- as a queryable client-side filter directly against patients (which would bypass the RLS gate
-- entirely since card_token has a UNIQUE index but no consent check of its own).
--
-- ── api_break_glass_access: authz-gated, rate-limited emergency access (D2-14, CONSENT-05) ──
-- Consensus #4 / Review: gated by (1) active staff (authz.is_active), (2) holding the
-- break_glass.access permission (seeded in …0024, assigned to doctor/nurse), (3) a real,
-- non-trivial reason (>= 10 chars), (4) a rate limit (at most 3 break-glass grants per actor
-- per rolling hour — a burst threshold that still allows genuine emergencies while blocking
-- abuse). On success: INSERTs a short time-boxed break_glass_grants row (1 hour), a HIGH-
-- severity authz.audit_log row, AND a patient-notification event via
-- authz.record_security_event (the unified notification center is Phase 10 — this is the
-- audited event seam for now). authz.has_patient_access's branch (3) then honors the grant
-- until it expires.
--
-- security_events.event_type CHECK (migration …013) does not include a break-glass
-- notification value — extend it here (DROP + re-ADD the constraint) rather than fork a
-- second table, keeping ONE notification/audit seam.
--
-- ── Rule 1 fix: record_security_event always recorded against the CALLER (auth.uid()), which
-- is correct for step-up/biometric/MFA events (self-reported), but break-glass must notify the
-- PATIENT, not log the event under the staff actor who invoked it. authz.record_security_event
-- gains an optional p_target_user_id (defaults to the caller — auth.uid() — so every EXISTING
-- caller, including public.api_record_security_event, is byte-for-byte unchanged); the
-- break-glass RPC below is the only caller that supplies a different target (the patient's
-- linked auth.users.id) so the notification lands on the patient's own security-events feed. ──
--
-- Depends on: migration 013 (authz.security_events / record_security_event), migration 018
-- (authz.audit_log), migration 020 (public.patients), migration 021 (patient_identifiers —
-- authz.decrypt_phi projection), migration 024 (consents/break_glass_grants), migration 025
-- (authz.has_patient_access / is_active). Portable standard SQL (D-02): idempotent
-- (CREATE OR REPLACE / constraint-guarded ALTER); no secrets.

-- ── Extend security_events.event_type to add the break-glass notification value ─────────────
ALTER TABLE authz.security_events DROP CONSTRAINT IF EXISTS security_events_event_type_check;
ALTER TABLE authz.security_events ADD CONSTRAINT security_events_event_type_check
  CHECK (event_type IN (
    'step_up_requested', 'step_up_granted', 'step_up_denied',
    'biometric_unlock', 'biometric_failure', 'mfa_enrolled',
    'mfa_challenge_passed', 'mfa_challenge_failed',
    'vault_accessed', 'vault_locked',
    'break_glass_access'
  ));

-- ── record_security_event gains an optional target — defaults to the caller (backward
-- compatible with every existing call site, incl. public.api_record_security_event) ─────────
CREATE OR REPLACE FUNCTION authz.record_security_event(
  p_event_type      text,
  p_metadata        jsonb DEFAULT NULL,
  p_ip              inet  DEFAULT NULL,
  p_target_user_id  uuid  DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id uuid;
  v_user_id   uuid;
  v_id        uuid;
BEGIN
  v_caller_id := (SELECT auth.uid());
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Default: record against the caller (every pre-existing call site's exact behavior).
  v_user_id := COALESCE(p_target_user_id, v_caller_id);

  INSERT INTO authz.security_events (user_id, event_type, metadata, ip_address)
  VALUES (v_user_id, p_event_type, p_metadata, p_ip)
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION authz.record_security_event(text, jsonb, inet, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.record_security_event(text, jsonb, inet, uuid) TO authenticated;

-- ── api_get_patient_record: gate → log READ → set txn-local bypass → project → return ──────
CREATE OR REPLACE FUNCTION public.api_get_patient_record(
  p_patient_id uuid,
  p_category   text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_out jsonb;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.has_patient_access(p_patient_id, p_category)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- AUDIT-02: record the cross-actor READ BEFORE the bypass flag is set (so the READ row exists
  -- regardless of what the projection below returns).
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action)
  VALUES ((SELECT auth.uid()), (SELECT authz.current_role_at(NULL)), 'patients', p_patient_id, 'READ');

  -- Transaction-local bypass — enables the self-or-bypass RLS policy for THIS query only.
  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  SELECT jsonb_build_object(
    'id',                    p.id,
    'app_id',                p.app_id,
    'given_name',             p.given_name,
    'family_name',            p.family_name,
    'gender',                 p.gender,
    'birth_date',             p.birth_date,
    'managing_organization',  p.managing_organization,
    'identifiers', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'type',   pi.type,
               'system', pi.system,
               'value',  authz.decrypt_phi(pi.value_cipher)
             )), '[]'::jsonb)
      FROM public.patient_identifiers pi
      WHERE pi.patient_id = p.id
    )
  )
  INTO v_out
  FROM public.patients p
  WHERE p.id = p_patient_id;

  -- Immediately re-close the bypass (defense-in-depth): although set_config(..., true) is
  -- transaction-local and PostgREST gives every HTTP request its own transaction (so this flag
  -- can never leak into a genuinely separate request), explicitly resetting it here means the
  -- bypass window is scoped to ONLY the single projection SELECT above, not "the rest of
  -- whatever transaction happens to be calling this RPC" (relevant for pgTAP's single-
  -- transaction test harness, and simply the tighter, more defensible invariant in general).
  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_patient_record(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_patient_record(uuid, text) TO authenticated;

-- ── api_resolve_card_token: the QR-scan seam (Phase-4 consumes) ────────────────────────────
CREATE OR REPLACE FUNCTION public.api_resolve_card_token(p_card_token text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_patient_id uuid;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT id INTO v_patient_id FROM public.patients WHERE card_token = p_card_token;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'not_found' USING ERRCODE = 'P0001';
  END IF;

  -- Delegate to the audited read RPC — authz + consent + audit all happen there, exactly once.
  RETURN public.api_get_patient_record(v_patient_id, NULL);
END;
$$;

REVOKE ALL ON FUNCTION public.api_resolve_card_token(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_resolve_card_token(text) TO authenticated;

-- ── api_break_glass_access: authz-gated + rate-limited emergency access (D2-14) ─────────────
CREATE OR REPLACE FUNCTION public.api_break_glass_access(
  p_patient_id uuid,
  p_reason     text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid            uuid;
  v_facility_id    uuid;
  v_recent_count   int;
  v_grant_id       uuid;
  v_patient_user_id uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.has_permission('break_glass.access', NULL)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_reason IS NULL OR length(trim(p_reason)) < 10 THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;

  -- Rate limit: at most 3 break-glass grants per actor per rolling hour.
  SELECT count(*) INTO v_recent_count
  FROM public.break_glass_grants
  WHERE actor_user_id = v_uid
    AND started_at > now() - interval '1 hour';

  IF v_recent_count >= 3 THEN
    RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001';
  END IF;

  -- The caller's active facility context (any current membership; NULL for a global role).
  SELECT fm.facility_id INTO v_facility_id
  FROM public.facility_memberships fm
  WHERE fm.user_id = v_uid
  ORDER BY fm.facility_id NULLS LAST
  LIMIT 1;

  INSERT INTO public.break_glass_grants (patient_id, actor_user_id, facility_id, reason, expires_at)
  VALUES (p_patient_id, v_uid, v_facility_id, p_reason, now() + interval '1 hour')
  RETURNING id INTO v_grant_id;

  -- HIGH-severity audit row (distinct from the ordinary READ row api_get_patient_record writes).
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'break_glass_grants',
    v_grant_id,
    'INSERT',
    jsonb_build_object('severity', 'HIGH', 'patient_id', p_patient_id, 'reason', p_reason)
  );

  -- Patient-notification event (the audited seam; the unified notification center is Phase 10).
  -- An unclaimed patient record (user_id IS NULL) has no auth.users row to notify yet — the
  -- HIGH audit_log row above still captures the emergency access regardless; the notification
  -- is best-effort and only fires once the patient has claimed their record.
  SELECT user_id INTO v_patient_user_id FROM public.patients WHERE id = p_patient_id;
  IF v_patient_user_id IS NOT NULL THEN
    PERFORM authz.record_security_event(
      'break_glass_access',
      jsonb_build_object('patient_id', p_patient_id, 'grant_id', v_grant_id, 'reason', p_reason),
      NULL,
      v_patient_user_id
    );
  END IF;

  RETURN v_grant_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_break_glass_access(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_break_glass_access(uuid, text) TO authenticated;
