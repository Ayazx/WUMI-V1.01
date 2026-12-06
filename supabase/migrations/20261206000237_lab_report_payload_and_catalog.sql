-- Extend the shared lab catalog using the published LOINC panel definitions:
-- https://loinc.org/58410-2 and https://loinc.org/57021-8.
-- The units are baseline representations. No reference intervals are inferred.
ALTER TABLE public.panel_components
  ADD COLUMN IF NOT EXISTS required_for_structured_release boolean NOT NULL DEFAULT false;

INSERT INTO public.codes (system, code, display)
VALUES
  ('http://loinc.org', '2345-7', 'Glucose [Mass/volume] in Serum or Plasma'),
  ('http://loinc.org', '789-8', 'Erythrocytes [#/volume] in Blood by Automated count'),
  ('http://loinc.org', '787-2', 'MCV [Entitic volume] by Automated count'),
  ('http://loinc.org', '785-6', 'MCH [Entitic mass] by Automated count'),
  ('http://loinc.org', '786-4', 'MCHC [Mass/volume] by Automated count'),
  ('http://loinc.org', '788-0', 'Erythrocyte distribution width [Ratio] by Automated count'),
  ('http://loinc.org', '115742-9', 'Erythrocyte distribution width by standard deviation'),
  ('http://loinc.org', '32207-3', 'Platelet distribution width [Entitic volume] in Blood by Automated count'),
  ('http://loinc.org', '32623-1', 'Mean platelet volume [Entitic volume] by Automated count'),
  ('http://loinc.org', '770-8', 'Neutrophils/Leukocytes in Blood by Automated count'),
  ('http://loinc.org', '736-9', 'Lymphocytes/Leukocytes in Blood by Automated count'),
  ('http://loinc.org', '5905-5', 'Monocytes/Leukocytes in Blood by Automated count'),
  ('http://loinc.org', '713-8', 'Eosinophils/Leukocytes in Blood by Automated count'),
  ('http://loinc.org', '706-2', 'Basophils/Leukocytes in Blood by Automated count'),
  ('http://loinc.org', '751-8', 'Neutrophils [#/volume] in Blood by Automated count'),
  ('http://loinc.org', '731-0', 'Lymphocytes [#/volume] in Blood by Automated count'),
  ('http://loinc.org', '742-7', 'Monocytes [#/volume] in Blood by Automated count'),
  ('http://loinc.org', '711-2', 'Eosinophils [#/volume] in Blood by Automated count'),
  ('http://loinc.org', '704-7', 'Basophils [#/volume] in Blood by Automated count')
ON CONFLICT (system, code) DO NOTHING;

WITH cbc(component_code, unit, position, required) AS (
  VALUES
    ('6690-2',  '10*3/uL', 1, true),
    ('789-8',   '10*6/uL', 2, true),
    ('718-7',   'g/dL',    3, true),
    ('4544-3',  '%',       4, true),
    ('787-2',   'fL',      5, true),
    ('785-6',   'pg',      6, true),
    ('786-4',   'g/dL',    7, true),
    ('777-3',   '10*3/uL', 8, true),
    ('788-0',   '%',       9, false),
    ('115742-9', 'fL',    10, false),
    ('32623-1', 'fL',     11, false),
    ('32207-3', 'fL',     12, false)
), differential(component_code, unit, position, required) AS (
  VALUES
    ('770-8',  '%',       13, true),
    ('736-9',  '%',       14, true),
    ('5905-5', '%',       15, false),
    ('713-8',  '%',       16, false),
    ('706-2',  '%',       17, false),
    ('751-8',  '10*3/uL', 18, false),
    ('731-0',  '10*3/uL', 19, false),
    ('742-7',  '10*3/uL', 20, false),
    ('711-2',  '10*3/uL', 21, false),
    ('704-7',  '10*3/uL', 22, false)
), panels(panel_code, component_code, unit, position, required) AS (
  SELECT '58410-2', cbc.* FROM cbc
  UNION ALL SELECT '57021-8', cbc.* FROM cbc
  UNION ALL SELECT '57021-8', differential.* FROM differential
)
INSERT INTO public.panel_components (
  panel_system, panel_code, component_system, component_code, default_unit, display_order,
  required_for_structured_release
)
SELECT 'http://loinc.org', panel_code, 'http://loinc.org', component_code, unit, position, required
FROM panels
ON CONFLICT (panel_system, panel_code, component_system, component_code) DO UPDATE
SET display_order = EXCLUDED.display_order,
    required_for_structured_release = EXCLUDED.required_for_structured_release;

