-- A referral the sending clinician cancels themselves has no receiving-team response to review:
-- flag it so the worklist stops asking the sender to review their own withdrawal.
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
      'withdrawn_by_sender', withdrawn,
      'can_review_response', can_write AND NOT withdrawn AND r.value->>'from_facility_id' = p_facility_id::text,
      'response_reviewed_at', review.reviewed_at,
      'review_disposition', CASE WHEN can_write AND r.value->>'from_facility_id' = p_facility_id::text
        THEN authz.decrypt_phi_bound(review.disposition_cipher, 'referral_response_reviews:' || review.referral_id::text) END
    ) ORDER BY r.ordinality), '[]'::jsonb)
    FROM jsonb_array_elements(payload) WITH ORDINALITY r(value, ordinality)
    LEFT JOIN public.clinical_referrals cr ON cr.id = (r.value->>'id')::uuid
    LEFT JOIN authz.referral_response_reviews review ON review.referral_id = (r.value->>'id')::uuid
    CROSS JOIN LATERAL (SELECT COALESCE(cr.status = 'cancelled' AND cr.responded_by = cr.referring_user_id, false) AS withdrawn) w
  );
END;
$$;
