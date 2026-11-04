-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- 20260707000072  ·  Worklist "Today's patients" = the CLINIC-LOCAL (Asia/Karachi) calendar day
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- WHY: `api_get_clinician_worklist` bounded "Today's patients" by `date_trunc('day', now())` — the
-- SERVER (UTC) calendar day (decision D4-02, "today, server time"). Supabase runs the DB in UTC, so a
-- Pakistani clinic's "today" wrongly flips at 05:00 PKT (00:00 UTC): a patient seen at, say, 02:00 PKT
-- silently drops off the list, and any patient seen "yesterday-UTC-but-today-PKT" is missing. Found in
-- the Phase-4 close UAT when the UTC day rolled over mid-session and a just-seen patient vanished from
-- "Today's patients" (nothing was deleted — the encounter/draft were intact; only this projection window
-- was wrong). This is a classic timezone-day-boundary footgun for a Pakistan-first product.
--
-- FIX: define "today" as the Asia/Karachi calendar day. Pakistan is a SINGLE timezone with NO DST, so a
-- fixed 'Asia/Karachi' is exact for every clinic (supersedes D4-02's UTC "server time"). A future
-- multi-timezone (non-PK) deployment swaps the fixed zone for a per-facility zone — the boundary is now
-- isolated in one helper (`authz.clinic_day_start()`) so that change is one place, not scattered inline.
--
-- SCOPE (fix-everywhere): the ONLY `date_trunc('day', now())` "today" boundary in the schema is this
-- worklist RPC (its …0064 original + the …0065 consent-posture redefinition carried the same two lines).
-- This migration CREATE OR REPLACEs the live (…0065) body verbatim with exactly the boundary swapped.
-- Portable standard SQL (D-02): idempotent CREATE OR REPLACE, no server-config dependency.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- ── The clinic-local "today" boundary — single source of truth ───────────────────────────────────────
-- Returns the start (as timestamptz) of the current Asia/Karachi calendar day. STABLE (depends on now()
-- within the statement). NOT SECURITY DEFINER and NOT used in any RLS policy — a pure date expression —
-- so LANGUAGE sql is safe here (the inlining-recursion trap only bites SECURITY DEFINER RLS helpers).
CREATE OR REPLACE FUNCTION authz.clinic_day_start()
RETURNS timestamptz
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT date_trunc('day', now() AT TIME ZONE 'Asia/Karachi') AT TIME ZONE 'Asia/Karachi';
$$;

REVOKE ALL ON FUNCTION authz.clinic_day_start() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.clinic_day_start() TO authenticated;

-- ── api_get_clinician_worklist — the …0065 body, "today" boundary swapped to clinic_day_start() ──────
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
  v_day_start        timestamptz;
  v_today            jsonb;
  v_orders           jsonb;
  v_drafts           jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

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

  -- "Today" = the clinic-local (Asia/Karachi) calendar day — NOT the UTC server day (supersedes D4-02).
  v_day_start := authz.clinic_day_start();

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

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  -- (a) Today's patients — DISTINCT patient from the clinician's OWN encounters in the CLINIC-LOCAL day.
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
      AND e.period_start >= v_day_start
      AND e.period_start <  v_day_start + interval '1 day'
      AND (v_acting_facility IS NULL OR e.organization_id = v_acting_facility)
      AND NOT authz.is_provider_hidden('encounter', e.id, e.patient_id)
    ORDER BY e.patient_id, e.period_start DESC NULLS LAST
  ) tp;

  -- (b) My open orders — service_requests on the clinician's OWN encounters, still open.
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
      AND NOT authz.is_provider_hidden('encounter', e.id, e.patient_id)
    ORDER BY sr.authored_on DESC NULLS LAST
    LIMIT 100
  ) o;

  -- (c) Draft encounters — the clinician's OWN in-progress encounters (resume targets).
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
      AND NOT authz.is_provider_hidden('encounter', e.id, e.patient_id)
    ORDER BY e.period_start DESC NULLS LAST
    LIMIT 100
  ) d;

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
