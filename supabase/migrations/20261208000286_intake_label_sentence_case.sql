-- Matrix D64: clinicians saw raw keys in title case ("Lmp: 2026-11-25", "Tobacco Smoked: never",
-- "Twice Daily"). Labels are now sentence case, with clinical names for the keys that do not read
-- well from their key.
CREATE OR REPLACE FUNCTION authz.intake_label(p_key text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT CASE p_key
    WHEN 'covid_19' THEN 'COVID-19'
    WHEN 'bcg' THEN 'BCG (TB vaccine)'
    WHEN 'hpv' THEN 'HPV'
    WHEN 'iud' THEN 'Coil (IUD)'
    WHEN 'lmp' THEN 'Last menstrual period'
    WHEN 'gravida' THEN 'Pregnancies (gravida)'
    WHEN 'para' THEN 'Births (para)'
    WHEN 'tobacco_smoked' THEN 'Smoking'
    WHEN 'diet_pattern' THEN 'Diet'
    WHEN 'pregnancy_status' THEN 'Pregnancy'
    ELSE upper(left(replace(p_key, '_', ' '), 1)) || substr(replace(p_key, '_', ' '), 2)
  END;
$function$;
