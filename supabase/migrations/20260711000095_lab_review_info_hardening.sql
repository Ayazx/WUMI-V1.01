-- Migration 095 (Phase 5 — 05-REVIEW Info hardening) — small, independent hardening fixes I-1/I-3/I-4/I-5/I-7.
-- Each reproduces the cited function/DDL verbatim with only the noted change; all pure SQL, cloud-portable.
--
--   I-1 (…0076 inbox list keeps terminal orders) — bound api_get_lab_inbox's LIST query to
--        status IN ('active','on-hold') so completed/revoked orders don't linger in the inbox list (the
--        realtime In-progress push still relies on the SELECT policy; this only trims the reconcile LIST).
--   I-7 (…0077/…0076 LIMIT GREATEST(p_limit,0)) — an explicit NULL p_limit made GREATEST(NULL,0)=0 → LIMIT 0
--        → an EMPTY feed. Use GREATEST(COALESCE(p_limit,50),0) (and COALESCE the offset) in BOTH
--        api_get_lab_inbox and api_list_my_notifications (fix-everywhere).
--   I-3 (…0077 broad GRANT UPDATE on notifications) — a recipient could rewrite ANY column of their own
--        rows. REVOKE the table-wide UPDATE and re-GRANT only UPDATE(read_at); mark-read (the DEFINER RPC)
--        is unaffected, and a direct read_at flip still works, but title/kind/resource_* can't be rewritten.
--   I-4 (…0082 no unique behind the advisory-lock draft idempotency) — a direct .insert() could create a
--        second lab report per order. Add a partial UNIQUE(service_request_id, organization_id) so a
--        per-order lab report is unique at the schema level (the get-or-create stays the create path).
--   I-5 (…0085/…0089 publish flips WHERE status <> 'final') — a cancelled/entered-in-error report/obs could
--        be resurrected to 'final'. Tighten both flips to an ALLOW-LIST of legit pre-final states.
--
-- Applies on top of …0094. Idempotent; no secrets; no data migration.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (I-1 + I-7) public.api_get_lab_inbox — the …0076 body + terminal-status trim + NULL-safe limit/offset.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_lab_inbox(
  p_limit  int DEFAULT 50,
  p_offset int DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_out jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(q.row ORDER BY q.prio_rank, q.authored_on ASC NULLS LAST), '[]'::jsonb)
  INTO v_out
  FROM (
    SELECT
      jsonb_build_object(
        'id',             sr.id,
        'patient_app_id', pt.app_id,
        'code_system',    sr.code_system,
        'code_code',      sr.code_code,
        'code_display',   sr.code_display,
        'priority',       sr.priority,
        'status',         sr.status,
        'authored_on',    sr.authored_on,
        'accepted',       (sr.accepted_by IS NOT NULL)
      ) AS row,
      CASE sr.priority WHEN 'stat' THEN 0 WHEN 'urgent' THEN 1 WHEN 'routine' THEN 2 ELSE 3 END AS prio_rank,
      sr.authored_on AS authored_on
    FROM public.service_requests sr
    JOIN public.patients pt ON pt.id = sr.patient_id
    WHERE sr.fulfillment_actor = 'lab'
      AND sr.status IN ('active', 'on-hold')             -- I-1: terminal orders don't linger in the LIST.
      AND (SELECT authz.lab_sees_service_request(
             sr.id, sr.visibility_scope, sr.accepted_by_org, sr.fulfillment_actor, sr.status))
    ORDER BY prio_rank, sr.authored_on ASC NULLS LAST
    LIMIT  GREATEST(COALESCE(p_limit, 50), 0)            -- I-7: an explicit NULL no longer yields LIMIT 0.
    OFFSET GREATEST(COALESCE(p_offset, 0), 0)
  ) q;

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_lab_inbox(int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_lab_inbox(int, int) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (I-7) public.api_list_my_notifications — the …0077 body + NULL-safe limit/offset (same GREATEST bug).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_list_my_notifications(
  p_limit  int DEFAULT 50,
  p_offset int DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_out jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(q.row ORDER BY q.created_at DESC), '[]'::jsonb)
  INTO v_out
  FROM (
    SELECT
      jsonb_build_object(
        'id',            n.id,
        'kind',          n.kind,
        'resource_type', n.resource_type,
        'resource_id',   n.resource_id,
        'title',         n.title,
        'created_at',    n.created_at,
        'read_at',       n.read_at
      ) AS row,
      n.created_at AS created_at
    FROM public.notifications n
    WHERE n.recipient_uid = v_uid
    ORDER BY n.created_at DESC
    LIMIT  GREATEST(COALESCE(p_limit, 50), 0)            -- I-7: an explicit NULL no longer yields LIMIT 0.
    OFFSET GREATEST(COALESCE(p_offset, 0), 0)
  ) q;

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_my_notifications(int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_my_notifications(int, int) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (I-3) notifications UPDATE — narrow the recipient's write to read_at only. The mark-read DEFINER RPC
--       (…0077, runs as owner) is unaffected; a direct read_at flip still works under the recipient RLS
--       UPDATE policy; but title/kind/resource_* can no longer be rewritten by a recipient.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
REVOKE UPDATE ON public.notifications FROM authenticated;
GRANT  UPDATE (read_at) ON public.notifications TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (I-4) a partial UNIQUE behind the …0082 advisory-lock draft idempotency — a lab has at most ONE report
--       per (order, org), so a direct .insert() can't create a duplicate per-order draft (→ two "result
--       ready" fan-outs). Scoped to lab-draft shape (both keys present); provider reports with a NULL
--       service_request_id are unaffected.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE UNIQUE INDEX IF NOT EXISTS uq_diagnostic_reports_order_org
  ON public.diagnostic_reports (service_request_id, organization_id)
  WHERE service_request_id IS NOT NULL AND organization_id IS NOT NULL;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (I-5) public.publish_report — the …0089 body + tightened status ALLOW-LISTS on both finalize flips so a
--       cancelled / entered-in-error report or observation can never be resurrected to 'final'. Legit
--       pre-final states: reports registered|partial|preliminary; observations registered|preliminary.
--       (Everything else in the …0089 body — the step-up re-auth, order-scoped authority, C8 gate, C9
--       idempotency, the one-sided-aware interpretation refresh, the C11 fan-out — is reproduced verbatim.)
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.publish_report(
  p_diagnostic_report_id uuid,
  p_stepup_password      text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_pwd_hash     text;
  v_pid          uuid;
  v_sr           uuid;
  v_lab_org      uuid;
  v_enc          uuid;
  v_has_value    boolean;
  v_has_file     boolean;
  v_id           uuid;
  v_critical     boolean;
  v_kind         text;
  v_title        text;
  v_patient_uid  uuid;
  v_provider_uid uuid;
  v_recipients   int := 0;
BEGIN
  -- (1) Auth + active.
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- (1b) C10 / AUTH-07 — server-verified re-auth BEFORE any write. Wrong / absent / OAuth-only → reauth_required.
  IF p_stepup_password IS NULL OR p_stepup_password = '' THEN
    RAISE EXCEPTION 'reauth_required' USING ERRCODE = 'P0001';
  END IF;
  SELECT u.encrypted_password INTO v_pwd_hash FROM auth.users u WHERE u.id = v_uid;
  IF v_pwd_hash IS NULL OR v_pwd_hash = ''
     OR v_pwd_hash <> extensions.crypt(p_stepup_password, v_pwd_hash) THEN
    RAISE EXCEPTION 'reauth_required' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the report → patient + order (0-leak: a missing report → not_authorized).
  SELECT dr.patient_id, dr.service_request_id
    INTO v_pid, v_sr
  FROM public.diagnostic_reports dr
  WHERE dr.id = p_diagnostic_report_id;
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- (2) Order-scoped publish authority (D5-34/35): the report's order must be a LAB order this caller HOLDS.
  SELECT sr.accepted_by_org, sr.encounter_id
    INTO v_lab_org, v_enc
  FROM public.service_requests sr
  WHERE sr.id = v_sr AND sr.fulfillment_actor = 'lab';

  IF v_lab_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_lab_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- (3) Capability gate: diagnostic_report.write at the lab org.
  IF NOT (SELECT authz.has_permission('diagnostic_report.write', v_lab_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- (4) C8 publish gate — ≥1 observation with a NON-NULL value for its value_type, OR ≥1 current attachment.
  v_has_value := EXISTS (
    SELECT 1 FROM public.observations o
    WHERE o.diagnostic_report_id = p_diagnostic_report_id
      AND (
        (o.value_type = 'quantity' AND o.value_quantity      IS NOT NULL)
        OR (o.value_type = 'string'   AND o.value_string        IS NOT NULL)
        OR (o.value_type = 'integer'  AND o.value_integer       IS NOT NULL)
        OR (o.value_type = 'boolean'  AND o.value_boolean       IS NOT NULL)
        OR (o.value_type = 'codeable' AND o.value_codeable_code IS NOT NULL)
      )
  );
  v_has_file := EXISTS (
    SELECT 1 FROM public.attachments a
    WHERE a.diagnostic_report_id = p_diagnostic_report_id
      AND a.status = 'current'
  );
  IF NOT (v_has_value OR v_has_file) THEN
    RAISE EXCEPTION 'empty_report' USING ERRCODE = 'P0001';
  END IF;

  -- (5) C9 idempotent flip + D5-19 episode auto-link (ONE atomic UPDATE). I-5: only a legit pre-final
  --     report (registered|partial|preliminary) finalizes — a cancelled/entered-in-error one can't resurrect.
  UPDATE public.diagnostic_reports dr
     SET status          = 'final',
         issued_at       = now(),
         effective_time  = COALESCE(dr.effective_time, dr.collected_at, now()),
         organization_id = v_lab_org,
         fhir_extensions = COALESCE(dr.fhir_extensions, '{}'::jsonb)
           || jsonb_strip_nulls(jsonb_build_object(
                'part_of_encounter_id',
                  (SELECT sr.encounter_id::text
                     FROM public.service_requests sr WHERE sr.id = dr.service_request_id),
                'part_of_episode_encounter_id',
                  (SELECT sr.fhir_extensions ->> 'part_of_encounter_id'
                     FROM public.service_requests sr WHERE sr.id = dr.service_request_id)
              )),
         updated_at      = now()
   WHERE dr.id = p_diagnostic_report_id
     AND dr.status IN ('registered', 'partial', 'preliminary')
  RETURNING dr.id INTO v_id;

  IF v_id IS NULL THEN
    RETURN jsonb_build_object('published', false, 'reason', 'already_final');
  END IF;

  -- Observations → final, interpretation refreshed via the ONE-SIDED-AWARE helper (…0089). I-5: only a
  -- legit pre-final observation (registered|preliminary) finalizes.
  --   • interpretation_overridden → preserve; a directional LL/HH → preserve (auto never yields LL/HH);
  --   • else recompute L/H/N from value+range (one- or two-sided) via the helper; NULL → keep as stored.
  UPDATE public.observations o
     SET status = 'final',
         interpretation = CASE
           WHEN o.interpretation_overridden      THEN o.interpretation
           WHEN o.interpretation IN ('LL', 'HH') THEN o.interpretation
           ELSE COALESCE(
                  authz.result_auto_interpretation(
                    o.value_quantity, o.reference_range_low, o.reference_range_high,
                    o.value_unit, o.reference_range_unit),
                  o.interpretation)
         END,
         updated_at = now()
   WHERE o.diagnostic_report_id = p_diagnostic_report_id
     AND o.status IN ('registered', 'preliminary');

  -- The order is fulfilled → completed.
  UPDATE public.service_requests
     SET status = 'completed', updated_at = now()
   WHERE id = v_sr
     AND status <> 'completed';

  -- (6) C11 canonical critical marker + fan-out.
  v_critical := EXISTS (
    SELECT 1 FROM public.observations o
    WHERE o.diagnostic_report_id = p_diagnostic_report_id
      AND (o.interpretation IN ('LL', 'HH')
           OR (o.interpretation_overridden AND o.interpretation = 'A'))
  );
  v_kind  := CASE WHEN v_critical THEN 'result_critical'                ELSE 'result_ready'          END;
  v_title := CASE WHEN v_critical THEN 'A critical lab result is ready' ELSE 'New lab result ready'  END;

  -- Patient recipient (NULL-safe).
  SELECT p.user_id INTO v_patient_uid FROM public.patients p WHERE p.id = v_pid;
  IF v_patient_uid IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_patient_uid, v_kind, 'diagnostic_report', p_diagnostic_report_id, v_title);
    v_recipients := v_recipients + 1;
  END IF;

  -- Ordering-provider recipient via encounters.recorded_by (D5-14; NULL-safe, deduped vs the patient).
  IF v_enc IS NOT NULL THEN
    SELECT e.recorded_by INTO v_provider_uid FROM public.encounters e WHERE e.id = v_enc;
  END IF;
  IF v_provider_uid IS NOT NULL AND v_provider_uid IS DISTINCT FROM v_patient_uid THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_provider_uid, v_kind, 'diagnostic_report', p_diagnostic_report_id, v_title);
    v_recipients := v_recipients + 1;
  END IF;

  -- (7) Audit is automatic (AFTER triggers).
  RETURN jsonb_build_object(
    'published',          true,
    'report_id',          v_id,
    'service_request_id', v_sr,
    'critical',           v_critical,
    'kind',               v_kind,
    'recipients',         v_recipients
  );
END;
$$;

REVOKE ALL ON FUNCTION public.publish_report(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.publish_report(uuid, text) TO authenticated;