-- Keep HbA1c, hemoglobin and TSH identities distinct. HbA1c is entered as reported
-- in percent for this orderable. A method-specific IFCC order requires its own mapping.
INSERT INTO public.panel_components (
  panel_system, panel_code, component_system, component_code, default_unit, display_order,
  required_for_structured_release
)
VALUES
  ('http://loinc.org','4548-4','http://loinc.org','4548-4','%',1,true),
  ('http://loinc.org','718-7','http://loinc.org','718-7','g/dL',1,true),
  ('http://loinc.org','3016-3','http://loinc.org','3016-3','mIU/L',1,true),
  ('http://loinc.org','2345-7','http://loinc.org','2345-7','mg/dL',1,true),
  ('http://loinc.org','2160-0','http://loinc.org','2160-0','mg/dL',1,true)
ON CONFLICT (panel_system, panel_code, component_system, component_code) DO UPDATE
SET required_for_structured_release = EXCLUDED.required_for_structured_release;

-- Preserve the authorized attachment-only path. A verification record with any
-- structured work must instead contain all required measurements. This covers
-- existing signed-report paths without rewriting released records.
CREATE OR REPLACE FUNCTION authz.require_complete_lab_release()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_panel_system text;
  v_panel_code text;
BEGIN
  IF NEW.status <> 'final' OR OLD.status NOT IN ('registered', 'partial', 'preliminary') THEN
    RETURN NEW;
  END IF;

  SELECT sr.code_system, sr.code_code INTO v_panel_system, v_panel_code
  FROM public.service_requests sr
  WHERE sr.id = NEW.service_request_id AND sr.fulfillment_actor = 'lab';

  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.attachments a
    WHERE a.diagnostic_report_id = NEW.id AND a.patient_id = NEW.patient_id AND a.status = 'current'
  ) AND NOT EXISTS (
    SELECT 1 FROM public.observations o
    WHERE o.diagnostic_report_id = NEW.id AND o.status IN ('registered', 'preliminary', 'final')
      AND num_nonnulls(o.value_quantity, o.value_integer, o.value_boolean,
                      nullif(btrim(o.value_string), ''), o.value_codeable_code) > 0
  ) THEN
    RETURN NEW;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.panel_components pc
    WHERE pc.panel_system = v_panel_system AND pc.panel_code = v_panel_code
      AND pc.required_for_structured_release
      AND NOT EXISTS (
        SELECT 1 FROM public.observations o
        WHERE o.diagnostic_report_id = NEW.id AND o.patient_id = NEW.patient_id
          AND o.status IN ('registered', 'preliminary', 'final')
          AND o.code_system = pc.component_system AND o.code_code = pc.component_code
          AND o.value_type = 'quantity' AND o.value_quantity IS NOT NULL
          AND o.value_quantity::text NOT IN ('NaN', 'Infinity', '-Infinity')
          AND o.value_unit IS NOT DISTINCT FROM pc.default_unit
      )
  ) THEN
    RAISE EXCEPTION 'incomplete_lab_panel' USING ERRCODE = 'P0001';
  END IF;

  -- The existing publish RPC accepts observations irrespective of their status.
  -- Ensure a withdrawn result never suffices to publish even an unmapped order.
  IF NOT EXISTS (
    SELECT 1 FROM public.observations o
    WHERE o.diagnostic_report_id = NEW.id AND o.patient_id = NEW.patient_id
      AND o.status IN ('registered', 'preliminary', 'final')
      AND (
        (o.value_type = 'quantity' AND o.value_quantity IS NOT NULL
          AND o.value_quantity::text NOT IN ('NaN', 'Infinity', '-Infinity'))
        OR (o.value_type = 'integer' AND o.value_integer IS NOT NULL)
        OR (o.value_type = 'boolean' AND o.value_boolean IS NOT NULL)
        OR (o.value_type = 'string' AND nullif(btrim(o.value_string), '') IS NOT NULL)
        OR (o.value_type = 'codeable' AND o.value_codeable_code IS NOT NULL)
      )
  ) THEN
    RAISE EXCEPTION 'empty_report' USING ERRCODE = 'P0001';
  END IF;

  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.require_complete_lab_release() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_require_complete_lab_release ON public.diagnostic_reports;
