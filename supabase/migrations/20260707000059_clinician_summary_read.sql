-- Migration 059 — the ENC-03 point-of-care read (Plan 04-03).
--
--   authz.has_category_consent(p_patient_id, p_category)
--       — a branch-1-only explicit-consent probe (does the CALLER hold an active,
--         unexpired consent — whole-scope OR the matching category — granting them
--         this patient's records). This is DELIBERATELY narrower than
--         authz.has_patient_access: it reads ONLY public.consents (the explicit
--         grant), NOT the active-encounter treatment grant / break-glass / proxy
--         branches. The treatment grant lets a provider IN (and see their OWN
--         facility's rows — the Private boundary); an EXPLICIT consent is what
--         widens the projection to the whole cross-facility record per category.
--
--   public.api_get_clinician_summary(p_patient_id, p_correlation_id, p_purpose)
--       — the AUDITED cross-actor point-of-care read (ENC-03, D4-11/12/13). Copies
--         the …0027 api_get_patient_record bracket VERBATIM (gate → log READ →
--         set txn-local bypass → project → re-close) and swaps the projection for a
--         clinician SAFETY SUMMARY (active problems / current meds / allergies /
--         recent results) + a denser cross-facility TIMELINE feed. Mirrors
--         api_get_my_medical_info (…0051) / api_get_my_timeline (…0055) but
--         CROSS-ACTOR + audited, resolving the patient by PARAMETER (never auth.uid()).
--
-- ── The audited-read bracket is the ONLY auditable cross-actor path (AUDIT-02) ────────────────
-- Postgres has no SELECT trigger, so a plain RLS-gated SELECT can never be logged. A direct
-- cross-actor `.select()` on any clinical table is self-or-bypass only (…0030/…0047) → 0 rows +
-- no audit. This RPC (1) gates on authz.has_patient_access (RAISEs not_authorized if absent),
-- (2) writes exactly ONE 'READ' row into authz.audit_log, THEN (3) sets the transaction-local
-- wumi.bypass_audit_lock so the projection SELECTs (which run under the same self-or-bypass RLS)
-- can read, (4) projects, (5) re-closes the bypass immediately. set_config(..., true) is
-- transaction-local so it never leaks past the RPC (PostgREST gives each request its own txn).
--
-- ── One open = one correlated READ (Review MEDIUM / D4-10) ─────────────────────────────────────
-- The treatment bootstrap (…0058 api_start_treatment_encounter) already logged a correlated READ
-- for THIS open (carrying its correlation_id). When the client threads that same p_correlation_id
-- into the summary read, we SKIP the duplicate READ row (an open must not fan out into N READ
-- rows). When no correlation id is threaded (a deep-link / debug open), we log ONE fresh READ
-- (never fewer than one per genuine open).
--
-- ── Private facility-scoping (consensus HIGH #3) — Private is a REAL boundary during a visit ──
-- Under the Private posture with NO explicit consent for a category, the projection filters that
-- category's rows to the caller's ACTIVE FACILITY (the in-progress encounter's organization_id /
-- their primary membership) — so merely starting an encounter does NOT expose the whole
-- cross-facility record. An EXPLICIT consent (whole / category) widens that category to every
-- facility. Patient-ASSERTED facts (asserter='patient') always show — the patient's own
-- declarations are not "another facility's data" (and allergies feed the D4-26 prescribe check).
--   • conditions (active problems) → category 'encounters'
--   • medication_requests (current meds) / encounters → 'prescriptions' / 'encounters'
--   • observations + diagnostic_reports (results) → 'labs'
--   • allergy_intolerances → no consent category exists; whole-consent OR patient-asserted OR the
--                            allergy's source-encounter facility = the active facility.
--
-- ── Vault stays hidden in BOTH postures (D4-13 / D3-09) ───────────────────────────────────────
-- Every source is additionally filtered `AND NOT authz.is_vault_blocked('<type>', id, patient_id)`
-- (the …0055 shared deny). A vaulted row is hidden even under the cross-actor bypass bracket; only
-- a live vault_grant (the patient's own step-up) lifts it. The per-item REVEAL path (record_shares
-- 'revealed') + the Open-posture whole-record widening are Plan 04-09 — NOT here.
--
-- ── NO forward reference (Review MEDIUM / T-04-46) ────────────────────────────────────────────
-- This migration references ONLY tables that exist at Wave 2. It does NOT touch public.record_shares
-- or patients.record_sharing_posture (both created in Plan 04-09, …0065) — forward-referencing a
-- not-yet-created table crashes `supabase db reset`. Plan 04-09 CREATE-OR-REPLACEs
-- api_get_clinician_summary to layer the Open-posture branch + the record_shares 'hidden'/'revealed'
-- exclusions onto this projection. The Wave-2 default is: consented categories show; non-consented
-- categories are facility-scoped to the active facility (the Private default).
--
-- Depends on: migration 008 (authz.is_active / has_permission / has_facility_access /
-- current_role_at), migration 018 (authz.audit_log — the READ INSERT + the correlation-dedup read),
-- migration 020 (public.patients), migration 024 (public.consents — has_category_consent source),
-- migration 025/038 (authz.has_patient_access — the entry gate), migration 027 (the audited-read
-- bracket this copies), migration 030/032/033/034 (encounters / diagnostic_reports / observations /
-- medication_requests), migration 049 (allergy_intolerances / conditions), migration 055
-- (authz.is_vault_blocked — the vault deny). Portable standard SQL (D-02): idempotent (CREATE OR
-- REPLACE); no secrets; no forward reference.

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) authz.has_category_consent — branch-1-only explicit-consent probe (NOT the treatment grant).
--     Mirrors authz.has_patient_access branch (1) EXACTLY (…0038 lines 49-61) but in isolation, so
--     the projection can distinguish "explicit consent for this category" (widen cross-facility)
--     from "merely in via the treatment grant" (facility-scope the non-consented categories).
--     p_category NULL → matches ONLY a whole-scope consent (c.category = NULL is never true in SQL).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.has_category_consent(
  p_patient_id uuid,
  p_category   text DEFAULT NULL
)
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
  IF v_uid IS NULL THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM public.consents c
    WHERE c.patient_id = p_patient_id
      AND c.status = 'active'
      AND (c.expires_at IS NULL OR c.expires_at > now())
      AND (c.scope = 'whole' OR c.category = p_category)
      AND (
        (c.grantee_type = 'provider' AND c.grantee_user_id = v_uid)
        OR (c.grantee_type = 'facility' AND (SELECT authz.has_facility_access(c.grantee_facility_id)))
      )
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.has_category_consent(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.has_category_consent(uuid, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_get_clinician_summary — the audited cross-actor point-of-care read (ENC-03).
--     gate → (correlated) log READ → set bypass → project summary + timeline → re-close → return.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_clinician_summary(
  p_patient_id     uuid,
  p_correlation_id uuid DEFAULT NULL,
  p_purpose        text DEFAULT 'treatment'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid                    uuid;
  v_active_facility        uuid;
  v_consent_whole          boolean;
  v_consent_encounters     boolean;
  v_consent_prescriptions  boolean;
  v_consent_labs           boolean;
  v_skip_audit             boolean := false;
  v_summary                jsonb;
  v_timeline               jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Active-provider gate (Rule 2, matching …0058): a SUSPENDED provider keeps their
  -- facility_membership row, so has_patient_access branch-2 (has_facility_access, which does NOT
  -- check coarse status) alone would let them log a READ + open the summary. is_active is the gate.
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Consent gate (…0027 shape): whole-record access — a whole-scope consent, the active-encounter
  -- treatment grant (…0038 branch 2), break-glass, or proxy. A category-only consent does NOT open
  -- the point-of-care summary on its own (you must be treating / hold whole consent to open it);
  -- it only WIDENS the matching category once you are in.
  IF NOT (SELECT authz.has_patient_access(p_patient_id, NULL)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Correlation dedup (Review MEDIUM / D4-10): if THIS open's correlated READ already exists (the
  -- …0058 bootstrap wrote it, or a prior summary read did), do NOT write a second READ row.
  IF p_correlation_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM authz.audit_log al
    WHERE al.action = 'READ'
      AND al.table_name = 'patients'
      AND al.row_pk = p_patient_id
      AND al.new_data ->> 'correlation_id' = p_correlation_id::text
  ) THEN
    v_skip_audit := true;
  END IF;

  -- AUDIT-02: log the cross-actor READ BEFORE the bypass flag is set (so the row exists regardless
  -- of what the projection returns). Never fewer than one READ per genuine open.
  IF NOT v_skip_audit THEN
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (
      v_uid,
      (SELECT authz.current_role_at(NULL)),
      'patients',
      p_patient_id,
      'READ',
      jsonb_build_object(
        'op',             'clinician_summary',
        'purpose',        p_purpose,
        'correlation_id', COALESCE(p_correlation_id, gen_random_uuid())::text
      )
    );
  END IF;

  -- Resolve the caller's ACTIVE FACILITY for the Private facility-scoping: the in-progress
  -- encounter's org (the treatment grant this open minted), else their primary membership (…0058 idiom).
  SELECT e.organization_id INTO v_active_facility
  FROM public.encounters e
  WHERE e.patient_id = p_patient_id
    AND e.status = 'in-progress'
    AND (SELECT authz.has_facility_access(e.organization_id))
  ORDER BY e.period_start DESC NULLS LAST
  LIMIT 1;

  IF v_active_facility IS NULL THEN
    SELECT fm.facility_id INTO v_active_facility
    FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
    ORDER BY fm.facility_id NULLS LAST
    LIMIT 1;
  END IF;

  -- Per-category explicit consent (Private → a NON-consented category is facility-scoped below).
  v_consent_whole         := (SELECT authz.has_category_consent(p_patient_id, NULL));
  v_consent_encounters    := v_consent_whole OR (SELECT authz.has_category_consent(p_patient_id, 'encounters'));
  v_consent_prescriptions := v_consent_whole OR (SELECT authz.has_category_consent(p_patient_id, 'prescriptions'));
  v_consent_labs          := v_consent_whole OR (SELECT authz.has_category_consent(p_patient_id, 'labs'));

  -- Transaction-local bypass — enables the self-or-bypass RLS policies for the projection SELECTs
  -- only (a vaulted row is STILL denied by the …0055 vault predicate ANDed after the bypass group).
  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  -- ── The SAFETY SUMMARY (4 groups). Allergies feed the D4-26 prescribe check (flagged highest in
  --    the UI). NO narrative decryption (the summary does not need it). ──────────────────────────
  SELECT jsonb_build_object(
    -- Allergies: no consent category exists for them → whole-consent OR patient-asserted OR the
    -- allergy's source-encounter facility = the active facility. Vaulted allergies excluded.
    'allergies', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'id',                  a.id,
               'code_system',         a.code_system,
               'code_code',           a.code_code,
               'code_display',        a.code_display,
               'clinical_status',     a.clinical_status,
               'verification_status', a.verification_status,
               'asserter',            a.asserter,
               'recorded_date',       a.recorded_date
             ) ORDER BY a.recorded_date DESC), '[]'::jsonb)
      FROM public.allergy_intolerances a
      WHERE a.patient_id = p_patient_id
        AND NOT authz.is_vault_blocked('allergy', a.id, p_patient_id)
        AND (
          v_consent_whole
          OR a.asserter = 'patient'
          OR (SELECT e.organization_id FROM public.encounters e WHERE e.id = a.source_encounter_id) = v_active_facility
        )
    ),
    -- Active problems (conditions with an active clinical status) → category 'encounters'.
    'active_problems', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'id',                  c.id,
               'code_system',         c.code_system,
               'code_code',           c.code_code,
               'code_display',        c.code_display,
               'clinical_status',     c.clinical_status,
               'verification_status', c.verification_status,
               'asserter',            c.asserter,
               'recorded_date',       c.recorded_date
             ) ORDER BY c.recorded_date DESC), '[]'::jsonb)
      FROM public.conditions c
      WHERE c.patient_id = p_patient_id
        AND c.clinical_status IN ('active', 'recurrence', 'relapse')
        AND NOT authz.is_vault_blocked('condition', c.id, p_patient_id)
        AND (
          v_consent_encounters
          OR c.asserter = 'patient'
          OR (SELECT e.organization_id FROM public.encounters e WHERE e.id = c.source_encounter_id) = v_active_facility
        )
    ),
    -- Current medications (active medication_requests) → category 'prescriptions'.
    'current_medications', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'id',                      m.id,
               'medication_code_system',  m.medication_code_system,
               'medication_code_code',    m.medication_code_code,
               'medication_code_display', m.medication_code_display,
               'status',                  m.status,
               'authored_on',             m.authored_on
             ) ORDER BY m.authored_on DESC), '[]'::jsonb)
      FROM public.medication_requests m
      WHERE m.patient_id = p_patient_id
        AND m.status = 'active'
        AND NOT authz.is_vault_blocked('medication_request', m.id, p_patient_id)
        AND (v_consent_prescriptions OR m.organization_id = v_active_facility)
    ),
    -- Recent results (the latest observations + diagnostic reports) → category 'labs'.
    'recent_results', (
      SELECT COALESCE(jsonb_agg(item ORDER BY occurred_at DESC NULLS LAST), '[]'::jsonb)
      FROM (
        SELECT o.effective_time AS occurred_at,
               jsonb_build_object(
                 'kind',           'observation',
                 'id',             o.id,
                 'code_display',   o.code_display,
                 'value_type',     o.value_type,
                 'value_quantity', o.value_quantity,
                 'value_unit',     o.value_unit,
                 'value_string',   o.value_string,
                 'status',         o.status,
                 'effective_time', o.effective_time
               ) AS item
        FROM public.observations o
        WHERE o.patient_id = p_patient_id
          AND NOT authz.is_vault_blocked('observation', o.id, p_patient_id)
          AND (v_consent_labs OR o.organization_id = v_active_facility)
        UNION ALL
        SELECT COALESCE(d.effective_time, d.issued_at),
               jsonb_build_object(
                 'kind',           'diagnostic_report',
                 'id',             d.id,
                 'code_display',   d.code_display,
                 'status',         d.status,
                 'effective_time', COALESCE(d.effective_time, d.issued_at)
               )
        FROM public.diagnostic_reports d
        WHERE d.patient_id = p_patient_id
          AND NOT authz.is_vault_blocked('diagnostic_report', d.id, p_patient_id)
          AND (v_consent_labs OR d.organization_id = v_active_facility)
        ORDER BY occurred_at DESC NULLS LAST
        LIMIT 8
      ) recent
    )
  )
  INTO v_summary;

  -- ── The denser cross-facility TIMELINE feed (encounters / reports / meds / observations),
  --    facility-scoped + vault-excluded, chronological. Titles from PLAINTEXT columns only —
  --    NO narrative decryption (the summary does not need it; a full decrypted timeline is the
  --    patient-owned api_get_my_timeline). ────────────────────────────────────────────────────
  SELECT COALESCE(jsonb_agg(item ORDER BY occurred_at DESC NULLS LAST), '[]'::jsonb)
  INTO v_timeline
  FROM (
    SELECT e.period_start AS occurred_at,
           jsonb_build_object(
             'entry_type',  'encounter',
             'resource_id', e.id,
             'occurred_at', e.period_start,
             'title',       COALESCE(NULLIF(e.diagnosis_display, ''), e.class_code, 'Visit'),
             'facility_id', e.organization_id,
             'status',      e.status
           ) AS item
    FROM public.encounters e
    WHERE e.patient_id = p_patient_id
      AND NOT authz.is_vault_blocked('encounter', e.id, p_patient_id)
      AND (v_consent_encounters OR e.organization_id = v_active_facility)

    UNION ALL
    SELECT COALESCE(d.effective_time, d.issued_at),
           jsonb_build_object(
             'entry_type',  'diagnostic_report',
             'resource_id', d.id,
             'occurred_at', COALESCE(d.effective_time, d.issued_at),
             'title',       COALESCE(NULLIF(d.code_display, ''), 'Report'),
             'facility_id', d.organization_id,
             'status',      d.status
           )
    FROM public.diagnostic_reports d
    WHERE d.patient_id = p_patient_id
      AND NOT authz.is_vault_blocked('diagnostic_report', d.id, p_patient_id)
      AND (v_consent_labs OR d.organization_id = v_active_facility)

    UNION ALL
    SELECT m.authored_on,
           jsonb_build_object(
             'entry_type',  'medication_request',
             'resource_id', m.id,
             'occurred_at', m.authored_on,
             'title',       COALESCE(NULLIF(m.medication_code_display, ''), 'Prescription'),
             'facility_id', m.organization_id,
             'status',      m.status
           )
    FROM public.medication_requests m
    WHERE m.patient_id = p_patient_id
      AND NOT authz.is_vault_blocked('medication_request', m.id, p_patient_id)
      AND (v_consent_prescriptions OR m.organization_id = v_active_facility)

    UNION ALL
    SELECT o.effective_time,
           jsonb_build_object(
             'entry_type',  'observation',
             'resource_id', o.id,
             'occurred_at', o.effective_time,
             'title',       COALESCE(NULLIF(o.code_display, ''), 'Observation'),
             'facility_id', o.organization_id,
             'status',      o.status
           )
    FROM public.observations o
    WHERE o.patient_id = p_patient_id
      AND NOT authz.is_vault_blocked('observation', o.id, p_patient_id)
      AND (v_consent_labs OR o.organization_id = v_active_facility)

    ORDER BY occurred_at DESC NULLS LAST
    LIMIT 50
  ) feed;

  -- Re-close the bypass immediately (defense-in-depth) — scope it to just the projection above.
  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  -- `access` carries the per-category consent flags + the resolved active facility so the client
  -- can render the quiet "Restricted — request access" state for a non-consented category (no PHI
  -- leaked). posture is the Wave-2 default 'private' (Plan 04-09 adds the Open-posture value).
  RETURN jsonb_build_object(
    'summary',  v_summary,
    'timeline', v_timeline,
    'access',   jsonb_build_object(
      'posture',                'private',
      'active_facility',        v_active_facility,
      'consent_whole',          v_consent_whole,
      'consent_encounters',     v_consent_encounters,
      'consent_prescriptions',  v_consent_prescriptions,
      'consent_labs',           v_consent_labs
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_clinician_summary(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_clinician_summary(uuid, uuid, text) TO authenticated;
