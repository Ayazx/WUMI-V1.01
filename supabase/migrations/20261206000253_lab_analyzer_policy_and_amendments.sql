-- Laboratory governance: performing-lab analyzer/method/specimen policy with reference
-- intervals, decision limits and critical limits kept distinct; specimen accession,
-- rejection and recollect lineage; signed corrected/amended report lineage with
-- critical re-evaluation; signed legacy attestation; duplicate-safe accession charges.
-- (LB01-LB03, LB05, LB06, ST05, ST06, A08, A09)
--
-- No reference interval, critical limit or price is seeded. A lab with no approved
-- policy reports "unconfigured" and keeps the established manual-critical behaviour.

INSERT INTO authz.permissions (permission, description) VALUES
  ('lab.policy.propose', 'Propose performing-lab analyzer, method and interval policies'),
  ('lab.policy.approve', 'Approve or retire performing-lab analyzer policies (laboratory director)'),
  ('lab.specimen.manage', 'Accession, reject and request recollection of specimens'),
  ('lab.report.amend', 'Sign corrected or amended laboratory reports and legacy attestations'),
  ('lab.billing.manage', 'Post, reverse and reconcile laboratory accession charges')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('lab_technician', 'lab.policy.propose'),
  ('lab_technician', 'lab.specimen.manage'),
  ('lab_admin', 'lab.policy.propose'),
  ('lab_admin', 'lab.policy.approve'),
  ('lab_admin', 'lab.specimen.manage'),
  ('lab_admin', 'lab.report.amend'),
  ('lab_admin', 'lab.billing.manage')
ON CONFLICT (role, permission) DO NOTHING;

-- ── LB01 / ST05: analyzer, method, specimen and interval policy ─────────────────────────
CREATE TABLE authz.lab_analyzer_policies (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  loinc_system text NOT NULL DEFAULT 'http://loinc.org' CHECK (loinc_system = 'http://loinc.org'),
  loinc_code text NOT NULL,
  analyzer_name text NOT NULL CHECK (length(btrim(analyzer_name)) BETWEEN 2 AND 120),
  method_name text NOT NULL CHECK (length(btrim(method_name)) BETWEEN 2 AND 120),
  specimen_type text NOT NULL CHECK (length(btrim(specimen_type)) BETWEEN 2 AND 80),
  unit text NOT NULL CHECK (length(btrim(unit)) BETWEEN 1 AND 40),
  age_group text NOT NULL CHECK (age_group IN ('neonate', 'pediatric', 'adult', 'geriatric', 'all')),
  sex_scope text NOT NULL CHECK (sex_scope IN ('male', 'female', 'all')),
  -- Three distinct concepts, never conflated: the reference interval, the clinical decision
  -- limit narrative, and the critical (call-back) limits.
  ref_low numeric,
  ref_high numeric,
  decision_limit_note text CHECK (decision_limit_note IS NULL OR length(btrim(decision_limit_note)) BETWEEN 3 AND 600),
  critical_low numeric,
  critical_high numeric,
  proposed_by uuid NOT NULL REFERENCES auth.users(id),
  proposed_at timestamptz NOT NULL DEFAULT now(),
  approved_by uuid REFERENCES auth.users(id),
  approved_at timestamptz,
  effective_from timestamptz NOT NULL,
  retired_at timestamptz,
  retired_by uuid REFERENCES auth.users(id),
  request_id uuid NOT NULL,
  request_digest text NOT NULL,
  FOREIGN KEY (loinc_system, loinc_code) REFERENCES public.codes(system, code),
  UNIQUE (facility_id, request_id),
  CHECK (num_nonnulls(ref_low, ref_high, critical_low, critical_high, decision_limit_note) > 0),
  CHECK (ref_low IS NULL OR ref_high IS NULL OR ref_low <= ref_high),
  CHECK (critical_low IS NULL OR critical_high IS NULL OR critical_low < critical_high),
  CHECK (critical_low IS NULL OR ref_low IS NULL OR critical_low <= ref_low),
  CHECK (critical_high IS NULL OR ref_high IS NULL OR critical_high >= ref_high),
  CHECK ((approved_by IS NULL) = (approved_at IS NULL)),
  CHECK (approved_by IS NULL OR approved_by <> proposed_by),
  CHECK ((retired_at IS NULL) = (retired_by IS NULL))
);
-- One approved interval in force per analyte, specimen, unit and demographic band.
CREATE UNIQUE INDEX lab_analyzer_policies_one_active
  ON authz.lab_analyzer_policies (facility_id, loinc_code, lower(specimen_type), unit, age_group, sex_scope)
  WHERE approved_at IS NOT NULL AND retired_at IS NULL;
CREATE INDEX lab_analyzer_policies_lookup ON authz.lab_analyzer_policies (facility_id, loinc_code);

-- ── LB02 / LB03 / A08: specimen accession and recollect lineage ─────────────────────────
CREATE TABLE authz.lab_specimens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  service_request_id uuid NOT NULL REFERENCES public.service_requests(id),
  accession_barcode text NOT NULL CHECK (accession_barcode ~ '^[A-Za-z0-9][A-Za-z0-9._-]{3,63}$'),
  specimen_type text NOT NULL CHECK (length(btrim(specimen_type)) BETWEEN 2 AND 80),
  collected_at timestamptz NOT NULL,
  status text NOT NULL DEFAULT 'accessioned' CHECK (status IN ('accessioned', 'rejected', 'recollect_requested', 'completed')),
  rejection_reason text CHECK (rejection_reason IS NULL OR rejection_reason IN
    ('hemolyzed', 'clotted', 'insufficient_volume', 'mislabelled', 'wrong_container', 'transport_delay', 'other')),
  rejection_note_cipher bytea,
  rejected_by uuid REFERENCES auth.users(id),
  rejected_at timestamptz,
  replaces_specimen_id uuid UNIQUE REFERENCES authz.lab_specimens(id),
  accessioned_by uuid NOT NULL REFERENCES auth.users(id),
  accessioned_at timestamptz NOT NULL DEFAULT now(),
  completed_at timestamptz,
  request_id uuid NOT NULL,
  request_digest text NOT NULL,
  UNIQUE (facility_id, accession_barcode),
  UNIQUE (facility_id, request_id),
  CHECK ((status IN ('rejected', 'recollect_requested')) = (rejection_reason IS NOT NULL AND rejected_by IS NOT NULL AND rejected_at IS NOT NULL)),
  CHECK ((status = 'completed') = (completed_at IS NOT NULL))
);
CREATE INDEX lab_specimens_request ON authz.lab_specimens (service_request_id);
CREATE INDEX lab_specimens_facility ON authz.lab_specimens (facility_id, accessioned_at DESC);

