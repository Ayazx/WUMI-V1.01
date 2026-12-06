-- Migration 0260: Specialty Clinical Autocompletion Engine & Local Vocabulary Packs
-- Requirements: A06 (medical completion with qualifier preservation), CL09 (consult advice & care plan)
-- Safety invariants:
--   1. Facility-specific overrides require explicit approval (approved_by + approved_at) to be active.
--   2. Prefix length < 2 returns zero suggestions (never auto-inserts unreviewed text).
--   3. Rate-limited, SECURITY DEFINER, 0-leak facility authority check.

CREATE TABLE IF NOT EXISTS authz.clinical_vocabulary_entries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid REFERENCES public.facilities(id) ON DELETE CASCADE,
  specialty text NOT NULL CHECK (specialty IN (
    'general_practice', 'pediatrics', 'dental', 'obgyn', 'internal_medicine'
  )),
  field_key text NOT NULL CHECK (field_key IN (
    'chiefComplaint', 'examFindings', 'advice', 'returnPrecautions', 'followUp'
  )),
  phrase text NOT NULL CHECK (char_length(btrim(phrase)) BETWEEN 2 AND 240),
  code_system text CHECK (code_system IS NULL OR char_length(btrim(code_system)) BETWEEN 2 AND 32),
  code_value text CHECK (code_value IS NULL OR char_length(btrim(code_value)) BETWEEN 1 AND 64),
  vocabulary_version text NOT NULL DEFAULT '2026.12' CHECK (char_length(btrim(vocabulary_version)) BETWEEN 1 AND 32),
  approved_by uuid REFERENCES auth.users(id),
  approved_at timestamptz,
  active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (facility_id IS NULL OR active = false OR (approved_by IS NOT NULL AND approved_at IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS idx_clinical_vocabulary_lookup
  ON authz.clinical_vocabulary_entries (specialty, field_key, lower(phrase))
  WHERE active = true;

CREATE UNIQUE INDEX IF NOT EXISTS idx_clinical_vocabulary_unique_phrase
  ON authz.clinical_vocabulary_entries (
    COALESCE(facility_id, '00000000-0000-0000-0000-000000000000'::uuid),
    specialty,
    field_key,
    lower(phrase)
  );

ALTER TABLE authz.clinical_vocabulary_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.clinical_vocabulary_entries FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.clinical_vocabulary_entries FROM PUBLIC, anon, authenticated;

CREATE TRIGGER clinical_vocabulary_entries_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.clinical_vocabulary_entries
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- Curated global baseline pack (48 high-frequency phrases across 5 specialties)
INSERT INTO authz.clinical_vocabulary_entries (
  facility_id, specialty, field_key, phrase, code_system, code_value, vocabulary_version, active
) VALUES
  -- General Practice
  (NULL, 'general_practice', 'chiefComplaint', 'Fever with body aches for 3 days', 'SNOMED-CT', '386661006', '2026.12', true),
  (NULL, 'general_practice', 'chiefComplaint', 'Acute upper respiratory tract symptoms with cough', 'ICD-10', 'J06.9', '2026.12', true),
  (NULL, 'general_practice', 'chiefComplaint', 'Suspected dengue fever with retro-orbital pain', 'ICD-10', 'A97.0', '2026.12', true),
  (NULL, 'general_practice', 'chiefComplaint', 'Persistent fever with abdominal discomfort (suspected enteric fever)', 'ICD-10', 'A01.0', '2026.12', true),
  (NULL, 'general_practice', 'chiefComplaint', 'Routine hypertension and blood pressure follow-up', 'ICD-10', 'I10', '2026.12', true),
  (NULL, 'general_practice', 'chiefComplaint', 'Type 2 diabetes glycemic control review', 'ICD-10', 'E11.9', '2026.12', true),
  (NULL, 'general_practice', 'examFindings', 'Chest clear to auscultation bilaterally, no wheeze or crepitations', 'WUMI-LOCAL', 'GP-EX-01', '2026.12', true),
  (NULL, 'general_practice', 'examFindings', 'Oropharynx mildly erythematous without tonsillar exudates', 'WUMI-LOCAL', 'GP-EX-02', '2026.12', true),
  (NULL, 'general_practice', 'examFindings', 'Abdomen soft, non-tender, no organomegaly or guarding', 'WUMI-LOCAL', 'GP-EX-03', '2026.12', true),
  (NULL, 'general_practice', 'examFindings', 'Tourniquet test negative, no petechiae or mucosal bleeding', 'WUMI-LOCAL', 'GP-EX-04', '2026.12', true),
  (NULL, 'general_practice', 'advice', 'Maintain oral hydration with ORS and clear fluids; avoid NSAIDs/aspirin until dengue excluded', 'WUMI-LOCAL', 'GP-ADV-01', '2026.12', true),
  (NULL, 'general_practice', 'advice', 'Complete full prescribed antibiotic course and review blood culture/CBC results', 'WUMI-LOCAL', 'GP-ADV-02', '2026.12', true),
  (NULL, 'general_practice', 'advice', 'Home blood pressure log morning and evening; low-sodium diet counseling', 'WUMI-LOCAL', 'GP-ADV-03', '2026.12', true),
  (NULL, 'general_practice', 'returnPrecautions', 'Return immediately for persistent vomiting, severe abdominal pain, mucosal bleeding, or lethargy', 'WUMI-LOCAL', 'GP-RP-01', '2026.12', true),
  (NULL, 'general_practice', 'returnPrecautions', 'Seek urgent ED care for chest pain, shortness of breath, high unremitting fever, or confusion', 'WUMI-LOCAL', 'GP-RP-02', '2026.12', true),
  (NULL, 'general_practice', 'followUp', 'Review in 48 hours with repeat CBC and platelet count', 'WUMI-LOCAL', 'GP-FU-01', '2026.12', true),
  (NULL, 'general_practice', 'followUp', 'Follow up in 4 weeks with HbA1c and home BP log', 'WUMI-LOCAL', 'GP-FU-02', '2026.12', true),

  -- Pediatrics
  (NULL, 'pediatrics', 'chiefComplaint', 'Acute watery diarrhea with mild dehydration', 'ICD-10', 'A09', '2026.12', true),
  (NULL, 'pediatrics', 'chiefComplaint', 'Cough and rapid breathing in child', 'SNOMED-CT', '49727002', '2026.12', true),
  (NULL, 'pediatrics', 'chiefComplaint', 'Fever with rash and reduced oral intake', 'SNOMED-CT', '386661006', '2026.12', true),
  (NULL, 'pediatrics', 'examFindings', 'Child alert, active, capillary refill < 2 seconds, moist mucous membranes', 'WUMI-LOCAL', 'PED-EX-01', '2026.12', true),
  (NULL, 'pediatrics', 'examFindings', 'No lower chest wall indrawing, no stridor at rest, SpO2 >= 95% on room air', 'WUMI-LOCAL', 'PED-EX-02', '2026.12', true),
  (NULL, 'pediatrics', 'examFindings', 'Tympanic membranes pearly grey bilaterally with intact light reflex', 'WUMI-LOCAL', 'PED-EX-03', '2026.12', true),
  (NULL, 'pediatrics', 'advice', 'Give weight-based low-osmolarity ORS after each loose stool and continue breastfeeding/feeding', 'WUMI-LOCAL', 'PED-ADV-01', '2026.12', true),
  (NULL, 'pediatrics', 'advice', 'Weight-based paracetamol dosing explained to caregiver; avoid honey under 1 year', 'WUMI-LOCAL', 'PED-ADV-02', '2026.12', true),
  (NULL, 'pediatrics', 'returnPrecautions', 'Return urgently if unable to drink, sunken eyes, no wet diaper > 6 hours, fast breathing, or seizures', 'WUMI-LOCAL', 'PED-RP-01', '2026.12', true),
  (NULL, 'pediatrics', 'followUp', 'Reassess hydration and weight in 24–48 hours or sooner if worsening', 'WUMI-LOCAL', 'PED-FU-01', '2026.12', true),

  -- Dental
  (NULL, 'dental', 'chiefComplaint', 'Localized toothache aggravated by cold and sweet stimuli', 'ICD-10', 'K02.9', '2026.12', true),
  (NULL, 'dental', 'chiefComplaint', 'Gingival swelling and tenderness around posterior molar', 'ICD-10', 'K05.2', '2026.12', true),
  (NULL, 'dental', 'chiefComplaint', 'Post-extraction follow-up and socket healing check', 'WUMI-LOCAL', 'DEN-CC-01', '2026.12', true),
  (NULL, 'dental', 'examFindings', 'Deep occlusal carious lesion without periapical sinus tract; percussion negative', 'WUMI-LOCAL', 'DEN-EX-01', '2026.12', true),
  (NULL, 'dental', 'examFindings', 'Extraction socket clean with intact clot, no dry socket or purulent discharge', 'WUMI-LOCAL', 'DEN-EX-02', '2026.12', true),
  (NULL, 'dental', 'advice', 'Bite gently on sterile gauze for 30 minutes; soft cool diet for 24 hours; avoid straws and smoking', 'WUMI-LOCAL', 'DEN-ADV-01', '2026.12', true),
  (NULL, 'dental', 'advice', 'Warm saline rinses starting 24 hours post-extraction and gentle brushing away from surgical site', 'WUMI-LOCAL', 'DEN-ADV-02', '2026.12', true),
  (NULL, 'dental', 'returnPrecautions', 'Return promptly for uncontrolled bleeding, worsening facial swelling, trismus, fever, or throbbing pain after day 2', 'WUMI-LOCAL', 'DEN-RP-01', '2026.12', true),
  (NULL, 'dental', 'followUp', 'Return in 7 days for suture removal / staged restorative fitting', 'WUMI-LOCAL', 'DEN-FU-01', '2026.12', true),

  -- OB/GYN
  (NULL, 'obgyn', 'chiefComplaint', 'Routine antenatal checkup and fetal movement review', 'ICD-10', 'Z34.9', '2026.12', true),
  (NULL, 'obgyn', 'chiefComplaint', 'Iron-deficiency anemia review in pregnancy', 'ICD-10', 'O99.0', '2026.12', true),
  (NULL, 'obgyn', 'examFindings', 'Fundal height consistent with gestational age; fetal heart rate regular', 'WUMI-LOCAL', 'OB-EX-01', '2026.12', true),
  (NULL, 'obgyn', 'examFindings', 'Normotensive, no pedal edema, urine dipstick negative for protein', 'WUMI-LOCAL', 'OB-EX-02', '2026.12', true),
  (NULL, 'obgyn', 'advice', 'Continue daily prenatal iron/folic acid and calcium separated by 2 hours; monitor daily fetal kicks', 'WUMI-LOCAL', 'OB-ADV-01', '2026.12', true),
  (NULL, 'obgyn', 'returnPrecautions', 'Go to labor triage immediately for vaginal bleeding, fluid leak, reduced fetal movements, severe headache, or visual changes', 'WUMI-LOCAL', 'OB-RP-01', '2026.12', true),
  (NULL, 'obgyn', 'followUp', 'Antenatal review in 2 weeks with CBC and BP check', 'WUMI-LOCAL', 'OB-FU-01', '2026.12', true),

  -- Internal Medicine
  (NULL, 'internal_medicine', 'chiefComplaint', 'Exertional dyspnea and bilateral ankle edema review', 'ICD-10', 'I50.9', '2026.12', true),
  (NULL, 'internal_medicine', 'chiefComplaint', 'Chronic kidney disease stage 3 renal panel and medication review', 'ICD-10', 'N18.3', '2026.12', true),
  (NULL, 'internal_medicine', 'examFindings', 'JVP not elevated, bibasilar air entry equal, trace bilateral pitting pedal edema', 'WUMI-LOCAL', 'IM-EX-01', '2026.12', true),
  (NULL, 'internal_medicine', 'advice', 'Daily morning weight log, fluid/sodium restriction counseling, and sick-day medication rules', 'WUMI-LOCAL', 'IM-ADV-01', '2026.12', true),
  (NULL, 'internal_medicine', 'returnPrecautions', 'Seek urgent evaluation for weight gain > 2 kg in 48 hours, orthopnea, chest pain, or syncope', 'WUMI-LOCAL', 'IM-RP-01', '2026.12', true),
  (NULL, 'internal_medicine', 'followUp', 'Review in 2 weeks with serum creatinine, electrolytes, and weight chart', 'WUMI-LOCAL', 'IM-FU-01', '2026.12', true)
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION public.api_search_clinical_vocabulary(
  p_facility_id uuid,
  p_specialty text,
  p_field_key text,
  p_prefix text
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_prefix text := lower(btrim(COALESCE(p_prefix, '')));
  v_items jsonb := '[]'::jsonb;
BEGIN
  IF v_uid IS NULL OR authz.is_active(v_uid) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_facility_id IS NOT NULL AND authz.has_facility_access(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  IF p_specialty NOT IN ('general_practice', 'pediatrics', 'dental', 'obgyn', 'internal_medicine')
     OR p_field_key NOT IN ('chiefComplaint', 'examFindings', 'advice', 'returnPrecautions', 'followUp') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  -- Clinical safety rule: never suggest on < 2 characters.
  IF char_length(v_prefix) < 2 THEN
    RETURN jsonb_build_object('ok', true, 'items', '[]'::jsonb);
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', m.id,
    'specialty', m.specialty,
    'field_key', m.field_key,
    'phrase', m.phrase,
    'code_system', m.code_system,
    'code_value', m.code_value,
    'vocabulary_version', m.vocabulary_version,
    'facility_override', (m.facility_id IS NOT NULL)
  )), '[]'::jsonb)
  INTO v_items
  FROM (
    SELECT e.*
    FROM authz.clinical_vocabulary_entries e
    WHERE e.active = true
      AND e.specialty = p_specialty
      AND e.field_key = p_field_key
      AND (e.facility_id IS NULL OR e.facility_id = p_facility_id)
      AND lower(e.phrase) LIKE '%' || v_prefix || '%'
    ORDER BY
      (lower(e.phrase) LIKE v_prefix || '%') DESC,
      (e.facility_id IS NOT NULL) DESC,
      e.phrase ASC
    LIMIT 12
  ) m;

  RETURN jsonb_build_object('ok', true, 'items', v_items);
END;
$$;

REVOKE ALL ON FUNCTION public.api_search_clinical_vocabulary(uuid, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_search_clinical_vocabulary(uuid, text, text, text) TO authenticated;
