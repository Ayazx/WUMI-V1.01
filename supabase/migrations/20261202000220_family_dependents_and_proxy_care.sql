BEGIN;

ALTER TABLE public.patient_relationships
  ADD COLUMN IF NOT EXISTS can_manage_consents boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS revoked_at timestamptz,
  ADD COLUMN IF NOT EXISTS revoked_by uuid REFERENCES auth.users(id);

-- The ALTER holds an ACCESS EXCLUSIVE lock through index creation. Keep the
-- oldest active link and its permissions. Retain redundant rows as history.
WITH ranked AS (
  SELECT id, row_number() OVER (
    PARTITION BY patient_id, proxy_user_id ORDER BY created_at, id
  ) AS position
  FROM public.patient_relationships
  WHERE status = 'active'
)
UPDATE public.patient_relationships AS r
SET status = 'inactive', revoked_at = now(), revoked_by = NULL
FROM ranked
WHERE ranked.id = r.id AND ranked.position > 1;

CREATE UNIQUE INDEX IF NOT EXISTS idx_patient_relationships_active_uq
  ON public.patient_relationships (patient_id, proxy_user_id) WHERE status = 'active';
CREATE INDEX IF NOT EXISTS idx_patient_relationships_active_proxy
  ON public.patient_relationships (proxy_user_id, patient_id) WHERE status = 'active';

-- The existing SELECT policy and both existing row triggers stay in effect.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.patient_relationships FROM PUBLIC, anon, authenticated;

