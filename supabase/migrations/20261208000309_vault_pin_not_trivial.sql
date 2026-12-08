-- Matrix D131: the vault accepted 111111 and 123456 as a PIN. Refuse repeated digits and straight runs.
CREATE OR REPLACE FUNCTION public.api_set_vault_pin(p_pin text, p_current_pin text DEFAULT NULL::text, p_account_password text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

  -- Matrix D131: 111111 / 123456 / 987654 are the first guesses against a 5-try lockout.
  IF p_pin ~ '^(.)\1{5}$' OR strpos('0123456789', p_pin) > 0 OR strpos('9876543210', p_pin) > 0 THEN
    RAISE EXCEPTION 'pin_too_simple' USING ERRCODE = 'P0001';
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
$function$;
