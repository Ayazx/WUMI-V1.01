-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-09 / G-14 — one patient's chart leaves as a real FHIR R4 Bundle, through the chart's own door.
--
-- Why this rule exists
--   The deck sells interoperability. Until now the only export was Wumi's own JSON shape
--   (api_export_patient_record, …154). That is portability, not exchange. A clinic that asks for
--   "my FHIR" needs Patient / Encounter / Observation / DiagnosticReport / ServiceRequest /
--   MedicationRequest / Provenance / Consent as named resources, with coded values that name their
--   CodeSystem and the version that was pinned when the code was used.
--
-- What it deliberately does NOT do
--   • It is NOT a second door. The gate is authz.has_patient_access — the exact gate the chart and
--     the record export use. No new permission, no wider read.
--   • It does NOT invent data. Every field is a column that already exists; a NULL stays absent.
--     A SNOMED code is never fabricated (it is registered but unseeded — see …0057).
--   • It does NOT emit an external validator's verdict. This migration emits structurally valid
--     FHIR-shaped JSON; the test parses it and checks the required resource keys. No HAPI / external
--     validator is a dependency of this repo (stated in docs/interop/FHIR-EXPORT.md).
--   • It does NOT leak ciphertext. Cipher columns are decrypted (the export is the chart read,
--     serialised) and never appear as `*_cipher` keys.
--   • It does NOT write clinical data. The only write is one audit_log row: a download is a disclosure.
--
-- The failure this prevents
--   A interoperability claim with no artefact behind it, and a "FHIR button" that reaches rows a
--   clinician could never open in the chart. Both are answered by one audited, chart-gated RPC.
--
-- VOLATILE by necessity: it audits its own read, and PostgREST runs STABLE functions read-only
-- (G-87 — a STABLE read that writes fails every browser call while pgTAP stays green).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.api_export_fhir_bundle(p_patient_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_root   uuid;
  v_family uuid[];
  v_bundle jsonb;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Same door as the chart (…154). A merged duplicate exports whole: family reads from P-04.
  IF NOT (SELECT authz.has_patient_access(p_patient_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT public.patient_root(p_patient_id) INTO v_root;
  SELECT public.patient_ids(p_patient_id) INTO v_family;

  IF NOT EXISTS (SELECT 1 FROM public.patients p WHERE p.id = v_root) THEN
    RAISE EXCEPTION 'patient_not_found' USING ERRCODE = 'P0001';
  END IF;

  SELECT jsonb_build_object(
    'resourceType', 'Bundle',
    'id',           gen_random_uuid()::text,
    'type',         'collection',
    'meta', jsonb_build_object(
      'lastUpdated', now(),
      'profile',     jsonb_build_array('urn:wumi:fhir/r4/patient-export')
    ),
    'exported_by',  (SELECT auth.uid()),
    'entry', (
      -- Patient (one)
      SELECT jsonb_build_array(jsonb_build_object(
        'fullUrl', 'Patient/' || p.id::text,
        'resource', jsonb_strip_nulls(jsonb_build_object(
          'resourceType', 'Patient',
          'id',           p.id::text,
          'identifier',   jsonb_build_array(jsonb_build_object(
                            'system', 'urn:wumi:app-id', 'value', p.app_id)),
          'name',         jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                            'given',  jsonb_build_array(p.given_name),
                            'family', p.family_name))),
          'gender',       p.gender,
          'birthDate',    p.birth_date::text,
          'extension',    CASE WHEN p.fhir_extensions IS NULL THEN NULL
                               ELSE jsonb_build_array(jsonb_build_object(
                                      'url', 'urn:wumi:fhir/ext/patient',
                                      'valueJson', p.fhir_extensions)) END
        ))
      ))
      FROM public.patients p
      WHERE p.id = v_root
    ) || (
      -- Encounter (all visits in the family)
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'fullUrl', 'Encounter/' || e.id::text,
               'resource', jsonb_strip_nulls(jsonb_build_object(
                 'resourceType', 'Encounter',
                 'id',      e.id::text,
                 'status',  e.status,
                 'class',   jsonb_strip_nulls(jsonb_build_object(
                              'system', 'http://terminology.hl7.org/CodeSystem/v3-ActCode',
                              'code',   e.class_code,
                              'display', COALESCE(NULLIF(e.class_display, ''), e.class_code))),
                 'period',  jsonb_strip_nulls(jsonb_build_object(
                              'start', e.period_start, 'end', e.period_end)),
                 'subject', jsonb_build_object('reference', 'Patient/' || v_root::text),
                 'diagnosis', CASE WHEN e.diagnosis_code IS NULL THEN NULL ELSE
                   jsonb_build_array(jsonb_build_object(
                     'condition', jsonb_strip_nulls(jsonb_build_object(
                       'coding', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                         'system', e.diagnosis_system, 'code', e.diagnosis_code,
                         'display', e.diagnosis_display))),
                       'text', e.diagnosis_display)))) END,
                 'reasonCode', CASE WHEN authz.decrypt_phi(e.reason_narrative_cipher) IS NULL THEN NULL
                   ELSE jsonb_build_array(jsonb_build_object(
                          'text', authz.decrypt_phi(e.reason_narrative_cipher))) END,
                 'note', CASE WHEN authz.decrypt_phi(e.note_cipher) IS NULL THEN NULL
                   ELSE jsonb_build_array(jsonb_build_object(
                          'text', authz.decrypt_phi(e.note_cipher))) END,
                 'meta', CASE WHEN to_jsonb(e) ->> 'terminology_version' IS NULL THEN NULL ELSE
                   jsonb_build_object('tag', jsonb_build_array(jsonb_build_object(
                     'system', 'urn:wumi:terminology-version',
                     'code',   to_jsonb(e) ->> 'terminology_version'))) END
               ))
             ) ORDER BY e.id), '[]'::jsonb)
      FROM public.encounters e
      WHERE e.patient_id = ANY (v_family)
    ) || (
      -- ServiceRequest (orders)
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'fullUrl', 'ServiceRequest/' || s.id::text,
               'resource', jsonb_strip_nulls(jsonb_build_object(
                 'resourceType', 'ServiceRequest',
                 'id',      s.id::text,
                 'status',  s.status,
                 'intent',  s.intent,
                 'code',    jsonb_strip_nulls(jsonb_build_object(
                              'coding', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                                'system', s.code_system, 'code', s.code_code,
                                'display', s.code_display))),
                              'text', s.code_display)),
                 'subject', jsonb_build_object('reference', 'Patient/' || v_root::text),
                 'encounter', CASE WHEN s.encounter_id IS NULL THEN NULL ELSE
                   jsonb_build_object('reference', 'Encounter/' || s.encounter_id::text) END,
                 'authoredOn', s.authored_on,
                 'note', CASE WHEN authz.decrypt_phi(s.reason_narrative_cipher) IS NULL THEN NULL
                   ELSE jsonb_build_array(jsonb_build_object(
                          'text', authz.decrypt_phi(s.reason_narrative_cipher))) END,
                 'meta', CASE WHEN to_jsonb(s) ->> 'terminology_version' IS NULL THEN NULL ELSE
                   jsonb_build_object('tag', jsonb_build_array(jsonb_build_object(
                     'system', 'urn:wumi:terminology-version',
                     'code',   to_jsonb(s) ->> 'terminology_version'))) END
               ))
             ) ORDER BY s.id), '[]'::jsonb)
      FROM public.service_requests s
      WHERE s.patient_id = ANY (v_family)
    ) || (
      -- DiagnosticReport (results, with result[] links to the Observations that back them)
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'fullUrl', 'DiagnosticReport/' || d.id::text,
               'resource', jsonb_strip_nulls(jsonb_build_object(
                 'resourceType', 'DiagnosticReport',
                 'id',      d.id::text,
                 'status',  d.status,
                 'code',    jsonb_strip_nulls(jsonb_build_object(
                              'coding', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                                'system', d.code_system, 'code', d.code_code,
                                'display', d.code_display))),
                              'text', d.code_display)),
                 'subject', jsonb_build_object('reference', 'Patient/' || v_root::text),
                 'basedOn', CASE WHEN d.service_request_id IS NULL THEN NULL ELSE
                   jsonb_build_array(jsonb_build_object(
                     'reference', 'ServiceRequest/' || d.service_request_id::text)) END,
                 'effectiveDateTime', d.effective_time,
                 'issued',  d.issued_at,
                 'conclusion', authz.decrypt_phi(d.conclusion_cipher),
                 'result', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
                              'reference', 'Observation/' || o.id::text) ORDER BY o.id), '[]'::jsonb)
                              FROM public.observations o
                             WHERE o.diagnostic_report_id = d.id AND o.patient_id = ANY (v_family)),
                 'meta', CASE WHEN to_jsonb(d) ->> 'terminology_version' IS NULL THEN NULL ELSE
                   jsonb_build_object('tag', jsonb_build_array(jsonb_build_object(
                     'system', 'urn:wumi:terminology-version',
                     'code',   to_jsonb(d) ->> 'terminology_version'))) END
               ))
             ) ORDER BY d.id), '[]'::jsonb)
      FROM public.diagnostic_reports d
      WHERE d.patient_id = ANY (v_family)
    ) || (
      -- Observation (vitals + results)
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'fullUrl', 'Observation/' || o.id::text,
               'resource', jsonb_strip_nulls(jsonb_build_object(
                 'resourceType', 'Observation',
                 'id',      o.id::text,
                 'status',  o.status,
                 'code',    jsonb_strip_nulls(jsonb_build_object(
                              'coding', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                                'system', o.code_system, 'code', o.code_code,
                                'display', o.code_display))),
                              'text', o.code_display)),
                 'subject', jsonb_build_object('reference', 'Patient/' || v_root::text),
                 'encounter', CASE WHEN o.encounter_id IS NULL THEN NULL ELSE
                   jsonb_build_object('reference', 'Encounter/' || o.encounter_id::text) END,
                 'effectiveDateTime', o.effective_time,
                 'valueQuantity', CASE WHEN o.value_type = 'quantity' AND o.value_quantity IS NOT NULL THEN
                   jsonb_strip_nulls(jsonb_build_object(
                     'value', o.value_quantity, 'unit', o.value_unit,
                     'system', CASE WHEN o.value_unit IS NULL THEN NULL ELSE 'http://unitsofmeasure.org' END,
                     'code', o.value_unit)) END,
                 'valueString',  CASE WHEN o.value_type = 'string'  THEN o.value_string  END,
                 'valueInteger', CASE WHEN o.value_type = 'integer' THEN o.value_integer END,
                 'valueBoolean', CASE WHEN o.value_type = 'boolean' THEN o.value_boolean END,
                 'referenceRange', CASE WHEN o.reference_range_low IS NULL AND o.reference_range_high IS NULL
                   THEN NULL ELSE jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                     'low',  CASE WHEN o.reference_range_low  IS NULL THEN NULL ELSE
                       jsonb_build_object('value', o.reference_range_low) END,
                     'high', CASE WHEN o.reference_range_high IS NULL THEN NULL ELSE
                       jsonb_build_object('value', o.reference_range_high) END))) END,
                 'interpretation', CASE WHEN o.interpretation IS NULL THEN NULL ELSE
                   jsonb_build_array(jsonb_build_object('text', o.interpretation)) END,
                 'note', CASE WHEN authz.decrypt_phi(o.note_cipher) IS NULL THEN NULL
                   ELSE jsonb_build_array(jsonb_build_object(
                          'text', authz.decrypt_phi(o.note_cipher))) END,
                 'meta', CASE WHEN to_jsonb(o) ->> 'terminology_version' IS NULL THEN NULL ELSE
                   jsonb_build_object('tag', jsonb_build_array(jsonb_build_object(
                     'system', 'urn:wumi:terminology-version',
                     'code',   to_jsonb(o) ->> 'terminology_version'))) END
               ))
             ) ORDER BY o.id), '[]'::jsonb)
      FROM public.observations o
      WHERE o.patient_id = ANY (v_family)
    ) || (
      -- MedicationRequest (prescriptions)
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'fullUrl', 'MedicationRequest/' || m.id::text,
               'resource', jsonb_strip_nulls(jsonb_build_object(
                 'resourceType', 'MedicationRequest',
                 'id',      m.id::text,
                 'status',  m.status,
                 'intent',  m.intent,
                 'medicationCodeableConcept', jsonb_strip_nulls(jsonb_build_object(
                   'coding', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                     'system', m.medication_code_system, 'code', m.medication_code_code,
                     'display', m.medication_code_display))),
                   'text', m.medication_code_display)),
                 'subject', jsonb_build_object('reference', 'Patient/' || v_root::text),
                 'encounter', CASE WHEN m.encounter_id IS NULL THEN NULL ELSE
                   jsonb_build_object('reference', 'Encounter/' || m.encounter_id::text) END,
                 'authoredOn', m.authored_on,
                 'priorPrescription', CASE WHEN m.prior_prescription_id IS NULL THEN NULL ELSE
                   jsonb_build_object('reference', 'MedicationRequest/' || m.prior_prescription_id::text) END,
                 'dosageInstruction', CASE WHEN authz.decrypt_phi(m.dosage_instruction_narrative_cipher) IS NULL
                   THEN NULL ELSE jsonb_build_array(jsonb_build_object(
                     'text', authz.decrypt_phi(m.dosage_instruction_narrative_cipher))) END,
                 'meta', CASE WHEN to_jsonb(m) ->> 'terminology_version' IS NULL THEN NULL ELSE
                   jsonb_build_object('tag', jsonb_build_array(jsonb_build_object(
                     'system', 'urn:wumi:terminology-version',
                     'code',   to_jsonb(m) ->> 'terminology_version'))) END
               ))
             ) ORDER BY m.id), '[]'::jsonb)
      FROM public.medication_requests m
      WHERE m.patient_id = ANY (v_family)
    ) || (
      -- Provenance (who recorded / released what) — already append-only in the source table.
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'fullUrl', 'Provenance/' || pv.id::text,
               'resource', jsonb_strip_nulls(jsonb_build_object(
                 'resourceType', 'Provenance',
                 'id',       pv.id::text,
                 'target',   jsonb_build_array(jsonb_build_object(
                   'reference', pv.target_table || '/' || pv.target_row_id::text)),
                 'recorded', pv.recorded_at,
                 'activity', jsonb_strip_nulls(jsonb_build_object(
                   'coding', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                     'system', 'urn:wumi:provenance-activity', 'code', pv.activity))))),
                 'agent',    jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                   'who', CASE WHEN pv.agent_user_id IS NOT NULL THEN
                            jsonb_build_object('reference', 'Practitioner/' || pv.agent_user_id::text)
                          WHEN pv.agent_practitioner_id IS NOT NULL THEN
                            jsonb_build_object('reference', 'Practitioner/' || pv.agent_practitioner_id::text)
                          END)))
               ))
             ) ORDER BY pv.id), '[]'::jsonb)
      FROM public.provenance pv
      WHERE pv.patient_id = ANY (v_family)
    ) || (
      -- Consent (the FHIR resource, not the PDPB signup row). Zero rows is honest: an empty array.
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'fullUrl', 'Consent/' || c.id::text,
               'resource', jsonb_strip_nulls(jsonb_build_object(
                 'resourceType', 'Consent',
                 'id',      c.id::text,
                 'status',  c.status,
                 'patient', jsonb_build_object('reference', 'Patient/' || v_root::text),
                 'category', CASE WHEN c.category IS NULL THEN NULL ELSE
                   jsonb_build_array(jsonb_build_object('text', c.category)) END,
                 'purpose',  CASE WHEN c.purpose IS NULL THEN NULL ELSE
                   jsonb_build_array(jsonb_build_object('code', c.purpose)) END,
                 'period',   jsonb_strip_nulls(jsonb_build_object('end', c.expires_at)),
                 'extension', CASE WHEN c.fhir_extensions IS NULL THEN NULL ELSE
                   jsonb_build_array(jsonb_build_object(
                     'url', 'urn:wumi:fhir/ext/consent', 'valueJson', c.fhir_extensions)) END
               ))
             ) ORDER BY c.id), '[]'::jsonb)
      FROM public.consents c
      WHERE c.patient_id = ANY (v_family)
    )
  ) INTO v_bundle;

  -- A download is a disclosure — recorded as one, with the patient, like …154's EXPORT row.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES ((SELECT auth.uid()), authz.current_role_at(NULL), 'fhir_bundle', v_root,
          'EXPORT', jsonb_build_object('patient_id', v_root, 'format', 'wumi.fhir-bundle/1'));

  RETURN v_bundle;
END;
$$;

REVOKE ALL ON FUNCTION public.api_export_fhir_bundle(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_export_fhir_bundle(uuid) TO authenticated;

COMMENT ON FUNCTION public.api_export_fhir_bundle(uuid) IS
  'P-09/G-14: FHIR R4 Bundle (Patient/Encounter/ServiceRequest/DiagnosticReport/Observation/MedicationRequest/Provenance/Consent) for one patient, family-wide, through the chart gate, audited as EXPORT. No external validator dependency.';
