-- Migration 0254: Race-Safe Consent Revocation, Adolescent Confidentiality,
-- Account Recovery, Campaign Deep Links, Patient Feedback (Cohort >= 5),
-- Fail-Closed Symptom Navigation, Telehealth Attestations & Provider Credentials.
-- Requirements: SH01, SH02, SH03, SH04, SH06, SH07, SH08, SH09, SH10, CL01, CL11, A01, A02, A17, EX02

-- ── 1. Race-Safe Consent Revocation & Prior-Report Fence (SH04, EX02) ─────────
ALTER TABLE public.consents
  DROP CONSTRAINT IF EXISTS consents_status_check;

ALTER TABLE public.consents
  ADD CONSTRAINT consents_status_check
  CHECK (status IN ('draft', 'proposed', 'active', 'rejected', 'inactive', 'revoked', 'entered-in-error'));

ALTER TABLE public.consents
  ADD COLUMN IF NOT EXISTS revoked_at timestamptz,
  ADD COLUMN IF NOT EXISTS revoked_by uuid REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS revocation_reason text;

CREATE TABLE IF NOT EXISTS authz.consent_revocation_fences (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  consent_id uuid NOT NULL REFERENCES public.consents(id) ON DELETE CASCADE,
  patient_id uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  revoked_by uuid NOT NULL REFERENCES auth.users(id),
  revoked_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  reason text,
  request_id uuid,
  UNIQUE (consent_id, request_id)
);

CREATE INDEX IF NOT EXISTS idx_consent_revocation_fences_consent
  ON authz.consent_revocation_fences (consent_id, revoked_at DESC);

ALTER TABLE authz.consent_revocation_fences ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.consent_revocation_fences FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.consent_revocation_fences FROM PUBLIC, anon, authenticated;

CREATE TRIGGER consent_revocation_fences_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.consent_revocation_fences
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ── 2. Adolescent Confidentiality & Cross-Org Proxy Transitions (SH03) ────────
ALTER TABLE public.patient_relationships
  ADD COLUMN IF NOT EXISTS adolescent_confidentiality_lock boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS confidential_categories text[] NOT NULL DEFAULT '{}'::text[];

