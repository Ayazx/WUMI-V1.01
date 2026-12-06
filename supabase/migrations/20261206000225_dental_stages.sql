-- Dental stage slice. Proposed treatment, authorization, signed completion and charge
-- each have separate ownership. Clinical workflow accepts a priced, immutable stage.
INSERT INTO authz.permissions(permission, description) VALUES
  ('dental.stage.write', 'Propose and sign dental stages as the treating practitioner'),
  ('dental.guardian.verify', 'Record locally verified dental treatment authority')
ON CONFLICT DO NOTHING;

INSERT INTO authz.role_permissions(role, permission) VALUES
  ('doctor', 'dental.stage.write'),
  ('clinic_admin', 'dental.guardian.verify'),
  ('hospital_admin', 'dental.guardian.verify')
ON CONFLICT DO NOTHING;

CREATE TABLE public.dental_stages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  patient_id uuid NOT NULL REFERENCES public.patients(id),
  encounter_id uuid NOT NULL REFERENCES public.encounters(id),
  service_id uuid NOT NULL REFERENCES public.service_catalog(id),
  service_label text NOT NULL,
  tooth text NOT NULL CHECK (tooth ~ '^([1-4][1-8]|[5-8][1-5])$'),
  surface text NOT NULL CHECK (surface IN
    ('occlusal','incisal','mesial','distal','buccal','labial','lingual','palatal','whole')),
  price numeric(12,2) NOT NULL CHECK (price > 0),
  currency text NOT NULL CHECK (currency = 'PKR'),
  request_id uuid NOT NULL,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  completed_at timestamptz,
  completed_by uuid,
  completion_encounter_id uuid REFERENCES public.encounters(id),
  completion_decision_id bigint,
  invoice_id uuid UNIQUE REFERENCES public.invoices(id),
  invoice_line_id uuid UNIQUE REFERENCES public.invoice_lines(id),
  recall_due date,
  recall_owner_id uuid,
  recall_completed_at timestamptz,
  recall_completed_by uuid,
  UNIQUE (organization_id, request_id),
  CHECK (num_nonnulls(completed_at, completed_by, completion_encounter_id, completion_decision_id) IN (0,4)),
  CHECK ((invoice_id IS NULL) = (invoice_line_id IS NULL)),
  CHECK ((recall_due IS NULL) = (recall_owner_id IS NULL)),
  CHECK ((recall_completed_at IS NULL) = (recall_completed_by IS NULL))
);
CREATE INDEX dental_stages_billing_idx
  ON public.dental_stages(organization_id, completed_at DESC,id) WHERE completed_at IS NOT NULL;
CREATE INDEX dental_stages_patient_facility_idx
  ON public.dental_stages(patient_id, organization_id, created_at DESC);

-- A portal relationship and permission to manage data-sharing consents do not
-- establish treatment authority. A facility verifies this purpose separately.
CREATE TABLE public.dental_guardian_authorizations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  relationship_id uuid NOT NULL REFERENCES public.patient_relationships(id),
  verified_by uuid NOT NULL,
  verified_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  expires_at timestamptz NOT NULL,
  revoked_at timestamptz,
  revoked_by uuid,
  CHECK (expires_at > verified_at),
  CHECK ((revoked_at IS NULL) = (revoked_by IS NULL))
);
CREATE UNIQUE INDEX dental_guardian_one_unrevoked_idx
  ON public.dental_guardian_authorizations(organization_id, relationship_id)
  WHERE revoked_at IS NULL;

CREATE TABLE public.dental_stage_decisions (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  stage_id uuid NOT NULL REFERENCES public.dental_stages(id),
  decision text NOT NULL CHECK (decision IN ('approved','declined','withdrawn')),
  decided_by uuid NOT NULL,
  authority_id uuid REFERENCES public.dental_guardian_authorizations(id),
  decided_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(stage_id, id)
);
ALTER TABLE public.dental_stages ADD CONSTRAINT dental_stage_completion_decision_fk
  FOREIGN KEY (id, completion_decision_id) REFERENCES public.dental_stage_decisions(stage_id, id);

ALTER TABLE public.dental_stages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.dental_guardian_authorizations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.dental_stage_decisions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.dental_stages, public.dental_guardian_authorizations,
  public.dental_stage_decisions FROM PUBLIC, anon, authenticated;

