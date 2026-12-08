-- FB-D28: matrix D99 put six single-analyte tests on the clinician's order list (chart-lab-order.tsx)
-- but no panel_components row was seeded for them, so the lab opened the order to "No measurements
-- configured" and could neither enter nor release a result. Seed each as its own one-measurement panel,
-- the same shape …0237 used for HbA1c, hemoglobin, TSH, glucose and creatinine.
INSERT INTO public.panel_components (
  panel_system, panel_code, component_system, component_code, default_unit, display_order,
  required_for_structured_release
)
VALUES
  ('http://loinc.org','2823-3','http://loinc.org','2823-3','mmol/L',1,true),
  ('http://loinc.org','2951-2','http://loinc.org','2951-2','mmol/L',1,true),
  ('http://loinc.org','3094-0','http://loinc.org','3094-0','mg/dL',1,true),
  ('http://loinc.org','1742-6','http://loinc.org','1742-6','U/L',1,true),
  ('http://loinc.org','2093-3','http://loinc.org','2093-3','mg/dL',1,true),
  ('http://loinc.org','6690-2','http://loinc.org','6690-2','10*3/uL',1,true)
ON CONFLICT (panel_system, panel_code, component_system, component_code) DO UPDATE
SET required_for_structured_release = EXCLUDED.required_for_structured_release;
