-- A terminal receiving-service response and the sending clinician's review
-- are distinct events. Preserve the existing referral transitions for older clients.
CREATE TABLE authz.referral_response_reviews (
  referral_id uuid PRIMARY KEY REFERENCES public.clinical_referrals(id),
  response_at timestamptz NOT NULL,
  reviewed_at timestamptz NOT NULL DEFAULT now(),
  reviewed_by uuid NOT NULL REFERENCES auth.users(id),
  disposition_cipher bytea NOT NULL
);
ALTER TABLE authz.referral_response_reviews ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.referral_response_reviews FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.api_review_referral_response(
  p_facility_id uuid, p_referral_id uuid, p_response_at timestamptz, p_disposition text
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor uuid := (SELECT auth.uid());
  item public.clinical_referrals;
  finished authz.referral_response_reviews;
BEGIN
  IF actor IS NULL OR p_facility_id IS NULL OR NOT COALESCE(authz.is_active(actor), false)
     OR NOT COALESCE(authz.has_permission('encounter.write', p_facility_id), false) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 240, 60);
  SELECT * INTO item FROM public.clinical_referrals
  WHERE id = p_referral_id AND from_facility_id = p_facility_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF item.status NOT IN ('completed', 'declined', 'cancelled')
     OR item.responded_at IS NULL OR item.responded_at IS DISTINCT FROM p_response_at THEN
    RAISE EXCEPTION 'referral_response_changed' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO finished FROM authz.referral_response_reviews WHERE referral_id = item.id;
  IF FOUND THEN
    RETURN jsonb_build_object('reviewed', true, 'already_reviewed', true, 'reviewed_at', finished.reviewed_at);
  END IF;
  IF p_disposition IS NULL OR char_length(btrim(p_disposition)) NOT BETWEEN 10 AND 4000 THEN
    RAISE EXCEPTION 'action_required' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.referral_response_reviews(referral_id, response_at, reviewed_by, disposition_cipher)
  VALUES(item.id, item.responded_at, actor, authz.encrypt_phi_bound(btrim(p_disposition), 'referral_response_reviews:' || item.id::text))
  RETURNING * INTO finished;
  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
  VALUES(actor,authz.current_role_at(p_facility_id),'referral_response_reviews',item.id,'INSERT',
    jsonb_build_object('organization_id',p_facility_id,'response_at',item.responded_at));
  RETURN jsonb_build_object('reviewed', true, 'already_reviewed', false, 'reviewed_at', finished.reviewed_at);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_list_referral_review_worklist(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  payload jsonb;
  can_write boolean;
BEGIN
  PERFORM authz.rate_limit('referral_review_queue', 180, 3600);
  payload := public.api_list_facility_referrals(p_facility_id, 'all', NULL);
  can_write := COALESCE(authz.has_permission('encounter.write', p_facility_id), false);
  RETURN (
    SELECT COALESCE(jsonb_agg(r.value || jsonb_build_object(
      'can_review_response', can_write AND r.value->>'from_facility_id' = p_facility_id::text,
      'response_reviewed_at', review.reviewed_at,
      'review_disposition', CASE WHEN can_write AND r.value->>'from_facility_id' = p_facility_id::text
        THEN authz.decrypt_phi_bound(review.disposition_cipher, 'referral_response_reviews:' || review.referral_id::text) END
    ) ORDER BY r.ordinality), '[]'::jsonb)
    FROM jsonb_array_elements(payload) WITH ORDINALITY r(value, ordinality)
    LEFT JOIN authz.referral_response_reviews review ON review.referral_id = (r.value->>'id')::uuid
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_review_referral_response(uuid,uuid,timestamptz,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_list_referral_review_worklist(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_review_referral_response(uuid,uuid,timestamptz,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_list_referral_review_worklist(uuid) TO authenticated;