-- ── LB05 / ST06 / A09: immutable amendment lineage and legacy attestation ───────────────
CREATE TABLE authz.lab_report_amendments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  diagnostic_report_id uuid NOT NULL REFERENCES public.diagnostic_reports(id),
  amendment_seq integer NOT NULL CHECK (amendment_seq >= 1),
  prior_status text NOT NULL CHECK (prior_status IN ('final', 'amended', 'corrected')),
  new_status text NOT NULL CHECK (new_status IN ('amended', 'corrected')),
  reason_cipher bytea NOT NULL,
  changes_cipher bytea NOT NULL,
  changed_observation_ids uuid[] NOT NULL CHECK (cardinality(changed_observation_ids) > 0),
  critical_after boolean NOT NULL,
  critical_alert_id uuid REFERENCES public.lab_critical_alerts(id),
  signature_digest text NOT NULL CHECK (signature_digest ~ '^[0-9a-f]{64}$'),
  amended_by uuid NOT NULL REFERENCES auth.users(id),
  amended_at timestamptz NOT NULL DEFAULT now(),
  request_id uuid NOT NULL,
  request_digest text NOT NULL,
  UNIQUE (diagnostic_report_id, amendment_seq),
  UNIQUE (facility_id, request_id)
);

CREATE TABLE authz.lab_legacy_report_attestations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  diagnostic_report_id uuid NOT NULL UNIQUE REFERENCES public.diagnostic_reports(id),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  attestation_cipher bytea NOT NULL,
  signature_digest text NOT NULL CHECK (signature_digest ~ '^[0-9a-f]{64}$'),
  attested_by uuid NOT NULL REFERENCES auth.users(id),
  attested_at timestamptz NOT NULL DEFAULT now(),
  request_id uuid NOT NULL,
  UNIQUE (facility_id, request_id)
);

-- ── LB06: duplicate-safe accession charges ───────────────────────────────────────────────
CREATE TABLE authz.lab_accession_charges (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  service_request_id uuid NOT NULL REFERENCES public.service_requests(id),
  specimen_id uuid NOT NULL REFERENCES authz.lab_specimens(id),
  accession_barcode text NOT NULL,
  partner_facility_id uuid REFERENCES public.facilities(id),
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  status text NOT NULL DEFAULT 'posted' CHECK (status IN ('posted', 'rejected', 'reversed')),
  status_reason_cipher bytea,
  status_changed_by uuid REFERENCES auth.users(id),
  status_changed_at timestamptz,
  posted_by uuid NOT NULL REFERENCES auth.users(id),
  posted_at timestamptz NOT NULL DEFAULT now(),
  request_id uuid NOT NULL,
  request_digest text NOT NULL,
  UNIQUE (facility_id, service_request_id, accession_barcode),
  UNIQUE (facility_id, request_id),
  CHECK ((status = 'posted') = (status_changed_at IS NULL AND status_changed_by IS NULL AND status_reason_cipher IS NULL))
);
CREATE INDEX lab_accession_charges_facility ON authz.lab_accession_charges (facility_id, posted_at DESC);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['lab_analyzer_policies', 'lab_specimens', 'lab_report_amendments',
    'lab_legacy_report_attestations', 'lab_accession_charges'] LOOP
    EXECUTE format('ALTER TABLE authz.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON authz.%I FROM PUBLIC, anon, authenticated', t);
    EXECUTE format('CREATE TRIGGER %I BEFORE INSERT OR UPDATE ON authz.%I FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write()',
      t || '_write_guard', t);
    EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON authz.%I FOR EACH ROW EXECUTE FUNCTION authz.audit_row()',
      t || '_audit', t);
  END LOOP;
END;
$$;

-- Lineage and attestations are append-only, including for privileged sessions.
CREATE FUNCTION authz.lab_lineage_append_only()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'lab_lineage_immutable' USING ERRCODE = 'P0001';
END;
$$;
REVOKE ALL ON FUNCTION authz.lab_lineage_append_only() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER lab_report_amendments_immutable BEFORE UPDATE OR DELETE ON authz.lab_report_amendments
  FOR EACH ROW EXECUTE FUNCTION authz.lab_lineage_append_only();
CREATE TRIGGER lab_legacy_report_attestations_immutable BEFORE UPDATE OR DELETE ON authz.lab_legacy_report_attestations
  FOR EACH ROW EXECUTE FUNCTION authz.lab_lineage_append_only();

-- Policy content is frozen once proposed; only approval (once) and retirement (once) move.
CREATE FUNCTION authz.guard_lab_policy_change()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'lab_lineage_immutable' USING ERRCODE = 'P0001';
  END IF;
  IF (NEW.facility_id, NEW.loinc_code, NEW.analyzer_name, NEW.method_name, NEW.specimen_type, NEW.unit, NEW.age_group,
      NEW.sex_scope, NEW.ref_low, NEW.ref_high, NEW.decision_limit_note, NEW.critical_low, NEW.critical_high,
      NEW.proposed_by, NEW.proposed_at, NEW.effective_from, NEW.request_id, NEW.request_digest)
     IS DISTINCT FROM
     (OLD.facility_id, OLD.loinc_code, OLD.analyzer_name, OLD.method_name, OLD.specimen_type, OLD.unit, OLD.age_group,
      OLD.sex_scope, OLD.ref_low, OLD.ref_high, OLD.decision_limit_note, OLD.critical_low, OLD.critical_high,
      OLD.proposed_by, OLD.proposed_at, OLD.effective_from, OLD.request_id, OLD.request_digest)
     OR (OLD.approved_at IS NOT NULL AND (NEW.approved_at, NEW.approved_by) IS DISTINCT FROM (OLD.approved_at, OLD.approved_by))
     OR (OLD.retired_at IS NOT NULL AND (NEW.retired_at, NEW.retired_by) IS DISTINCT FROM (OLD.retired_at, OLD.retired_by)) THEN
    RAISE EXCEPTION 'lab_lineage_immutable' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.guard_lab_policy_change() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER lab_analyzer_policies_guard BEFORE UPDATE OR DELETE ON authz.lab_analyzer_policies
  FOR EACH ROW EXECUTE FUNCTION authz.guard_lab_policy_change();

-- Specimen identity is frozen; status only moves forward from accessioned.
CREATE FUNCTION authz.guard_lab_specimen_change()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'lab_lineage_immutable' USING ERRCODE = 'P0001';
  END IF;
  IF (NEW.facility_id, NEW.service_request_id, NEW.accession_barcode, NEW.specimen_type, NEW.collected_at,
      NEW.replaces_specimen_id, NEW.accessioned_by, NEW.accessioned_at, NEW.request_id, NEW.request_digest)
     IS DISTINCT FROM
     (OLD.facility_id, OLD.service_request_id, OLD.accession_barcode, OLD.specimen_type, OLD.collected_at,
      OLD.replaces_specimen_id, OLD.accessioned_by, OLD.accessioned_at, OLD.request_id, OLD.request_digest)
     OR (NEW.status IS DISTINCT FROM OLD.status AND OLD.status <> 'accessioned') THEN
    RAISE EXCEPTION 'specimen_transition_invalid' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.guard_lab_specimen_change() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER lab_specimens_guard BEFORE UPDATE OR DELETE ON authz.lab_specimens
  FOR EACH ROW EXECUTE FUNCTION authz.guard_lab_specimen_change();

