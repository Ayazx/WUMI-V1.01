-- ── wave-13 prelude v1 (frozen in WAVE13-CONTRACTS.md §2; do not edit in a track) ──
CREATE TABLE IF NOT EXISTS authz.feature_flags (
  id          uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  key         text PRIMARY KEY CHECK (key ~ '^[a-z][a-z0-9_]{2,62}$'),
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

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- Wave 13 · Track 3 — solo-practice specialist registration and verification
-- Contract: WAVE13-CONTRACTS.md §3.3 (frozen). Master prompt §8.
--
-- What this builds
--   * A specialist doctor or dentist who runs their own clinic signs up as a pending `doctor` request,
--     uploads credential documents to a private bucket, and submits their PMDC registration and at
--     least one PMDC Appendix III specialty, each with its qualification evidence.
--   * A platform super-admin on an aal2 session reviews: start_review, request_info, approve, reject,
--     suspend, reinstate. Approval needs recorded register evidence (register URL, screenshot, status and
--     validity date seen, name match, per-specialty check, attestation). Specialties are approved one by
--     one; an unverified specialty is dropped; if none remain the request goes to needs_info.
--   * Approval atomically: activates the coarse role, creates the practitioners row
--     (identifier_system urn:wumi:pmdc-registration), writes the verified specialties, and provisions the
--     solo practice behind the scenes: one organizations row (kind 'solo_practice', no legal registration
--     number), one facilities row ('clinic' or 'dental'), ONE facility_memberships row with role 'doctor'
--     and facility-scoped permission-override grants for the practice-admin permissions, dental
--     enablement for dentists, and a draft public profile.
--   * Profile and practice-details editing with compare-and-set versions, a PMDC Code of Ethics reg. 31
--     word list, submission into moderation (T4 publishes), and a daily credential-expiry sweep.
--
-- Decisions recorded here (see docs/wave13/track3/VERIFICATION.md for the full list)
--   * One membership row only: authz.has_permission picks a single membership with LIMIT 1, so a second
--     clinic_admin row at the same facility would make permissions non-deterministic (contract §3.3).
--   * Credential documents live in authz.practitioner_credential_documents + private bucket
--     `practitioner-credentials` (public.attachments is patient-only). Postgres cannot sign storage URLs
--     (there is no storage.create_signed_url SQL function, …0053 header), so the review RPC returns
--     bucket + path after its authority check and the web server signs them for 5 minutes with the
--     reviewer's own session; the storage SELECT policy admits only the uploader and aal2 super-admins.
--   * The tenant writes (facility_memberships, practitioner_availability, practitioner_specialties) happen
--     inside authz.* helpers, never in an api_* body, because the practice's tenant is CREATED here, not
--     chosen by the caller (tenant_rpc_gate_test.sql rule (a)/(b) does not apply to a helper).
--   * public.practitioners loses its client UPDATE grant: suspension relies on practitioners.active, and
--     the …0029 self-update policy let a practitioner flip it back. No web or Flutter code writes the table.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- ── 0. Flags (contract §6) ──────────────────────────────────────────────────────────────────────────
INSERT INTO authz.feature_flags (key, enabled, description) VALUES
  ('practitioner_two_person_approval', false,
   'Practitioner verification approval needs a second, different super-admin (D-4; built but off).')
ON CONFLICT (key) DO NOTHING;

-- ── 1. Practice record: organizations.kind + relaxed legal registration (contract §3.3) ──────────────
ALTER TABLE public.organizations
  ADD COLUMN IF NOT EXISTS kind text NOT NULL DEFAULT 'facility_group';
ALTER TABLE public.organizations DROP CONSTRAINT IF EXISTS organizations_kind_chk;
ALTER TABLE public.organizations
  ADD CONSTRAINT organizations_kind_chk CHECK (kind IN ('facility_group', 'solo_practice'));
ALTER TABLE public.organizations ALTER COLUMN legal_registration_no DROP NOT NULL;
ALTER TABLE public.organizations DROP CONSTRAINT IF EXISTS organizations_legal_registration_chk;
ALTER TABLE public.organizations
  ADD CONSTRAINT organizations_legal_registration_chk
  CHECK (kind = 'solo_practice' OR legal_registration_no IS NOT NULL);

-- Suspension relies on practitioners.active; no client path may flip it (see header).
REVOKE UPDATE ON public.practitioners FROM authenticated;

-- ── 2. Tables ──────────────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS authz.practitioner_verification_requests (
  id                      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id                 uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  practice_type           text NOT NULL CHECK (practice_type IN ('medical', 'dental')),
  pmdc_registration_no    text NOT NULL CHECK (pmdc_registration_no ~ '^[0-9]{3,7}(-[0-9A-Z]{1,3}){0,2}$'),
  registration_category   text NOT NULL CHECK (registration_category IN ('full', 'permanent', 'temporary')),
  name_on_register        text NOT NULL CHECK (length(btrim(name_on_register)) BETWEEN 3 AND 120),
  father_name_on_register text CHECK (father_name_on_register IS NULL OR length(btrim(father_name_on_register)) BETWEEN 3 AND 120),
  cnic_blind_index        bytea NOT NULL,          -- HMAC only; the CNIC itself is never stored
  specialty_codes         text[] NOT NULL CHECK (cardinality(specialty_codes) BETWEEN 1 AND 5),
  specialty_claims        jsonb NOT NULL CHECK (jsonb_typeof(specialty_claims) = 'array'),
  degree_claims           jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(degree_claims) = 'array'),
  document_ids            uuid[] NOT NULL DEFAULT ARRAY[]::uuid[],
  status                  text NOT NULL DEFAULT 'submitted' CHECK (status IN
                            ('submitted', 'in_review', 'needs_info', 'approved', 'rejected', 'suspended', 'expired')),
  reviewer_id             uuid REFERENCES auth.users(id),
  second_reviewer_id      uuid REFERENCES auth.users(id),
  first_approval_by       uuid REFERENCES auth.users(id),
  first_approval_evidence jsonb,
  evidence                jsonb,
  verified_specialty_codes text[] NOT NULL DEFAULT ARRAY[]::text[],
  decision_reason         text CHECK (decision_reason IS NULL OR length(decision_reason) <= 500),
  expires_at              date,                    -- PMDC validity date read off the register by the reviewer
  expiry_warning_days     smallint CHECK (expiry_warning_days IN (60, 30, 7)),
  decided_at              timestamptz,
  practitioner_id         uuid REFERENCES public.practitioners(id),
  org_group_id            uuid REFERENCES public.organizations(id),
  facility_id             uuid REFERENCES public.facilities(id),
  submitted_at            timestamptz NOT NULL DEFAULT now(),
  updated_at              timestamptz NOT NULL DEFAULT now(),
  CHECK (reviewer_id IS NULL OR reviewer_id <> user_id),
  CHECK (second_reviewer_id IS NULL OR (second_reviewer_id <> user_id AND second_reviewer_id <> first_approval_by)),
  CHECK (first_approval_by IS NULL OR first_approval_by <> user_id),
  CHECK (status NOT IN ('approved', 'suspended', 'expired')
         OR (practitioner_id IS NOT NULL AND facility_id IS NOT NULL AND expires_at IS NOT NULL
             AND cardinality(verified_specialty_codes) >= 1))
);
-- One live request per person: a rejected or expired request may be followed by a new one.
CREATE UNIQUE INDEX IF NOT EXISTS uq_practitioner_verification_open
  ON authz.practitioner_verification_requests (user_id) WHERE status NOT IN ('rejected', 'expired');
CREATE INDEX IF NOT EXISTS idx_practitioner_verification_queue
  ON authz.practitioner_verification_requests (status, submitted_at, id);
CREATE INDEX IF NOT EXISTS idx_practitioner_verification_expiry
  ON authz.practitioner_verification_requests (expires_at) WHERE status = 'approved';
ALTER TABLE authz.practitioner_verification_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.practitioner_verification_requests FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.practitioner_verification_requests FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS practitioner_verification_requests_audit ON authz.practitioner_verification_requests;
CREATE TRIGGER practitioner_verification_requests_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.practitioner_verification_requests
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- Every review decision, with the evidence the reviewer recorded at that moment.
CREATE TABLE IF NOT EXISTS authz.practitioner_verification_events (
  id                      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  verification_request_id uuid NOT NULL REFERENCES authz.practitioner_verification_requests(id) ON DELETE CASCADE,
  actor_uid               uuid NOT NULL REFERENCES auth.users(id),
  decision                text NOT NULL CHECK (decision IN
                            ('submit', 'resubmit', 'start_review', 'request_info', 'approve', 'approve_first',
                             'reject', 'suspend', 'reinstate', 'expire', 'no_verified_specialty')),
  from_status             text,
  to_status               text NOT NULL,
  evidence                jsonb,
  reason                  text,
  created_at              timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_practitioner_verification_events_request
  ON authz.practitioner_verification_events (verification_request_id, created_at);
ALTER TABLE authz.practitioner_verification_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.practitioner_verification_events FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.practitioner_verification_events FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS practitioner_verification_events_audit ON authz.practitioner_verification_events;
CREATE TRIGGER practitioner_verification_events_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.practitioner_verification_events
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE TABLE IF NOT EXISTS authz.practitioner_credential_documents (
  id                      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  verification_request_id uuid REFERENCES authz.practitioner_verification_requests(id) ON DELETE SET NULL,
  kind                    text NOT NULL CHECK (kind IN ('pmdc_certificate', 'degree', 'specialty_certificate',
                            'cnic_front', 'cnic_back', 'practice_photo', 'register_screenshot')),
  storage_path            text NOT NULL UNIQUE,
  sha256                  text CHECK (sha256 IS NULL OR sha256 ~ '^[0-9a-f]{64}$'),
  mime                    text NOT NULL CHECK (mime IN ('application/pdf', 'image/jpeg', 'image/png', 'image/webp')),
  size_bytes              bigint NOT NULL CHECK (size_bytes BETWEEN 1 AND 10485760),
  uploaded_by             uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  created_at              timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_practitioner_credential_documents_owner
  ON authz.practitioner_credential_documents (uploaded_by, created_at DESC);
ALTER TABLE authz.practitioner_credential_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.practitioner_credential_documents FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.practitioner_credential_documents FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS practitioner_credential_documents_audit ON authz.practitioner_credential_documents;
CREATE TRIGGER practitioner_credential_documents_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.practitioner_credential_documents
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- Idempotency ledger for every Track-3 write: (actor, request id) → the result the first call returned.
CREATE TABLE IF NOT EXISTS authz.practitioner_onboarding_requests (
  id         uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,   -- authz.audit_row() reads NEW.id
  actor_uid  uuid NOT NULL,
  request_id uuid NOT NULL,
  rpc        text NOT NULL,
  result     jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (actor_uid, request_id)
);
ALTER TABLE authz.practitioner_onboarding_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.practitioner_onboarding_requests FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.practitioner_onboarding_requests FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS practitioner_onboarding_requests_audit ON authz.practitioner_onboarding_requests;
CREATE TRIGGER practitioner_onboarding_requests_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.practitioner_onboarding_requests
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- Public profile (column names agreed with Track 4, which reads them inside its definer RPCs).
CREATE TABLE IF NOT EXISTS public.practitioner_profiles (
  practitioner_id    uuid PRIMARY KEY REFERENCES public.practitioners(id) ON DELETE CASCADE,
  id                 uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,   -- authz.audit_row() reads NEW.id
  slug               text NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' AND length(slug) <= 80),
  display_name       text NOT NULL CHECK (length(btrim(display_name)) BETWEEN 3 AND 80),
  title              text NOT NULL DEFAULT 'Dr.' CHECK (title IN ('Dr.', 'Prof. Dr.', 'Assoc. Prof. Dr.', 'Asst. Prof. Dr.')),
  gender             text CHECK (gender IN ('female', 'male', 'other', 'prefer_not_to_say')),
  photo_path         text CHECK (photo_path IS NULL OR photo_path ~ '^practitioners/[0-9a-f-]{36}/[0-9a-f-]{36}\.webp$'),
  bio                text CHECK (bio IS NULL OR length(bio) <= 1200),   -- plain: public-only, moderated by T4
  languages          text[] NOT NULL DEFAULT ARRAY[]::text[] CHECK (cardinality(languages) <= 8),
  years_in_practice  integer CHECK (years_in_practice BETWEEN 0 AND 70),
  qualifications     jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(qualifications) = 'array'),
  consultation_modes text[] NOT NULL DEFAULT ARRAY[]::text[]
                       CHECK (consultation_modes <@ ARRAY['in_person', 'video', 'audio']::text[]),
  fee_minor          integer CHECK (fee_minor IS NULL OR fee_minor BETWEEN 0 AND 100000000),
  fee_currency       text NOT NULL DEFAULT 'PKR' CHECK (fee_currency = 'PKR'),
  show_fee           boolean,          -- NULL = not chosen (T4 resolves the default from its D-5 flag)
  fee_hidden_reason  text CHECK (fee_hidden_reason IS NULL OR length(btrim(fee_hidden_reason)) BETWEEN 5 AND 200),
  services           jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(services) = 'array'),
  publish_status     text NOT NULL DEFAULT 'draft'
                       CHECK (publish_status IN ('draft', 'pending_review', 'published', 'unpublished', 'suspended')),
  published_at       timestamptz,
  version            integer NOT NULL DEFAULT 1,
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  CHECK (show_fee IS DISTINCT FROM false OR fee_hidden_reason IS NOT NULL)
);
ALTER TABLE public.practitioner_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.practitioner_profiles FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.practitioner_profiles FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.practitioner_profiles TO authenticated;
DROP POLICY IF EXISTS p_practitioner_profiles_select_own ON public.practitioner_profiles;
CREATE POLICY p_practitioner_profiles_select_own ON public.practitioner_profiles
  FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.practitioners pr
                 WHERE pr.id = practitioner_profiles.practitioner_id AND pr.user_id = (SELECT auth.uid())));
