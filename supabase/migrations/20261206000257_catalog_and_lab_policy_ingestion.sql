-- Operator-verified medication catalog snapshot ingestion (dry run, checksum pin, atomic
-- publish, withdraw kill-switch) and performing-lab analyzer policy bulk onboarding.
--
-- Nothing here ships a product, registration or reference interval. Prescribing stays
-- fail-closed (api_search_market_medications returns 'unavailable') until a platform
-- super administrator, at aal2, publishes a snapshot that passed a clean dry run.
--
-- Checksums: payload_sha256 is the SHA-256 of the exact source bytes the operator verified
-- against the authority's published file (checked in the browser and again in the server
-- action, which hold the raw bytes). canonical_sha256 is computed HERE over the jsonb that
-- was actually validated and ingested, so the audit trail pins the published content.

-- ── Import runs ─────────────────────────────────────────────────────────────────────────
CREATE TABLE authz.medication_catalog_import_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  country_code text NOT NULL CHECK (country_code ~ '^[A-Z]{2}$'),
  authority text NOT NULL CHECK (length(authority) BETWEEN 1 AND 100),
  source_url text NOT NULL CHECK (length(source_url) BETWEEN 1 AND 2048),
  source_version text NOT NULL CHECK (length(source_version) BETWEEN 1 AND 150),
  payload_sha256 text NOT NULL CHECK (payload_sha256 ~ '^[0-9a-f]{64}$'),
  canonical_sha256 text NOT NULL CHECK (canonical_sha256 ~ '^[0-9a-f]{64}$'),
  row_count integer NOT NULL CHECK (row_count >= 0),
  error_count integer NOT NULL DEFAULT 0 CHECK (error_count >= 0),
  status text NOT NULL CHECK (status IN ('dry_run', 'published', 'rolled_back')),
  release_id uuid UNIQUE REFERENCES authz.medication_catalog_releases(id),
  imported_by uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  rollback_reason text CHECK (rollback_reason IS NULL OR length(rollback_reason) BETWEEN 10 AND 600),
  rolled_back_by uuid REFERENCES auth.users(id),
  rolled_back_at timestamptz,
  CHECK ((status = 'dry_run') = (release_id IS NULL)),
  CHECK (status <> 'published' OR error_count = 0),
  CHECK ((status = 'rolled_back') = (rolled_back_at IS NOT NULL AND rolled_back_by IS NOT NULL AND rollback_reason IS NOT NULL))
);
CREATE INDEX medication_catalog_import_runs_recent
  ON authz.medication_catalog_import_runs (country_code, created_at DESC);

ALTER TABLE authz.medication_catalog_import_runs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.medication_catalog_import_runs FROM PUBLIC, anon, authenticated;
CREATE TRIGGER medication_catalog_import_runs_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.medication_catalog_import_runs
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- A run's identity is frozen; the only change is published -> rolled_back, once.
CREATE FUNCTION authz.guard_catalog_import_run_change()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'DELETE'
     OR (NEW.id, NEW.country_code, NEW.authority, NEW.source_url, NEW.source_version, NEW.payload_sha256,
         NEW.canonical_sha256, NEW.row_count, NEW.error_count, NEW.release_id, NEW.imported_by, NEW.created_at)
        IS DISTINCT FROM
        (OLD.id, OLD.country_code, OLD.authority, OLD.source_url, OLD.source_version, OLD.payload_sha256,
         OLD.canonical_sha256, OLD.row_count, OLD.error_count, OLD.release_id, OLD.imported_by, OLD.created_at)
     OR NOT (OLD.status = 'published' AND NEW.status = 'rolled_back') THEN
    RAISE EXCEPTION 'catalog_import_run_immutable' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.guard_catalog_import_run_change() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER medication_catalog_import_runs_guard
  BEFORE UPDATE OR DELETE ON authz.medication_catalog_import_runs
  FOR EACH ROW EXECUTE FUNCTION authz.guard_catalog_import_run_change();