-- A charge is never deleted and its amount never rewritten; only one status change.
CREATE FUNCTION authz.guard_lab_charge_change()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'DELETE' OR OLD.status <> 'posted'
     OR (NEW.facility_id, NEW.service_request_id, NEW.specimen_id, NEW.accession_barcode, NEW.partner_facility_id,
         NEW.amount, NEW.currency, NEW.posted_by, NEW.posted_at, NEW.request_id, NEW.request_digest)
        IS DISTINCT FROM
        (OLD.facility_id, OLD.service_request_id, OLD.specimen_id, OLD.accession_barcode, OLD.partner_facility_id,
         OLD.amount, OLD.currency, OLD.posted_by, OLD.posted_at, OLD.request_id, OLD.request_digest) THEN
    RAISE EXCEPTION 'lab_charge_immutable' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.guard_lab_charge_change() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER lab_accession_charges_guard BEFORE UPDATE OR DELETE ON authz.lab_accession_charges
  FOR EACH ROW EXECUTE FUNCTION authz.guard_lab_charge_change();

-- Releasing a lab report completes the accessioned specimens of that order at the holding lab.
CREATE FUNCTION authz.complete_lab_specimens_on_release()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  UPDATE authz.lab_specimens s SET status = 'completed', completed_at = now()
  FROM public.service_requests sr
  WHERE sr.id = NEW.service_request_id AND s.service_request_id = sr.id
    AND s.facility_id = sr.accepted_by_org AND s.status = 'accessioned';
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.complete_lab_specimens_on_release() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER trg_complete_lab_specimens_on_release
  AFTER UPDATE OF status ON public.diagnostic_reports
  FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM 'final' AND NEW.status = 'final' AND NEW.service_request_id IS NOT NULL)
  EXECUTE FUNCTION authz.complete_lab_specimens_on_release();