-- One private row per recipient serializes capacity checks. Updating its
-- version also makes fixed-snapshot writers retry on a concurrent change.
CREATE TABLE IF NOT EXISTS authz.family_proxy_writers (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  write_xid xid8 NOT NULL
);
ALTER TABLE authz.family_proxy_writers ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.family_proxy_writers FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.family_proxy_writers FROM PUBLIC, anon, authenticated;
-- With no client policies, the private synchronization state is invisible.
GRANT SELECT ON authz.family_proxy_writers TO authenticated;
CREATE OR REPLACE TRIGGER family_proxy_writers_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.family_proxy_writers
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
CREATE OR REPLACE TRIGGER rate_limit_write
  BEFORE INSERT OR UPDATE ON authz.family_proxy_writers
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();
CREATE OR REPLACE FUNCTION authz.check_family_proxy_capacity(p_proxy uuid, p_chart uuid)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $$
BEGIN
  INSERT INTO authz.family_proxy_writers (id, write_xid)
  VALUES (p_proxy, pg_catalog.pg_current_xact_id())
  ON CONFLICT (id) DO UPDATE SET write_xid = excluded.write_xid;
  IF p_chart IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.patient_relationships
    WHERE proxy_user_id = p_proxy AND patient_id = p_chart AND status = 'active'
  ) THEN
    RAISE EXCEPTION 'already_exists';
  END IF;
  IF (SELECT count(*) FROM public.patient_relationships
      WHERE proxy_user_id = p_proxy AND status = 'active') >= 12 THEN
    RAISE EXCEPTION 'limit_exceeded';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION authz.check_family_proxy_capacity(uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_create_dependent_patient(
  p_given_name text, p_family_name text, p_gender text, p_birth_date date,
  p_relationship text DEFAULT 'child'
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_given text := regexp_replace(p_given_name, '^[[:space:]]+|[[:space:]]+$', '', 'g');
  v_family text := regexp_replace(p_family_name, '^[[:space:]]+|[[:space:]]+$', '', 'g');
  v_chart public.patients%ROWTYPE;
  v_link uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;

  IF coalesce(v_given, '') = '' OR coalesce(v_family, '') = ''
     OR p_gender IS NULL OR p_gender NOT IN ('male','female','other','unknown')
     OR p_birth_date IS NULL OR p_birth_date NOT BETWEEN DATE '1900-01-01' AND CURRENT_DATE
     OR p_relationship IS NULL OR p_relationship NOT IN ('child','parent','spouse','sibling','guardian','caregiver')
  THEN
    RAISE EXCEPTION 'invalid_argument';
  END IF;
  PERFORM authz.check_family_proxy_capacity(v_uid, NULL);

  INSERT INTO public.patients (user_id, app_id, given_name, family_name, gender, birth_date, record_sharing_posture)
  VALUES (NULL, authz.issue_app_id(), v_given, v_family, p_gender, p_birth_date, 'private')
  RETURNING * INTO v_chart;

  INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status, can_manage_consents)
  VALUES (v_chart.id, v_uid, p_relationship, 'active', true)
  RETURNING id INTO v_link;

  RETURN jsonb_build_object(
    'patient_id', v_chart.id, 'relationship_id', v_link, 'app_id', v_chart.app_id,
    'given_name', v_chart.given_name, 'family_name', v_chart.family_name, 'gender', v_chart.gender,
    'birth_date', v_chart.birth_date, 'relationship', p_relationship, 'status', 'active'
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_grant_family_proxy(
  p_proxy_email text, p_relationship text DEFAULT 'caregiver', p_can_manage_consents boolean DEFAULT false
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_chart uuid;
  v_target uuid;
  v_email text;
  v_link uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;

  -- Use the same default chart as analytics. A concurrent ownership change
  -- or merge must wait until this grant has finished.
  SELECT p.id INTO v_chart FROM public.patients AS p
  WHERE p.user_id = v_uid AND p.merged_into IS NULL
  ORDER BY p.created_at, p.id LIMIT 1 FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;

  v_email := lower(btrim(p_proxy_email));
  IF v_email IS NULL OR v_email !~ '[^[:space:]]' OR p_can_manage_consents IS NULL
     OR p_relationship IS NULL OR p_relationship NOT IN ('child','parent','spouse','sibling','guardian','caregiver')
  THEN
    RAISE EXCEPTION 'invalid_argument';
  END IF;
  BEGIN
    SELECT u.id INTO STRICT v_target FROM auth.users AS u
    WHERE lower(btrim(u.email)) = v_email AND authz.is_active(u.id) IS TRUE;
  EXCEPTION WHEN no_data_found OR too_many_rows THEN
    RAISE EXCEPTION 'not_found';
  END;
  IF v_target = v_uid THEN RAISE EXCEPTION 'invalid_argument'; END IF;

  PERFORM authz.check_family_proxy_capacity(v_target, v_chart);
  INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status, can_manage_consents)
  VALUES (v_chart, v_target, p_relationship, 'active', p_can_manage_consents)
  ON CONFLICT (patient_id, proxy_user_id) WHERE status = 'active' DO NOTHING
  RETURNING id INTO v_link;
  IF NOT FOUND THEN RAISE EXCEPTION 'already_exists'; END IF;

  RETURN jsonb_build_object(
    'relationship_id', v_link, 'patient_id', v_chart, 'proxy_user_id', v_target,
    'relationship', p_relationship, 'can_manage_consents', p_can_manage_consents, 'status', 'active'
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_revoke_family_proxy(p_relationship_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_status text;
  v_when timestamptz;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;

  SELECT r.status INTO v_status FROM public.patient_relationships AS r
  WHERE r.id = p_relationship_id AND (r.proxy_user_id = v_uid OR EXISTS (
    SELECT 1 FROM public.patients AS p
    WHERE p.id = r.patient_id AND p.user_id = v_uid
    FOR SHARE
  ))
  FOR UPDATE OF r;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  IF v_status <> 'active' THEN RAISE EXCEPTION 'invalid_state'; END IF;

  UPDATE public.patient_relationships
  SET status = 'inactive', revoked_at = now(), revoked_by = v_uid
  WHERE id = p_relationship_id
  RETURNING revoked_at INTO v_when;
  RETURN jsonb_build_object('relationship_id', p_relationship_id, 'status', 'inactive', 'revoked_at', v_when);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_list_my_family_care()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_dependents jsonb;
  v_caregivers jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;

  -- Analytics checks proxy membership on the root ID. An old link on a
  -- merged chart alone confers no right to see the surviving chart.
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'relationship_id', r.id, 'patient_id', p.id, 'app_id', p.app_id,
    'full_name', btrim(concat_ws(' ', p.given_name, p.family_name)),
    'given_name', p.given_name, 'family_name', p.family_name, 'gender', p.gender,
    'birth_date', p.birth_date, 'relationship', r.relationship, 'can_manage_consents', r.can_manage_consents,
    'status', r.status, 'created_at', r.created_at
  ) ORDER BY r.created_at DESC, r.id), '[]'::jsonb)
  INTO v_dependents
  FROM public.patient_relationships AS r JOIN public.patients AS p ON p.id = r.patient_id
  WHERE r.proxy_user_id = v_uid AND r.status = 'active' AND p.merged_into IS NULL;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'relationship_id', r.id, 'proxy_user_id', r.proxy_user_id,
    'caregiver_name', coalesce(nullif(btrim(pr.display_name), ''), 'Caregiver'),
    'relationship', r.relationship, 'can_manage_consents', r.can_manage_consents,
    'status', r.status, 'created_at', r.created_at
  ) ORDER BY r.created_at DESC, r.id), '[]'::jsonb)
  INTO v_caregivers
  FROM public.patient_relationships AS r
  LEFT JOIN public.profiles AS pr ON pr.id = r.proxy_user_id
  WHERE r.status = 'active' AND r.patient_id = (
    SELECT p.id FROM public.patients AS p
    WHERE p.user_id = v_uid AND p.merged_into IS NULL
    ORDER BY p.created_at, p.id LIMIT 1
  );

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  SELECT v_uid, (SELECT authz.current_role_at(NULL::uuid)), 'patients', d.patient_id, 'READ',
         jsonb_build_object('op', 'list_my_family_care')
  FROM jsonb_to_recordset(v_dependents) AS d(patient_id uuid);
  RETURN jsonb_build_object('dependents', v_dependents, 'caregivers', v_caregivers);
END;
$$;

REVOKE ALL ON FUNCTION public.api_create_dependent_patient(text,text,text,date,text),
  public.api_grant_family_proxy(text,text,boolean), public.api_revoke_family_proxy(uuid),
  public.api_list_my_family_care() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_create_dependent_patient(text,text,text,date,text),
  public.api_grant_family_proxy(text,text,boolean), public.api_revoke_family_proxy(uuid),
  public.api_list_my_family_care() TO authenticated;

COMMIT;
