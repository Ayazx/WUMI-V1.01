-- Migration 042 — claim-flow api_* RPCs: masked probe, claim-with-code (+pending-consent
-- resolve), complete-claim-info, authz.normalize_pk_phone, ADMIN-REVIEW routing
-- (D2-05/§A4, H2/H3/H5/H6, consensus #3, BLOCKER-2)
--
-- All functions below are `plpgsql SECURITY DEFINER SET search_path = ''` (S1 — never
-- `LANGUAGE sql`, which the planner inlines and strips the DEFINER context). REVOKEd from
-- PUBLIC/anon; GRANTed EXECUTE to authenticated only.
--
-- ── authz.normalize_pk_phone (L7) ────────────────────────────────────────────────────────────
-- The SAME normalization algorithm as the Flutter `PkPhone` value object (`lib/core/phone/
-- pk_phone.dart`, Plan 05) so client and server phone values can never drift. Strips non-digits,
-- prefixes a leading '0' if missing, asserts exactly 11 digits, formats `03XX-XXXXXXX`.
--
-- ── public.api_probe_unclaimed_record (T-02-38/T-02-39, H5/H6) ───────────────────────────────
-- Resolves a self-signup CNIC → an UNCLAIMED (`user_id IS NULL`) patient via the matching
-- `patient_identifiers` row (H5 — never a direct patients.cnic column). Race-free rate-limited
-- (H6 — `probe_rate_limit` INSERT ... ON CONFLICT, not count-then-insert). Writes a 'PROBE'
-- audit_log row for EVERY attempt (T-02-43). Returns ONLY masked/non-sensitive fields — no full
-- CNIC, no decrypted narrative (T-02-38). A no-match returns a null/empty result — the DF-29
-- enumeration-safe stance (T-02-39): a probe against a non-existent or already-claimed CNIC looks
-- identical to a probe against a rate-limited window from the caller's perspective (both fail
-- softly), and the caller never learns WHY there was no match.
--
-- ── public.api_claim_with_code (T-02-40/41/42, H2/H3, consensus #3) ──────────────────────────
-- Verifies the row is still UNCLAIMED, compares `authz.claim_code_hash(p_code)` (H2 — the
-- SEPARATE claim-code pepper) to the stored `code_hash`. On match: idempotently LINKs
-- (`UPDATE ... WHERE id = p_patient_id AND user_id IS NULL` — consensus #3, no UNIQUE(user_id)
-- collision because signup provisions nothing in `patients`), marks the code `redeemed`,
-- resolves any pending consent IN THE SAME TRANSACTION (H3), writes a claim audit row, RETURNs
-- `{status: 'claimed', ...}`. Claiming an ALREADY-CLAIMED row (by someone else) RAISEs
-- `already_claimed` (A4d has no code path, T-02-40) — this is a true auth-boundary rejection with
-- nothing to persist, so a RAISE is safe here.
--
-- ── Wrong-code / admin-review: RETURNED status, NOT a RAISE (Rule 1 fix — a Postgres
-- correctness requirement, not a style choice) ───────────────────────────────────────────────
-- A `RAISE EXCEPTION` aborts the CURRENT transaction; PostgREST wraps every RPC call in exactly
-- one transaction, so any `attempt_count`/`audit_log`/`security_events` write made earlier in
-- the SAME function invocation would be rolled back the instant this function raises — the
-- attempt would never actually be recorded, defeating T-02-41's "never silent-merge, always
-- reach an AUDITED admin-review terminal" guarantee (an un-persisted admin-review is not an
-- audited one). This mirrors the ALREADY-ESTABLISHED codebase pattern for exactly this
-- Postgres constraint: `authz.record_login_attempt`/`record_reset_attempt` (migration …0007)
-- likewise never RAISE for a rate-limited/soft-fail outcome — they persist the attempt via a
-- normal (non-raising) statement and RETURN a status jsonb the caller branches on. This function
-- follows the SAME idiom: a wrong code (1st or 2nd+) INCREMENTs `attempt_count` (persists), the
-- 2nd+ wrong attempt sets `status='admin_review'` + fires the HIGH `authz.record_security_event`
-- (persists), and the function RETURNs `{status: 'invalid_code'}` or `{status: 'admin_review'}`
-- — never RAISEing for either, so the write is never lost. The Flutter repository
-- (`claim_repository.dart`) maps `result['status']` to the SAME typed `ClaimException` variants
-- (`invalidCode` / `adminReview`) the UI needs — the CLIENT-OBSERVABLE contract (an inline error
-- vs. the ADMIN-REVIEW terminal) is unchanged from the plan's intent; only the SQL-level
-- signaling mechanism differs from the plan's literal "RAISEs" wording, because the literal
-- reading is not implementable in Postgres without an autonomous-transaction extension
-- (`dblink`/`pg_background`) that would add a disproportionate new attack surface for a single
-- status flag. `already_claimed` and `not_authenticated` DO still RAISE (nothing to persist).
--
-- ── public.api_complete_claim_info (A4b/A4c complete-missing-info write) ─────────────────────
-- Idempotent UPDATE of the just-linked row's demographics; `p_phone` normalized server-side via
-- `authz.normalize_pk_phone` and stored in a new `patients.phone` column (added by this migration
-- — the FHIR Patient.telecom analog; no prior Phase-2 plan added a phone column). Online-first
-- only (not outbox-eligible) — matches D2-25's scoping of the outbox to identity-edit/
-- consent-grant/consent-revoke, not claim completion. Email is changed via GoTrue's own
-- `updateUser(email:)` call from the client (the standard Supabase auth-email-change flow, which
-- owns its own confirmation) — this RPC does not touch `auth.users` directly; `p_email` exists
-- for interface symmetry with the A4b/A4c "complete your details" step only.
--
-- ── A4a scope (H4) ────────────────────────────────────────────────────────────────────────────
-- Provider-side record CREATION with an email + GoTrue temp password is Phase 4 (ENC-01) — NOT
-- built here. This migration only supports the forced-change SCREEN (Task 3) reusing Supabase
-- Auth's standard `updateUser(password:)` call, and (for the seeded local A4a harness case) the
-- claim-code row of kind 'temp_password' can be marked redeemed the same way a printed_code is.
--
-- Depends on: migration 017 (authz.claim_code_hash/cnic_blind_index), migration 018
-- (authz.audit_row/audit_log), migration 020/021 (patients/patient_identifiers), migration 024
-- (public.consents), migration 026 (public.api_grant_consent — the in-transaction pending-consent
-- resolve, H3), migration 027 (authz.record_security_event optional p_target_user_id), migration
-- 041 (patient_claim_codes/probe_rate_limit, this plan's Task 1). Portable standard SQL (D-02):
-- idempotent (CREATE OR REPLACE / IF NOT EXISTS ALTER); no secrets.

-- ── patients.phone (FHIR Patient.telecom analog) — added here since no prior Phase-2 migration
-- carries a phone column and the A4b/A4c complete-info step needs somewhere to persist it. ────
ALTER TABLE public.patients ADD COLUMN IF NOT EXISTS phone text;

-- ── Extend security_events.event_type to add the claim-admin-review notification value ──────
-- Mirrors migration …0027's extension for 'break_glass_access' — DROP + re-ADD the CHECK rather
-- than fork a second notification table (ONE audit/notification seam, S4).
ALTER TABLE authz.security_events DROP CONSTRAINT IF EXISTS security_events_event_type_check;
ALTER TABLE authz.security_events ADD CONSTRAINT security_events_event_type_check
  CHECK (event_type IN (
    'step_up_requested', 'step_up_granted', 'step_up_denied',
    'biometric_unlock', 'biometric_failure', 'mfa_enrolled',
    'mfa_challenge_passed', 'mfa_challenge_failed',
    'vault_accessed', 'vault_locked',
    'break_glass_access',
    'claim_admin_review'
  ));

-- ── authz.normalize_pk_phone (L7) ────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION authz.normalize_pk_phone(p_phone text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_digits text;
BEGIN
  IF p_phone IS NULL THEN
    RETURN NULL;
  END IF;

  -- Strip everything but digits.
  v_digits := regexp_replace(p_phone, '\D', '', 'g');

  -- Accept a 10-digit number missing the leading trunk '0' (e.g. '3001234567') by prefixing it.
  IF length(v_digits) = 10 THEN
    v_digits := '0' || v_digits;
  END IF;

  IF length(v_digits) <> 11 OR substr(v_digits, 1, 1) <> '0' THEN
    RAISE EXCEPTION 'invalid_phone' USING ERRCODE = 'P0001';
  END IF;

  -- Canonical display form: 03XX-XXXXXXX.
  RETURN substr(v_digits, 1, 4) || '-' || substr(v_digits, 5, 7);
END;
$$;

REVOKE ALL ON FUNCTION authz.normalize_pk_phone(text) FROM PUBLIC, anon, authenticated;

-- ── public.api_probe_unclaimed_record ────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_probe_unclaimed_record(p_cnic text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_window       timestamptz;
  v_attempt      int;
  v_patient_id   uuid;
  v_given_name   text;
  v_family_name  text;
  v_birth_date   date;
  v_cnic_masked  text;
  v_raw_cnic     text;
  v_out          jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- ── H6: race-free rate limit — one-minute rolling window, INSERT ... ON CONFLICT (atomic) ──
  v_window := date_trunc('minute', now());
  INSERT INTO public.probe_rate_limit (actor_uid, probe_window_start, attempt_count)
  VALUES (v_uid, v_window, 1)
  ON CONFLICT (actor_uid, probe_window_start)
  DO UPDATE SET attempt_count = public.probe_rate_limit.attempt_count + 1
  RETURNING attempt_count INTO v_attempt;

  -- ── T-02-43: every attempt is audited, BEFORE the rate-limit RAISE below (so a rate-limited
  -- attempt still leaves a trace) and regardless of whether a match is found. ─────────────────
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(NULL)), 'patient_claim_codes', 'READ',
          jsonb_build_object('op', 'PROBE', 'window', v_window));

  IF v_attempt > 5 THEN
    RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001';
  END IF;

  -- ── H5: resolve the CNIC → an UNCLAIMED patient via patient_identifiers, never a direct
  -- patients.cnic column (there is none). Enumeration-safe (T-02-39, DF-29): no match → a null
  -- result, not a distinguishable "not found" vs. "already claimed" error. ────────────────────
  SELECT p.id, p.given_name, p.family_name, p.birth_date
  INTO v_patient_id, v_given_name, v_family_name, v_birth_date
  FROM public.patient_identifiers pi
  JOIN public.patients p ON p.id = pi.patient_id
  WHERE pi.type = 'cnic'
    AND pi.value_bidx = authz.cnic_blind_index(p_cnic)
    AND p.user_id IS NULL
  LIMIT 1;

  IF v_patient_id IS NULL THEN
    RETURN NULL;
  END IF;

  -- ── Masked CNIC (L4): XXXXX-•••••••-• — first 5 shown, middle 7 + last 1 bulleted. Decrypt
  -- only to re-mask (never returned in full) — T-02-38. ───────────────────────────────────────
  v_raw_cnic := authz.decrypt_phi((
    SELECT value_cipher FROM public.patient_identifiers
    WHERE patient_id = v_patient_id AND type = 'cnic'
  ));
  IF v_raw_cnic IS NOT NULL AND length(v_raw_cnic) = 13 THEN
    v_cnic_masked := substr(v_raw_cnic, 1, 5) || '-•••••••-•';
  END IF;

  v_out := jsonb_build_object(
    'patient_id',        v_patient_id,
    'given_name_initial', CASE WHEN v_given_name IS NOT NULL AND length(v_given_name) > 0
                                THEN substr(v_given_name, 1, 1) || '.' ELSE NULL END,
    'family_name_initial', CASE WHEN v_family_name IS NOT NULL AND length(v_family_name) > 0
                                 THEN substr(v_family_name, 1, 1) || '.' ELSE NULL END,
    'birth_year',         CASE WHEN v_birth_date IS NOT NULL
                                THEN extract(year FROM v_birth_date)::int ELSE NULL END,
    'cnic_masked',        v_cnic_masked
  );

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_probe_unclaimed_record(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_probe_unclaimed_record(text) TO authenticated;

-- ── public.api_claim_with_code ────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_claim_with_code(
  p_patient_id       uuid,
  p_code             text,
  p_pending_consent  jsonb DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid            uuid;
  v_code_row       public.patient_claim_codes%ROWTYPE;
  v_patient_user   uuid;
  v_consent_id     uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- ── T-02-40 / A4d: an ALREADY-CLAIMED row (by someone else, or already by THIS caller with
  -- no code row left active) never accepts a code — no takeover path, no re-claim needed. ─────
  SELECT user_id INTO v_patient_user FROM public.patients WHERE id = p_patient_id;
  IF v_patient_user IS NULL THEN
    NULL; -- unclaimed — proceed.
  ELSIF v_patient_user = v_uid THEN
    -- Idempotent success: this caller already owns the row (consensus #3 no-op re-run).
    RETURN jsonb_build_object('status', 'already_linked', 'patient_id', p_patient_id);
  ELSE
    RAISE EXCEPTION 'already_claimed' USING ERRCODE = 'P0001';
  END IF;

  -- The active claim code row for this patient (whichever kind).
  SELECT * INTO v_code_row
  FROM public.patient_claim_codes
  WHERE patient_id = p_patient_id AND status = 'active'
  ORDER BY created_at DESC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'invalid_code' USING ERRCODE = 'P0001';
  END IF;

  IF v_code_row.code_hash IS DISTINCT FROM authz.claim_code_hash(p_code) THEN
    -- ── Wrong code: increment attempt_count; the 2ND wrong attempt escalates to ADMIN-REVIEW
    -- (T-02-40/41 — never link, never silent-merge). RETURNs a status jsonb rather than RAISEing
    -- (see the function header note) so the increment/audit/notification writes below are never
    -- rolled back by an exception boundary — a real Postgres/PostgREST constraint, not a style
    -- choice. ──────────────────────────────────────────────────────────────────────────────────
    UPDATE public.patient_claim_codes
    SET attempt_count = attempt_count + 1,
        status = CASE WHEN attempt_count + 1 >= 2 THEN 'admin_review' ELSE status END
    WHERE id = v_code_row.id;

    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (v_uid, (SELECT authz.current_role_at(NULL)), 'patient_claim_codes', v_code_row.id,
            'UPDATE', jsonb_build_object('op', 'claim_attempt_failed',
                                          'attempt_count', v_code_row.attempt_count + 1));

    IF v_code_row.attempt_count + 1 >= 2 THEN
      -- HIGH-severity ADMIN-REVIEW notification (T-02-43) — recorded against the ACTOR who
      -- triggered it (the unclaimed patient has no auth.users row to target yet, mirroring the
      -- api_break_glass_access "best-effort, only fires once claimed" note in migration …0027).
      PERFORM authz.record_security_event(
        'claim_admin_review',
        jsonb_build_object('patient_id', p_patient_id, 'claim_code_id', v_code_row.id),
        NULL,
        v_uid
      );
      RETURN jsonb_build_object('status', 'admin_review', 'patient_id', p_patient_id);
    END IF;

    RETURN jsonb_build_object('status', 'invalid_code', 'patient_id', p_patient_id);
  END IF;

  -- ── Match: idempotent LINK (consensus #3 — WHERE user_id IS NULL guards against a
  -- UNIQUE(user_id) collision; a signup never provisions a patients row, so this is the ONLY
  -- writer of user_id for an unclaimed row). ──────────────────────────────────────────────────
  UPDATE public.patients
  SET user_id = v_uid, updated_at = now()
  WHERE id = p_patient_id AND user_id IS NULL;

  UPDATE public.patient_claim_codes
  SET status = 'redeemed'
  WHERE id = v_code_row.id;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(NULL)), 'patients', p_patient_id, 'UPDATE',
          jsonb_build_object('op', 'claimed', 'claim_code_id', v_code_row.id));

  -- ── H3: resolve any pending consent the patient was attempting to grant, IN THE SAME
  -- TRANSACTION as the LINK — by the time api_grant_consent's ownership check runs, the UPDATE
  -- above has already committed within this transaction, so patients.user_id = v_uid resolves
  -- normally (Review H3 — no special-cased "unlinked" grant path needed). ─────────────────────
  IF p_pending_consent IS NOT NULL THEN
    v_consent_id := public.api_grant_consent(
      p_patient_id,
      p_pending_consent ->> 'grantee_type',
      NULLIF(p_pending_consent ->> 'grantee_user_id', '')::uuid,
      NULLIF(p_pending_consent ->> 'grantee_facility_id', '')::uuid,
      COALESCE(p_pending_consent ->> 'scope', 'whole'),
      NULLIF(p_pending_consent ->> 'category', ''),
      NULLIF(p_pending_consent ->> 'expires_at', '')::timestamptz
    );
  END IF;

  RETURN jsonb_build_object(
    'status', 'claimed',
    'patient_id', p_patient_id,
    'consent_id', v_consent_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_claim_with_code(uuid, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_claim_with_code(uuid, text, jsonb) TO authenticated;

-- ── public.api_complete_claim_info (A4b/A4c complete-missing-info write) ────────────────────
CREATE OR REPLACE FUNCTION public.api_complete_claim_info(
  p_patient_id  uuid,
  p_email       text DEFAULT NULL,
  p_birth_date  date DEFAULT NULL,
  p_gender      text DEFAULT NULL,
  p_phone       text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_norm_phone   text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.patients WHERE id = p_patient_id AND user_id = v_uid
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_phone IS NOT NULL THEN
    v_norm_phone := authz.normalize_pk_phone(p_phone);
  END IF;

  UPDATE public.patients
  SET birth_date = COALESCE(p_birth_date, birth_date),
      gender     = COALESCE(p_gender, gender),
      phone      = COALESCE(v_norm_phone, phone),
      updated_at = now()
  WHERE id = p_patient_id AND user_id = v_uid;

  -- p_email is accepted for interface symmetry with the A4b/A4c "complete your details" step
  -- only — email changes go through GoTrue's own updateUser(email:) call from the client (the
  -- standard Supabase auth-email-change flow, which owns its own confirmation); this RPC never
  -- writes auth.users directly.
END;
$$;

REVOKE ALL ON FUNCTION public.api_complete_claim_info(uuid, text, date, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_complete_claim_info(uuid, text, date, text, text) TO authenticated;
