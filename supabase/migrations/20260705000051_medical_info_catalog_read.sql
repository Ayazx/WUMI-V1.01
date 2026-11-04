-- Migration 051 (Phase 3, Plan 03-04) — the patient-reported medical-info read spine:
--   public.api_get_my_medical_info() — the caller's OWN allergies + conditions + blood-group
--                                      facts, decrypted server-side, split into TWO layers
--                                      (provider-recorded vs added-by-you) with a minimal
--                                      provenance label on the provider layer.
--   public.api_search_codes(...)     — a scoped, seeded-only coded-catalog search over
--                                      public.codes (the "search, not free-type" mechanism).
--
-- ── The two-layer owner-decrypt read (PAT-02 / PAT-05, D3-16) ────────────────────────────────
-- This is the read-side twin of api_get_my_record (…0048): it COPIES that proven owner-decrypt
-- shape verbatim and changes ONLY the projection. Kept from …0048:
--   • `plpgsql SECURITY DEFINER SET search_path=''` (NEVER LANGUAGE sql — the planner inlines a
--     SQL DEFINER function, strips the DEFINER context, and re-triggers RLS recursion, T-03-06).
--   • the not_authenticated / no_patient_record RAISEs (the owner can only read SELF; the patient
--     row is resolved from (SELECT auth.uid()), never a parameter).
--   • the transaction-local `set_config('wumi.bypass_audit_lock', …, true)` open→project→close
--     bracket (admits the self-or-bypass RLS SELECT for just the projection; PostgREST gives each
--     request its own txn so the flag never leaks past the RPC).
--   • `authz.decrypt_phi(note_cipher)` for the free-text narrative (server-only; the key stays in
--     the Vault, REVOKE'd from clients — T-03-13). The repository NEVER selects a *_cipher column
--     directly (a direct SELECT note_cipher returns bytea — asserted in asserter_integrity_test).
--   • the `REVOKE ALL … FROM PUBLIC, anon; GRANT EXECUTE … TO authenticated` footer.
-- DELETED from the …0048 shape: any audit READ row — self-reads are UNAUDITED by design (D2-15;
-- decrypting the owner's own facts for the owner is not an access event and must not pollute the
-- patient's own access-history).
--
-- The projection is a jsonb object with TWO arrays keyed on the `asserter` discriminator:
--   provider_recorded — asserter='practitioner' rows (READ-ONLY to the patient — PAT-05). Each
--     carries the fact fields PLUS a minimal provenance label {recorder_name, recorder_role,
--     facility_name, visit_date} enriched exactly like api_list_my_consents (…0040): a name/role/
--     facility/date label ONLY, NEVER the actor's contact details or any PHI (T-03-15). The
--     recorder_name comes from public.profiles.display_name; the role from the recorder's coarse
--     role; the facility + visit_date from the source_encounter_id → encounters path (both NULL
--     when the fact was not attached to a visit — the seed's clinician allergy has no encounter).
--   added_by_you     — asserter='patient' rows (editable via the RLS patient-write path).
-- Both allergy_intolerances AND conditions feed both layers (blood group is a conditions row under
-- urn:wumi:clinical-fact per …0049 — it surfaces in whichever layer its asserter puts it), each
-- item tagged with a `kind` ('allergy'|'condition') so the client renders the right section/icon
-- and targets the right table on edit/delete. Ordered recorded_date DESC.
--
-- ── api_search_codes: search, not free-type (D3-14/15, founder-mandated) ─────────────────────
-- public.codes (…0028) is the (system|code|display) catalog every clinical coded column FK's
-- against; the allergen catalog (urn:wumi:allergen) was seeded in …0050, LOINC/ICD-10 in …0028.
-- This RPC exposes a SCOPED substring search over it so the patient PICKS a seeded code instead of
-- free-typing one: `system = p_system AND display ILIKE '%'||p_query||'%'` ORDER BY display LIMIT.
-- It returns ONLY rows of the requested p_system (never leaks another system's codes) and ONLY
-- seeded rows (SNOMED stays UNSEEDED — DF-43 — so no fabricated SNOMED can ever be returned; the
-- medical-info "other / not listed" free-note is the honest uncatalogued fallback, ENGINEERING §2).
-- `plpgsql SECURITY DEFINER SET search_path=''` + the REVOKE/GRANT footer, same as every api_*.
--
-- Depends on: migration 020 (public.patients), migration 017 (authz.decrypt_phi + phi_dek_v1),
-- migration 049 (public.allergy_intolerances / public.conditions — the read source + asserter
-- discriminator), migration 028 (public.codes — the api_search_codes target + the FK), migration
-- 030 (public.encounters — the source_encounter_id → facility/visit-date provenance path),
-- migration 010/011 (public.profiles — recorder display-name join; public.facilities — facility
-- name; authz.user_coarse_roles — recorder role). Portable standard SQL (D-02): idempotent
-- (CREATE OR REPLACE); no secrets.

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_get_my_medical_info() — the owner's OWN allergies + conditions + blood group,
--     decrypted server-side, split into provider_recorded (read-only, provenance-labelled) and
--     added_by_you (editable) layers. Read-side twin of api_get_my_record (…0048) MINUS the audit
--     READ row (self-reads unaudited, D2-15).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_my_medical_info()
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

  -- Resolve the caller's OWN patient row (never a parameter — the owner can only read self).
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  -- Transaction-local bypass so the self-or-bypass RLS policies admit the projection SELECT.
  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  -- One CTE UNION-ALLs allergies + conditions into a common fact shape, tagged with `kind`
  -- (the table discriminator the client edits/deletes against) and enriched with the provenance
  -- label for provider rows (name/role/facility/visit-date ONLY — never contact/PHI, T-03-15).
  WITH facts AS (
    -- ── Allergies ─────────────────────────────────────────────────────────────────────────
    SELECT
      'allergy'::text            AS kind,
      a.id                        AS id,
      a.code_system               AS code_system,
      a.code_code                 AS code_code,
      a.code_display              AS code_display,
      a.clinical_status           AS clinical_status,
      a.verification_status       AS verification_status,
      authz.decrypt_phi(a.note_cipher) AS note,   -- server-side decrypt; key stays in Vault
      a.recorded_date             AS recorded_date,
      a.source_encounter_id       AS source_encounter_id,
      a.asserter                  AS asserter,
      a.recorder_user_id          AS recorder_user_id
    FROM public.allergy_intolerances a
    WHERE a.patient_id = v_patient_id

    UNION ALL
    -- ── Conditions (incl. the blood-group fact under urn:wumi:clinical-fact) ───────────────
    SELECT
      'condition'::text,
      c.id,
      c.code_system,
      c.code_code,
      c.code_display,
      c.clinical_status,
      c.verification_status,
      authz.decrypt_phi(c.note_cipher),
      c.recorded_date,
      c.source_encounter_id,
      c.asserter,
      c.recorder_user_id
    FROM public.conditions c
    WHERE c.patient_id = v_patient_id
  ),
  -- Build the client-facing JSON item per fact, folding in the provenance label ONLY for
  -- provider-recorded rows (patient rows carry no provenance label — they ARE the owner's).
  items AS (
    SELECT
      f.asserter,
      jsonb_build_object(
        'kind',                f.kind,
        'id',                  f.id,
        'code_system',         f.code_system,
        'code_code',           f.code_code,
        'code_display',        f.code_display,
        'clinical_status',     f.clinical_status,
        'verification_status', f.verification_status,
        'note',                f.note,
        'recorded_date',       f.recorded_date,
        'source_encounter_id', f.source_encounter_id,
        -- Minimal provenance label (provider rows only). NULL fields degrade gracefully in the UI
        -- (the seed's clinician allergy has a recorder but no source_encounter_id → NULL facility).
        'provenance',          CASE WHEN f.asserter = 'practitioner' THEN jsonb_build_object(
                                 'recorder_name', (SELECT pr.display_name FROM public.profiles pr
                                                    WHERE pr.id = f.recorder_user_id),
                                 'recorder_role', (SELECT ucr.role FROM authz.user_coarse_roles ucr
                                                    WHERE ucr.user_id = f.recorder_user_id),
                                 'facility_name', (SELECT fa.name
                                                     FROM public.encounters e
                                                     JOIN public.facilities fa
                                                       ON fa.id = e.organization_id
                                                    WHERE e.id = f.source_encounter_id),
                                 'visit_date',    (SELECT e.period_start FROM public.encounters e
                                                    WHERE e.id = f.source_encounter_id)
                               ) ELSE NULL END
      ) AS item,
      f.recorded_date
    FROM facts f
  )
  SELECT jsonb_build_object(
    'provider_recorded', (
      SELECT COALESCE(jsonb_agg(i.item ORDER BY i.recorded_date DESC), '[]'::jsonb)
      FROM items i WHERE i.asserter = 'practitioner'
    ),
    'added_by_you', (
      SELECT COALESCE(jsonb_agg(i.item ORDER BY i.recorded_date DESC), '[]'::jsonb)
      FROM items i WHERE i.asserter = 'patient'
    )
  )
  INTO v_out;

  -- Re-close the bypass immediately (defense-in-depth) — scope the window to just the SELECT above.
  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_my_medical_info() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_medical_info() TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_search_codes(p_system, p_query, p_limit) — scoped coded-catalog search over
--     public.codes (the "search, not free-type" mechanism, D3-14/15). Returns ONLY rows of the
--     requested system (never leaks another system's codes) and ONLY seeded rows (no fabricated
--     SNOMED — DF-43; the "other / not listed" free-note is the honest uncatalogued fallback).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_search_codes(
  p_system text,
  p_query  text,
  p_limit  int DEFAULT 20
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_out jsonb;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- A NULL/blank system or query can never match a real code — return an empty set rather than a
  -- full-catalog dump (the client also guards <2 chars, but the server never trusts the client).
  IF p_system IS NULL OR btrim(COALESCE(p_query, '')) = '' THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object('system', c.system, 'code', c.code, 'display', c.display)
           ORDER BY c.display
         ), '[]'::jsonb)
  INTO v_out
  FROM (
    SELECT c.system, c.code, c.display
    FROM public.codes c
    WHERE c.system = p_system
      -- Parameterized substring match — p_query is a bound parameter, never concatenated into the
      -- statement text; ILIKE '%'||p_query||'%' is escaped by the driver as a value, not SQL.
      AND c.display ILIKE '%' || p_query || '%'
    ORDER BY c.display
    LIMIT GREATEST(COALESCE(p_limit, 20), 0)
  ) c;

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_search_codes(text, text, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_search_codes(text, text, int) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) The patient-asserted-fact WRITE path — add / update / delete an asserter='patient' fact.
--
-- ── Why these are DEFINER RPCs and NOT a direct client .insert() (the genuine, non-stub path) ──
-- The …0049 free-text `note_cipher` MUST be written via authz.encrypt_phi (D2-17 — PHI is never
-- stored plaintext, a named prior-build defect). But `authenticated` has NO USAGE on schema authz
-- (authz.encrypt_phi is REVOKE'd from clients — the same key-isolation that makes the read path
-- server-only), so a direct client insert CANNOT produce a valid encrypted note — it could only
-- write the coded fields with a NULL note, dropping the "other / not listed" free-note the founder
-- mandated (UI-SPEC §6). So the write goes through a DEFINER RPC that encrypts the note
-- server-side, exactly like api_save_patient_identity encrypts identity PHI. The RPC HARD-CODES
-- asserter='patient' and resolves the caller's own patient_id from (SELECT auth.uid()) — the
-- patient can NEVER write an asserter='practitioner' row or another patient's row through it
-- (PAT-05 / T-03-12). recorder_user_id is set to auth.uid() server-side (the audit trigger also
-- captures the actor). The RLS patient-write policies (…0049) remain the belt to this RPC's braces.
--
-- p_kind selects the table ('allergy'→allergy_intolerances, 'condition'→conditions). The coded
-- (system, code, display) is FK-validated against public.codes (search-not-free-type). p_note is
-- optional (the free-note or a note alongside a coded pick). p_code_* may be NULL only for a pure
-- free-note fact whose substance is uncatalogued — BUT the composite FK requires either BOTH
-- (system, code) present-and-valid or BOTH NULL; a free-note therefore carries NULL code_* and a
-- non-null note (enforced below). No fabricated SNOMED is ever written (DF-43).
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- Shared guard: resolve + validate the caller's own patient_id, or RAISE.
CREATE OR REPLACE FUNCTION public.api_add_my_asserted_fact(
  p_kind                text,                 -- 'allergy' | 'condition'
  p_code_system         text    DEFAULT NULL,
  p_code_code           text    DEFAULT NULL,
  p_code_display        text    DEFAULT NULL,
  p_clinical_status     text    DEFAULT NULL,
  p_note                text    DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_new_id     uuid;
  v_cipher     bytea;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;
  IF p_kind NOT IN ('allergy', 'condition') THEN
    RAISE EXCEPTION 'invalid_fact_kind' USING ERRCODE = 'P0001';
  END IF;

  -- A fact must have SOMETHING to record: either a coded pick OR a free-note (UI-SPEC §6).
  -- The composite FK needs (system, code) to be BOTH present or BOTH absent — reject a partial.
  IF (p_code_system IS NULL) <> (p_code_code IS NULL) THEN
    RAISE EXCEPTION 'incomplete_code' USING ERRCODE = 'P0001';
  END IF;
  IF p_code_code IS NULL AND btrim(COALESCE(p_note, '')) = '' THEN
    RAISE EXCEPTION 'empty_fact' USING ERRCODE = 'P0001';
  END IF;

  -- Encrypt the free-text note server-side (never plaintext at rest — D2-17).
  v_cipher := CASE WHEN btrim(COALESCE(p_note, '')) = ''
                   THEN NULL ELSE authz.encrypt_phi(p_note) END;

  IF p_kind = 'allergy' THEN
    INSERT INTO public.allergy_intolerances
      (patient_id, code_system, code_code, code_display, clinical_status,
       verification_status, asserter, recorder_user_id, note_cipher)
    VALUES (
      v_patient_id, p_code_system, p_code_code, p_code_display, p_clinical_status,
      'unconfirmed', 'patient', v_uid, v_cipher)
    RETURNING id INTO v_new_id;
  ELSE
    INSERT INTO public.conditions
      (patient_id, code_system, code_code, code_display, clinical_status,
       verification_status, asserter, recorder_user_id, note_cipher)
    VALUES (
      v_patient_id, p_code_system, p_code_code, p_code_display, p_clinical_status,
      'unconfirmed', 'patient', v_uid, v_cipher)
    RETURNING id INTO v_new_id;
  END IF;

  RETURN v_new_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_add_my_asserted_fact(text, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_add_my_asserted_fact(text, text, text, text, text, text) TO authenticated;

-- ── Update: the owner edits their OWN asserter='patient' fact (clinical_status + note). The RLS
--    UPDATE policy (…0049) already gates on (is_patient_self AND asserter='patient'); this RPC
--    additionally re-checks asserter='patient' in its WHERE so a provider row is never touched. ─
CREATE OR REPLACE FUNCTION public.api_update_my_asserted_fact(
  p_kind            text,   -- 'allergy' | 'condition'
  p_id              uuid,
  p_clinical_status text DEFAULT NULL,
  p_note            text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_cipher     bytea;
  v_found      boolean;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;
  IF p_kind NOT IN ('allergy', 'condition') THEN
    RAISE EXCEPTION 'invalid_fact_kind' USING ERRCODE = 'P0001';
  END IF;

  v_cipher := CASE WHEN btrim(COALESCE(p_note, '')) = ''
                   THEN NULL ELSE authz.encrypt_phi(p_note) END;

  IF p_kind = 'allergy' THEN
    UPDATE public.allergy_intolerances
      SET clinical_status = COALESCE(p_clinical_status, clinical_status),
          note_cipher     = v_cipher,
          updated_at      = now()
      WHERE id = p_id AND patient_id = v_patient_id AND asserter = 'patient';
  ELSE
    UPDATE public.conditions
      SET clinical_status = COALESCE(p_clinical_status, clinical_status),
          note_cipher     = v_cipher,
          updated_at      = now()
      WHERE id = p_id AND patient_id = v_patient_id AND asserter = 'patient';
  END IF;

  GET DIAGNOSTICS v_found = ROW_COUNT;
  IF NOT v_found THEN
    -- The row does not exist, is not the caller's, or is a provider fact (PAT-05) — do not leak
    -- which. Same shape as the RLS deny (0 rows) surfaced as a clean not_authorized signal.
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.api_update_my_asserted_fact(text, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_update_my_asserted_fact(text, uuid, text, text) TO authenticated;

-- ── Delete: the owner removes their OWN asserter='patient' fact. A provider fact can never be
--    deleted (PAT-05) — the WHERE asserter='patient' + the RLS DELETE policy both deny it. ──────
CREATE OR REPLACE FUNCTION public.api_delete_my_asserted_fact(
  p_kind text,   -- 'allergy' | 'condition'
  p_id   uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_found      boolean;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;
  IF p_kind NOT IN ('allergy', 'condition') THEN
    RAISE EXCEPTION 'invalid_fact_kind' USING ERRCODE = 'P0001';
  END IF;

  IF p_kind = 'allergy' THEN
    DELETE FROM public.allergy_intolerances
      WHERE id = p_id AND patient_id = v_patient_id AND asserter = 'patient';
  ELSE
    DELETE FROM public.conditions
      WHERE id = p_id AND patient_id = v_patient_id AND asserter = 'patient';
  END IF;

  GET DIAGNOSTICS v_found = ROW_COUNT;
  IF NOT v_found THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.api_delete_my_asserted_fact(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_delete_my_asserted_fact(text, uuid) TO authenticated;