CREATE TRIGGER dental_stage_write_gate
  BEFORE INSERT OR UPDATE ON public.dental_stages
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();
CREATE TRIGGER dental_guardian_write_gate
  BEFORE INSERT OR UPDATE ON public.dental_guardian_authorizations
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

CREATE FUNCTION authz.dental_treating_practitioner(p_organization_id uuid, p_encounter_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT authz.is_active(auth.uid())
    AND authz.has_facility_access(p_organization_id)
    AND authz.has_permission('dental.stage.write', p_organization_id)
    AND EXISTS (
      SELECT 1 FROM public.encounters e
      JOIN public.practitioners pr ON pr.user_id = auth.uid() AND pr.active
      JOIN public.patients p ON p.id = e.patient_id
      WHERE e.id = p_encounter_id AND e.organization_id = p_organization_id
        AND e.status = 'in-progress'
        AND (e.practitioner_id = pr.id
          OR (e.practitioner_id IS NULL AND e.recorded_by = pr.user_id))
        AND p.merged_into IS NULL
    );
$$;

CREATE FUNCTION authz.dental_guardian_id(p_organization_id uuid, p_patient_id uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT a.id
  FROM public.dental_guardian_authorizations a
  JOIN public.patient_relationships r ON r.id = a.relationship_id
  JOIN public.patients p ON p.id = r.patient_id AND p.merged_into IS NULL
  WHERE a.organization_id = p_organization_id AND r.patient_id = p_patient_id
    AND r.proxy_user_id = auth.uid() AND r.status = 'active'
    AND a.revoked_at IS NULL AND a.expires_at > statement_timestamp()
  LIMIT 1;
$$;

CREATE FUNCTION authz.dental_stage_projection(p_stage public.dental_stages)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'id', p_stage.id, 'organization_id', p_stage.organization_id,
    'patient_id', p_stage.patient_id, 'encounter_id', p_stage.encounter_id,
    'tooth', p_stage.tooth, 'surface', p_stage.surface,
    'service_id', p_stage.service_id, 'service_label', p_stage.service_label,
    'price', p_stage.price, 'currency', p_stage.currency,
    'decision', COALESCE((
      SELECT decision FROM public.dental_stage_decisions WHERE stage_id = p_stage.id
      ORDER BY id DESC LIMIT 1
    ), 'pending'),
    'decision_id', (
      SELECT id::text FROM public.dental_stage_decisions WHERE stage_id = p_stage.id
      ORDER BY id DESC LIMIT 1
    ),
    'completed_at', p_stage.completed_at, 'invoice_id', p_stage.invoice_id,
    'recall_due', p_stage.recall_due, 'recall_owner_id', p_stage.recall_owner_id,
    'recall_completed_at', p_stage.recall_completed_at
  );
$$;

-- Audit writes at the row boundary without copying tooth, treatment or quote
-- into the wider audit store. The parent stage indexes decision history.
CREATE FUNCTION authz.audit_dental_row()
RETURNS trigger LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_id uuid;
  v_organization_id uuid;
  v_operation text;
BEGIN
  IF TG_TABLE_NAME = 'dental_stage_decisions' THEN
    v_id := COALESCE(NEW.stage_id,OLD.stage_id);
    SELECT organization_id INTO v_organization_id FROM public.dental_stages WHERE id = v_id;
    v_operation := 'dental_stage_decision';
  ELSE
    v_id := COALESCE(NEW.id,OLD.id);
    v_organization_id := COALESCE(NEW.organization_id,OLD.organization_id);
    IF TG_TABLE_NAME = 'dental_guardian_authorizations' THEN
      v_operation := CASE TG_OP WHEN 'INSERT' THEN 'verify_dental_guardian'
        WHEN 'UPDATE' THEN 'revoke_dental_guardian' ELSE 'delete_dental_guardian' END;
    ELSIF TG_OP = 'INSERT' THEN
      v_operation := 'propose_dental_stage';
    ELSIF TG_OP = 'DELETE' THEN
      v_operation := 'delete_dental_stage';
    ELSE
      v_operation := CASE
        WHEN OLD.completed_at IS DISTINCT FROM NEW.completed_at THEN 'sign_dental_completion'
        WHEN OLD.invoice_id IS DISTINCT FROM NEW.invoice_id THEN 'bill_dental_stage'
        WHEN OLD.recall_completed_at IS DISTINCT FROM NEW.recall_completed_at THEN 'close_dental_recall'
        ELSE 'update_dental_stage'
      END;
    END IF;
  END IF;
  INSERT INTO authz.audit_log(actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (auth.uid(), authz.current_role_at(v_organization_id), TG_TABLE_NAME, v_id, TG_OP,
          jsonb_build_object('op', v_operation, 'organization_id', v_organization_id));
  RETURN COALESCE(NEW,OLD);
END;
$$;
CREATE TRIGGER dental_stage_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.dental_stages
  FOR EACH ROW EXECUTE FUNCTION authz.audit_dental_row();
CREATE TRIGGER dental_guardian_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.dental_guardian_authorizations
  FOR EACH ROW EXECUTE FUNCTION authz.audit_dental_row();
CREATE TRIGGER dental_decision_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.dental_stage_decisions
  FOR EACH ROW EXECUTE FUNCTION authz.audit_dental_row();

CREATE FUNCTION public.api_verify_dental_guardian(
  p_organization_id uuid, p_relationship_id uuid, p_encounter_id uuid, p_expires_at timestamptz
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_authority uuid;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE
     OR authz.has_facility_access(p_organization_id) IS NOT TRUE
     OR authz.has_permission('dental.guardian.verify', p_organization_id) IS NOT TRUE
     OR NOT EXISTS (
      SELECT 1 FROM public.patient_relationships r
      JOIN public.patients p ON p.id = r.patient_id AND p.merged_into IS NULL
      JOIN public.encounters e ON e.patient_id = r.patient_id
      WHERE r.id = p_relationship_id AND r.status = 'active'
        AND r.relationship IN ('child','guardian') AND r.proxy_user_id <> auth.uid()
        AND e.id = p_encounter_id AND e.organization_id = p_organization_id AND e.status = 'in-progress'
    ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF authz.dental_enabled(p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'dental_not_enabled' USING ERRCODE = 'P0001';
  END IF;
  IF p_expires_at IS NULL OR p_expires_at <= clock_timestamp() THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.dental_guardian_authorizations
    SET revoked_at = clock_timestamp(), revoked_by = auth.uid()
  WHERE organization_id = p_organization_id AND relationship_id = p_relationship_id
    AND revoked_at IS NULL;
  INSERT INTO public.dental_guardian_authorizations(organization_id, relationship_id, verified_by, expires_at)
  VALUES(p_organization_id, p_relationship_id, auth.uid(), p_expires_at)
  RETURNING id INTO v_authority;
  RETURN jsonb_build_object('ok',true,'authority_id',v_authority);
END;
$$;

CREATE FUNCTION public.api_revoke_dental_guardian(p_organization_id uuid, p_authority_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE
     OR authz.has_facility_access(p_organization_id) IS NOT TRUE
     OR authz.has_permission('dental.guardian.verify', p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  UPDATE public.dental_guardian_authorizations
  SET revoked_at = clock_timestamp(), revoked_by = auth.uid()
  WHERE organization_id = p_organization_id AND id = p_authority_id AND revoked_at IS NULL;
  RETURN jsonb_build_object('ok',true);
END;
$$;

CREATE FUNCTION public.api_create_dental_stage(
  p_organization_id uuid, p_encounter_id uuid, p_service_id uuid, p_tooth text,
  p_surface text, p_recall_due date, p_request_id uuid
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_patient uuid;
  v_stage public.dental_stages;
  v_service public.service_catalog;
BEGIN
  IF authz.dental_treating_practitioner(p_organization_id, p_encounter_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_request_id IS NULL OR p_tooth IS NULL OR p_tooth !~ '^([1-4][1-8]|[5-8][1-5])$'
     OR p_surface IS NULL OR p_surface NOT IN
        ('occlusal','incisal','mesial','distal','buccal','labial','lingual','palatal','whole')
     OR p_recall_due < current_date THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  SELECT e.patient_id INTO v_patient FROM public.encounters e
    WHERE e.id = p_encounter_id AND e.status = 'in-progress' FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'encounter_not_editable' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_stage FROM public.dental_stages
  WHERE organization_id = p_organization_id AND request_id = p_request_id;
  IF NOT FOUND THEN
    IF authz.dental_enabled(p_organization_id) IS NOT TRUE THEN
      RAISE EXCEPTION 'dental_not_enabled' USING ERRCODE = 'P0001';
    END IF;
    SELECT * INTO v_service FROM public.service_catalog
    WHERE id = p_service_id AND organization_id = p_organization_id AND active
      AND category = 'procedure' AND currency = 'PKR' AND unit_price > 0;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'service_not_available' USING ERRCODE = 'P0001';
    END IF;
    INSERT INTO public.dental_stages(
      organization_id, patient_id, encounter_id, service_id, service_label, tooth, surface,
      price, currency, request_id, created_by, recall_due, recall_owner_id
    )
    VALUES(p_organization_id, v_patient, p_encounter_id, v_service.id, v_service.display,
      p_tooth, p_surface, v_service.unit_price, v_service.currency, p_request_id, auth.uid(),
      p_recall_due, CASE WHEN p_recall_due IS NOT NULL THEN auth.uid() END)
    ON CONFLICT (organization_id, request_id) DO NOTHING RETURNING * INTO v_stage;
    IF NOT FOUND THEN
      SELECT * INTO v_stage FROM public.dental_stages
      WHERE organization_id = p_organization_id AND request_id = p_request_id;
    END IF;
  END IF;
  IF v_stage.created_by <> auth.uid() OR v_stage.encounter_id <> p_encounter_id
     OR v_stage.service_id IS DISTINCT FROM p_service_id
     OR v_stage.tooth <> p_tooth OR v_stage.surface <> p_surface
     OR v_stage.recall_due IS DISTINCT FROM p_recall_due THEN
    RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
  END IF;
  RETURN jsonb_build_object('ok',true,'stage_id',v_stage.id);
END;
$$;

CREATE FUNCTION public.api_decide_dental_stage(
  p_organization_id uuid, p_stage_id uuid, p_decision text,
  p_expected_decision_id bigint DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_stage public.dental_stages;
  v_prior public.dental_stage_decisions;
  v_authority uuid;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  SELECT s.* INTO v_stage FROM public.dental_stages s
  WHERE s.id = p_stage_id AND s.organization_id = p_organization_id
    AND EXISTS (SELECT 1 FROM public.patients p WHERE p.id = s.patient_id AND p.merged_into IS NULL)
    AND (authz.is_patient_self(s.patient_id) OR authz.dental_guardian_id(s.organization_id,s.patient_id) IS NOT NULL)
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF authz.is_patient_self(v_stage.patient_id) IS NOT TRUE THEN
    SELECT a.id INTO v_authority
      FROM public.dental_guardian_authorizations a
      JOIN public.patient_relationships r ON r.id = a.relationship_id
      WHERE a.id = authz.dental_guardian_id(p_organization_id,v_stage.patient_id)
        AND a.revoked_at IS NULL AND a.expires_at > clock_timestamp() AND r.status = 'active'
      FOR SHARE OF a,r;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  IF p_decision IS NULL OR p_decision NOT IN ('approved','declined','withdrawn') THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_prior FROM public.dental_stage_decisions
    WHERE stage_id = p_stage_id ORDER BY id DESC LIMIT 1;
  IF v_stage.completed_at IS NOT NULL THEN
    RAISE EXCEPTION 'stage_completed' USING ERRCODE = 'P0001';
  END IF;
  IF v_prior.decision = p_decision AND v_prior.decided_by = auth.uid()
     AND v_prior.authority_id IS NOT DISTINCT FROM v_authority THEN
    RETURN jsonb_build_object('ok',true,'stage_id',p_stage_id,'decision',p_decision);
  END IF;
  IF v_prior.id IS DISTINCT FROM p_expected_decision_id THEN
    RAISE EXCEPTION 'stale_dental_decision' USING ERRCODE = 'P0001';
  END IF;
  IF p_decision = 'withdrawn' AND v_prior.decision IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION 'no_approval_to_withdraw' USING ERRCODE = 'P0001';
  END IF;
  -- A proxy cannot override a decision made by the patient on their own account.
  IF v_authority IS NOT NULL AND v_prior.id IS NOT NULL AND v_prior.authority_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  -- Decisions are keyed to the stage instead of duplicating the organization.
  -- Resolve the exact owning facility for its write gate, including patient actors.
  IF EXISTS (
    SELECT 1 FROM public.facility_freezes f WHERE f.organization_id = v_stage.organization_id AND f.frozen
  ) THEN
    RAISE EXCEPTION 'facility_frozen' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('db_write', 240, 60);
  INSERT INTO public.dental_stage_decisions(stage_id, decision, decided_by, authority_id)
  VALUES(p_stage_id,p_decision,auth.uid(),v_authority);
  RETURN jsonb_build_object('ok',true,'stage_id',p_stage_id,'decision',p_decision);
END;
$$;

CREATE FUNCTION public.api_complete_dental_stage(
  p_organization_id uuid, p_stage_id uuid, p_completion_encounter_id uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_stage public.dental_stages;
  v_visit uuid;
  v_decision public.dental_stage_decisions;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE
     OR authz.has_facility_access(p_organization_id) IS NOT TRUE
     OR authz.has_permission('dental.stage.write', p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT s.* INTO v_stage FROM public.dental_stages s
  WHERE s.id = p_stage_id AND s.organization_id = p_organization_id
    AND EXISTS (
      SELECT 1 FROM public.encounters e
      WHERE e.id = COALESCE(p_completion_encounter_id,s.encounter_id)
        AND e.patient_id = s.patient_id
        AND (
          authz.dental_treating_practitioner(p_organization_id,e.id)
          OR (s.completed_by = auth.uid() AND s.completion_encounter_id = e.id)
        )
    )
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  v_visit := COALESCE(p_completion_encounter_id,v_stage.encounter_id);
  IF v_stage.completed_at IS NOT NULL THEN
    IF v_stage.completed_by = auth.uid() AND v_stage.completion_encounter_id = v_visit THEN
      RETURN jsonb_build_object('ok',true,'stage_id',p_stage_id);
    END IF;
    RAISE EXCEPTION 'stage_completed' USING ERRCODE = 'P0001';
  END IF;
  PERFORM 1 FROM public.encounters WHERE id = v_visit AND status = 'in-progress' FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'encounter_not_editable' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_decision FROM public.dental_stage_decisions
    WHERE stage_id = p_stage_id ORDER BY id DESC LIMIT 1;
  IF v_decision.decision IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION 'approval_required' USING ERRCODE = 'P0001';
  END IF;
  IF v_decision.authority_id IS NOT NULL THEN
    PERFORM 1 FROM public.dental_guardian_authorizations a
    JOIN public.patient_relationships r ON r.id = a.relationship_id
    WHERE a.id = v_decision.authority_id AND a.revoked_at IS NULL
      AND a.expires_at > clock_timestamp() AND r.status = 'active'
      AND r.patient_id = v_stage.patient_id AND r.proxy_user_id = v_decision.decided_by
    FOR SHARE OF a,r;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'approval_required' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    PERFORM 1 FROM public.patients p WHERE p.id = v_stage.patient_id
      AND p.merged_into IS NULL AND p.user_id = v_decision.decided_by FOR SHARE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'approval_required' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  UPDATE public.dental_stages SET completed_at = clock_timestamp(), completed_by = auth.uid(),
    completion_encounter_id = v_visit, completion_decision_id = v_decision.id,
    recall_owner_id = CASE WHEN recall_due IS NOT NULL THEN auth.uid() END
  WHERE id = p_stage_id;
  RETURN jsonb_build_object('ok',true,'stage_id',p_stage_id);
END;
$$;

-- The cashier posts once through the existing billing APIs. A dedicated draft is
-- created for this stage and receives the agreed price, even if the catalog changed.
CREATE FUNCTION public.api_bill_dental_stage(p_organization_id uuid, p_stage_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_stage public.dental_stages;
  v_invoice_id uuid;
  v_line_id uuid;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE
     OR authz.has_facility_access(p_organization_id) IS NOT TRUE
     OR authz.has_permission('billing.manage',p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_stage FROM public.dental_stages
    WHERE id = p_stage_id AND organization_id = p_organization_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_stage.completed_at IS NULL THEN
    RAISE EXCEPTION 'stage_not_completed' USING ERRCODE = 'P0001';
  END IF;
  IF v_stage.invoice_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok',true,'invoice_id',v_stage.invoice_id,'invoice_line_id',v_stage.invoice_line_id);
  END IF;
  v_invoice_id := (public.api_create_invoice(
    v_stage.patient_id, p_organization_id, v_stage.completion_encounter_id, NULL
  ) ->> 'id')::uuid;
  v_line_id := (public.api_add_invoice_line(
    v_invoice_id, 1, v_stage.service_id, v_stage.service_label, v_stage.price
  ) ->> 'id')::uuid;
  IF v_line_id IS NULL THEN
    RAISE EXCEPTION 'charge_failed' USING ERRCODE = 'P0001';
  END IF;
  UPDATE public.dental_stages SET invoice_id = v_invoice_id, invoice_line_id = v_line_id WHERE id = p_stage_id;
  RETURN jsonb_build_object('ok',true,'invoice_id',v_invoice_id,'invoice_line_id',v_line_id);
END;
$$;

CREATE FUNCTION public.api_close_dental_recall(p_organization_id uuid, p_stage_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE
     OR authz.has_facility_access(p_organization_id) IS NOT TRUE
     OR authz.has_permission('dental.stage.write',p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  UPDATE public.dental_stages SET recall_completed_at = clock_timestamp(), recall_completed_by = auth.uid()
  WHERE id = p_stage_id AND organization_id = p_organization_id AND recall_owner_id = auth.uid()
    AND completed_at IS NOT NULL AND recall_completed_at IS NULL;
  IF FOUND THEN
    RETURN jsonb_build_object('ok',true,'stage_id',p_stage_id);
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.dental_stages WHERE id = p_stage_id AND organization_id = p_organization_id
      AND recall_owner_id = auth.uid() AND completed_at IS NOT NULL AND recall_completed_at IS NOT NULL
  ) THEN
    RETURN jsonb_build_object('ok',true,'stage_id',p_stage_id);
  END IF;
  RAISE EXCEPTION 'recall_not_available' USING ERRCODE = 'P0001';
END;
$$;

CREATE FUNCTION public.api_list_dental_stages(p_organization_id uuid,p_patient_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_patient_access boolean;
  v_clinical_access boolean;
  v_billing_access boolean;
  v_clinician boolean;
  v_rows jsonb;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE OR p_organization_id IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.patients WHERE id = p_patient_id AND merged_into IS NULL) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  v_patient_access := authz.is_patient_self(p_patient_id)
    OR authz.dental_guardian_id(p_organization_id,p_patient_id) IS NOT NULL;
  v_billing_access := authz.has_facility_access(p_organization_id)
    AND authz.has_permission('billing.manage', p_organization_id);
  v_clinician := authz.has_facility_access(p_organization_id)
    AND authz.has_permission('dental.stage.write',p_organization_id)
    AND EXISTS (SELECT 1 FROM public.practitioners pr WHERE pr.user_id = auth.uid() AND pr.active);
  v_clinical_access := v_clinician AND EXISTS (
      SELECT 1 FROM public.encounters e
      WHERE e.patient_id = p_patient_id AND authz.dental_treating_practitioner(p_organization_id,e.id)
    );
  IF NOT (v_patient_access OR v_billing_access OR v_clinical_access OR (v_clinician AND EXISTS (
    SELECT 1 FROM public.dental_stages
    WHERE organization_id = p_organization_id AND patient_id = p_patient_id
      AND auth.uid() IN (created_by, completed_by)
  ))) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF v_patient_access THEN
    PERFORM authz.rate_limit('patient_self_read', 300, 3600);
  ELSIF v_clinician THEN
    PERFORM authz.rate_limit('clinical_read', 600, 3600);
  ELSE
    PERFORM authz.rate_limit('staff_inbox', 600, 3600);
  END IF;
  SELECT COALESCE(jsonb_agg(
    CASE WHEN v_clinical_access OR (v_clinician AND auth.uid() IN (s.created_by, s.completed_by))
      THEN authz.dental_stage_projection(s)
    WHEN v_patient_access THEN authz.dental_stage_projection(s) - 'recall_owner_id'
    ELSE authz.dental_stage_projection(s) - ARRAY['tooth','surface','decision','decision_id','recall_due',
        'recall_owner_id','recall_completed_at'] END
    ORDER BY s.created_at,s.id
  ), '[]'::jsonb) INTO v_rows
  FROM public.dental_stages s WHERE s.organization_id = p_organization_id AND s.patient_id = p_patient_id
    AND (v_patient_access OR v_clinical_access
         OR (v_clinician AND auth.uid() IN (s.created_by,s.completed_by))
         OR (v_billing_access AND s.completed_at IS NOT NULL));
  INSERT INTO authz.audit_log(actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES(auth.uid(),authz.current_role_at(p_organization_id),'patients',p_patient_id,'READ',
    jsonb_build_object('op','list_dental_stages','organization_id',p_organization_id));
  RETURN jsonb_build_object('ok',true,'stages',v_rows);
END;
$$;

CREATE FUNCTION public.api_list_dental_billable_stages(p_organization_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_rows jsonb;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE OR p_organization_id IS NULL
     OR authz.has_facility_access(p_organization_id) IS NOT TRUE
     OR authz.has_permission('billing.manage',p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('staff_inbox', 600, 3600);
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', s.id, 'patient_id', s.patient_id, 'patient_name', btrim(concat_ws(' ',p.given_name,p.family_name)),
    'service_label', s.service_label, 'price', s.price, 'currency', s.currency,
    'completed_at', s.completed_at, 'invoice_id', s.invoice_id
  ) ORDER BY s.completed_at DESC,s.id), '[]'::jsonb)
  INTO v_rows FROM (
    SELECT * FROM public.dental_stages
    WHERE organization_id = p_organization_id AND completed_at IS NOT NULL
    ORDER BY (invoice_id IS NULL) DESC, completed_at DESC,id LIMIT 100
  ) s JOIN public.patients p ON p.id = s.patient_id;
  INSERT INTO authz.audit_log(actor_uid, actor_role, table_name, action, new_data)
  VALUES(auth.uid(),authz.current_role_at(p_organization_id),'dental_stages','READ',
    jsonb_build_object('op','list_dental_billable_stages','organization_id',p_organization_id));
  RETURN jsonb_build_object('ok',true,'stages',v_rows);
END;
$$;

CREATE FUNCTION public.api_list_my_dental_stages()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_rows jsonb;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('patient_self_read', 300, 3600);
  SELECT COALESCE(jsonb_agg(
    (authz.dental_stage_projection(s) - 'recall_owner_id') || jsonb_build_object(
      'patient_name', btrim(concat_ws(' ',p.given_name,p.family_name)), 'organization_name', f.name
    ) ORDER BY s.created_at,s.id
  ), '[]'::jsonb)
  INTO v_rows
  FROM public.dental_stages s
  JOIN public.patients p ON p.id = s.patient_id AND p.merged_into IS NULL
  JOIN public.facilities f ON f.id = s.organization_id
  WHERE p.user_id = auth.uid() OR authz.dental_guardian_id(s.organization_id,s.patient_id) IS NOT NULL;
  INSERT INTO authz.audit_log(actor_uid, actor_role, table_name, action, new_data)
  VALUES(auth.uid(),authz.current_role_at(NULL),'dental_stages','READ',
    jsonb_build_object('op','list_my_dental_stages'));
  RETURN jsonb_build_object('ok',true,'stages',v_rows);
END;
$$;

REVOKE ALL ON FUNCTION authz.dental_treating_practitioner(uuid,uuid),
  authz.dental_guardian_id(uuid,uuid), authz.dental_stage_projection(public.dental_stages),
  authz.audit_dental_row() FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.api_verify_dental_guardian(uuid,uuid,uuid,timestamptz),
  public.api_revoke_dental_guardian(uuid,uuid),
  public.api_create_dental_stage(uuid,uuid,uuid,text,text,date,uuid),
  public.api_decide_dental_stage(uuid,uuid,text,bigint), public.api_complete_dental_stage(uuid,uuid,uuid),
  public.api_bill_dental_stage(uuid,uuid), public.api_close_dental_recall(uuid,uuid),
  public.api_list_dental_stages(uuid,uuid), public.api_list_my_dental_stages(),
  public.api_list_dental_billable_stages(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_verify_dental_guardian(uuid,uuid,uuid,timestamptz),
  public.api_revoke_dental_guardian(uuid,uuid),
  public.api_create_dental_stage(uuid,uuid,uuid,text,text,date,uuid),
  public.api_decide_dental_stage(uuid,uuid,text,bigint), public.api_complete_dental_stage(uuid,uuid,uuid),
  public.api_bill_dental_stage(uuid,uuid), public.api_close_dental_recall(uuid,uuid),
  public.api_list_dental_stages(uuid,uuid), public.api_list_my_dental_stages(),
  public.api_list_dental_billable_stages(uuid) TO authenticated;