CREATE TRIGGER trg_require_complete_lab_release
  BEFORE UPDATE OF status ON public.diagnostic_reports
  FOR EACH ROW EXECUTE FUNCTION authz.require_complete_lab_release();

-- Lab payload is report-scoped. Short-lived attachment URLs are minted through
-- the existing audited order-scoped access path. No object paths leave this RPC.
CREATE OR REPLACE FUNCTION public.api_get_lab_report_content(p_diagnostic_report_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_report public.diagnostic_reports%ROWTYPE;
  v_attachments jsonb;
  v_observations jsonb := '[]'::jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.lab_holds_report(p_diagnostic_report_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('staff_detail', 600, 3600);

  SELECT dr.* INTO v_report
  FROM public.diagnostic_reports dr
  JOIN public.service_requests sr ON sr.id = dr.service_request_id
  WHERE dr.id = p_diagnostic_report_id
    AND dr.patient_id = sr.patient_id
    AND dr.organization_id = sr.accepted_by_org;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(NULL)), 'diagnostic_reports', v_report.id,
          'READ', jsonb_build_object('op', 'lab_report_content', 'patient_id', v_report.patient_id));

  SELECT coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'title', a.title, 'mime', a.mime)
                           ORDER BY a.created_at, a.id), '[]'::jsonb)
  INTO v_attachments
  FROM public.attachments a
  WHERE a.diagnostic_report_id = v_report.id AND a.patient_id = v_report.patient_id
    AND a.status = 'current';

  IF v_report.status IN ('final', 'amended', 'corrected', 'appended') THEN
    SELECT coalesce(jsonb_agg(line.value ORDER BY line.ordinality), '[]'::jsonb)
    INTO v_observations
    FROM jsonb_array_elements(public.api_get_lab_result_draft_unbudgeted(v_report.id))
      WITH ORDINALITY AS line(value, ordinality)
    JOIN public.observations o ON o.id = (line.value->>'id')::uuid AND o.patient_id = v_report.patient_id
    WHERE line.value->>'status' IN ('final', 'amended', 'corrected')
      AND (
        (o.value_type = 'quantity' AND o.value_quantity IS NOT NULL
          AND o.value_quantity::text NOT IN ('NaN', 'Infinity', '-Infinity'))
        OR (o.value_type = 'integer' AND o.value_integer IS NOT NULL)
        OR (o.value_type = 'boolean' AND o.value_boolean IS NOT NULL)
        OR (o.value_type = 'string' AND nullif(btrim(o.value_string), '') IS NOT NULL)
        OR (o.value_type = 'codeable' AND o.value_codeable_code IS NOT NULL)
      );
  END IF;

  RETURN jsonb_build_object(
    'id', v_report.id,
    'service_request_id', v_report.service_request_id,
    'status', v_report.status,
    'issued_at', v_report.issued_at,
    'collected_at', v_report.collected_at,
    'specimen_type', v_report.specimen_type,
    'conclusion', authz.decrypt_phi(v_report.conclusion_cipher),
    'attachments', v_attachments,
    'observations', v_observations
  );
