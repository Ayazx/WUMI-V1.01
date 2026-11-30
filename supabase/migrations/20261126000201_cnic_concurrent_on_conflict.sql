-- P-12 concurrency: CNIC unique violation under concurrency maps to canonical already_active / cnic_matches_existing_record; no partial commit; no dup. LOCAL-ONLY additive.
CREATE OR REPLACE FUNCTION public.api_register_patient_impl(
  p_cnic text,
  p_given_name text,
  p_family_name text,
  p_birth_date date,
  p_gender text,
  p_phone text,
  p_email text DEFAULT NULL::text,
  p_organization_id uuid DEFAULT NULL::uuid
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $s2$
DECLARE
  v_uid         uuid;
  v_org         uuid;
  v_org_count   int;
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

  IF p_organization_id IS NOT NULL THEN
    v_org := p_organization_id;
  ELSE
    SELECT count(*)::int, (array_agg(fm.facility_id))[1]
      INTO v_org_count, v_org
      FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now());
    IF v_org_count <> 1 THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  -- Provider authorization (Review HIGH, T-04-05): the caller must be an active provider holding
  -- encounter.write OR patient.register at their acting facility — NOT a patient (whose self-identity path is …0039).
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT ((SELECT authz.has_permission('encounter.write', v_org)) OR (SELECT authz.has_permission('patient.register', v_org))) THEN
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

  INSERT INTO public.patients (user_id, app_id, given_name, family_name, gender, birth_date, phone, managing_organization)
  VALUES (
    NULL,
    authz.issue_app_id(),
    p_given_name,
    p_family_name,
    p_gender,
    p_birth_date,
    v_phone_norm,
    v_org
  )
  RETURNING id, app_id INTO v_patient_id, v_app_id;

  -- CNIC identifier — encrypted value + blind index (…0039 create-path idiom). CNIC verification
  -- flows the D2-06 NADRA seam and is 'unverified' until e-KYC is activated (never faked).
  INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
  VALUES (v_patient_id, 'cnic', v_cnic_system, authz.encrypt_phi(p_cnic), v_bidx)
  ON CONFLICT (value_bidx) WHERE type='cnic' AND value_bidx IS NOT NULL DO NOTHING;
  IF NOT FOUND THEN
    SELECT pi.patient_id, p.user_id INTO v_owner_id, v_owner_user
      FROM public.patient_identifiers pi
      JOIN public.patients p ON p.id = pi.patient_id
     WHERE pi.type = 'cnic' AND pi.value_bidx = v_bidx
     LIMIT 1;
    IF v_owner_user IS NOT NULL THEN
      DELETE FROM public.patients WHERE id = v_patient_id;
      RETURN jsonb_build_object('status', 'already_active', 'patient_id', v_owner_id);
    END IF;
    RAISE EXCEPTION 'cnic_matches_existing_record' USING ERRCODE = 'P0001';
  END IF;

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
$s2$;

REVOKE ALL ON FUNCTION public.api_register_patient_impl(text,text,text,date,text,text,text,uuid)
  FROM PUBLIC, anon, authenticated;