CREATE OR REPLACE FUNCTION authz.proxy_allows_category(
  p_patient_id uuid,
  p_category text
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_rel public.patient_relationships%ROWTYPE;
BEGIN
  IF v_uid IS NULL OR p_patient_id IS NULL THEN
    RETURN false;
  END IF;

  SELECT r.* INTO v_rel
  FROM public.patient_relationships r
  WHERE r.patient_id = p_patient_id
    AND r.proxy_user_id = v_uid
    AND r.status = 'active'
    AND r.revoked_at IS NULL
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  IF v_rel.adolescent_confidentiality_lock THEN
    IF p_category IS NULL
       OR cardinality(v_rel.confidential_categories) = 0
       OR p_category = ANY(v_rel.confidential_categories) THEN
      RETURN false;
    END IF;
  END IF;

  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION authz.proxy_allows_category(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.proxy_allows_category(uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION authz.consent_is_fenced(
  p_consent_id uuid,
  p_issued_at timestamptz DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_status text;
BEGIN
  IF p_consent_id IS NULL THEN
    RETURN true;
  END IF;

  SELECT c.status INTO v_status
  FROM public.consents c
  WHERE c.id = p_consent_id;

  IF NOT FOUND OR v_status <> 'active' THEN
    RETURN true;
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM authz.consent_revocation_fences f
    WHERE f.consent_id = p_consent_id
      AND (p_issued_at IS NULL OR f.revoked_at >= p_issued_at OR f.revoked_at <= clock_timestamp())
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.consent_is_fenced(uuid, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.consent_is_fenced(uuid, timestamptz) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_revoke_consent_atomic(
  p_consent_id uuid,
  p_reason text DEFAULT NULL,
  p_request_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_consent public.consents%ROWTYPE;
  v_is_self boolean := false;
  v_is_proxy boolean := false;
  v_now timestamptz := clock_timestamp();
  v_existing authz.consent_revocation_fences%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('staff_state_change', 300, 3600);

  IF p_consent_id IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  SELECT c.* INTO v_consent
  FROM public.consents c
  WHERE c.id = p_consent_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.patients p
    WHERE p.id = v_consent.patient_id AND p.user_id = v_uid
  ) INTO v_is_self;

  IF NOT v_is_self THEN
    SELECT EXISTS (
      SELECT 1 FROM public.patient_relationships r
      WHERE r.patient_id = v_consent.patient_id
        AND r.proxy_user_id = v_uid
        AND r.status = 'active'
        AND r.revoked_at IS NULL
        AND r.can_manage_consents = true
    ) AND authz.proxy_allows_category(v_consent.patient_id, COALESCE(v_consent.category, 'whole'))
    INTO v_is_proxy;
  END IF;

  IF NOT v_is_self AND NOT v_is_proxy THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_request_id IS NOT NULL THEN
    SELECT f.* INTO v_existing
    FROM authz.consent_revocation_fences f
    WHERE f.consent_id = v_consent.id AND f.request_id = p_request_id;
    IF FOUND THEN
      RETURN jsonb_build_object(
        'ok', true,
        'consent_id', v_consent.id,
        'status', v_consent.status,
        'revoked_at', v_existing.revoked_at,
        'fenced', true,
        'idempotent', true
      );
    END IF;
  END IF;

  UPDATE public.consents
  SET status = 'revoked',
      revoked_at = COALESCE(revoked_at, v_now),
      revoked_by = COALESCE(revoked_by, v_uid),
      revocation_reason = COALESCE(NULLIF(btrim(p_reason), ''), revocation_reason)
  WHERE id = v_consent.id;

  INSERT INTO authz.consent_revocation_fences (
    consent_id, patient_id, revoked_by, revoked_at, reason, request_id
  ) VALUES (
    v_consent.id, v_consent.patient_id, v_uid, v_now,
    NULLIF(btrim(p_reason), ''), p_request_id
  );

  UPDATE public.patients SET updated_at = v_now WHERE id = v_consent.patient_id;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    CASE WHEN v_is_self THEN 'patient' ELSE 'proxy' END,
    'consents',
    v_consent.id,
    'UPDATE',
    jsonb_build_object(
      'op', 'revoke_consent_atomic',
      'patient_id', v_consent.patient_id,
      'revoked_at', v_now,
      'fenced', true
    )
  );

  RETURN jsonb_build_object(
    'ok', true,
    'consent_id', v_consent.id,
    'status', 'revoked',
    'revoked_at', v_now,
    'fenced', true,
    'idempotent', false
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_revoke_consent_atomic(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_revoke_consent_atomic(uuid, text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_set_adolescent_confidentiality(
  p_relationship_id uuid,
  p_lock boolean,
  p_confidential_categories text[] DEFAULT '{}'::text[]
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_rel public.patient_relationships%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);

  SELECT r.* INTO v_rel
  FROM public.patient_relationships r
  JOIN public.patients p ON p.id = r.patient_id
  WHERE r.id = p_relationship_id AND p.user_id = v_uid
  FOR UPDATE OF r;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.patient_relationships
  SET adolescent_confidentiality_lock = COALESCE(p_lock, false),
      confidential_categories = COALESCE(p_confidential_categories, '{}'::text[])
  WHERE id = v_rel.id;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid, 'patient', 'patient_relationships', v_rel.id, 'UPDATE',
    jsonb_build_object('op', 'set_adolescent_confidentiality', 'lock', COALESCE(p_lock, false))
  );

  RETURN jsonb_build_object(
    'ok', true,
    'relationship_id', v_rel.id,
    'adolescent_confidentiality_lock', COALESCE(p_lock, false),
    'confidential_categories', COALESCE(p_confidential_categories, '{}'::text[])
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_set_adolescent_confidentiality(uuid, boolean, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_set_adolescent_confidentiality(uuid, boolean, text[]) TO authenticated;

-- ── 3. Campaign Deep Links, Account Recovery & Patient Feedback (SH01, SH02, SH10) ──
CREATE TABLE IF NOT EXISTS authz.campaign_deep_links (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  token_hash text NOT NULL UNIQUE CHECK (char_length(btrim(token_hash)) BETWEEN 16 AND 128),
  target_env text NOT NULL CHECK (target_env IN ('production', 'staging', 'demo')),
  facility_id uuid REFERENCES public.facilities(id) ON DELETE SET NULL,
  campaign_code text NOT NULL CHECK (char_length(btrim(campaign_code)) BETWEEN 1 AND 64),
  expires_at timestamptz NOT NULL,
  redeemed_at timestamptz,
  redeemed_by uuid REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

ALTER TABLE authz.campaign_deep_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.campaign_deep_links FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.campaign_deep_links FROM PUBLIC, anon, authenticated;

CREATE TRIGGER campaign_deep_links_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.campaign_deep_links
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE OR REPLACE FUNCTION public.api_redeem_campaign_deep_link(p_token_hash text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_link authz.campaign_deep_links%ROWTYPE;
  v_now timestamptz := clock_timestamp();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 60, 3600);

  IF p_token_hash IS NULL OR char_length(btrim(p_token_hash)) < 16 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_link
  FROM authz.campaign_deep_links
  WHERE token_hash = btrim(p_token_hash)
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'invalid_campaign_token' USING ERRCODE = 'P0001';
  END IF;

  IF v_link.expires_at <= v_now THEN
    RAISE EXCEPTION 'campaign_token_expired' USING ERRCODE = 'P0001';
  END IF;

  IF v_link.redeemed_at IS NOT NULL THEN
    RAISE EXCEPTION 'campaign_token_replayed' USING ERRCODE = 'P0001';
  END IF;

  UPDATE authz.campaign_deep_links
  SET redeemed_at = v_now,
      redeemed_by = v_uid
  WHERE id = v_link.id;

  RETURN jsonb_build_object(
    'ok', true,
    'target_env', v_link.target_env,
    'facility_id', v_link.facility_id,
    'campaign_code', v_link.campaign_code,
    'redeemed_at', v_now
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_redeem_campaign_deep_link(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_redeem_campaign_deep_link(text) TO authenticated;

CREATE TABLE IF NOT EXISTS authz.account_recovery_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES auth.users(id),
  matched_patient_id uuid REFERENCES public.patients(id),
  contact_channel text NOT NULL CHECK (contact_channel IN ('phone', 'email', 'cnic')),
  evidence_hash text NOT NULL CHECK (char_length(btrim(evidence_hash)) BETWEEN 16 AND 128),
  ambiguous_match boolean NOT NULL DEFAULT false,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'admin_review', 'approved', 'rejected')),
  reviewed_by uuid REFERENCES auth.users(id),
  reviewed_at timestamptz,
  request_id uuid NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

ALTER TABLE authz.account_recovery_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.account_recovery_requests FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.account_recovery_requests FROM PUBLIC, anon, authenticated;

CREATE TRIGGER account_recovery_requests_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.account_recovery_requests
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE OR REPLACE FUNCTION public.api_submit_account_recovery(
  p_contact_channel text,
  p_evidence_hash text,
  p_ambiguous_match boolean DEFAULT false,
  p_request_id uuid DEFAULT gen_random_uuid()
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_status text;
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 30, 3600);

  IF p_contact_channel NOT IN ('phone', 'email', 'cnic')
     OR p_evidence_hash IS NULL OR char_length(btrim(p_evidence_hash)) < 16
     OR p_request_id IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  v_status := CASE WHEN COALESCE(p_ambiguous_match, false) THEN 'admin_review' ELSE 'pending' END;

  INSERT INTO authz.account_recovery_requests (
    user_id, contact_channel, evidence_hash, ambiguous_match, status, request_id
  ) VALUES (
    v_uid, p_contact_channel, btrim(p_evidence_hash), COALESCE(p_ambiguous_match, false), v_status, p_request_id
  )
  ON CONFLICT (request_id) DO UPDATE SET request_id = EXCLUDED.request_id
  RETURNING id INTO v_id;

  RETURN jsonb_build_object(
    'ok', true,
    'recovery_id', v_id,
    'status', v_status,
    'requires_admin_review', COALESCE(p_ambiguous_match, false)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_submit_account_recovery(text, text, boolean, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_submit_account_recovery(text, text, boolean, uuid) TO authenticated;

CREATE TABLE IF NOT EXISTS authz.patient_feedback_entries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  patient_id uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  rating integer NOT NULL CHECK (rating BETWEEN 1 AND 5),
  assisted_support boolean NOT NULL DEFAULT false,
  preferred_language text NOT NULL DEFAULT 'en' CHECK (char_length(btrim(preferred_language)) BETWEEN 2 AND 16),
  feedback_cipher bytea NOT NULL,
  assigned_to uuid REFERENCES auth.users(id),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'assigned', 'closed')),
  request_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (patient_id, request_id)
);

CREATE INDEX IF NOT EXISTS idx_patient_feedback_facility
  ON authz.patient_feedback_entries (facility_id, created_at DESC);

ALTER TABLE authz.patient_feedback_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.patient_feedback_entries FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.patient_feedback_entries FROM PUBLIC, anon, authenticated;

CREATE TRIGGER patient_feedback_entries_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.patient_feedback_entries
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE OR REPLACE FUNCTION public.api_submit_patient_feedback(
  p_facility_id uuid,
  p_rating integer,
  p_feedback_text text,
  p_assisted_support boolean DEFAULT false,
  p_preferred_language text DEFAULT 'en',
  p_request_id uuid DEFAULT gen_random_uuid()
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_patient_id uuid;
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 60, 3600);

  IF p_facility_id IS NULL OR p_rating IS NULL OR p_rating NOT BETWEEN 1 AND 5
     OR p_feedback_text IS NULL OR char_length(btrim(p_feedback_text)) NOT BETWEEN 5 AND 2000
     OR p_request_id IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  SELECT p.id INTO v_patient_id
  FROM public.patients p
  WHERE p.user_id = v_uid AND p.merged_into IS NULL
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.patient_feedback_entries (
    facility_id, patient_id, rating, assisted_support, preferred_language, feedback_cipher, request_id
  ) VALUES (
    p_facility_id,
    v_patient_id,
    p_rating,
    COALESCE(p_assisted_support, false),
    COALESCE(NULLIF(btrim(p_preferred_language), ''), 'en'),
    authz.encrypt_phi_bound(btrim(p_feedback_text), 'patient_feedback|' || v_patient_id::text || '|' || p_request_id::text),
    p_request_id
  )
  ON CONFLICT (patient_id, request_id) DO UPDATE SET request_id = EXCLUDED.request_id
  RETURNING id INTO v_id;

  RETURN jsonb_build_object(
    'ok', true,
    'feedback_id', v_id,
    'assisted_support', COALESCE(p_assisted_support, false),
    'status', 'open'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_submit_patient_feedback(uuid, integer, text, boolean, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_submit_patient_feedback(uuid, integer, text, boolean, text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_get_facility_experience_summary(p_facility_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_total integer := 0;
  v_avg numeric := NULL;
  v_assisted integer := 0;
  v_breakdown jsonb := '[]'::jsonb;
BEGIN
  IF v_uid IS NULL OR p_facility_id IS NULL
     OR authz.is_active(v_uid) IS NOT TRUE
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 300, 3600);

  SELECT
    count(*)::integer,
    CASE WHEN count(*) >= 5 THEN round(avg(rating)::numeric, 2) ELSE NULL END,
    CASE WHEN count(*) >= 5 THEN count(*) FILTER (WHERE assisted_support)::integer ELSE NULL END
  INTO v_total, v_avg, v_assisted
  FROM authz.patient_feedback_entries
  WHERE facility_id = p_facility_id;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'rating', b.rating,
    'count', CASE WHEN b.cnt >= 5 THEN b.cnt ELSE NULL END,
    'suppressed', (b.cnt < 5)
  ) ORDER BY b.rating), '[]'::jsonb)
  INTO v_breakdown
  FROM (
    SELECT rating, count(*)::integer AS cnt
    FROM authz.patient_feedback_entries
    WHERE facility_id = p_facility_id
    GROUP BY rating
  ) b;

  RETURN jsonb_build_object(
    'ok', true,
    'facility_id', p_facility_id,
    'cohort_suppressed', (v_total < 5),
    'total_responses', CASE WHEN v_total >= 5 THEN v_total ELSE NULL END,
    'average_rating', v_avg,
    'assisted_support_count', v_assisted,
    'breakdown', v_breakdown
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_facility_experience_summary(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_facility_experience_summary(uuid) TO authenticated;

-- ── 4. Fail-Closed Symptom Navigation, Telehealth & Provider Credentials (SH06, CL01, CL11, A02) ──
CREATE TABLE IF NOT EXISTS authz.provider_credential_checks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  license_number text NOT NULL CHECK (char_length(btrim(license_number)) BETWEEN 3 AND 64),
  issuing_authority text NOT NULL CHECK (char_length(btrim(issuing_authority)) BETWEEN 2 AND 80),
  expires_at date,
  after_hours_roster boolean NOT NULL DEFAULT false,
  on_duty boolean NOT NULL DEFAULT false,
  verified_by uuid REFERENCES auth.users(id),
  verified_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (facility_id, user_id, license_number)
);

ALTER TABLE authz.provider_credential_checks ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.provider_credential_checks FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.provider_credential_checks FROM PUBLIC, anon, authenticated;

CREATE TRIGGER provider_credential_checks_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.provider_credential_checks
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE TABLE IF NOT EXISTS authz.symptom_routing_protocols (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  jurisdiction_code text NOT NULL CHECK (char_length(btrim(jurisdiction_code)) BETWEEN 2 AND 16),
  protocol_version text NOT NULL CHECK (char_length(btrim(protocol_version)) BETWEEN 1 AND 32),
  routing_rules jsonb NOT NULL DEFAULT '{}'::jsonb,
  emergency_red_flags jsonb NOT NULL DEFAULT '[]'::jsonb,
  approved_by uuid REFERENCES auth.users(id),
  approved_at timestamptz,
  active boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (active = false OR (approved_by IS NOT NULL AND approved_at IS NOT NULL))
);

ALTER TABLE authz.symptom_routing_protocols ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.symptom_routing_protocols FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.symptom_routing_protocols FROM PUBLIC, anon, authenticated;

CREATE TRIGGER symptom_routing_protocols_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.symptom_routing_protocols
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE OR REPLACE FUNCTION public.api_evaluate_symptom_routing(
  p_facility_id uuid,
  p_symptom_category text,
  p_red_flag_codes text[] DEFAULT '{}'::text[]
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_protocol authz.symptom_routing_protocols%ROWTYPE;
  v_has_coverage boolean := false;
  v_emergency_instructions text := 'If you have chest pain, severe shortness of breath, sudden weakness, uncontrolled bleeding, or altered consciousness, call emergency services or go to the nearest emergency department immediately.';
  v_red_flag_detected boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 300, 3600);

  v_red_flag_detected := COALESCE(cardinality(p_red_flag_codes), 0) > 0;

  IF p_facility_id IS NOT NULL THEN
    SELECT p.* INTO v_protocol
    FROM authz.symptom_routing_protocols p
    WHERE p.facility_id = p_facility_id
      AND p.active = true
      AND p.approved_by IS NOT NULL
      AND p.approved_at IS NOT NULL
    ORDER BY p.approved_at DESC
    LIMIT 1;

    SELECT EXISTS (
      SELECT 1
      FROM authz.provider_credential_checks c
      WHERE c.facility_id = p_facility_id
        AND c.on_duty = true
        AND c.verified_at IS NOT NULL
        AND (c.expires_at IS NULL OR c.expires_at >= CURRENT_DATE)
    ) INTO v_has_coverage;
  END IF;

  IF v_protocol.id IS NULL OR NOT v_has_coverage THEN
    RETURN jsonb_build_object(
      'ok', true,
      'status', 'protocol_not_approved',
      'staffed_route_available', false,
      'recommended_specialty', NULL,
      'red_flag_detected', v_red_flag_detected,
      'emergency_instructions', v_emergency_instructions,
      'emergency_red_flags', COALESCE(v_protocol.emergency_red_flags, '["chest_pain","severe_dyspnea","acute_neuro_deficit","uncontrolled_bleeding"]'::jsonb)
    );
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'status', CASE WHEN v_red_flag_detected THEN 'urgent_escalation' ELSE 'routed' END,
    'protocol_version', v_protocol.protocol_version,
    'staffed_route_available', true,
    'recommended_specialty', COALESCE(v_protocol.routing_rules ->> COALESCE(NULLIF(btrim(p_symptom_category), ''), 'general'), 'primary_care'),
    'red_flag_detected', v_red_flag_detected,
    'emergency_instructions', v_emergency_instructions,
    'emergency_red_flags', v_protocol.emergency_red_flags
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_evaluate_symptom_routing(uuid, text, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_evaluate_symptom_routing(uuid, text, text[]) TO authenticated;

CREATE TABLE IF NOT EXISTS authz.telehealth_session_attestations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  encounter_id uuid NOT NULL REFERENCES public.encounters(id) ON DELETE CASCADE UNIQUE,
  patient_id uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  patient_location_confirmed boolean NOT NULL DEFAULT false,
  location_jurisdiction text,
  telehealth_consent_given boolean NOT NULL DEFAULT false,
  exam_limitation_disclosed boolean NOT NULL DEFAULT false,
  connection_state text NOT NULL DEFAULT 'connected'
    CHECK (connection_state IN ('connected', 'reconnecting', 'dropped_fallback_phone', 'completed')),
  attested_by uuid NOT NULL REFERENCES auth.users(id),
  attested_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

ALTER TABLE authz.telehealth_session_attestations ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.telehealth_session_attestations FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.telehealth_session_attestations FROM PUBLIC, anon, authenticated;

CREATE TRIGGER telehealth_session_attestations_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.telehealth_session_attestations
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE OR REPLACE FUNCTION public.api_attest_telehealth_session(
  p_encounter_id uuid,
  p_location_jurisdiction text,
  p_telehealth_consent boolean,
  p_exam_limitation_disclosed boolean,
  p_connection_state text DEFAULT 'connected'
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_enc public.encounters%ROWTYPE;
BEGIN
  IF v_uid IS NULL OR p_encounter_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);

  IF p_connection_state NOT IN ('connected', 'reconnecting', 'dropped_fallback_phone', 'completed')
     OR NULLIF(btrim(p_location_jurisdiction), '') IS NULL
     OR p_telehealth_consent IS NOT TRUE
     OR p_exam_limitation_disclosed IS NOT TRUE THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  SELECT e.* INTO v_enc
  FROM public.encounters e
  WHERE e.id = p_encounter_id;

  IF NOT FOUND
     OR authz.is_active(v_uid) IS NOT TRUE
     OR authz.has_facility_access(v_enc.organization_id) IS NOT TRUE
     OR authz.has_patient_access(v_enc.patient_id, 'encounters') IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.telehealth_session_attestations (
    encounter_id, patient_id, patient_location_confirmed, location_jurisdiction,
    telehealth_consent_given, exam_limitation_disclosed, connection_state, attested_by
  ) VALUES (
    v_enc.id, v_enc.patient_id, true, btrim(p_location_jurisdiction),
    true, true, p_connection_state, v_uid
  )
  ON CONFLICT (encounter_id) DO UPDATE SET
    location_jurisdiction = EXCLUDED.location_jurisdiction,
    connection_state = EXCLUDED.connection_state,
    attested_by = EXCLUDED.attested_by,
    attested_at = clock_timestamp();

  RETURN jsonb_build_object(
    'ok', true,
    'encounter_id', v_enc.id,
    'connection_state', p_connection_state
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_attest_telehealth_session(uuid, text, boolean, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_attest_telehealth_session(uuid, text, boolean, boolean, text) TO authenticated;
