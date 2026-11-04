-- Migration 048 (Phase 3, Plan 03-02) — owner-decrypt read RPCs:
--   public.api_get_my_record()   — the caller's OWN patient record, decrypted server-side.
--   public.api_get_my_timeline() — the caller's reverse-chron clinical timeline (encounters +
--                                   diagnostic_reports + medication_requests + observations),
--                                   narratives decrypted, with optional type/date/facility filters.
--
-- ── The Q-02 answer: reuse the proven owner-decrypt building block (RESEARCH.md Pattern 1) ────
-- The founder pinned Q-02 ("the safest, most secure, standard-practice owner-decrypt read RPC").
-- The building block already exists: authz.decrypt_phi (…0017) reads the phi_dek_v1 Vault key via
-- vault.decrypted_secrets + pgp_sym_decrypt, and is REVOKE'd from clients (reachable only inside
-- another DEFINER function). So this file mirrors the PROVEN cross-actor read shape
-- api_get_patient_record (…0027) MINUS the two things that make it cross-actor:
--   • NO p_patient_id parameter — the owner can only ever read SELF; resolve their own patient row
--     from (SELECT auth.uid()).
--   • NO authz.has_patient_access consent gate — owner-self needs no consent.
--   • NO audit READ row — self-reads are UNAUDITED by design (D2-15). Decrypting the owner's own
--     data for the owner is not an access event; writing a READ row would pollute the patient's
--     own access-history (T-03-08, accept). This is the ONE line deleted from the …0027 shape.
-- KEPT verbatim from …0027: the `plpgsql SECURITY DEFINER SET search_path=''` skeleton (never
-- LANGUAGE sql — the planner inlines a SQL DEFINER function, strips the DEFINER context, and
-- re-triggers RLS recursion, T-03-06); the not_authenticated guard; the transaction-local
-- `set_config('wumi.bypass_audit_lock', …, true)` open→project→close bracket (admits the
-- self-or-bypass RLS SELECT for just the projection, never leaks past the RPC — PostgREST gives
-- each request its own txn); authz.decrypt_phi(...) on every *_cipher column; the
-- `REVOKE ALL … FROM PUBLIC, anon; GRANT EXECUTE … TO authenticated` footer.
--
-- ── Timeline efficiency (RESEARCH.md Pattern 2) ─────────────────────────────────────────────
-- ONE DEFINER RPC UNION-ALLs typed SELECTs over the 4 source tables (each already
-- idx_*_patient_id → an index scan per branch), emitting a common column set
-- (entry_type, resource_id, occurred_at, title, narrative, facility_id, status,
-- is_self_authored), then ORDER BY occurred_at DESC LIMIT/OFFSET. Filters
-- (p_types/p_from/p_to/p_facility_id) apply as `AND (p_types IS NULL OR entry_type = ANY(...))`
-- etc. NO persisted VIEW (a view runs under the CALLER's RLS with no bypass → ciphertext, and
-- can't paginate cleanly); NO N+1 client round-trips.
--
-- ── is_self_authored seam ────────────────────────────────────────────────────────────────────
-- None of the 4 clinical SOURCE tables carry an `asserter` column today (they are clinician-
-- authored — encounters/diagnostic_reports/medication_requests/observations). Patient-authored
-- rows (asserter='patient') live in allergy_intolerances/conditions (…0049), which are the
-- Medical-Info surface, NOT the D3-04 timeline UNION (per the plan's timeline spec, the UNION is
-- exactly those 4 clinical tables). So is_self_authored is emitted as FALSE here. When Phase 4
-- lets a patient author an encounter, add its asserter and switch that branch to
-- `(asserter='patient')` — the column set already carries the flag (a clean seam, no reshape).
--
-- ── Vault-exclusion seam (added by Plan 03-10 …0055 — NOT here) ──────────────────────────────
-- The Vault plan appends `AND NOT authz.is_vault_blocked('<type>', <t>.id, patient_id)` to each
-- branch below (the shared 7-table deny) + a separate masked-placeholder SELECT for locked rows
-- (title='Protected record', is_vaulted=true — never silently dropped, D3-07). Do NOT hard-code
-- any Vault logic here — this file leaves a clean seam (this comment) so the deny lands atomically
-- and uniformly in …0055 (a partial rollout is a hole, ENGINEERING.md §2.8 fix-everywhere).
--
-- Depends on: migration 020 (public.patients), migration 017 (authz.decrypt_phi + the phi_dek_v1
-- Vault secret), migration 025 (authz.is_patient_self — implicit via self-or-bypass RLS), the
-- clinical source tables …0030/0032/0033/0034 (each with idx_*_patient_id + self-or-bypass RLS).
-- Portable standard SQL (D-02): idempotent (CREATE OR REPLACE); no secrets.

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_get_my_record() — the owner's OWN patient record, decrypted server-side.
--     Read-side twin of api_get_patient_record (…0027) MINUS the p_patient_id param, the consent
--     gate, and the audit READ row (self-reads unaudited, D2-15).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_my_record()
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

  SELECT jsonb_build_object(
    'id',          p.id,
    'app_id',      p.app_id,
    'given_name',  p.given_name,
    'family_name', p.family_name,
    'gender',      p.gender,
    'birth_date',  p.birth_date,
    'phone',       p.phone,
    'managing_organization', p.managing_organization,
    'identifiers', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'type',   pi.type,
               'system', pi.system,
               'value',  authz.decrypt_phi(pi.value_cipher)   -- server-side decrypt; key stays in Vault
             )), '[]'::jsonb)
      FROM public.patient_identifiers pi
      WHERE pi.patient_id = p.id
    )
  )
  INTO v_out
  FROM public.patients p
  WHERE p.id = v_patient_id;

  -- Re-close the bypass immediately (defense-in-depth) — scope the window to just the SELECT above.
  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_my_record() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_record() TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_get_my_timeline(...) — the owner's reverse-chron clinical timeline.
