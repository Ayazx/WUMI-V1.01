-- Migration 108 (Phase 6, Plan 06-08) — D6-21: REFLECT THE DISPENSE IN THE PATIENT'S RECORD.
--
-- Extends public.api_get_my_timeline with a SIXTH UNION branch over public.medication_dispenses, so a
-- dispensed medication surfaces in the patient's own timeline. This is the "…reflected in the record"
-- half of RX-04 (SC3) and the last backend piece of it.
--
-- ── WHY THIS IS NEEDED AT ALL (D6-21 says "add a projection source IF needed" — it IS needed) ────────
-- …0073 UNIONs FIVE sources: encounters · diagnostic_reports · medication_requests · observations ·
-- service_requests (+ the masked vaulted placeholders). It does NOT read medication_dispenses. One
-- might assume the prescription's own status flip is enough — it is not, and D6-12 is exactly why:
-- a PARTIAL fill leaves medication_requests.status = 'active' (…0105's H3 rollup completes a script
-- only when the LAST authorised episode reaches the authorised quantity). So without this branch a
-- patient who collected 10 of their 30 tablets sees NOTHING in their record saying so — the fill is
-- invisible until (and unless) the script ever completes. Verified against …0073's live body in
-- pg_proc rather than inferred (M-004): `position('medication_dispense' in prosrc)` = 0.
--
-- ── APPEND-ONLY: …0073 IS NOT EDITED ────────────────────────────────────────────────────────────────
-- This is a separate migration that CREATE OR REPLACEs the function, re-emitting the …0073 body
-- VERBATIM plus the one new branch. The SIGNATURE is unchanged, so the …0073 REVOKE/GRANT footer still
-- holds; the footer is re-emitted anyway for portability (D-02) and because a CREATE OR REPLACE on a
-- cloud database that somehow lacked it must not leave the function ungranted.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- ⚠ M2 — THE CRASH WINDOW THIS MIGRATION WOULD OTHERWISE OPEN, AND WHY IT DOES NOT.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- `entry_type` is a CLOSED vocabulary on the client: TimelineEntry._entryTypeFromWire THROWS a
-- StateError on any unrecognized non-null value (deliberately — WR-07: contract drift must fail loudly
-- rather than render a row behind the wrong icon). The instant this branch emits 'medication_dispense'
-- to a client that does not know the word, the patient's WHOLE record page crashes — not one row.
-- The review found this as M2 (ORDERING): the emit was planned for wave 6 and the client arm for wave
-- 12, leaving a six-wave window in which any on-device dispense bricks the patient's timeline.
-- ⇒ The fix is ORDERING, not tolerance. The client arm (TimelineEntryType.medicationDispense + every
--   exhaustive switch) lands in the SAME PLAN as this file — see lib/features/timeline/domain/
--   timeline_entry.dart and test/features/timeline/timeline_entry_test.dart. The switch stays
--   EXHAUSTIVE and an unknown value still throws; nothing was weakened to a silent default.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- PARENT-VAULT PARITY (D6-11/D6-31, threat T-06-37) — the security property of this branch.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- medication_dispenses is NOT one of the 7 vaultable tables, so a dispense can never be vaulted in its
-- own right: is_vaulted=false, is_vault_member=false (the service_request branch's shape, …0073:143-153).
-- But it INHERITS its parent prescription's masking, keyed on md.medication_request_id — otherwise
-- vaulting a prescription would hide the script while its DISPENSE still announced the drug in the
-- same list, defeating the Vault for the exact records patients vault (HIV/psych/oncology — D6-28's
-- premise). Once the patient unlocks, is_vault_blocked returns false and the dispense resolves in
-- place, exactly like every other branch.
-- ⚠ NULL-SAFE, verified not assumed: authz.is_vault_blocked(…, NULL, …) returns FALSE (not NULL) —
--   its EXISTS() is false, and `false AND x` is false regardless. So an unlinked dispense is not
--   silently swallowed by a NULL predicate. Measured against the live function, not reasoned about.
--
-- ── NO SECOND MASKED PLACEHOLDER (deliberate — it would be a leak, not a courtesy) ───────────────────
-- …0073's masked branch re-adds every vaulted row as "Protected record" so the patient sees that
-- something is there. A dispense must NOT get one: its parent medication_request ALREADY emits a
-- placeholder, and adding a second would tell anyone reading the list that the vaulted prescription
-- HAS BEEN DISPENSED — a fact the mask exists to withhold. The count itself is the leak.
--
-- ── D6-17: an ENTERED-IN-ERROR dispense never surfaces ───────────────────────────────────────────────
-- `md.status <> 'entered-in-error'` — the same rule every other consumer applies (…0105's rollup,
-- …0106's lanes/draft). A corrected dispense stays in the table with its audit trail (never DELETE) but
-- leaves the patient's record, which is the whole point of a correction.
--
-- ── LEFT JOIN, not JOIN (M-030's shape: a NULL must not silently drop data) ──────────────────────────
-- medication_request_id is NULLABLE (…0035). An INNER JOIN would silently drop any unlinked dispense
-- from the patient's record — the same failure mode as the one-sided reference range that hid an entire
-- lipid panel. Nothing writes an unlinked dispense today (…0105 always sets it; measured: 0 rows), but
-- the record must not depend on that staying true. The title COALESCE already carries the fallback for
-- exactly this row, and the vault predicate is NULL-safe (above), so a LEFT JOIN is safe in both legs.
--
-- Depends on: 048/055/061/073 (the api_get_my_timeline lineage + authz.is_vault_blocked /
-- has_live_vault_grant), 034 (medication_requests.medication_code_display), 035 (medication_dispenses
-- + status/handed_over_at), 105 (medication_dispenses.dispensed_brand_text — the substituted product,
-- which is what the patient was actually handed and therefore what their record should name).
-- Portable standard SQL (D-02): idempotent (CREATE OR REPLACE); no secrets; applies on top of …0107.
-- Not a security widening: it projects rows the patient already owns, through the same vault predicate.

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
    -- ── ★ NEW (…0108, D6-21): MEDICATION DISPENSES — the pharmacy fulfilment, reflected in the
    --    patient's own record (RX-04 SC3). Like service_request this is NOT a vaultable table, so it
    --    is never a Vault member in its own right — but UNLIKE service_request it INHERITS its PARENT
    --    prescription's masking, keyed on medication_request_id (D6-11/31, T-06-37): vaulting a
    --    prescription must not leave its dispense announcing the drug in the same list.
    --
    --    Includes PARTIAL fills by construction: this branch reads the DISPENSE, not the script's
    --    status, so a 10-of-30 fill (which leaves the script 'active' — D6-12) surfaces immediately.
    --    That is the entire reason this branch exists.
    --
    --    title = what the patient was ACTUALLY HANDED (the substituted brand, D6-14) if recorded,
    --    else the prescribed drug, else a non-fabricated fallback. Never invents a product name.
    --    narrative = NULL: the only free text on a dispense is the D6-44 interaction-override note,
    --    which is the PHARMACIST's clinical justification to the prescriber, not a note to the
    --    patient — surfacing it here would publish an internal safety deliberation into the patient's
    --    record with no context (and it is encrypted precisely because it may carry PHI).
    SELECT
      'medication_dispense'::text,
      md.id,
      COALESCE(md.handed_over_at, md.created_at),
      COALESCE(NULLIF(md.dispensed_brand_text, ''),
               NULLIF(mr.medication_code_display, ''),
               'Medication dispensed'),
      NULL::text,
      md.organization_id,
      md.status,
      false,
      false,
      false
    FROM public.medication_dispenses md
    LEFT JOIN public.medication_requests mr ON mr.id = md.medication_request_id
    WHERE md.patient_id = v_patient_id
      -- D6-17: a corrected dispense leaves the record (the row + its audit trail stay in the table).
      AND md.status <> 'entered-in-error'
      -- Parent-vault parity. NULL-safe: is_vault_blocked(…, NULL, …) is FALSE, so an unlinked
      -- dispense is not silently swallowed by a NULL predicate (measured against the live function).
      AND NOT authz.is_vault_blocked('medication_request', md.medication_request_id, v_patient_id)

    UNION ALL
    -- ── MASKED VAULTED PLACEHOLDERS (D3-07) — every vaulted row of the 4 timeline source types is
    --    re-added with its content STRIPPED but its entry_type + occurred_at kept so it still sorts.
    --    These exist ONLY for vaulted rows, so is_vault_member is TRUE by construction.
    --    ⚠ medication_dispense is deliberately NOT added here: its parent medication_request already
    --    emits a placeholder, and a second one would reveal that the vaulted script HAS BEEN
    --    DISPENSED — the count is itself the leak the mask exists to prevent. ─────────────────────────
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

-- Signature unchanged → the …0073 footer still holds. Re-emitted for portability (D-02).
REVOKE ALL ON FUNCTION public.api_get_my_timeline(text[], timestamptz, timestamptz, uuid, int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_timeline(text[], timestamptz, timestamptz, uuid, int, int) TO authenticated;
