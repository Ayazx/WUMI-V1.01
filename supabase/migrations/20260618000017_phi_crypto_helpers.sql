-- Migration 017 — Vault-keyed pgcrypto envelope: encrypt_phi/decrypt_phi/cnic_blind_index
-- + a SEPARATE claim_code_hash (D2-17, AUDIT-04, H2)
--
-- Two independent security domains, two independent Vault secrets:
--   phi_dek_v1              — symmetric DEK for pgp_sym_encrypt/decrypt of free-text PHI
--                              (CNIC display value, sensitive clinical narratives).
--   cnic_hmac_pepper_v1     — keyed HMAC pepper for the CNIC blind index (deterministic,
--                              backs a UNIQUE partial index — see Plan 02-02).
--   claim_code_hmac_pepper_v1 — a SEPARATE keyed HMAC pepper for provider-created-record
--                              claim codes (Plan 02-09). NEVER shares the CNIC pepper: a
--                              rotation/incident in one domain must not force rotation of,
--                              or leak, the other (H2).
--
-- All FOUR helpers below are `plpgsql SECURITY DEFINER SET search_path = ''` (S1 — never
-- `LANGUAGE sql`; a plain-SQL SECURITY DEFINER function is INLINED by the planner, which
-- strips the DEFINER context and can re-trigger RLS recursion — ENGINEERING.md "What NOT to Use").
-- All FOUR are REVOKEd from PUBLIC/anon/authenticated — reachable only from inside another
-- SECURITY DEFINER function (a public.api_* wrapper or an AFTER trigger), never directly by
-- a client (RESEARCH.md Pitfall 2).
--
-- Key-value provenance: every secret VALUE below is generated OUT of source via
-- extensions.gen_random_bytes(32) at migration-apply time — no key literal is ever
-- committed (RESEARCH.md anti-pattern; ENGINEERING.md §11 "Hardcoded Supabase keys ... in
-- source"). The bootstrap is idempotent (`WHERE NOT EXISTS`) so re-running this migration
-- on an already-seeded database is a no-op.
--
-- ── Cloud-portable note (ENGINEERING.md §2, DF-19) ──────────────────────────────────────────
-- This migration creates the secret NAMES (phi_dek_v1, cnic_hmac_pepper_v1,
-- claim_code_hmac_pepper_v1) and their SQL surface. On `wumi-health-dev` the SAME
-- migration applies and creates its OWN independent secret VALUES via Vault (Vault secret
-- values are project-local — Supabase does not sync Vault contents between projects).
-- Ciphertext is therefore NEVER portable between local and cloud, or between cloud
-- environments — this is by design (RESEARCH.md Open Q3). No manual dashboard step is
-- required for the secret creation itself (it's plain SQL executed by the migration); the
-- DF-19 manual note in Plan 04's blocking-apply task is about verifying the migration
-- applied cleanly on `wumi-health-dev`, not about a Vault-specific dashboard action.
--
-- ── Local-dev key stability note (code review — "non-deterministic local master key") ──
-- Every `supabase db reset` re-runs this migration from scratch on an EMPTY vault.secrets
-- table, so the `WHERE NOT EXISTS` guard below re-creates BRAND NEW random secret values
-- every reset. Consequently, any cached/dumped local ciphertext from a PRIOR reset becomes
-- permanently undecryptable after a new reset. This is ACCEPTABLE and BY DESIGN: local test
-- data is fresh-per-reset (D-02 — the local stack is a disposable test env, never a
-- persistent store of real data), so no ciphertext is ever carried across a reset or across
-- environments. A developer who needs a STABLE local dataset across resets must set the
-- three secrets once out-of-band (e.g. seed.sql or a one-off `SELECT vault.create_secret`)
-- BEFORE this migration's guard would otherwise create fresh ones — do NOT weaken cloud key
-- management (e.g. by hardcoding a shared key) merely to make local resets deterministic.
--
-- Depends on: migration 003 (authz schema). pgcrypto + supabase_vault already ship enabled
-- on the local Supabase Postgres image (verified via `\df vault.*` / `\dx`), and are
-- guaranteed present on hosted Supabase — the CREATE EXTENSION IF NOT EXISTS below is a
-- portable no-op guard (D-02), not a requirement unmet today.

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS supabase_vault;

-- ── Bootstrap the three Vault secrets, idempotently, with out-of-source random values ──
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM vault.secrets WHERE name = 'phi_dek_v1') THEN
    PERFORM vault.create_secret(
      encode(extensions.gen_random_bytes(32), 'hex'),
      'phi_dek_v1',
      'PHI column DEK v1 — pgp_sym_encrypt/decrypt key for free-text PHI (CNIC display, clinical narratives).'
    );
  END IF;

  IF NOT EXISTS (SELECT 1 FROM vault.secrets WHERE name = 'cnic_hmac_pepper_v1') THEN
    PERFORM vault.create_secret(
      encode(extensions.gen_random_bytes(32), 'hex'),
      'cnic_hmac_pepper_v1',
      'CNIC blind-index HMAC pepper v1 — deterministic keyed hash backing the CNIC UNIQUE index.'
    );
  END IF;

  IF NOT EXISTS (SELECT 1 FROM vault.secrets WHERE name = 'claim_code_hmac_pepper_v1') THEN
    PERFORM vault.create_secret(
      encode(extensions.gen_random_bytes(32), 'hex'),
      'claim_code_hmac_pepper_v1',
      'Claim-code HMAC pepper v1 (H2) — SEPARATE from cnic_hmac_pepper_v1; independent security domain / independent rotation for provider-created-record claim codes (Plan 02-09).'
    );
  END IF;
END;
$$;

-- ── authz.encrypt_phi: non-deterministic pgp_sym_encrypt envelope ──────────────────────
CREATE OR REPLACE FUNCTION authz.encrypt_phi(p_plain text, p_key_name text DEFAULT 'phi_dek_v1')
RETURNS bytea
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_key text;
BEGIN
  IF p_plain IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name = p_key_name;
  IF v_key IS NULL THEN
    RAISE EXCEPTION 'phi_key_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- pgp_sym_encrypt uses a random session key/salt per call ⇒ non-deterministic ciphertext
  -- even for the same plaintext (T-02-01).
  RETURN extensions.pgp_sym_encrypt(p_plain, v_key);
END;
$$;

REVOKE ALL ON FUNCTION authz.encrypt_phi(text, text) FROM PUBLIC, anon, authenticated;

-- ── authz.decrypt_phi: the inverse ──────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION authz.decrypt_phi(p_cipher bytea, p_key_name text DEFAULT 'phi_dek_v1')
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_key text;
BEGIN
  IF p_cipher IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name = p_key_name;
  IF v_key IS NULL THEN
    RAISE EXCEPTION 'phi_key_not_found' USING ERRCODE = 'P0001';
  END IF;

  RETURN extensions.pgp_sym_decrypt(p_cipher, v_key);
END;
$$;

REVOKE ALL ON FUNCTION authz.decrypt_phi(bytea, text) FROM PUBLIC, anon, authenticated;

-- ── authz.cnic_blind_index: deterministic keyed HMAC → indexable/UNIQUE-able ────────────
CREATE OR REPLACE FUNCTION authz.cnic_blind_index(p_cnic text)
RETURNS bytea
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_pepper text;
BEGIN
  IF p_cnic IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT decrypted_secret INTO v_pepper FROM vault.decrypted_secrets WHERE name = 'cnic_hmac_pepper_v1';
  IF v_pepper IS NULL THEN
    RAISE EXCEPTION 'cnic_pepper_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- Same input + same pepper ⇒ same output (deterministic) ⇒ can back a UNIQUE index and an
  -- O(log n) equality lookup, while never revealing the CNIC itself (T-02-01).
  RETURN extensions.hmac(p_cnic, v_pepper, 'sha256');
END;
$$;

REVOKE ALL ON FUNCTION authz.cnic_blind_index(text) FROM PUBLIC, anon, authenticated;

-- ── authz.claim_code_hash: a SECOND, INDEPENDENT deterministic keyed HMAC (H2) ──────────
-- Deliberately its OWN function reading its OWN pepper (claim_code_hmac_pepper_v1) — never
-- cnic_hmac_pepper_v1. Plan 02-09 calls THIS for provider-created-record claim codes; the
-- claim-code security domain and the CNIC security domain must never share a key so that a
-- rotation or compromise of one pepper cannot be leveraged against the other (T-02-05b).
CREATE OR REPLACE FUNCTION authz.claim_code_hash(p_code text)
RETURNS bytea
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_pepper text;
BEGIN
  IF p_code IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT decrypted_secret INTO v_pepper FROM vault.decrypted_secrets WHERE name = 'claim_code_hmac_pepper_v1';
  IF v_pepper IS NULL THEN
    RAISE EXCEPTION 'claim_code_pepper_not_found' USING ERRCODE = 'P0001';
  END IF;

  RETURN extensions.hmac(p_code, v_pepper, 'sha256');
END;
$$;

REVOKE ALL ON FUNCTION authz.claim_code_hash(text) FROM PUBLIC, anon, authenticated;
