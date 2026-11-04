-- Migration 084 (Phase 5, Plan 05-07) — ATTACHMENT SOFT-REMOVE (DF-59, D5-23).
--
-- api_mark_attachment_entered_in_error flips public.attachments.status → 'entered-in-error' — a status
-- flag, NEVER a hard DELETE. This is the …0064 api_cancel_service_request / …0079 reject status-flip
-- shape (Shared Pattern I): resolve → authorize → UPDATE … RETURNING → return; the AFTER trigger records
-- the change. Removal is allowed even POST-publish (D5-23) — the parent report may already be final; the
-- soft state marks THIS file entered-in-error without disturbing the report or its other attachments.
--
-- ── Why the flip alone revokes read + drops it from lists (no policy edit here) ──────────────────────
-- The status column + its CHECK, the C6 read-back predicate (authz.lab_can_read_report_object), the
-- read-back RPC (api_lab_get_attachment_signed_url), the encounter list projection
-- (api_list_encounter_attachments), and the cross-actor storage-read predicate
-- (authz.can_read_report_object) ALL live in …0083 and ALL gate status='current'. So flipping the status
-- here is the WHOLE mechanism: the object instantly loses its storage SELECT (the signed-URL mint is
-- denied) and the file disappears from the lists — with the row + its immutable audit trail retained.
-- This migration adds ONLY the flip RPC; it does NOT re-edit those policies/projections.
--
-- ── Immutable audit + the realtime gotcha (ENGINEERING.md §11 + RESEARCH L167) ────────────────────────────
-- NEVER `DELETE FROM public.attachments`: a hard delete would erase the immutable audit trail AND trip
-- the "DELETE events are not RLS-filtered / cannot be column-filtered" realtime limitation. The attachments
-- AFTER trigger (…0053) audits the status UPDATE (old status='current' → new 'entered-in-error', + actor)
-- automatically; this RPC ALSO writes an explicit audit_log row carrying the removal reason (D5-23 "tightly
-- audited") — the account of WHY the file was withdrawn, not just THAT it changed.
--
-- ── DF-59 scope: soft-remove ONLY; archive/hide DEFERRED (D5-24 → D5-25) ─────────────────────────────
-- Phase 5 ships ONLY this D5-23 lab-report soft-remove. The D5-24 archive/hide two-control feature
-- (patient-hide = consent via record_shares / is_provider_hidden; clinician-archive = a worklist-scoped
-- hide) is a separate, cross-cutting attachment-lifecycle task carved out per D5-25 (DF-59 residual). The
-- record_shares / is_provider_hidden seam (…0065) is LEFT UNTOUCHED here — do not conflate the two.
--
-- ── Authority = order-holding (D5-34/36, NOT consent) ────────────────────────────────────────────────
-- A lab holding an order for the attachment's patient may soft-remove its own published report file
-- (authz.lab_holds_order_for_patient, …0083). A non-holding lab → not_authorized (DF-49 bypass-tested).
--
-- Depends on: migration 018 (authz.audit_log / current_role_at), 025 (authz.is_active), 053
-- (public.attachments + the AFTER audit trigger), 083 (attachments.status + its CHECK + the status='current'
-- gates in the C6 policy / read-back RPC / list projection + authz.lab_holds_order_for_patient). Portable
-- standard SQL (D-02): idempotent (CREATE OR REPLACE); no secrets; no forward reference; no DELETE.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- public.api_mark_attachment_entered_in_error(p_attachment_id, p_reason) — the DF-59 soft-remove.
--   Resolve the attachment → authorize (a lab holding an order for its patient) → flip status to
--   'entered-in-error' (NEVER DELETE; idempotent no-op if already removed). The status column + its CHECK
--   live in …0083; this RPC only changes the value. Writes an explicit audit_log row carrying the reason.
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

  -- Resolve the attachment. A missing id → not_authorized (0-leak — no existence oracle).
  SELECT a.patient_id, a.status INTO v_att_patient, v_status
  FROM public.attachments a
  WHERE a.id = p_attachment_id;
  IF v_att_patient IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Authority: ONLY a lab holding an order for this attachment's patient may soft-remove it (D5-34/36;
  -- NOT consent). A non-holding lab → not_authorized (the DF-49 bypass, proven in lab_attachment_test).
  IF NOT (SELECT authz.lab_holds_order_for_patient(v_att_patient)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Idempotent: an already-removed attachment is a no-op status return (never re-flip, never DELETE).
  IF v_status <> 'current' THEN
    RETURN jsonb_build_object('id', p_attachment_id, 'status', v_status, 'changed', false);
  END IF;

  -- Status-flip SOFT-remove (NEVER DELETE). Because …0083's C6 SELECT policy + read-back RPC + list
  -- projections all gate status='current', THIS flip alone revokes the read + drops it from lists.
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