-- ── Helpers ──────────────────────────────────────────────────────────────────────────────
CREATE FUNCTION authz.require_lab_governance_access(p_facility_id uuid, p_permission text)
RETURNS void LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_facility_id IS NULL
     OR authz.is_active((SELECT auth.uid())) IS NOT TRUE
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE
     OR authz.has_permission(p_permission, p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION authz.require_lab_governance_access(uuid, text) FROM PUBLIC, anon, authenticated;

-- Server-verified re-authentication, the same pattern as report publication.
CREATE FUNCTION authz.require_lab_stepup(p_password text)
RETURNS void LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_hash text;
BEGIN
  SELECT u.encrypted_password INTO v_hash FROM auth.users u WHERE u.id = (SELECT auth.uid());
  IF p_password IS NULL OR p_password = '' OR v_hash IS NULL OR v_hash = ''
     OR v_hash <> extensions.crypt(p_password, v_hash) THEN
    RAISE EXCEPTION 'reauth_required' USING ERRCODE = 'P0001';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION authz.require_lab_stepup(text) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION authz.lab_age_group(p_birth_date date, p_at date)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = ''
AS $$
  SELECT CASE
    WHEN p_birth_date IS NULL THEN NULL
    WHEN p_at - p_birth_date < 28 THEN 'neonate'
    WHEN age(p_at, p_birth_date) < interval '18 years' THEN 'pediatric'
    WHEN age(p_at, p_birth_date) < interval '65 years' THEN 'adult'
    ELSE 'geriatric' END;
$$;

-- The single approved policy in force for this result; the most specific band wins. A
-- patient with unknown age or sex only matches an 'all' band.
CREATE FUNCTION authz.resolve_lab_analyzer_policy(
  p_facility_id uuid, p_loinc_code text, p_unit text, p_specimen_type text, p_birth_date date, p_sex text, p_at timestamptz
) RETURNS authz.lab_analyzer_policies LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT p.* FROM authz.lab_analyzer_policies p
  WHERE p.facility_id = p_facility_id AND p.loinc_code = p_loinc_code AND p.unit = btrim(p_unit)
    AND (p_specimen_type IS NULL OR lower(p.specimen_type) = lower(btrim(p_specimen_type)))
    AND p.approved_at IS NOT NULL AND p.retired_at IS NULL AND p.effective_from <= p_at
    AND (p.age_group = 'all' OR p.age_group = authz.lab_age_group(p_birth_date, p_at::date))
    AND (p.sex_scope = 'all' OR p.sex_scope = lower(p_sex))
  ORDER BY (p.age_group <> 'all') DESC, (p.sex_scope <> 'all') DESC, p.effective_from DESC
  LIMIT 1;
$$;
REVOKE ALL ON FUNCTION authz.resolve_lab_analyzer_policy(uuid, text, text, text, date, text, timestamptz)
  FROM PUBLIC, anon, authenticated;

-- The holding lab for a report: the lab order must be held by this facility.
CREATE FUNCTION authz.lab_report_held_by(p_report_id uuid, p_facility_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.diagnostic_reports dr
    JOIN public.service_requests sr ON sr.id = dr.service_request_id
    WHERE dr.id = p_report_id AND sr.fulfillment_actor = 'lab' AND sr.accepted_by_org = p_facility_id);
$$;
REVOKE ALL ON FUNCTION authz.lab_report_held_by(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- ── LB01 / ST05 RPCs ─────────────────────────────────────────────────────────────────────
CREATE FUNCTION public.api_propose_lab_analyzer_policy(
  p_facility_id uuid, p_loinc_code text, p_analyzer_name text, p_method_name text, p_specimen_type text,
  p_unit text, p_age_group text, p_sex_scope text, p_ref_low numeric, p_ref_high numeric,
  p_decision_limit_note text, p_critical_low numeric, p_critical_high numeric,
  p_effective_from timestamptz, p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_digest text;
  v_policy authz.lab_analyzer_policies;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.policy.propose');
  PERFORM authz.rate_limit('lab_policy_write', 120, 3600);
  IF p_request_id IS NULL OR p_effective_from IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_digest := encode(sha256(convert_to(jsonb_build_array(btrim(p_loinc_code), btrim(p_analyzer_name), btrim(p_method_name),
    btrim(p_specimen_type), btrim(p_unit), p_age_group, p_sex_scope, p_ref_low, p_ref_high, btrim(p_decision_limit_note),
    p_critical_low, p_critical_high, p_effective_from)::text, 'UTF8')), 'hex');
  SELECT p.* INTO v_policy FROM authz.lab_analyzer_policies p
  WHERE p.facility_id = p_facility_id AND p.request_id = p_request_id;
  IF v_policy.id IS NOT NULL THEN
    IF v_policy.request_digest <> v_digest THEN
      RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok', true, 'policy_id', v_policy.id, 'replayed', true);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.codes c WHERE c.system = 'http://loinc.org' AND c.code = btrim(p_loinc_code)) THEN
    RAISE EXCEPTION 'unknown_analyte' USING ERRCODE = 'P0001';
  END IF;
  BEGIN
    INSERT INTO authz.lab_analyzer_policies (facility_id, loinc_code, analyzer_name, method_name, specimen_type, unit,
      age_group, sex_scope, ref_low, ref_high, decision_limit_note, critical_low, critical_high, proposed_by,
      effective_from, request_id, request_digest)
    VALUES (p_facility_id, btrim(p_loinc_code), btrim(p_analyzer_name), btrim(p_method_name), btrim(p_specimen_type),
      btrim(p_unit), p_age_group, p_sex_scope, p_ref_low, p_ref_high, NULLIF(btrim(p_decision_limit_note), ''),
      p_critical_low, p_critical_high, v_uid, p_effective_from, p_request_id, v_digest)
    RETURNING * INTO v_policy;
  EXCEPTION WHEN check_violation OR not_null_violation THEN
    RAISE EXCEPTION 'invalid_policy' USING ERRCODE = 'P0001';
  END;
  RETURN jsonb_build_object('ok', true, 'policy_id', v_policy.id, 'replayed', false);
END;
$$;

CREATE FUNCTION public.api_approve_lab_analyzer_policy(p_facility_id uuid, p_policy_id uuid, p_stepup_password text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_policy authz.lab_analyzer_policies;
  v_retired uuid;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.policy.approve');
  PERFORM authz.require_lab_stepup(p_stepup_password);
  SELECT p.* INTO v_policy FROM authz.lab_analyzer_policies p
  WHERE p.id = p_policy_id AND p.facility_id = p_facility_id FOR UPDATE;
  IF v_policy.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_policy.approved_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'policy_id', v_policy.id, 'replayed', true);
  END IF;
  IF v_policy.retired_at IS NOT NULL THEN
    RAISE EXCEPTION 'policy_retired' USING ERRCODE = 'P0001';
  END IF;
  -- Two-person rule: the director approving cannot be the proposer.
  IF v_policy.proposed_by = v_uid THEN
    RAISE EXCEPTION 'approver_must_differ' USING ERRCODE = 'P0001';
  END IF;
  UPDATE authz.lab_analyzer_policies p SET retired_at = now(), retired_by = v_uid
  WHERE p.facility_id = p_facility_id AND p.loinc_code = v_policy.loinc_code
    AND lower(p.specimen_type) = lower(v_policy.specimen_type) AND p.unit = v_policy.unit
    AND p.age_group = v_policy.age_group AND p.sex_scope = v_policy.sex_scope
    AND p.approved_at IS NOT NULL AND p.retired_at IS NULL
  RETURNING p.id INTO v_retired;
  UPDATE authz.lab_analyzer_policies SET approved_by = v_uid, approved_at = now() WHERE id = v_policy.id;
  RETURN jsonb_build_object('ok', true, 'policy_id', v_policy.id, 'replayed', false, 'superseded_policy_id', v_retired);
END;
$$;

CREATE FUNCTION public.api_retire_lab_analyzer_policy(p_facility_id uuid, p_policy_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_policy authz.lab_analyzer_policies;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.policy.approve');
  SELECT p.* INTO v_policy FROM authz.lab_analyzer_policies p
  WHERE p.id = p_policy_id AND p.facility_id = p_facility_id FOR UPDATE;
  IF v_policy.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_policy.retired_at IS NULL THEN
    UPDATE authz.lab_analyzer_policies SET retired_at = now(), retired_by = (SELECT auth.uid()) WHERE id = v_policy.id;
  END IF;
  RETURN jsonb_build_object('ok', true, 'policy_id', v_policy.id);
END;
$$;

CREATE FUNCTION public.api_list_lab_analyzer_policies(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_items jsonb;
  v_active int;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.specimen.manage');
  PERFORM authz.rate_limit('lab_governance_read', 600, 3600);
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', p.id, 'loinc_code', p.loinc_code, 'analyte', c.display,
      'analyzer_name', p.analyzer_name, 'method_name', p.method_name, 'specimen_type', p.specimen_type, 'unit', p.unit,
      'age_group', p.age_group, 'sex_scope', p.sex_scope, 'ref_low', p.ref_low, 'ref_high', p.ref_high,
      'decision_limit_note', p.decision_limit_note, 'critical_low', p.critical_low, 'critical_high', p.critical_high,
      'state', CASE WHEN p.retired_at IS NOT NULL THEN 'retired' WHEN p.approved_at IS NULL THEN 'pending_approval'
                    WHEN p.effective_from > now() THEN 'scheduled' ELSE 'active' END,
      'proposed_by_me', p.proposed_by = (SELECT auth.uid()),
      'proposed_at', p.proposed_at, 'approved_at', p.approved_at, 'effective_from', p.effective_from,
      'retired_at', p.retired_at)
      ORDER BY (p.retired_at IS NULL) DESC, c.display, p.age_group, p.sex_scope, p.proposed_at DESC), '[]'::jsonb),
    count(*) FILTER (WHERE p.approved_at IS NOT NULL AND p.retired_at IS NULL)
  INTO v_items, v_active
  FROM (SELECT * FROM authz.lab_analyzer_policies WHERE facility_id = p_facility_id
        AND (retired_at IS NULL OR retired_at > now() - interval '180 days')
        ORDER BY proposed_at DESC LIMIT 300) p
  JOIN public.codes c ON c.system = p.loinc_system AND c.code = p.loinc_code;
  RETURN jsonb_build_object('ok', true,
    'status', CASE WHEN v_active = 0 THEN 'unconfigured' ELSE 'configured' END,
    'can_propose', authz.has_permission('lab.policy.propose', p_facility_id),
    'can_approve', authz.has_permission('lab.policy.approve', p_facility_id),
    'policies', v_items,
    'analytes', (SELECT COALESCE(jsonb_agg(jsonb_build_object('code', c.code, 'display', c.display) ORDER BY c.display), '[]'::jsonb)
                 FROM public.codes c WHERE c.system = 'http://loinc.org'));
END;
$$;

-- ── LB02 / LB03 / A08 RPCs ───────────────────────────────────────────────────────────────
CREATE FUNCTION public.api_accession_lab_specimen(
  p_facility_id uuid, p_service_request_id uuid, p_accession_barcode text, p_specimen_type text,
  p_collected_at timestamptz, p_request_id uuid, p_replaces_specimen_id uuid DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_digest text;
  v_specimen authz.lab_specimens;
  v_replaced authz.lab_specimens;
  v_sr public.service_requests;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.specimen.manage');
  PERFORM authz.rate_limit('lab_specimen_write', 600, 3600);
  IF p_request_id IS NULL OR p_collected_at IS NULL OR p_collected_at > now() + interval '5 minutes'
     OR COALESCE(btrim(p_accession_barcode), '') !~ '^[A-Za-z0-9][A-Za-z0-9._-]{3,63}$'
     OR length(btrim(COALESCE(p_specimen_type, ''))) NOT BETWEEN 2 AND 80 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_digest := encode(sha256(convert_to(jsonb_build_array(p_service_request_id, btrim(p_accession_barcode),
    lower(btrim(p_specimen_type)), p_collected_at, p_replaces_specimen_id)::text, 'UTF8')), 'hex');
  SELECT s.* INTO v_specimen FROM authz.lab_specimens s WHERE s.facility_id = p_facility_id AND s.request_id = p_request_id;
  IF v_specimen.id IS NOT NULL THEN
    IF v_specimen.request_digest <> v_digest THEN
      RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok', true, 'specimen_id', v_specimen.id, 'replayed', true);
  END IF;

  SELECT sr.* INTO v_sr FROM public.service_requests sr
  WHERE sr.id = p_service_request_id AND sr.fulfillment_actor = 'lab' AND sr.accepted_by_org = p_facility_id
  FOR SHARE;
  IF v_sr.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_sr.status NOT IN ('active', 'on-hold') THEN
    RAISE EXCEPTION 'order_not_accessionable' USING ERRCODE = 'P0001';
  END IF;
  IF p_replaces_specimen_id IS NOT NULL THEN
    SELECT s.* INTO v_replaced FROM authz.lab_specimens s
    WHERE s.id = p_replaces_specimen_id AND s.facility_id = p_facility_id FOR UPDATE;
    IF v_replaced.id IS NULL OR v_replaced.service_request_id <> v_sr.id OR v_replaced.status <> 'recollect_requested'
       OR EXISTS (SELECT 1 FROM authz.lab_specimens n WHERE n.replaces_specimen_id = v_replaced.id) THEN
      RAISE EXCEPTION 'recollect_lineage_invalid' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM authz.lab_specimens s WHERE s.facility_id = p_facility_id AND s.accession_barcode = btrim(p_accession_barcode)) THEN
    RAISE EXCEPTION 'duplicate_accession' USING ERRCODE = 'P0001';
  END IF;
  BEGIN
    INSERT INTO authz.lab_specimens (facility_id, service_request_id, accession_barcode, specimen_type, collected_at,
      replaces_specimen_id, accessioned_by, request_id, request_digest)
    VALUES (p_facility_id, v_sr.id, btrim(p_accession_barcode), btrim(p_specimen_type), p_collected_at,
      p_replaces_specimen_id, v_uid, p_request_id, v_digest)
    RETURNING * INTO v_specimen;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'duplicate_accession' USING ERRCODE = 'P0001';
  END;
  RETURN jsonb_build_object('ok', true, 'specimen_id', v_specimen.id, 'replayed', false,
    'analyzer_policy_status', CASE WHEN EXISTS (
      SELECT 1 FROM authz.lab_analyzer_policies p WHERE p.facility_id = p_facility_id
        AND lower(p.specimen_type) = lower(btrim(p_specimen_type)) AND p.approved_at IS NOT NULL AND p.retired_at IS NULL)
      THEN 'configured' ELSE 'unconfigured' END);
END;
$$;

CREATE FUNCTION public.api_reject_lab_specimen(
  p_facility_id uuid, p_specimen_id uuid, p_reason_code text, p_recollect boolean, p_note text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_specimen authz.lab_specimens;
  v_target text := CASE WHEN p_recollect THEN 'recollect_requested' ELSE 'rejected' END;
  v_orderer uuid;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.specimen.manage');
  PERFORM authz.rate_limit('lab_specimen_write', 600, 3600);
  IF p_recollect IS NULL OR p_reason_code IS NULL OR p_reason_code NOT IN
       ('hemolyzed', 'clotted', 'insufficient_volume', 'mislabelled', 'wrong_container', 'transport_delay', 'other')
     OR (p_reason_code = 'other' AND length(btrim(COALESCE(p_note, ''))) < 5)
     OR length(COALESCE(p_note, '')) > 600 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  SELECT s.* INTO v_specimen FROM authz.lab_specimens s
  WHERE s.id = p_specimen_id AND s.facility_id = p_facility_id FOR UPDATE;
  IF v_specimen.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_specimen.status = v_target AND v_specimen.rejection_reason = p_reason_code THEN
    RETURN jsonb_build_object('ok', true, 'specimen_id', v_specimen.id, 'status', v_target, 'replayed', true);
  END IF;
  IF v_specimen.status <> 'accessioned' THEN
    RAISE EXCEPTION 'specimen_transition_invalid' USING ERRCODE = 'P0001';
  END IF;
  UPDATE authz.lab_specimens
     SET status = v_target, rejection_reason = p_reason_code, rejected_by = v_uid, rejected_at = now(),
         rejection_note_cipher = CASE WHEN length(btrim(COALESCE(p_note, ''))) > 0
           THEN authz.encrypt_phi_bound(btrim(p_note), 'lab_specimens:' || v_specimen.id::text) END
   WHERE id = v_specimen.id;
  -- The orderer owns the recollection: a minimal, content-free notice.
  SELECT e.recorded_by INTO v_orderer FROM public.service_requests sr
  LEFT JOIN public.encounters e ON e.id = sr.encounter_id WHERE sr.id = v_specimen.service_request_id;
  IF v_orderer IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_orderer, CASE WHEN p_recollect THEN 'lab_recollect_requested' ELSE 'lab_specimen_rejected' END,
      'service_request', v_specimen.service_request_id,
      CASE WHEN p_recollect THEN 'A lab order needs a new specimen' ELSE 'A lab specimen could not be processed' END);
  END IF;
  RETURN jsonb_build_object('ok', true, 'specimen_id', v_specimen.id, 'status', v_target, 'replayed', false);
END;
$$;

CREATE FUNCTION public.api_list_lab_specimens(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_items jsonb;
  v_orders jsonb;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.specimen.manage');
  PERFORM authz.rate_limit('lab_governance_read', 600, 3600);
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', s.id, 'service_request_id', s.service_request_id,
      'order', sr.code_display, 'accession_barcode', s.accession_barcode, 'specimen_type', s.specimen_type,
      'collected_at', s.collected_at, 'status', s.status, 'rejection_reason', s.rejection_reason,
      'replaces_specimen_id', s.replaces_specimen_id,
      'replaced_by_specimen_id', (SELECT n.id FROM authz.lab_specimens n WHERE n.replaces_specimen_id = s.id),
      'accessioned_at', s.accessioned_at, 'completed_at', s.completed_at)
      ORDER BY s.accessioned_at DESC, s.id), '[]'::jsonb)
  INTO v_items
  FROM (SELECT * FROM authz.lab_specimens WHERE facility_id = p_facility_id ORDER BY accessioned_at DESC LIMIT 200) s
  JOIN public.service_requests sr ON sr.id = s.service_request_id;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', sr.id, 'order', sr.code_display, 'priority', sr.priority,
      'accepted_at', sr.accepted_at) ORDER BY sr.accepted_at DESC NULLS LAST, sr.id), '[]'::jsonb)
  INTO v_orders
  FROM (SELECT * FROM public.service_requests WHERE accepted_by_org = p_facility_id AND fulfillment_actor = 'lab'
        AND status IN ('active', 'on-hold') ORDER BY accepted_at DESC NULLS LAST LIMIT 100) sr;
  RETURN jsonb_build_object('ok', true, 'specimens', v_items, 'open_orders', v_orders);
