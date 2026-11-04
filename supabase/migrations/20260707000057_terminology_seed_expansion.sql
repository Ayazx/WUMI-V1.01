-- Migration 057 (Phase 4, Plan 04-01) — TERMINOLOGY SEED EXPANSION (D4-16 ICD-10,
-- D4-20 LOINC, D4-24 RxNorm + local formulary). Expands public.codes so the Phase-4
-- clinician pickers (diagnosis / lab-order / medication) resolve real, citable codes
-- and REJECT unseeded ones via the composite-code FK on every clinical table.
--
-- ── This is a CHECKED-IN GENERATED SQL ARTIFACT — never a live network call ──────────────────
-- The RxNorm rows below were produced by a ONE-OFF authoring-time generation step that queried
-- the free RxNav REST API (rxnav.nlm.nih.gov, no key) for each common-PK generic's INGREDIENT
-- RXCUI and verified its TTY, on 2026-07-07. The OUTPUT (literal INSERT rows) is committed here;
-- the migration performs NO network I/O (code review MEDIUM + consensus #5). A reviewer
-- re-verifies any RxNorm row without network trust by fetching
--   https://rxnav.nlm.nih.gov/REST/rxcui/<RXCUI>/properties.json
-- ICD-10 rows are WHO ICD-10 2019 (icd.who.int/browse10/2019); LOINC rows are Regenstrief LOINC
-- (loinc.org/<code>). Every code is real + citable — NO fabricated codes (ENGINEERING §2, RESEARCH
-- Pitfall 2, the SNOMED-unseeded precedent). The honest uncatalogued path stays the free-text
-- fallback (empty code + a note), already established by api_search_codes + "Other / not listed".
--
-- ── D4-24 DRUG-DB DATA GATE (RESEARCH §DATA/CREDENTIAL GATE) — honest v1 fallback TAKEN ───────
-- Verdict: RxNorm is the correct FREE authoritative *generic/ingredient* base (its ingredient/SCD
-- layer is country-agnostic); RxNorm's BRANDED layer is US-market-specific, so it does NOT carry
-- Pakistani brands (Panadol/Brufen/Augmentin/Risek/…). The authoritative PK-brand source is the
-- DRAP registered-products database (dra.gov.pk). At execute time the DRAP site was UNREACHABLE
-- from the build environment (the RESEARCH §Environment-Availability row — public search UI exists
-- but no confirmed bulk API and the host is geo/firewalled), so the plan's option (b) honest
-- fallback is TAKEN: seed RxNorm-generic + a curated GENERIC local formulary + free-text; seed NO
-- fabricated local BRANDS. A DEFERRED row for the authoritative DRAP-sourced PK-brand catalog is
-- recorded (the deferred-work registry DF-50 / referenced by 04-12). urn:wumi:formulary below therefore holds
-- REAL, universally-valid GENERIC products (generic name + standard strength + form — the …0028
-- PARA-500 shape), the curated "edit/add" layer D4-24 wants; a clinician prescribes a generic or
-- a seeded common product, or free-texts an uncommon brand. NEVER an invented DRAP brand/reg-no.
--
-- Depends on: migration 028 (public.code_systems / public.codes — the FK targets; registers the
-- LOINC/ICD-10/formulary systems this migration extends) and migration 050 (added 4 LOINC). No
-- crypto/authz dependency. Reference data (non-PHI): no RLS/grant/trigger changes — …0028 already
-- set the SELECT-only policy + GRANT on public.codes; this migration only INSERTs rows. Portable
-- standard SQL (D-02): idempotent (ON CONFLICT DO NOTHING); no secrets; applies on top of …0056.

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) Register the RxNorm code_system (…0028 registered LOINC/ICD-10/formulary/SNOMED; RxNorm is
--     NEW). The canonical FHIR CodeSystem URI for RxNorm. Idempotent.
-- ════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.code_systems (system, title, version) VALUES
  ('http://www.nlm.nih.gov/research/umls/rxnorm',
   'RxNorm (US NLM — generic/ingredient layer; country-agnostic. Brands US-specific; PK brands via urn:wumi:formulary + DRAP gate)',
   'RxNav REST 2026-07-07')
