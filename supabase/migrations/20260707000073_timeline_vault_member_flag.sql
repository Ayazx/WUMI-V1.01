-- Migration 073 (Phase 4, Plan 04-12 close — DF-64 / handoff I5) — TIMELINE VAULT-MEMBERSHIP FLAG.
--
-- ── The bug ────────────────────────────────────────────────────────────────────────────────────────
-- A vaulted record's detail sheet offered "Add to Vault" (and the share block "Hide") instead of
-- "Remove"/"reveal". Root cause: the sheet had NO true membership signal — it keyed on `is_vaulted`,
-- which is a MASKING flag, not a membership flag. …0055 masks a vaulted row ONLY while no live grant is
-- held (`AND NOT authz.has_live_vault_grant(...)`), so once the patient unlocks (reveal-in-place), the
-- SAME row resolves through the four NORMAL UNION branches with `is_vaulted=FALSE` — and the sheet then
-- read that as "not a member" → showed Add. (Founder on-device 2026-07-10; pre-existing Phase-3.)
--
-- ── The fix (fix-everywhere, ENGINEERING.md §2.8) ────────────────────────────────────────────────────────
-- Project a SECOND boolean, `is_vault_member`, that is the TRUE membership of the record in the Vault,
-- independent of masking/grant state:
--   • the 4 normal timeline branches (encounter / diagnostic_report / medication_request / observation)
--     each compute `EXISTS(SELECT 1 FROM vault_items …)` for their own row — so a vaulted-but-unlocked
--     row now correctly reports member=TRUE while `is_vaulted=FALSE`;
--   • the masked-placeholder branch is TRUE by construction (it exists only for vaulted rows);
--   • the service_request (patient-fulfillable order) branch is FALSE — it is not one of the 7 vaultable
--     tables, so it can never be a member.
-- `is_vaulted` (masking) is left UNTOUCHED — the two flags are orthogonal. The Flutter model gains
-- `isVaultMember`; the detail sheet chooses Add vs Remove (and reveal vs hide) on it.
--
-- CREATE OR REPLACE the …0061 body VERBATIM + the one added projection per branch. No signature change,
-- so the …0061 REVOKE/GRANT footer still holds; re-emitted for portability (D-02). Idempotent; applies
-- on top of …0072. Not a security change (adds a projected boolean the patient already controls).
--
-- Depends on: 048/055/061 (the api_get_my_timeline lineage), 055 (public.vault_items + the masking
-- predicate + authz.has_live_vault_grant / authz.is_vault_blocked).