DROP TRIGGER IF EXISTS practitioner_profiles_audit ON public.practitioner_profiles;
CREATE TRIGGER practitioner_profiles_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.practitioner_profiles
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
DROP TRIGGER IF EXISTS rate_limit_write ON public.practitioner_profiles;
CREATE TRIGGER rate_limit_write BEFORE INSERT OR UPDATE ON public.practitioner_profiles
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

-- Sweep ledger (the …0259 automation_worker_runs pattern, platform-wide instead of per facility).
CREATE TABLE IF NOT EXISTS authz.practitioner_credential_sweep_runs (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trigger_source text NOT NULL CHECK (trigger_source IN ('cron', 'manual')),
  dry_run        boolean NOT NULL,
  status         text NOT NULL CHECK (status IN ('succeeded', 'skipped_locked')),
  result         jsonb NOT NULL DEFAULT '{}'::jsonb,
  started_at     timestamptz NOT NULL,
  finished_at    timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE authz.practitioner_credential_sweep_runs ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.practitioner_credential_sweep_runs FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.practitioner_credential_sweep_runs FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS practitioner_credential_sweep_runs_audit ON authz.practitioner_credential_sweep_runs;
CREATE TRIGGER practitioner_credential_sweep_runs_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.practitioner_credential_sweep_runs
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ── 3. Storage buckets ─────────────────────────────────────────────────────────────────────────────
INSERT INTO storage.buckets (id, name, public) VALUES ('practitioner-credentials', 'practitioner-credentials', false)
ON CONFLICT (id) DO NOTHING;
INSERT INTO storage.buckets (id, name, public) VALUES ('directory-public', 'directory-public', true)
ON CONFLICT (id) DO NOTHING;

-- ── 4. Shared helpers ──────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION authz.is_platform_super_admin(p_uid uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  RETURN p_uid IS NOT NULL AND authz.is_active(p_uid) AND EXISTS (
    SELECT 1 FROM public.facility_memberships fm
    WHERE fm.user_id = p_uid AND fm.facility_id IS NULL AND fm.role = 'super_admin'
      AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now()));
END $$;
REVOKE ALL ON FUNCTION authz.is_platform_super_admin(uuid) FROM PUBLIC, anon, authenticated;

-- Reviewer guard: contract §3.3 names the refusal `aal2_required` (…0257's guard says mfa_required).
CREATE OR REPLACE FUNCTION authz.require_practitioner_reviewer()
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_uid uuid := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  IF NOT authz.is_platform_super_admin(v_uid) THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
  IF COALESCE(NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', '') <> 'aal2' THEN
    RAISE EXCEPTION 'aal2_required' USING ERRCODE = 'P0001';
  END IF;
  RETURN v_uid;
END $$;
REVOKE ALL ON FUNCTION authz.require_practitioner_reviewer() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.is_pending_practitioner(p_uid uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM authz.user_coarse_roles r
                 WHERE r.user_id = p_uid AND r.status = 'pending' AND r.requested_role = 'doctor');
$$;
REVOKE ALL ON FUNCTION authz.is_pending_practitioner(uuid) FROM PUBLIC, anon, authenticated;

-- Replay lookup: the stored result for this (caller, request id), or NULL. A request id reused for a
-- different RPC is refused rather than silently answered with another call's result.
CREATE OR REPLACE FUNCTION authz.t3_replay(p_rpc text, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_uid uuid := (SELECT auth.uid()); v_row authz.practitioner_onboarding_requests%ROWTYPE;
BEGIN
  IF p_request_id IS NULL THEN RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('wumi.t3|' || v_uid::text || '|' || p_request_id::text, 263));
  SELECT * INTO v_row FROM authz.practitioner_onboarding_requests r
  WHERE r.actor_uid = v_uid AND r.request_id = p_request_id;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF v_row.rpc <> p_rpc THEN RAISE EXCEPTION 'idempotency_conflict' USING ERRCODE = 'P0001'; END IF;
  RETURN v_row.result;
END $$;
REVOKE ALL ON FUNCTION authz.t3_replay(text, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.t3_remember(p_rpc text, p_request_id uuid, p_result jsonb)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  INSERT INTO authz.practitioner_onboarding_requests (actor_uid, request_id, rpc, result)
  VALUES ((SELECT auth.uid()), p_request_id, p_rpc, p_result);
  RETURN p_result;
END $$;
REVOKE ALL ON FUNCTION authz.t3_remember(text, uuid, jsonb) FROM PUBLIC, anon, authenticated;

-- Frozen dental specialty set (contract §3.3).
CREATE OR REPLACE FUNCTION authz.is_dental_specialty(p_code text)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT p_code IN ('family-dentistry', 'operative-dentistry', 'oral-oral-and-maxillofacial-surgery',
                    'orthodontics', 'periodontology', 'prosthodontics');
$$;
REVOKE ALL ON FUNCTION authz.is_dental_specialty(text) FROM PUBLIC, anon, authenticated;

-- PMDC Code of Ethics reg. 31 / 8(2) word list (RESEARCH.md Q6). Lower-cased whole-phrase matches.
-- shortcut: a fixed word list misses paraphrases; T4's human moderation is the backstop. Upgrade to a
-- reviewed table when a clinical reviewer (D-9) owns the list.
CREATE OR REPLACE FUNCTION authz.practitioner_copy_is_prohibited(p_text text)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT p_text IS NOT NULL AND lower(p_text) ~
    '(\mbest\M|\mno\.? ?1\M|number one|#1|\mtop[- ]rated\M|\mtop\M doctor|\mguarantee(d|s)?\M|\mcure(d|s)?\M|100 ?%|success rate|\mbetter than\M|\mcheapest\M|\mmost (experienced|trusted|famous)\M|\mleading\M|\mtestimonials?\M|\mpatients say\M|\mfive[- ]star\M|5[- ]star)';
$$;
REVOKE ALL ON FUNCTION authz.practitioner_copy_is_prohibited(text) FROM PUBLIC, anon, authenticated;

-- What the practitioner still has to do before their profile can go to moderation.
CREATE OR REPLACE FUNCTION authz.practitioner_setup_missing(p_request authz.practitioner_verification_requests)
RETURNS text[] LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_missing text[] := ARRAY[]::text[];
  v_fac public.facilities%ROWTYPE;
  v_prof public.practitioner_profiles%ROWTYPE;
BEGIN
  SELECT * INTO v_fac FROM public.facilities f WHERE f.id = p_request.facility_id;
  SELECT * INTO v_prof FROM public.practitioner_profiles p WHERE p.practitioner_id = p_request.practitioner_id;
  IF v_fac.address IS NULL OR NULLIF(v_fac.address ->> 'line1', '') IS NULL
     OR NULLIF(v_fac.address ->> 'city', '') IS NULL THEN
    v_missing := array_append(v_missing, 'practice');
  END IF;
  IF NOT authz.practitioner_takes_appointments(p_request.practitioner_id, p_request.facility_id) THEN
    v_missing := array_append(v_missing, 'hours');
  END IF;
  IF v_prof.practitioner_id IS NULL OR cardinality(v_prof.consultation_modes) = 0
     OR (v_prof.fee_minor IS NULL AND v_prof.show_fee IS DISTINCT FROM false) THEN
    v_missing := array_append(v_missing, 'fee_and_modes');
  END IF;
  IF v_prof.practitioner_id IS NULL OR jsonb_array_length(v_prof.services) = 0 THEN
    v_missing := array_append(v_missing, 'services');
  END IF;
  IF v_prof.practitioner_id IS NULL OR NULLIF(btrim(COALESCE(v_prof.bio, '')), '') IS NULL
     OR cardinality(v_prof.languages) = 0 THEN
    v_missing := array_append(v_missing, 'profile');
  END IF;
  RETURN v_missing;
END $$;
REVOKE ALL ON FUNCTION authz.practitioner_setup_missing(authz.practitioner_verification_requests) FROM PUBLIC, anon, authenticated;

-- ── 5. Specialty guard: a solo practitioner's specialties come only from PMDC verification ──────────
-- api_set_practitioner_specialties (…0118) lets a doctor self-declare. For a practitioner with a
-- Track-3 verification, only reviewer-verified codes may be (re)inserted; dropping one stays allowed.
CREATE OR REPLACE FUNCTION authz.guard_verified_practitioner_specialty()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_codes text[];
BEGIN
  IF current_setting('wumi.t3_provisioning', true) = 'on' THEN RETURN NEW; END IF;
  SELECT r.verified_specialty_codes INTO v_codes
  FROM authz.practitioner_verification_requests r
  WHERE r.practitioner_id = NEW.practitioner_id AND r.status IN ('approved', 'suspended', 'expired')
  ORDER BY r.decided_at DESC NULLS LAST LIMIT 1;
  IF FOUND AND NOT (NEW.specialty_code = ANY (v_codes)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION authz.guard_verified_practitioner_specialty() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS practitioner_specialties_verified_guard ON public.practitioner_specialties;
CREATE TRIGGER practitioner_specialties_verified_guard
  BEFORE INSERT OR UPDATE OF specialty_code ON public.practitioner_specialties
  FOR EACH ROW EXECUTE FUNCTION authz.guard_verified_practitioner_specialty();

-- ── 6. Provisioning (called only from api_review_practitioner_verification) ───────────────────────
CREATE OR REPLACE FUNCTION authz.provision_solo_practice(p_request_id uuid, p_reviewer uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  r authz.practitioner_verification_requests%ROWTYPE;
  v_prac uuid; v_org uuid; v_fac uuid; v_name text; v_given text; v_family text; v_slug text;
  v_qual text; v_perm text;
BEGIN
  SELECT * INTO r FROM authz.practitioner_verification_requests WHERE id = p_request_id FOR UPDATE;
  v_name := btrim(r.name_on_register);
  v_family := NULLIF(regexp_replace(v_name, '^.*\s', ''), v_name);
  v_given := CASE WHEN v_family IS NULL THEN v_name ELSE btrim(left(v_name, length(v_name) - length(v_family))) END;
  SELECT string_agg(DISTINCT c -> 'qualification' ->> 'degree', ', ') INTO v_qual
  FROM jsonb_array_elements(r.specialty_claims) c
  WHERE (c ->> 'code') = ANY (r.verified_specialty_codes);

  -- Role: one coarse row per user; the pending request becomes an active doctor.
  UPDATE authz.user_coarse_roles
     SET role = 'doctor', status = 'active', requested_role = NULL, role_request_reason = NULL,
         perm_version = perm_version + 1, updated_at = now()
   WHERE user_id = r.user_id;

  -- Practitioner row (may already exist if a clinic invited this doctor earlier).
  INSERT INTO public.practitioners (user_id, identifier_system, identifier_value, given_name, family_name,
                                    qualification, active)
  VALUES (r.user_id, 'urn:wumi:pmdc-registration', r.pmdc_registration_no, v_given, v_family, v_qual, true)
  ON CONFLICT (user_id) DO UPDATE
    SET identifier_system = EXCLUDED.identifier_system, identifier_value = EXCLUDED.identifier_value,
        given_name = COALESCE(public.practitioners.given_name, EXCLUDED.given_name),
        family_name = COALESCE(public.practitioners.family_name, EXCLUDED.family_name),
        qualification = EXCLUDED.qualification, active = true, updated_at = now()
  RETURNING id INTO v_prac;

  -- Verified specialties replace the set; the first verified code is primary.
  PERFORM set_config('wumi.t3_provisioning', 'on', true);
  DELETE FROM public.practitioner_specialties ps
   WHERE ps.practitioner_id = v_prac AND NOT (ps.specialty_code = ANY (r.verified_specialty_codes));
  INSERT INTO public.practitioner_specialties (practitioner_id, specialty_code, is_primary, created_by)
  SELECT v_prac, c, (ord = 1), p_reviewer
  FROM unnest(r.verified_specialty_codes) WITH ORDINALITY AS u(c, ord)
  ON CONFLICT (practitioner_id, specialty_code) DO UPDATE SET is_primary = EXCLUDED.is_primary;
  PERFORM set_config('wumi.t3_provisioning', 'off', true);

  -- Practice: exactly one org + facility per request, reused on replay or reinstatement.
  v_org := r.org_group_id;
  v_fac := r.facility_id;
  IF v_org IS NULL THEN
    INSERT INTO public.organizations (name, legal_registration_no, kind, verification_status, submitted_by,
                                      verified_by, verified_at)
    VALUES ('Practice of Dr. ' || v_name, NULL, 'solo_practice', 'verified', r.user_id, p_reviewer, now())
    RETURNING id INTO v_org;
  END IF;
  IF v_fac IS NULL THEN
    INSERT INTO public.facilities (name, type, status, booking_mode, organization_id)
    VALUES ('Practice of Dr. ' || v_name, CASE WHEN r.practice_type = 'dental' THEN 'dental' ELSE 'clinic' END,
            'active', 'appointments', v_org)
    RETURNING id INTO v_fac;
  END IF;

  INSERT INTO public.facility_memberships (user_id, facility_id, role)
  VALUES (r.user_id, v_fac, 'doctor')
  ON CONFLICT (user_id, facility_id, role) DO NOTHING;

  -- Practice-admin authority as facility-scoped grants, never a second membership row (contract §3.3).
  FOREACH v_perm IN ARRAY CASE WHEN r.practice_type = 'dental'
      THEN ARRAY['availability.write', 'staff.manage', 'billing.manage', 'dental.stock.manage']
      ELSE ARRAY['availability.write', 'staff.manage', 'billing.manage'] END LOOP
    INSERT INTO authz.user_permission_overrides (user_id, permission, effect, facility_id, granted_by)
    VALUES (r.user_id, v_perm, 'grant', v_fac, p_reviewer)
    ON CONFLICT (user_id, permission, COALESCE(facility_id, '00000000-0000-0000-0000-000000000000'::uuid))
    DO NOTHING;
  END LOOP;
  -- The practice's own public directory page (…000264, Track 4). Granted only once that permission
  -- exists in the catalogue, so this migration does not depend on a later one.
  INSERT INTO authz.user_permission_overrides (user_id, permission, effect, facility_id, granted_by)
  SELECT r.user_id, p.permission, 'grant', v_fac, p_reviewer
  FROM authz.permissions p WHERE p.permission = 'directory.profile.manage'
  ON CONFLICT (user_id, permission, COALESCE(facility_id, '00000000-0000-0000-0000-000000000000'::uuid))
  DO NOTHING;

  IF r.practice_type = 'dental' THEN
    INSERT INTO authz.dental_enabled_facilities (organization_id) VALUES (v_fac)
    ON CONFLICT (organization_id) DO NOTHING;
  END IF;

  v_slug := trim(BOTH '-' FROM regexp_replace(lower(v_name), '[^a-z0-9]+', '-', 'g'));
  v_slug := left(CASE WHEN v_slug = '' THEN 'practitioner' ELSE v_slug END, 60) || '-' || left(md5(v_prac::text), 6);
  INSERT INTO public.practitioner_profiles (practitioner_id, slug, display_name, qualifications)
  VALUES (v_prac, v_slug, left(v_name, 80),
          COALESCE((SELECT jsonb_agg(c -> 'qualification') FROM jsonb_array_elements(r.specialty_claims) c
                    WHERE (c ->> 'code') = ANY (r.verified_specialty_codes)), '[]'::jsonb))
  ON CONFLICT (practitioner_id) DO NOTHING;

  UPDATE authz.practitioner_verification_requests
     SET practitioner_id = v_prac, org_group_id = v_org, facility_id = v_fac, updated_at = now()
   WHERE id = p_request_id;

  RETURN jsonb_build_object('org_group_id', v_org, 'facility_id', v_fac, 'practitioner_id', v_prac);
END $$;
REVOKE ALL ON FUNCTION authz.provision_solo_practice(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- Suspension effects (contract §3.3): practitioner inactive, availability off, profile suspended.
-- Existing appointments are untouched; patients see practitioner_notice on their labels.
CREATE OR REPLACE FUNCTION authz.apply_practitioner_suspension(p_practitioner_id uuid, p_publish_status text)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  UPDATE public.practitioners SET active = false, updated_at = now() WHERE id = p_practitioner_id;
  UPDATE public.practitioner_availability SET active = false, updated_at = now()
   WHERE practitioner_id = p_practitioner_id AND active;
  UPDATE public.practitioner_profiles SET publish_status = p_publish_status, published_at = NULL,
         version = version + 1, updated_at = now()
   WHERE practitioner_id = p_practitioner_id;
END $$;
REVOKE ALL ON FUNCTION authz.apply_practitioner_suspension(uuid, text) FROM PUBLIC, anon, authenticated;

-- A suspended practitioner cannot switch their own hours back on (api_upsert_availability_template
-- lets a practitioner edit their own rules).
CREATE OR REPLACE FUNCTION authz.guard_inactive_practitioner_availability()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NEW.active AND EXISTS (SELECT 1 FROM public.practitioners pr WHERE pr.id = NEW.practitioner_id AND NOT pr.active) THEN
    RAISE EXCEPTION 'practitioner_not_verified' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION authz.guard_inactive_practitioner_availability() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS practitioner_availability_inactive_guard ON public.practitioner_availability;
CREATE TRIGGER practitioner_availability_inactive_guard
  BEFORE INSERT OR UPDATE OF active ON public.practitioner_availability
  FOR EACH ROW EXECUTE FUNCTION authz.guard_inactive_practitioner_availability();

-- ── 7. Applicant RPCs ──────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_get_my_practitioner_onboarding()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  r authz.practitioner_verification_requests%ROWTYPE;
  v_missing text[];
  v_setup text[];
  v_publish text;
  v_version int;
BEGIN
  PERFORM authz.rate_limit('practitioner_onboarding_read', 600, 3600);
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;

  SELECT * INTO r FROM authz.practitioner_verification_requests q
  WHERE q.user_id = v_uid ORDER BY (q.status NOT IN ('rejected', 'expired')) DESC, q.submitted_at DESC LIMIT 1;

  IF NOT FOUND THEN
    SELECT COALESCE(array_agg(k ORDER BY k), ARRAY[]::text[]) INTO v_missing
    FROM unnest(ARRAY['pmdc_certificate', 'degree', 'specialty_certificate']) k
    WHERE NOT EXISTS (SELECT 1 FROM authz.practitioner_credential_documents d
                      WHERE d.uploaded_by = v_uid AND d.kind = k AND d.verification_request_id IS NULL);
    RETURN jsonb_build_object(
      'status', 'not_started',
      'eligible', authz.is_pending_practitioner(v_uid),
      'missing', to_jsonb(v_missing || ARRAY['registration', 'specialty']),
      'setup_checklist', '[]'::jsonb);
  END IF;

  IF r.status IN ('approved', 'suspended', 'expired') AND r.practitioner_id IS NOT NULL THEN
    v_setup := authz.practitioner_setup_missing(r);
    SELECT p.publish_status, p.version INTO v_publish, v_version
    FROM public.practitioner_profiles p WHERE p.practitioner_id = r.practitioner_id;
  END IF;

  RETURN jsonb_build_object(
    'status', r.status,
    'practice_type', r.practice_type,
    'request_id', r.id,
    'eligible', authz.is_pending_practitioner(v_uid) OR r.status IN ('approved', 'suspended', 'expired'),
    'missing', CASE WHEN r.status = 'needs_info' THEN to_jsonb(ARRAY['reviewer_request']) ELSE '[]'::jsonb END,
    'submitted_at', r.submitted_at,
    'decided_at', r.decided_at,
    'decision_reason', CASE WHEN r.status IN ('needs_info', 'rejected', 'suspended') THEN r.decision_reason END,
    'expires_at', r.expires_at,
    'specialty_codes', to_jsonb(CASE WHEN r.status IN ('approved', 'suspended', 'expired')
                                     THEN r.verified_specialty_codes ELSE r.specialty_codes END),
    'practice', CASE WHEN r.facility_id IS NOT NULL THEN jsonb_build_object(
                  'org_group_id', r.org_group_id, 'facility_id', r.facility_id,
                  'practitioner_id', r.practitioner_id) END,
    'setup_checklist', CASE WHEN v_setup IS NULL THEN '[]'::jsonb ELSE (
        SELECT jsonb_agg(jsonb_build_object('key', k, 'done',
                 CASE WHEN k = 'publish' THEN v_publish IN ('pending_review', 'published')
                      ELSE NOT (k = ANY (v_setup)) END) ORDER BY ord)
        FROM unnest(ARRAY['practice', 'hours', 'fee_and_modes', 'services', 'profile', 'publish'])
             WITH ORDINALITY AS u(k, ord)) END,
    'profile_publish_status', v_publish,
    'profile_version', v_version);
END $$;
REVOKE ALL ON FUNCTION public.api_get_my_practitioner_onboarding() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_practitioner_onboarding() TO authenticated;

CREATE OR REPLACE FUNCTION public.api_create_credential_upload_target(
  p_kind text, p_mime text, p_size_bytes bigint, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_prior jsonb;
  v_id uuid := gen_random_uuid();
  v_path text;
  v_ext text;
  v_reviewer boolean;
BEGIN
  PERFORM authz.rate_limit('practitioner_credential_upload', 60, 3600);
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  v_prior := authz.t3_replay('api_create_credential_upload_target', p_request_id);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;

  IF p_kind IS NULL OR p_kind NOT IN ('pmdc_certificate', 'degree', 'specialty_certificate', 'cnic_front',
                                      'cnic_back', 'practice_photo', 'register_screenshot') THEN
    RAISE EXCEPTION 'invalid_document_kind' USING ERRCODE = 'P0001';
  END IF;
  -- The register screenshot is the reviewer's evidence; every other kind is the applicant's.
  IF p_kind = 'register_screenshot' THEN
    PERFORM authz.require_practitioner_reviewer();
  ELSIF NOT authz.is_pending_practitioner(v_uid) THEN
    RAISE EXCEPTION 'not_pending_practitioner' USING ERRCODE = 'P0001';
  END IF;
  IF p_mime IS NULL OR p_mime NOT IN ('application/pdf', 'image/jpeg', 'image/png', 'image/webp') THEN
    RAISE EXCEPTION 'unsupported_mime' USING ERRCODE = 'P0001';
  END IF;
  IF p_size_bytes IS NULL OR p_size_bytes < 1 OR p_size_bytes > 10485760 THEN
    RAISE EXCEPTION 'file_too_large' USING ERRCODE = 'P0001';
  END IF;

  v_ext := CASE p_mime WHEN 'application/pdf' THEN 'pdf' WHEN 'image/jpeg' THEN 'jpg'
                       WHEN 'image/png' THEN 'png' ELSE 'webp' END;
  v_path := v_uid::text || '/' || v_id::text || '.' || v_ext;
  INSERT INTO authz.practitioner_credential_documents (id, kind, storage_path, mime, size_bytes, uploaded_by)
  VALUES (v_id, p_kind, v_path, p_mime, p_size_bytes, v_uid);

  RETURN authz.t3_remember('api_create_credential_upload_target', p_request_id, jsonb_build_object(
    'document_id', v_id, 'bucket', 'practitioner-credentials', 'path', v_path,
    'expires_at', now() + interval '30 minutes'));
END $$;
REVOKE ALL ON FUNCTION public.api_create_credential_upload_target(text, text, bigint, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_create_credential_upload_target(text, text, bigint, uuid) TO authenticated;

-- Storage: the uploader may write only the exact path a target was issued for, within 30 minutes.
-- Policies run as the caller, so the checks are definer helpers (authz tables are not client-readable).
CREATE OR REPLACE FUNCTION authz.credential_object_writable(p_name text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  RETURN EXISTS (SELECT 1 FROM authz.practitioner_credential_documents d
                 WHERE d.storage_path = p_name AND d.uploaded_by = (SELECT auth.uid())
                   AND d.created_at > now() - interval '30 minutes');
END $$;
REVOKE ALL ON FUNCTION authz.credential_object_writable(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.credential_object_writable(text) TO authenticated;

CREATE OR REPLACE FUNCTION authz.credential_object_readable(p_name text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_uid uuid := (SELECT auth.uid());
BEGIN
  RETURN v_uid IS NOT NULL AND (
    split_part(p_name, '/', 1) = v_uid::text
    OR (authz.is_platform_super_admin(v_uid)
        AND COALESCE(NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', '') = 'aal2'));
END $$;
REVOKE ALL ON FUNCTION authz.credential_object_readable(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.credential_object_readable(text) TO authenticated;

CREATE OR REPLACE FUNCTION authz.directory_photo_writable(p_name text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  RETURN split_part(p_name, '/', 1) = 'practitioners' AND EXISTS (
    SELECT 1 FROM public.practitioners pr
    WHERE pr.id::text = split_part(p_name, '/', 2) AND pr.user_id = (SELECT auth.uid()) AND pr.active);
END $$;
REVOKE ALL ON FUNCTION authz.directory_photo_writable(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.directory_photo_writable(text) TO authenticated;

DROP POLICY IF EXISTS p_practitioner_credentials_insert ON storage.objects;
CREATE POLICY p_practitioner_credentials_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'practitioner-credentials'
              AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
              AND (SELECT authz.credential_object_writable(name)));
DROP POLICY IF EXISTS p_practitioner_credentials_select ON storage.objects;
CREATE POLICY p_practitioner_credentials_select ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'practitioner-credentials' AND (SELECT authz.credential_object_readable(name)));
-- Public profile photos: an active practitioner writes under their own practitioners/<id>/ folder.
DROP POLICY IF EXISTS p_directory_public_insert ON storage.objects;
CREATE POLICY p_directory_public_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'directory-public' AND (SELECT authz.directory_photo_writable(name)));

CREATE OR REPLACE FUNCTION public.api_submit_practitioner_verification(p_payload jsonb, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_prior jsonb;
  v_type text := p_payload ->> 'practice_type';
  v_reg text := upper(btrim(COALESCE(p_payload ->> 'pmdc_registration_no', '')));
  v_cat text := p_payload ->> 'registration_category';
  v_name text := btrim(COALESCE(p_payload ->> 'name_on_register', ''));
  v_father text := NULLIF(btrim(COALESCE(p_payload ->> 'father_name_on_register', '')), '');
  v_cnic text := regexp_replace(COALESCE(p_payload ->> 'cnic', ''), '[^0-9]', '', 'g');
  v_specs jsonb := p_payload -> 'specialties';
  v_codes text[];
  v_docs uuid[];
  s jsonb;
  v_existing authz.practitioner_verification_requests%ROWTYPE;
  v_id uuid;
  v_cert uuid;
BEGIN
  PERFORM authz.rate_limit('practitioner_verification_submit', 20, 3600);
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  v_prior := authz.t3_replay('api_submit_practitioner_verification', p_request_id);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;
  IF NOT authz.is_pending_practitioner(v_uid) THEN
    RAISE EXCEPTION 'not_pending_practitioner' USING ERRCODE = 'P0001';
  END IF;
  IF p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' OR v_type IS NULL OR v_type NOT IN ('medical', 'dental')
     OR v_cat IS NULL OR v_cat NOT IN ('full', 'permanent', 'temporary')
     OR length(v_name) NOT BETWEEN 3 AND 120 OR (v_father IS NOT NULL AND length(v_father) NOT BETWEEN 3 AND 120)
     OR v_cnic !~ '^[0-9]{13}$' THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF v_reg !~ '^[0-9]{3,7}(-[0-9A-Z]{1,3}){0,2}$' THEN
    RAISE EXCEPTION 'invalid_registration_number' USING ERRCODE = 'P0001';
  END IF;

  -- Specialties: at least one bookable PMDC Appendix III code, matching the practice type.
  IF v_specs IS NULL OR jsonb_typeof(v_specs) <> 'array' OR jsonb_array_length(v_specs) = 0 THEN
    RAISE EXCEPTION 'specialty_required' USING ERRCODE = 'P0001';
  END IF;
  IF jsonb_array_length(v_specs) > 5 THEN RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001'; END IF;
  SELECT array_agg(DISTINCT x ->> 'code') INTO v_codes FROM jsonb_array_elements(v_specs) x;
  IF cardinality(v_codes) <> jsonb_array_length(v_specs) OR array_position(v_codes, NULL) IS NOT NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(v_codes) c
             WHERE NOT EXISTS (SELECT 1 FROM public.specialties sp WHERE sp.code = c AND sp.active AND sp.is_bookable)) THEN
    RAISE EXCEPTION 'specialty_not_bookable' USING ERRCODE = 'P0001';
  END IF;
  IF v_type = 'dental' AND NOT EXISTS (SELECT 1 FROM unnest(v_codes) c WHERE authz.is_dental_specialty(c)) THEN
    RAISE EXCEPTION 'dental_specialty_required' USING ERRCODE = 'P0001';
  END IF;
  IF v_type = 'medical' AND NOT EXISTS (SELECT 1 FROM unnest(v_codes) c WHERE NOT authz.is_dental_specialty(c)) THEN
    RAISE EXCEPTION 'medical_specialty_required' USING ERRCODE = 'P0001';
  END IF;

  -- Documents: each specialty carries its qualification and certificate; the PMDC certificate and
  -- basic degree are required. All documents must be the caller's, unattached and actually uploaded.
  v_docs := ARRAY[]::uuid[];
  FOR s IN SELECT * FROM jsonb_array_elements(v_specs) LOOP
    IF jsonb_typeof(s -> 'qualification') IS DISTINCT FROM 'object'
       OR length(btrim(COALESCE(s -> 'qualification' ->> 'degree', ''))) NOT BETWEEN 2 AND 120
       OR length(btrim(COALESCE(s -> 'qualification' ->> 'institution', ''))) NOT BETWEEN 2 AND 160
       OR COALESCE(s -> 'qualification' ->> 'year', '') !~ '^(19[5-9][0-9]|20[0-9]{2})$'
       OR (s -> 'qualification' ->> 'year')::int > extract(year FROM now())::int
       OR COALESCE(s ->> 'certificate_document_id', '') !~ '^[0-9a-f-]{36}$' THEN
      RAISE EXCEPTION 'qualification_evidence_required' USING ERRCODE = 'P0001';
    END IF;
    v_cert := (s ->> 'certificate_document_id')::uuid;
    v_docs := v_docs || v_cert;
  END LOOP;
  BEGIN
    SELECT v_docs || COALESCE(array_agg(DISTINCT d::uuid), ARRAY[]::uuid[]) INTO v_docs
    FROM jsonb_array_elements_text(COALESCE(p_payload -> 'document_ids', '[]'::jsonb)) d;
  EXCEPTION WHEN invalid_text_representation OR invalid_parameter_value THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END;
  SELECT array_agg(DISTINCT d) INTO v_docs FROM unnest(v_docs) d;

  SELECT * INTO v_existing FROM authz.practitioner_verification_requests q
  WHERE q.user_id = v_uid AND q.status NOT IN ('rejected', 'expired') FOR UPDATE;
  IF FOUND AND v_existing.status <> 'needs_info' THEN
    RAISE EXCEPTION 'duplicate_open_request' USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (SELECT 1 FROM unnest(v_docs) d
             WHERE NOT EXISTS (
               SELECT 1 FROM authz.practitioner_credential_documents cd
               JOIN storage.objects o ON o.bucket_id = 'practitioner-credentials' AND o.name = cd.storage_path
               WHERE cd.id = d AND cd.uploaded_by = v_uid AND cd.kind <> 'register_screenshot'
                 AND (cd.verification_request_id IS NULL OR cd.verification_request_id = v_existing.id)))
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(v_specs) x
                WHERE NOT EXISTS (SELECT 1 FROM authz.practitioner_credential_documents cd
                                  WHERE cd.id = (x ->> 'certificate_document_id')::uuid
                                    AND cd.kind IN ('specialty_certificate', 'degree')))
     OR NOT EXISTS (SELECT 1 FROM authz.practitioner_credential_documents cd
                    WHERE cd.id = ANY (v_docs) AND cd.kind = 'pmdc_certificate')
     OR NOT EXISTS (SELECT 1 FROM authz.practitioner_credential_documents cd
                    WHERE cd.id = ANY (v_docs) AND cd.kind = 'degree') THEN
    RAISE EXCEPTION 'qualification_evidence_required' USING ERRCODE = 'P0001';
  END IF;

  IF v_existing.id IS NOT NULL THEN
    UPDATE authz.practitioner_verification_requests
       SET practice_type = v_type, pmdc_registration_no = v_reg, registration_category = v_cat,
           name_on_register = v_name, father_name_on_register = v_father,
           cnic_blind_index = authz.cnic_blind_index(v_cnic), specialty_codes = v_codes,
           specialty_claims = v_specs, document_ids = v_docs, status = 'submitted', submitted_at = now(),
           updated_at = now()
     WHERE id = v_existing.id
    RETURNING id INTO v_id;
  ELSE
    INSERT INTO authz.practitioner_verification_requests
      (user_id, practice_type, pmdc_registration_no, registration_category, name_on_register,
       father_name_on_register, cnic_blind_index, specialty_codes, specialty_claims, document_ids)
    VALUES (v_uid, v_type, v_reg, v_cat, v_name, v_father, authz.cnic_blind_index(v_cnic), v_codes, v_specs, v_docs)
    RETURNING id INTO v_id;
  END IF;
  UPDATE authz.practitioner_credential_documents SET verification_request_id = v_id WHERE id = ANY (v_docs);
  INSERT INTO authz.practitioner_verification_events (verification_request_id, actor_uid, decision, from_status, to_status)
  VALUES (v_id, v_uid, CASE WHEN v_existing.id IS NULL THEN 'submit' ELSE 'resubmit' END, v_existing.status, 'submitted');

  RETURN authz.t3_remember('api_submit_practitioner_verification', p_request_id,
    jsonb_build_object('verification_request_id', v_id, 'status', 'submitted'));
END $$;
REVOKE ALL ON FUNCTION public.api_submit_practitioner_verification(jsonb, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_submit_practitioner_verification(jsonb, uuid) TO authenticated;

-- ── 8. Reviewer RPCs (super_admin, aal2) ───────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_list_practitioner_verifications(
  p_status text DEFAULT NULL, p_cursor text DEFAULT NULL, p_limit int DEFAULT 25)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_limit int := LEAST(GREATEST(COALESCE(p_limit, 25), 1), 100);
  v_after_ts timestamptz; v_after_id uuid;
  v_items jsonb; v_last record; v_count int;
BEGIN
  PERFORM authz.rate_limit('practitioner_verification_read', 600, 3600);
  PERFORM authz.require_practitioner_reviewer();
  IF p_status IS NOT NULL AND p_status NOT IN
     ('open', 'submitted', 'in_review', 'needs_info', 'approved', 'rejected', 'suspended', 'expired') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF p_cursor IS NOT NULL THEN
    BEGIN
      v_after_ts := split_part(p_cursor, '|', 1)::timestamptz;
      v_after_id := split_part(p_cursor, '|', 2)::uuid;
    EXCEPTION WHEN OTHERS THEN RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END;
  END IF;

  CREATE TEMP TABLE IF NOT EXISTS _t3_page (id uuid, submitted_at timestamptz, item jsonb, ord int) ON COMMIT DROP;
  DELETE FROM _t3_page;
  INSERT INTO _t3_page
  SELECT q.id, q.submitted_at, jsonb_build_object(
           'id', q.id, 'submitted_at', q.submitted_at, 'practice_type', q.practice_type,
           'name_on_register', q.name_on_register, 'pmdc_registration_no', q.pmdc_registration_no,
           'specialty_codes', to_jsonb(q.specialty_codes), 'status', q.status,
           'age_hours', floor(extract(epoch FROM now() - q.submitted_at) / 3600)::int,
           'awaiting_second_approval', q.first_approval_by IS NOT NULL AND q.status = 'in_review'),
         row_number() OVER (ORDER BY q.submitted_at, q.id)::int
  FROM authz.practitioner_verification_requests q
  WHERE (CASE WHEN p_status IS NULL OR p_status = 'open' THEN q.status IN ('submitted', 'in_review', 'needs_info')
              ELSE q.status = p_status END)
    AND (v_after_ts IS NULL OR (q.submitted_at, q.id) > (v_after_ts, v_after_id))
  ORDER BY q.submitted_at, q.id
  LIMIT v_limit + 1;

  SELECT count(*) INTO v_count FROM _t3_page;
  SELECT COALESCE(jsonb_agg(item ORDER BY ord), '[]'::jsonb) INTO v_items FROM _t3_page WHERE ord <= v_limit;
  SELECT * INTO v_last FROM _t3_page WHERE ord = v_limit;
  RETURN jsonb_build_object('items', v_items,
    'next_cursor', CASE WHEN v_count > v_limit THEN v_last.submitted_at::text || '|' || v_last.id::text END);
END $$;
REVOKE ALL ON FUNCTION public.api_list_practitioner_verifications(text, text, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_practitioner_verifications(text, text, int) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_get_practitioner_verification(p_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_uid uuid; r authz.practitioner_verification_requests%ROWTYPE;
BEGIN
  PERFORM authz.rate_limit('practitioner_verification_read', 600, 3600);
  v_uid := authz.require_practitioner_reviewer();
  SELECT * INTO r FROM authz.practitioner_verification_requests WHERE id = p_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_found' USING ERRCODE = 'P0001'; END IF;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, 'super_admin', 'practitioner_verification_requests', r.id, 'READ',
          jsonb_build_object('via', 'api_get_practitioner_verification'));

  -- Documents come back as bucket + path; the web server signs them for 5 minutes (see header).
  RETURN jsonb_build_object(
    'id', r.id, 'user_id', r.user_id, 'status', r.status, 'practice_type', r.practice_type,
    'pmdc_registration_no', r.pmdc_registration_no, 'registration_category', r.registration_category,
    'name_on_register', r.name_on_register, 'father_name_on_register', r.father_name_on_register,
    'cnic_on_file', true,
    'specialties', COALESCE((SELECT jsonb_agg(x || jsonb_build_object('display', sp.display,
                       'verified', (x ->> 'code') = ANY (r.verified_specialty_codes)))
                     FROM jsonb_array_elements(r.specialty_claims) x
                     LEFT JOIN public.specialties sp ON sp.code = x ->> 'code'), '[]'::jsonb),
    'documents', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'mime', d.mime,
                     'size_bytes', d.size_bytes, 'bucket', 'practitioner-credentials', 'path', d.storage_path,
                     'uploaded_at', d.created_at) ORDER BY d.kind, d.created_at)
                   FROM authz.practitioner_credential_documents d
                   WHERE d.verification_request_id = r.id OR d.id = ANY (r.document_ids)), '[]'::jsonb),
    'evidence', r.evidence, 'decision_reason', r.decision_reason, 'expires_at', r.expires_at,
    'reviewer_id', r.reviewer_id, 'second_reviewer_id', r.second_reviewer_id,
    'awaiting_second_approval', r.first_approval_by IS NOT NULL AND r.status = 'in_review',
    'is_own_request', r.user_id = v_uid,
    'submitted_at', r.submitted_at, 'decided_at', r.decided_at,
    'practice', CASE WHEN r.facility_id IS NOT NULL THEN jsonb_build_object(
                  'org_group_id', r.org_group_id, 'facility_id', r.facility_id, 'practitioner_id', r.practitioner_id) END,
    'history', COALESCE((SELECT jsonb_agg(jsonb_build_object('decision', e.decision, 'from_status', e.from_status,
                     'to_status', e.to_status, 'actor_uid', e.actor_uid, 'reason', e.reason, 'evidence', e.evidence,
                     'at', e.created_at) ORDER BY e.created_at)
                   FROM authz.practitioner_verification_events e WHERE e.verification_request_id = r.id), '[]'::jsonb));
END $$;
REVOKE ALL ON FUNCTION public.api_get_practitioner_verification(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_practitioner_verification(uuid) TO authenticated;

-- Evidence validator: returns the codes the reviewer verified, or raises evidence_required.
CREATE OR REPLACE FUNCTION authz.validated_review_evidence(
  p_request authz.practitioner_verification_requests, p_evidence jsonb, p_reviewer uuid)
RETURNS text[] LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_codes text[]; v_valid date;
BEGIN
  IF p_evidence IS NULL OR jsonb_typeof(p_evidence) <> 'object'
     OR (p_evidence ->> 'attestation') IS DISTINCT FROM 'true'
     OR (p_evidence ->> 'name_and_father_name_match') IS DISTINCT FROM 'true'
     OR COALESCE(p_evidence ->> 'register_url', '') !~ '^https://([a-z0-9-]+\.)*pmdc\.pk(/|$)'
     OR length(btrim(COALESCE(p_evidence ->> 'registration_status_seen', ''))) NOT BETWEEN 2 AND 80
     OR jsonb_typeof(p_evidence -> 'specialties') IS DISTINCT FROM 'array'
     OR COALESCE(p_evidence ->> 'register_screenshot_document_id', '') !~ '^[0-9a-f-]{36}$' THEN
    RAISE EXCEPTION 'evidence_required' USING ERRCODE = 'P0001';
  END IF;
  BEGIN
    v_valid := (p_evidence ->> 'registration_valid_until')::date;
    IF (p_evidence ->> 'register_checked_at')::timestamptz > now() + interval '5 minutes' THEN
      RAISE EXCEPTION 'evidence_required' USING ERRCODE = 'P0001';
    END IF;
  EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow OR invalid_text_representation THEN
    RAISE EXCEPTION 'evidence_required' USING ERRCODE = 'P0001';
  END;
  IF v_valid IS NULL OR v_valid <= current_date OR (p_evidence ->> 'register_checked_at') IS NULL THEN
    RAISE EXCEPTION 'evidence_required' USING ERRCODE = 'P0001';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM authz.practitioner_credential_documents d
                 JOIN storage.objects o ON o.bucket_id = 'practitioner-credentials' AND o.name = d.storage_path
                 WHERE d.id = (p_evidence ->> 'register_screenshot_document_id')::uuid
                   AND d.kind = 'register_screenshot' AND d.uploaded_by = p_reviewer) THEN
    RAISE EXCEPTION 'evidence_required' USING ERRCODE = 'P0001';
  END IF;
  -- Every claimed specialty must be answered, one by one.
  IF EXISTS (SELECT 1 FROM unnest(p_request.specialty_codes) c
             WHERE NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p_evidence -> 'specialties') e
                               WHERE e ->> 'code' = c AND jsonb_typeof(e -> 'verified') = 'boolean'
                                 AND (e ->> 'verified' = 'false'
                                      OR length(btrim(COALESCE(e ->> 'qualification_seen', ''))) >= 2))) THEN
    RAISE EXCEPTION 'evidence_required' USING ERRCODE = 'P0001';
  END IF;
  SELECT COALESCE(array_agg(c ORDER BY ord), ARRAY[]::text[]) INTO v_codes
  FROM unnest(p_request.specialty_codes) WITH ORDINALITY AS u(c, ord)
  WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(p_evidence -> 'specialties') e
                WHERE e ->> 'code' = c AND e ->> 'verified' = 'true');
  RETURN v_codes;
END $$;
REVOKE ALL ON FUNCTION authz.validated_review_evidence(authz.practitioner_verification_requests, jsonb, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_review_practitioner_verification(
  p_id uuid, p_decision text, p_evidence jsonb, p_reason text, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid;
  v_prior jsonb;
  r authz.practitioner_verification_requests%ROWTYPE;
  v_reason text := NULLIF(btrim(COALESCE(p_reason, '')), '');
  v_codes text[];
  v_to text;
  v_event text := p_decision;
  v_prov jsonb;
  v_result jsonb;
  v_two_person boolean := authz.feature_enabled('practitioner_two_person_approval');
BEGIN
  PERFORM authz.rate_limit('practitioner_verification_review', 300, 3600);
  v_uid := authz.require_practitioner_reviewer();
  v_prior := authz.t3_replay('api_review_practitioner_verification', p_request_id);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;
  IF p_decision IS NULL OR p_decision NOT IN ('start_review', 'request_info', 'approve', 'reject', 'suspend', 'reinstate') THEN
    RAISE EXCEPTION 'invalid_decision' USING ERRCODE = 'P0001';
  END IF;
  IF v_reason IS NOT NULL AND length(v_reason) > 500 THEN RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001'; END IF;

  SELECT * INTO r FROM authz.practitioner_verification_requests WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_found' USING ERRCODE = 'P0001'; END IF;
  IF r.user_id = v_uid THEN RAISE EXCEPTION 'self_review_forbidden' USING ERRCODE = 'P0001'; END IF;

  IF NOT ((p_decision = 'start_review' AND r.status IN ('submitted', 'needs_info'))
       OR (p_decision = 'request_info' AND r.status IN ('submitted', 'in_review'))
       OR (p_decision = 'approve' AND r.status = 'in_review')
       OR (p_decision = 'reject' AND r.status IN ('submitted', 'in_review', 'needs_info'))
       OR (p_decision = 'suspend' AND r.status = 'approved')
       OR (p_decision = 'reinstate' AND r.status = 'suspended')) THEN
    RAISE EXCEPTION 'illegal_verification_transition' USING ERRCODE = 'P0001';
  END IF;
  IF p_decision IN ('request_info', 'reject', 'suspend') AND (v_reason IS NULL OR length(v_reason) < 5) THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;

  IF p_decision = 'start_review' THEN
    v_to := 'in_review';
    UPDATE authz.practitioner_verification_requests SET status = v_to, reviewer_id = v_uid, updated_at = now() WHERE id = r.id;
  ELSIF p_decision = 'request_info' THEN
    v_to := 'needs_info';
    UPDATE authz.practitioner_verification_requests
       SET status = v_to, decision_reason = v_reason, first_approval_by = NULL, first_approval_evidence = NULL,
           updated_at = now() WHERE id = r.id;
  ELSIF p_decision = 'reject' THEN
    v_to := 'rejected';
    UPDATE authz.practitioner_verification_requests
       SET status = v_to, decision_reason = v_reason, reviewer_id = v_uid, decided_at = now(), updated_at = now()
     WHERE id = r.id;
  ELSIF p_decision = 'suspend' THEN
    v_to := 'suspended';
    UPDATE authz.practitioner_verification_requests
       SET status = v_to, decision_reason = v_reason, decided_at = now(), updated_at = now() WHERE id = r.id;
    PERFORM authz.apply_practitioner_suspension(r.practitioner_id, 'suspended');
  ELSE
    -- approve / reinstate: both need fresh register evidence.
    v_codes := authz.validated_review_evidence(r, p_evidence, v_uid);
    IF r.practice_type = 'dental' AND NOT EXISTS (SELECT 1 FROM unnest(v_codes) c WHERE authz.is_dental_specialty(c)) THEN
      v_codes := ARRAY[]::text[];
    END IF;
    IF r.practice_type = 'medical' AND NOT EXISTS (SELECT 1 FROM unnest(v_codes) c WHERE NOT authz.is_dental_specialty(c)) THEN
      v_codes := ARRAY[]::text[];
    END IF;

    IF cardinality(v_codes) = 0 THEN
      IF p_decision = 'reinstate' THEN RAISE EXCEPTION 'no_verified_specialty' USING ERRCODE = 'P0001'; END IF;
      -- Never approve without a verified specialty: the request goes back to the applicant.
      v_to := 'needs_info'; v_event := 'no_verified_specialty';
      UPDATE authz.practitioner_verification_requests
         SET status = v_to, decision_reason = 'no_verified_specialty', evidence = p_evidence,
             first_approval_by = NULL, first_approval_evidence = NULL, updated_at = now()
       WHERE id = r.id;
    ELSIF p_decision = 'approve' AND v_two_person AND r.first_approval_by IS NULL THEN
      v_to := 'in_review'; v_event := 'approve_first';
      UPDATE authz.practitioner_verification_requests
         SET first_approval_by = v_uid, first_approval_evidence = p_evidence, updated_at = now() WHERE id = r.id;
    ELSE
      IF p_decision = 'approve' AND v_two_person AND r.first_approval_by = v_uid THEN
        RAISE EXCEPTION 'self_review_forbidden' USING ERRCODE = 'P0001';
      END IF;
      v_to := 'approved';
      UPDATE authz.practitioner_verification_requests
         SET verified_specialty_codes = v_codes, updated_at = now() WHERE id = r.id;
      v_prov := authz.provision_solo_practice(r.id, v_uid);
      UPDATE authz.practitioner_verification_requests
         SET status = v_to, reviewer_id = COALESCE(r.first_approval_by, v_uid),
             second_reviewer_id = CASE WHEN r.first_approval_by IS NOT NULL THEN v_uid END,
             evidence = p_evidence, expires_at = (p_evidence ->> 'registration_valid_until')::date,
             expiry_warning_days = NULL, decision_reason = NULL, decided_at = now(), updated_at = now()
       WHERE id = r.id;
      IF p_decision = 'reinstate' THEN
        -- Back to unpublished: the profile goes through moderation again; hours are re-entered.
        UPDATE public.practitioner_profiles SET publish_status = 'unpublished', version = version + 1, updated_at = now()
         WHERE practitioner_id = (v_prov ->> 'practitioner_id')::uuid;
      END IF;
    END IF;
  END IF;

  INSERT INTO authz.practitioner_verification_events (verification_request_id, actor_uid, decision, from_status, to_status, evidence, reason)
  VALUES (r.id, v_uid, v_event, r.status, v_to,
          CASE WHEN p_decision IN ('approve', 'reinstate') THEN p_evidence END, v_reason);

  v_result := jsonb_build_object('status', v_to);
  IF v_event = 'approve_first' THEN v_result := v_result || jsonb_build_object('awaiting_second_approval', true); END IF;
  IF v_event = 'no_verified_specialty' THEN v_result := v_result || jsonb_build_object('reason', 'no_verified_specialty'); END IF;
  IF v_prov IS NOT NULL THEN v_result := v_result || jsonb_build_object('provisioned', v_prov); END IF;
  RETURN authz.t3_remember('api_review_practitioner_verification', p_request_id, v_result);
END $$;
REVOKE ALL ON FUNCTION public.api_review_practitioner_verification(uuid, text, jsonb, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_review_practitioner_verification(uuid, text, jsonb, text, uuid) TO authenticated;

-- ── 9. Approved-practitioner RPCs ──────────────────────────────────────────────────────────────────
-- The caller's approved (or suspended / expired) verification, locked; NULL when there is none.
CREATE OR REPLACE FUNCTION authz.my_solo_verification(p_uid uuid)
RETURNS authz.practitioner_verification_requests LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE r authz.practitioner_verification_requests%ROWTYPE;
BEGIN
  SELECT * INTO r FROM authz.practitioner_verification_requests q
  WHERE q.user_id = p_uid AND q.status IN ('approved', 'suspended', 'expired') AND q.practitioner_id IS NOT NULL
  ORDER BY q.decided_at DESC NULLS LAST LIMIT 1;
  RETURN r;
END $$;
REVOKE ALL ON FUNCTION authz.my_solo_verification(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_update_my_practitioner_profile(p_payload jsonb, p_base_version int, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_prior jsonb;
  r authz.practitioner_verification_requests%ROWTYPE;
  p public.practitioner_profiles%ROWTYPE;
  v_key text;
  v_langs text[];
  v_quals jsonb;
  v_new public.practitioner_profiles%ROWTYPE;
BEGIN
  PERFORM authz.rate_limit('practitioner_profile_write', 120, 3600);
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  v_prior := authz.t3_replay('api_update_my_practitioner_profile', p_request_id);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;
  r := authz.my_solo_verification(v_uid);
  IF r.id IS NULL THEN RAISE EXCEPTION 'practitioner_not_verified' USING ERRCODE = 'P0001'; END IF;
  SELECT * INTO p FROM public.practitioner_profiles WHERE practitioner_id = r.practitioner_id FOR UPDATE;
  IF p.version IS DISTINCT FROM p_base_version THEN RAISE EXCEPTION 'version_conflict' USING ERRCODE = 'P0001'; END IF;
  IF p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' THEN RAISE EXCEPTION 'invalid_profile_field' USING ERRCODE = 'P0001'; END IF;
  FOR v_key IN SELECT jsonb_object_keys(p_payload) LOOP
    IF v_key NOT IN ('display_name', 'title', 'gender', 'photo_path', 'bio', 'languages', 'years_in_practice', 'qualifications') THEN
      RAISE EXCEPTION 'invalid_profile_field' USING ERRCODE = 'P0001';
    END IF;
  END LOOP;

  v_new := p;
  BEGIN
    IF p_payload ? 'display_name' THEN v_new.display_name := btrim(p_payload ->> 'display_name'); END IF;
    IF p_payload ? 'title' THEN v_new.title := p_payload ->> 'title'; END IF;
    IF p_payload ? 'gender' THEN v_new.gender := p_payload ->> 'gender'; END IF;
    IF p_payload ? 'bio' THEN v_new.bio := NULLIF(btrim(p_payload ->> 'bio'), ''); END IF;
    IF p_payload ? 'years_in_practice' THEN v_new.years_in_practice := (p_payload ->> 'years_in_practice')::int; END IF;
    IF p_payload ? 'photo_path' THEN
      v_new.photo_path := NULLIF(p_payload ->> 'photo_path', '');
      IF v_new.photo_path IS NOT NULL AND v_new.photo_path NOT LIKE 'practitioners/' || r.practitioner_id::text || '/%' THEN
        RAISE EXCEPTION 'invalid_profile_field' USING ERRCODE = 'P0001';
      END IF;
    END IF;
    IF p_payload ? 'languages' THEN
      IF jsonb_typeof(p_payload -> 'languages') <> 'array' THEN RAISE EXCEPTION 'invalid_profile_field' USING ERRCODE = 'P0001'; END IF;
      SELECT COALESCE(array_agg(DISTINCT btrim(l)), ARRAY[]::text[]) INTO v_langs
      FROM jsonb_array_elements_text(p_payload -> 'languages') l WHERE btrim(l) <> '';
      IF EXISTS (SELECT 1 FROM unnest(v_langs) l WHERE length(l) > 40) THEN
        RAISE EXCEPTION 'invalid_profile_field' USING ERRCODE = 'P0001';
      END IF;
      v_new.languages := v_langs;
    END IF;
    IF p_payload ? 'qualifications' THEN
      v_quals := p_payload -> 'qualifications';
      IF jsonb_typeof(v_quals) <> 'array' OR jsonb_array_length(v_quals) > 10 OR EXISTS (
           SELECT 1 FROM jsonb_array_elements(v_quals) q
           WHERE jsonb_typeof(q) <> 'object' OR length(COALESCE(q ->> 'degree', '')) NOT BETWEEN 2 AND 120
              OR length(COALESCE(q ->> 'institution', '')) > 160 OR COALESCE(q ->> 'year', '') !~ '^([0-9]{4})?$') THEN
        RAISE EXCEPTION 'invalid_profile_field' USING ERRCODE = 'P0001';
      END IF;
      v_new.qualifications := v_quals;
    END IF;
  EXCEPTION WHEN invalid_text_representation OR numeric_value_out_of_range THEN
    RAISE EXCEPTION 'invalid_profile_field' USING ERRCODE = 'P0001';
  END;

  IF authz.practitioner_copy_is_prohibited(v_new.display_name) OR authz.practitioner_copy_is_prohibited(v_new.bio)
     OR authz.practitioner_copy_is_prohibited(v_new.qualifications::text) THEN
    RAISE EXCEPTION 'prohibited_claim' USING ERRCODE = 'P0001';
  END IF;

  BEGIN
    UPDATE public.practitioner_profiles
       SET display_name = v_new.display_name, title = v_new.title, gender = v_new.gender, photo_path = v_new.photo_path,
           bio = v_new.bio, languages = v_new.languages, years_in_practice = v_new.years_in_practice,
           qualifications = v_new.qualifications,
           -- A live profile that changes goes back to moderation; nothing unmoderated is public (H-7).
           publish_status = CASE WHEN publish_status = 'published' THEN 'pending_review' ELSE publish_status END,
           published_at = CASE WHEN publish_status = 'published' THEN NULL ELSE published_at END,
           version = version + 1, updated_at = now()
     WHERE practitioner_id = r.practitioner_id
    RETURNING * INTO v_new;
  EXCEPTION WHEN check_violation OR not_null_violation THEN
    RAISE EXCEPTION 'invalid_profile_field' USING ERRCODE = 'P0001';
  END;
  RETURN authz.t3_remember('api_update_my_practitioner_profile', p_request_id,
    jsonb_build_object('version', v_new.version, 'publish_status', v_new.publish_status));
END $$;
REVOKE ALL ON FUNCTION public.api_update_my_practitioner_profile(jsonb, int, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_update_my_practitioner_profile(jsonb, int, uuid) TO authenticated;

-- Writes the practice row pair. Lives in authz because the tenant is the caller's own solo practice,
-- resolved from their verification, never a caller-chosen id (tenant_rpc_gate_test.sql rule).
CREATE OR REPLACE FUNCTION authz.write_solo_practice_details(
  p_facility_id uuid, p_org_group_id uuid, p_name text, p_address jsonb, p_booking_mode text)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  UPDATE public.facilities
     SET name = COALESCE(p_name, name), address = COALESCE(p_address, address),
         booking_mode = COALESCE(p_booking_mode, booking_mode)
   WHERE id = p_facility_id;
  UPDATE public.organizations
     SET name = COALESCE(p_name, name), city = COALESCE(p_address ->> 'city', city), updated_at = now()
   WHERE id = p_org_group_id AND kind = 'solo_practice';
END $$;
REVOKE ALL ON FUNCTION authz.write_solo_practice_details(uuid, uuid, text, jsonb, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_set_my_practice_details(p_payload jsonb, p_base_version int, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_prior jsonb;
  r authz.practitioner_verification_requests%ROWTYPE;
  p public.practitioner_profiles%ROWTYPE;
  v_key text;
  v_name text; v_addr jsonb; v_modes text[]; v_services jsonb; v_booking text;
  v_version int;
BEGIN
  PERFORM authz.rate_limit('practitioner_profile_write', 120, 3600);
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  v_prior := authz.t3_replay('api_set_my_practice_details', p_request_id);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;
  r := authz.my_solo_verification(v_uid);
  IF r.id IS NULL THEN RAISE EXCEPTION 'practitioner_not_verified' USING ERRCODE = 'P0001'; END IF;
  SELECT * INTO p FROM public.practitioner_profiles WHERE practitioner_id = r.practitioner_id FOR UPDATE;
  IF p.version IS DISTINCT FROM p_base_version THEN RAISE EXCEPTION 'version_conflict' USING ERRCODE = 'P0001'; END IF;
  IF p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' THEN RAISE EXCEPTION 'invalid_practice_field' USING ERRCODE = 'P0001'; END IF;
  FOR v_key IN SELECT jsonb_object_keys(p_payload) LOOP
    IF v_key NOT IN ('practice_name', 'address', 'consultation_modes', 'fee_minor', 'fee_currency', 'show_fee',
                     'fee_hidden_reason', 'services', 'booking_mode') THEN
      RAISE EXCEPTION 'invalid_practice_field' USING ERRCODE = 'P0001';
    END IF;
  END LOOP;

  BEGIN
    IF p_payload ? 'practice_name' THEN
      v_name := btrim(p_payload ->> 'practice_name');
      IF length(v_name) NOT BETWEEN 3 AND 120 OR authz.practitioner_copy_is_prohibited(v_name) THEN
        RAISE EXCEPTION 'invalid_practice_field' USING ERRCODE = 'P0001';
      END IF;
    END IF;
    IF p_payload ? 'address' THEN
      v_addr := p_payload -> 'address';
      IF jsonb_typeof(v_addr) <> 'object'
         OR length(btrim(COALESCE(v_addr ->> 'line1', ''))) NOT BETWEEN 3 AND 160
         OR length(btrim(COALESCE(v_addr ->> 'area', ''))) > 80
         OR length(btrim(COALESCE(v_addr ->> 'city', ''))) NOT BETWEEN 2 AND 60
         OR COALESCE(v_addr ->> 'province', '') NOT IN ('Punjab', 'Sindh', 'Khyber Pakhtunkhwa', 'Balochistan',
              'Islamabad Capital Territory', 'Gilgit-Baltistan', 'Azad Jammu and Kashmir')
         OR (v_addr ? 'map_pin' AND jsonb_typeof(v_addr -> 'map_pin') <> 'null' AND NOT (
               jsonb_typeof(v_addr -> 'map_pin' -> 'lat') = 'number' AND jsonb_typeof(v_addr -> 'map_pin' -> 'lng') = 'number'
               AND (v_addr -> 'map_pin' ->> 'lat')::numeric BETWEEN 23 AND 38
               AND (v_addr -> 'map_pin' ->> 'lng')::numeric BETWEEN 60 AND 78))
         OR EXISTS (SELECT 1 FROM jsonb_object_keys(v_addr) k WHERE k NOT IN ('line1', 'area', 'city', 'province', 'map_pin')) THEN
        RAISE EXCEPTION 'invalid_practice_field' USING ERRCODE = 'P0001';
      END IF;
      v_addr := jsonb_strip_nulls(jsonb_build_object('line1', btrim(v_addr ->> 'line1'),
                  'area', NULLIF(btrim(COALESCE(v_addr ->> 'area', '')), ''), 'city', btrim(v_addr ->> 'city'),
                  'province', v_addr ->> 'province', 'map_pin', NULLIF(v_addr -> 'map_pin', 'null'::jsonb)));
    END IF;
    IF p_payload ? 'booking_mode' THEN
      v_booking := p_payload ->> 'booking_mode';
      IF v_booking IS NULL OR v_booking NOT IN ('token', 'appointments', 'both') THEN
        RAISE EXCEPTION 'invalid_practice_field' USING ERRCODE = 'P0001';
      END IF;
    END IF;
    IF p_payload ? 'consultation_modes' THEN
      IF jsonb_typeof(p_payload -> 'consultation_modes') <> 'array' THEN RAISE EXCEPTION 'invalid_practice_field' USING ERRCODE = 'P0001'; END IF;
      SELECT COALESCE(array_agg(DISTINCT m), ARRAY[]::text[]) INTO v_modes
      FROM jsonb_array_elements_text(p_payload -> 'consultation_modes') m;
      p.consultation_modes := v_modes;
    END IF;
    IF p_payload ? 'fee_minor' THEN p.fee_minor := (p_payload ->> 'fee_minor')::int; END IF;
    IF p_payload ? 'fee_currency' THEN p.fee_currency := p_payload ->> 'fee_currency'; END IF;
    IF p_payload ? 'show_fee' THEN
      IF jsonb_typeof(p_payload -> 'show_fee') NOT IN ('boolean', 'null') THEN RAISE EXCEPTION 'invalid_practice_field' USING ERRCODE = 'P0001'; END IF;
      p.show_fee := (p_payload ->> 'show_fee')::boolean;
    END IF;
    IF p_payload ? 'fee_hidden_reason' THEN p.fee_hidden_reason := NULLIF(btrim(p_payload ->> 'fee_hidden_reason'), ''); END IF;
    IF p.show_fee IS DISTINCT FROM false THEN p.fee_hidden_reason := NULL; END IF;
    IF p_payload ? 'services' THEN
      v_services := p_payload -> 'services';
      IF jsonb_typeof(v_services) <> 'array' OR jsonb_array_length(v_services) > 30 OR EXISTS (
           SELECT 1 FROM jsonb_array_elements(v_services) s
           WHERE jsonb_typeof(s) <> 'string' OR length(btrim(s #>> '{}')) NOT BETWEEN 2 AND 80
              OR authz.practitioner_copy_is_prohibited(s #>> '{}')) THEN
        RAISE EXCEPTION 'invalid_practice_field' USING ERRCODE = 'P0001';
      END IF;
      SELECT COALESCE(jsonb_agg(DISTINCT btrim(s #>> '{}')), '[]'::jsonb) INTO v_services FROM jsonb_array_elements(v_services) s;
      p.services := v_services;
    END IF;

    PERFORM authz.write_solo_practice_details(r.facility_id, r.org_group_id, v_name, v_addr, v_booking);
    UPDATE public.practitioner_profiles
       SET consultation_modes = p.consultation_modes, fee_minor = p.fee_minor, fee_currency = p.fee_currency,
           show_fee = p.show_fee, fee_hidden_reason = p.fee_hidden_reason, services = p.services,
           publish_status = CASE WHEN publish_status = 'published' THEN 'pending_review' ELSE publish_status END,
           published_at = CASE WHEN publish_status = 'published' THEN NULL ELSE published_at END,
           version = version + 1, updated_at = now()
     WHERE practitioner_id = r.practitioner_id
    RETURNING version INTO v_version;
  EXCEPTION WHEN check_violation OR not_null_violation OR invalid_text_representation OR numeric_value_out_of_range THEN
    RAISE EXCEPTION 'invalid_practice_field' USING ERRCODE = 'P0001';
  END;
  RETURN authz.t3_remember('api_set_my_practice_details', p_request_id, jsonb_build_object('version', v_version));
END $$;
REVOKE ALL ON FUNCTION public.api_set_my_practice_details(jsonb, int, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_set_my_practice_details(jsonb, int, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_submit_profile_for_publication(p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_prior jsonb;
  r authz.practitioner_verification_requests%ROWTYPE;
  v_missing text[];
  v_status text;
BEGIN
  PERFORM authz.rate_limit('practitioner_profile_write', 120, 3600);
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  v_prior := authz.t3_replay('api_submit_profile_for_publication', p_request_id);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;
  r := authz.my_solo_verification(v_uid);
  IF r.id IS NULL OR r.status <> 'approved' OR r.expires_at <= current_date
     OR NOT EXISTS (SELECT 1 FROM public.practitioners pr WHERE pr.id = r.practitioner_id AND pr.active) THEN
    RAISE EXCEPTION 'practitioner_not_verified' USING ERRCODE = 'P0001';
  END IF;
  SELECT publish_status INTO v_status FROM public.practitioner_profiles WHERE practitioner_id = r.practitioner_id FOR UPDATE;
  IF v_status IN ('pending_review', 'published') THEN
    RETURN authz.t3_remember('api_submit_profile_for_publication', p_request_id, jsonb_build_object('publish_status', v_status));
  END IF;
  v_missing := authz.practitioner_setup_missing(r);
  IF cardinality(v_missing) > 0 THEN
    RAISE EXCEPTION 'profile_incomplete' USING ERRCODE = 'P0001', DETAIL = array_to_string(v_missing, ',');
  END IF;
  UPDATE public.practitioner_profiles SET publish_status = 'pending_review', version = version + 1, updated_at = now()
   WHERE practitioner_id = r.practitioner_id;
  RETURN authz.t3_remember('api_submit_profile_for_publication', p_request_id, jsonb_build_object('publish_status', 'pending_review'));
END $$;
REVOKE ALL ON FUNCTION public.api_submit_profile_for_publication(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_submit_profile_for_publication(uuid) TO authenticated;

-- ── 10. Patient notice on existing appointments (additive key on the …0178 budgeted wrapper) ───────
CREATE OR REPLACE FUNCTION public.api_get_appointment_labels(p_appointment_ids uuid[])
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v jsonb;
BEGIN
  -- 600/h: labels for up to 200 appointment ids, bounded in the body.
  PERFORM authz.rate_limit('scheduling_read', 600, 3600);
  v := public.api_get_appointment_labels_unbudgeted(p_appointment_ids);
  -- A suspended or expired practitioner's appointments stay visible, with a notice (contract §3.3).
  SELECT COALESCE(jsonb_object_agg(e.key, CASE WHEN pr.active IS FALSE
           THEN e.value || jsonb_build_object('practitioner_notice', 'practitioner_unavailable')
           ELSE e.value END), '{}'::jsonb)
    INTO v
  FROM jsonb_each(v) e
  LEFT JOIN public.appointments a ON a.id = e.key::uuid
  LEFT JOIN public.practitioners pr ON pr.id = a.practitioner_id;
  RETURN v;
END $$;
REVOKE ALL ON FUNCTION public.api_get_appointment_labels(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_appointment_labels(uuid[]) TO authenticated;

-- ── 11. Credential expiry sweep (worker only) ──────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION authz.sweep_expiring_practitioner_credentials(p_dry_run boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_started timestamptz := clock_timestamp();
  v_res jsonb;
  w60 int := 0; w30 int := 0; w7 int := 0; v_exp int := 0; v_unpub int := 0;
  q record;
  v_level smallint;
BEGIN
  IF p_dry_run IS NULL THEN RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001'; END IF;
  IF NOT pg_try_advisory_xact_lock(hashtextextended('wumi.t3.credential_sweep', 263)) THEN
    INSERT INTO authz.practitioner_credential_sweep_runs (trigger_source, dry_run, status, started_at)
    VALUES (CASE WHEN (SELECT auth.uid()) IS NULL THEN 'cron' ELSE 'manual' END, p_dry_run, 'skipped_locked', v_started);
    RETURN jsonb_build_object('warned_60', 0, 'warned_30', 0, 'warned_7', 0, 'expired', 0, 'unpublished', 0, 'skipped', true);
  END IF;

  FOR q IN SELECT r.* FROM authz.practitioner_verification_requests r
           WHERE r.status = 'approved' AND r.expires_at <= current_date + 60
           ORDER BY r.expires_at, r.id FOR UPDATE LIMIT 500 LOOP
    IF q.expires_at <= current_date THEN
      v_exp := v_exp + 1;
      IF EXISTS (SELECT 1 FROM public.practitioner_profiles p WHERE p.practitioner_id = q.practitioner_id
                 AND p.publish_status IN ('published', 'pending_review')) THEN
        v_unpub := v_unpub + 1;
      END IF;
      IF NOT p_dry_run THEN
        UPDATE authz.practitioner_verification_requests SET status = 'expired', updated_at = now() WHERE id = q.id;
        UPDATE public.practitioner_profiles SET publish_status = 'unpublished', published_at = NULL,
               version = version + 1, updated_at = now()
         WHERE practitioner_id = q.practitioner_id AND publish_status IN ('published', 'pending_review');
        INSERT INTO authz.practitioner_verification_events (verification_request_id, actor_uid, decision, from_status, to_status)
        VALUES (q.id, q.user_id, 'expire', 'approved', 'expired');
        INSERT INTO public.notifications (recipient_uid, kind, resource_type, title)
        VALUES (q.user_id, 'practitioner_credential_expired', 'practitioner_verification',
                'Your PMDC registration date has passed. Your profile is hidden until it is renewed.');
      END IF;
    ELSE
      v_level := CASE WHEN q.expires_at <= current_date + 7 THEN 7 WHEN q.expires_at <= current_date + 30 THEN 30 ELSE 60 END;
      IF q.expiry_warning_days IS NULL OR q.expiry_warning_days > v_level THEN
        IF v_level = 60 THEN w60 := w60 + 1; ELSIF v_level = 30 THEN w30 := w30 + 1; ELSE w7 := w7 + 1; END IF;
        IF NOT p_dry_run THEN
          UPDATE authz.practitioner_verification_requests SET expiry_warning_days = v_level, updated_at = now() WHERE id = q.id;
          INSERT INTO public.notifications (recipient_uid, kind, resource_type, title)
          VALUES (q.user_id, 'practitioner_credential_expiring', 'practitioner_verification',
                  'Your PMDC registration needs renewing within ' || v_level || ' days.');
        END IF;
      END IF;
    END IF;
  END LOOP;

  v_res := jsonb_build_object('warned_60', w60, 'warned_30', w30, 'warned_7', w7, 'expired', v_exp, 'unpublished', v_unpub);
  IF NOT p_dry_run THEN
    INSERT INTO authz.practitioner_credential_sweep_runs (trigger_source, dry_run, status, result, started_at)
    VALUES (CASE WHEN (SELECT auth.uid()) IS NULL THEN 'cron' ELSE 'manual' END, false, 'succeeded', v_res, v_started);
  END IF;
  RETURN v_res;
END $$;
REVOKE ALL ON FUNCTION authz.sweep_expiring_practitioner_credentials(boolean) FROM PUBLIC, anon, authenticated, service_role;

-- Daily at 02:23 UTC (07:23 PKT). Pause with: SELECT cron.unschedule('wumi-practitioner-credential-sweep');
SELECT cron.schedule('wumi-practitioner-credential-sweep', '23 2 * * *',
                     'SELECT authz.sweep_expiring_practitioner_credentials(false)');
