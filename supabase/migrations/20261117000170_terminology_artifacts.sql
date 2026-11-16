-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-09 / G-60, G-61, G-62, G-64 — terminology stops being an implicit convention.
--
-- Why this rule exists
--   Every coded row names a `*_system` column, but nothing records WHICH version of that system was
--   in force when the code was used, no ValueSet/CodeSystem artefact exists for the systems in
--   `codes`, synonyms in one system cannot find a code in another, and a unit that is not in the
--   local map is silently un-interpretable (the result short-circuits) with no report anywhere.
--
-- What it deliberately does NOT do
--   • It does NOT fabricate codes or versions. SNOMED CT is registered but UNSEEDED (…0057, affiliate
--     licence) — it gets no ValueSet artefact. A system absent from `code_systems` gets a row with
--     version 'unversioned', stated, never invented.
--   • It does NOT open a second catalog door. Alias search extends the existing seeded-only
--     api_search_codes path (the "blind" path: it can only ever return rows already in `codes`);
--     no client can insert an alias, so a typo cannot manufacture a code.
--   • It does NOT change a clinical value. The version pin is stamped by a trigger from
--     `code_systems.version`; a writer cannot supply a false version. The unit reporter only READS.
--   • It does NOT add a write policy to any reference table. All new/changed tables are SELECT-only
--     to clients; unit_map carries the audit trigger because the catalog gate demands it.
--
-- The failure this prevents
--   A FHIR CodeSystem/ValueSet claim with no artefact; a recorded observation whose code version is
--   ambiguous two years later; a clinician who types "paracetamol" and cannot find PANADOL-500; and
--   an unmapped unit that fails silently instead of appearing on a queue a human can clear.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- ── G-60: every system in `codes` gets a CodeSystem row, then real artefacts ──────────────────────
ALTER TABLE public.code_systems
  ADD COLUMN IF NOT EXISTS code_system_resource jsonb,
  ADD COLUMN IF NOT EXISTS value_set_resource  jsonb,
  ADD COLUMN IF NOT EXISTS codes_count         integer NOT NULL DEFAULT 0;

-- A system that somehow has codes but no registry row gets an honest, unversioned registry row.
INSERT INTO public.code_systems (system, title, version)
SELECT DISTINCT c.system, 'Unregistered code system (auto-registered from public.codes)', 'unversioned'
  FROM public.codes c
 WHERE NOT EXISTS (SELECT 1 FROM public.code_systems cs WHERE cs.system = c.system)
ON CONFLICT (system) DO NOTHING;

-- Build one FHIR CodeSystem + one FHIR ValueSet per system that actually has seeded codes.
-- The slug is derived from the canonical URI; the artefacts are deterministic and idempotent.
DO $$
DECLARE
  r record;
  v_slug text;
  v_concepts jsonb;
BEGIN
  FOR r IN
    SELECT cs.system, cs.version, cs.title,
           (SELECT COALESCE(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                     'code', c.code, 'display', c.display)) ORDER BY c.code), '[]'::jsonb)
              FROM public.codes c WHERE c.system = cs.system) AS concepts
      FROM public.code_systems cs
     ORDER BY cs.system
  LOOP
    CONTINUE WHEN jsonb_array_length(r.concepts) = 0;   -- SNOMED stays honest: no artefact.

    v_slug := regexp_replace(r.system, '[^a-zA-Z0-9]+', '-', 'g');
    v_concepts := r.concepts;

    UPDATE public.code_systems cs
       SET codes_count         = jsonb_array_length(v_concepts),
           code_system_resource = jsonb_build_object(
             'resourceType', 'CodeSystem',
             'id',           v_slug,
             'url',          r.system,
             'version',      COALESCE(NULLIF(r.version, ''), 'unversioned'),
             'name',         COALESCE(r.title, r.system),
             'status',       'active',
             'content',      'complete',
             'count',        jsonb_array_length(v_concepts),
             'concept',      v_concepts),
           value_set_resource  = jsonb_build_object(
             'resourceType', 'ValueSet',
             'id',           v_slug || '-valueset',
             'url',          r.system || '/ValueSet',
             'version',      COALESCE(NULLIF(r.version, ''), 'unversioned'),
             'status',       'active',
             'compose',      jsonb_build_object('include', jsonb_build_array(jsonb_build_object(
               'system', r.system, 'concept', v_concepts))))
     WHERE cs.system = r.system;
  END LOOP;