END;
$$;
REVOKE ALL ON FUNCTION public.api_get_lab_report_content(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_lab_report_content(uuid) TO authenticated;


-- Serialize draft writes with the final report transition. The original RPC still
-- performs its full order/capability and result validation after the report lock.
DO $$
BEGIN
  IF to_regprocedure('authz.api_upsert_lab_result_unlocked_00237(uuid,uuid,text,text,text,text,numeric,text,boolean,integer,text,text,text,text,numeric,numeric,text,boolean,text,text)') IS NULL THEN
    IF to_regprocedure('public.api_upsert_lab_result_unlocked_00237(uuid,uuid,text,text,text,text,numeric,text,boolean,integer,text,text,text,text,numeric,numeric,text,boolean,text,text)') IS NULL THEN
      ALTER FUNCTION public.api_upsert_result_observation(
        uuid, uuid, text, text, text, text, numeric, text, boolean, integer, text, text, text,
        text, numeric, numeric, text, boolean, text, text
      ) RENAME TO api_upsert_lab_result_unlocked_00237;
    END IF;
    ALTER FUNCTION public.api_upsert_lab_result_unlocked_00237(
      uuid, uuid, text, text, text, text, numeric, text, boolean, integer, text, text, text,
      text, numeric, numeric, text, boolean, text, text
    ) SET SCHEMA authz;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION authz.api_upsert_lab_result_unlocked_00237(
  uuid, uuid, text, text, text, text, numeric, text, boolean, integer, text, text, text,
  text, numeric, numeric, text, boolean, text, text
) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_upsert_result_observation(
  p_service_request_id      uuid,
  p_diagnostic_report_id    uuid,
  p_code_system             text,
  p_code                    text,
  p_code_display            text    DEFAULT NULL,
  p_value_type              text    DEFAULT 'quantity',
  p_value_quantity          numeric DEFAULT NULL,
  p_value_string            text    DEFAULT NULL,
  p_value_boolean           boolean DEFAULT NULL,
  p_value_integer           integer DEFAULT NULL,
  p_value_codeable_system   text    DEFAULT NULL,
  p_value_codeable_code     text    DEFAULT NULL,
  p_value_codeable_display  text    DEFAULT NULL,
  p_unit                    text    DEFAULT NULL,
  p_range_low               numeric DEFAULT NULL,
  p_range_high              numeric DEFAULT NULL,
  p_range_unit              text    DEFAULT NULL,
  p_manual_critical         boolean DEFAULT false,
  p_interpretation_override text    DEFAULT NULL,
  p_note                    text    DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_lab_org uuid;
  v_status text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('lab_result_draft_write', 240, 60);
  SELECT sr.accepted_by_org INTO v_lab_org
  FROM public.service_requests sr
  WHERE sr.id = p_service_request_id AND sr.fulfillment_actor = 'lab';
  IF v_lab_org IS NULL OR NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('observation.write', v_lab_org))
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid AND fm.facility_id = v_lab_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT dr.status INTO v_status
  FROM public.diagnostic_reports dr
  WHERE dr.id = p_diagnostic_report_id AND dr.service_request_id = p_service_request_id
    AND dr.organization_id = v_lab_org
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'report_not_for_order' USING ERRCODE = 'P0001';
  END IF;
  IF v_status NOT IN ('registered', 'partial', 'preliminary') THEN
    RAISE EXCEPTION 'report_changed' USING ERRCODE = 'P0001';
  END IF;

  RETURN authz.api_upsert_lab_result_unlocked_00237(
    p_service_request_id, p_diagnostic_report_id, p_code_system, p_code, p_code_display,
    p_value_type, p_value_quantity, p_value_string, p_value_boolean, p_value_integer,
    p_value_codeable_system, p_value_codeable_code, p_value_codeable_display, p_unit,
    p_range_low, p_range_high, p_range_unit, p_manual_critical, p_interpretation_override, p_note
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_upsert_result_observation(
  uuid, uuid, text, text, text, text, numeric, text, boolean, integer, text, text, text,
  text, numeric, numeric, text, boolean, text, text
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_upsert_result_observation(
  uuid, uuid, text, text, text, text, numeric, text, boolean, integer, text, text, text,
  text, numeric, numeric, text, boolean, text, text
) TO authenticated;
