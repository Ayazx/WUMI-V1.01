-- D117: ED triage accepted a heart rate of 500, a respiratory rate of 900 or a temperature
-- of 98.6 °C typed into the Celsius box. Bound each vital to the same fat-finger limits the
-- rooming form uses (upper limits), keeping 0 valid for a patient in arrest.
CREATE OR REPLACE FUNCTION authz.ed_validate_vitals(vitals jsonb)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF jsonb_typeof(vitals) IS DISTINCT FROM 'object' OR EXISTS (
    SELECT 1 FROM jsonb_each(vitals) v
    WHERE v.key NOT IN ('heart_rate_bpm','respiratory_rate_bpm','spo2_percent','systolic_mmhg',
      'diastolic_mmhg','temperature_c')
      OR jsonb_typeof(v.value) <> 'number'
      OR CASE WHEN jsonb_typeof(v.value) = 'number' THEN
        CASE v.key WHEN 'temperature_c' THEN v.value::numeric NOT BETWEEN 25 AND 45
          WHEN 'spo2_percent' THEN v.value::numeric NOT BETWEEN 0 AND 100
          WHEN 'heart_rate_bpm' THEN v.value::numeric NOT BETWEEN 0 AND 300
          WHEN 'respiratory_rate_bpm' THEN v.value::numeric NOT BETWEEN 0 AND 80
          WHEN 'systolic_mmhg' THEN v.value::numeric NOT BETWEEN 0 AND 300
          ELSE v.value::numeric NOT BETWEEN 0 AND 200 END
        ELSE false END
  ) THEN RAISE EXCEPTION 'invalid_vitals'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION authz.ed_validate_vitals(jsonb) FROM PUBLIC, anon, authenticated;
