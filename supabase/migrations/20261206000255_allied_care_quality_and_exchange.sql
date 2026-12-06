-- Migration 0255: Allied Care Credentialed Templates, Entitlements & Plateau/Return Referral,
-- Private Facility Quality Measures (Cohort >= 5) & Incident Follow-Through,
-- and Fail-Closed Governed External Exchange Contracts.
-- Requirements: AH01, AH02, AH03, AH04, AH05, AH06, OP05, EX01, EX03, EX04, A12, A15, ST12, ST13

-- ── 1. Allied Care / Rehab Templates, Entitlements & Plateau Return Referral ──
ALTER TABLE authz.rehabilitation_journal
  DROP CONSTRAINT IF EXISTS rehabilitation_journal_event_kind_check;

ALTER TABLE authz.rehabilitation_journal
  ADD CONSTRAINT rehabilitation_journal_event_kind_check
  CHECK (event_kind IN ('baseline', 'progress', 'discharge', 'plateau', 'interrupted'));

CREATE TABLE IF NOT EXISTS authz.rehab_discipline_templates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  discipline text NOT NULL CHECK (discipline IN (
    'physiotherapy', 'occupational_therapy', 'speech_therapy', 'dietetics', 'psychology'
  )),
  instrument_code text NOT NULL CHECK (char_length(btrim(instrument_code)) BETWEEN 2 AND 32),
  required_credential text NOT NULL CHECK (char_length(btrim(required_credential)) BETWEEN 2 AND 80),
  interpreter_supported boolean NOT NULL DEFAULT false,
  approved_by uuid REFERENCES auth.users(id),
  approved_at timestamptz,
  active boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (facility_id, discipline, instrument_code),
  CHECK (active = false OR (approved_by IS NOT NULL AND approved_at IS NOT NULL))
);

ALTER TABLE authz.rehab_discipline_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.rehab_discipline_templates FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.rehab_discipline_templates FROM PUBLIC, anon, authenticated;

CREATE TRIGGER rehab_discipline_templates_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.rehab_discipline_templates
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE TABLE IF NOT EXISTS authz.rehab_visit_entitlements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  patient_id uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  plan_id uuid REFERENCES public.chronic_care_plans(id) ON DELETE CASCADE,
  authorized_sessions integer NOT NULL CHECK (authorized_sessions > 0),
  used_sessions integer NOT NULL DEFAULT 0 CHECK (used_sessions >= 0),
  valid_until date NOT NULL,
  payer_ref text NOT NULL CHECK (char_length(btrim(payer_ref)) BETWEEN 2 AND 80),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE INDEX IF NOT EXISTS idx_rehab_visit_entitlements_facility_patient
  ON authz.rehab_visit_entitlements (facility_id, patient_id, valid_until DESC);

ALTER TABLE authz.rehab_visit_entitlements ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.rehab_visit_entitlements FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.rehab_visit_entitlements FROM PUBLIC, anon, authenticated;

