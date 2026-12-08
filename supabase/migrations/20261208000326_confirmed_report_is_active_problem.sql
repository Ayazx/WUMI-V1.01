-- FB-D22 (Final Boss FB-04): a condition the patient reported without saying whether it is current
-- (clinical_status NULL) stays NULL on the clinician copy made when the doctor confirms or corrects it,
-- and the chart's "Active problems" lists only active / recurrence / relapse. Dr. Ayesha confirmed
-- PAT-HERO's asthma in the visit and the chart still said "No entries visible in this view".
-- A clinician confirming a reported condition in a visit is confirming a current problem, so the copy
-- starts as active unless the patient's report already carried a status (e.g. resolved).

CREATE OR REPLACE FUNCTION authz.confirmed_report_defaults_active()
RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $$
BEGIN
  IF NEW.derived_from_reported_id IS NOT NULL AND NEW.asserter = 'practitioner' AND NEW.clinical_status IS NULL THEN
    NEW.clinical_status := 'active';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS conditions_confirmed_report_active ON public.conditions;
CREATE TRIGGER conditions_confirmed_report_active
  BEFORE INSERT ON public.conditions
  FOR EACH ROW EXECUTE FUNCTION authz.confirmed_report_defaults_active();

UPDATE public.conditions
   SET clinical_status = 'active', updated_at = now()
 WHERE derived_from_reported_id IS NOT NULL AND asserter = 'practitioner' AND clinical_status IS NULL
   AND verification_status = 'confirmed';