-- ── Shared guards ───────────────────────────────────────────────────────────────────────
-- Platform super administrator (global membership) on an MFA-verified (aal2) session.
CREATE FUNCTION authz.require_platform_super_admin_aal2()
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF authz.is_active(v_uid) IS NOT TRUE OR NOT EXISTS (
    SELECT 1 FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid AND fm.facility_id IS NULL AND fm.role = 'super_admin'
      AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF COALESCE(NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', '') <> 'aal2' THEN
    RAISE EXCEPTION 'mfa_required' USING ERRCODE = 'P0001';
  END IF;
  RETURN v_uid;
END;
$$;
REVOKE ALL ON FUNCTION authz.require_platform_super_admin_aal2() FROM PUBLIC, anon, authenticated;

-- Validates a snapshot envelope and every product row. Returns the row errors (empty when
-- clean) plus the normalized products. Never writes.
CREATE FUNCTION authz.validate_medication_catalog_snapshot(p_country_code text, p_snapshot jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_errors jsonb := '[]'::jsonb;
  v_products jsonb := '[]'::jsonb;
  v_country text := p_snapshot ->> 'country_code';
  v_authority text := btrim(COALESCE(p_snapshot ->> 'authority', ''));
  v_url text := btrim(COALESCE(p_snapshot ->> 'source_url', ''));
  v_version text := btrim(COALESCE(p_snapshot ->> 'source_version', ''));
  v_valid_until timestamptz;
  v_row jsonb;
  v_ord bigint;
  v_field text;
  v_value text;
  v_max int;
  v_ok boolean;
  v_seen text[] := '{}';
  v_reg text;
  v_code text;
BEGIN
  IF jsonb_typeof(p_snapshot) IS DISTINCT FROM 'object' THEN
    RETURN jsonb_build_object('errors', jsonb_build_array(jsonb_build_object('row', 0, 'field', 'snapshot', 'code', 'snapshot_not_object')),
      'products', '[]'::jsonb);
  END IF;
  IF p_snapshot ->> 'format' IS DISTINCT FROM 'wumi.medication_catalog_snapshot.v1' THEN
    v_errors := v_errors || jsonb_build_object('row', 0, 'field', 'format', 'code', 'unsupported_format');
  END IF;
  IF v_country IS NULL OR v_country !~ '^[A-Z]{2}$' OR v_country IS DISTINCT FROM p_country_code THEN
    v_errors := v_errors || jsonb_build_object('row', 0, 'field', 'country_code', 'code', 'country_mismatch');
  END IF;
  IF length(v_authority) NOT BETWEEN 1 AND 100
     OR (v_country = 'PK' AND v_authority <> 'DRAP') OR (v_country = 'US' AND v_authority <> 'FDA') THEN
    v_errors := v_errors || jsonb_build_object('row', 0, 'field', 'authority', 'code', 'authority_mismatch');
  END IF;
  IF v_url !~ '^https://[^/\s]+' OR length(v_url) > 2048 THEN
    v_errors := v_errors || jsonb_build_object('row', 0, 'field', 'source_url', 'code', 'invalid_source_url');
  END IF;
  IF length(v_version) NOT BETWEEN 1 AND 150 THEN
    v_errors := v_errors || jsonb_build_object('row', 0, 'field', 'source_version', 'code', 'invalid_source_version');
  END IF;
  BEGIN
    v_valid_until := (p_snapshot ->> 'valid_until')::timestamptz;
  EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow OR invalid_parameter_value THEN
    v_valid_until := NULL;
  END;
  IF v_valid_until IS NULL THEN
    v_errors := v_errors || jsonb_build_object('row', 0, 'field', 'valid_until', 'code', 'invalid_valid_until');
  ELSIF v_valid_until <= now() THEN
    v_errors := v_errors || jsonb_build_object('row', 0, 'field', 'valid_until', 'code', 'snapshot_expired');
  END IF;
  IF jsonb_typeof(p_snapshot -> 'products') IS DISTINCT FROM 'array' OR jsonb_array_length(p_snapshot -> 'products') = 0 THEN
    RETURN jsonb_build_object('errors', v_errors || jsonb_build_object('row', 0, 'field', 'products', 'code', 'products_required'),
      'products', '[]'::jsonb);
  END IF;
  IF jsonb_array_length(p_snapshot -> 'products') > 20000 THEN
    RETURN jsonb_build_object('errors', v_errors || jsonb_build_object('row', 0, 'field', 'products', 'code', 'too_many_products'),
      'products', '[]'::jsonb);
  END IF;

  FOR v_row, v_ord IN SELECT e, o FROM jsonb_array_elements(p_snapshot -> 'products') WITH ORDINALITY AS t(e, o) LOOP
    IF jsonb_typeof(v_row) <> 'object' THEN
      v_errors := v_errors || jsonb_build_object('row', v_ord, 'field', 'row', 'code', 'row_not_object');
      CONTINUE;
    END IF;
    v_ok := true;
    -- Required text fields and the table's length limits; optional ones may be absent or empty.
    FOREACH v_field IN ARRAY ARRAY['registration_id', 'generic_name', 'manufacturer', 'strength', 'dosage_form',
                                   'route', 'formulary_code', 'brand_name', 'release_characteristic'] LOOP
      IF jsonb_typeof(v_row -> v_field) NOT IN ('string', 'null') THEN
        v_errors := v_errors || jsonb_build_object('row', v_ord, 'field', v_field, 'code', 'not_text');
        v_ok := false;
        CONTINUE;
      END IF;
      v_value := btrim(COALESCE(v_row ->> v_field, ''));
      v_max := CASE WHEN v_field IN ('dosage_form', 'route', 'release_characteristic') THEN 100 ELSE 150 END;
      IF v_value = '' AND v_field NOT IN ('brand_name', 'release_characteristic') THEN
        v_errors := v_errors || jsonb_build_object('row', v_ord, 'field', v_field, 'code', 'required');
        v_ok := false;
      ELSIF length(v_value) > v_max THEN
        v_errors := v_errors || jsonb_build_object('row', v_ord, 'field', v_field, 'code', 'too_long');
        v_ok := false;
      END IF;
    END LOOP;
    CONTINUE WHEN NOT v_ok;

    v_reg := btrim(v_row ->> 'registration_id');
    v_code := btrim(v_row ->> 'formulary_code');
    IF lower(v_reg) = ANY (v_seen) THEN
      v_errors := v_errors || jsonb_build_object('row', v_ord, 'field', 'registration_id', 'code', 'duplicate_registration_id');
      CONTINUE;
    END IF;
    v_seen := v_seen || lower(v_reg);
    IF NOT EXISTS (SELECT 1 FROM public.codes c WHERE c.system = 'urn:wumi:formulary' AND c.code = v_code) THEN
      v_errors := v_errors || jsonb_build_object('row', v_ord, 'field', 'formulary_code', 'code', 'unmapped_formulary_code');
      CONTINUE;
    END IF;
    IF cardinality(authz.resolve_ingredient_rxcuis('urn:wumi:formulary', v_code, NULL)) = 0 THEN
      v_errors := v_errors || jsonb_build_object('row', v_ord, 'field', 'formulary_code', 'code', 'unresolved_ingredients');
      CONTINUE;
    END IF;

    -- Release characteristic is preserved verbatim: an ER product must never read as IR.
    v_products := v_products || jsonb_build_object(
      'registration_id', v_reg,
      'generic_name', btrim(v_row ->> 'generic_name'),
      'brand_name', NULLIF(btrim(COALESCE(v_row ->> 'brand_name', '')), ''),
      'manufacturer', btrim(v_row ->> 'manufacturer'),
      'strength', btrim(v_row ->> 'strength'),
      'dosage_form', btrim(v_row ->> 'dosage_form'),
      'route', btrim(v_row ->> 'route'),
      'release_characteristic', NULLIF(btrim(COALESCE(v_row ->> 'release_characteristic', '')), ''),
      'formulary_code', v_code);
  END LOOP;

  RETURN jsonb_build_object('errors', v_errors, 'products', v_products, 'valid_until', v_valid_until);
END;
$$;
REVOKE ALL ON FUNCTION authz.validate_medication_catalog_snapshot(text, jsonb) FROM PUBLIC, anon, authenticated;

-- ── Dry run and atomic publish ─────────────────────────────────────────────────────────
CREATE FUNCTION public.api_publish_medication_catalog_release(
  p_country_code text,
  p_snapshot jsonb,
  p_payload_sha256 text,
  p_dry_run boolean DEFAULT true
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := authz.require_platform_super_admin_aal2();
  v_country text := upper(btrim(COALESCE(p_country_code, '')));
  v_canonical text;
  v_check jsonb;
  v_errors jsonb;
  v_rows int;
  v_run_id uuid;
  v_release authz.medication_catalog_releases;
  v_prior uuid;
  v_synthetic boolean;
BEGIN
  PERFORM authz.rate_limit('catalog_import', 60, 3600);
  IF v_country !~ '^[A-Z]{2}$' OR p_snapshot IS NULL OR p_dry_run IS NULL
     OR COALESCE(p_payload_sha256, '') !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  v_canonical := encode(sha256(convert_to(p_snapshot::text, 'UTF8')), 'hex');
  v_check := authz.validate_medication_catalog_snapshot(v_country, p_snapshot);
  v_errors := v_check -> 'errors';
  v_rows := CASE WHEN jsonb_typeof(p_snapshot -> 'products') = 'array' THEN jsonb_array_length(p_snapshot -> 'products') ELSE 0 END;

  IF p_dry_run THEN
    INSERT INTO authz.medication_catalog_import_runs (country_code, authority, source_url, source_version,
      payload_sha256, canonical_sha256, row_count, error_count, status, imported_by)
    VALUES (v_country, left(COALESCE(NULLIF(btrim(p_snapshot ->> 'authority'), ''), 'unknown'), 100),
      left(COALESCE(NULLIF(btrim(p_snapshot ->> 'source_url'), ''), 'unknown'), 2048),
      left(COALESCE(NULLIF(btrim(p_snapshot ->> 'source_version'), ''), 'unknown'), 150),
      p_payload_sha256, v_canonical, v_rows, jsonb_array_length(v_errors), 'dry_run', v_uid)
    RETURNING id INTO v_run_id;
    RETURN jsonb_build_object('ok', jsonb_array_length(v_errors) = 0, 'dry_run', true, 'run_id', v_run_id,
      'country_code', v_country, 'row_count', v_rows, 'valid_row_count', jsonb_array_length(v_check -> 'products'),
      'canonical_sha256', v_canonical, 'payload_sha256', p_payload_sha256,
      'error_count', jsonb_array_length(v_errors),
      'errors', COALESCE((SELECT jsonb_agg(e) FROM (SELECT e FROM jsonb_array_elements(v_errors) e LIMIT 200) q), '[]'::jsonb));
  END IF;

  IF jsonb_array_length(v_errors) > 0 THEN
    RAISE EXCEPTION 'snapshot_invalid' USING ERRCODE = 'P0001';
  END IF;
  -- Fixture snapshots exist for tests and training only; they can never become a live catalog.
  v_synthetic := COALESCE(p_snapshot ->> 'synthetic', 'false') <> 'false'
    OR (p_snapshot ->> 'source_url') ~* '^https://([^/]*\.)?(invalid|test|example|localhost)(:[0-9]+)?(/|$)';
  IF v_synthetic AND COALESCE(current_setting('wumi.catalog_fixture_mode', true), '') <> 'on' THEN
    RAISE EXCEPTION 'synthetic_snapshot_refused' USING ERRCODE = 'P0001';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('medication_catalog:' || v_country, 257));

  -- The operator must have seen a clean dry run of exactly this content.
  IF NOT EXISTS (
    SELECT 1 FROM authz.medication_catalog_import_runs r
    WHERE r.country_code = v_country AND r.status = 'dry_run' AND r.error_count = 0
      AND r.canonical_sha256 = v_canonical AND r.payload_sha256 = p_payload_sha256
      AND r.imported_by = v_uid AND r.created_at > now() - interval '24 hours'
  ) THEN
    RAISE EXCEPTION 'dry_run_required' USING ERRCODE = 'P0001';
  END IF;

  -- A retried publish of the live release replays instead of failing.
  SELECT rel.* INTO v_release FROM authz.medication_catalog_releases rel
  JOIN authz.medication_catalog_import_runs r ON r.release_id = rel.id
  WHERE rel.country_code = v_country AND rel.withdrawn_at IS NULL
    AND r.status = 'published' AND r.canonical_sha256 = v_canonical;
  IF v_release.id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'dry_run', false, 'replayed', true, 'release_id', v_release.id,
      'country_code', v_country, 'canonical_sha256', v_canonical);
  END IF;
  IF EXISTS (SELECT 1 FROM authz.medication_catalog_releases rel
             WHERE rel.country_code = v_country AND rel.authority = btrim(p_snapshot ->> 'authority')
               AND rel.source_version = btrim(p_snapshot ->> 'source_version')) THEN
    RAISE EXCEPTION 'release_version_exists' USING ERRCODE = 'P0001';
  END IF;

  UPDATE authz.medication_catalog_releases SET withdrawn_at = now()
  WHERE country_code = v_country AND withdrawn_at IS NULL
  RETURNING id INTO v_prior;

  INSERT INTO authz.medication_catalog_releases (country_code, authority, source_url, source_version,
    verified_by, verified_at, valid_until)
  VALUES (v_country, btrim(p_snapshot ->> 'authority'), btrim(p_snapshot ->> 'source_url'),
    btrim(p_snapshot ->> 'source_version'), v_uid, now(), (v_check ->> 'valid_until')::timestamptz)
  RETURNING * INTO v_release;

  INSERT INTO authz.medication_catalog_products (release_id, registration_id, generic_name, brand_name, manufacturer,
    strength, dosage_form, route, release_characteristic, formulary_code)
  SELECT v_release.id, p ->> 'registration_id', p ->> 'generic_name', p ->> 'brand_name', p ->> 'manufacturer',
    p ->> 'strength', p ->> 'dosage_form', p ->> 'route', p ->> 'release_characteristic', p ->> 'formulary_code'
  FROM jsonb_array_elements(v_check -> 'products') p;

  INSERT INTO authz.medication_catalog_import_runs (country_code, authority, source_url, source_version,
    payload_sha256, canonical_sha256, row_count, error_count, status, release_id, imported_by)
  VALUES (v_country, v_release.authority, v_release.source_url, v_release.source_version,
    p_payload_sha256, v_canonical, v_rows, 0, 'published', v_release.id, v_uid)
  RETURNING id INTO v_run_id;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, 'super_admin', 'medication_catalog_releases', v_release.id, 'INSERT',
    jsonb_build_object('operation', 'publish_catalog_release', 'run_id', v_run_id, 'country_code', v_country,
      'authority', v_release.authority, 'source_version', v_release.source_version,
      'payload_sha256', p_payload_sha256, 'canonical_sha256', v_canonical, 'row_count', v_rows,
      'withdrawn_prior_release_id', v_prior));

  RETURN jsonb_build_object('ok', true, 'dry_run', false, 'replayed', false, 'release_id', v_release.id,
    'run_id', v_run_id, 'country_code', v_country, 'row_count', v_rows, 'canonical_sha256', v_canonical,
    'withdrawn_prior_release_id', v_prior);
END;
$$;
REVOKE ALL ON FUNCTION public.api_publish_medication_catalog_release(text, jsonb, text, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.api_publish_medication_catalog_release(text, jsonb, text, boolean) TO authenticated;

-- ── Kill-switch ────────────────────────────────────────────────────────────────────────
-- Withdrawing never restores an older release: the country returns to fail-closed until
-- an operator publishes a corrected snapshot.
CREATE FUNCTION public.api_withdraw_medication_catalog_release(p_release_id uuid, p_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := authz.require_platform_super_admin_aal2();
  v_reason text := btrim(COALESCE(p_reason, ''));
  v_release authz.medication_catalog_releases;
BEGIN
  PERFORM authz.rate_limit('catalog_import', 60, 3600);
  IF p_release_id IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF length(v_reason) NOT BETWEEN 10 AND 600 THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;
  SELECT r.* INTO v_release FROM authz.medication_catalog_releases r WHERE r.id = p_release_id FOR UPDATE;
  IF v_release.id IS NULL THEN
    RAISE EXCEPTION 'not_found' USING ERRCODE = 'P0001';
  END IF;
  IF v_release.withdrawn_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'release_id', v_release.id, 'changed', false,
      'country_code', v_release.country_code, 'withdrawn_at', v_release.withdrawn_at);
  END IF;

  UPDATE authz.medication_catalog_releases SET withdrawn_at = now() WHERE id = v_release.id;
  UPDATE authz.medication_catalog_import_runs
  SET status = 'rolled_back', rollback_reason = v_reason, rolled_back_by = v_uid, rolled_back_at = now()
  WHERE release_id = v_release.id AND status = 'published';

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, 'super_admin', 'medication_catalog_releases', v_release.id, 'UPDATE',
    jsonb_build_object('operation', 'withdraw_catalog_release', 'country_code', v_release.country_code,
      'authority', v_release.authority, 'source_version', v_release.source_version, 'reason', v_reason));

  RETURN jsonb_build_object('ok', true, 'release_id', v_release.id, 'changed', true,
    'country_code', v_release.country_code, 'withdrawn_at', now());
END;
$$;
REVOKE ALL ON FUNCTION public.api_withdraw_medication_catalog_release(uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.api_withdraw_medication_catalog_release(uuid, text) TO authenticated;

-- ── Read model for the operator console ────────────────────────────────────────────────
CREATE FUNCTION public.api_list_medication_catalog_imports()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_releases jsonb;
  v_runs jsonb;
BEGIN
  PERFORM authz.require_platform_super_admin_aal2();
  PERFORM authz.rate_limit('catalog_import_read', 600, 3600);
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', r.id, 'country_code', r.country_code, 'authority', r.authority,
      'source_url', r.source_url, 'source_version', r.source_version, 'verified_at', r.verified_at,
      'valid_until', r.valid_until, 'withdrawn_at', r.withdrawn_at,
      'product_count', (SELECT count(*) FROM authz.medication_catalog_products p WHERE p.release_id = r.id))
    ORDER BY r.withdrawn_at IS NOT NULL, r.verified_at DESC), '[]'::jsonb)
  INTO v_releases
  FROM (SELECT * FROM authz.medication_catalog_releases ORDER BY withdrawn_at IS NOT NULL, verified_at DESC LIMIT 50) r;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', r.id, 'country_code', r.country_code, 'authority', r.authority,
      'source_version', r.source_version, 'payload_sha256', r.payload_sha256, 'canonical_sha256', r.canonical_sha256,
      'row_count', r.row_count, 'error_count', r.error_count, 'status', r.status, 'release_id', r.release_id,
      'created_at', r.created_at, 'rolled_back_at', r.rolled_back_at) ORDER BY r.created_at DESC), '[]'::jsonb)
  INTO v_runs
  FROM (SELECT * FROM authz.medication_catalog_import_runs ORDER BY created_at DESC LIMIT 50) r;

  RETURN jsonb_build_object('releases', v_releases, 'runs', v_runs);
