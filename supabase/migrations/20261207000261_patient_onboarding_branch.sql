-- Migration 261 — Wave 13, Track 1: patient entry branch ("Have you been to a clinic that uses
-- Wumi?") and safe record claim. Contract: WAVE13-CONTRACTS.md §3.1 (frozen 2026-12-07).
--
-- Starts with the wave-13 prelude (§2) plus the feature_flags id-column fix agreed 2026-12-06.
-- Adds: authz.patient_onboarding_state, authz.claim_assist_requests, idempotency receipts,
-- authz.link_account_to_patient, patients.phone_verified_at/_method, flag `claim_otp` (off), and
-- the RPCs api_get_my_onboarding_state, api_set_onboarding_answer, api_choose_onboarding_path,
-- api_find_clinic_record, api_mark_record_not_me, api_request_claim_otp, api_claim_with_otp,
-- api_request_in_person_claim, api_list_pending_in_person_claims, api_complete_in_person_claim.
-- Does not edit api_probe_unclaimed_record, api_claim_with_code or api_save_patient_identity.

-- ── wave-13 prelude v1 (frozen in WAVE13-CONTRACTS.md §2; do not edit in a track) ──
-- ── wave-13 prelude v1 (frozen in WAVE13-CONTRACTS.md §2; do not edit in a track) ──
CREATE TABLE IF NOT EXISTS authz.feature_flags (
  key         text PRIMARY KEY CHECK (key ~ '^[a-z][a-z0-9_]{2,62}$'),
  id          uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE, -- authz.audit_row() reads NEW.id
  enabled     boolean NOT NULL DEFAULT false,
  description text NOT NULL CHECK (length(btrim(description)) BETWEEN 5 AND 300),
  updated_by  uuid REFERENCES auth.users(id),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE authz.feature_flags ADD COLUMN IF NOT EXISTS id uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE;
ALTER TABLE authz.feature_flags ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.feature_flags FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.feature_flags FROM PUBLIC, anon, authenticated;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'feature_flags_audit') THEN
    CREATE TRIGGER feature_flags_audit AFTER INSERT OR UPDATE OR DELETE ON authz.feature_flags
      FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
  END IF;
END $$;

CREATE OR REPLACE FUNCTION authz.feature_enabled(p_key text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT COALESCE((SELECT f.enabled FROM authz.feature_flags f WHERE f.key = p_key), false);
$$;
REVOKE ALL ON FUNCTION authz.feature_enabled(text) FROM PUBLIC, anon, authenticated;

-- Rate limit usable by anon callers (authz.rate_limit raises not_authenticated when auth.uid() is NULL).
CREATE TABLE IF NOT EXISTS authz.public_rate_limit_counters (
  actor_key     text NOT NULL,           -- 'uid:<uuid>' or 'anon:<sha256 hex of client key>' or 'anon:*'
  bucket        text NOT NULL,
  window_start  timestamptz NOT NULL,
  attempt_count integer NOT NULL DEFAULT 0,
  PRIMARY KEY (actor_key, bucket, window_start)
);
ALTER TABLE authz.public_rate_limit_counters ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.public_rate_limit_counters FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.public_rate_limit_counters FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.rate_limit_public(
  p_bucket text, p_client_key text, p_limit integer, p_window_seconds integer, p_anon_global_limit integer
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_window timestamptz := to_timestamp(floor(extract(epoch FROM now()) / p_window_seconds) * p_window_seconds);
  v_key text;
  v_count integer;
BEGIN
  IF v_uid IS NOT NULL THEN
    v_key := 'uid:' || v_uid::text;
  ELSE
    -- shortcut: the client key is caller-supplied (the Next.js server passes a hashed IP); a caller who rotates it
    -- is still bounded by the anon-global ceiling below. Upgrade to an edge limiter if abuse appears.
    v_key := 'anon:' || encode(extensions.digest(COALESCE(NULLIF(btrim(p_client_key), ''), 'none'), 'sha256'), 'hex');
    INSERT INTO authz.public_rate_limit_counters AS c (actor_key, bucket, window_start, attempt_count)
    VALUES ('anon:*', p_bucket, v_window, 1)
    ON CONFLICT (actor_key, bucket, window_start) DO UPDATE SET attempt_count = c.attempt_count + 1
    RETURNING attempt_count INTO v_count;
    IF v_count > p_anon_global_limit THEN RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001'; END IF;
  END IF;
  INSERT INTO authz.public_rate_limit_counters AS c (actor_key, bucket, window_start, attempt_count)
  VALUES (v_key, p_bucket, v_window, 1)
  ON CONFLICT (actor_key, bucket, window_start) DO UPDATE SET attempt_count = c.attempt_count + 1
  RETURNING attempt_count INTO v_count;
  IF v_count > p_limit THEN RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION authz.rate_limit_public(text, text, integer, integer, integer) FROM PUBLIC, anon, authenticated;
-- ── end wave-13 prelude v1 ──

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- Track 1 — patient entry branch and safe record claim (WAVE13-CONTRACTS.md §3.1)
-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- H-1: a CNIC alone never unlocks a record. The claim second factors are the clinic code
-- (existing api_claim_with_code, untouched), a one-time code to a clinic-verified phone
-- (built, flag `claim_otp` off, no sender wired: [DESIGN ONLY]) and in-person verification at
-- the desk of the facility that holds the record. The existing probe and claim bodies are not
-- edited; api_find_clinic_record wraps the probe so not-found, already-claimed and rate-limited
-- all answer { result: 'no_match' }.

-- ── Columns a later wave needs to verify a phone at the desk (D-11). NULL for every row today.
ALTER TABLE public.patients ADD COLUMN IF NOT EXISTS phone_verified_at timestamptz;
ALTER TABLE public.patients ADD COLUMN IF NOT EXISTS phone_verified_method text;

INSERT INTO authz.feature_flags (key, description)
VALUES ('claim_otp', 'Offer the one-time-code record claim to a clinic-verified phone (needs verified phones and an SMS or WhatsApp sender).')
ON CONFLICT (key) DO NOTHING;

-- ── authz.patient_onboarding_state ─────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS authz.patient_onboarding_state (
  user_id              uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  id                   uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE, -- authz.audit_row keys on id
  entry_answer         text CHECK (entry_answer IN ('visited_before', 'not_sure', 'never_visited')),
  path                 text CHECK (path IN ('claim', 'self_onboard', 'defer_to_clinician')),
  status               text NOT NULL DEFAULT 'not_started'
                         CHECK (status IN ('not_started', 'in_progress', 'completed', 'deferred')),
  patient_id           uuid REFERENCES public.patients(id) ON DELETE SET NULL,
  -- The record this account found through the probe and may claim. Every claim RPC below
  -- refuses a patient id that is not this candidate, so an id seen elsewhere cannot be used.
  candidate_patient_id uuid REFERENCES public.patients(id) ON DELETE SET NULL,
  candidate_masked     jsonb, -- the probe's masked view only: initials, birth year, masked CNIC
  last_find_result     text CHECK (last_find_result IN ('match', 'no_match', 'not_me')),
  find_attempts        int NOT NULL DEFAULT 0,
  not_me_count         int NOT NULL DEFAULT 0,
  no_identifier_reason text CHECK (no_identifier_reason IN
                         ('not_issued_yet', 'child_without_bform', 'lost_or_expired', 'will_show_at_visit')),
  last_step            text,
  version              int NOT NULL DEFAULT 1,
  created_at           timestamptz NOT NULL DEFAULT now(),
  updated_at           timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE authz.patient_onboarding_state ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.patient_onboarding_state FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.patient_onboarding_state FROM PUBLIC, anon, authenticated;
CREATE INDEX IF NOT EXISTS idx_onboarding_state_deferred ON authz.patient_onboarding_state (patient_id)
  WHERE status = 'deferred';
DROP TRIGGER IF EXISTS patient_onboarding_state_audit ON authz.patient_onboarding_state;
CREATE TRIGGER patient_onboarding_state_audit AFTER INSERT OR UPDATE OR DELETE ON authz.patient_onboarding_state
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ── authz.claim_assist_requests ────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS authz.claim_assist_requests (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id        uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  patient_id     uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  kind           text NOT NULL CHECK (kind IN ('in_person', 'otp')),
  status         text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'completed', 'cancelled', 'expired')),
  facility_id    uuid REFERENCES public.facilities(id),
  otp_hash       bytea,         -- authz.claim_code_hash(code): the claim-code pepper, never the CNIC one
  otp_expires_at timestamptz,
  otp_attempts   int NOT NULL DEFAULT 0,
  completed_by   uuid REFERENCES auth.users(id),
  evidence       jsonb,         -- { documents_seen: [...], photo_match: bool } only; no PHI
  request_id     uuid NOT NULL,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  CHECK (kind = 'otp' OR (otp_hash IS NULL AND otp_expires_at IS NULL)),
  CHECK (kind = 'in_person' OR (otp_hash IS NOT NULL AND otp_expires_at IS NOT NULL)),
  CHECK (status <> 'completed' OR kind = 'otp' OR (completed_by IS NOT NULL AND facility_id IS NOT NULL AND evidence IS NOT NULL))
);
ALTER TABLE authz.claim_assist_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.claim_assist_requests FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.claim_assist_requests FROM PUBLIC, anon, authenticated;
CREATE INDEX IF NOT EXISTS idx_claim_assist_pending ON authz.claim_assist_requests (patient_id, created_at)
  WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS idx_claim_assist_user ON authz.claim_assist_requests (user_id, created_at DESC);
DROP TRIGGER IF EXISTS claim_assist_requests_audit ON authz.claim_assist_requests;
CREATE TRIGGER claim_assist_requests_audit AFTER INSERT OR UPDATE OR DELETE ON authz.claim_assist_requests
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ── Idempotency receipts: a replay of (caller, request id) returns the first answer. ──────────
CREATE TABLE IF NOT EXISTS authz.onboarding_request_receipts (
  actor_uid  uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  request_id uuid NOT NULL,
  rpc        text NOT NULL,
  response   jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (actor_uid, request_id)
);
ALTER TABLE authz.onboarding_request_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.onboarding_request_receipts FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.onboarding_request_receipts FROM PUBLIC, anon, authenticated;
-- No audit trigger: a replay receipt; every state change it records is audited on its own table.

CREATE OR REPLACE FUNCTION authz.onboarding_receipt(p_rpc text, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v jsonb;
BEGIN
  IF p_request_id IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('wave13-t1:' || (SELECT auth.uid()) || ':' || p_request_id, 0));
  SELECT r.response INTO v FROM authz.onboarding_request_receipts r
  WHERE r.actor_uid = (SELECT auth.uid()) AND r.request_id = p_request_id AND r.rpc = p_rpc;
  RETURN v;
END $$;
REVOKE ALL ON FUNCTION authz.onboarding_receipt(text, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.onboarding_store_receipt(p_rpc text, p_request_id uuid, p_response jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  INSERT INTO authz.onboarding_request_receipts (actor_uid, request_id, rpc, response)
  VALUES ((SELECT auth.uid()), p_request_id, p_rpc, p_response)
  ON CONFLICT (actor_uid, request_id) DO NOTHING;
  RETURN p_response;
END $$;
REVOKE ALL ON FUNCTION authz.onboarding_store_receipt(text, uuid, jsonb) FROM PUBLIC, anon, authenticated;

-- ── Minimum identity: name, date of birth, sex, phone, and an ID document or a "no ID yet" reason.
CREATE OR REPLACE FUNCTION authz.onboarding_has_minimum_identity(p_uid uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_ok boolean;
BEGIN
  SELECT (nullif(btrim(p.given_name), '') IS NOT NULL
          AND nullif(btrim(p.family_name), '') IS NOT NULL
          AND p.birth_date IS NOT NULL
          AND nullif(btrim(p.gender), '') IS NOT NULL
          AND p.phone IS NOT NULL
          AND (EXISTS (SELECT 1 FROM public.patient_identifiers pi WHERE pi.patient_id = p.id)
               OR EXISTS (SELECT 1 FROM authz.patient_onboarding_state s
                          WHERE s.user_id = p_uid AND s.no_identifier_reason IS NOT NULL)))
  INTO v_ok
  FROM public.patients p WHERE p.user_id = p_uid AND p.merged_into IS NULL;
  RETURN coalesce(v_ok, false);
END $$;
REVOKE ALL ON FUNCTION authz.onboarding_has_minimum_identity(uuid) FROM PUBLIC, anon, authenticated;

-- ── Intake status is Track 2's. Read its tables only when they exist, so this migration does not
-- depend on 262 being applied (tracks build in parallel). shortcut: dynamic SQL keyed on the
-- contract's table names; replace with a direct read once 262 is merged everywhere.
CREATE OR REPLACE FUNCTION authz.onboarding_intake_status(p_patient_id uuid)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v boolean;
BEGIN
  IF p_patient_id IS NULL THEN RETURN 'not_started'; END IF;
  IF to_regclass('public.patient_intake_submissions') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM public.patient_intake_submissions WHERE patient_id = $1)' INTO v USING p_patient_id;
    IF v THEN RETURN 'submitted'; END IF;
  END IF;
  IF to_regclass('authz.patient_intake_progress') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM authz.patient_intake_progress WHERE patient_id = $1 AND status <> ''not_started'')' INTO v USING p_patient_id;
    IF v THEN RETURN 'in_progress'; END IF;
    RETURN 'not_started';
  END IF;
  RETURN 'unavailable';
END $$;
REVOKE ALL ON FUNCTION authz.onboarding_intake_status(uuid) FROM PUBLIC, anon, authenticated;

-- ── Sync: create the row on first contact and close states whose outcome already happened.
-- Accounts that already had a linked patient row before this wave start (and stay) 'completed'.
CREATE OR REPLACE FUNCTION authz.onboarding_sync(p_uid uuid)
RETURNS authz.patient_onboarding_state LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_state   authz.patient_onboarding_state;
  v_patient uuid;
BEGIN
  SELECT p.id INTO v_patient FROM public.patients p WHERE p.user_id = p_uid AND p.merged_into IS NULL;

  INSERT INTO authz.patient_onboarding_state (user_id, status, patient_id, last_step)
  VALUES (p_uid,
          CASE WHEN v_patient IS NOT NULL THEN 'completed' ELSE 'not_started' END,
          v_patient,
          CASE WHEN v_patient IS NOT NULL THEN 'existing_account' END)
  ON CONFLICT (user_id) DO NOTHING;

  SELECT * INTO v_state FROM authz.patient_onboarding_state WHERE user_id = p_uid FOR UPDATE;

  IF v_state.status NOT IN ('completed') AND v_patient IS NOT NULL AND (
       v_state.path = 'claim'
       OR (v_state.path IN ('self_onboard', 'defer_to_clinician')
           AND authz.onboarding_intake_status(v_patient) = 'submitted')
     ) THEN
    UPDATE authz.patient_onboarding_state
    SET status = 'completed', patient_id = v_patient, candidate_patient_id = NULL, candidate_masked = NULL,
        version = version + 1, updated_at = now()
    WHERE user_id = p_uid
    RETURNING * INTO v_state;
  ELSIF v_patient IS NOT NULL AND v_state.patient_id IS DISTINCT FROM v_patient THEN
    UPDATE authz.patient_onboarding_state SET patient_id = v_patient, updated_at = now()
    WHERE user_id = p_uid RETURNING * INTO v_state;
  END IF;

  -- An OTP that ran out is closed here, so the next step falls back to the match screen.
  UPDATE authz.claim_assist_requests SET status = 'expired', updated_at = now()
  WHERE user_id = p_uid AND kind = 'otp' AND status = 'pending' AND otp_expires_at <= now();

  RETURN v_state;
END $$;
REVOKE ALL ON FUNCTION authz.onboarding_sync(uuid) FROM PUBLIC, anon, authenticated;

-- ── The state object every web and Flutter screen renders from (next_step is frozen in §3.1).
CREATE OR REPLACE FUNCTION authz.onboarding_state_json(p_uid uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  s          authz.patient_onboarding_state;
  v_patient  uuid;
  v_min      boolean;
  v_intake   text;
  v_assist   authz.claim_assist_requests;
  v_next     text;
BEGIN
  SELECT * INTO s FROM authz.patient_onboarding_state WHERE user_id = p_uid;
  SELECT p.id INTO v_patient FROM public.patients p WHERE p.user_id = p_uid AND p.merged_into IS NULL;
  v_min := authz.onboarding_has_minimum_identity(p_uid);
  v_intake := authz.onboarding_intake_status(v_patient);
  SELECT * INTO v_assist FROM authz.claim_assist_requests a
  WHERE a.user_id = p_uid AND a.status = 'pending' ORDER BY a.created_at DESC LIMIT 1;

  v_next := CASE
    WHEN s.status = 'completed' THEN 'done'
    WHEN v_assist.kind = 'in_person' THEN 'claim_in_person_pending'
    WHEN v_assist.kind = 'otp' THEN 'claim_with_otp'
    WHEN s.entry_answer IS NULL THEN 'answer_entry_question'
    WHEN s.candidate_patient_id IS NOT NULL THEN 'confirm_match'
    WHEN s.path = 'defer_to_clinician' THEN 'deferred_waiting_for_visit'
    WHEN s.path = 'self_onboard' AND NOT v_min THEN 'minimum_identity'
    WHEN s.path = 'self_onboard' THEN 'intake'
    WHEN s.path = 'claim' THEN 'find_record'
    WHEN s.entry_answer IN ('visited_before', 'not_sure') AND s.last_find_result IS NULL THEN 'find_record'
    ELSE 'choose_path'
  END;

  RETURN jsonb_build_object(
    'status',               s.status,
    'entry_answer',         s.entry_answer,
    'path',                 s.path,
    'patient_id',           v_patient,
    'has_patient_row',      v_patient IS NOT NULL,
    'has_minimum_identity', v_min,
    'intake_status',        v_intake,
    'pending_claim_assist', CASE WHEN v_assist.id IS NULL THEN NULL
                                 ELSE jsonb_build_object('kind', v_assist.kind, 'status', v_assist.status) END,
    'candidate',            CASE WHEN s.candidate_patient_id IS NULL THEN NULL
                                 ELSE jsonb_build_object('patient_id', s.candidate_patient_id, 'masked', s.candidate_masked) END,
    'next_step',            v_next,
    'version',              s.version
  );
END $$;
REVOKE ALL ON FUNCTION authz.onboarding_state_json(uuid) FROM PUBLIC, anon, authenticated;

-- Cancel any open claim help when the patient takes a different branch.
CREATE OR REPLACE FUNCTION authz.onboarding_cancel_assists(p_uid uuid, p_patient_id uuid DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  UPDATE authz.claim_assist_requests SET status = 'cancelled', updated_at = now()
  WHERE user_id = p_uid AND status = 'pending' AND (p_patient_id IS NULL OR patient_id = p_patient_id);
END $$;
REVOKE ALL ON FUNCTION authz.onboarding_cancel_assists(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- ── authz.link_account_to_patient: the link writes of api_claim_with_code (…0042), for the OTP
-- and in-person paths. Same guarded UPDATE of patients.user_id, same 'claimed' audit row; the
-- patient row ends identical whichever path linked it. An unused clinic code is retired as
-- 'expired' (it was not redeemed). Raises already_claimed when either side is already linked.
CREATE OR REPLACE FUNCTION authz.link_account_to_patient(p_uid uuid, p_patient_id uuid, p_method text, p_evidence jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_rows int;
BEGIN
  IF p_method NOT IN ('otp', 'in_person') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.patients WHERE user_id = p_uid) THEN
    RAISE EXCEPTION 'already_claimed' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.patients SET user_id = p_uid, updated_at = now()
  WHERE id = p_patient_id AND user_id IS NULL AND merged_into IS NULL;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN
    RAISE EXCEPTION 'already_claimed' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.patient_claim_codes SET status = 'expired'
  WHERE patient_id = p_patient_id AND status = 'active';

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES ((SELECT auth.uid()), (SELECT authz.current_role_at(NULL)), 'patients', p_patient_id, 'UPDATE',
          jsonb_build_object('op', 'claimed', 'method', p_method, 'linked_user', p_uid, 'evidence', p_evidence));

  INSERT INTO authz.patient_onboarding_state (user_id) VALUES (p_uid) ON CONFLICT (user_id) DO NOTHING;
  UPDATE authz.patient_onboarding_state
  SET path = 'claim', status = 'completed', patient_id = p_patient_id, candidate_patient_id = NULL,
      candidate_masked = NULL, last_step = 'claimed_' || p_method, version = version + 1, updated_at = now()
  WHERE user_id = p_uid;
END $$;
REVOKE ALL ON FUNCTION authz.link_account_to_patient(uuid, uuid, text, jsonb) FROM PUBLIC, anon, authenticated;

-- ── OTP delivery seam. shortcut: no SMS or WhatsApp sender exists (D-11, Meta activation), so
-- this returns false and the OTP path answers 'unavailable'. Replace the body when a sender lands.
CREATE OR REPLACE FUNCTION authz.deliver_claim_otp(p_patient_id uuid, p_code text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  RETURN false;
END $$;
REVOKE ALL ON FUNCTION authz.deliver_claim_otp(uuid, text) FROM PUBLIC, anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- Patient RPCs
-- ════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_my_onboarding_state()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_uid uuid := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  -- Read on every patient-portal page load (first-run check), so the budget is generous.
  PERFORM authz.rate_limit('onboarding_read', 1200, 3600);
  PERFORM authz.onboarding_sync(v_uid);
  RETURN authz.onboarding_state_json(v_uid);
END $$;
REVOKE ALL ON FUNCTION public.api_get_my_onboarding_state() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_onboarding_state() TO authenticated;

CREATE OR REPLACE FUNCTION public.api_set_onboarding_answer(p_entry_answer text, p_base_version int, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_receipt jsonb;
  s authz.patient_onboarding_state;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  IF p_entry_answer IS NULL OR p_entry_answer NOT IN ('visited_before', 'not_sure', 'never_visited') THEN
    RAISE EXCEPTION 'invalid_entry_answer' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('onboarding_write', 120, 3600);
  v_receipt := authz.onboarding_receipt('set_answer', p_request_id);
  IF v_receipt IS NOT NULL THEN RETURN v_receipt; END IF;

  s := authz.onboarding_sync(v_uid);
  IF p_base_version IS DISTINCT FROM s.version THEN
    RAISE EXCEPTION 'version_conflict' USING ERRCODE = 'P0001';
  END IF;
  -- Changing the first answer restarts the branch, but never after the account has a record.
  IF s.status = 'completed' OR s.patient_id IS NOT NULL THEN
    RAISE EXCEPTION 'illegal_onboarding_transition' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.onboarding_cancel_assists(v_uid);
  UPDATE authz.patient_onboarding_state
  SET entry_answer = p_entry_answer, path = NULL, status = 'in_progress',
      candidate_patient_id = NULL, candidate_masked = NULL, last_find_result = NULL,
      last_step = 'answer_entry_question', version = version + 1, updated_at = now()
  WHERE user_id = v_uid;

  RETURN authz.onboarding_store_receipt('set_answer', p_request_id, authz.onboarding_state_json(v_uid));
END $$;
REVOKE ALL ON FUNCTION public.api_set_onboarding_answer(text, int, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_set_onboarding_answer(text, int, uuid) TO authenticated;

-- p_no_identifier_reason is an additive, optional 4th argument (contract amendment requested in
-- VERIFICATION.md): minimum identity accepts "no ID yet" only with a stated reason, and the
-- frozen signature had nowhere to carry it. Three-argument callers are unaffected.
CREATE OR REPLACE FUNCTION public.api_choose_onboarding_path(
  p_path text, p_base_version int, p_request_id uuid, p_no_identifier_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_receipt jsonb;
  s authz.patient_onboarding_state;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  IF p_path IS NULL OR p_path NOT IN ('claim', 'self_onboard', 'defer_to_clinician') THEN
    RAISE EXCEPTION 'invalid_onboarding_path' USING ERRCODE = 'P0001';
  END IF;
  IF p_no_identifier_reason IS NOT NULL AND p_no_identifier_reason NOT IN
       ('not_issued_yet', 'child_without_bform', 'lost_or_expired', 'will_show_at_visit') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('onboarding_write', 120, 3600);
  v_receipt := authz.onboarding_receipt('choose_path', p_request_id);
  IF v_receipt IS NOT NULL THEN RETURN v_receipt; END IF;

  s := authz.onboarding_sync(v_uid);
  IF p_base_version IS DISTINCT FROM s.version THEN
    RAISE EXCEPTION 'version_conflict' USING ERRCODE = 'P0001';
  END IF;
  IF s.status = 'completed' OR s.entry_answer IS NULL THEN
    RAISE EXCEPTION 'illegal_onboarding_transition' USING ERRCODE = 'P0001';
  END IF;
  -- Claiming needs a "yes" or "not sure" answer and an account with no record of its own yet.
  IF p_path = 'claim' AND (s.entry_answer = 'never_visited' OR s.patient_id IS NOT NULL) THEN
    RAISE EXCEPTION 'illegal_onboarding_transition' USING ERRCODE = 'P0001';
  END IF;

  IF p_no_identifier_reason IS NOT NULL THEN
    UPDATE authz.patient_onboarding_state SET no_identifier_reason = p_no_identifier_reason WHERE user_id = v_uid;
  END IF;
  IF p_path = 'defer_to_clinician' AND NOT authz.onboarding_has_minimum_identity(v_uid) THEN
    RAISE EXCEPTION 'minimum_identity_required' USING ERRCODE = 'P0001';
  END IF;

  IF p_path <> 'claim' THEN
    PERFORM authz.onboarding_cancel_assists(v_uid);
  END IF;
  UPDATE authz.patient_onboarding_state
  SET path = p_path,
      status = CASE WHEN p_path = 'defer_to_clinician' THEN 'deferred' ELSE 'in_progress' END,
      candidate_patient_id = CASE WHEN p_path = 'claim' THEN candidate_patient_id END,
      candidate_masked = CASE WHEN p_path = 'claim' THEN candidate_masked END,
      last_step = 'choose_path', version = version + 1, updated_at = now()
  WHERE user_id = v_uid;

  RETURN authz.onboarding_store_receipt('choose_path', p_request_id, authz.onboarding_state_json(v_uid));
END $$;
REVOKE ALL ON FUNCTION public.api_choose_onboarding_path(text, int, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_choose_onboarding_path(text, int, uuid, text) TO authenticated;

-- ── api_find_clinic_record: the enumeration-safe face of api_probe_unclaimed_record. ────────────
CREATE OR REPLACE FUNCTION public.api_find_clinic_record(p_identifier text, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid     uuid := (SELECT auth.uid());
  v_digits  text := regexp_replace(coalesce(p_identifier, ''), '\D', '', 'g');
  v_receipt jsonb;
  v_probe   jsonb;
  v_masked  jsonb;
  v_limited boolean := false;
  s         authz.patient_onboarding_state;
  v_result  jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  -- Format only, before any lookup: a CNIC or B-form is 13 digits.
  IF length(v_digits) <> 13 THEN
    RAISE EXCEPTION 'invalid_identifier' USING ERRCODE = 'P0001';
  END IF;
  v_receipt := authz.onboarding_receipt('find_record', p_request_id);
  IF v_receipt IS NOT NULL THEN RETURN v_receipt; END IF;

  s := authz.onboarding_sync(v_uid);

  BEGIN
    PERFORM authz.rate_limit('onboarding_find', 20, 3600);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'rate_limited' THEN RAISE; END IF;
    v_limited := true;
  END;

  -- An account that already has its own record (or finished onboarding) cannot claim a second
  -- one here; it is told "no match", like every other non-match.
  IF NOT v_limited AND s.status <> 'completed' AND s.patient_id IS NULL THEN
    BEGIN
      v_probe := public.api_probe_unclaimed_record(v_digits);
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM <> 'rate_limited' THEN RAISE; END IF;
      v_limited := true;
      -- The probe's own PROBE audit row rolled back with its exception; write it again.
      INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, action, new_data)
      VALUES (v_uid, (SELECT authz.current_role_at(NULL)), 'patient_claim_codes', 'READ',
              jsonb_build_object('op', 'PROBE', 'window', date_trunc('minute', now()),
                                 'via', 'api_find_clinic_record', 'outcome', 'rate_limited'));
    END;
  END IF;

  IF v_probe IS NOT NULL AND v_probe ->> 'patient_id' IS NOT NULL THEN
    v_masked := jsonb_build_object(
      'initials', nullif(concat_ws(' ', v_probe ->> 'given_name_initial', v_probe ->> 'family_name_initial'), ''),
      'birth_year', (v_probe ->> 'birth_year')::int,
      'masked_identifier', v_probe ->> 'cnic_masked');
    UPDATE authz.patient_onboarding_state
    SET path = 'claim', status = 'in_progress', candidate_patient_id = (v_probe ->> 'patient_id')::uuid,
        candidate_masked = v_masked, last_find_result = 'match', find_attempts = find_attempts + 1,
        last_step = 'find_record', version = version + 1, updated_at = now()
    WHERE user_id = v_uid;
    v_result := jsonb_build_object('result', 'match', 'patient_id', (v_probe ->> 'patient_id')::uuid, 'masked', v_masked);
  ELSE
    UPDATE authz.patient_onboarding_state
    SET path = CASE WHEN path = 'claim' THEN NULL ELSE path END,
        status = CASE WHEN status = 'not_started' THEN 'in_progress' ELSE status END,
        candidate_patient_id = NULL, candidate_masked = NULL, last_find_result = 'no_match',
        find_attempts = find_attempts + 1, last_step = 'find_record', version = version + 1, updated_at = now()
    WHERE user_id = v_uid AND status <> 'completed';
    v_result := jsonb_build_object('result', 'no_match');
  END IF;

  RETURN authz.onboarding_store_receipt('find_record', p_request_id, v_result);
END $$;
REVOKE ALL ON FUNCTION public.api_find_clinic_record(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_find_clinic_record(text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_mark_record_not_me(p_patient_id uuid, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_receipt jsonb;
  s authz.patient_onboarding_state;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('onboarding_write', 120, 3600);
  v_receipt := authz.onboarding_receipt('not_me', p_request_id);
  IF v_receipt IS NOT NULL THEN RETURN v_receipt; END IF;

  s := authz.onboarding_sync(v_uid);
  IF p_patient_id IS NOT NULL AND s.candidate_patient_id = p_patient_id THEN
    PERFORM authz.onboarding_cancel_assists(v_uid, p_patient_id);
    UPDATE authz.patient_onboarding_state
    SET path = NULL, candidate_patient_id = NULL, candidate_masked = NULL, last_find_result = 'not_me',
        not_me_count = not_me_count + 1, last_step = 'not_me', version = version + 1, updated_at = now()
    WHERE user_id = v_uid;
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (v_uid, (SELECT authz.current_role_at(NULL)), 'patients', p_patient_id, 'READ',
            jsonb_build_object('op', 'claim_not_me'));
  END IF;
  RETURN authz.onboarding_store_receipt('not_me', p_request_id, jsonb_build_object('recorded', true));
END $$;
REVOKE ALL ON FUNCTION public.api_mark_record_not_me(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_mark_record_not_me(uuid, uuid) TO authenticated;

-- The candidate this caller found, still unclaimed; NULL otherwise (never says why).
CREATE OR REPLACE FUNCTION authz.onboarding_claimable_candidate(p_uid uuid, p_patient_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v uuid;
BEGIN
  SELECT s.candidate_patient_id INTO v
  FROM authz.patient_onboarding_state s
  JOIN public.patients p ON p.id = s.candidate_patient_id
  WHERE s.user_id = p_uid AND s.candidate_patient_id = p_patient_id AND s.status <> 'completed'
    AND p.user_id IS NULL AND p.merged_into IS NULL;
  RETURN v;
END $$;
REVOKE ALL ON FUNCTION authz.onboarding_claimable_candidate(uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_request_claim_otp(p_patient_id uuid, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_receipt jsonb;
  v_phone text;
  v_verified timestamptz;
  v_code text;
  v_rand bytea;
  v_expires timestamptz := now() + interval '10 minutes';
  v_unavailable constant jsonb := jsonb_build_object('result', 'unavailable', 'next', 'in_person');
  v_result jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('onboarding_write', 120, 3600);
  v_receipt := authz.onboarding_receipt('request_otp', p_request_id);
  IF v_receipt IS NOT NULL THEN RETURN v_receipt; END IF;
  PERFORM authz.onboarding_sync(v_uid);

  SELECT p.phone, p.phone_verified_at INTO v_phone, v_verified
  FROM public.patients p WHERE p.id = authz.onboarding_claimable_candidate(v_uid, p_patient_id);

  IF NOT authz.feature_enabled('claim_otp') OR v_phone IS NULL OR v_verified IS NULL
     -- Three wrong codes for this record lock the OTP path for a day; the desk is the way on.
     OR EXISTS (SELECT 1 FROM authz.claim_assist_requests a
                WHERE a.user_id = v_uid AND a.patient_id = p_patient_id AND a.kind = 'otp'
                  AND a.otp_attempts >= 3 AND a.created_at > now() - interval '24 hours') THEN
    RETURN authz.onboarding_store_receipt('request_otp', p_request_id, v_unavailable);
  END IF;

  -- Only reached when a code would actually be sent, so a first request never sees this limit.
  PERFORM authz.rate_limit('claim_otp_send', 3, 3600);

  v_rand := extensions.gen_random_bytes(3);
  v_code := lpad((((get_byte(v_rand, 0) * 65536) + (get_byte(v_rand, 1) * 256) + get_byte(v_rand, 2)) % 1000000)::text, 6, '0');

  IF NOT authz.deliver_claim_otp(p_patient_id, v_code) THEN
    RETURN authz.onboarding_store_receipt('request_otp', p_request_id, v_unavailable);
  END IF;

  PERFORM authz.onboarding_cancel_assists(v_uid);
  INSERT INTO authz.claim_assist_requests (user_id, patient_id, kind, otp_hash, otp_expires_at, request_id)
  VALUES (v_uid, p_patient_id, 'otp', authz.claim_code_hash(v_code), v_expires, p_request_id);
  UPDATE authz.patient_onboarding_state SET last_step = 'claim_with_otp', version = version + 1, updated_at = now()
  WHERE user_id = v_uid;

  v_result := jsonb_build_object('result', 'sent',
    'phone_hint', '••• •• ' || right(regexp_replace(v_phone, '\D', '', 'g'), 2),
    'expires_at', v_expires);
  RETURN authz.onboarding_store_receipt('request_otp', p_request_id, v_result);
END $$;
REVOKE ALL ON FUNCTION public.api_request_claim_otp(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_request_claim_otp(uuid, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_claim_with_otp(p_patient_id uuid, p_code text, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_receipt jsonb;
  a authz.claim_assist_requests;
  v_result jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('onboarding_write', 120, 3600);
  v_receipt := authz.onboarding_receipt('claim_otp', p_request_id);
  IF v_receipt IS NOT NULL THEN RETURN v_receipt; END IF;

  SELECT * INTO a FROM authz.claim_assist_requests r
  WHERE r.user_id = v_uid AND r.patient_id = p_patient_id AND r.kind = 'otp' AND r.status = 'pending'
  ORDER BY r.created_at DESC LIMIT 1 FOR UPDATE;

  IF a.id IS NULL OR authz.onboarding_claimable_candidate(v_uid, p_patient_id) IS NULL THEN
    RETURN authz.onboarding_store_receipt('claim_otp', p_request_id,
      jsonb_build_object('linked', false, 'status', 'invalid_code'));
  END IF;
  IF a.otp_expires_at <= now() THEN
    RAISE EXCEPTION 'otp_expired' USING ERRCODE = 'P0001';
  END IF;

  IF a.otp_hash IS DISTINCT FROM authz.claim_code_hash(btrim(coalesce(p_code, ''))) THEN
    -- Wrong code: the attempt is persisted (RETURN, never RAISE, as in …0042), and the third
    -- wrong code closes this OTP and reaches the same audited admin-review terminal.
    UPDATE authz.claim_assist_requests
    SET otp_attempts = otp_attempts + 1,
        status = CASE WHEN otp_attempts + 1 >= 3 THEN 'cancelled' ELSE status END,
        updated_at = now()
    WHERE id = a.id;
    IF a.otp_attempts + 1 >= 3 THEN
      PERFORM authz.record_security_event('claim_admin_review',
        jsonb_build_object('patient_id', p_patient_id, 'claim_assist_id', a.id, 'method', 'otp'), NULL, v_uid);
      v_result := jsonb_build_object('linked', false, 'status', 'locked_admin_review');
    ELSE
      v_result := jsonb_build_object('linked', false, 'status', 'invalid_code');
    END IF;
    RETURN authz.onboarding_store_receipt('claim_otp', p_request_id, v_result);
  END IF;

  PERFORM authz.link_account_to_patient(v_uid, p_patient_id, 'otp', jsonb_build_object('claim_assist_id', a.id));
  UPDATE authz.claim_assist_requests SET status = 'completed', updated_at = now() WHERE id = a.id;
  RETURN authz.onboarding_store_receipt('claim_otp', p_request_id,
    jsonb_build_object('linked', true, 'patient_id', p_patient_id));
END $$;
REVOKE ALL ON FUNCTION public.api_claim_with_otp(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_claim_with_otp(uuid, text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_request_in_person_claim(p_patient_id uuid, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_receipt jsonb;
  v_id uuid;
  v_result jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('onboarding_write', 120, 3600);
  v_receipt := authz.onboarding_receipt('in_person', p_request_id);
  IF v_receipt IS NOT NULL THEN RETURN v_receipt; END IF;
  PERFORM authz.onboarding_sync(v_uid);

  IF authz.onboarding_claimable_candidate(v_uid, p_patient_id) IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT a.id INTO v_id FROM authz.claim_assist_requests a
  WHERE a.user_id = v_uid AND a.patient_id = p_patient_id AND a.kind = 'in_person' AND a.status = 'pending';
  IF v_id IS NULL THEN
    PERFORM authz.onboarding_cancel_assists(v_uid);
    INSERT INTO authz.claim_assist_requests (user_id, patient_id, kind, request_id)
    VALUES (v_uid, p_patient_id, 'in_person', p_request_id) RETURNING id INTO v_id;
    UPDATE authz.patient_onboarding_state SET last_step = 'claim_in_person_pending', version = version + 1, updated_at = now()
    WHERE user_id = v_uid;
  END IF;

  v_result := jsonb_build_object('claim_assist_id', v_id, 'status', 'pending',
                                 'what_to_bring', jsonb_build_array('cnic_original'));
  RETURN authz.onboarding_store_receipt('in_person', p_request_id, v_result);
END $$;
REVOKE ALL ON FUNCTION public.api_request_in_person_claim(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_request_in_person_claim(uuid, uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- Reception RPCs (D-10: reception or clinic admin at the facility that holds the record)
-- "Reception" is not a role here: it is patient.register or encounter.write at the facility, the
-- same test api_register_patient uses (…0199). No aal2 step: reception registration has none.
-- ════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.can_complete_claims_at(p_facility_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  RETURN p_facility_id IS NOT NULL
     AND (SELECT authz.is_active((SELECT auth.uid())))
     AND ((SELECT authz.has_permission('patient.register', p_facility_id))
          OR (SELECT authz.has_permission('encounter.write', p_facility_id)));
END $$;
REVOKE ALL ON FUNCTION authz.can_complete_claims_at(uuid) FROM PUBLIC, anon, authenticated;

-- A record is in a facility's scope when that facility registered it or it has an appointment there.
CREATE OR REPLACE FUNCTION authz.claim_patient_in_facility(p_patient_id uuid, p_facility_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.patients p WHERE p.id = p_patient_id AND p.managing_organization = p_facility_id)
      OR EXISTS (SELECT 1 FROM public.appointments ap WHERE ap.patient_id = p_patient_id AND ap.organization_id = p_facility_id);
$$;
REVOKE ALL ON FUNCTION authz.claim_patient_in_facility(uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_list_pending_in_person_claims(p_facility_id uuid, p_cursor text DEFAULT NULL, p_limit int DEFAULT 25)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_limit int := least(greatest(coalesce(p_limit, 25), 1), 100);
  v_after_ts timestamptz;
  v_after_id uuid;
  v_rows jsonb;
  v_items jsonb;
  v_next text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  IF NOT authz.can_complete_claims_at(p_facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('reception_claims_read', 600, 3600);
  IF p_cursor IS NOT NULL THEN
    BEGIN
      v_after_ts := split_part(p_cursor, '|', 1)::timestamptz;
      v_after_id := split_part(p_cursor, '|', 2)::uuid;
    EXCEPTION WHEN others THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END;
  END IF;

  SELECT coalesce(jsonb_agg(r.item ORDER BY r.created_at, r.id), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT a.created_at, a.id, jsonb_build_object(
             'claim_assist_id', a.id, 'patient_id', a.patient_id, 'app_id', p.app_id,
             'display_name_masked', nullif(concat_ws(' ', nullif(btrim(p.given_name), ''),
                 CASE WHEN nullif(btrim(p.family_name), '') IS NOT NULL THEN left(btrim(p.family_name), 1) || '.' END), ''),
             'requested_at', a.created_at) AS item
    FROM authz.claim_assist_requests a
    JOIN public.patients p ON p.id = a.patient_id
    WHERE a.kind = 'in_person' AND a.status = 'pending' AND p.user_id IS NULL AND p.merged_into IS NULL
      AND authz.claim_patient_in_facility(a.patient_id, p_facility_id)
      AND (v_after_ts IS NULL OR (a.created_at, a.id) > (v_after_ts, v_after_id))
    ORDER BY a.created_at, a.id
    LIMIT v_limit + 1
  ) r;
  v_items := v_rows;
  IF jsonb_array_length(v_rows) > v_limit THEN
    v_items := v_rows - v_limit;
    v_next := (v_rows -> (v_limit - 1) ->> 'requested_at') || '|' || (v_rows -> (v_limit - 1) ->> 'claim_assist_id');
  END IF;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(p_facility_id)), 'claim_assist_requests', 'READ',
          jsonb_build_object('op', 'list_pending_in_person_claims', 'facility_id', p_facility_id,
                             'count', jsonb_array_length(v_items)));

  RETURN jsonb_build_object('items', v_items, 'next_cursor', v_next);
END $$;
REVOKE ALL ON FUNCTION public.api_list_pending_in_person_claims(uuid, text, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_pending_in_person_claims(uuid, text, int) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_complete_in_person_claim(
  p_claim_assist_id uuid, p_facility_id uuid, p_evidence jsonb, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_receipt jsonb;
  a authz.claim_assist_requests;
  v_docs jsonb := p_evidence -> 'documents_seen';
  v_evidence jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  IF NOT authz.can_complete_claims_at(p_facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('reception_claims_write', 120, 3600);
  v_receipt := authz.onboarding_receipt('complete_in_person', p_request_id);
  IF v_receipt IS NOT NULL THEN RETURN v_receipt; END IF;

  SELECT * INTO a FROM authz.claim_assist_requests WHERE id = p_claim_assist_id FOR UPDATE;
  IF a.id IS NULL OR a.kind <> 'in_person' OR a.status <> 'pending' THEN
    RAISE EXCEPTION 'claim_assist_not_pending' USING ERRCODE = 'P0001';
  END IF;
  IF a.user_id = v_uid OR NOT authz.claim_patient_in_facility(a.patient_id, p_facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Evidence: at least one original document seen and a photo match, nothing else kept.
  IF jsonb_typeof(v_docs) IS DISTINCT FROM 'array' OR jsonb_array_length(v_docs) = 0
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(v_docs) d
                WHERE jsonb_typeof(d) <> 'string' OR d #>> '{}' NOT IN ('cnic_original', 'b_form', 'passport'))
     OR (p_evidence -> 'photo_match') IS DISTINCT FROM 'true'::jsonb THEN
    RAISE EXCEPTION 'evidence_required' USING ERRCODE = 'P0001';
  END IF;
  v_evidence := jsonb_build_object('documents_seen',
                  (SELECT jsonb_agg(DISTINCT d) FROM jsonb_array_elements(v_docs) d), 'photo_match', true);

  PERFORM authz.link_account_to_patient(a.user_id, a.patient_id, 'in_person',
    v_evidence || jsonb_build_object('facility_id', p_facility_id, 'claim_assist_id', a.id));
  UPDATE authz.claim_assist_requests
  SET status = 'completed', facility_id = p_facility_id, completed_by = v_uid, evidence = v_evidence, updated_at = now()
  WHERE id = a.id;

  RETURN authz.onboarding_store_receipt('complete_in_person', p_request_id,
    jsonb_build_object('linked', true, 'patient_id', a.patient_id));
END $$;
REVOKE ALL ON FUNCTION public.api_complete_in_person_claim(uuid, uuid, jsonb, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_complete_in_person_claim(uuid, uuid, jsonb, uuid) TO authenticated;
