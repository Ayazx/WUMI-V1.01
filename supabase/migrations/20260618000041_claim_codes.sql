-- Migration 041 — public.patient_claim_codes + public.probe_rate_limit
-- (D2-05/§A4 claim flow, H2/H6, Review HIGH dev-seed-leakage)
--
-- ── Migration renumber (adjudicated — Plan-06 collision) ────────────────────────────────────
-- Plan 06 (wave 6, already revised) owns …0040 (api_card_and_consent_list.sql). This plan
-- (wave 7, later) renumbers its two migrations to …0041/…0042 to avoid the filename collision
-- (two files cannot share …0040). Both append cleanly after Plan 05/06's …0039/…0040 on a fresh
-- `supabase db reset`.
--
-- ── public.patient_claim_codes ───────────────────────────────────────────────────────────────
-- The credential that LINKs `auth.users` → an UNCLAIMED `public.patients` row (D2-05). Two kinds:
--   temp_password  — A4a: issued at provider-create time (Phase 4, ENC-01) alongside a GoTrue
--                     temp password; THIS plan builds only the forced-change SCREEN + (for the
--                     seeded local case) marking such a row redeemed — provider-side record
--                     CREATION with an email + temp password is explicitly OUT of this plan's
--                     scope (H4 — see the plan's Scope Guard).
--   printed_code   — A4b/A4c: a printed slip code a walk-in/self-signup patient redeems.
--
-- `code_hash` is `authz.claim_code_hash(code)` — the SEPARATE `claim_code_hmac_pepper_v1` Vault
-- secret bootstrapped in migration …0017 (H2). NEVER `authz.cnic_blind_index` / the CNIC pepper:
-- claim codes are an online-guessable credential with independent rotation/incident needs, so
-- coupling them to the CNIC security domain is eliminated by construction (T-02-42).
--
-- No client policy at all (RLS enabled, zero policies) — a claim code is read/redeemed ONLY
-- inside the SECURITY DEFINER RPCs in …0042 (api_probe_unclaimed_record /
-- api_claim_with_code), never via a direct client SELECT/UPDATE.
--
-- ── public.probe_rate_limit (H6 — race-free rate-limit store) ───────────────────────────────
-- The masked-probe RPC no longer does `SELECT count(*) ... THEN INSERT` (a classic TOCTOU: two
-- concurrent probes both pass). This table's PRIMARY KEY (actor_uid, probe_window_start) is the
-- UNIQUE target for an `INSERT ... ON CONFLICT (...) DO UPDATE SET attempt_count = ... + 1
-- RETURNING attempt_count` — atomic under concurrent callers, no read-then-write gap. It is rate-
-- limit bookkeeping, not PHI/clinical data, so it is listed in the D2-18 non-PHI allow-list
-- (audit_trigger_gate_test.sql, Plan 04) and carries no audit trigger of its own — the probe RPC
-- itself writes the per-probe 'PROBE' audit_log row (H6 mitigation, T-02-38).
--
-- ── Dev seed — LOCAL-ONLY via supabase/seed.sql, NEVER a migration DO-block (Review HIGH) ─────
-- The seeded unclaimed patient + printed claim code that the A4b/A4c legs target (UI-SPEC line
-- 305) is NOT created by this migration file. It is appended to `supabase/seed.sql` instead,
-- which `supabase db reset` runs ONLY on the local stack immediately after every migration (D-02)
-- — `supabase db push` (the command that deploys to `wumi-health-dev`/prod) NEVER executes
-- seed.sql, so a cloud apply of THIS migration creates zero rows and is a no-op for seed data by
-- construction (not by a runtime guard that could be defeated by an unusual `current_setting`/
-- `current_database()` value on a future cloud environment). This is the SAME mechanism the
-- Phase-1 dev-backdoor accounts already rely on (seed.sql header, "DEVELOPMENT SEED ONLY ...
-- never run against production") — reusing an already-audited local-only seam rather than
-- inventing a new, less certain one. The FND-06 debug-menu path targets this same seeded row.
--
-- Depends on: migration 017 (authz.claim_code_hash), migration 018 (authz.audit_row), migration
-- 020 (public.patients — this table's FK target). Portable standard SQL (D-02): idempotent;
-- no secrets (code_hash values are computed via the Vault-keyed helper, never stored as a literal).

CREATE TABLE public.patient_claim_codes (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id    uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  code_hash     bytea NOT NULL,     -- authz.claim_code_hash(code) — SEPARATE claim-code pepper (H2)
  kind          text NOT NULL CHECK (kind IN ('temp_password', 'printed_code')),
  status        text NOT NULL DEFAULT 'active'
                  CHECK (status IN ('active', 'redeemed', 'expired', 'admin_review')),
  attempt_count int NOT NULL DEFAULT 0,
  expires_at    timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_patient_claim_codes_patient_id ON public.patient_claim_codes (patient_id);

ALTER TABLE public.patient_claim_codes ENABLE ROW LEVEL SECURITY;

-- NO client policy of any kind — read/redeem is RPC-only (public.api_probe_unclaimed_record /
-- public.api_claim_with_code, migration …0042). A client cannot list, guess-and-check, or forge a
-- claim code via PostgREST at all (T-02-42).
REVOKE ALL ON public.patient_claim_codes FROM anon, authenticated;

CREATE TRIGGER patient_claim_codes_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.patient_claim_codes
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ── public.probe_rate_limit (H6) ─────────────────────────────────────────────────────────────
CREATE TABLE public.probe_rate_limit (
  actor_uid          uuid NOT NULL,
  probe_window_start timestamptz NOT NULL,
  attempt_count      int NOT NULL DEFAULT 1,
  PRIMARY KEY (actor_uid, probe_window_start)
);

ALTER TABLE public.probe_rate_limit ENABLE ROW LEVEL SECURITY;

-- NO client policy — written ONLY by the DEFINER probe RPC via INSERT ... ON CONFLICT (H6).
REVOKE ALL ON public.probe_rate_limit FROM anon, authenticated;

-- No audit trigger: rate-limit bookkeeping, not a PHI/clinical resource (D2-18 non-PHI allow-list
-- note — add 'probe_rate_limit' to audit_trigger_gate_test.sql's pinned allow-list, Plan 04's
-- gate, alongside code_systems/facilities/profiles/pdpb_consents/outbox_entries).