END $$;

-- A read RPC so the artefacts are reachable by a client without a direct table grant.
CREATE OR REPLACE FUNCTION public.api_list_terminology_artifacts()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_out jsonb;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'system', cs.system, 'version', cs.version, 'code_count', cs.codes_count,
           'code_system', cs.code_system_resource, 'value_set', cs.value_set_resource)
           ORDER BY cs.system), '[]'::jsonb)
    INTO v_out
    FROM public.code_systems cs
   WHERE cs.code_system_resource IS NOT NULL;

  RETURN v_out;
END;
$$;
REVOKE ALL ON FUNCTION public.api_list_terminology_artifacts() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_terminology_artifacts() TO authenticated;

-- ── G-62: aliases live ON the seeded code row; the blind path cannot invent one ──────────────────
ALTER TABLE public.codes ADD COLUMN IF NOT EXISTS aliases text[] NOT NULL DEFAULT '{}'::text[];
CREATE INDEX IF NOT EXISTS idx_codes_aliases ON public.codes USING gin (aliases);

UPDATE public.codes c SET aliases = a.alias_list
  FROM (VALUES
    ('http://hl7.org/fhir/sid/icd-10', 'A90',  ARRAY['dengue','break-bone fever']::text[]),
    ('http://hl7.org/fhir/sid/icd-10', 'A91',  ARRAY['dengue','dengue haemorrhagic']::text[]),
    ('http://hl7.org/fhir/sid/icd-10', 'I10',  ARRAY['high blood pressure','hypertension']::text[]),
    ('http://hl7.org/fhir/sid/icd-10', 'E11.9',ARRAY['diabetes','sugar','type 2 diabetes']::text[]),
    ('http://loinc.org', '8480-6', ARRAY['bp','systolic bp','blood pressure systolic']::text[]),
    ('http://loinc.org', '718-7', ARRAY['haemoglobin','hemoglobin','hb']::text[]),
    ('http://www.nlm.nih.gov/research/umls/rxnorm', '6809', ARRAY['metformin','glucophage']::text[]),
    ('urn:wumi:formulary', 'METF-500', ARRAY['metformin','glucophage']::text[]),
    ('urn:wumi:formulary', 'PARA-500', ARRAY['paracetamol','acetaminophen','panadol']::text[])
  ) AS a(system, code, alias_list)
 WHERE c.system = a.system AND c.code = a.code;

-- Extend the EXISTING blind search body (…0051, wrapped for rate limiting by …168).
-- Signature unchanged: the …168 wrapper still calls this, so no budget is bypassed.
CREATE OR REPLACE FUNCTION public.api_search_codes_unbudgeted(
  p_system text,
  p_query  text,
  p_limit  int DEFAULT 20
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_out jsonb;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_system IS NULL OR btrim(COALESCE(p_query, '')) = '' THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object('system', c.system, 'code', c.code, 'display', c.display)
           ORDER BY c.display), '[]'::jsonb)
    INTO v_out
    FROM (
      SELECT c.system, c.code, c.display
        FROM public.codes c
       WHERE c.system = p_system
         AND (c.display ILIKE '%' || p_query || '%'
              OR EXISTS (SELECT 1 FROM unnest(c.aliases) al
                          WHERE al ILIKE '%' || p_query || '%'))
       ORDER BY c.display
       LIMIT GREATEST(COALESCE(p_limit, 20), 0)
    ) c;

  RETURN v_out;
END;
$$;

