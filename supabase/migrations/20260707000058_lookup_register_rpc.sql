-- Migration 058 — the ENC-01 lookup + register + treatment-bootstrap RPCs (Plan 04-02).
--
-- Three plpgsql SECURITY DEFINER SET search_path='' RPCs, each with the REVOKE-FROM-
-- PUBLIC,anon + GRANT-TO-authenticated footer and `(SELECT auth.uid())` initPlan wraps
-- (the …0039 write-template shape + the …0027 audited-read bracket, copied — not called).
--
-- ── (1) public.api_lookup_patient — identity-only, NOT a clinical read (D4-10) ───────────────
-- Resolves a patient by CNIC blind-index OR the opaque QR card_token and returns identity /
-- demographics ONLY (App ID, name, DoB, gender, an optional photo path) + a `claim_state`
-- discriminator ('unclaimed' when user_id IS NULL, 'already_active' when user_id IS NOT NULL).
-- NO clinical projection. NO audit row on a bare not-found (the audited READ fires only when the
-- record is OPENED via api_start_treatment_encounter, below — T-04-04 / D4-10). Gated to an
-- ACTIVE PROVIDER (holds encounter.write at their acting facility) — a patient can never call it
-- to enumerate a CNIC → identity (Rule 2 authorization). This is deliberately NOT
-- api_resolve_card_token (…0027), which does a gated + AUDITED clinical projection and would be
-- CIRCULAR here — the treatment grant does not exist yet at lookup time.
--
-- ── (2) public.api_register_patient — the EXPLICIT provider-registration RPC (consensus #6) ──
-- The provider-authorized create path — NOT the patient self-identity path api_save_patient_identity
-- (…0039), which resolves the patient from (SELECT auth.uid()) and is the PATIENT'S own write. It:
-- re-checks the caller is an active PROVIDER (encounter.write), creates/links the D2-01 UNCLAIMED
-- public.patients row (App ID + card_token + CNIC blind-index identifier, the …0039 create-path
-- SHAPE copied), auto-selects the D2-05 claim path from email presence (email → a 'temp_password'
-- claim code + the email-delivery seam; no email → a 'printed_code' the provider hands over), and
-- generates + stores the (hashed) claim code. The provider is recorded as the registering actor
-- (the patients / patient_claim_codes AFTER triggers capture (SELECT auth.uid())). Duplicate-CNIC
-- routing differentiates claimed vs unclaimed (Review MEDIUM, D4-07):
--   • user_id IS NULL      → RAISE cnic_matches_existing_record (P0001) → client routes to the
--                            D2-05 claim-probe (a claimable record already exists).
--   • user_id IS NOT NULL  → RETURN {status:'already_active', patient_id} (a claimed account can
--                            NEVER be re-claimed — route the clinician to OPEN it, never to claim).
-- CNIC flows the D2-06 NADRA seam → 'unverified' (never faked — ENGINEERING §2); e-KYC activation is
-- credential-gated (D2-06). The email path's ACCOUNT-CREATION + sign-in-email DELIVERY is the
-- credential/edge-function seam (SMTP is cloud-only; a GoTrue account cannot be minted from a SQL
-- RPC) — the generated claim code is the real, redeemable fallback either way (api_claim_with_code,
-- …0042, redeems both kinds); see the SUMMARY's email-delivery seam note.
--
-- ── (3) public.api_start_treatment_encounter — the NON-CIRCULAR treatment bootstrap (HIGH #3) ─
-- Removes the circular "open the record before the encounter that mints the grant" design (Review
-- HIGH / Review MEDIUM): gate facility-permission → INSERT the FIRST in-progress encounter (THIS
-- mints the has_patient_access branch-2 grant, …0038) → write exactly ONE audited READ row for the
-- open carrying the purpose-of-use + a fresh correlation uuid → project the record UNDER the fresh
-- grant (the …0027 gate→log→bypass→project→re-close bracket, inline, so the SINGLE READ row carries
-- the purpose — api_get_patient_record has no purpose param and re-using it would emit a SECOND,
-- purpose-less READ row) → RETURN {encounter_id, correlation_id, record}. History reads (Plan 03)
-- reuse the same correlation id so an open logs ONE correlated READ, not duplicates. The client
-- renders the initial open from the returned `record` (one open = one READ row). A bare not-found
-- lookup writes NO audit row (only an OPEN does).
--
-- Depends on: migration 008 (authz.has_permission / has_facility_access / current_role_at /
-- is_active), migration 017 (authz.encrypt_phi / decrypt_phi / cnic_blind_index / claim_code_hash),
-- migration 018 (authz.audit_log — the READ INSERT), migration 020/021 (public.patients /
-- patient_identifiers), migration 022 (authz.issue_app_id), migration 027 (the audited-read bracket
-- being reused — api_get_patient_record itself is NOT modified), migration 030 (public.encounters),
-- migration 038 (has_patient_access branch 2 — the grant this bootstrap mints), migration 041
-- (public.patient_claim_codes), migration 042 (authz.normalize_pk_phone / patients.phone). Portable
-- standard SQL (D-02): idempotent (CREATE OR REPLACE); no secrets.

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_lookup_patient — identity-only lookup (CNIC or card_token), NO audit, provider-gated
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_lookup_patient(
  p_cnic       text DEFAULT NULL,
  p_card_token text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid         uuid;
  v_org         uuid;
  v_patient_id  uuid;
  v_out         jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Provider gate (Rule 2): the caller must be an active provider who can document encounters at
  -- their acting facility — NOT a patient (who has no facility membership). Resolve the acting
  -- facility (primary membership; a global membership matches any) then check encounter.write.
  SELECT fm.facility_id INTO v_org
  FROM public.facility_memberships fm
  WHERE fm.user_id = v_uid
  ORDER BY fm.facility_id NULLS LAST
  LIMIT 1;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_cnic IS NULL AND p_card_token IS NULL THEN
    RAISE EXCEPTION 'lookup_input_required' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the patient by whichever identifier was supplied. CNIC → the blind-index on
  -- patient_identifiers (never a direct patients.cnic column — there is none, H5). card_token →
  -- the opaque QR token on patients (the scan seam). No clinical join, no decrypt of anything but
  -- identity.
  IF p_card_token IS NOT NULL THEN
    SELECT p.id INTO v_patient_id
    FROM public.patients p
    WHERE p.card_token = p_card_token
    LIMIT 1;
  ELSE
    SELECT pi.patient_id INTO v_patient_id
    FROM public.patient_identifiers pi
    WHERE pi.type = 'cnic'
      AND pi.value_bidx = authz.cnic_blind_index(p_cnic)
    LIMIT 1;
  END IF;

  -- Bare not-found: NO audit row (D4-10 — only an OPEN is audited). Return an explicit
  -- found=false so the client offers "Register new".
  IF v_patient_id IS NULL THEN
    RETURN jsonb_build_object('found', false);
  END IF;

  SELECT jsonb_build_object(
    'found',       true,
    'patient_id',  p.id,
    'app_id',      p.app_id,
    'given_name',  p.given_name,
    'family_name', p.family_name,
    'gender',      p.gender,
    'birth_date',  p.birth_date,
    -- No photo storage exists until Plan 07 (write-Storage): read the forward-compatible
    -- fhir_extensions seam (honestly NULL for every row today — never a fabricated path).
    'photo_path',  p.fhir_extensions ->> 'photo_path',
    -- claim_state discriminator (D4-07): a claimed account (user_id set) cannot be re-claimed.
    'claim_state', CASE WHEN p.user_id IS NULL THEN 'unclaimed' ELSE 'already_active' END
  )
  INTO v_out
  FROM public.patients p
  WHERE p.id = v_patient_id;

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_lookup_patient(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_lookup_patient(text, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_register_patient — explicit provider-registration RPC (create unclaimed + claim path)
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_register_patient(
  p_cnic        text,
  p_given_name  text,
  p_family_name text,
  p_birth_date  date,
  p_gender      text,
  p_phone       text,
  p_email       text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid         uuid;
  v_org         uuid;
  v_bidx        bytea;
  v_owner_id    uuid;
  v_owner_user  uuid;
  v_patient_id  uuid;
  v_app_id      text;
  v_phone_norm  text;
  v_claim_kind  text;
  v_claim_path  text;
  v_claim_code  text;
  v_rand        bytea;
  v_cnic_system text := 'https://nadra.gov.pk/fhir/identifier/cnic';
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Provider authorization (Review HIGH, T-04-05): the caller must be an active provider holding
  -- encounter.write at their acting facility — NOT a patient (whose self-identity path is …0039).
  SELECT fm.facility_id INTO v_org
  FROM public.facility_memberships fm
  WHERE fm.user_id = v_uid
  ORDER BY fm.facility_id NULLS LAST
  LIMIT 1;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_cnic IS NULL OR NOT (p_cnic ~ '^\d{13}$') THEN
    RAISE EXCEPTION 'invalid_cnic' USING ERRCODE = 'P0001';
  END IF;

  -- ── Duplicate-CNIC routing (D4-07 / Review MEDIUM) — claimed vs unclaimed differ ────────────
  v_bidx := authz.cnic_blind_index(p_cnic);
  SELECT pi.patient_id INTO v_owner_id
  FROM public.patient_identifiers pi
  WHERE pi.type = 'cnic' AND pi.value_bidx = v_bidx
  LIMIT 1;

  IF v_owner_id IS NOT NULL THEN
    SELECT p.user_id INTO v_owner_user FROM public.patients p WHERE p.id = v_owner_id;
    IF v_owner_user IS NOT NULL THEN
      -- ALREADY CLAIMED → a claimed account can never be re-claimed: RETURN a status (never RAISE,
      -- never route to the claim probe). The clinician OPENs the existing record instead.
      RETURN jsonb_build_object('status', 'already_active', 'patient_id', v_owner_id);
    ELSE
      -- UNCLAIMED → a claimable record already exists: RAISE the distinct signal the client routes
      -- to the D2-05 claim-probe (never a generic unique-violation, never a silent merge).
      RAISE EXCEPTION 'cnic_matches_existing_record' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  -- ── Create the UNCLAIMED patients row (D2-01 — user_id stays NULL until the patient claims) ──
  IF p_phone IS NOT NULL THEN
    v_phone_norm := authz.normalize_pk_phone(p_phone);
  END IF;

  INSERT INTO public.patients (user_id, app_id, given_name, family_name, gender, birth_date, phone)
  VALUES (
    NULL,
    authz.issue_app_id(),
    p_given_name,
    p_family_name,
    p_gender,
    p_birth_date,
    v_phone_norm
  )
  RETURNING id, app_id INTO v_patient_id, v_app_id;

  -- CNIC identifier — encrypted value + blind index (…0039 create-path idiom). CNIC verification
  -- flows the D2-06 NADRA seam and is 'unverified' until e-KYC is activated (never faked).
  INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
  VALUES (v_patient_id, 'cnic', v_cnic_system, authz.encrypt_phi(p_cnic), v_bidx);

  -- ── Auto-select the D2-05 claim path from email presence (the provider does not choose) ─────
  IF p_email IS NOT NULL AND length(trim(p_email)) > 0 THEN
    v_claim_kind := 'temp_password';   -- the patient will receive a sign-in email (delivery seam)
    v_claim_path := 'email';
  ELSE
    v_claim_kind := 'printed_code';    -- the provider hands the patient a printed claim slip
    v_claim_path := 'printed_code';
  END IF;

  -- Generate a real, crypto-random 6-digit claim code (OtpCodeField-compatible), store ONLY its
  -- hash (…0041 — the SEPARATE claim-code pepper, never the CNIC pepper), and return the plaintext
  -- ONCE to the registering provider. Redeemable via api_claim_with_code for BOTH kinds (…0042).
  v_rand := extensions.gen_random_bytes(3);
  v_claim_code := lpad(
    (((get_byte(v_rand, 0)::int * 65536) + (get_byte(v_rand, 1)::int * 256) + get_byte(v_rand, 2)::int)
       % 1000000)::text,
    6, '0');

  INSERT INTO public.patient_claim_codes (patient_id, code_hash, kind, status)
  VALUES (v_patient_id, authz.claim_code_hash(v_claim_code), v_claim_kind, 'active');

  RETURN jsonb_build_object(
    'status',      'registered',
    'patient_id',  v_patient_id,
    'app_id',      v_app_id,
    'claim_path',  v_claim_path,
    'claim_code',  v_claim_code,
    'cnic_verification', 'unverified'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_register_patient(text, text, text, date, text, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_register_patient(text, text, text, date, text, text, text)
  TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.api_start_treatment_encounter — the non-circular treatment bootstrap (open the record)
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_start_treatment_encounter(
  p_patient_id      uuid,
  p_organization_id uuid DEFAULT NULL,
  p_purpose         text DEFAULT 'treatment'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_org          uuid;
  v_encounter_id uuid;
  v_correlation  uuid;
  v_record       jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Purpose-of-use (D4-10, threaded into the audited READ so the patient sees WHY in access-history).
  IF p_purpose IS NULL OR p_purpose NOT IN ('treatment', 'emergency', 'administrative') THEN
    RAISE EXCEPTION 'invalid_purpose' USING ERRCODE = 'P0001';
  END IF;

  -- Acting facility (D4-04): the caller-supplied org, else their primary membership.
  v_org := p_organization_id;
  IF v_org IS NULL THEN
    SELECT fm.facility_id INTO v_org
    FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
    ORDER BY fm.facility_id NULLS LAST
    LIMIT 1;
  END IF;

  -- Facility-permission gate at the acting facility (belt-and-suspenders — the encounters INSERT
  -- policy re-checks the same, but the RPC runs SECURITY DEFINER / bypasses RLS, so re-check here).
  -- is_active closes the suspended-provider gap (a suspended user keeps their facility_membership
  -- row, so has_permission alone would still pass — the coarse-status check is the real gate).
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ── Mint the grant by CREATING the first in-progress encounter (…0038 branch 2). This is the
  --    non-circular pivot: the grant exists BEFORE the record is read (consensus HIGH #3). ──────
  INSERT INTO public.encounters
    (patient_id, organization_id, status, class_code, period_start, recorded_by)
  VALUES
    (p_patient_id, v_org, 'in-progress', 'AMB', now(), v_uid)
  RETURNING id INTO v_encounter_id;

  v_correlation := gen_random_uuid();

  -- ── ONE audited READ row for the OPEN, carrying the purpose-of-use + the correlation id (D4-10,
  --    T-04-04). Written BEFORE the projection bypass (the …0027 order), so the READ row exists
  --    regardless of the projection. api_get_patient_record is NOT reused here because it has no
  --    purpose param and would emit a SECOND, purpose-less READ row — this inline bracket keeps
  --    the open to exactly ONE correlated READ that carries the purpose. ─────────────────────────
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'patients',
    p_patient_id,
    'READ',
    jsonb_build_object(
      'op',             'treatment_open',
      'purpose',        p_purpose,
      'correlation_id', v_correlation::text,
      'encounter_id',   v_encounter_id::text
    )
  );

  -- Project the record UNDER the fresh grant (the …0027 gate→log→bypass→project→re-close bracket,
  -- inline). The txn-local bypass enables the patients self-or-bypass RLS for this projection only.
  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  SELECT jsonb_build_object(
    'id',          p.id,
    'app_id',      p.app_id,
    'given_name',  p.given_name,
    'family_name', p.family_name,
    'gender',      p.gender,
    'birth_date',  p.birth_date,
    'identifiers', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'type',   pi.type,
               'system', pi.system,
               'value',  authz.decrypt_phi(pi.value_cipher)
             )), '[]'::jsonb)
      FROM public.patient_identifiers pi
      WHERE pi.patient_id = p.id
    )
  )
  INTO v_record
  FROM public.patients p
  WHERE p.id = p_patient_id;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN jsonb_build_object(
    'encounter_id',   v_encounter_id,
    'correlation_id', v_correlation,
    'record',         v_record
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_start_treatment_encounter(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_start_treatment_encounter(uuid, uuid, text) TO authenticated;