--     UNION-ALL over encounters + diagnostic_reports + medication_requests + observations, each
--     narrative decrypted server-side, with optional type/date/facility filters + pagination.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_my_timeline(
  p_types       text[]      DEFAULT NULL,   -- filter to these entry_types (NULL = all) — D3-05
  p_from        timestamptz DEFAULT NULL,   -- occurred_at >= p_from (NULL = no lower bound)
  p_to          timestamptz DEFAULT NULL,   -- occurred_at <= p_to   (NULL = no upper bound)
  p_facility_id uuid        DEFAULT NULL,   -- filter to this facility (NULL = all)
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

  -- UNION-ALL the 4 clinical source tables into one typed common-column feed. Each source table
  -- is scoped to v_patient_id (index scan on idx_*_patient_id); the bypass flag above admits the
  -- self-or-bypass SELECT. Narratives are decrypted via authz.decrypt_phi (server-only). The
  -- Vault-exclusion predicate + masked placeholders are appended per-branch by …0055 (seam above).
  WITH feed AS (
    -- ── Encounters ──────────────────────────────────────────────────────────────────────────
    SELECT
      'encounter'::text                                            AS entry_type,
      e.id                                                          AS resource_id,
      e.period_start                                                AS occurred_at,
      COALESCE(NULLIF(e.diagnosis_display, ''), e.class_code, 'Visit') AS title,
      authz.decrypt_phi(e.note_cipher)                              AS narrative,
      e.organization_id                                             AS facility_id,
      e.status                                                      AS status,
      false                                                         AS is_self_authored
    FROM public.encounters e
    WHERE e.patient_id = v_patient_id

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
      false
    FROM public.diagnostic_reports d
    WHERE d.patient_id = v_patient_id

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
      false
    FROM public.medication_requests m
    WHERE m.patient_id = v_patient_id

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
      false
    FROM public.observations o
    WHERE o.patient_id = v_patient_id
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
