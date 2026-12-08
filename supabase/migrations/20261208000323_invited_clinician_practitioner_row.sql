-- A doctor or nurse who joins a facility by invite had no public.practitioners row until they
-- happened to open their worklist (api_get_my_provider_badge creates it lazily). Until then the
-- facility's admin saw "No active clinician found" on /schedule/availability and could not
-- publish the new doctor's booking hours. Create the row when the clinical membership starts.

CREATE OR REPLACE FUNCTION authz.ensure_clinician_practitioner_row()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NEW.role IN ('doctor', 'nurse') AND NEW.facility_id IS NOT NULL THEN
    INSERT INTO public.practitioners (user_id) VALUES (NEW.user_id)
    ON CONFLICT (user_id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.ensure_clinician_practitioner_row() FROM PUBLIC, anon, authenticated;

-- Deferred to commit: a caller that creates the practitioner row itself in the same transaction
-- (solo practice provisioning, fixtures with fixed ids) keeps its own row; this only fills a gap.
CREATE CONSTRAINT TRIGGER facility_memberships_clinician_practitioner
AFTER INSERT OR UPDATE OF role ON public.facility_memberships
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION authz.ensure_clinician_practitioner_row();

-- Backfill clinicians who already joined.
INSERT INTO public.practitioners (user_id)
SELECT DISTINCT fm.user_id FROM public.facility_memberships fm
 WHERE fm.role IN ('doctor', 'nurse') AND fm.facility_id IS NOT NULL
   AND (fm.valid_until IS NULL OR fm.valid_until > now())
ON CONFLICT (user_id) DO NOTHING;
