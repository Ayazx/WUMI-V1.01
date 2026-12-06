-- Registration is a sourced fact. It is distinct from stock, formulary eligibility,
-- and substitution. This migration supplies the contract without inventing products.

CREATE TABLE authz.medication_catalog_releases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  country_code text NOT NULL CHECK (country_code ~ '^[A-Z]{2}$'),
  authority text NOT NULL CHECK (length(btrim(authority)) BETWEEN 1 AND 100),
  source_url text NOT NULL CHECK (source_url LIKE 'https://%'),
  source_version text NOT NULL CHECK (length(btrim(source_version)) BETWEEN 1 AND 150),
  verified_by uuid NOT NULL REFERENCES auth.users(id),
  verified_at timestamptz NOT NULL,
  valid_until timestamptz NOT NULL CHECK (valid_until > verified_at),
  withdrawn_at timestamptz,
  CHECK (country_code <> 'PK' OR authority = 'DRAP'),
  CHECK (country_code <> 'US' OR authority = 'FDA'),
  UNIQUE (country_code, authority, source_version)
);

CREATE UNIQUE INDEX medication_catalog_one_current_release
  ON authz.medication_catalog_releases (country_code)
  WHERE withdrawn_at IS NULL;

CREATE TABLE authz.medication_catalog_products (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  release_id uuid NOT NULL REFERENCES authz.medication_catalog_releases(id),
  registration_id text NOT NULL CHECK (length(btrim(registration_id)) BETWEEN 1 AND 150),
  generic_name text NOT NULL CHECK (length(btrim(generic_name)) BETWEEN 1 AND 150),
  brand_name text CHECK (brand_name IS NULL OR length(btrim(brand_name)) BETWEEN 1 AND 150),
  manufacturer text NOT NULL CHECK (length(btrim(manufacturer)) BETWEEN 1 AND 150),
  strength text NOT NULL CHECK (length(btrim(strength)) BETWEEN 1 AND 150),
  dosage_form text NOT NULL CHECK (length(btrim(dosage_form)) BETWEEN 1 AND 100),
  route text NOT NULL CHECK (length(btrim(route)) BETWEEN 1 AND 100),
  release_characteristic text CHECK (
    release_characteristic IS NULL OR length(btrim(release_characteristic)) BETWEEN 1 AND 100
  ),
  formulary_system text NOT NULL DEFAULT 'urn:wumi:formulary' CHECK (formulary_system = 'urn:wumi:formulary'),
  formulary_code text NOT NULL,
  withdrawn_at timestamptz,
  FOREIGN KEY (formulary_system, formulary_code) REFERENCES public.codes(system, code),
  UNIQUE (release_id, registration_id)
);

-- Keep exact product identity independently of the code used by the safety engine.
-- The same normalized ingredient may appear in several distinct registered products.
CREATE TABLE authz.medication_request_catalog_selections (
  id uuid PRIMARY KEY REFERENCES public.medication_requests(id) ON DELETE CASCADE,
  actor_uid uuid NOT NULL,
  request_key uuid NOT NULL,
  request_digest text NOT NULL,
  encounter_id uuid NOT NULL,
  product_snapshot jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (actor_uid, request_key)
);

ALTER TABLE authz.medication_catalog_releases ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.medication_catalog_products ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.medication_request_catalog_selections ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.medication_catalog_releases, authz.medication_catalog_products,
  authz.medication_request_catalog_selections FROM PUBLIC, anon, authenticated;

