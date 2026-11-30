-- P-02a / H-04 — lab observation unit safety at the DATABASE boundary.
--
-- Rejects:
--   1. A quantity observation with a numeric range but NO unit (NULL / blank) -> 'invalid_unit'.
--   2. A quantity observation with a non-blank reference_range_unit whose value_unit does not
--      match (case/whitespace-normalized) -> 'unit_mismatch'.
--
-- Additive, local-dev tested; no existing table/column is altered. Transaction-safe:
-- the RPC's insert/update fails before any observation row is written.
CREATE OR REPLACE FUNCTION public.reject_invalid_lab_unit() RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.value_type = 'quantity'
     AND (NEW.reference_range_low IS NOT NULL OR NEW.reference_range_high IS NOT NULL)
     AND (NEW.value_unit IS NULL OR btrim(NEW.value_unit) = '')
  THEN
    RAISE EXCEPTION 'invalid_unit'
      USING ERRCODE = 'P0001',
            DETAIL = 'a quantity observation with a numeric range requires a non-blank unit';
  END IF;

  IF NEW.value_type = 'quantity'
     AND NEW.reference_range_unit IS NOT NULL
     AND btrim(NEW.reference_range_unit) <> ''
     AND lower(btrim(NEW.value_unit)) IS DISTINCT FROM lower(btrim(NEW.reference_range_unit))
  THEN
    RAISE EXCEPTION 'unit_mismatch'
      USING ERRCODE = 'P0001',
            DETAIL = 'quantity observation value_unit does not match reference_range_unit';
  END IF;

  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS observations_reject_invalid_unit ON public.observations;
CREATE TRIGGER observations_reject_invalid_unit
  BEFORE INSERT OR UPDATE OF value_type, value_unit, reference_range_low, reference_range_high, reference_range_unit
  ON public.observations
  FOR EACH ROW EXECUTE FUNCTION public.reject_invalid_lab_unit();

COMMENT ON FUNCTION public.reject_invalid_lab_unit() IS
  'P-02a / H-04: reject unitless quantity observations with numeric ranges (invalid_unit) and mismatched value_unit vs reference_range_unit (unit_mismatch).';