ON CONFLICT (system) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) ICD-10 diagnosis subset (D4-16). WHO ICD-10 2019, public-domain (icd.who.int/browse10/2019).
--     Common high-prevalence PK conditions (incl. the endemic burden: TB, dengue, typhoid, hep
--     B/C, malaria). WHO base codes (NOT the ICD-10-CM 5-7-char extensions). The 5 already in
--     …0028 (I10, E11.9, A09, J45.909, R50.9) are left untouched by ON CONFLICT.
-- ════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.codes (system, code, display) VALUES
  -- Infectious / endemic (high PK burden)
  ('http://hl7.org/fhir/sid/icd-10', 'A15.0', 'Tuberculosis of lung, confirmed by sputum microscopy with or without culture'),
  ('http://hl7.org/fhir/sid/icd-10', 'A15.9', 'Respiratory tuberculosis unspecified, confirmed bacteriologically and histologically'),
  ('http://hl7.org/fhir/sid/icd-10', 'A90',   'Dengue fever [classical dengue]'),
  ('http://hl7.org/fhir/sid/icd-10', 'A91',   'Dengue haemorrhagic fever'),
  ('http://hl7.org/fhir/sid/icd-10', 'A01.0', 'Typhoid fever'),
  ('http://hl7.org/fhir/sid/icd-10', 'B54',   'Unspecified malaria'),
  ('http://hl7.org/fhir/sid/icd-10', 'B18.1', 'Chronic viral hepatitis B without delta-agent'),
  ('http://hl7.org/fhir/sid/icd-10', 'B18.2', 'Chronic viral hepatitis C'),
  -- Respiratory
  ('http://hl7.org/fhir/sid/icd-10', 'J06.9', 'Acute upper respiratory infection, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'J18.9', 'Pneumonia, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'J20.9', 'Acute bronchitis, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'J44.9', 'Chronic obstructive pulmonary disease, unspecified'),
  -- GU / renal
  ('http://hl7.org/fhir/sid/icd-10', 'N39.0', 'Urinary tract infection, site not specified'),
  ('http://hl7.org/fhir/sid/icd-10', 'N18.9', 'Chronic kidney disease, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'N18.5', 'Chronic kidney disease, stage 5'),
  -- GI
  ('http://hl7.org/fhir/sid/icd-10', 'K21.9', 'Gastro-oesophageal reflux disease without oesophagitis'),
  ('http://hl7.org/fhir/sid/icd-10', 'K29.7', 'Gastritis, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'K30',   'Functional dyspepsia'),
  -- CVD
  ('http://hl7.org/fhir/sid/icd-10', 'I25.1', 'Atherosclerotic heart disease'),
  ('http://hl7.org/fhir/sid/icd-10', 'I20.9', 'Angina pectoris, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'I50.9', 'Heart failure, unspecified'),
  -- Endocrine / metabolic
  ('http://hl7.org/fhir/sid/icd-10', 'E11.2', 'Type 2 diabetes mellitus with renal complications'),
  ('http://hl7.org/fhir/sid/icd-10', 'E78.5', 'Hyperlipidaemia, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'E03.9', 'Hypothyroidism, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'E05.9', 'Thyrotoxicosis [hyperthyroidism], unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'E66.9', 'Obesity, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'E86',   'Volume depletion'),
  -- Haematology
  ('http://hl7.org/fhir/sid/icd-10', 'D50.9', 'Iron deficiency anaemia, unspecified'),
  -- Neuro / MSK / mental health
  ('http://hl7.org/fhir/sid/icd-10', 'M54.5', 'Low back pain'),
  ('http://hl7.org/fhir/sid/icd-10', 'G43.9', 'Migraine, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'R51',   'Headache'),
  ('http://hl7.org/fhir/sid/icd-10', 'F41.9', 'Anxiety disorder, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'F32.9', 'Depressive episode, unspecified'),
  -- Maternal / neonatal
  ('http://hl7.org/fhir/sid/icd-10', 'O80',   'Single spontaneous delivery'),
  ('http://hl7.org/fhir/sid/icd-10', 'O26.9', 'Pregnancy-related condition, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'Z34.9', 'Supervision of normal pregnancy, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'P07.3', 'Other preterm infants'),
  -- Derm
  ('http://hl7.org/fhir/sid/icd-10', 'L23.9', 'Allergic contact dermatitis, unspecified cause')
ON CONFLICT (system, code) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) LOINC lab subset (D4-20). Regenstrief LOINC (loinc.org/<code>), free/citable. Seeds BOTH
--     panel ORDER codes (what a clinician ORDERS — one order = one panel, D4-21) AND the key
--     COMPONENT codes (what a Phase-5 lab later reports). 58410-2 verified Order/Panel this
--     session. The 14 already seeded (…0028 + …0050) are left untouched by ON CONFLICT.
-- ════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.codes (system, code, display) VALUES
  -- Panels (Order-level — one service_request per panel; the lab expands to components in Phase 5)
  ('http://loinc.org', '58410-2', 'CBC panel - Blood by Automated count'),
  ('http://loinc.org', '57021-8', 'CBC W Auto Differential panel - Blood'),
  ('http://loinc.org', '24323-8', 'Comprehensive metabolic 2000 panel - Serum or Plasma'),
  ('http://loinc.org', '51990-0', 'Basic metabolic 2000 panel - Serum or Plasma'),
  ('http://loinc.org', '24331-1', 'Lipid 1996 panel - Serum or Plasma'),
  ('http://loinc.org', '57698-3', 'Lipid panel with direct LDL - Serum or Plasma'),
  ('http://loinc.org', '24325-3', 'Hepatic function 2000 panel - Serum or Plasma'),
  ('http://loinc.org', '24356-8', 'Urinalysis complete panel - Urine'),
  ('http://loinc.org', '24357-6', 'Urinalysis macro (dipstick) panel - Urine'),
  -- Components — chemistry / renal / hepatic / electrolytes
  ('http://loinc.org', '3094-0',  'Urea nitrogen [Mass/volume] in Serum or Plasma'),
  ('http://loinc.org', '3016-3',  'Thyrotropin [Units/volume] in Serum or Plasma'),
  ('http://loinc.org', '1975-2',  'Bilirubin.total [Mass/volume] in Serum or Plasma'),
  ('http://loinc.org', '1742-6',  'Alanine aminotransferase [Enzymatic activity/volume] in Serum or Plasma'),
  ('http://loinc.org', '1920-8',  'Aspartate aminotransferase [Enzymatic activity/volume] in Serum or Plasma'),
  ('http://loinc.org', '2951-2',  'Sodium [Moles/volume] in Serum or Plasma'),
  ('http://loinc.org', '2823-3',  'Potassium [Moles/volume] in Serum or Plasma'),
  -- Components — inflammatory markers / serology
  ('http://loinc.org', '30341-2', 'Erythrocyte sedimentation rate'),
  ('http://loinc.org', '1988-5',  'C reactive protein [Mass/volume] in Serum or Plasma'),
  ('http://loinc.org', '5195-3',  'Hepatitis B virus surface Ag [Presence] in Serum'),
  ('http://loinc.org', '16128-1', 'Hepatitis C virus Ab [Presence] in Serum'),
  -- Components — urinalysis
  ('http://loinc.org', '5811-5',  'Specific gravity of Urine'),
  -- Components — CBC
  ('http://loinc.org', '718-7',   'Hemoglobin [Mass/volume] in Blood'),
  ('http://loinc.org', '4544-3',  'Hematocrit [Volume Fraction] of Blood by Automated count'),
  ('http://loinc.org', '777-3',   'Platelets [#/volume] in Blood by Automated count'),
  ('http://loinc.org', '6690-2',  'Leukocytes [#/volume] in Blood by Automated count')
ON CONFLICT (system, code) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (4) RxNorm generic/ingredient subset (D4-24 authoritative base). Each RXCUI + name below was
--     resolved + TTY-verified via the free RxNav REST API on 2026-07-07 (a ONE-OFF authoring step,
--     NOT a call in this migration). TTY is INGREDIENT (IN) unless noted (PIN precise-ingredient /
--     MIN multi-ingredient). Re-verify any row: rxnav.nlm.nih.gov/REST/rxcui/<RXCUI>/properties.json.
--     Covers the common-PK drug classes (analgesics, antibiotics incl. endemic-infection agents,
--     antidiabetics, cardiovascular, PPIs/GI, respiratory, antihistamines, steroids, CNS,
--     antimalarials, haematinics). The generic layer is country-agnostic (RESEARCH assumption A3).
-- ════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.codes (system, code, display) VALUES
  -- Analgesics / antipyretics / NSAIDs
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '161',     'Acetaminophen (paracetamol)'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '5640',    'Ibuprofen'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '3355',    'Diclofenac'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '1191',    'Aspirin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '6693',    'Mefenamic acid'),          -- TTY=PIN
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '7258',    'Naproxen'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '10689',   'Tramadol'),
  -- Antibiotics / antimicrobials
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '723',     'Amoxicillin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '733',     'Ampicillin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '48203',   'Clavulanate'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '18631',   'Azithromycin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '21212',   'Clarithromycin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '2551',    'Ciprofloxacin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '82122',   'Levofloxacin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '2193',    'Ceftriaxone'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '25033',   'Cefixime'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '2194',    'Cefuroxime'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '2231',    'Cephalexin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '2239',    'Cephradine'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '6922',    'Metronidazole'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '3640',    'Doxycycline'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '10180',   'Sulfamethoxazole'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '10829',   'Trimethoprim'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '10831',   'Sulfamethoxazole / trimethoprim (co-trimoxazole)'), -- TTY=MIN
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '1596450', 'Gentamicin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '7454',    'Nitrofurantoin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '281',     'Acyclovir'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '4450',    'Fluconazole'),
  -- Antimalarials
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '18343',   'Artemether'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '18346',   'Artesunate'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '2393',    'Chloroquine'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '5521',    'Hydroxychloroquine'),
  -- Antidiabetics
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '6809',    'Metformin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '25789',   'Glimepiride'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '4816',    'Gliclazide'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '4815',    'Glyburide (glibenclamide)'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '33738',   'Pioglitazone'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '593411',  'Sitagliptin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '274783',  'Insulin glargine'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '253182',  'Insulin, regular, human'),
  -- Cardiovascular — CCB / ACEi / ARB
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '17767',   'Amlodipine'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '29046',   'Lisinopril'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '3827',    'Enalapril'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '35296',   'Ramipril'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '52175',   'Losartan'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '69749',   'Valsartan'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '73494',   'Telmisartan'),
  -- Cardiovascular — beta-blockers / diuretics
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '1202',    'Atenolol'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '19484',   'Bisoprolol'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '6918',    'Metoprolol'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '20352',   'Carvedilol'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '5487',    'Hydrochlorothiazide'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '4603',    'Furosemide'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '9997',    'Spironolactone'),
  -- Lipid-lowering / antiplatelet / anticoagulant
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '83367',   'Atorvastatin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '301542',  'Rosuvastatin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '36567',   'Simvastatin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '32968',   'Clopidogrel'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '11289',   'Warfarin'),
  -- GI — PPIs / H2 / prokinetics / antiemetics
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '7646',    'Omeprazole'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '283742',  'Esomeprazole'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '40790',   'Pantoprazole'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '114979',  'Rabeprazole'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '9143',    'Ranitidine'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '3626',    'Domperidone'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '26225',   'Ondansetron'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '6468',    'Loperamide'),
  -- Respiratory
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '435',     'Albuterol (salbutamol)'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '36117',   'Salmeterol'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '88249',   'Montelukast'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '19831',   'Budesonide'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '7213',    'Ipratropium'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '10438',   'Theophylline'),
  -- Antihistamines
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '20610',   'Cetirizine'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '28889',   'Loratadine'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '87636',   'Fexofenadine'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '2400',    'Chlorpheniramine'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '3498',    'Diphenhydramine'),
  -- Corticosteroids
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '8638',    'Prednisolone'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '3264',    'Dexamethasone'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '5492',    'Hydrocortisone'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '1514',    'Betamethasone'),
  -- Endocrine / CNS / haematinics / other
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '10582',   'Levothyroxine'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '3322',    'Diazepam'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '36437',   'Sertraline'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '4493',    'Fluoxetine'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '704',     'Amitriptyline'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '25480',   'Gabapentin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '187832',  'Pregabalin'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '4511',    'Folic acid'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '24947',   'Ferrous sulfate'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '1897',    'Calcium carbonate'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '2418',    'Cholecalciferol (vitamin D3)'),
  ('http://www.nlm.nih.gov/research/umls/rxnorm', '39954',   'Zinc sulfate')
