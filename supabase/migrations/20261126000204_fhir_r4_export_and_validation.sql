-- BATCH-03 (BUG-25): FHIR R4-compliant Bundle export + read-only validation.
-- Replaces 20261117000169_fhir_export.sql behavior monotonically (DB-17):
--   * Bundle.type = 'searchset', no non-standard root 'exported_by' or 'fhirVersion'
--   * Encounter.note replaced with R4 extension ('urn:wumi:fhir/ext/encounter-note')
--   * Observation.valueCodeableConcept for coded values + referenceRange unit/system/code
--   * Consent.scope / category / provision
--   * Provenance mapped to FHIR ResourceType targets + non-empty agent.who
--   * AllergyIntolerance, Condition, and MedicationDispense entries included
--   * authz.is_active, vault/hidden/entered-in-error filtering, category consent / Private-posture scoping
--   * Export rate limit ('record_export', 30, 3600) + read-only api_validate_fhir_export (no EXPORT audit)

DROP FUNCTION IF EXISTS public.api_export_fhir_bundle_unbudgeted(uuid);
DROP FUNCTION IF EXISTS public.api_export_fhir_bundle(uuid);
DROP FUNCTION IF EXISTS public.api_validate_fhir_export_unbudgeted(uuid);
DROP FUNCTION IF EXISTS public.api_validate_fhir_export(uuid);

