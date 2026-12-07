-- api_lab_get_menu: say whether this facility is a diagnostic lab. Only facilities of type
-- 'lab' can publish a test menu or take online bookings (api_upsert_lab_offering and the
-- public lab directory both require it), so the menu page can explain that at a clinic's
-- in-house lab instead of offering a form that always fails with invalid_offering_field.
CREATE OR REPLACE FUNCTION public.api_lab_get_menu(p_facility_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.booking.manage');
  PERFORM authz.rate_limit('lab_menu_read', 600, 3600);
  RETURN jsonb_build_object(
    'is_lab', EXISTS (SELECT 1 FROM public.facilities f WHERE f.id = p_facility_id AND f.type = 'lab'),
    'can_manage', authz.has_permission('lab.menu.manage', p_facility_id),
    'listed', EXISTS (SELECT 1 FROM authz.lab_listed_offerings() o WHERE o.facility_id = p_facility_id),
    'slug', (SELECT authz.lab_public_slug(f.name, f.id) FROM public.facilities f WHERE f.id = p_facility_id),
    'organization_verified', EXISTS (SELECT 1 FROM public.facilities f JOIN public.organizations g ON g.id = f.organization_id
                                     WHERE f.id = p_facility_id AND g.verification_status = 'verified'),
    'self_order_switch_on', authz.feature_enabled('lab_self_order'),
    'patient_booking_switch_on', authz.feature_enabled('lab_patient_booking'),
    'offerings', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'offering_id', o.id, 'loinc_code', o.loinc_code, 'code_display', c.display, 'name', o.patient_name,
        'specimen', o.specimen, 'preparation', o.preparation, 'turnaround_hours', o.turnaround_hours,
        'price_minor', o.price_minor, 'currency', o.currency, 'home_collection_available', o.home_collection_available,
        'requires_order', o.requires_order, 'self_order_enabled', o.self_order_enabled,
        'publish_status', o.publish_status, 'version', o.version,
        'listed', EXISTS (SELECT 1 FROM authz.lab_listed_offerings() l WHERE l.id = o.id)) ORDER BY o.patient_name)
      FROM public.lab_test_offerings o JOIN public.codes c ON c.system = o.loinc_system AND c.code = o.loinc_code
      WHERE o.facility_id = p_facility_id), '[]'::jsonb),
    'approved_tests', COALESCE((
      SELECT jsonb_agg(DISTINCT jsonb_build_object('loinc_code', p.loinc_code, 'display', c.display))
      FROM authz.lab_analyzer_policies p JOIN public.codes c ON c.system = p.loinc_system AND c.code = p.loinc_code
      WHERE p.facility_id = p_facility_id AND p.approved_at IS NOT NULL AND p.retired_at IS NULL), '[]'::jsonb),
    'home_collection_areas', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('city', a.city, 'areas', to_jsonb(a.areas), 'fee_minor', a.fee_minor,
                                          'currency', a.currency, 'hours', a.hours) ORDER BY a.city)
      FROM public.lab_home_collection_areas a WHERE a.facility_id = p_facility_id), '[]'::jsonb));
END;
$function$;