CREATE TRIGGER rehab_visit_entitlements_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.rehab_visit_entitlements
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE OR REPLACE FUNCTION public.api_consume_rehab_entitlement(
  p_facility_id uuid,
  p_entitlement_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_ent authz.rehab_visit_entitlements%ROWTYPE;
BEGIN
  IF v_uid IS NULL OR p_facility_id IS NULL OR p_entitlement_id IS NULL
     OR authz.is_active(v_uid) IS NOT TRUE
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE
     OR authz.has_permission('rehabilitation.plan.write', p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);

  SELECT * INTO v_ent
  FROM authz.rehab_visit_entitlements
  WHERE id = p_entitlement_id AND facility_id = p_facility_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF v_ent.valid_until < CURRENT_DATE THEN
    RAISE EXCEPTION 'rehab_entitlement_expired' USING ERRCODE = 'P0001';
  END IF;

  IF v_ent.used_sessions >= v_ent.authorized_sessions THEN
    RAISE EXCEPTION 'rehab_entitlement_exhausted' USING ERRCODE = 'P0001';
  END IF;

  UPDATE authz.rehab_visit_entitlements
  SET used_sessions = used_sessions + 1
  WHERE id = v_ent.id
  RETURNING * INTO v_ent;

  RETURN jsonb_build_object(
    'ok', true,
    'entitlement_id', v_ent.id,
    'authorized_sessions', v_ent.authorized_sessions,
    'used_sessions', v_ent.used_sessions,
    'remaining_sessions', v_ent.authorized_sessions - v_ent.used_sessions,
    'valid_until', v_ent.valid_until
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_consume_rehab_entitlement(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_consume_rehab_entitlement(uuid, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_record_rehab_plateau_and_return_referral(
  p_facility_id uuid,
  p_encounter_id uuid,
  p_plan_id uuid,
  p_event_kind text,
  p_note text,
  p_target_specialty text,
  p_reason_text text,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_visit public.encounters;
  v_plan public.chronic_care_plans%ROWTYPE;
  v_seq integer;
  v_referral_id uuid;
  v_entry jsonb;
BEGIN
  v_visit := authz.rehabilitation_encounter(p_facility_id, p_encounter_id, true);
  PERFORM authz.rate_limit('clinical_write', 120, 3600);

  IF p_event_kind NOT IN ('plateau', 'interrupted')
     OR p_plan_id IS NULL OR p_request_id IS NULL
     OR NULLIF(btrim(p_note), '') IS NULL
     OR char_length(btrim(p_target_specialty)) < 2
     OR char_length(btrim(p_reason_text)) < 10 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_plan
  FROM public.chronic_care_plans
  WHERE id = p_plan_id AND facility_id = p_facility_id AND patient_id = v_visit.patient_id
    AND category = 'rehabilitation'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF v_plan.status <> 'active' THEN
    RAISE EXCEPTION 'rehabilitation_plan_closed' USING ERRCODE = 'P0001';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(v_visit.id::text || '|' || v_uid::text || '|' || p_request_id::text, 0));

  SELECT COALESCE(MAX(sequence), 0) + 1 INTO v_seq
  FROM authz.rehabilitation_journal
  WHERE plan_id = v_plan.id;

  v_entry := jsonb_build_object(
    'event_kind', p_event_kind,
    'note', btrim(p_note),
    'target_specialty', btrim(p_target_specialty),
    'reason', btrim(p_reason_text)
  );

  INSERT INTO authz.rehabilitation_journal (
    plan_id, sequence, encounter_id, actor_id, request_id, event_kind, event_cipher
  ) VALUES (
    v_plan.id, v_seq, v_visit.id, v_uid, p_request_id, p_event_kind,
    authz.encrypt_phi_bound(v_entry::text, 'rehabilitation|' || v_plan.id::text || '|' || v_seq::text)
  );

  INSERT INTO public.clinical_referrals (
    patient_id, encounter_id, from_facility_id, referring_user_id,
    target_specialty, priority, status, reason_text
  ) VALUES (
    v_visit.patient_id, v_visit.id, p_facility_id, v_uid,
    btrim(p_target_specialty), 'routine', 'pending', btrim(p_reason_text)
  ) RETURNING id INTO v_referral_id;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid, authz.current_role_at(p_facility_id), 'rehabilitation_journal', v_plan.id, 'INSERT',
    jsonb_build_object('op', 'rehab_plateau_return_referral', 'event_kind', p_event_kind, 'referral_id', v_referral_id)
  );

  RETURN jsonb_build_object(
    'ok', true,
    'plan_id', v_plan.id,
    'sequence', v_seq,
    'event_kind', p_event_kind,
    'referral_id', v_referral_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_record_rehab_plateau_and_return_referral(uuid, uuid, uuid, text, text, text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_record_rehab_plateau_and_return_referral(uuid, uuid, uuid, text, text, text, text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_get_rehab_governance_context(
  p_facility_id uuid,
  p_patient_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_templates jsonb := '[]'::jsonb;
  v_entitlements jsonb := '[]'::jsonb;
BEGIN
  IF v_uid IS NULL OR p_facility_id IS NULL
     OR authz.is_active(v_uid) IS NOT TRUE
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 300, 3600);

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', t.id,
    'discipline', t.discipline,
    'instrument_code', t.instrument_code,
    'required_credential', t.required_credential,
    'interpreter_supported', t.interpreter_supported,
    'active', t.active
  ) ORDER BY t.discipline, t.instrument_code), '[]'::jsonb)
  INTO v_templates
  FROM authz.rehab_discipline_templates t
  WHERE t.facility_id = p_facility_id AND t.active = true;

  IF p_patient_id IS NOT NULL THEN
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'id', e.id,
      'authorized_sessions', e.authorized_sessions,
      'used_sessions', e.used_sessions,
      'remaining_sessions', GREATEST(0, e.authorized_sessions - e.used_sessions),
      'valid_until', e.valid_until,
      'payer_ref', e.payer_ref
    ) ORDER BY e.valid_until DESC), '[]'::jsonb)
    INTO v_entitlements
    FROM authz.rehab_visit_entitlements e
    WHERE e.facility_id = p_facility_id AND e.patient_id = p_patient_id;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'templates', v_templates,
    'entitlements', v_entitlements
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_rehab_governance_context(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_rehab_governance_context(uuid, uuid) TO authenticated;

-- ── 2. Private Facility Quality Measures & Incident Follow-Through (OP05, A15, ST12) ──
CREATE TABLE IF NOT EXISTS authz.quality_measure_definitions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  measure_code text NOT NULL CHECK (char_length(btrim(measure_code)) BETWEEN 2 AND 48),
  title text NOT NULL CHECK (char_length(btrim(title)) BETWEEN 3 AND 160),
  numerator_definition text NOT NULL CHECK (char_length(btrim(numerator_definition)) >= 5),
  denominator_definition text NOT NULL CHECK (char_length(btrim(denominator_definition)) >= 5),
  approved_by uuid REFERENCES auth.users(id),
  approved_at timestamptz,
  active boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (facility_id, measure_code),
  CHECK (active = false OR (approved_by IS NOT NULL AND approved_at IS NOT NULL))
);

