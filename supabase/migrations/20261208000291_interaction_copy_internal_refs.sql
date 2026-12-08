-- Matrix D74: three interaction texts shown to prescribers and pharmacists carried internal design
-- references ("This is the DANGER limb (D6-41)", "(D6-42(c): ...)"). Editorial only: the clinical
-- statements, tiers, sources and row ids (which the safety digests use) are unchanged.
UPDATE public.drug_interactions
   SET mechanism = replace(mechanism, ' This is the DANGER limb (D6-41): the harm is life-threatening',
                                      ' The harm is life-threatening')
 WHERE mechanism LIKE '% This is the DANGER limb (D6-41): the harm is life-threatening%';
UPDATE public.drug_interactions
   SET mechanism = replace(mechanism, ' Tiering this contraindicated would be importing a class label past what the source supports (D6-41).', '')
 WHERE mechanism LIKE '%past what the source supports (D6-41).%';
UPDATE public.drug_interactions
   SET mechanism = replace(mechanism, ' (D6-42(c): inside the Wumi formulary the TCA class N06AA enumerates to amitriptyline only.)', '')
 WHERE mechanism LIKE '%(D6-42(c):%';
