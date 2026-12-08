-- Formulary codes for the drugs the interaction table already knows about.
--
-- public.drug_interactions keys on RxNorm ingredients (simvastatin 36567 × clarithromycin 21212
-- contraindicated; warfarin 11289 × clopidogrel 32968 / co-trimoxazole / NSAIDs major), but the
-- formulary had no code that resolves to those ingredients. A market product must carry a formulary
-- code that resolves to at least one ingredient (api_search_market_medications), so none of these
-- drugs could be prescribed from the web chart, and the pharmacy contraindicated hard-stop and the
-- major-interaction step-up were unreachable from a real prescription. Reference data only.
INSERT INTO public.codes (system, code, display) VALUES
  ('urn:wumi:formulary', 'SIMV-20',   'Simvastatin 20mg tablet'),
  ('urn:wumi:formulary', 'CLARI-500', 'Clarithromycin 500mg tablet'),
  ('urn:wumi:formulary', 'WARF-5',    'Warfarin 5mg tablet'),
  ('urn:wumi:formulary', 'CLOP-75',   'Clopidogrel 75mg tablet')
ON CONFLICT DO NOTHING;

INSERT INTO public.formulary_ingredients (formulary_code, ingredient_rxcui) VALUES
  ('SIMV-20', '36567'),
  ('CLARI-500', '21212'),
  ('WARF-5', '11289'),
  ('CLOP-75', '32968')
ON CONFLICT DO NOTHING;
