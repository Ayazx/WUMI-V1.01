-- BATCH-01 Security Gates & Hardening (BUG-02, BUG-03, BUG-04, BUG-07 SQL, BUG-08).
-- Monotonic migration on top of 20261126000201.

-- ============================================================================
-- BUG-02: REVOKE PUBLIC/anon EXECUTE on authenticated billing/rails/encounter
--         RPCs and internal authz.* helpers (WUMI-CON-001 DB-09).
-- ============================================================================
REVOKE ALL ON FUNCTION public.api_create_invoice(uuid, uuid, uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_add_invoice_line(uuid, numeric, uuid, text, numeric) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_issue_invoice(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_void_invoice(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_record_payment(uuid, numeric, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_list_invoices(uuid, text, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_get_invoice(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_list_service_catalog(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_get_rails_ledger(uuid, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_list_patient_encounters(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.api_create_invoice(uuid, uuid, uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_add_invoice_line(uuid, numeric, uuid, text, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_issue_invoice(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_void_invoice(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_record_payment(uuid, numeric, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_list_invoices(uuid, text, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_get_invoice(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_list_service_catalog(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_get_rails_ledger(uuid, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_list_patient_encounters(uuid) TO authenticated;

REVOKE ALL ON FUNCTION authz.accrue_rail_fee(uuid) FROM PUBLIC, anon, authenticated;

DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS sig
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'authz'
       AND p.prokind = 'f'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', r.sig);
  END LOOP;
END;
$$;

-- ============================================================================
-- BUG-03: DB-11 authority-check-FIRST (no pre-authz FOR UPDATE or *_not_found
--         oracles) + api_list_unmapped_units permission gate + dashboard
--         capabilities reception alignment.
-- ============================================================================
CREATE OR REPLACE FUNCTION public.api_record_payment(
  p_invoice_id uuid,
  p_amount numeric,
  p_method text,
  p_reference text default null,
  p_idempotency_key text default null
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $fn$
DECLARE
  v_uid         uuid;
  v_invoice     public.invoices;
  v_payment     public.payments;
  v_existing    public.payments;
  v_outstanding numeric(12, 2);
  v_rail        public.rails_entries;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Authority check BEFORE acquiring FOR UPDATE or distinguishing missing vs cross-tenant.
  SELECT * INTO v_invoice FROM public.invoices WHERE id = p_invoice_id;
  IF v_invoice.id IS NULL
     OR NOT (SELECT authz.has_permission('billing.manage', v_invoice.organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_invoice FROM public.invoices WHERE id = p_invoice_id FOR UPDATE;

  IF p_idempotency_key IS NOT NULL THEN
    SELECT * INTO v_existing
      FROM public.payments
     WHERE organization_id = v_invoice.organization_id
       AND idempotency_key = p_idempotency_key;

    IF v_existing.id IS NOT NULL THEN
      IF v_existing.invoice_id <> p_invoice_id OR v_existing.amount <> p_amount THEN
        RAISE EXCEPTION 'idempotency_key_reused' USING ERRCODE = 'P0001';
      END IF;
      RETURN jsonb_build_object(
        'recorded', true, 'replayed', true,
        'id', v_existing.id, 'invoice_id', v_existing.invoice_id,
        'amount', v_existing.amount,
        'amount_paid', v_invoice.amount_paid,
        'outstanding', v_invoice.total - v_invoice.amount_paid,
        'status', v_invoice.status);
    END IF;
  END IF;

  IF v_invoice.status IN ('draft', 'void') THEN
    RETURN jsonb_build_object('recorded', false, 'reason', 'invoice_not_payable', 'status', v_invoice.status);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'invalid_amount' USING ERRCODE = 'P0001';
  END IF;

  v_outstanding := v_invoice.total - v_invoice.amount_paid;
  IF p_amount > v_outstanding THEN
    RETURN jsonb_build_object('recorded', false, 'reason', 'exceeds_outstanding',
                              'outstanding', v_outstanding);
  END IF;

  INSERT INTO public.payments (invoice_id, organization_id, amount, method, reference, received_by, idempotency_key)
  VALUES (p_invoice_id, v_invoice.organization_id, p_amount, p_method, p_reference, v_uid, p_idempotency_key)
  RETURNING * INTO v_payment;

  UPDATE public.invoices
     SET amount_paid = amount_paid + p_amount, updated_at = now()
   WHERE id = p_invoice_id
  RETURNING * INTO v_invoice;

  UPDATE public.invoices
     SET status = authz.invoice_status_for(v_invoice), updated_at = now()
   WHERE id = p_invoice_id
  RETURNING * INTO v_invoice;

  v_rail := authz.accrue_rail_fee(v_payment.id);

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(v_invoice.organization_id)), 'payments', v_payment.id,
          'INSERT', jsonb_build_object('op', 'record_payment', 'invoice_id', p_invoice_id,
                                       'amount', p_amount, 'method', p_method,
                                       'idempotency_key', p_idempotency_key,
                                       'rail_fee', v_rail.fee_amount));

  RETURN jsonb_build_object('recorded', true, 'id', v_payment.id, 'invoice_id', p_invoice_id,
                            'amount', p_amount, 'amount_paid', v_invoice.amount_paid,
                            'outstanding', v_invoice.total - v_invoice.amount_paid,
                            'status', v_invoice.status,
                            'rail_fee', v_rail.fee_amount);
END;
$fn$;

CREATE OR REPLACE FUNCTION public.api_void_invoice(
  p_invoice_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $fn$
DECLARE
  v_uid     uuid;
  v_invoice public.invoices;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_invoice FROM public.invoices WHERE id = p_invoice_id;
  IF v_invoice.id IS NULL
     OR NOT (SELECT authz.has_permission('billing.manage', v_invoice.organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF v_invoice.status = 'void' THEN
    RETURN jsonb_build_object('voided', false, 'reason', 'already_void');
  END IF;
  IF v_invoice.amount_paid > 0 THEN
    RETURN jsonb_build_object('voided', false, 'reason', 'has_payments');
  END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.invoices
     SET status = 'void', voided_at = now(), void_reason = btrim(p_reason), updated_at = now()
   WHERE id = p_invoice_id
  RETURNING * INTO v_invoice;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(v_invoice.organization_id)), 'invoices', v_invoice.id,
          'UPDATE', jsonb_build_object('op', 'void_invoice', 'reason', v_invoice.void_reason));

  RETURN jsonb_build_object('voided', true, 'id', v_invoice.id, 'status', v_invoice.status);
END;
$fn$;

CREATE OR REPLACE FUNCTION public.api_get_invoice(p_invoice_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path TO ''
AS $fn$
DECLARE
  v_uid      uuid;
  v_invoice  public.invoices;
  v_lines    jsonb;
  v_payments jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  SELECT * INTO v_invoice FROM public.invoices WHERE id = p_invoice_id;
  IF v_invoice.id IS NULL OR NOT (
    (SELECT authz.has_permission('billing.manage', v_invoice.organization_id))
    OR (SELECT authz.has_facility_access(v_invoice.organization_id))
    OR (SELECT authz.is_patient_self(v_invoice.patient_id))
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'id', l.id, 'description', l.description, 'quantity', l.quantity,
           'unit_price', l.unit_price, 'amount', l.amount, 'service_id', l.service_id
         ) ORDER BY l.created_at), '[]'::jsonb)
    INTO v_lines
    FROM public.invoice_lines l WHERE l.invoice_id = p_invoice_id;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'id', pay.id, 'amount', pay.amount, 'method', pay.method,
           'reference', pay.reference, 'received_at', pay.received_at
         ) ORDER BY pay.received_at), '[]'::jsonb)
    INTO v_payments
    FROM public.payments pay WHERE pay.invoice_id = p_invoice_id;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(v_invoice.organization_id)), 'invoices', p_invoice_id,
          'READ', jsonb_build_object('op', 'get_invoice'));

  RETURN jsonb_build_object(
    'id', v_invoice.id, 'number', v_invoice.number, 'status', v_invoice.status,
    'patient_id', v_invoice.patient_id, 'organization_id', v_invoice.organization_id,
    'encounter_id', v_invoice.encounter_id, 'appointment_id', v_invoice.appointment_id,
    'currency', v_invoice.currency, 'subtotal', v_invoice.subtotal, 'total', v_invoice.total,
    'amount_paid', v_invoice.amount_paid, 'outstanding', v_invoice.total - v_invoice.amount_paid,
    'issued_at', v_invoice.issued_at, 'voided_at', v_invoice.voided_at,
    'void_reason', v_invoice.void_reason,
    'lines', v_lines, 'payments', v_payments);
END;
$fn$;

CREATE OR REPLACE FUNCTION public.api_change_membership_role(
  p_membership_id uuid,
  p_role          text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_fm  public.facility_memberships;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_fm FROM public.facility_memberships WHERE id = p_membership_id;
  IF NOT FOUND OR NOT authz.has_permission('staff.manage', v_fm.facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF NOT authz.is_known_role(p_role) THEN
    RAISE EXCEPTION 'unknown_role' USING ERRCODE = 'P0001';
  END IF;

  IF v_fm.user_id = v_uid THEN
    RAISE EXCEPTION 'cannot_change_own_role' USING ERRCODE = 'P0001';
  END IF;

  IF p_role = 'super_admin' AND authz.current_role_at(NULL) IS DISTINCT FROM 'super_admin' THEN
    RAISE EXCEPTION 'cannot_grant_super_admin' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.facility_memberships SET role = p_role WHERE id = p_membership_id;

  RETURN jsonb_build_object('membership_id', p_membership_id, 'role', p_role);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_end_membership(
  p_membership_id uuid,
  p_reason        text DEFAULT 'ended_by_administrator'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_fm  public.facility_memberships;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_fm FROM public.facility_memberships WHERE id = p_membership_id;
  IF NOT FOUND OR NOT authz.has_permission('staff.manage', v_fm.facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF v_fm.user_id = v_uid THEN
    RAISE EXCEPTION 'cannot_end_own_membership' USING ERRCODE = 'P0001';
  END IF;

  DELETE FROM public.facility_memberships WHERE id = p_membership_id;

  INSERT INTO public.membership_history
    (membership_id, user_id, facility_id, role, valid_from, valid_until, ended_at, ended_reason, ended_by)
  VALUES
    (v_fm.id, v_fm.user_id, v_fm.facility_id, v_fm.role, v_fm.valid_from, v_fm.valid_until,
     now(), p_reason, v_uid);

  RETURN jsonb_build_object('membership_id', p_membership_id, 'ended', true);
END;
$$;

DROP FUNCTION IF EXISTS public.api_get_encounter_visit_unbudgeted(uuid);

CREATE OR REPLACE FUNCTION public.api_get_encounter_visit(p_encounter_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid         uuid := (SELECT auth.uid());
  v_e           public.encounters;
  v_out         jsonb;
  v_author_only boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  SELECT * INTO v_e FROM public.encounters WHERE id = p_encounter_id;
  IF NOT FOUND OR NOT (authz.has_patient_access(v_e.patient_id) OR authz.authored_encounter(p_encounter_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_author_only := authz.authored_encounter(p_encounter_id)
                   AND NOT authz.has_patient_access(v_e.patient_id);

  SELECT jsonb_build_object(
    'id',           v_e.id,
    'patient_id',   v_e.patient_id,
    'status',       v_e.status,
    'class',        v_e.class_code,
    'period_start', v_e.period_start,
    'period_end',   v_e.period_end,
    'diagnosis',    v_e.diagnosis_display,
    'note',         authz.decrypt_phi(v_e.note_cipher),
    'reason',       authz.decrypt_phi(v_e.reason_narrative_cipher),
    'recorded_by',  v_e.recorded_by,
    'is_author',    v_e.recorded_by = v_uid,
    'observations', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
               'code_system', o.code_system, 'code', o.code_code, 'display', o.code_display,
               'value_quantity', o.value_quantity, 'value_unit', o.value_unit,
               'value_string', o.value_string, 'interpretation', o.interpretation,
               'effective_time', o.effective_time) ORDER BY o.effective_time), '[]'::jsonb)
        FROM public.observations o
       WHERE o.encounter_id = p_encounter_id
         AND (NOT v_author_only OR o.organization_id = v_e.organization_id)
    ),
    'addenda', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
               'id', a.id, 'note', authz.decrypt_phi(a.note_cipher),
               'recorded_by', a.recorded_by, 'created_at', a.created_at)
             ORDER BY a.created_at), '[]'::jsonb)
        FROM public.encounter_addenda a
       WHERE a.encounter_id = p_encounter_id
         AND (NOT v_author_only OR a.recorded_by = v_e.recorded_by)
    )
  ) INTO v_out;

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_encounter_visit(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_encounter_visit(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_add_encounter_addendum(
  p_encounter_id uuid,
  p_text         text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid := (SELECT auth.uid());
  v_pid    uuid;
  v_org    uuid;
  v_status text;
  v_id     uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT e.patient_id, e.organization_id, e.status
    INTO v_pid, v_org, v_status
    FROM public.encounters e
   WHERE e.id = p_encounter_id;

  IF v_pid IS NULL
     OR NOT authz.authored_encounter(p_encounter_id)
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_text IS NULL OR length(trim(p_text)) = 0 THEN
    RAISE EXCEPTION 'addendum_text_required' USING ERRCODE = 'P0001';
  END IF;

  IF v_status = 'in-progress' THEN
    RAISE EXCEPTION 'encounter_not_finalized' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.encounter_addenda (encounter_id, patient_id, recorded_by, note_cipher)
  VALUES (p_encounter_id, v_pid, v_uid, authz.encrypt_phi(p_text))
  RETURNING id INTO v_id;

  INSERT INTO public.provenance (patient_id, target_table, target_row_id, agent_user_id, activity)
  VALUES (v_pid, 'encounters', p_encounter_id, v_uid, 'AMEND');

  UPDATE public.encounters
     SET status = 'amended', updated_at = now()
   WHERE id = p_encounter_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_add_encounter_addendum(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_add_encounter_addendum(uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_save_encounter(
  p_patient_id           uuid,
  p_organization_id      uuid,
  p_class_code           text DEFAULT 'AMB',
  p_reason               text DEFAULT NULL,
  p_note                 text DEFAULT NULL,
  p_assessment           text DEFAULT NULL,
  p_encounter_id         uuid DEFAULT NULL,
  p_part_of_encounter_id uuid DEFAULT NULL,
  p_episode_of_care_id   uuid DEFAULT NULL,
  p_expected_updated_at  timestamptz DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid     uuid;
  v_id      uuid;
  v_class   text;
  v_display text;
  v_org     uuid;
  v_status  text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_encounter_id IS NULL THEN
    IF NOT (SELECT authz.has_permission('encounter.write', p_organization_id)) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    SELECT e.organization_id, e.status INTO v_org, v_status
      FROM public.encounters e WHERE e.id = p_encounter_id;
    IF v_status IS NULL
       OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  v_class := COALESCE(p_class_code, 'AMB');
  IF v_class NOT IN ('AMB', 'EMER', 'IMP', 'VR') THEN
    RAISE EXCEPTION 'invalid_encounter_class' USING ERRCODE = 'P0001';
  END IF;
  v_display := CASE v_class
                 WHEN 'AMB'  THEN 'Outpatient'
                 WHEN 'EMER' THEN 'Emergency'
                 WHEN 'IMP'  THEN 'Inpatient'
                 WHEN 'VR'   THEN 'Telehealth'
               END;

  IF p_encounter_id IS NULL THEN
    INSERT INTO public.encounters
      (patient_id, organization_id, status, class_code, class_display, period_start,
       reason_narrative_cipher, note_cipher, assessment_cipher,
       part_of_encounter_id, episode_of_care_id, recorded_by)
    VALUES
      (p_patient_id, p_organization_id, 'in-progress', v_class, v_display, now(),
       authz.encrypt_phi(p_reason), authz.encrypt_phi(p_note), authz.encrypt_phi(p_assessment),
       p_part_of_encounter_id, p_episode_of_care_id, v_uid)
    RETURNING id INTO v_id;
  ELSE
    IF v_status <> 'in-progress' THEN
      RAISE EXCEPTION 'encounter_not_editable' USING ERRCODE = 'P0001';
    END IF;

    UPDATE public.encounters
      SET class_code               = v_class,
          class_display            = v_display,
          reason_narrative_cipher  = authz.encrypt_phi(p_reason),
          note_cipher              = authz.encrypt_phi(p_note),
          assessment_cipher        = authz.encrypt_phi(p_assessment),
          part_of_encounter_id     = COALESCE(p_part_of_encounter_id, part_of_encounter_id),
          episode_of_care_id       = COALESCE(p_episode_of_care_id, episode_of_care_id),
          updated_at               = now()
      WHERE id = p_encounter_id AND status = 'in-progress'
        AND (p_expected_updated_at IS NULL OR updated_at = p_expected_updated_at)
    RETURNING id INTO v_id;

    IF v_id IS NULL THEN
      RAISE EXCEPTION 'encounter_conflict' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_save_encounter(uuid, uuid, text, text, text, text, uuid, uuid, uuid, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_save_encounter(uuid, uuid, text, text, text, text, uuid, uuid, uuid, timestamptz) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_list_unmapped_units()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_out jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('terminology.review')) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('terminology_read', 300, 3600);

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

-- Align dashboard capabilities: 'reception' = encounter.write OR patient.register,
-- and raise perm_catalog ceiling to 3000/h (BUG-07).
CREATE OR REPLACE FUNCTION public.api_get_my_dashboard_capabilities(p_organization_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid := (SELECT auth.uid());
  v_clinical boolean;
BEGIN
  PERFORM authz.rate_limit('perm_catalog', 3000, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_organization_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid
       AND (
             fm.facility_id = p_organization_id
             OR (fm.facility_id IS NULL AND fm.role = 'super_admin')
           )
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now())
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_clinical :=
       (SELECT authz.has_permission('encounter.write', p_organization_id))
    OR (SELECT authz.has_permission('observation.write', p_organization_id));

  RETURN jsonb_build_object(
    'overview',   true,
    'reception',  (SELECT authz.has_permission('encounter.write', p_organization_id))
                    OR (SELECT authz.has_permission('patient.register', p_organization_id)),
    'queue',      (SELECT authz.has_permission('appointment.write', p_organization_id)),
    'schedule',   (SELECT authz.has_permission('availability.write', p_organization_id)
                      OR authz.has_permission('appointment.write', p_organization_id)),
    'worklist',   v_clinical,
    'patients',   v_clinical,
    'visits',     v_clinical,
    'billing',    (SELECT authz.has_permission('billing.manage', p_organization_id)),
    'rails',      (SELECT authz.has_permission('billing.manage', p_organization_id)),
    'lab',        EXISTS (
                    SELECT 1 FROM public.facility_memberships fm
                     WHERE fm.user_id = v_uid
                       AND fm.facility_id = p_organization_id
                       AND fm.role IN ('lab_technician', 'lab_admin')
                       AND fm.valid_from <= now()
                       AND (fm.valid_until IS NULL OR fm.valid_until > now())
                  ),
    'pharmacy',   EXISTS (
                    SELECT 1 FROM public.facility_memberships fm
                     WHERE fm.user_id = v_uid
                       AND fm.facility_id = p_organization_id
                       AND fm.role = 'pharmacist'
                       AND fm.valid_from <= now()
                       AND (fm.valid_until IS NULL OR fm.valid_until > now())
                  ),
    'merge',      (SELECT authz.has_permission('patient.merge', p_organization_id)),
    'operations', (SELECT authz.has_permission('staff.manage', p_organization_id)),
    'sessions',   true,
    'outbox',     true
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_my_dashboard_capabilities(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_dashboard_capabilities(uuid) TO authenticated;

-- ============================================================================
-- BUG-04: Outbox cross-user lock/oracle fix + assert_outbox_base_version
--         search_path hardening.
-- ============================================================================
ALTER FUNCTION authz.assert_outbox_base_version(bigint, bigint) SET search_path = '';

CREATE OR REPLACE FUNCTION public.api_replay_outbox_write(
  p_idempotency_key text,
  p_operation       text,
  p_payload         jsonb,
  p_base_version    bigint,
  p_organization_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid := (SELECT auth.uid());
  v_existing public.outbox_entries;
  v_current  bigint;
  v_org      uuid := coalesce(p_organization_id,
                              nullif(p_payload ->> 'p_organization_id', '')::uuid);
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_existing
    FROM public.outbox_entries e
   WHERE e.idempotency_key = p_idempotency_key
   FOR UPDATE;

  IF FOUND THEN
    IF v_existing.user_id IS DISTINCT FROM v_uid THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    IF v_existing.status = 'applied' THEN
      RETURN jsonb_build_object('status', 'already_recorded',
                                'idempotency_key', p_idempotency_key);
    END IF;
    IF v_existing.status = 'failed' THEN
      RETURN jsonb_build_object('status', 'outbox_conflict',
                                'idempotency_key', p_idempotency_key);
    END IF;
    RETURN jsonb_build_object('status', 'accepted',
                              'idempotency_key', p_idempotency_key,
                              'current_version', v_existing.base_version);
  END IF;

  v_current := authz.outbox_current_version(p_payload);

  BEGIN
    PERFORM authz.assert_outbox_base_version(p_base_version, v_current);
  EXCEPTION
    WHEN sqlstate 'P0001' THEN
      IF sqlerrm <> 'outbox_conflict' THEN
        RAISE;
      END IF;
      INSERT INTO public.outbox_entries
        (idempotency_key, operation, payload, attempt_count, status, created_at,
         user_id, organization_id, base_version, failure_reason)
      VALUES
        (p_idempotency_key, p_operation, p_payload::text, 0, 'failed', now(),
         v_uid, v_org, p_base_version, 'outbox_conflict');
      RETURN jsonb_build_object('status', 'outbox_conflict',
                                'idempotency_key', p_idempotency_key,
                                'current_version', v_current);
  END;

  INSERT INTO public.outbox_entries
    (idempotency_key, operation, payload, attempt_count, status, created_at,
     user_id, organization_id, base_version)
  VALUES
    (p_idempotency_key, p_operation, p_payload::text, 0, 'pending', now(),
     v_uid, v_org, p_base_version);

  RETURN jsonb_build_object('status', 'accepted',
                            'idempotency_key', p_idempotency_key,
                            'current_version', v_current);
END;
$$;

REVOKE ALL ON FUNCTION public.api_replay_outbox_write(text, text, jsonb, bigint, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_replay_outbox_write(text, text, jsonb, bigint, uuid) TO authenticated;

-- ============================================================================
-- BUG-07 (SQL): Fix rate_limit_unwired() audit_log false-write, raise
--         perm_catalog to 3000/h, and wrap all remaining unwired read/export RPCs.
-- ============================================================================
CREATE OR REPLACE FUNCTION authz.rate_limit_unwired()
RETURNS TABLE(fn text, writes boolean)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p.proname::text,
         (regexp_replace(p.prosrc, 'insert\s+into\s+authz\.audit_log', '', 'gi')
            ~* '\m(insert\s+into|update\s+[a-z_.]+\s+set|delete\s+from)\M')
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname LIKE 'api\_%'
     AND p.prosrc NOT LIKE '%authz.rate_limit(%'
     AND has_function_privilege('authenticated', p.oid, 'execute')
   ORDER BY 2 DESC, 1;
$$;

REVOKE ALL ON FUNCTION authz.rate_limit_unwired() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.rate_limit_unwired() TO authenticated;

-- Raise perm_catalog ceiling to 3000/h across all remaining perm_catalog RPCs.
CREATE OR REPLACE FUNCTION public.api_get_my_facilities()
RETURNS TABLE (organization_id uuid, name text, role text)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
BEGIN
  PERFORM authz.rate_limit('perm_catalog', 3000, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RETURN;
  END IF;

  RETURN QUERY
    SELECT f.id, f.name, fm.role
      FROM public.facility_memberships fm
      JOIN public.facilities f ON f.id = fm.facility_id
     WHERE fm.user_id = v_uid
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now())
       AND NOT EXISTS (
             SELECT 1 FROM public.facility_memberships gm
              WHERE gm.user_id = v_uid AND gm.facility_id IS NULL AND gm.role = 'super_admin'
                AND gm.valid_from <= now()
                AND (gm.valid_until IS NULL OR gm.valid_until > now())
           )
    UNION
    SELECT f.id, f.name, 'super_admin'::text
      FROM public.facilities f
     WHERE EXISTS (
             SELECT 1
               FROM public.facility_memberships gm
              WHERE gm.user_id = v_uid
                AND gm.facility_id IS NULL
                AND gm.role = 'super_admin'
                AND gm.valid_from <= now()
                AND (gm.valid_until IS NULL OR gm.valid_until > now())
           )
    ORDER BY 2, 1;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_my_facilities() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_facilities() TO authenticated;

DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.oid, p.proname,
           pg_get_function_identity_arguments(p.oid) AS identargs,
           pg_get_function_arguments(p.oid) AS argdefs,
           pg_get_function_result(p.oid) AS result,
           p.proargnames,
           p.proargmodes,
           p.proretset
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public'
       AND p.proname IN (
         'api_get_permission_catalog',
         'api_list_admin_users',
         'api_get_access_matrix',
         'api_get_user_permissions',
         'api_list_processors'
       )
  LOOP
    EXECUTE format(
      'CREATE OR REPLACE FUNCTION public.%I(%s) RETURNS %s '
      'LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '''' AS $fn$ '
      'BEGIN PERFORM authz.rate_limit(''perm_catalog'', 3000, 3600); %s END $fn$',
      r.proname, r.argdefs, r.result,
      CASE WHEN r.proretset THEN
        format('RETURN QUERY SELECT * FROM public.%I(%s);',
               r.proname || '_unbudgeted',
               coalesce((SELECT string_agg(quote_ident(a), ', ' ORDER BY ord)
                           FROM unnest(r.proargnames) WITH ORDINALITY AS t(a, ord)
                          WHERE a <> ''
                            AND (r.proargmodes IS NULL OR r.proargmodes[ord]::text IN ('i', 'b', 'v'))), ''))
      ELSE
        format('RETURN public.%I(%s);',
               r.proname || '_unbudgeted',
               coalesce((SELECT string_agg(quote_ident(a), ', ' ORDER BY ord)
                           FROM unnest(r.proargnames) WITH ORDINALITY AS t(a, ord)
                          WHERE a <> ''
                            AND (r.proargmodes IS NULL OR r.proargmodes[ord]::text IN ('i', 'b', 'v'))), ''))
      END);
  END LOOP;
END;
$$;

-- Wrap all remaining unwired non-write public.api_* RPCs (exports + audited reads).
DO $$
DECLARE
  r        record;
  v_call   text;
  v_bucket text;
  v_limit  integer;
BEGIN
  FOR r IN
    SELECT p.oid, p.proname, p.proargnames, p.proargmodes, p.proretset,
           pg_get_function_identity_arguments(p.oid) AS identargs,
           pg_get_function_arguments(p.oid) AS argdefs,
           pg_get_function_result(p.oid) AS result
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
      JOIN authz.rate_limit_unwired() u ON u.fn = p.proname
     WHERE n.nspname = 'public'
       AND NOT u.writes
       AND NOT EXISTS (SELECT 1 FROM authz.rate_limit_exemptions() e WHERE e.fn = p.proname)
  LOOP
    SELECT string_agg(quote_ident(a), ', ' ORDER BY ord) INTO v_call
      FROM unnest(r.proargnames) WITH ORDINALITY AS t(a, ord)
     WHERE a <> ''
       AND (r.proargmodes IS NULL OR r.proargmodes[ord]::text IN ('i', 'b', 'v'));

    v_bucket := CASE
      WHEN r.proname IN ('api_export_fhir_bundle', 'api_export_patient_record') THEN 'record_export'
      WHEN r.proname = 'api_validate_fhir_export' THEN 'terminology_read'
      WHEN r.proname LIKE 'api_get_my_%' OR r.proname LIKE 'api_list_my_%' THEN 'patient_self_read'
      ELSE 'clinical_read'
    END;

    v_limit := CASE v_bucket
      WHEN 'record_export' THEN 30
      WHEN 'terminology_read' THEN 300
      WHEN 'patient_self_read' THEN 300
      ELSE 600
    END;

    EXECUTE format('DROP FUNCTION IF EXISTS public.%I(%s)', r.proname || '_unbudgeted', r.identargs);
    EXECUTE format('ALTER FUNCTION public.%I(%s) RENAME TO %I',
                   r.proname, r.identargs, r.proname || '_unbudgeted');
    EXECUTE format(
      'CREATE OR REPLACE FUNCTION public.%I(%s) RETURNS %s '
      'LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '''' AS $wrapper$ '
      'BEGIN PERFORM authz.rate_limit(%L, %s, 3600); %s END $wrapper$',
      r.proname, r.argdefs, r.result, v_bucket, v_limit,
      CASE WHEN r.proretset THEN
        format('RETURN QUERY SELECT * FROM public.%I(%s);', r.proname || '_unbudgeted', coalesce(v_call, ''))
      ELSE
        format('RETURN public.%I(%s);', r.proname || '_unbudgeted', coalesce(v_call, ''))
      END);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM PUBLIC, anon', r.proname, r.identargs);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', r.proname, r.identargs);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM PUBLIC, anon, authenticated',
                   r.proname || '_unbudgeted', r.identargs);
  END LOOP;
END;
$$;

-- ============================================================================
-- BUG-08: Revoke observations DELETE (and direct INSERT/UPDATE), create
--         legal_holds + BEFORE DELETE triggers + api_retract_observation,
--         and revoke client write grants on money, clinical, facility_memberships,
--         and AI tables.
-- ============================================================================
DROP POLICY IF EXISTS p_observations_delete ON public.observations;
DROP POLICY IF EXISTS p_observations_insert ON public.observations;
DROP POLICY IF EXISTS p_observations_update ON public.observations;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.observations FROM PUBLIC, anon, authenticated;

-- Revoke client write grants on facility_memberships, money, AI, and RPC-only clinical tables.
DO $$
DECLARE
  tbl text;
BEGIN
  FOREACH tbl IN ARRAY ARRAY[
    'facility_memberships',
    'invoices',
    'invoice_lines',
    'payments',
    'service_catalog',
    'rails_entries',
    'rail_rates',
    'diagnostic_reports',
    'service_requests',
    'medication_requests',
    'medication_dispenses',
    'encounter_addenda',
    'clinical_impressions',
    'provenance',
    'episode_of_care',
    'conditions',
    'immunizations',
    'procedures',
    'patient_identifiers',
    'patient_claim_codes',
    'patient_registration_requests',
    'ai_prompt_definitions',
    'ai_prompt_versions',
    'ai_executions'
  ]
  LOOP
    IF to_regclass('public.' || tbl) IS NOT NULL THEN
      EXECUTE format('REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.%I FROM PUBLIC, anon, authenticated', tbl);
    END IF;
  END LOOP;
END;
$$;

CREATE TABLE IF NOT EXISTS public.legal_holds (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id      uuid NOT NULL REFERENCES public.patients(id),
  organization_id uuid REFERENCES public.facilities(id),
  reason          text NOT NULL CHECK (length(btrim(reason)) >= 5),
  placed_by       uuid NOT NULL REFERENCES auth.users(id),
  placed_at       timestamptz NOT NULL DEFAULT now(),
  released_by     uuid REFERENCES auth.users(id),
  released_at     timestamptz,
  release_reason  text,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.legal_holds ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.legal_holds FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.legal_holds TO authenticated;

DROP POLICY IF EXISTS legal_holds_select ON public.legal_holds;
CREATE POLICY legal_holds_select ON public.legal_holds
  FOR SELECT TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.has_permission('staff.manage', organization_id))
      OR (SELECT authz.is_patient_self(patient_id))
    )
  );

DROP TRIGGER IF EXISTS legal_holds_audit ON public.legal_holds;
CREATE TRIGGER legal_holds_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.legal_holds
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE OR REPLACE FUNCTION authz.patient_on_legal_hold(p_patient_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.legal_holds lh
     WHERE lh.patient_id = p_patient_id
       AND lh.released_at IS NULL
  );
$$;

REVOKE ALL ON FUNCTION authz.patient_on_legal_hold(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.block_delete_on_legal_hold()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF authz.patient_on_legal_hold(OLD.patient_id) THEN
    RAISE EXCEPTION 'legal_hold_active' USING ERRCODE = 'P0001';
  END IF;
  RETURN OLD;
END;
$$;

REVOKE ALL ON FUNCTION authz.block_delete_on_legal_hold() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS observations_legal_hold_no_delete ON public.observations;
CREATE TRIGGER observations_legal_hold_no_delete
  BEFORE DELETE ON public.observations
  FOR EACH ROW EXECUTE FUNCTION authz.block_delete_on_legal_hold();

DROP TRIGGER IF EXISTS encounters_legal_hold_no_delete ON public.encounters;
CREATE TRIGGER encounters_legal_hold_no_delete
  BEFORE DELETE ON public.encounters
  FOR EACH ROW EXECUTE FUNCTION authz.block_delete_on_legal_hold();

DROP TRIGGER IF EXISTS diagnostic_reports_legal_hold_no_delete ON public.diagnostic_reports;
CREATE TRIGGER diagnostic_reports_legal_hold_no_delete
  BEFORE DELETE ON public.diagnostic_reports
  FOR EACH ROW EXECUTE FUNCTION authz.block_delete_on_legal_hold();

DROP TRIGGER IF EXISTS medication_requests_legal_hold_no_delete ON public.medication_requests;
CREATE TRIGGER medication_requests_legal_hold_no_delete
  BEFORE DELETE ON public.medication_requests
  FOR EACH ROW EXECUTE FUNCTION authz.block_delete_on_legal_hold();

DROP TRIGGER IF EXISTS service_requests_legal_hold_no_delete ON public.service_requests;
CREATE TRIGGER service_requests_legal_hold_no_delete
  BEFORE DELETE ON public.service_requests
  FOR EACH ROW EXECUTE FUNCTION authz.block_delete_on_legal_hold();

CREATE OR REPLACE FUNCTION public.api_place_legal_hold(
  p_patient_id      uuid,
  p_reason          text,
  p_organization_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid       uuid := (SELECT auth.uid());
  v_org       uuid;
  v_org_count int;
  v_id        uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_organization_id IS NOT NULL THEN
    v_org := p_organization_id;
  ELSE
    SELECT count(*)::int, (array_agg(fm.facility_id))[1]
      INTO v_org_count, v_org
      FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now());
    IF v_org_count <> 1 THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('staff.manage', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_reason IS NULL OR length(btrim(p_reason)) < 5 THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.legal_holds (patient_id, organization_id, reason, placed_by)
  VALUES (p_patient_id, v_org, btrim(p_reason), v_uid)
  RETURNING id INTO v_id;

  RETURN jsonb_build_object('hold_id', v_id, 'patient_id', p_patient_id, 'active', true);
END;
$$;

REVOKE ALL ON FUNCTION public.api_place_legal_hold(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_place_legal_hold(uuid, text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_release_legal_hold(
  p_hold_id uuid,
  p_reason  text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid  uuid := (SELECT auth.uid());
  v_hold public.legal_holds;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_hold FROM public.legal_holds WHERE id = p_hold_id FOR UPDATE;
  IF NOT FOUND OR NOT (SELECT authz.has_permission('staff.manage', v_hold.organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_reason IS NULL OR length(btrim(p_reason)) < 5 THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.legal_holds
     SET released_by = v_uid,
         released_at = now(),
         release_reason = btrim(p_reason),
         updated_at = now()
   WHERE id = p_hold_id AND released_at IS NULL;

  RETURN jsonb_build_object('hold_id', p_hold_id, 'released', true);
END;
$$;

REVOKE ALL ON FUNCTION public.api_release_legal_hold(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_release_legal_hold(uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_retract_observation(
  p_observation_id uuid,
  p_reason         text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_obs public.observations;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_obs FROM public.observations WHERE id = p_observation_id;
  IF NOT FOUND
     OR NOT (
       (SELECT authz.has_permission('observation.write', v_obs.organization_id))
       AND (SELECT authz.has_patient_access(v_obs.patient_id, 'labs'))
     ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF authz.patient_on_legal_hold(v_obs.patient_id) THEN
    RAISE EXCEPTION 'legal_hold_active' USING ERRCODE = 'P0001';
  END IF;

  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;

  IF v_obs.status = 'entered-in-error' THEN
    RETURN jsonb_build_object('retracted', false, 'reason', 'already_retracted', 'id', v_obs.id);
  END IF;

  UPDATE public.observations
     SET status = 'entered-in-error', updated_at = now()
   WHERE id = p_observation_id;

  INSERT INTO public.provenance (patient_id, target_table, target_row_id, agent_user_id, activity)
  VALUES (v_obs.patient_id, 'observations', p_observation_id, v_uid, 'RETRACT');

  RETURN jsonb_build_object('retracted', true, 'id', p_observation_id, 'status', 'entered-in-error');
END;
$$;

REVOKE ALL ON FUNCTION public.api_retract_observation(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_retract_observation(uuid, text) TO authenticated;