CREATE TRIGGER medication_catalog_releases_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.medication_catalog_releases
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE TRIGGER medication_catalog_products_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.medication_catalog_products
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE TRIGGER medication_request_catalog_selections_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.medication_request_catalog_selections
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE FUNCTION authz.guard_catalog_prescription_identity()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF (NEW.medication_code_system, NEW.medication_code_code, NEW.medication_code_display,
      NEW.patient_id, NEW.organization_id, NEW.encounter_id,
      NEW.dose_quantity, NEW.dose_unit, NEW.route, NEW.frequency, NEW.duration_days,
      NEW.dispense_quantity, NEW.dispense_unit, NEW.dosage_instruction_narrative_cipher)
      IS DISTINCT FROM
     (OLD.medication_code_system, OLD.medication_code_code, OLD.medication_code_display,
      OLD.patient_id, OLD.organization_id, OLD.encounter_id,
      OLD.dose_quantity, OLD.dose_unit, OLD.route, OLD.frequency, OLD.duration_days,
      OLD.dispense_quantity, OLD.dispense_unit, OLD.dosage_instruction_narrative_cipher)
     AND EXISTS (SELECT 1 FROM authz.medication_request_catalog_selections s WHERE s.id = OLD.id)
  THEN
    RAISE EXCEPTION 'prescription_product_immutable' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.guard_catalog_prescription_identity() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER medication_requests_guard_catalog_identity
  BEFORE UPDATE ON public.medication_requests
  FOR EACH ROW EXECUTE FUNCTION authz.guard_catalog_prescription_identity();

CREATE FUNCTION authz.catalog_product_snapshot(
  p authz.medication_catalog_products,
  r authz.medication_catalog_releases
)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'id', p.id,
    'display', concat_ws(' · ', CASE WHEN p.brand_name IS NOT NULL THEN p.brand_name END,
                         concat_ws(' ', p.generic_name, p.strength, p.dosage_form),
                         p.release_characteristic, p.route, p.manufacturer),
    'registration_id', p.registration_id,
    'generic_name', p.generic_name,
    'brand_name', p.brand_name,
    'manufacturer', p.manufacturer,
    'strength', p.strength,
    'dosage_form', p.dosage_form,
    'release_characteristic', p.release_characteristic,
    'route', p.route,
    'country_code', r.country_code,
    'authority', r.authority,
    'source_url', r.source_url,
    'source_version', r.source_version,
    'verified_at', r.verified_at,
    'valid_until', r.valid_until,
    'formulary_code', p.formulary_code
  );
