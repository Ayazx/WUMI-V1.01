-- Migration 091 (Phase 5 — 05-REVIEW W-1 fix) — ATTACHMENT AUTHORITY: order/report-scoped, NOT patient-scoped.
--
-- BUG (05-REVIEW W-1, corroborated by W-18): the lab attachment gates in …0083/…0084 keyed on
-- authz.lab_holds_order_for_patient(PATIENT) — the caller holds *some* lab order for that patient. So for a
-- patient P with order#1 at Lab A and order#2 at Lab B, a Lab A tech passed the gate for Lab B's report
-- files: it could mint a signed URL to Lab B's PDF (PDPB sensitive-data cross-lab leak) AND flip Lab B's
-- published attachment to 'entered-in-error' (tamper). Four sites used the patient-scoped predicate:
--   (1) storage.objects INSERT policy  p_reports_object_insert_lab   (…0083 (3))
--   (2) storage.objects SELECT helper  authz.lab_can_read_report_object (…0083 (1b), used by p_reports_object_select_lab)
--   (3) read-back RPC                  public.api_lab_get_attachment_signed_url (…0083 (6))
--   (4) soft-remove RPC                public.api_mark_attachment_entered_in_error (…0084)
--
-- FIX (fix-everywhere, ENGINEERING.md §2 pr.8): a SINGLE new order/report-scoped predicate
-- authz.lab_holds_report(REPORT) — TRUE iff the caller is lab staff at the org that ACCEPTED the order
-- BACKING that specific report (diagnostic_reports.service_request_id → service_requests.accepted_by_org).
-- Every one of the four sites now scopes to THE report, not merely "an order for the patient":
--   (1) INSERT policy gates on the report id embedded in the server path segment [2]
--       (<patient>/<report>/<uuid>.<ext> — …0083 C5), so a lab can only upload into ITS OWN report's folder.
--   (2)/(3)/(4) resolve the attachment's diagnostic_report_id and gate lab_holds_report(that report).
-- Every legitimate access is preserved (a lab reading/withdrawing/uploading ITS OWN order's report file
-- still works; patient/provider reads are on separate untouched policies). The old
-- authz.lab_holds_order_for_patient is LEFT defined (…0083) but no longer referenced by any gate.
--
-- No RLS recursion / advisor parity: the new helper is plpgsql STABLE SECURITY DEFINER SET search_path=''
-- (NEVER LANGUAGE sql — a SQL DEFINER is inlined, stripping the DEFINER context → RLS recursion), fully
-- schema-qualified, initPlan-wrapped auth.uid(). The three RPC bodies keep their existing
-- SECURITY DEFINER/search_path/REVOKE/GRANT + 0-leak convention + the read-back audit row.
--
-- Depends on: 083 (attachments.status + the C6/C7 policies/RPCs this re-scopes), 084 (the soft-remove RPC),
-- 032 (diagnostic_reports.service_request_id), 031/075 (service_requests.accepted_by_org/fulfillment_actor),
-- 004/019 (facility_memberships), 018 (authz.audit_log/current_role_at), 025 (authz.is_active). Portable
-- standard SQL (D-02): idempotent (CREATE OR REPLACE / DROP POLICY IF EXISTS); no secrets; no data migration.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) authz.lab_holds_report(report_id) — the order/report-scoped key (replaces the patient-scoped one at
--     every attachment gate). TRUE iff the caller is a lab_technician/lab_admin at the org that ACCEPTED
--     the order backing THIS report. plpgsql DEFINER search_path='' (NEVER LANGUAGE sql).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.lab_holds_report(p_report_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL OR p_report_id IS NULL THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM public.diagnostic_reports dr
    JOIN public.service_requests sr ON sr.id = dr.service_request_id
    JOIN public.facility_memberships fm ON fm.facility_id = sr.accepted_by_org
    WHERE dr.id = p_report_id
      AND sr.fulfillment_actor = 'lab'
      AND sr.accepted_by_org IS NOT NULL
      AND fm.user_id = v_uid
      AND fm.role IN ('lab_technician', 'lab_admin')
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.lab_holds_report(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.lab_holds_report(uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) authz.lab_can_read_report_object(name) — the C6 read-back storage predicate (…0083 (1b) body) with
--     the ONE change: gate on lab_holds_report(the attachment's report), not lab_holds_order_for_patient.
--     Resolves the attachments row at the object path; a soft-removed / in-flight / non-report object is
--     NOT readable; otherwise TRUE iff the caller holds THAT report's order.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.lab_can_read_report_object(p_object_name text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_att_report uuid;
  v_att_status text;
BEGIN
  SELECT a.diagnostic_report_id, a.status INTO v_att_report, v_att_status
  FROM public.attachments a
  WHERE a.storage_path = p_object_name;

  IF v_att_report IS NULL THEN
    RETURN false;   -- no attachments row / not a report-linked object → not readable via the lab policy.
  END IF;

  -- A soft-removed file INSTANTLY loses read access (the flip alone revokes the mint — D5-23/DF-59).
  RETURN v_att_status = 'current'
     AND (SELECT authz.lab_holds_report(v_att_report));
END;
$$;

REVOKE ALL ON FUNCTION authz.lab_can_read_report_object(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.lab_can_read_report_object(text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) storage.objects INSERT policy p_reports_object_insert_lab — re-scope from foldername[1] (patient) to
--     foldername[2] (REPORT). The server path is <patient>/<report>/<uuid>.<ext> (…0083 C5), so a lab may
--     INSERT only into ITS OWN report's folder; a lab holding a DIFFERENT order for the same patient is now
--     DENIED (the W-1/W-18 cross-lab bypass). A malformed path (no [2] segment) → NULL::uuid → false.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DROP POLICY IF EXISTS p_reports_object_insert_lab ON storage.objects;
CREATE POLICY p_reports_object_insert_lab ON storage.objects
  FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'reports'
    AND (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.lab_holds_report(((storage.foldername(name))[2])::uuid))
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (4) public.api_lab_get_attachment_signed_url(p_attachment_id) — the order-scoped read-back chokepoint
--     (…0083 (6) body) with the ONE authority change: gate lab_holds_report(the attachment's report). A
--     missing / soft-removed / non-report attachment OR a lab not holding THAT report → not_authorized
--     (0-leak). The successful mint still writes EXACTLY ONE audit READ row (AUDIT-02).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_lab_get_attachment_signed_url(p_attachment_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid         uuid;
  v_att_report  uuid;
  v_att_patient uuid;
  v_status      text;
  v_path        text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT a.diagnostic_report_id, a.patient_id, a.status, a.storage_path
    INTO v_att_report, v_att_patient, v_status, v_path
  FROM public.attachments a
  WHERE a.id = p_attachment_id;

  -- 0-leak: a missing / non-report-linked / soft-removed attachment is not_authorized (read revoked).
  IF v_att_report IS NULL OR v_status <> 'current' THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ORDER/REPORT-HOLDING gate (W-1): only a lab holding THIS report's order may read the file back.
  IF NOT (SELECT authz.lab_holds_report(v_att_report)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- AUDIT-02: the cross-actor read-back mint is a PHI access → log ONE READ row before returning.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'attachments',
    p_attachment_id,
    'READ',
    jsonb_build_object('op', 'lab_report_signed_url_mint', 'patient_id', v_att_patient)
  );

  RETURN v_path;
END;
$$;

REVOKE ALL ON FUNCTION public.api_lab_get_attachment_signed_url(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_lab_get_attachment_signed_url(uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (5) public.api_mark_attachment_entered_in_error(p_attachment_id, p_reason) — the DF-59 soft-remove
--     (…0084 body) with the ONE authority change: gate lab_holds_report(the attachment's report). A lab
--     holding a DIFFERENT order for the same patient can no longer withdraw another lab's file (W-1). Idempotent
--     no-op if already removed; NEVER a DELETE; the explicit audit row carrying the reason is retained.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_mark_attachment_entered_in_error(
  p_attachment_id uuid,
  p_reason        text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid         uuid;
  v_att_report  uuid;
  v_att_patient uuid;
  v_status      text;
  v_id          uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the attachment. A missing / non-report-linked id → not_authorized (0-leak — no oracle).
  SELECT a.diagnostic_report_id, a.patient_id, a.status INTO v_att_report, v_att_patient, v_status
  FROM public.attachments a
  WHERE a.id = p_attachment_id;
  IF v_att_report IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Authority (W-1): ONLY a lab holding THIS report's order may soft-remove it (order/report-scoped, NOT
  -- "any order for the patient"). A non-holding lab → not_authorized (the DF-49/W-18 bypass).
  IF NOT (SELECT authz.lab_holds_report(v_att_report)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Idempotent: an already-removed attachment is a no-op status return (never re-flip, never DELETE).
  IF v_status <> 'current' THEN
    RETURN jsonb_build_object('id', p_attachment_id, 'status', v_status, 'changed', false);
  END IF;

  -- Status-flip SOFT-remove (NEVER DELETE). …0083's C6 SELECT policy + read-back RPC + list projections
  -- all gate status='current', so THIS flip alone revokes the read + drops it from lists.
  UPDATE public.attachments
     SET status = 'entered-in-error'
   WHERE id = p_attachment_id
     AND status = 'current'
  RETURNING id INTO v_id;

  -- Tightly audited (D5-23): the AFTER trigger records the status change + actor; this explicit row
  -- carries the REASON (the account of WHY the file was withdrawn). action='UPDATE' (a write annotation).
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'attachments',
    p_attachment_id,
    'UPDATE',
    jsonb_build_object(
      'op',         'attachment_entered_in_error',
      'reason',     p_reason,
      'patient_id', v_att_patient
    )
  );

  RETURN jsonb_build_object('id', v_id, 'status', 'entered-in-error', 'changed', true);
END;
$$;

REVOKE ALL ON FUNCTION public.api_mark_attachment_entered_in_error(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_mark_attachment_entered_in_error(uuid, text) TO authenticated;
