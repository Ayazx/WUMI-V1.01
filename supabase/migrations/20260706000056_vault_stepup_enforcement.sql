-- Migration 056 (Phase 3, DF-49 gap-closure) — Vault STEP-UP ENFORCEMENT (CRITICAL security fix).
--
-- ── The defect this migration closes (DF-49 — reproduced 2026-07-06) ─────────────────────────────────
-- Migration …0055 shipped a Vault whose 5-minute RLS-lifting grant was mintable WITHOUT any server-side
-- proof: public.api_vault_unlock(p_method) took only a *method label* (logged, never checked) and INSERTed
-- a vault_grants row for ANY authenticated patient session — so a vaulted clinical row went from denied
-- (RLS count 0) to visible (count 1) with NO PIN. public.api_verify_vault_pin was a SEPARATE client call
-- the server never required. And public.api_set_vault_pin did `ON CONFLICT DO UPDATE SET pin_hash=…` —
-- silently OVERWRITING an existing PIN with no proof. "A router overlay is not a data boundary" (D3-09)
-- was the whole point of DF-09; …0055 re-introduced exactly that hole one layer down (the grant, not the UI).
--
-- ── The fix — Option A (founder-decided 2026-07-06) ──────────────────────────────────────────────────
-- The SERVER ALWAYS verifies the 6-digit PIN before minting the unlock grant. Biometric is a CLIENT-side
-- convenience only: it releases the PIN from the device keystore and submits it to the SAME server verify
-- (no biometric-only server grant — that would need a WebAuthn-style device-key challenge we are not
-- building). Concretely, this forward-only migration (…0055 is NEVER edited — DDL is additive/idempotent):
--   (1) DROPs the vulnerable 1-arg public.api_vault_unlock(text) and REPLACEs it with
--       public.api_vault_unlock(p_pin text, p_method text) — which folds VERIFY + LOCKOUT + MINT into ONE
--       atomic RPC: it loads the caller's bcrypt PIN, honours the same 5-try/15-min lockout as
--       api_verify_vault_pin, and mints the grant ONLY on a correct PIN. A wrong/absent PIN RAISES and
--       mints NOTHING (the RLS deny stays up).
--   (2) DROPs public.api_set_vault_pin(text) and REPLACEs it with
--       public.api_set_vault_pin(p_pin, p_current_pin, p_account_password) — a first-time set needs no
--       proof, but CHANGING an existing PIN REQUIRES either the current PIN or the account password
--       (bcrypt-verified against auth.users, the exact api_verify_password pattern from …0016). No proof
--       ⇒ RAISE `pin_change_requires_proof`; the old hash is untouched.
--   (3) ADDs public.api_has_vault_pin() — the SERVER source of truth for "is a PIN set?", replacing the
--       client's local secure-storage hint (which was absent on a fresh install / new device and misrouted
--       the user into the silent-overwrite Set-PIN path).
--
-- api_verify_vault_pin (…0055) is intentionally LEFT in place: it is now unused by the unlock path but
-- harmless (still DEFINER + REVOKE'd), and existing pgTAP references it. The lockout semantics are folded
-- into api_vault_unlock so a wrong PIN on the unlock path counts toward the SAME cooldown.
--
-- ── No RLS recursion / advisor parity (unchanged from …0055) ─────────────────────────────────────────
-- Every function here is `LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''`, fully-qualified, with
-- `REVOKE ALL … FROM PUBLIC, anon` + `GRANT EXECUTE … TO authenticated` — the identical posture …0055
-- used for these RPCs. auth.uid() is initPlan-wrapped ((SELECT auth.uid())) so the cloud advisor stays
-- clean (…0047 parity). No table/policy/RLS change — this migration only replaces 2 RPCs + adds 1, so the
-- 7-table vault-deny and the masked-timeline seam from …0055 are untouched.
--
-- ── Chosen parameters (carried verbatim from …0055 so behaviour is continuous) ───────────────────────
--   • Grant window = 5 minutes.   • PIN lockout = 5 consecutive wrong tries → now() + 15 minutes cooldown;
--     a correct PIN resets the counter. A wrong PIN on the UNLOCK path increments the SAME counter.
--
-- Depends on: migration 013 (authz.record_security_event + the event_type CHECK), migration 016
-- (public.api_verify_password — the bcrypt-vs-auth.users step-up pattern reused here), migration 017
-- (extensions pgcrypto — crypt/gen_salt('bf')), migration 020 (public.patients), migration …0055 (the
-- vault_pin / vault_grants tables + authz.has_live_vault_grant this file's RPCs read/write). Portable
-- standard SQL (D-02); idempotent (DROP … IF EXISTS + CREATE OR REPLACE); no secrets; NO dev data.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_vault_unlock(p_pin, p_method) — the grant now REQUIRES a server-verified PIN.
--     Drop the vulnerable p_method-only 1-arg overload FIRST (else it stays callable → still exploitable),
--     then create the PIN-verified 2-arg form. VERIFY + LOCKOUT + MINT in ONE atomic DEFINER RPC.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- The old 1-arg api_vault_unlock(text) minted a grant with no proof — it MUST NOT survive this migration.
DROP FUNCTION IF EXISTS public.api_vault_unlock(text);

CREATE OR REPLACE FUNCTION public.api_vault_unlock(
  p_pin    text,
  p_method text DEFAULT 'pin'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_patient_id   uuid;
  v_row          public.vault_pin%ROWTYPE;
  v_matches      boolean;
  v_grant_id     uuid;
  v_expires      timestamptz;
  v_lock_after   constant int      := 5;                     -- lock after this many consecutive wrong tries
  v_lock_for     constant interval := interval '15 minutes'; -- cooldown once locked (mirrors api_verify_vault_pin)
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the caller's OWN patient row (the owner can only ever unlock their own Vault).
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  -- Load the server-side bcrypt PIN. No PIN set ⇒ there is nothing to verify against, so a grant CANNOT
  -- be minted (the client must set a PIN first — api_has_vault_pin drives that routing).
  SELECT * INTO v_row FROM public.vault_pin WHERE user_id = v_uid;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'pin_not_set' USING ERRCODE = 'P0001';
  END IF;

  -- While locked, refuse EVERY unlock (even with a correct PIN) until the cooldown clears (the lockout).
  IF v_row.locked_until IS NOT NULL AND v_row.locked_until > now() THEN
    RAISE EXCEPTION 'pin_locked' USING ERRCODE = 'P0001';
  END IF;

  -- The core fix: the grant is minted ONLY when the submitted PIN bcrypt-matches the stored hash.
  -- crypt(p_pin, stored_hash) re-derives the hash using the stored salt; it equals the stored hash iff
  -- p_pin is correct. Biometric (Option A) does not bypass this — it merely supplies the same PIN.
  v_matches := (p_pin IS NOT NULL AND v_row.pin_hash = extensions.crypt(p_pin, v_row.pin_hash));

  IF NOT v_matches THEN
    -- Wrong PIN → increment the SAME lockout counter; the Nth consecutive failure sets the cooldown.
    -- Mint NOTHING (the RLS deny stays up — the whole point of DF-49). RAISE so the client can branch.
    UPDATE public.vault_pin
      SET attempt_count = attempt_count + 1,
          locked_until  = CASE WHEN attempt_count + 1 >= v_lock_after
                               THEN now() + v_lock_for ELSE locked_until END,
          updated_at    = now()
      WHERE user_id = v_uid;
    RAISE EXCEPTION 'wrong_pin' USING ERRCODE = 'P0001';
  END IF;

  -- Correct PIN → reset the counter/lock, then mint the short grant (5-minute window — D3-09). Re-locks
  -- on expiry (no explicit revoke). This is the SAME vault_grants INSERT …0055 did, now proof-gated.
  UPDATE public.vault_pin
    SET attempt_count = 0, locked_until = NULL, updated_at = now()
    WHERE user_id = v_uid;

  v_expires := now() + interval '5 minutes';
  INSERT INTO public.vault_grants (patient_id, expires_at)
  VALUES (v_patient_id, v_expires)
  RETURNING id INTO v_grant_id;

  -- Record the step-up event (against the caller — a self-reported unlock, like biometric/MFA events).
  -- All-4-args to pin the 4-arg record_security_event overload (…0027 convention); the method label
  -- ('pin' | 'biometric') is metadata only now that the PIN proof is mandatory server-side.
  PERFORM authz.record_security_event(
    'vault_grant_issued',
    jsonb_build_object('method', p_method, 'grant_id', v_grant_id),
    NULL,
    NULL
  );

  RETURN jsonb_build_object('grant_id', v_grant_id, 'expires_at', v_expires);
END;
$$;

REVOKE ALL ON FUNCTION public.api_vault_unlock(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_vault_unlock(text, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_set_vault_pin(p_pin, p_current_pin, p_account_password) — overwriting an existing PIN
--     now REQUIRES proof. First-time set: no proof. Change: the current PIN OR the account password
--     (bcrypt-verified against auth.users, exactly like public.api_verify_password …0016). Drop the old
--     1-arg overload first so the unproven-overwrite signature cannot be called.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DROP FUNCTION IF EXISTS public.api_set_vault_pin(text);

CREATE OR REPLACE FUNCTION public.api_set_vault_pin(
  p_pin              text,
  p_current_pin      text DEFAULT NULL,
  p_account_password text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_existed    boolean;
  v_stored     text;        -- the existing bcrypt PIN hash (when v_existed)
  v_pwd_hash   text;        -- the account password hash from auth.users
  v_ok         boolean;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- A 6-digit numeric PIN (DF-33). The server never trusts the client's own validation.
  IF p_pin IS NULL OR p_pin !~ '^[0-9]{6}$' THEN
    RAISE EXCEPTION 'invalid_pin' USING ERRCODE = 'P0001';
  END IF;

  SELECT pin_hash INTO v_stored FROM public.vault_pin WHERE user_id = v_uid;
  v_existed := (v_stored IS NOT NULL);

  -- CHANGING an existing PIN requires proof (DF-49 (2)): the current PIN, or the account password. A
  -- first-time set (no existing hash) needs neither — there is nothing to protect yet.
  IF v_existed THEN
    v_ok := false;

    -- Proof A — the current Vault PIN (bcrypt crypt-compare against the stored hash).
    IF p_current_pin IS NOT NULL
       AND v_stored = extensions.crypt(p_current_pin, v_stored) THEN
      v_ok := true;
    END IF;

    -- Proof B — the account password (bcrypt-vs-auth.users, the api_verify_password pattern). Used by the
    -- forgot-PIN reset path (the user has no current PIN to give but can prove account ownership).
    IF NOT v_ok AND p_account_password IS NOT NULL AND p_account_password <> '' THEN
      SELECT encrypted_password INTO v_pwd_hash FROM auth.users WHERE id = v_uid;
      IF v_pwd_hash IS NOT NULL AND v_pwd_hash <> ''
         AND v_pwd_hash = extensions.crypt(p_account_password, v_pwd_hash) THEN
        v_ok := true;
      END IF;
    END IF;

    IF NOT v_ok THEN
      RAISE EXCEPTION 'pin_change_requires_proof' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  INSERT INTO public.vault_pin (user_id, pin_hash, attempt_count, locked_until, updated_at)
  VALUES (v_uid, extensions.crypt(p_pin, extensions.gen_salt('bf')), 0, NULL, now())
  ON CONFLICT (user_id) DO UPDATE
    SET pin_hash      = extensions.crypt(p_pin, extensions.gen_salt('bf')),
        attempt_count = 0,
        locked_until  = NULL,
        updated_at    = now();

  -- A genuine RESET (replacing an existing PIN — now proof-gated above) is a recordable security event;
  -- the very first set-up is not a "reset". The old PIN stops working the instant the hash is replaced.
  IF v_existed THEN
    PERFORM authz.record_security_event('vault_pin_reset', jsonb_build_object('reset', true), NULL, NULL);
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.api_set_vault_pin(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_set_vault_pin(text, text, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.api_has_vault_pin() — the SERVER source of truth for "is a PIN set?" (DF-49 (3)).
--     Replaces the client's local secure-storage hint, which was absent on a fresh install / new device
--     and misrouted the user into the (formerly unproven) Set-PIN overwrite path. DEFINER because
--     vault_pin is REVOKE'd from clients — the boolean is all the client gets (never the hash).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_has_vault_pin()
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
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  RETURN EXISTS (SELECT 1 FROM public.vault_pin WHERE user_id = v_uid);
END;
$$;

REVOKE ALL ON FUNCTION public.api_has_vault_pin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_has_vault_pin() TO authenticated;