END;
$$;

-- ── LB05 / ST06 / A09 RPCs ───────────────────────────────────────────────────────────────
CREATE FUNCTION public.api_amend_lab_report(
  p_facility_id uuid, p_diagnostic_report_id uuid, p_new_status text, p_reason text, p_changes jsonb,
  p_request_id uuid, p_stepup_password text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_report public.diagnostic_reports;
  v_patient public.patients;
  v_digest text;
  v_prior authz.lab_report_amendments;
  v_change record;
  v_obs public.observations;
  v_policy authz.lab_analyzer_policies;
  v_interp text;
  v_ids uuid[] := '{}';
  v_log jsonb := '[]'::jsonb;
  v_seq int;
  v_critical boolean := false;
  v_alert uuid;
  v_signature text;
  v_orderer uuid;
  v_amendment_id uuid;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.report.amend');
  PERFORM authz.rate_limit('lab_amendment_write', 120, 3600);
  IF p_request_id IS NULL OR p_new_status IS NULL OR p_new_status NOT IN ('amended', 'corrected')
     OR length(btrim(COALESCE(p_reason, ''))) NOT BETWEEN 10 AND 2000
     OR p_changes IS NULL OR jsonb_typeof(p_changes) <> 'array' OR jsonb_array_length(p_changes) NOT BETWEEN 1 AND 50 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_digest := encode(sha256(convert_to(jsonb_build_array(p_diagnostic_report_id, p_new_status, btrim(p_reason),
    p_changes)::text, 'UTF8')), 'hex');
  SELECT a.* INTO v_prior FROM authz.lab_report_amendments a WHERE a.facility_id = p_facility_id AND a.request_id = p_request_id;
  IF v_prior.id IS NOT NULL THEN
    IF v_prior.request_digest <> v_digest THEN
      RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok', true, 'replayed', true, 'amendment_id', v_prior.id,
      'amendment_seq', v_prior.amendment_seq, 'critical', v_prior.critical_after, 'critical_alert_id', v_prior.critical_alert_id);
  END IF;
  PERFORM authz.require_lab_stepup(p_stepup_password);

  SELECT dr.* INTO v_report FROM public.diagnostic_reports dr WHERE dr.id = p_diagnostic_report_id FOR UPDATE;
  IF v_report.id IS NULL OR NOT authz.lab_report_held_by(v_report.id, p_facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_report.status NOT IN ('final', 'amended', 'corrected') THEN
    RAISE EXCEPTION 'report_not_amendable' USING ERRCODE = 'P0001';
  END IF;
  SELECT p.* INTO v_patient FROM public.patients p WHERE p.id = v_report.patient_id;

  FOR v_change IN
    SELECT (c ->> 'observation_id')::uuid AS observation_id,
           CASE WHEN c ? 'value_quantity' THEN (c ->> 'value_quantity')::numeric END AS value_quantity,
           c ->> 'value_string' AS value_string
    FROM jsonb_array_elements(p_changes) c
  LOOP
    SELECT o.* INTO v_obs FROM public.observations o
    WHERE o.id = v_change.observation_id AND o.diagnostic_report_id = v_report.id
      AND o.status IN ('final', 'amended', 'corrected') FOR UPDATE;
    IF v_obs.id IS NULL OR v_obs.id = ANY (v_ids) THEN
      RAISE EXCEPTION 'observation_not_amendable' USING ERRCODE = 'P0001';
    END IF;
    IF (v_obs.value_type = 'quantity' AND (v_change.value_quantity IS NULL OR v_change.value_string IS NOT NULL))
       OR (v_obs.value_type = 'string' AND (length(btrim(COALESCE(v_change.value_string, ''))) = 0 OR v_change.value_quantity IS NOT NULL))
       OR v_obs.value_type NOT IN ('quantity', 'string') THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END IF;
    IF v_obs.value_quantity IS NOT DISTINCT FROM v_change.value_quantity
       AND v_obs.value_string IS NOT DISTINCT FROM v_change.value_string THEN
      RAISE EXCEPTION 'amendment_changes_nothing' USING ERRCODE = 'P0001';
    END IF;

    v_policy := NULL;
    IF v_obs.value_type = 'quantity' THEN
      v_policy := authz.resolve_lab_analyzer_policy(p_facility_id, v_obs.code_code, v_obs.value_unit,
        v_report.specimen_type, v_patient.birth_date, v_patient.gender, now());
    END IF;
    v_interp := CASE
      WHEN v_obs.value_type <> 'quantity' THEN v_obs.interpretation
      WHEN v_policy.id IS NOT NULL AND v_policy.critical_low IS NOT NULL AND v_change.value_quantity < v_policy.critical_low THEN 'LL'
      WHEN v_policy.id IS NOT NULL AND v_policy.critical_high IS NOT NULL AND v_change.value_quantity > v_policy.critical_high THEN 'HH'
      WHEN v_obs.interpretation_overridden THEN v_obs.interpretation
      -- Without an approved critical policy a released critical flag is never silently downgraded.
      WHEN v_policy.id IS NULL AND v_obs.interpretation IN ('LL', 'HH') THEN v_obs.interpretation
      ELSE COALESCE(authz.result_auto_interpretation(v_change.value_quantity, v_obs.reference_range_low,
             v_obs.reference_range_high, v_obs.value_unit, v_obs.reference_range_unit), v_obs.interpretation) END;

    v_log := v_log || jsonb_build_object('observation_id', v_obs.id, 'code', v_obs.code_code, 'display', v_obs.code_display,
      'unit', v_obs.value_unit, 'prior_value', COALESCE(v_obs.value_quantity::text, v_obs.value_string),
      'new_value', COALESCE(v_change.value_quantity::text, v_change.value_string),
      'prior_interpretation', v_obs.interpretation, 'new_interpretation', v_interp,
      'policy_id', v_policy.id);
    v_ids := v_ids || v_obs.id;

    -- The critical-flag trigger on observations re-evaluates this released value.
    UPDATE public.observations
       SET value_quantity = v_change.value_quantity, value_string = v_change.value_string,
           interpretation = v_interp, status = p_new_status, updated_at = now()
     WHERE id = v_obs.id;
    v_critical := v_critical OR authz.is_critical_result(v_interp, v_obs.interpretation_overridden);
  END LOOP;

  UPDATE public.diagnostic_reports SET status = p_new_status, updated_at = now() WHERE id = v_report.id;
  SELECT a.id INTO v_alert FROM public.lab_critical_alerts a
  WHERE a.diagnostic_report_id = v_report.id AND a.status <> 'acknowledged';

  SELECT COALESCE(max(a.amendment_seq), 0) + 1 INTO v_seq FROM authz.lab_report_amendments a
  WHERE a.diagnostic_report_id = v_report.id;
  v_amendment_id := gen_random_uuid();
  v_signature := encode(sha256(convert_to(jsonb_build_array(v_amendment_id, v_report.id, v_seq, v_report.status, p_new_status,
    v_log, v_uid, now())::text, 'UTF8')), 'hex');
  INSERT INTO authz.lab_report_amendments (id, facility_id, diagnostic_report_id, amendment_seq, prior_status, new_status,
    reason_cipher, changes_cipher, changed_observation_ids, critical_after, critical_alert_id, signature_digest,
    amended_by, request_id, request_digest)
  VALUES (v_amendment_id, p_facility_id, v_report.id, v_seq, v_report.status, p_new_status,
    authz.encrypt_phi_bound(btrim(p_reason), 'lab_report_amendments:' || v_amendment_id::text),
    authz.encrypt_phi_bound(v_log::text, 'lab_report_amendments:changes:' || v_amendment_id::text),
    v_ids, v_critical, CASE WHEN v_critical THEN v_alert END, v_signature, v_uid, p_request_id, v_digest);

  -- Readers of the earlier version are told a newer one exists, without content.
  SELECT e.recorded_by INTO v_orderer FROM public.service_requests sr
  LEFT JOIN public.encounters e ON e.id = sr.encounter_id WHERE sr.id = v_report.service_request_id;
  IF v_orderer IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_orderer, 'lab_report_' || p_new_status, 'diagnostic_report', v_report.id,
      CASE WHEN p_new_status = 'corrected' THEN 'A lab report you ordered was corrected'
           ELSE 'A lab report you ordered was amended' END);
  END IF;

  RETURN jsonb_build_object('ok', true, 'replayed', false, 'amendment_id', v_amendment_id, 'amendment_seq', v_seq,
    'status', p_new_status, 'critical', v_critical, 'critical_alert_id', CASE WHEN v_critical THEN v_alert END,
    'signature_digest', v_signature);