CREATE OR REPLACE FUNCTION authz.build_fhir_bundle(
  p_patient_id      uuid,
  p_actor_uid       uuid,
  p_organization_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_root                  uuid := public.patient_root(p_patient_id);
  v_family                uuid[] := public.patient_ids(p_patient_id);
  v_is_self               boolean;
  v_open                  boolean;
  v_consent_whole         boolean;
  v_consent_encounters    boolean;
  v_consent_prescriptions boolean;
  v_consent_labs          boolean;
  v_active_facility       uuid;
  v_org_count             int;
  v_bundle                jsonb;
BEGIN
  v_is_self := (SELECT authz.is_patient_self(v_root));

  IF NOT v_is_self THEN
    IF p_organization_id IS NOT NULL THEN
      v_active_facility := p_organization_id;
    ELSE
      SELECT e.organization_id INTO v_active_facility
        FROM public.encounters e
       WHERE e.patient_id = ANY(v_family)
         AND e.status = 'in-progress'
         AND (SELECT authz.has_facility_access(e.organization_id))
       ORDER BY e.period_start DESC NULLS LAST
       LIMIT 1;

      IF v_active_facility IS NULL THEN
        SELECT count(*)::int, (array_agg(fm.facility_id))[1]
          INTO v_org_count, v_active_facility
          FROM public.facility_memberships fm
         WHERE fm.user_id = p_actor_uid
           AND fm.facility_id IS NOT NULL
           AND fm.valid_from <= now()
           AND (fm.valid_until IS NULL OR fm.valid_until > now());
        IF v_org_count <> 1 THEN
          v_active_facility := NULL;
        END IF;
      END IF;
    END IF;

    v_open                  := (SELECT authz.has_open_posture_access(v_root));
    v_consent_whole         := (SELECT authz.has_category_consent(v_root, NULL));
    v_consent_encounters    := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(v_root, 'encounters'));
    v_consent_prescriptions := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(v_root, 'prescriptions'));
    v_consent_labs          := v_consent_whole OR v_open OR (SELECT authz.has_category_consent(v_root, 'labs'));
  END IF;

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  SELECT jsonb_build_object(
    'resourceType', 'Bundle',
    'id',           gen_random_uuid()::text,
    'type',         'searchset',
    'meta', jsonb_build_object(
      'lastUpdated', now(),
      'profile',     jsonb_build_array('urn:wumi:fhir/r4/patient-export')
    ),
    'entry', (
      -- Patient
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
                                      'valueString', p.fhir_extensions::text)) END
        ))
      ))
      FROM public.patients p
      WHERE p.id = v_root
    ) || (
      -- Encounter (R4: note carried as extension rather than invalid Encounter.note)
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
                 'extension', CASE WHEN authz.decrypt_phi(e.note_cipher) IS NULL THEN NULL
                   ELSE jsonb_build_array(jsonb_build_object(
                          'url', 'urn:wumi:fhir/ext/encounter-note',
                          'valueString', authz.decrypt_phi(e.note_cipher))) END,
                 'meta', CASE WHEN to_jsonb(e) ->> 'terminology_version' IS NULL THEN NULL ELSE
                   jsonb_build_object('tag', jsonb_build_array(jsonb_build_object(
                     'system', 'urn:wumi:terminology-version',
                     'code',   to_jsonb(e) ->> 'terminology_version'))) END
               ))
             ) ORDER BY e.id), '[]'::jsonb)
      FROM public.encounters e
      WHERE e.patient_id = ANY(v_family)
        AND NOT authz.is_vault_blocked('encounter', e.id, v_root)
        AND (v_is_self OR (
          NOT authz.is_provider_hidden('encounter', e.id, v_root)
          AND (v_consent_encounters OR e.organization_id = v_active_facility)
        ))
    ) || (
      -- ServiceRequest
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
      WHERE s.patient_id = ANY(v_family)
        AND (v_is_self OR v_consent_labs OR s.organization_id = v_active_facility)
    ) || (
      -- DiagnosticReport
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
                             WHERE o.diagnostic_report_id = d.id
                               AND o.patient_id = ANY(v_family)
                               AND o.status <> 'entered-in-error'
                               AND NOT authz.is_vault_blocked('observation', o.id, v_root)
                               AND (v_is_self OR NOT authz.is_provider_hidden('observation', o.id, v_root))),
                 'meta', CASE WHEN to_jsonb(d) ->> 'terminology_version' IS NULL THEN NULL ELSE
                   jsonb_build_object('tag', jsonb_build_array(jsonb_build_object(
                     'system', 'urn:wumi:terminology-version',
                     'code',   to_jsonb(d) ->> 'terminology_version'))) END
               ))
             ) ORDER BY d.id), '[]'::jsonb)
      FROM public.diagnostic_reports d
      WHERE d.patient_id = ANY(v_family)
        AND d.status <> 'entered-in-error'
        AND NOT authz.is_vault_blocked('diagnostic_report', d.id, v_root)
        AND (v_is_self OR (
          NOT authz.is_provider_hidden('diagnostic_report', d.id, v_root)
          AND (v_consent_labs OR d.organization_id = v_active_facility
               OR authz.ordered_by_caller(d.service_request_id))
        ))
    ) || (
      -- Observation (with valueCodeableConcept and referenceRange unit/system/code)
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
                 'valueCodeableConcept', CASE WHEN o.value_type = 'codeable' AND o.value_codeable_code IS NOT NULL THEN
                   jsonb_strip_nulls(jsonb_build_object(
                     'coding', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                       'system', o.value_codeable_system, 'code', o.value_codeable_code,
                       'display', o.value_codeable_display))),
                     'text', o.value_codeable_display)) END,
                 'valueString',  CASE WHEN o.value_type = 'string'  THEN o.value_string  END,
                 'valueInteger', CASE WHEN o.value_type = 'integer' THEN o.value_integer END,
                 'valueBoolean', CASE WHEN o.value_type = 'boolean' THEN o.value_boolean END,
                 'referenceRange', CASE WHEN o.reference_range_low IS NULL AND o.reference_range_high IS NULL
                   THEN NULL ELSE jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                     'low',  CASE WHEN o.reference_range_low  IS NULL THEN NULL ELSE
                       jsonb_strip_nulls(jsonb_build_object(
                         'value', o.reference_range_low,
                         'unit', o.reference_range_unit,
                         'system', CASE WHEN o.reference_range_unit IS NULL THEN NULL ELSE 'http://unitsofmeasure.org' END,
                         'code', o.reference_range_unit)) END,
                     'high', CASE WHEN o.reference_range_high IS NULL THEN NULL ELSE
                       jsonb_strip_nulls(jsonb_build_object(
                         'value', o.reference_range_high,
                         'unit', o.reference_range_unit,
                         'system', CASE WHEN o.reference_range_unit IS NULL THEN NULL ELSE 'http://unitsofmeasure.org' END,
                         'code', o.reference_range_unit)) END))) END,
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
      WHERE o.patient_id = ANY(v_family)
        AND o.status <> 'entered-in-error'
        AND NOT authz.is_vault_blocked('observation', o.id, v_root)
        AND (v_is_self OR (
          NOT authz.is_provider_hidden('observation', o.id, v_root)
          AND (v_consent_labs OR o.organization_id = v_active_facility
               OR authz.ordered_by_report(o.diagnostic_report_id))
        ))
    ) || (
      -- MedicationRequest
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
      WHERE m.patient_id = ANY(v_family)
        AND NOT authz.is_vault_blocked('medication_request', m.id, v_root)
        AND (v_is_self OR (
          NOT authz.is_provider_hidden('medication_request', m.id, v_root)
          AND (v_consent_prescriptions OR m.organization_id = v_active_facility)
        ))
    ) || (
      -- MedicationDispense
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'fullUrl', 'MedicationDispense/' || md.id::text,
               'resource', jsonb_strip_nulls(jsonb_build_object(
                 'resourceType', 'MedicationDispense',
                 'id',      md.id::text,
                 'status',  md.status,
                 'medicationCodeableConcept', jsonb_build_object(
                   'text', COALESCE(NULLIF(md.dispensed_brand_text, ''), 'Dispensed medication')),
                 'subject', jsonb_build_object('reference', 'Patient/' || v_root::text),
                 'authorizingPrescription', CASE WHEN md.medication_request_id IS NULL THEN NULL ELSE
                   jsonb_build_array(jsonb_build_object(
                     'reference', 'MedicationRequest/' || md.medication_request_id::text)) END,
                 'whenHandedOver', COALESCE(md.handed_over_at, md.created_at)
               ))
             ) ORDER BY md.id), '[]'::jsonb)
      FROM public.medication_dispenses md
      WHERE md.patient_id = ANY(v_family)
        AND md.status <> 'entered-in-error'
        AND NOT authz.is_vault_blocked('medication_request', md.medication_request_id, v_root)
        AND (v_is_self OR (
          NOT authz.is_provider_hidden('medication_request', md.medication_request_id, v_root)
          AND (v_consent_prescriptions OR md.organization_id = v_active_facility)
        ))
    ) || (
      -- AllergyIntolerance
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'fullUrl', 'AllergyIntolerance/' || a.id::text,
               'resource', jsonb_strip_nulls(jsonb_build_object(
                 'resourceType', 'AllergyIntolerance',
                 'id', a.id::text,
                 'clinicalStatus', CASE WHEN a.clinical_status IS NULL THEN NULL ELSE
                   jsonb_build_object('coding', jsonb_build_array(jsonb_build_object(
                     'system', 'http://terminology.hl7.org/CodeSystem/allergyintolerance-clinical',
                     'code', a.clinical_status))) END,
                 'verificationStatus', CASE WHEN a.verification_status IS NULL THEN NULL ELSE
                   jsonb_build_object('coding', jsonb_build_array(jsonb_build_object(
                     'system', 'http://terminology.hl7.org/CodeSystem/allergyintolerance-verification',
                     'code', a.verification_status))) END,
                 'code', jsonb_strip_nulls(jsonb_build_object(
                   'coding', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                     'system', a.code_system, 'code', a.code_code, 'display', a.code_display))),
                   'text', a.code_display)),
                 'patient', jsonb_build_object('reference', 'Patient/' || v_root::text),
                 'recordedDate', a.recorded_date
               ))
             ) ORDER BY a.id), '[]'::jsonb)
      FROM public.allergy_intolerances a
      WHERE a.patient_id = ANY(v_family)
        AND (v_is_self OR (
          NOT authz.is_provider_hidden('allergy', a.id, v_root)
          AND (v_consent_whole OR v_open OR a.asserter = 'patient'
               OR (SELECT e.organization_id FROM public.encounters e WHERE e.id = a.source_encounter_id) = v_active_facility)
        ))
    ) || (
      -- Condition
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'fullUrl', 'Condition/' || c.id::text,
               'resource', jsonb_strip_nulls(jsonb_build_object(
                 'resourceType', 'Condition',
                 'id', c.id::text,
                 'clinicalStatus', CASE WHEN c.clinical_status IS NULL THEN NULL ELSE
                   jsonb_build_object('coding', jsonb_build_array(jsonb_build_object(
                     'system', 'http://terminology.hl7.org/CodeSystem/condition-clinical',
                     'code', c.clinical_status))) END,
                 'verificationStatus', CASE WHEN c.verification_status IS NULL THEN NULL ELSE
                   jsonb_build_object('coding', jsonb_build_array(jsonb_build_object(
                     'system', 'http://terminology.hl7.org/CodeSystem/condition-ver-status',
                     'code', c.verification_status))) END,
                 'code', jsonb_strip_nulls(jsonb_build_object(
                   'coding', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                     'system', c.code_system, 'code', c.code_code, 'display', c.code_display))),
                   'text', c.code_display)),
                 'subject', jsonb_build_object('reference', 'Patient/' || v_root::text),
                 'recordedDate', c.recorded_date
               ))
             ) ORDER BY c.id), '[]'::jsonb)
      FROM public.conditions c
      WHERE c.patient_id = ANY(v_family)
        AND (v_is_self OR (
          NOT authz.is_provider_hidden('condition', c.id, v_root)
          AND (v_consent_encounters OR c.asserter = 'patient'
               OR (SELECT e.organization_id FROM public.encounters e WHERE e.id = c.source_encounter_id) = v_active_facility)
        ))
    ) || (
      -- Provenance (R4 ResourceType targets + non-empty agent.who)
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'fullUrl', 'Provenance/' || pv.id::text,
               'resource', jsonb_strip_nulls(jsonb_build_object(
                 'resourceType', 'Provenance',
                 'id',       pv.id::text,
                 'target',   jsonb_build_array(jsonb_build_object(
                   'reference',
                   CASE pv.target_table
                     WHEN 'encounters'           THEN 'Encounter'
                     WHEN 'observations'         THEN 'Observation'
                     WHEN 'diagnostic_reports'   THEN 'DiagnosticReport'
                     WHEN 'service_requests'     THEN 'ServiceRequest'
                     WHEN 'medication_requests'  THEN 'MedicationRequest'
                     WHEN 'medication_dispenses' THEN 'MedicationDispense'
                     WHEN 'allergy_intolerances' THEN 'AllergyIntolerance'
                     WHEN 'conditions'           THEN 'Condition'
                     WHEN 'patients'             THEN 'Patient'
                     ELSE initcap(pv.target_table)
                   END || '/' || pv.target_row_id::text)),
                 'recorded', pv.recorded_at,
                 'activity', jsonb_strip_nulls(jsonb_build_object(
                   'coding', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
                     'system', 'urn:wumi:provenance-activity', 'code', pv.activity))))),
                 'agent',    jsonb_build_array(jsonb_build_object(
                   'who', CASE
                     WHEN pv.agent_practitioner_id IS NOT NULL THEN
                       jsonb_build_object('reference', 'Practitioner/' || pv.agent_practitioner_id::text)
                     WHEN pv.agent_user_id IS NOT NULL THEN
                       jsonb_build_object('reference', 'Practitioner/' || pv.agent_user_id::text)
                     ELSE
                       jsonb_build_object('display', 'System')
                   END))
               ))
             ) ORDER BY pv.id), '[]'::jsonb)
      FROM public.provenance pv
      WHERE pv.patient_id = ANY(v_family)
    ) || (
      -- Consent (R4 scope, category, provision)
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'fullUrl', 'Consent/' || c.id::text,
               'resource', jsonb_strip_nulls(jsonb_build_object(
                 'resourceType', 'Consent',
                 'id',      c.id::text,
                 'status',  c.status,
                 'scope',   jsonb_build_object(
                   'coding', jsonb_build_array(jsonb_build_object(
                     'system', 'http://terminology.hl7.org/CodeSystem/consentscope',
                     'code', 'patient-privacy'))),
                 'category', jsonb_build_array(jsonb_build_object(
                   'coding', jsonb_build_array(jsonb_build_object(
                     'system', 'http://terminology.hl7.org/CodeSystem/v3-ActCode',
                     'code', 'IDSCL')),
                   'text', coalesce(c.category, c.scope, 'patient-privacy'))),
                 'patient', jsonb_build_object('reference', 'Patient/' || v_root::text),
                 'provision', jsonb_strip_nulls(jsonb_build_object(
                   'type', CASE WHEN c.status = 'active' THEN 'permit' ELSE 'deny' END,
                   'purpose', CASE WHEN c.purpose IS NULL THEN NULL ELSE
                     jsonb_build_array(jsonb_build_object('code', c.purpose)) END,
                   'period', jsonb_strip_nulls(jsonb_build_object('end', c.expires_at))))
               ))
             ) ORDER BY c.id), '[]'::jsonb)
      FROM public.consents c
      WHERE c.patient_id = ANY(v_family)
    )
  ) INTO v_bundle;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);
  RETURN v_bundle;