CREATE OR REPLACE FUNCTION public.api_get_my_timeline(
  p_types       text[]      DEFAULT NULL,
  p_from        timestamptz DEFAULT NULL,
  p_to          timestamptz DEFAULT NULL,
  p_facility_id uuid        DEFAULT NULL,
  p_limit       int         DEFAULT 50,
  p_offset      int         DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_out        jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  WITH feed AS (
    -- ── Encounters (vaulted rows EXCLUDED here — re-added masked below) ─────────────────────────
    SELECT
      'encounter'::text                                            AS entry_type,
      e.id                                                          AS resource_id,
      e.period_start                                                AS occurred_at,
      COALESCE(NULLIF(e.diagnosis_display, ''), e.class_code, 'Visit') AS title,
      authz.decrypt_phi(e.note_cipher)                              AS narrative,
      e.organization_id                                             AS facility_id,
      e.status                                                      AS status,
      false                                                         AS is_self_authored,
      false                                                         AS is_vaulted,
      EXISTS(SELECT 1 FROM public.vault_items vi
             WHERE vi.patient_id = v_patient_id
               AND vi.resource_type = 'encounter'
               AND vi.resource_id = e.id)                           AS is_vault_member
    FROM public.encounters e
    WHERE e.patient_id = v_patient_id
      AND NOT authz.is_vault_blocked('encounter', e.id, v_patient_id)

    UNION ALL
    -- ── Diagnostic reports ──────────────────────────────────────────────────────────────────
    SELECT
      'diagnostic_report'::text,
      d.id,
      COALESCE(d.effective_time, d.issued_at),
      COALESCE(NULLIF(d.code_display, ''), 'Report'),
      authz.decrypt_phi(d.conclusion_cipher),
      d.organization_id,
      d.status,
      false,
      false,
      EXISTS(SELECT 1 FROM public.vault_items vi
             WHERE vi.patient_id = v_patient_id
               AND vi.resource_type = 'diagnostic_report'
               AND vi.resource_id = d.id)
    FROM public.diagnostic_reports d
    WHERE d.patient_id = v_patient_id
      AND NOT authz.is_vault_blocked('diagnostic_report', d.id, v_patient_id)

    UNION ALL
    -- ── Medication requests (e-prescriptions) ───────────────────────────────────────────────
    SELECT
      'medication_request'::text,
      m.id,
      m.authored_on,
      COALESCE(NULLIF(m.medication_code_display, ''), 'Prescription'),
      authz.decrypt_phi(m.note_cipher),
      m.organization_id,
      m.status,
      false,
      false,
      EXISTS(SELECT 1 FROM public.vault_items vi
             WHERE vi.patient_id = v_patient_id
               AND vi.resource_type = 'medication_request'
               AND vi.resource_id = m.id)
    FROM public.medication_requests m
    WHERE m.patient_id = v_patient_id
      AND NOT authz.is_vault_blocked('medication_request', m.id, v_patient_id)

    UNION ALL
    -- ── Observations (vitals / labs) ────────────────────────────────────────────────────────
    SELECT
      'observation'::text,
      o.id,
      o.effective_time,
      COALESCE(NULLIF(o.code_display, ''), 'Observation'),
      authz.decrypt_phi(o.note_cipher),
      o.organization_id,
      o.status,
      false,
      false,
      EXISTS(SELECT 1 FROM public.vault_items vi
             WHERE vi.patient_id = v_patient_id
               AND vi.resource_type = 'observation'
               AND vi.resource_id = o.id)
    FROM public.observations o
    WHERE o.patient_id = v_patient_id
      AND NOT authz.is_vault_blocked('observation', o.id, v_patient_id)

    UNION ALL
    -- ── Patient-fulfillable orders (D4-23 / DF-46 — …0061 source) ────────────────────────────────
    --    Not one of the 7 vaultable tables → never a Vault member (is_vault_member = false).
    SELECT
      'service_request'::text,
      sr.id,
      sr.authored_on,
      COALESCE(NULLIF(sr.code_display, ''), 'Requested test'),
      NULL::text,
      sr.organization_id,
      sr.status,
      false,
      false,
      false
    FROM public.service_requests sr
    WHERE sr.patient_id = v_patient_id
      AND sr.fulfillment_actor = 'patient'
      AND sr.status IN ('active', 'draft', 'on-hold')

    UNION ALL
    -- ── MASKED VAULTED PLACEHOLDERS (D3-07) — every vaulted row of the 4 timeline source types is
    --    re-added with its content STRIPPED but its entry_type + occurred_at kept so it still sorts.
    --    These exist ONLY for vaulted rows, so is_vault_member is TRUE by construction. ──────────────
    SELECT
      vi.resource_type                                              AS entry_type,
      vi.resource_id                                                AS resource_id,
      CASE vi.resource_type
        WHEN 'encounter'          THEN (SELECT e.period_start   FROM public.encounters e          WHERE e.id = vi.resource_id)
        WHEN 'diagnostic_report'  THEN (SELECT COALESCE(d.effective_time, d.issued_at) FROM public.diagnostic_reports d WHERE d.id = vi.resource_id)
        WHEN 'medication_request' THEN (SELECT m.authored_on    FROM public.medication_requests m WHERE m.id = vi.resource_id)
        WHEN 'observation'        THEN (SELECT o.effective_time FROM public.observations o         WHERE o.id = vi.resource_id)
        ELSE NULL
      END                                                           AS occurred_at,
      'Protected record'::text                                      AS title,
      NULL::text                                                    AS narrative,
      NULL::uuid                                                    AS facility_id,
      NULL::text                                                    AS status,
      false                                                         AS is_self_authored,
      true                                                          AS is_vaulted,
      true                                                          AS is_vault_member
    FROM public.vault_items vi
    WHERE vi.patient_id = v_patient_id
      AND vi.resource_type IN ('encounter', 'diagnostic_report', 'medication_request', 'observation')
      AND NOT authz.has_live_vault_grant(v_patient_id)   -- only mask WHILE locked; once unlocked the real rows show
  )
  SELECT COALESCE(jsonb_agg(row_to_json(f)::jsonb ORDER BY f.occurred_at DESC NULLS LAST), '[]'::jsonb)
  INTO v_out
  FROM (
    SELECT *
    FROM feed
    WHERE (p_types       IS NULL OR entry_type  = ANY(p_types))
      AND (p_from        IS NULL OR occurred_at >= p_from)
      AND (p_to          IS NULL OR occurred_at <= p_to)
      AND (p_facility_id IS NULL OR facility_id  = p_facility_id)
    ORDER BY occurred_at DESC NULLS LAST
    LIMIT  GREATEST(p_limit, 0)
    OFFSET GREATEST(p_offset, 0)
  ) f;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_my_timeline(text[], timestamptz, timestamptz, uuid, int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_timeline(text[], timestamptz, timestamptz, uuid, int, int) TO authenticated;