END;
$$;

CREATE FUNCTION public.api_attest_legacy_lab_report(
  p_facility_id uuid, p_diagnostic_report_id uuid, p_attestation text, p_request_id uuid, p_stepup_password text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_report public.diagnostic_reports;
  v_existing authz.lab_legacy_report_attestations;
  v_signature text;
  v_snapshot jsonb;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.report.amend');
  PERFORM authz.rate_limit('lab_amendment_write', 120, 3600);
  IF p_request_id IS NULL OR length(btrim(COALESCE(p_attestation, ''))) NOT BETWEEN 20 AND 2000 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  SELECT a.* INTO v_existing FROM authz.lab_legacy_report_attestations a WHERE a.diagnostic_report_id = p_diagnostic_report_id;
  IF v_existing.diagnostic_report_id IS NOT NULL THEN
    IF v_existing.facility_id <> p_facility_id OR v_existing.request_id <> p_request_id THEN
      RAISE EXCEPTION 'already_attested' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok', true, 'replayed', true, 'signature_digest', v_existing.signature_digest);
  END IF;
  PERFORM authz.require_lab_stepup(p_stepup_password);
  SELECT dr.* INTO v_report FROM public.diagnostic_reports dr WHERE dr.id = p_diagnostic_report_id FOR UPDATE;
  IF v_report.id IS NULL OR NOT authz.lab_report_held_by(v_report.id, p_facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_report.status NOT IN ('final', 'amended', 'corrected') THEN
    RAISE EXCEPTION 'report_not_released' USING ERRCODE = 'P0001';
  END IF;
  -- The signature binds the exact released values the director attests to.
  SELECT COALESCE(jsonb_agg(jsonb_build_array(o.id, o.code_code, o.value_quantity, o.value_string, o.value_unit, o.status)
    ORDER BY o.id), '[]'::jsonb) INTO v_snapshot
  FROM public.observations o WHERE o.diagnostic_report_id = v_report.id;
  v_signature := encode(sha256(convert_to(jsonb_build_array(v_report.id, v_report.status, v_snapshot, v_uid, now())::text,
    'UTF8')), 'hex');
  INSERT INTO authz.lab_legacy_report_attestations (diagnostic_report_id, facility_id, attestation_cipher, signature_digest,
    attested_by, request_id)
  VALUES (v_report.id, p_facility_id,
    authz.encrypt_phi_bound(btrim(p_attestation), 'lab_legacy_report_attestations:' || v_report.id::text),
    v_signature, v_uid, p_request_id);
  RETURN jsonb_build_object('ok', true, 'replayed', false, 'validation_status', 'originating_lab_validated',
    'signature_digest', v_signature);
END;
$$;

CREATE FUNCTION public.api_list_lab_report_lineage(p_facility_id uuid, p_diagnostic_report_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_reports jsonb;
  v_detail jsonb;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.specimen.manage');
  PERFORM authz.rate_limit('lab_governance_read', 600, 3600);
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', dr.id, 'order', dr.code_display, 'status', dr.status,
      'issued_at', dr.issued_at, 'patient_ref', p.app_id,
      'amendment_count', (SELECT count(*) FROM authz.lab_report_amendments a WHERE a.diagnostic_report_id = dr.id),
      'validation_status', CASE WHEN EXISTS (SELECT 1 FROM authz.lab_legacy_report_attestations la WHERE la.diagnostic_report_id = dr.id)
        THEN 'originating_lab_validated' ELSE 'not_attested' END)
      ORDER BY dr.issued_at DESC NULLS LAST, dr.id), '[]'::jsonb)
  INTO v_reports
  FROM (SELECT dr.* FROM public.diagnostic_reports dr
        JOIN public.service_requests sr ON sr.id = dr.service_request_id
        WHERE sr.accepted_by_org = p_facility_id AND sr.fulfillment_actor = 'lab'
          AND dr.status IN ('final', 'amended', 'corrected')
        ORDER BY dr.issued_at DESC NULLS LAST LIMIT 100) dr
  JOIN public.patients p ON p.id = dr.patient_id;

  IF p_diagnostic_report_id IS NOT NULL THEN
    IF NOT authz.lab_report_held_by(p_diagnostic_report_id, p_facility_id) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    SELECT jsonb_build_object(
      'id', dr.id, 'status', dr.status, 'order', dr.code_display,
      'observations', (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', o.id, 'display', o.code_display,
          'value_type', o.value_type, 'value_quantity', o.value_quantity, 'value_string', o.value_string,
          'unit', o.value_unit, 'interpretation', o.interpretation, 'status', o.status) ORDER BY o.code_display, o.id), '[]'::jsonb)
        FROM public.observations o WHERE o.diagnostic_report_id = dr.id AND o.status IN ('final', 'amended', 'corrected')),
      'amendments', (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', a.id, 'seq', a.amendment_seq,
          'prior_status', a.prior_status, 'new_status', a.new_status, 'amended_at', a.amended_at,
          'reason', authz.decrypt_phi_bound(a.reason_cipher, 'lab_report_amendments:' || a.id::text),
          'changes', authz.decrypt_phi_bound(a.changes_cipher, 'lab_report_amendments:changes:' || a.id::text)::jsonb,
          'critical', a.critical_after, 'signature_digest', a.signature_digest) ORDER BY a.amendment_seq), '[]'::jsonb)
        FROM authz.lab_report_amendments a WHERE a.diagnostic_report_id = dr.id),
      'attestation', (SELECT jsonb_build_object('attested_at', la.attested_at, 'signature_digest', la.signature_digest)
        FROM authz.lab_legacy_report_attestations la WHERE la.diagnostic_report_id = dr.id))
    INTO v_detail
    FROM public.diagnostic_reports dr WHERE dr.id = p_diagnostic_report_id;
  END IF;

  RETURN jsonb_build_object('ok', true, 'can_amend', authz.has_permission('lab.report.amend', p_facility_id),
    'reports', v_reports, 'detail', v_detail);
