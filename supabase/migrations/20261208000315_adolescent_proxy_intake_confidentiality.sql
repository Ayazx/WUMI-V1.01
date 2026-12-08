-- Preserve the family-care response from migration 0275 and enforce the saved lock on combined proxy intake reads.
BEGIN;

CREATE OR REPLACE FUNCTION authz.intake_actor(p_patient_id uuid, OUT root uuid, OUT mode text, OUT facility_id uuid)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
  IF p_patient_id IS NULL THEN
    SELECT p.id INTO root FROM public.patients p
    WHERE p.user_id = v_uid AND p.merged_into IS NULL ORDER BY p.created_at, p.id LIMIT 1;
  ELSIF EXISTS (SELECT 1 FROM public.patients p WHERE p.id = p_patient_id) THEN
    root := public.patient_root(p_patient_id);
  END IF;
  IF root IS NULL THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
  IF authz.is_patient_self(root) THEN mode := 'self'; RETURN; END IF;
  IF authz.is_patient_proxy(root) THEN
    -- The intake RPC combines sensitive and routine sections into one workspace.
    -- A locked caregiver can still use scheduling and other proxy-only tools.
    IF NOT authz.proxy_allows_category(root, NULL) THEN
      RAISE EXCEPTION 'proxy_intake_locked' USING ERRCODE = 'P0001';
    END IF;
    mode := 'proxy';
    RETURN;
  END IF;
  SELECT fm.facility_id INTO facility_id
  FROM public.facility_memberships fm
  WHERE fm.user_id = v_uid AND fm.facility_id IS NOT NULL
    AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
    AND authz.intake_staff_link(root, fm.facility_id)
  ORDER BY fm.facility_id LIMIT 1;
  IF facility_id IS NOT NULL THEN mode := 'staff_assisted'; RETURN; END IF;
  RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_actor(uuid) FROM PUBLIC, anon, authenticated;

-- These directly readable tables contain sensitive or combined history.
-- Preserve the original self and audited staff paths while denying locked proxies.
DO $$
DECLARE table_name text;
BEGIN
  FOREACH table_name IN ARRAY ARRAY['reproductive_history_entries', 'social_history_entries', 'patient_intake_submissions'] LOOP
    EXECUTE format($policy$
      CREATE POLICY p_proxy_intake_confidentiality ON public.%I
      AS RESTRICTIVE FOR SELECT TO authenticated
      USING (
        (SELECT authz.is_patient_self(patient_id))
        OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
        OR NOT (SELECT authz.is_patient_proxy(patient_id))
        OR (SELECT authz.proxy_allows_category(patient_id, NULL))
      )
    $policy$, table_name);
  END LOOP;
END;
$$;

COMMIT;