$$;
REVOKE ALL ON FUNCTION authz.catalog_product_snapshot(
  authz.medication_catalog_products, authz.medication_catalog_releases
) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.api_search_market_medications(
  p_encounter_id uuid,
  p_query text DEFAULT ''
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_market text;
  v_enc public.encounters;
  v_release authz.medication_catalog_releases;
  v_query text := lower(btrim(COALESCE(p_query, '')));
  v_products jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('market_medication_search', 600, 3600);
  SELECT e.* INTO v_enc FROM public.encounters e WHERE e.id = p_encounter_id;

  IF v_enc.id IS NULL OR v_enc.status <> 'in-progress' OR NOT authz.is_active(v_uid)
     OR NOT authz.has_permission('medication_request.write', v_enc.organization_id)
     OR NOT authz.has_patient_access(v_enc.patient_id, 'prescriptions')
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF length(v_query) > 80 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  SELECT upper(btrim(o.country_code)) INTO v_market
  FROM public.facilities f
  JOIN public.organizations o ON o.id = f.organization_id
  WHERE f.id = v_enc.organization_id AND o.verification_status = 'verified';

  SELECT r.* INTO v_release
  FROM authz.medication_catalog_releases r
  WHERE r.country_code = v_market AND r.withdrawn_at IS NULL
    AND r.verified_at <= statement_timestamp() AND r.valid_until > statement_timestamp();

  IF v_release.id IS NULL THEN
    RETURN jsonb_build_object('country_code', v_market, 'status', 'unavailable', 'products', '[]'::jsonb);
  END IF;

  SELECT COALESCE(jsonb_agg(
    q.product || jsonb_build_object('selection_signature',
      encode(sha256(convert_to(q.product::text, 'UTF8')), 'hex'))
    ORDER BY q.rank, q.generic_name, q.brand_name, q.id
  ), '[]'::jsonb) INTO v_products
  FROM (
    SELECT authz.catalog_product_snapshot(p, v_release) AS product,
           CASE WHEN lower(p.generic_name) = v_query OR lower(p.brand_name) = v_query
                     OR lower(p.registration_id) = v_query THEN 0
                WHEN starts_with(lower(p.generic_name), v_query)
                     OR starts_with(lower(p.brand_name), v_query) THEN 1 ELSE 2 END AS rank,
           p.generic_name, p.brand_name, p.id
    FROM authz.medication_catalog_products p
    WHERE p.release_id = v_release.id AND p.withdrawn_at IS NULL AND length(v_query) >= 2
      AND strpos(lower(concat_ws(' ', p.brand_name, p.generic_name, p.strength, p.dosage_form,
                                 p.release_characteristic, p.registration_id, p.manufacturer)), v_query) > 0
      AND cardinality(authz.resolve_ingredient_rxcuis(p.formulary_system, p.formulary_code, NULL)) > 0
    ORDER BY rank, p.generic_name, p.brand_name, p.id
    LIMIT 20
  ) q;

  RETURN jsonb_build_object('country_code', v_market, 'status', 'verified',
    'authority', v_release.authority, 'source_version', v_release.source_version,
    'verified_at', v_release.verified_at, 'products', v_products);
END;
$$;
REVOKE ALL ON FUNCTION public.api_search_market_medications(uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.api_search_market_medications(uuid, text) TO authenticated;

CREATE FUNCTION public.api_create_catalog_medication_request(
  p_encounter_id uuid,
  p_product_id uuid,
  p_selection_signature text,
  p_request_key uuid,
  p_dose_quantity numeric,
  p_dose_unit text,
  p_route text,
  p_frequency text,
  p_duration_days int,
  p_dispense_quantity numeric,
  p_dispense_unit text,
  p_refills_allowed int,
  p_instructions text,
  p_prior_prescription_id uuid DEFAULT NULL,
  p_part_of_encounter_id uuid DEFAULT NULL,
  p_episode_of_care_id uuid DEFAULT NULL,
  p_allergy_override boolean DEFAULT false,
  p_allergy_override_reason text DEFAULT NULL,
  p_visibility_scope text DEFAULT 'global',
  p_target_pharmacy_ids uuid[] DEFAULT NULL,
  p_prescribe_interaction_ack jsonb DEFAULT NULL,
  p_prescribe_interaction_override text DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_country text;
  v_enc public.encounters;
  v_product authz.medication_catalog_products;
  v_release authz.medication_catalog_releases;
  v_snapshot jsonb;
  v_existing authz.medication_request_catalog_selections;
  v_hash text;
  v_safety jsonb;
  v_ingredients text[];
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT e.* INTO v_enc FROM public.encounters e WHERE e.id = p_encounter_id FOR SHARE;

  IF v_enc.id IS NULL OR NOT authz.is_active(v_uid)
     OR NOT authz.has_permission('medication_request.write', v_enc.organization_id)
     OR NOT authz.has_patient_access(v_enc.patient_id, 'prescriptions')
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_request_key IS NULL OR p_product_id IS NULL OR p_selection_signature IS NULL
     OR p_dose_quantity IS NULL OR NOT p_dose_quantity BETWEEN 0.000001 AND 1000000
     OR p_dispense_quantity IS NULL OR NOT p_dispense_quantity BETWEEN 0.000001 AND 1000000
     OR length(btrim(COALESCE(p_dose_unit, ''))) NOT BETWEEN 1 AND 50
     OR length(btrim(COALESCE(p_dispense_unit, ''))) NOT BETWEEN 1 AND 50
     OR length(btrim(COALESCE(p_frequency, ''))) NOT BETWEEN 1 AND 100
     OR length(btrim(COALESCE(p_route, ''))) NOT BETWEEN 1 AND 100
     OR (p_duration_days IS NOT NULL AND p_duration_days < 1)
     OR (p_refills_allowed IS NOT NULL AND p_refills_allowed < 0)
  THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  v_hash := encode(sha256(convert_to(jsonb_build_array(
    p_encounter_id, p_product_id, p_selection_signature, p_dose_quantity, p_dose_unit, p_route,
    p_frequency, p_duration_days, p_dispense_quantity, p_dispense_unit, p_refills_allowed, p_instructions,
    p_prior_prescription_id, p_part_of_encounter_id, p_episode_of_care_id, p_allergy_override,
    p_allergy_override_reason, p_visibility_scope, p_target_pharmacy_ids, p_prescribe_interaction_ack,
    p_prescribe_interaction_override
  )::text, 'UTF8')), 'hex');

  PERFORM pg_advisory_xact_lock(hashtextextended(v_uid::text || ':' || p_request_key::text, 243));
  SELECT s.* INTO v_existing
  FROM authz.medication_request_catalog_selections s
  WHERE s.actor_uid = v_uid AND s.request_key = p_request_key;
  IF v_existing.id IS NOT NULL THEN
    IF v_existing.request_digest IS DISTINCT FROM v_hash THEN
      RAISE EXCEPTION 'idempotency_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN v_existing.id;
  END IF;

  IF v_enc.status <> 'in-progress' THEN
    RAISE EXCEPTION 'linked_encounter_locked_or_invalid' USING ERRCODE = 'P0001';
  END IF;

  SELECT upper(btrim(o.country_code)) INTO v_country
  FROM public.facilities f
  JOIN public.organizations o ON o.id = f.organization_id
  WHERE f.id = v_enc.organization_id AND o.verification_status = 'verified'
  FOR SHARE OF f, o;

  SELECT p.* INTO v_product FROM authz.medication_catalog_products p
  WHERE p.id = p_product_id AND p.withdrawn_at IS NULL FOR SHARE;
  SELECT r.* INTO v_release FROM authz.medication_catalog_releases r
  WHERE r.id = v_product.release_id AND r.country_code = v_country AND r.withdrawn_at IS NULL
    AND r.verified_at <= statement_timestamp() AND r.valid_until > statement_timestamp() FOR SHARE;

  IF v_release.id IS NULL OR v_product.id IS NULL THEN
    RAISE EXCEPTION 'medication_product_unavailable' USING ERRCODE = 'P0001';
  END IF;

  IF p_visibility_scope IN ('targeted', 'named') AND EXISTS (
    SELECT 1 FROM unnest(p_target_pharmacy_ids) t(id)
    WHERE NOT EXISTS (
      SELECT 1 FROM public.facilities f
      JOIN public.organizations o ON o.id = f.organization_id
      WHERE f.id = t.id AND f.type = 'pharmacy' AND f.status = 'active'
        AND o.verification_status = 'verified' AND upper(btrim(o.country_code)) = v_country
    )
  ) THEN
    RAISE EXCEPTION 'pharmacy_market_mismatch' USING ERRCODE = 'P0001';
  END IF;

  v_snapshot := authz.catalog_product_snapshot(v_product, v_release);
  IF p_selection_signature IS DISTINCT FROM encode(sha256(convert_to(v_snapshot::text, 'UTF8')), 'hex') THEN
    RAISE EXCEPTION 'medication_product_unavailable' USING ERRCODE = 'P0001';
  END IF;
  IF lower(btrim(p_route)) <> lower(btrim(v_product.route)) THEN
    RAISE EXCEPTION 'medication_route_mismatch' USING ERRCODE = 'P0001';
  END IF;

  v_ingredients := authz.resolve_ingredient_rxcuis(v_product.formulary_system, v_product.formulary_code, NULL);
  IF cardinality(v_ingredients) = 0 THEN
    RAISE EXCEPTION 'medication_product_unavailable' USING ERRCODE = 'P0001';
  END IF;
  v_safety := public.api_check_medication_safety(p_patient_id := v_enc.patient_id,
    p_candidate_ingredient_rxcuis := v_ingredients);
  IF (v_safety #>> '{coverage,record_access}') IS DISTINCT FROM 'granted'
     OR (v_safety #>> '{coverage,allergy_access}') IS DISTINCT FROM 'granted' THEN
    RAISE EXCEPTION 'safety_check_failed' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_safety -> 'findings') f WHERE f ->> 'tier' = 'contraindicated') THEN
    RAISE EXCEPTION 'contraindicated_blocked' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_safety -> 'findings') f WHERE f ->> 'kind' = 'allergy')
     AND (NOT COALESCE(p_allergy_override, false) OR length(btrim(COALESCE(p_allergy_override_reason, ''))) = 0)
  THEN
    RAISE EXCEPTION 'medication_allergy_review_required' USING ERRCODE = 'P0001';
  END IF;

  v_id := public.api_create_medication_request(
    p_encounter_id := p_encounter_id,
    p_system := v_product.formulary_system, p_code := v_product.formulary_code,
    p_display := v_snapshot ->> 'display',
    p_dose_quantity := p_dose_quantity, p_dose_unit := btrim(p_dose_unit), p_route := v_product.route,
    p_frequency := btrim(p_frequency), p_duration_days := p_duration_days,
    p_dispense_quantity := p_dispense_quantity, p_refills_allowed := p_refills_allowed,
    p_instructions := p_instructions, p_prior_prescription_id := p_prior_prescription_id,
    p_part_of_encounter_id := p_part_of_encounter_id, p_episode_of_care_id := p_episode_of_care_id,
    p_allergy_override := p_allergy_override, p_allergy_override_reason := p_allergy_override_reason,
    p_visibility_scope := p_visibility_scope, p_target_pharmacy_ids := p_target_pharmacy_ids,
    p_prescribe_interaction_ack := p_prescribe_interaction_ack,
    p_prescribe_interaction_override := p_prescribe_interaction_override
  );
  UPDATE public.medication_requests SET dispense_unit = btrim(p_dispense_unit) WHERE id = v_id;
  INSERT INTO authz.medication_request_catalog_selections (id, actor_uid, request_key, request_digest, encounter_id, product_snapshot)
  VALUES (v_id, v_uid, p_request_key, v_hash, p_encounter_id, v_snapshot);
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.api_create_catalog_medication_request(
  uuid, uuid, text, uuid, numeric, text, text, text, int, numeric, text, int, text, uuid, uuid, uuid, boolean, text, text, uuid[], jsonb, text
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.api_create_catalog_medication_request(
  uuid, uuid, text, uuid, numeric, text, text, text, int, numeric, text, int, text, uuid, uuid, uuid, boolean, text, text, uuid[], jsonb, text
) TO authenticated;

-- A stock or workflow pause uses the existing hold and notification path. Resuming
-- is explicit, auditable, and cannot override a safety hold or dispense medication.
CREATE FUNCTION public.api_manage_pharmacy_operational_hold(
  p_medication_request_id uuid,
  p_organization_id uuid,
  p_action text,
  p_reason text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_mr public.medication_requests;
  v_prescriber uuid;
  v_reason text := btrim(COALESCE(p_reason, ''));
BEGIN
  v_mr := authz.assert_holding_pharmacist(p_medication_request_id, p_organization_id);
  PERFORM authz.rate_limit('pharmacy_operational_hold', 60, 3600);
  IF p_action IS NULL OR p_action NOT IN ('hold', 'resume') OR length(v_reason) NOT BETWEEN 5 AND 600 THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;
  IF v_mr.intent <> 'order' OR v_mr.status NOT IN ('active', 'on-hold') THEN
    RAISE EXCEPTION 'prescription_not_actionable' USING ERRCODE = 'P0001';
  END IF;
  IF p_action = 'hold' THEN
    IF v_mr.status = 'on-hold' THEN
      RETURN jsonb_build_object('id', v_mr.id, 'status', 'on-hold', 'changed', false);
    END IF;
    RETURN public.api_hold_medication_request(v_mr.id, v_reason);
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.medication_safety_holds s
    WHERE s.medication_request_id = v_mr.id AND s.status IN ('active', 'overridden')
  ) THEN
    RAISE EXCEPTION 'pharmacy_clinical_hold_open' USING ERRCODE = 'P0001';
  END IF;
  IF v_mr.valid_until IS NOT NULL AND v_mr.valid_until < now() THEN
    RAISE EXCEPTION 'prescription_expired' USING ERRCODE = 'P0001';
  END IF;
  IF v_mr.status = 'active' THEN
    RETURN jsonb_build_object('id', v_mr.id, 'status', 'active', 'changed', false);
  END IF;

  UPDATE public.medication_requests SET status = 'active', updated_at = now() WHERE id = v_mr.id;
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES ((SELECT auth.uid()), 'pharmacist', 'medication_requests', v_mr.id,
    'UPDATE', jsonb_build_object('operation', 'resume_operational_hold',
      'organization_id', p_organization_id, 'reason_cipher', authz.encrypt_phi(v_reason)));

  SELECT e.recorded_by INTO v_prescriber FROM public.encounters e WHERE e.id = v_mr.encounter_id;
  IF v_prescriber IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_prescriber, 'prescription_hold_resumed', 'medication_request', v_mr.id,
      'A prescription returned to pharmacy review');
  END IF;

  RETURN jsonb_build_object('id', v_mr.id, 'status', 'active', 'changed', true);
END;
$$;
REVOKE ALL ON FUNCTION public.api_manage_pharmacy_operational_hold(uuid, uuid, text, text)
FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.api_manage_pharmacy_operational_hold(uuid, uuid, text, text)
TO authenticated;

-- Catalog-scoped prescriptions must stay in the verified market when claimed
-- and when actually dispensed. Legacy generic orders retain their current scope.
CREATE FUNCTION authz.assert_catalog_pharmacy_market(p_request_id uuid, p_facility_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_country text;
BEGIN
  SELECT s.product_snapshot ->> 'country_code' INTO v_country
  FROM authz.medication_request_catalog_selections s WHERE s.id = p_request_id;
  IF FOUND AND NOT EXISTS (
    SELECT 1 FROM public.facilities f
    JOIN public.organizations o ON o.id = f.organization_id
    WHERE f.id = p_facility_id AND f.type = 'pharmacy' AND f.status = 'active'
      AND o.verification_status = 'verified' AND upper(btrim(o.country_code)) = v_country
  ) THEN
    RAISE EXCEPTION 'pharmacy_market_mismatch' USING ERRCODE = 'P0001';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION authz.assert_catalog_pharmacy_market(uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION authz.guard_catalog_pharmacy_claim()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NEW.accepted_by_org IS NOT NULL AND NEW.accepted_by_org IS DISTINCT FROM OLD.accepted_by_org THEN
    PERFORM authz.assert_catalog_pharmacy_market(NEW.id, NEW.accepted_by_org);
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.guard_catalog_pharmacy_claim() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER medication_requests_guard_catalog_claim
  BEFORE UPDATE OF accepted_by_org ON public.medication_requests
  FOR EACH ROW EXECUTE FUNCTION authz.guard_catalog_pharmacy_claim();

CREATE FUNCTION authz.guard_catalog_pharmacy_dispense()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM authz.assert_catalog_pharmacy_market(NEW.medication_request_id, NEW.organization_id);
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.guard_catalog_pharmacy_dispense() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER medication_dispenses_guard_catalog_market
  BEFORE INSERT ON public.medication_dispenses
  FOR EACH ROW EXECUTE FUNCTION authz.guard_catalog_pharmacy_dispense();