END;
$$;

-- ── LB06 RPCs ────────────────────────────────────────────────────────────────────────────
CREATE FUNCTION public.api_post_lab_accession_charge(
  p_facility_id uuid, p_specimen_id uuid, p_amount numeric, p_currency text, p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_digest text;
  v_charge authz.lab_accession_charges;
  v_specimen authz.lab_specimens;
  v_partner uuid;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.billing.manage');
  PERFORM authz.rate_limit('lab_billing_write', 300, 3600);
  IF p_request_id IS NULL OR p_specimen_id IS NULL OR p_amount IS NULL OR p_amount <= 0 OR p_amount > 99999999
     OR scale(p_amount) > 2 OR COALESCE(p_currency, '') !~ '^[A-Z]{3}$' THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_digest := encode(sha256(convert_to(jsonb_build_array(p_specimen_id, p_amount, p_currency)::text, 'UTF8')), 'hex');
  SELECT c.* INTO v_charge FROM authz.lab_accession_charges c WHERE c.facility_id = p_facility_id AND c.request_id = p_request_id;
  IF v_charge.id IS NOT NULL THEN
    IF v_charge.request_digest <> v_digest THEN
      RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok', true, 'replayed', true, 'charge_id', v_charge.id);
  END IF;
  SELECT s.* INTO v_specimen FROM authz.lab_specimens s
  WHERE s.id = p_specimen_id AND s.facility_id = p_facility_id FOR SHARE;
  IF v_specimen.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  -- Only a completed service is billable; a rejected or recollected specimen never is.
  IF v_specimen.status <> 'completed' THEN
    RAISE EXCEPTION 'specimen_not_billable' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM authz.lab_accession_charges c WHERE c.facility_id = p_facility_id
             AND c.service_request_id = v_specimen.service_request_id AND c.accession_barcode = v_specimen.accession_barcode) THEN
    RAISE EXCEPTION 'duplicate_accession_charge' USING ERRCODE = 'P0001';
  END IF;
  SELECT sr.organization_id INTO v_partner FROM public.service_requests sr WHERE sr.id = v_specimen.service_request_id;
  BEGIN
    INSERT INTO authz.lab_accession_charges (facility_id, service_request_id, specimen_id, accession_barcode,
      partner_facility_id, amount, currency, posted_by, request_id, request_digest)
    VALUES (p_facility_id, v_specimen.service_request_id, v_specimen.id, v_specimen.accession_barcode,
      NULLIF(v_partner, p_facility_id), p_amount, p_currency, v_uid, p_request_id, v_digest)
    RETURNING * INTO v_charge;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'duplicate_accession_charge' USING ERRCODE = 'P0001';
  END;
  RETURN jsonb_build_object('ok', true, 'replayed', false, 'charge_id', v_charge.id);