ALTER TABLE authz.quality_measure_definitions ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.quality_measure_definitions FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.quality_measure_definitions FROM PUBLIC, anon, authenticated;

CREATE TRIGGER quality_measure_definitions_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.quality_measure_definitions
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE TABLE IF NOT EXISTS authz.quality_measure_observations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  measure_id uuid NOT NULL REFERENCES authz.quality_measure_definitions(id) ON DELETE CASCADE,
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  numerator_count integer NOT NULL CHECK (numerator_count >= 0),
  denominator_count integer NOT NULL CHECK (denominator_count >= 0 AND numerator_count <= denominator_count),
  period_start timestamptz NOT NULL,
  period_end timestamptz NOT NULL,
  recorded_by uuid NOT NULL REFERENCES auth.users(id),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (period_end > period_start AND period_end <= clock_timestamp())
);

ALTER TABLE authz.quality_measure_observations ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.quality_measure_observations FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.quality_measure_observations FROM PUBLIC, anon, authenticated;

CREATE TRIGGER quality_measure_observations_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.quality_measure_observations
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE TABLE IF NOT EXISTS authz.quality_incidents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  title text NOT NULL CHECK (char_length(btrim(title)) BETWEEN 3 AND 160),
  severity text NOT NULL CHECK (severity IN ('low', 'moderate', 'high', 'critical')),
  root_cause_cipher bytea,
  closure_owner uuid REFERENCES auth.users(id),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'investigating', 'closed')),
  occurred_at timestamptz NOT NULL,
  closed_at timestamptz,
  created_by uuid NOT NULL REFERENCES auth.users(id),
  request_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (facility_id, request_id),
  CHECK (occurred_at <= clock_timestamp())
);

ALTER TABLE authz.quality_incidents ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.quality_incidents FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.quality_incidents FROM PUBLIC, anon, authenticated;

