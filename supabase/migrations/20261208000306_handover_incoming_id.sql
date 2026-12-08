-- D121: a disputed handover's correction form lost the receiving nurse, so "Sign and send corrected
-- handover" was blocked by an empty required select. Return the incoming nurse's id so the form can
-- preselect it. Both parties already see that nurse in the facility's nurse list; no new exposure.
CREATE OR REPLACE FUNCTION public.api_list_shift_handovers(p_facility_id uuid,p_stay_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE stay authz.inpatient_stays;
BEGIN
  IF NOT authz.hospital_track_permission(p_facility_id,'inpatient.handover.sign')
    OR NOT authz.hospital_handover_nurse(p_facility_id,auth.uid()) THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('hospital_track_read',600,3600);
  stay := authz.hospital_stay_scope(p_facility_id,p_stay_id,'encounters');
  PERFORM authz.hospital_track_audit(p_facility_id,'inpatient_stays',stay.id,'READ','handover_queue');
  RETURN jsonb_build_object('closed',stay.discharged_at IS NOT NULL,'nurses',(
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',m.user_id,'name',p.display_name) ORDER BY p.display_name,m.user_id),'[]'::jsonb)
    FROM public.facility_memberships m LEFT JOIN public.profiles p ON p.id=m.user_id
    WHERE m.facility_id=p_facility_id AND m.role='nurse' AND m.user_id<>auth.uid()
      AND authz.hospital_handover_nurse(p_facility_id,m.user_id)),
    'handovers',(
      SELECT COALESCE(jsonb_agg(jsonb_build_object('id',h.id,'status',h.status,'signed_at',h.outgoing_signed_at,
        'acknowledged_at',h.incoming_acknowledged_at,'incoming',h.incoming_nurse_id=auth.uid(),'outgoing',h.outgoing_nurse_id=auth.uid(),
        'incoming_id',h.incoming_nurse_id,
        'incoming_name',(SELECT p.display_name FROM public.profiles p WHERE p.id=h.incoming_nurse_id),
        'outgoing_name',(SELECT p.display_name FROM public.profiles p WHERE p.id=h.outgoing_nurse_id),
        'superseded',EXISTS (SELECT 1 FROM authz.inpatient_shift_handovers successor WHERE successor.supersedes=h.id),
        'shift_label',authz.decrypt_phi_bound(h.shift_label,'shift_label:'||h.id),
        'sbar',authz.decrypt_phi_bound(h.sbar_cipher,'shift_sbar:'||h.id)::jsonb,
        'dispute',CASE WHEN h.dispute_cipher IS NOT NULL THEN authz.decrypt_phi_bound(h.dispute_cipher,'shift_dispute:'||h.id) END)
        ORDER BY (h.status='pending_ack' AND h.incoming_nurse_id=auth.uid()) DESC,h.outgoing_signed_at DESC),'[]'::jsonb)
      FROM authz.inpatient_shift_handovers h WHERE h.stay_id=stay.id AND auth.uid() IN (h.incoming_nurse_id,h.outgoing_nurse_id)));
END;
$$;