ON CONFLICT (system, code) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (5) Local formulary GENERIC layer (D4-24, urn:wumi:formulary) — the curated "edit/add" layer on
--     top of RxNorm the founder specified. REAL, universally-valid GENERIC products (generic name +
--     standard strength + form — the …0028 PARA-500 shape). These are NOT DRAP-sourced brands: the
--     DRAP site was unreachable at execute time, so option (b) is taken and NO local brands are
--     invented (see the DATA GATE header). The authoritative PK-brand catalog is DEFERRED (DF-50).
--     The 5 already in …0028 (PARA-500/AMOX-250/METF-500/AMLO-5/OMEP-20) are left untouched.
-- ════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.codes (system, code, display) VALUES
  ('urn:wumi:formulary', 'PARA-650',   'Paracetamol 650mg tablet'),
  ('urn:wumi:formulary', 'IBUP-400',   'Ibuprofen 400mg tablet'),
  ('urn:wumi:formulary', 'DICLO-50',   'Diclofenac sodium 50mg tablet'),
  ('urn:wumi:formulary', 'ASP-75',     'Aspirin 75mg tablet'),
  ('urn:wumi:formulary', 'MEFA-500',   'Mefenamic acid 500mg tablet'),
  ('urn:wumi:formulary', 'COAMOX-625', 'Amoxicillin/clavulanate 625mg tablet'),
  ('urn:wumi:formulary', 'AZITH-500',  'Azithromycin 500mg tablet'),
  ('urn:wumi:formulary', 'CIPRO-500',  'Ciprofloxacin 500mg tablet'),
  ('urn:wumi:formulary', 'CEFIX-400',  'Cefixime 400mg capsule'),
  ('urn:wumi:formulary', 'CEPHRA-500', 'Cephradine 500mg capsule'),
  ('urn:wumi:formulary', 'METRO-400',  'Metronidazole 400mg tablet'),
  ('urn:wumi:formulary', 'COTRIM-960', 'Co-trimoxazole 960mg tablet'),
  ('urn:wumi:formulary', 'METF-850',   'Metformin 850mg tablet'),
  ('urn:wumi:formulary', 'GLIM-2',     'Glimepiride 2mg tablet'),
  ('urn:wumi:formulary', 'GLICL-80',   'Gliclazide 80mg tablet'),
  ('urn:wumi:formulary', 'AMLO-10',    'Amlodipine 10mg tablet'),
  ('urn:wumi:formulary', 'LOSA-50',    'Losartan 50mg tablet'),
  ('urn:wumi:formulary', 'ATEN-50',    'Atenolol 50mg tablet'),
  ('urn:wumi:formulary', 'BISO-5',     'Bisoprolol 5mg tablet'),
  ('urn:wumi:formulary', 'HCTZ-25',    'Hydrochlorothiazide 25mg tablet'),
  ('urn:wumi:formulary', 'FURO-40',    'Furosemide 40mg tablet'),
  ('urn:wumi:formulary', 'ATOR-20',    'Atorvastatin 20mg tablet'),
  ('urn:wumi:formulary', 'ROSU-10',    'Rosuvastatin 10mg tablet'),
  ('urn:wumi:formulary', 'ESOM-40',    'Esomeprazole 40mg capsule'),
  ('urn:wumi:formulary', 'PANT-40',    'Pantoprazole 40mg tablet'),
  ('urn:wumi:formulary', 'SALB-INH',   'Salbutamol 100mcg/actuation inhaler'),
  ('urn:wumi:formulary', 'MONT-10',    'Montelukast 10mg tablet'),
  ('urn:wumi:formulary', 'CETI-10',    'Cetirizine 10mg tablet'),
  ('urn:wumi:formulary', 'PRED-5',     'Prednisolone 5mg tablet'),
  ('urn:wumi:formulary', 'LEVO-100',   'Levothyroxine 100mcg tablet'),
  ('urn:wumi:formulary', 'FOLIC-5',    'Folic acid 5mg tablet'),
  ('urn:wumi:formulary', 'FESO-200',   'Ferrous sulfate 200mg tablet'),
  ('urn:wumi:formulary', 'ORS-STD',    'Oral rehydration salts (WHO formula) sachet'),
  ('urn:wumi:formulary', 'ZINC-20',    'Zinc sulfate 20mg dispersible tablet')
ON CONFLICT (system, code) DO NOTHING;

-- NO fabricated DRAP/PK-brand rows, NO SNOMED rows — deliberate (ENGINEERING §2; DATA GATE header).