CREATE TRIGGER quality_incidents_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.quality_incidents
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE OR REPLACE FUNCTION public.api_record_quality_observation(
  p_facility_id uuid,
  p_measure_id uuid,
  p_numerator integer,
  p_denominator integer,
  p_period_start timestamptz,
  p_period_end timestamptz
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_id uuid;
BEGIN
  IF v_uid IS NULL OR p_facility_id IS NULL
     OR authz.is_active(v_uid) IS NOT TRUE
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);

  IF p_measure_id IS NULL OR p_numerator IS NULL OR p_denominator IS NULL
     OR p_numerator < 0 OR p_denominator < 0 OR p_numerator > p_denominator
     OR p_period_start IS NULL OR p_period_end IS NULL
     OR p_period_end <= p_period_start OR p_period_end > clock_timestamp() THEN
    RAISE EXCEPTION 'invalid_clock_or_measure' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.quality_measure_observations (
    measure_id, facility_id, numerator_count, denominator_count, period_start, period_end, recorded_by
  ) VALUES (
    p_measure_id, p_facility_id, p_numerator, p_denominator, p_period_start, p_period_end, v_uid
  ) RETURNING id INTO v_id;

  RETURN jsonb_build_object(
    'ok', true,
    'observation_id', v_id,
    'cohort_suppressed', (p_denominator < 5)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_record_quality_observation(uuid, uuid, integer, integer, timestamptz, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_record_quality_observation(uuid, uuid, integer, integer, timestamptz, timestamptz) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_upsert_quality_incident(
  p_facility_id uuid,
  p_title text,
  p_severity text,
  p_root_cause text,
  p_occurred_at timestamptz,
  p_status text DEFAULT 'open',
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
  v_id uuid;
BEGIN
  IF v_uid IS NULL OR p_facility_id IS NULL
     OR authz.is_active(v_uid) IS NOT TRUE
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);

  IF p_title IS NULL OR char_length(btrim(p_title)) NOT BETWEEN 3 AND 160
     OR p_severity NOT IN ('low', 'moderate', 'high', 'critical')
     OR p_status NOT IN ('open', 'investigating', 'closed')
     OR p_occurred_at IS NULL OR p_occurred_at > clock_timestamp()
     OR p_request_id IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.quality_incidents (
    facility_id, title, severity, root_cause_cipher, closure_owner, status, occurred_at,
    closed_at, created_by, request_id
  ) VALUES (
    p_facility_id, btrim(p_title), p_severity,
    CASE WHEN NULLIF(btrim(p_root_cause), '') IS NOT NULL
      THEN authz.encrypt_phi_bound(btrim(p_root_cause), 'quality_incident|' || p_facility_id::text || '|' || p_request_id::text)
      ELSE NULL END,
    v_uid, p_status, p_occurred_at,
    CASE WHEN p_status = 'closed' THEN clock_timestamp() ELSE NULL END,
    v_uid, p_request_id
  )
  ON CONFLICT (facility_id, request_id) DO UPDATE SET
    status = EXCLUDED.status,
    closed_at = COALESCE(authz.quality_incidents.closed_at, EXCLUDED.closed_at)
  RETURNING id INTO v_id;

  RETURN jsonb_build_object('ok', true, 'incident_id', v_id, 'status', p_status);
END;
$$;

REVOKE ALL ON FUNCTION public.api_upsert_quality_incident(uuid, text, text, text, timestamptz, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_upsert_quality_incident(uuid, text, text, text, timestamptz, text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_get_facility_quality_dashboard(p_facility_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_measures jsonb := '[]'::jsonb;
  v_incidents jsonb := '[]'::jsonb;
BEGIN
  IF v_uid IS NULL OR p_facility_id IS NULL
     OR authz.is_active(v_uid) IS NOT TRUE
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 300, 3600);

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', d.id,
    'measure_code', d.measure_code,
    'title', d.title,
    'numerator_definition', d.numerator_definition,
    'denominator_definition', d.denominator_definition,
    'denominator_count', COALESCE(o.denominator_count, 0),
    'cohort_suppressed', (COALESCE(o.denominator_count, 0) < 5),
    'numerator_count', CASE WHEN COALESCE(o.denominator_count, 0) >= 5 THEN o.numerator_count ELSE NULL END,
    'rate_percent', CASE WHEN COALESCE(o.denominator_count, 0) >= 5
      THEN round((o.numerator_count::numeric / o.denominator_count::numeric) * 100, 1)
      ELSE NULL END,
    'period_end', o.period_end
  ) ORDER BY d.measure_code), '[]'::jsonb)
  INTO v_measures
  FROM authz.quality_measure_definitions d
  LEFT JOIN LATERAL (
    SELECT * FROM authz.quality_measure_observations obs
    WHERE obs.measure_id = d.id
    ORDER BY obs.period_end DESC
    LIMIT 1
  ) o ON true
  WHERE d.facility_id = p_facility_id AND d.active = true;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', i.id,
    'title', i.title,
    'severity', i.severity,
    'status', i.status,
    'occurred_at', i.occurred_at,
    'closed_at', i.closed_at
  ) ORDER BY i.occurred_at DESC), '[]'::jsonb)
  INTO v_incidents
  FROM authz.quality_incidents i
  WHERE i.facility_id = p_facility_id;

  RETURN jsonb_build_object(
    'ok', true,
    'facility_id', p_facility_id,
    'measures', v_measures,
    'incidents', v_incidents
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_facility_quality_dashboard(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_facility_quality_dashboard(uuid) TO authenticated;

-- ── 3. Governed External Exchange Contracts (EX01, EX03, EX04, ST13) ──────────
CREATE TABLE IF NOT EXISTS authz.external_exchange_profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  partner_name text NOT NULL CHECK (char_length(btrim(partner_name)) BETWEEN 2 AND 120),
  profile_url text NOT NULL CHECK (char_length(btrim(profile_url)) BETWEEN 8 AND 240),
  jurisdiction_code text NOT NULL CHECK (char_length(btrim(jurisdiction_code)) BETWEEN 2 AND 16),
  release_version text NOT NULL CHECK (char_length(btrim(release_version)) BETWEEN 1 AND 32),
  verified_by uuid REFERENCES auth.users(id),
  verified_at timestamptz,
  active boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (active = false OR (verified_by IS NOT NULL AND verified_at IS NOT NULL))
);

ALTER TABLE authz.external_exchange_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.external_exchange_profiles FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.external_exchange_profiles FROM PUBLIC, anon, authenticated;

CREATE TRIGGER external_exchange_profiles_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.external_exchange_profiles
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE TABLE IF NOT EXISTS authz.public_health_disclosures (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  disclosure_basis text NOT NULL CHECK (char_length(btrim(disclosure_basis)) >= 5),
  case_definition text NOT NULL CHECK (char_length(btrim(case_definition)) >= 5),
  recipient_authority text NOT NULL CHECK (char_length(btrim(recipient_authority)) >= 3),
  recipient_verified_by uuid REFERENCES auth.users(id),
  recipient_verified_at timestamptz,
  status text NOT NULL DEFAULT 'pending_approval' CHECK (status IN ('pending_approval', 'approved', 'refused')),
  created_by uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

ALTER TABLE authz.public_health_disclosures ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.public_health_disclosures FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.public_health_disclosures FROM PUBLIC, anon, authenticated;

CREATE TRIGGER public_health_disclosures_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.public_health_disclosures
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE TABLE IF NOT EXISTS authz.research_data_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  purpose_limitation text NOT NULL CHECK (char_length(btrim(purpose_limitation)) >= 10),
  requester_org text NOT NULL CHECK (char_length(btrim(requester_org)) >= 3),
  reidentification_review_status text NOT NULL DEFAULT 'pending'
    CHECK (reidentification_review_status IN ('pending', 'approved', 'refused')),
  reviewed_by uuid REFERENCES auth.users(id),
  reviewed_at timestamptz,
  created_by uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

ALTER TABLE authz.research_data_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.research_data_requests FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.research_data_requests FROM PUBLIC, anon, authenticated;

CREATE TRIGGER research_data_requests_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.research_data_requests
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE OR REPLACE FUNCTION public.api_evaluate_governed_disclosure(
  p_facility_id uuid,
  p_kind text,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_ph authz.public_health_disclosures%ROWTYPE;
  v_res authz.research_data_requests%ROWTYPE;
BEGIN
  IF v_uid IS NULL OR p_facility_id IS NULL OR p_request_id IS NULL
     OR authz.is_active(v_uid) IS NOT TRUE
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 120, 3600);

  IF p_kind = 'public_health' THEN
    SELECT * INTO v_ph
    FROM authz.public_health_disclosures
    WHERE id = p_request_id AND facility_id = p_facility_id;

    IF NOT FOUND OR v_ph.status <> 'approved' OR v_ph.recipient_verified_at IS NULL THEN
      RETURN jsonb_build_object(
        'ok', true,
        'authorized', false,
        'rows_released', 0,
        'reason', 'approval_required'
      );
    END IF;

    RETURN jsonb_build_object(
      'ok', true,
      'authorized', true,
      'kind', 'public_health',
      'disclosure_basis', v_ph.disclosure_basis,
      'recipient_verified_at', v_ph.recipient_verified_at
    );
  ELSIF p_kind = 'research' THEN
    SELECT * INTO v_res
    FROM authz.research_data_requests
    WHERE id = p_request_id AND facility_id = p_facility_id;

    IF NOT FOUND OR v_res.reidentification_review_status <> 'approved' OR v_res.reviewed_at IS NULL THEN
      RETURN jsonb_build_object(
        'ok', true,
        'authorized', false,
        'rows_released', 0,
        'reason', 'reidentification_signoff_required'
      );
    END IF;

    RETURN jsonb_build_object(
      'ok', true,
      'authorized', true,
      'kind', 'research',
      'purpose_limitation', v_res.purpose_limitation,
      'reviewed_at', v_res.reviewed_at
    );
  ELSE
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.api_evaluate_governed_disclosure(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_evaluate_governed_disclosure(uuid, text, uuid) TO authenticated;
