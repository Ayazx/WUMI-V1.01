-- Matrix D93: consent requests name the clinician's role and facility for the patient.
-- The body lives in api_list_my_consents_unbudgeted; the public function stays the 300/h
-- rate-limited wrapper from 0178, restored here.
CREATE OR REPLACE FUNCTION public.api_list_my_consents_unbudgeted()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_out jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'id',                  c.id,
             'grantee_type',        c.grantee_type,
             -- Minimal grantee LABEL only (Review M) — never the grantee's contact/PHI.
             'grantee_label',       CASE
                                      WHEN c.grantee_type = 'provider'
                                        THEN (SELECT pr.display_name FROM public.profiles pr
                                              WHERE pr.id = c.grantee_user_id)
                                      WHEN c.grantee_type = 'facility'
                                        THEN (SELECT f.name FROM public.facilities f
                                              WHERE f.id = c.grantee_facility_id)
                                      ELSE NULL
                                    END,
             -- Matrix D93: a patient cannot judge a request from a bare name. The clinician's
             -- role and facility (staff facts, not PHI) say who is asking.
             'grantee_detail',      CASE
                                      WHEN c.grantee_type = 'provider'
                                        THEN (SELECT string_agg(DISTINCT initcap(replace(fm.role, '_', ' ')) || ' at ' || f.name, '; ')
                                              FROM public.facility_memberships fm
                                              JOIN public.facilities f ON f.id = fm.facility_id AND f.status = 'active'
                                              WHERE fm.user_id = c.grantee_user_id
                                                AND fm.valid_from <= now()
                                                AND (fm.valid_until IS NULL OR fm.valid_until > now()))
                                      ELSE NULL
                                    END,
             'scope',               c.scope,
             'category',            c.category,
             'status',              c.status,
             'expires_at',          c.expires_at,
             'is_provider_request', (c.status = 'proposed'),
             'created_at',          c.created_at
           )
           ORDER BY c.created_at DESC
         ), '[]'::jsonb)
  INTO v_out
  FROM public.consents c
  WHERE EXISTS (
    SELECT 1 FROM public.patients p
    WHERE p.id = c.patient_id AND p.user_id = v_uid
  );

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_my_consents_unbudgeted() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_list_my_consents()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  -- 300/h: the patient's own consent list.
  PERFORM authz.rate_limit('patient_self_read', 300, 3600);
  RETURN public.api_list_my_consents_unbudgeted();
END;
$$;
REVOKE ALL ON FUNCTION public.api_list_my_consents() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_my_consents() TO authenticated;
