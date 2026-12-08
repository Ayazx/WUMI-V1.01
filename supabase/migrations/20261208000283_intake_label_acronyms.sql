-- Matrix sim D42: intake_label() title-cased every key, so clinicians and patients read
-- "Covid 19", "Bcg", "Hpv". Keep the same generic rule and name the acronyms correctly.
CREATE OR REPLACE FUNCTION authz.intake_label(p_key text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE p_key
    WHEN 'covid_19' THEN 'COVID-19'
    WHEN 'bcg' THEN 'BCG (TB vaccine)'
    WHEN 'hpv' THEN 'HPV'
    WHEN 'iud' THEN 'Coil (IUD)'
    ELSE initcap(replace(p_key, '_', ' '))
  END;
$$;
REVOKE ALL ON FUNCTION authz.intake_label(text) FROM PUBLIC, anon, authenticated;

-- Rows already saved with the old label.
UPDATE public.patient_immunizations SET vaccine_name = 'COVID-19' WHERE intake_item_key IS NOT NULL AND vaccine_name = 'Covid 19';
UPDATE public.patient_immunizations SET vaccine_name = 'BCG (TB vaccine)' WHERE intake_item_key IS NOT NULL AND vaccine_name = 'Bcg';
UPDATE public.patient_immunizations SET vaccine_name = 'HPV' WHERE intake_item_key IS NOT NULL AND vaccine_name = 'Hpv';