END;
$$;

CREATE FUNCTION public.api_change_lab_accession_charge_status(
  p_facility_id uuid, p_charge_id uuid, p_status text, p_reason text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_charge authz.lab_accession_charges;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.billing.manage');
  PERFORM authz.rate_limit('lab_billing_write', 300, 3600);
  IF p_status IS NULL OR p_status NOT IN ('rejected', 'reversed') OR length(btrim(COALESCE(p_reason, ''))) NOT BETWEEN 5 AND 600 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  SELECT c.* INTO v_charge FROM authz.lab_accession_charges c
  WHERE c.id = p_charge_id AND c.facility_id = p_facility_id FOR UPDATE;
  IF v_charge.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_charge.status = p_status THEN
    RETURN jsonb_build_object('ok', true, 'replayed', true, 'status', v_charge.status);
  END IF;
  IF v_charge.status <> 'posted' THEN
    RAISE EXCEPTION 'charge_already_closed' USING ERRCODE = 'P0001';
  END IF;
  UPDATE authz.lab_accession_charges
     SET status = p_status, status_changed_by = (SELECT auth.uid()), status_changed_at = now(),
         status_reason_cipher = authz.encrypt_phi_bound(btrim(p_reason), 'lab_accession_charges:' || v_charge.id::text)
   WHERE id = v_charge.id;
  RETURN jsonb_build_object('ok', true, 'replayed', false, 'status', p_status);
END;
$$;

CREATE FUNCTION public.api_list_lab_accession_charges(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_charges jsonb;
  v_billable jsonb;
  v_totals jsonb;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.billing.manage');
  PERFORM authz.rate_limit('lab_governance_read', 600, 3600);
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', c.id, 'accession_barcode', c.accession_barcode,
      'order', sr.code_display, 'partner', f.name, 'amount', c.amount, 'currency', c.currency, 'status', c.status,
      'posted_at', c.posted_at, 'status_changed_at', c.status_changed_at) ORDER BY c.posted_at DESC, c.id), '[]'::jsonb)
  INTO v_charges
  FROM (SELECT * FROM authz.lab_accession_charges WHERE facility_id = p_facility_id ORDER BY posted_at DESC LIMIT 200) c
  JOIN public.service_requests sr ON sr.id = c.service_request_id
  LEFT JOIN public.facilities f ON f.id = c.partner_facility_id;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('specimen_id', s.id, 'accession_barcode', s.accession_barcode,
      'order', sr.code_display, 'completed_at', s.completed_at) ORDER BY s.completed_at DESC, s.id), '[]'::jsonb)
  INTO v_billable
  FROM (SELECT * FROM authz.lab_specimens x WHERE x.facility_id = p_facility_id AND x.status = 'completed'
        AND NOT EXISTS (SELECT 1 FROM authz.lab_accession_charges c WHERE c.facility_id = x.facility_id
          AND c.service_request_id = x.service_request_id AND c.accession_barcode = x.accession_barcode)
        ORDER BY x.completed_at DESC LIMIT 100) s
  JOIN public.service_requests sr ON sr.id = s.service_request_id;
  SELECT COALESCE(jsonb_object_agg(t.currency, t.total), '{}'::jsonb) INTO v_totals
  FROM (SELECT currency, sum(amount) AS total FROM authz.lab_accession_charges
        WHERE facility_id = p_facility_id AND status = 'posted' GROUP BY currency) t;
  RETURN jsonb_build_object('ok', true, 'charges', v_charges, 'billable', v_billable, 'posted_totals', v_totals);
END;
$$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.api_propose_lab_analyzer_policy(uuid,text,text,text,text,text,text,text,numeric,numeric,text,numeric,numeric,timestamptz,uuid)',
    'public.api_approve_lab_analyzer_policy(uuid,uuid,text)',
    'public.api_retire_lab_analyzer_policy(uuid,uuid)',
    'public.api_list_lab_analyzer_policies(uuid)',
    'public.api_accession_lab_specimen(uuid,uuid,text,text,timestamptz,uuid,uuid)',
    'public.api_reject_lab_specimen(uuid,uuid,text,boolean,text)',
    'public.api_list_lab_specimens(uuid)',
    'public.api_amend_lab_report(uuid,uuid,text,text,jsonb,uuid,text)',
    'public.api_attest_legacy_lab_report(uuid,uuid,text,uuid,text)',
    'public.api_list_lab_report_lineage(uuid,uuid)',
    'public.api_post_lab_accession_charge(uuid,uuid,numeric,text,uuid)',
    'public.api_change_lab_accession_charge_status(uuid,uuid,text,text)',
    'public.api_list_lab_accession_charges(uuid)'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
  REVOKE ALL ON FUNCTION authz.lab_age_group(date, date) FROM PUBLIC, anon, authenticated;
END;
$$;