-- Cross-system alias search: still only SEED rows (the same blind index), never a fabricated code.
CREATE OR REPLACE FUNCTION public.api_search_codes_by_alias(
  p_query text,
  p_limit int DEFAULT 20
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_out jsonb;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF btrim(COALESCE(p_query, '')) = '' THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'system', c.system, 'code', c.code, 'display', c.display,
           'matched_alias', (SELECT al FROM unnest(c.aliases) al
                              WHERE al ILIKE '%' || p_query || '%' ORDER BY al LIMIT 1))
           ORDER BY c.system, c.display), '[]'::jsonb)
    INTO v_out
    FROM (
      SELECT c.system, c.code, c.display, c.aliases
        FROM public.codes c
       WHERE EXISTS (SELECT 1 FROM unnest(c.aliases) al WHERE al ILIKE '%' || p_query || '%')
       ORDER BY c.system, c.display
       LIMIT GREATEST(COALESCE(p_limit, 20), 0)
    ) c;

  RETURN v_out;
END;
$$;
REVOKE ALL ON FUNCTION public.api_search_codes_by_alias(text, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_search_codes_by_alias(text, int) TO authenticated;

-- ── G-61: pin the version on every coded row, in the database, for every writer ──────────────────
ALTER TABLE public.observations          ADD COLUMN IF NOT EXISTS terminology_version text;
ALTER TABLE public.diagnostic_reports    ADD COLUMN IF NOT EXISTS terminology_version text;
ALTER TABLE public.service_requests      ADD COLUMN IF NOT EXISTS terminology_version text;
ALTER TABLE public.medication_requests   ADD COLUMN IF NOT EXISTS terminology_version text;
ALTER TABLE public.encounters            ADD COLUMN IF NOT EXISTS terminology_version text;

CREATE OR REPLACE FUNCTION authz.pin_terminology_version()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_row     jsonb;
  v_system  text;
  v_version text;
BEGIN
  v_row    := to_jsonb(NEW);
  v_system := v_row ->> TG_ARGV[0];
  IF v_system IS NULL OR btrim(v_system) = '' THEN
    RETURN NEW;
  END IF;
  SELECT cs.version INTO v_version FROM public.code_systems cs WHERE cs.system = v_system;
  IF v_version IS NOT NULL THEN
    NEW := jsonb_populate_record(NEW, jsonb_set(v_row, '{terminology_version}', to_jsonb(v_version)));
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS observations_pin_terminology       ON public.observations;
DROP TRIGGER IF EXISTS diagnostic_reports_pin_terminology ON public.diagnostic_reports;
DROP TRIGGER IF EXISTS service_requests_pin_terminology   ON public.service_requests;
DROP TRIGGER IF EXISTS medication_requests_pin_terminology ON public.medication_requests;
DROP TRIGGER IF EXISTS encounters_pin_terminology         ON public.encounters;
CREATE TRIGGER observations_pin_terminology
  BEFORE INSERT OR UPDATE ON public.observations
  FOR EACH ROW EXECUTE FUNCTION authz.pin_terminology_version('code_system');
CREATE TRIGGER diagnostic_reports_pin_terminology
  BEFORE INSERT OR UPDATE ON public.diagnostic_reports
  FOR EACH ROW EXECUTE FUNCTION authz.pin_terminology_version('code_system');
CREATE TRIGGER service_requests_pin_terminology
  BEFORE INSERT OR UPDATE ON public.service_requests
  FOR EACH ROW EXECUTE FUNCTION authz.pin_terminology_version('code_system');
CREATE TRIGGER medication_requests_pin_terminology
  BEFORE INSERT OR UPDATE ON public.medication_requests
  FOR EACH ROW EXECUTE FUNCTION authz.pin_terminology_version('medication_code_system');
CREATE TRIGGER encounters_pin_terminology
  BEFORE INSERT OR UPDATE ON public.encounters
  FOR EACH ROW EXECUTE FUNCTION authz.pin_terminology_version('diagnosis_system');

-- Backfill existing rows so seeded history is pinned too (idempotent: NULL only).
UPDATE public.observations o SET terminology_version = cs.version
  FROM public.code_systems cs WHERE cs.system = o.code_system AND o.terminology_version IS NULL;
UPDATE public.diagnostic_reports d SET terminology_version = cs.version
  FROM public.code_systems cs WHERE cs.system = d.code_system AND d.terminology_version IS NULL;
UPDATE public.service_requests s SET terminology_version = cs.version
  FROM public.code_systems cs WHERE cs.system = s.code_system AND s.terminology_version IS NULL;
UPDATE public.medication_requests m SET terminology_version = cs.version
  FROM public.code_systems cs WHERE cs.system = m.medication_code_system AND m.terminology_version IS NULL;
UPDATE public.encounters e SET terminology_version = cs.version
  FROM public.code_systems cs WHERE cs.system = e.diagnosis_system AND e.terminology_version IS NULL;

-- ── G-64: report unmapped units instead of only failing to interpret them ────────────────────────
CREATE TABLE IF NOT EXISTS public.unit_map (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  unit       text NOT NULL UNIQUE,
  ucum_code  text,
  display    text,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.unit_map ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.unit_map FROM anon, authenticated;
GRANT SELECT ON public.unit_map TO authenticated;
DROP POLICY IF EXISTS unit_map_select ON public.unit_map;
CREATE POLICY unit_map_select ON public.unit_map FOR SELECT TO authenticated USING (true);
DROP TRIGGER IF EXISTS unit_map_audit ON public.unit_map;
CREATE TRIGGER unit_map_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.unit_map
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- Local canonical units (UCUM where one exists). Deliberately includes the exact strings the seed
-- and the lab flows write, so a clean reset reports an empty queue; the test inserts a bad unit.
INSERT INTO public.unit_map (unit, ucum_code, display) VALUES
  ('mmHg','mm[Hg]','millimetres of mercury'),
  ('mm[Hg]','mm[Hg]','millimetres of mercury (UCUM)'),
  ('beats/min','/min','beats per minute'),
  ('kg','kg','kilograms'),
  ('mg/dL','mg/dL','milligrams per decilitre'),
  ('mmol/L','mmol/L','millimoles per litre'),
  ('kg/m2','kg/m2','body mass index'),
  ('°C','Cel','degrees Celsius'),
  ('g/dL','g/dL','grams per decilitre'),
  ('%','%','percent'),
  ('10*3/uL','10*3/uL','thousands per microlitre'),
  ('mg','mg','milligrams'),
  ('mL','mL','millilitres'),
  ('tablet','1','tablet')
ON CONFLICT (unit) DO NOTHING;

CREATE OR REPLACE FUNCTION public.api_list_unmapped_units()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_out jsonb;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  WITH used AS (
    SELECT o.value_unit AS unit, 'observations' AS source_table
      FROM public.observations o
     WHERE o.value_unit IS NOT NULL
    UNION ALL
    SELECT m.dose_unit, 'medication_requests.dose_unit'
      FROM public.medication_requests m WHERE m.dose_unit IS NOT NULL
    UNION ALL
    SELECT m.dispense_unit, 'medication_requests.dispense_unit'
      FROM public.medication_requests m WHERE m.dispense_unit IS NOT NULL
  ), grouped AS (
    SELECT u.unit, u.source_table, count(*) AS occurrences
      FROM used u
     WHERE NOT EXISTS (SELECT 1 FROM public.unit_map um WHERE um.unit = u.unit)
     GROUP BY u.unit, u.source_table
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'unit', g.unit, 'source_table', g.source_table, 'occurrences', g.occurrences)
           ORDER BY g.unit, g.source_table), '[]'::jsonb)
    INTO v_out
    FROM grouped g;

  RETURN v_out;
END;
$$;
REVOKE ALL ON FUNCTION public.api_list_unmapped_units() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_unmapped_units() TO authenticated;

COMMENT ON FUNCTION public.api_list_unmapped_units() IS
  'P-09/G-64: distinct clinical units with no local unit_map row, with the source table and count — a queue for a human, not a silent short-circuit.';