END;
$$;

REVOKE ALL ON FUNCTION authz.build_fhir_bundle(uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_export_fhir_bundle(
  p_patient_id      uuid,
  p_organization_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid := (SELECT auth.uid());
  v_root   uuid := public.patient_root(p_patient_id);
  v_bundle jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('record_export', 30, 3600);

  IF v_root IS NULL OR NOT (SELECT authz.has_patient_access(v_root, NULL)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_bundle := authz.build_fhir_bundle(v_root, v_uid, p_organization_id);

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(p_organization_id), 'fhir_bundle', v_root,
          'EXPORT', jsonb_build_object('patient_id', v_root, 'format', 'wumi.fhir-bundle/1'));

  RETURN v_bundle;
END;
$$;

REVOKE ALL ON FUNCTION public.api_export_fhir_bundle(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_export_fhir_bundle(uuid, uuid) TO authenticated;

DROP FUNCTION IF EXISTS public.api_validate_fhir_export(jsonb);

CREATE OR REPLACE FUNCTION authz.validate_fhir_bundle(p_bundle jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_issues jsonb := '[]'::jsonb;
  v_entry  jsonb;
  v_res    jsonb;
BEGIN
  IF p_bundle IS NULL OR p_bundle ->> 'resourceType' <> 'Bundle' THEN
    v_issues := v_issues || jsonb_build_array('Bundle.resourceType must be Bundle');
  END IF;
  IF coalesce(p_bundle ->> 'type', '') NOT IN ('searchset', 'document') THEN
    v_issues := v_issues || jsonb_build_array('Bundle.type must be searchset or document');
  END IF;
  IF p_bundle ? 'exported_by' THEN
    v_issues := v_issues || jsonb_build_array('Bundle.exported_by is non-standard R4');
  END IF;
  IF p_bundle ? 'fhirVersion' THEN
    v_issues := v_issues || jsonb_build_array('Bundle.fhirVersion is non-standard R4');
  END IF;

  IF jsonb_typeof(p_bundle -> 'entry') = 'array' THEN
    FOR v_entry IN SELECT * FROM jsonb_array_elements(p_bundle -> 'entry') LOOP
      v_res := v_entry -> 'resource';
      IF NOT (v_entry ? 'fullUrl') OR v_res IS NULL OR NOT (v_res ? 'resourceType') OR NOT (v_res ? 'id') THEN
        v_issues := v_issues || jsonb_build_array('Entry missing fullUrl/resourceType/id');
      END IF;
      IF v_res ->> 'resourceType' = 'Encounter' AND v_res ? 'note' THEN
        v_issues := v_issues || jsonb_build_array('Encounter.note is invalid in R4');
      END IF;
    END LOOP;
  ELSE
    v_issues := v_issues || jsonb_build_array('Bundle.entry must be an array');
  END IF;

  RETURN jsonb_build_object(
    'ok',          (jsonb_array_length(v_issues) = 0),
    'fhirVersion', '4.0.1',
    'entry_count', coalesce(jsonb_array_length(p_bundle -> 'entry'), 0),
    'issues',      v_issues
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.validate_fhir_bundle(jsonb) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_validate_fhir_export(
  p_patient_id      uuid,
  p_organization_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid := (SELECT auth.uid());
  v_root   uuid := public.patient_root(p_patient_id);
  v_bundle jsonb;
BEGIN
  PERFORM authz.rate_limit('terminology_read', 300, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_root IS NULL OR NOT (SELECT authz.has_patient_access(v_root, NULL)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Read-only validation: builds bundle without writing an EXPORT audit row.
  v_bundle := authz.build_fhir_bundle(v_root, v_uid, p_organization_id);
  RETURN authz.validate_fhir_bundle(v_bundle);
END;
$$;

REVOKE ALL ON FUNCTION public.api_validate_fhir_export(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_validate_fhir_export(uuid, uuid) TO authenticated;
