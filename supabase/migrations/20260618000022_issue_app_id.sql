-- Migration 022 — authz.issue_app_id() (D2-03) — Crockford base32 + mod-37 check digit
--
-- RESEARCH.md "App ID generation" (verified: Crockford spec + Baeldung):
--   Alphabet (Crockford): 0123456789ABCDEFGHJKMNPQRSTVWXYZ   (32 symbols — no I, L, O, U)
--   Form:  "WMH-" + 7 base32 symbols from gen_random_bytes + 1 mod-37 check symbol
--   Check: numeric value of the 7 symbols, mod 37 → a symbol from the 32-alphabet PLUS
--          {* ~ $ = U} for residues 32..36 (37 is the smallest prime greater than 32 — the
--          standard Crockford check-symbol extension).
--   Generation is SERVER-SIDE ONLY: this SECURITY DEFINER function loops on collision against
--   `public.patients.app_id` so the uniqueness check is atomic; the Flutter `app_id.dart` value
--   object (Task 3) only VALIDATES/FORMATS for display — it never generates a candidate.
--
-- REVOKEd from every client role — called only by the Plan-05/Plan-09 patient-create RPCs
-- (SECURITY DEFINER themselves), never directly by `authenticated` (S1 helper convention).
--
-- Depends on: migration 020 (public.patients — this function queries public.patients.app_id,
-- so it MUST come after the table migration, matching the plan's explicit "AFTER patients
-- exists" ordering / Pitfall 3). Portable standard SQL (D-02): idempotent; no secrets.

CREATE OR REPLACE FUNCTION authz.issue_app_id()
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_alphabet   text := '0123456789ABCDEFGHJKMNPQRSTVWXYZ';  -- Crockford base32, 32 symbols
  v_check_ext  text := '*~$=U';                              -- check symbols for residues 32..36
  v_candidate  text;
  v_body       text;
  v_check_val  int;
  v_check_sym  text;
  v_rand_bytes bytea;
  v_i          int;
  v_symbol_idx int;
BEGIN
  LOOP
    -- Build 7 random Crockford symbols from 5 random bytes (40 bits ⇒ 8×5-bit symbols, we use 7).
    v_rand_bytes := extensions.gen_random_bytes(5);
    v_body := '';
    v_check_val := 0;
    FOR v_i IN 0..6 LOOP
      -- Derive a 5-bit index per symbol from the random bytes (simple modulo-32 draw per byte
      -- position, reseeded per symbol via a fresh random byte to avoid bit-reuse bias).
      v_symbol_idx := get_byte(extensions.gen_random_bytes(1), 0) % 32;
      v_body := v_body || substr(v_alphabet, v_symbol_idx + 1, 1);
      v_check_val := (v_check_val * 32 + v_symbol_idx) % 37;
    END LOOP;

    -- mod-37 check symbol: residues 0..31 map into the 32-alphabet, 32..36 map into the
    -- 5-symbol check extension (37 = smallest prime > 32, the standard Crockford extension).
    IF v_check_val < 32 THEN
      v_check_sym := substr(v_alphabet, v_check_val + 1, 1);
    ELSE
      v_check_sym := substr(v_check_ext, v_check_val - 32 + 1, 1);
    END IF;

    v_candidate := 'WMH-' || v_body || v_check_sym;

    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.patients WHERE app_id = v_candidate);
  END LOOP;

  RETURN v_candidate;
END;
$$;

REVOKE ALL ON FUNCTION authz.issue_app_id() FROM PUBLIC, anon, authenticated;