END;
$$;
REVOKE ALL ON FUNCTION public.api_list_medication_catalog_imports() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.api_list_medication_catalog_imports() TO authenticated;

-- ── Lab analyzer policy bulk onboarding ───────────────────────────────────────────────
-- A lab director stages a whole analyzer menu in one atomic, idempotent call. Each row
-- lands as a proposal: the 0253 two-person rule still applies, so a second director
-- approves each policy with step-up before any limit is used. Nothing is ever seeded.
CREATE TABLE authz.lab_policy_import_batches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  request_id uuid NOT NULL,
  request_digest text NOT NULL CHECK (request_digest ~ '^[0-9a-f]{64}$'),
  result jsonb NOT NULL,
  imported_by uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (facility_id, request_id)
);
ALTER TABLE authz.lab_policy_import_batches ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.lab_policy_import_batches FROM PUBLIC, anon, authenticated;
CREATE TRIGGER lab_policy_import_batches_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.lab_policy_import_batches
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
CREATE TRIGGER lab_policy_import_batches_immutable
  BEFORE UPDATE OR DELETE ON authz.lab_policy_import_batches
  FOR EACH ROW EXECUTE FUNCTION authz.lab_lineage_append_only();

CREATE FUNCTION public.api_bulk_upsert_lab_analyzer_policies(p_facility_id uuid, p_policies jsonb, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_digest text;
  v_batch authz.lab_policy_import_batches;
  v_row jsonb;
  v_ord bigint;
  v_scopes text[] := '{}';
  v_scope text;
  v_p authz.lab_analyzer_policies;
  v_active authz.lab_analyzer_policies;
  v_row_digest text;
  v_ids jsonb := '[]'::jsonb;
  v_unchanged int := 0;
  v_superseded int := 0;
  v_n int;
  v_result jsonb;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.policy.approve');
  PERFORM authz.rate_limit('lab_policy_write', 120, 3600);
  -- 100 rows keeps one batch (insert plus superseded pending rows) inside the write budget.
  IF p_request_id IS NULL OR jsonb_typeof(p_policies) IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_policies) NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  v_digest := encode(sha256(convert_to(p_policies::text, 'UTF8')), 'hex');
  PERFORM pg_advisory_xact_lock(hashtextextended(p_facility_id::text || ':' || p_request_id::text, 257));
  SELECT b.* INTO v_batch FROM authz.lab_policy_import_batches b
  WHERE b.facility_id = p_facility_id AND b.request_id = p_request_id;
  IF v_batch.id IS NOT NULL THEN
    IF v_batch.request_digest <> v_digest THEN
      RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN v_batch.result || jsonb_build_object('batch_id', v_batch.id, 'replayed', true);
  END IF;

  FOR v_row, v_ord IN SELECT e, o FROM jsonb_array_elements(p_policies) WITH ORDINALITY AS t(e, o) LOOP
    BEGIN
      IF jsonb_typeof(v_row) <> 'object' THEN
        RAISE EXCEPTION 'invalid_policy' USING ERRCODE = 'P0001';
      END IF;
      v_p := NULL;
      v_p.facility_id := p_facility_id;
      v_p.loinc_code := btrim(v_row ->> 'loinc_code');
      v_p.analyzer_name := btrim(v_row ->> 'analyzer_name');
      v_p.method_name := btrim(v_row ->> 'method_name');
      v_p.specimen_type := btrim(v_row ->> 'specimen_type');
      v_p.unit := btrim(v_row ->> 'unit');
      v_p.age_group := v_row ->> 'age_group';
      v_p.sex_scope := v_row ->> 'sex_scope';
      v_p.ref_low := (v_row ->> 'ref_low')::numeric;
      v_p.ref_high := (v_row ->> 'ref_high')::numeric;
      v_p.decision_limit_note := NULLIF(btrim(v_row ->> 'decision_limit_note'), '');
      v_p.critical_low := (v_row ->> 'critical_low')::numeric;
      v_p.critical_high := (v_row ->> 'critical_high')::numeric;
      v_p.effective_from := (v_row ->> 'effective_from')::timestamptz;
    EXCEPTION WHEN invalid_text_representation OR invalid_datetime_format OR datetime_field_overflow
                   OR numeric_value_out_of_range OR invalid_parameter_value THEN
      RAISE EXCEPTION 'invalid_policy' USING ERRCODE = 'P0001', DETAIL = format('row %s', v_ord);
    END;
    IF v_p.effective_from IS NULL THEN
      RAISE EXCEPTION 'invalid_policy' USING ERRCODE = 'P0001', DETAIL = format('row %s', v_ord);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.codes c WHERE c.system = 'http://loinc.org' AND c.code = v_p.loinc_code) THEN
      RAISE EXCEPTION 'unknown_analyte' USING ERRCODE = 'P0001', DETAIL = format('row %s', v_ord);
    END IF;
    v_scope := concat_ws('|', v_p.loinc_code, lower(v_p.specimen_type), v_p.unit, v_p.age_group, v_p.sex_scope);
    IF v_scope = ANY (v_scopes) THEN
      RAISE EXCEPTION 'duplicate_policy_scope' USING ERRCODE = 'P0001', DETAIL = format('row %s', v_ord);
    END IF;
    v_scopes := v_scopes || v_scope;

    -- Same digest recipe as api_propose_lab_analyzer_policy, so the two paths agree.
    v_row_digest := encode(sha256(convert_to(jsonb_build_array(v_p.loinc_code, v_p.analyzer_name, v_p.method_name,
      v_p.specimen_type, v_p.unit, v_p.age_group, v_p.sex_scope, v_p.ref_low, v_p.ref_high, v_p.decision_limit_note,
      v_p.critical_low, v_p.critical_high, v_p.effective_from)::text, 'UTF8')), 'hex');

    -- Unchanged when the approved policy in force already says exactly this.
    SELECT a.* INTO v_active FROM authz.lab_analyzer_policies a
    WHERE a.facility_id = p_facility_id AND a.loinc_code = v_p.loinc_code
      AND lower(a.specimen_type) = lower(v_p.specimen_type) AND a.unit = v_p.unit
      AND a.age_group = v_p.age_group AND a.sex_scope = v_p.sex_scope
      AND a.approved_at IS NOT NULL AND a.retired_at IS NULL;
    IF v_active.id IS NOT NULL
       AND (v_active.analyzer_name, v_active.method_name, v_active.specimen_type, v_active.ref_low, v_active.ref_high,
            v_active.decision_limit_note, v_active.critical_low, v_active.critical_high)
           IS NOT DISTINCT FROM
           (v_p.analyzer_name, v_p.method_name, v_p.specimen_type, v_p.ref_low, v_p.ref_high,
            v_p.decision_limit_note, v_p.critical_low, v_p.critical_high) THEN
      v_unchanged := v_unchanged + 1;
      v_ids := v_ids || jsonb_build_object('row', v_ord, 'outcome', 'unchanged', 'policy_id', v_active.id);
      CONTINUE;
    END IF;

    -- An older unapproved proposal for the same scope is superseded, never left to race.
    UPDATE authz.lab_analyzer_policies a SET retired_at = now(), retired_by = v_uid
    WHERE a.facility_id = p_facility_id AND a.loinc_code = v_p.loinc_code
      AND lower(a.specimen_type) = lower(v_p.specimen_type) AND a.unit = v_p.unit
      AND a.age_group = v_p.age_group AND a.sex_scope = v_p.sex_scope
      AND a.approved_at IS NULL AND a.retired_at IS NULL;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_superseded := v_superseded + v_n;

    BEGIN
      INSERT INTO authz.lab_analyzer_policies (facility_id, loinc_code, analyzer_name, method_name, specimen_type, unit,
        age_group, sex_scope, ref_low, ref_high, decision_limit_note, critical_low, critical_high, proposed_by,
        effective_from, request_id, request_digest)
      VALUES (p_facility_id, v_p.loinc_code, v_p.analyzer_name, v_p.method_name, v_p.specimen_type, v_p.unit,
        v_p.age_group, v_p.sex_scope, v_p.ref_low, v_p.ref_high, v_p.decision_limit_note, v_p.critical_low,
        v_p.critical_high, v_uid, v_p.effective_from,
        md5(p_request_id::text || ':' || v_ord::text)::uuid, v_row_digest)
      RETURNING * INTO v_p;
    EXCEPTION WHEN check_violation OR not_null_violation OR unique_violation THEN
      RAISE EXCEPTION 'invalid_policy' USING ERRCODE = 'P0001', DETAIL = format('row %s', v_ord);
    END;
    v_ids := v_ids || jsonb_build_object('row', v_ord, 'outcome', 'proposed', 'policy_id', v_p.id);
  END LOOP;

  v_result := jsonb_build_object('ok', true, 'facility_id', p_facility_id,
    'proposed', jsonb_array_length(v_ids) - v_unchanged, 'unchanged', v_unchanged,
    'superseded_pending', v_superseded, 'awaiting_second_approval', jsonb_array_length(v_ids) - v_unchanged,
    'rows', v_ids);
  INSERT INTO authz.lab_policy_import_batches (facility_id, request_id, request_digest, result, imported_by)
  VALUES (p_facility_id, p_request_id, v_digest, v_result, v_uid)
  RETURNING id INTO v_batch.id;
  RETURN v_result || jsonb_build_object('batch_id', v_batch.id, 'replayed', false);
END;
$$;
REVOKE ALL ON FUNCTION public.api_bulk_upsert_lab_analyzer_policies(uuid, jsonb, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.api_bulk_upsert_lab_analyzer_policies(uuid, jsonb, uuid) TO authenticated;
