-- Migration 064 (Phase 4, Plan 04-08) — CLINICIAN WORKLIST (D4-02) — the AUDITED daily worklist read
-- + the cancel-placed-order write (the "My open orders" destructive that Plan 04-05 deferred).
--
-- ── Why the worklist is an AUDITED cross-actor read (Review HIGH) ──────────────────────────────
-- The worklist returns patient LABELS (name/age/sex + ids), the clinician's OPEN ORDERS, and their
-- DRAFT ENCOUNTERS — every one of which references another person's record. That is provider PHI
-- access, so it MUST go through the same audited read bracket every other cross-actor projection
-- uses (…0027 api_get_patient_record / …0059 api_get_clinician_summary): (1) auth null-check,
-- (2) INSERT exactly ONE authz.audit_log 'READ' row for the worklist OPEN carrying
-- purpose-of-use='administrative' (the worklist is an administrative daily-planning surface, NOT a
-- per-patient treatment open) BEFORE any projection, (3) set the txn-local wumi.bypass_audit_lock
-- so the self-or-bypass RLS on patients/encounters/service_requests lets the projection read,
-- (4) project minimal labels only, (5) re-close the bypass immediately. set_config(..., true) is
-- transaction-local (PostgREST gives every request its own txn) so the flag never leaks past the RPC.
-- This REVERSES the earlier plan's "unaudited self-authored" design — a worklist that names other
-- patients is auditable, full stop.
--
-- ── Scope: the CALLING clinician's OWN authored rows, at the acting facility (self + facility) ──
-- All three slices key on public.encounters.recorded_by = (SELECT auth.uid()) — the clinician's own
-- encounters (service_requests carry no requester_id; …0061/…0062 record "who" via the AFTER audit
-- trigger, and every order is a child of a mandatory encounter, so "orders on MY encounter" is the
-- schema-supported "my open orders"). The acting facility defaults to the caller's primary
-- facility_membership; a client may pass p_organization_id to switch (the D4-04 lightweight picker;
-- the full switcher is Phase 8). A cross-actor caller can never surface a row they did not author.
--
-- ── "Today's patients" is defined precisely (Review LOW / D4-02) ──────────────────────────────
-- DISTINCT patient_id from the clinician's OWN encounters whose period_start falls in the
-- server-timezone calendar day: [date_trunc('day', now()), +1 day). date_trunc on a timestamptz
-- operates in the session (server) timezone, so this is exactly "today, server time" and stays an
-- index range-scan on period_start.
--
-- ── Vault exclusion (D4-13 / D3-09) ──────────────────────────────────────────────────────────
-- Every surfaced encounter/order is additionally filtered `AND NOT authz.is_vault_blocked('encounter',
-- e.id, e.patient_id)` — a patient-vaulted encounter (and its orders) is hidden even under the
-- cross-actor bypass bracket; only the patient's own live vault grant lifts it. Plan 04-09
-- CREATE-OR-REPLACEs this RPC to layer the record_shares 'hidden' exclusion (that table does not exist
-- until …0065, so it is NOT referenced here — no forward reference, D-02 / T-04-46).
--
-- ── Minimal labels only (T-04-29) ────────────────────────────────────────────────────────────
-- Only plaintext identity columns (given_name/family_name/gender/birth_date/app_id/id) are projected
-- — NEVER a decrypted CNIC / narrative. A count/label never carries full PHI.
--
-- ── api_cancel_service_request — the "My open orders" cancel (UI-SPEC surface 7 destructive) ───
-- Plan 04-05 deliberately deferred the cancel because it had no placed-orders list to host it; the
-- worklist's "My open orders" IS that list, so the RPC lands here. Cancellable ONLY before a lab picks
-- it up (status still active/draft/on-hold → set 'revoked'); ownership + facility authority are derived
-- FROM the order's encounter (never a client param), matching …0061's derive-from-encounter shape.
--
-- Depends on: migration 008 (authz.is_active / has_permission / has_facility_access / current_role_at),
-- 018 (authz.audit_log — the READ INSERT), 019 (public.facilities), 020 (public.patients), 030/060
-- (public.encounters — recorded_by / status / period_start), 031/061 (public.service_requests — status
-- / priority / the derive-from-encounter cancel), 055 (authz.is_vault_blocked). Portable standard SQL
-- (D-02): idempotent (CREATE OR REPLACE / CREATE INDEX IF NOT EXISTS); no secrets; no forward reference;
-- applies on top of …0063.

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (0) Index the worklist's driving predicate. All three slices scan encounters by recorded_by; the
--     …0030 table indexes patient_id / organization_id / practitioner_id but NOT recorded_by, so the
--     per-clinician worklist scan would seq-scan encounters without this (Rule 2 — missing index).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE INDEX IF NOT EXISTS idx_encounters_recorded_by
  ON public.encounters (recorded_by);

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_get_clinician_worklist — the AUDITED daily worklist read.
--     gate → log ONE READ (purpose='administrative') → set bypass → project 3 slices → re-close.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_clinician_worklist(
  p_organization_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid              uuid;
  v_acting_facility  uuid;
  v_acting_name      text;
  v_membership_count int;
  v_today            jsonb;
  v_orders           jsonb;
  v_drafts           jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Active-provider gate: a suspended provider keeps their facility_membership row, so the read must
  -- be gated on is_active (coarse status), matching …0059 (the treatment/summary reads).
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the ACTING FACILITY (D4-04): the client-supplied org iff the caller actually has access,
  -- else the caller's primary membership. The three slices below scope to it (a >1-membership
  -- clinician sees their primary facility's worklist until they switch via p_organization_id).
  IF p_organization_id IS NOT NULL AND (SELECT authz.has_facility_access(p_organization_id)) THEN
    v_acting_facility := p_organization_id;
  ELSE
    SELECT fm.facility_id INTO v_acting_facility
    FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
    ORDER BY fm.facility_id NULLS LAST
    LIMIT 1;
  END IF;

  SELECT count(*) INTO v_membership_count
  FROM public.facility_memberships fm WHERE fm.user_id = v_uid;

  IF v_acting_facility IS NOT NULL THEN
    SELECT f.name INTO v_acting_name FROM public.facilities f WHERE f.id = v_acting_facility;
  END IF;

  -- AUDIT-02: the worklist surfaces cross-actor PHI, so log ONE 'READ' row for the OPEN carrying the
  -- administrative purpose-of-use BEFORE the bypass is set (row_pk NULL — the read is not for a single
  -- patient). This is the Review-HIGH correction: the worklist is auditable, never unaudited.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'patients',
    NULL,
    'READ',
    jsonb_build_object(
      'op',       'clinician_worklist',
      'purpose',  'administrative',
      'facility', v_acting_facility
    )
  );

  -- Transaction-local bypass — enables the self-or-bypass RLS on patients/encounters/service_requests
  -- for the projection SELECTs only (a vaulted row is STILL denied by the is_vault_blocked predicate
  -- ANDed after the bypass group).
  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  -- ── (a) Today's patients — DISTINCT patient from the clinician's OWN encounters in the server-tz
  --        calendar day (Review LOW). Minimal identity labels only. Most-recent-first. ────────────
  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'id',          tp.id,
             'app_id',      tp.app_id,
             'given_name',  tp.given_name,
             'family_name', tp.family_name,
             'gender',      tp.gender,
             'birth_date',  tp.birth_date,
             'last_seen',   tp.last_seen
           ) ORDER BY tp.last_seen DESC NULLS LAST), '[]'::jsonb)
  INTO v_today
  FROM (
    SELECT DISTINCT ON (e.patient_id)
           e.patient_id      AS id,
           pt.app_id         AS app_id,
           pt.given_name     AS given_name,
           pt.family_name    AS family_name,
           pt.gender         AS gender,
           pt.birth_date     AS birth_date,
           e.period_start    AS last_seen
    FROM public.encounters e
    JOIN public.patients pt ON pt.id = e.patient_id
    WHERE e.recorded_by = v_uid
      AND e.period_start >= date_trunc('day', now())
      AND e.period_start <  date_trunc('day', now()) + interval '1 day'
      AND (v_acting_facility IS NULL OR e.organization_id = v_acting_facility)
      AND NOT authz.is_vault_blocked('encounter', e.id, e.patient_id)
    ORDER BY e.patient_id, e.period_start DESC NULLS LAST
  ) tp;

  -- ── (b) My open orders — service_requests on the clinician's OWN encounters, still open
  --        (active/draft/on-hold), with a minimal patient ref + test + priority. ─────────────────
  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'id',                  o.id,
             'encounter_id',        o.encounter_id,
             'patient_id',          o.patient_id,
             'patient_given_name',  o.patient_given_name,
             'patient_family_name', o.patient_family_name,
             'patient_app_id',      o.patient_app_id,
             'code_display',        o.code_display,
             'priority',            o.priority,
             'status',              o.status,
             'fulfillment_actor',   o.fulfillment_actor,
             'authored_on',         o.authored_on
           ) ORDER BY o.authored_on DESC NULLS LAST), '[]'::jsonb)
  INTO v_orders
  FROM (
    SELECT sr.id,
           sr.encounter_id,
           sr.patient_id,
           pt.given_name  AS patient_given_name,
           pt.family_name AS patient_family_name,
           pt.app_id      AS patient_app_id,
           sr.code_display,
           sr.priority,
           sr.status,
           sr.fulfillment_actor,
           sr.authored_on
    FROM public.service_requests sr
    JOIN public.encounters e  ON e.id  = sr.encounter_id
    JOIN public.patients   pt ON pt.id = sr.patient_id
    WHERE e.recorded_by = v_uid
      AND sr.status IN ('active', 'draft', 'on-hold')
      AND (v_acting_facility IS NULL OR e.organization_id = v_acting_facility)
      AND NOT authz.is_vault_blocked('encounter', e.id, e.patient_id)
    ORDER BY sr.authored_on DESC NULLS LAST
    LIMIT 100
  ) o;

  -- ── (c) Draft encounters — the clinician's OWN in-progress encounters (resume targets). ────────
  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'id',                  d.id,
             'patient_id',          d.patient_id,
             'patient_given_name',  d.patient_given_name,
             'patient_family_name', d.patient_family_name,
             'patient_app_id',      d.patient_app_id,
             'organization_id',     d.organization_id,
             'class_code',          d.class_code,
             'class_display',       d.class_display,
             'period_start',        d.period_start,
             'status',              d.status
           ) ORDER BY d.period_start DESC NULLS LAST), '[]'::jsonb)
  INTO v_drafts
  FROM (
    SELECT e.id,
           e.patient_id,
           pt.given_name  AS patient_given_name,
           pt.family_name AS patient_family_name,
           pt.app_id      AS patient_app_id,
           e.organization_id,
           e.class_code,
           e.class_display,
           e.period_start,
           e.status
    FROM public.encounters e
    JOIN public.patients pt ON pt.id = e.patient_id
    WHERE e.recorded_by = v_uid
      AND e.status = 'in-progress'
      AND (v_acting_facility IS NULL OR e.organization_id = v_acting_facility)
      AND NOT authz.is_vault_blocked('encounter', e.id, e.patient_id)
    ORDER BY e.period_start DESC NULLS LAST
    LIMIT 100
  ) d;

  -- Re-close the bypass immediately (defense-in-depth) — scope it to just the projection above.
  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN jsonb_build_object(
    'acting_facility',      v_acting_facility,
    'acting_facility_name', v_acting_name,
    'membership_count',     COALESCE(v_membership_count, 0),
    'today_patients',       v_today,
    'open_orders',          v_orders,
    'draft_encounters',     v_drafts,
    'counts', jsonb_build_object(
      'today_patients',   jsonb_array_length(v_today),
      'open_orders',      jsonb_array_length(v_orders),
      'draft_encounters', jsonb_array_length(v_drafts)
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_clinician_worklist(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_clinician_worklist(uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_cancel_service_request — cancel a placed order BEFORE a lab picks it up (UI-SPEC
--     surface 7 destructive; Plan 04-05 deferred it for lack of a placed-orders list — the worklist's
--     "My open orders" is that list). Ownership + facility authority derived FROM the order's encounter
--     (never a client param); cancellable only while still open (active/draft/on-hold → 'revoked').
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_cancel_service_request(
  p_service_request_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_org    uuid;
  v_status text;
  v_id     uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Derive the ordering facility + current status FROM the order (via its encounter — never a client
  -- param). A missing order is service_request_not_found.
  SELECT e.organization_id, sr.status INTO v_org, v_status
  FROM public.service_requests sr
  JOIN public.encounters e ON e.id = sr.encounter_id
  WHERE sr.id = p_service_request_id;
  IF v_status IS NULL THEN
    RAISE EXCEPTION 'service_request_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- Caller facility authority: an active provider holding service_request.write at the ordering
  -- facility (the same gate that placed it — doctor + nurse both hold it). A cross-facility caller
  -- fails here → not_authorized.
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('service_request.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Cancellable ONLY before a lab picks it up: still open (active/draft/on-hold). A completed/revoked
  -- order can no longer be cancelled (a lab has actioned it) → order_not_cancellable.
  IF v_status NOT IN ('active', 'draft', 'on-hold') THEN
    RAISE EXCEPTION 'order_not_cancellable' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.service_requests
    SET status = 'revoked', updated_at = now()
    WHERE id = p_service_request_id
      AND status IN ('active', 'draft', 'on-hold')
  RETURNING id INTO v_id;

  -- The AFTER audit trigger on public.service_requests records the cancel (+ the actor) automatically.
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_cancel_service_request(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_cancel_service_request(uuid) TO authenticated;
