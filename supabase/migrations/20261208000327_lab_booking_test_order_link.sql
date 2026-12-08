-- FB-D24 (Final Boss FB-04): after "Sample taken: accession" on a booking made without a doctor's
-- order, the lab page said "Continue on the lab order" but gave no way to open it: the per-test lab
-- orders made at booking were not in the list. Each accessioned test now carries its service_request_id.

CREATE OR REPLACE FUNCTION public.api_lab_list_bookings(p_facility_id uuid, p_status text DEFAULT NULL::text, p_cursor text DEFAULT NULL::text, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_limit integer := COALESCE(p_limit, 50);
  v_offset integer;
  v_items jsonb;
  v_count integer;
  v_rows uuid[];
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.booking.manage');
  PERFORM authz.rate_limit('lab_booking_read', 600, 3600);
  IF v_limit NOT BETWEEN 1 AND 100 OR (p_cursor IS NOT NULL AND p_cursor !~ '^[0-9]{1,5}$')
     OR (p_status IS NOT NULL AND p_status NOT IN ('requested', 'confirmed', 'collected', 'cancelled', 'no_show')) THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_offset := COALESCE(p_cursor::integer, 0);

  WITH page AS (
    SELECT b.* FROM public.lab_bookings b
    WHERE b.facility_id = p_facility_id AND (p_status IS NULL OR b.status = p_status)
    ORDER BY CASE WHEN b.status IN ('requested', 'confirmed') THEN 0 ELSE 1 END, b.slot_start, b.id
    OFFSET v_offset LIMIT v_limit + 1
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'booking_id', b.id, 'status', b.status, 'status_reason', b.status_reason, 'mode', b.mode,
      'slot_start', b.slot_start, 'created_at', b.created_at, 'self_ordered', b.self_ordered,
      'version', b.version, 'accessioned', b.accessioned_at IS NOT NULL, 'specimen_ids', to_jsonb(b.specimen_ids),
      'patient', jsonb_build_object('display_name', NULLIF(btrim(concat_ws(' ', p.given_name, p.family_name)), ''),
                                    'app_id', p.app_id, 'birth_year', extract(year FROM p.birth_date)::int),
      'tests', (SELECT jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', i->>'name', 'loinc_code', i->>'loinc_code', 'specimen', i->>'specimen',
                                     'service_request_id', CASE WHEN b.accessioned_at IS NOT NULL THEN i->>'service_request_id' END)))
                FROM jsonb_array_elements(b.offerings) i),
      'order', CASE WHEN b.service_request_id IS NOT NULL THEN jsonb_build_object('service_request_id', b.service_request_id,
                 'ordered_by', (SELECT NULLIF(btrim(concat_ws(' ', pr.given_name, pr.family_name)), '')
                                FROM public.service_requests sr JOIN public.practitioners pr ON pr.id = sr.requester_id
                                WHERE sr.id = b.service_request_id)) END,
      -- The home address is decrypted only for this lab, only while the visit is still ahead.
      'address', CASE WHEN b.mode = 'home_collection' AND b.status IN ('requested', 'confirmed')
                   THEN authz.decrypt_phi_bound(b.address_cipher, 'lab_booking_address:' || b.id)::jsonb END)
      ORDER BY CASE WHEN b.status IN ('requested', 'confirmed') THEN 0 ELSE 1 END, b.slot_start, b.id), '[]'::jsonb),
    count(*),
    array_agg(b.id) FILTER (WHERE b.mode = 'home_collection' AND b.status IN ('requested', 'confirmed'))
  INTO v_items, v_count, v_rows
  FROM page b JOIN public.patients p ON p.id = b.patient_id;

  IF v_rows IS NOT NULL THEN
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    SELECT (SELECT auth.uid()), authz.current_role_at(p_facility_id), 'lab_bookings', r, 'READ',
           jsonb_build_object('op', 'lab_booking_address_read')
    FROM unnest(v_rows) r;
  END IF;
  IF v_count > v_limit THEN
    v_items := v_items - v_limit;
  END IF;
  RETURN jsonb_build_object('items', v_items,
    'next_cursor', CASE WHEN v_count > v_limit THEN (v_offset + v_limit)::text END);
END;
$function$;
