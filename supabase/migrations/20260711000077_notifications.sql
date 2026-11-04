-- Migration 077 (Phase 5, Plan 05-03) — NOTIFICATIONS durable store (LAB-04, NOTIF-01, D5-14/16).
--
-- The MINIMAL, durable, recipient-scoped notifications table — the NOTIF-01 early seed. It lands
-- FIRST in this plan because the reject/hold lifecycle RPCs (…0079) and the publish fan-out (Plan
-- 05-08) INSERT into it: the table must exist before any RPC references it.
--
-- ── Non-PHI by design (D5-16 / PDPB) ──────────────────────────────────────────────────────────
-- The payload is a minimal, lock-screen-safe title only ("New result ready", "A lab order was
-- rejected") — NO cnic, NO cipher, NO clinical value. Seeing anything requires a tap behind auth.
-- Therefore the table carries NO bytea/cipher column and is allow-listed (not trigger-attached) in
-- the catalog-derived audit gate: high-churn read_at flips would bloat authz.audit_log, and a
-- notification is operational metadata, not a clinical fact (RESEARCH §4 / 05-PATTERNS §H).
--
-- ── Recipient-only RLS (record_shares owner-scoped shape, …0065:81-120) ──────────────────────
-- A recipient SELECTs / marks-read ONLY rows where recipient_uid = auth.uid(); another recipient's
-- rows are 0-row-denied in BOTH directions (DF-49 "test the bypass" — notifications_test.sql). There
-- is NO client INSERT policy: rows are written ONLY inside DEFINER RPCs (the …0079 reject/hold, the
-- 05-08 publish fan-out), never a client .insert().
--
-- ── Phase-10 forward-compat (NOTIF-01) ───────────────────────────────────────────────────────
-- `kind` is free text (no CHECK) so Phase 10 extends the vocabulary + builds the notification center
-- on THIS exact schema with no retrofit ('result_ready'|'result_critical'|'order_rejected'|
-- 'order_on_hold' are the values written by Phase 5). resource_type/resource_id are a generic
-- polymorphic ref (the tapped-to resource); title is the display line.
--
-- Depends on: migration 008 (authz.is_active — the SELECT-policy gate + the RPC gate), auth.users
-- (recipient FK, ON DELETE CASCADE so a deleted account's notifications vanish). Portable standard
-- SQL (D-02): idempotent (CREATE TABLE|INDEX|POLICY IF NOT EXISTS / DROP+CREATE); no secrets; no PHI.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.notifications — the durable recipient-scoped store (minimal, non-PHI).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.notifications (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  recipient_uid uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  kind          text NOT NULL,                          -- 'result_ready'|'order_rejected'|… (P10 extends)
  resource_type text,                                   -- 'service_request'|'diagnostic_report'
  resource_id   uuid,
  title         text,                                   -- minimal, non-PHI, lock-screen-safe (D5-16)
  created_at    timestamptz NOT NULL DEFAULT now(),
  read_at       timestamptz
);

-- Recipient feed scan (newest-first) + the unread badge lookup.
CREATE INDEX IF NOT EXISTS idx_notifications_recipient
  ON public.notifications (recipient_uid, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_notifications_unread
  ON public.notifications (recipient_uid) WHERE read_at IS NULL;

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

-- SELECT: recipient-only, active-gated. initPlan-wrapped (SELECT auth.uid()) for advisor parity (…0047).
DROP POLICY IF EXISTS p_notifications_select ON public.notifications;
CREATE POLICY p_notifications_select ON public.notifications
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND recipient_uid = (SELECT auth.uid())
  );

-- UPDATE (mark-read): recipient-only, USING + WITH CHECK both recipient-scoped so a recipient can
-- never mark another's row read (and can never re-target a row to themselves).
DROP POLICY IF EXISTS p_notifications_update ON public.notifications;
CREATE POLICY p_notifications_update ON public.notifications
  FOR UPDATE
  TO authenticated
  USING (recipient_uid = (SELECT auth.uid()))
  WITH CHECK (recipient_uid = (SELECT auth.uid()));

-- NO INSERT / DELETE policy — rows are written ONLY inside DEFINER RPCs (…0079 reject/hold, 05-08
-- publish fan-out), which run as the function owner and bypass RLS. A client cannot forge a
-- notification for another user.
GRANT SELECT, UPDATE ON public.notifications TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_list_my_notifications — the recipient's own feed (newest-first). DEFINER + recipient-
--     scoped WHERE (belt-and-suspenders over the SELECT policy). Minimal projection (no cipher exists).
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
    LIMIT  GREATEST(p_limit, 0)
    OFFSET GREATEST(p_offset, 0)
  ) q;

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_my_notifications(int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_my_notifications(int, int) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.api_mark_notification_read — flip read_at for the CALLER's OWN row only. A mark on another
--     recipient's row matches 0 rows → {marked:false} (never raises, never touches another's row).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_mark_notification_read(
  p_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_id  uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Recipient-scoped UPDATE: the WHERE re-binds recipient_uid = the caller, so a mark on another
  -- recipient's row matches 0 rows (the row is untouched) → {marked:false}. Idempotent on an already-
  -- read row (read_at IS NULL guard) → also {marked:false}.
  UPDATE public.notifications
     SET read_at = now()
   WHERE id = p_id
     AND recipient_uid = v_uid
     AND read_at IS NULL
  RETURNING id INTO v_id;

  IF v_id IS NULL THEN
    RETURN jsonb_build_object('marked', false);
  END IF;
  RETURN jsonb_build_object('marked', true, 'id', v_id);
END;
$$;

REVOKE ALL ON FUNCTION public.api_mark_notification_read(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_mark_notification_read(uuid) TO authenticated;
