-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 120 (Phase 7 · plan 07-10) — pg_cron, ENABLED BY MIGRATION.
--
-- This file does one thing: it makes the scheduler exist, portably, with a loud post-assert. The
-- jobs themselves are scheduled in `…0121` — see PORTABILITY TRAP 3 below for why that split is
-- not cosmetic.
--
-- ── WHY A MIGRATION AND NOT A DASHBOARD TOGGLE (ENGINEERING.md §2, cloud-portability) ─────────────
-- Every fix on this project must hold on cloud `wumi-health-dev`, expressed in migrations/SQL —
-- never a local-only Docker or `config.toml` setting. 07-RESEARCH.md LBF-1 established from four
-- primary sources that the hosted platform allows the non-superuser `postgres` role to create
-- pg_cron, because it is listed in `supautils.privileged_extensions` and supautils escalates to
-- `supabase_admin`. `supabase db push` and `supabase db reset` both connect as `postgres` — the
-- same role the SQL editor uses — so anything the documented SQL install path can do, a migration
-- can do. No dashboard step is required.
--
-- ── WHAT WAS OBSERVED, NOT CITED ────────────────────────────────────────────────────────────
-- Wave-0 spike G1 (plan 07-01, 07-01-SUMMARY.md) ran this on the LOCAL stack and read the real
-- catalog rows back:
--     extname|extversion|ext_schema   ->  pg_cron|1.6.4|pg_catalog
--     jobid|jobname|schedule|command|nodename|nodeport|database|username|active
--     1|wumi_g1_spike_probe|*/5 * * * *|select 1|localhost|5432|postgres|postgres|t
-- so `cron.schedule()` works despite `postgres` holding only SELECT on `cron.job` (pg_cron's C
-- code elevates internally to the extension owner). 1.6.4 supports NAMED jobs, which is what makes
-- re-running this pair idempotent — re-scheduling an existing NAME upserts.
--
-- Re-measured in THIS plan, inside a rolled-back transaction, before a line of it was committed:
--   • the extension lands in `pg_catalog` (trap 1 below), version 1.6.4;
--   • the image's event trigger `issue_pg_cron_access` IS present locally (1 row in
--     `pg_event_trigger`) — so the grants below are belt-and-braces, not the live mechanism;
--   • `postgres` holds **SELECT only** on `cron.job` after CREATE EXTENSION, and STILL only SELECT
--     after the two documented GRANT lines run. RESEARCH called those lines "harmless"; that is
--     now MEASURED rather than assumed. They cannot re-open `cron.job` writes because `postgres`
--     does not own that table and can only pass on what it holds WITH GRANT OPTION;
--   • `postgres` holds DELETE on `cron.job_run_details` — which is what makes `…0121`'s retention
--     job possible at all.
--
-- ── PORTABILITY TRAP 1 — the schema is FORCE-OVERRIDDEN ─────────────────────────────────────
-- `supautils.extensions_parameter_overrides` pins pg_cron to `pg_catalog`. This project's house
-- form for extensions (used for pgcrypto / pgtap) names the `extensions` schema; for pg_cron that
-- form is silently rewritten. So the statement below writes what actually happens — the platform's
-- own documented install form — instead of a house convention that would quietly not apply. The
-- extension still creates its own `cron` schema, which is where `cron.job` and
-- `cron.job_run_details` live.
--
-- ── PORTABILITY TRAP 2 — cron expressions evaluate in the SERVER timezone (UTC on Supabase) ──
-- Nothing in this file encodes a time. `…0121` deliberately does not either: it schedules frequent
-- ticks and decides *inside SQL*, per facility, in that facility's own zone (D7-27). A PKT wall
-- clock written into a cron expression would be wrong for any future non-PK facility and would
-- silently drift the day boundary — the `…0072` class of bug this project already carries a scar
-- from.
--
-- ── PORTABILITY TRAP 3 — one migration file is ONE implicit transaction ─────────────────────
-- The Supabase CLI batches a file's statements into a single implicit transaction. `CREATE
-- EXTENSION` therefore lives HERE, alone, and every `cron.schedule(...)` call lives in the NEXT
-- migration, so the extension is committed before any job references it. It very likely works in
-- one file; splitting removes the question.
--
-- ── THE LOUD POST-ASSERT (mirrors the `…0100` publication assert) ────────────────────────────
-- A migration that "applied" while the extension is absent is a silent no-op that would only
-- surface months later as reminders nobody receives. The DO block at the end fails the migration
-- with a named, actionable exception instead. On the cloud pass this assert IS the proof (G2's
-- enablement leg was deliberately NOT run in Wave 0 — the cloud probe showed pg_cron *offered*
-- with an EMPTY `installed_version`, so cloud enablement is still unproven and belongs to 07-16).
-- If it ever fails on cloud, escalate to the founder with the dashboard path
-- (Integrations -> Cron -> Enable) — do NOT work around it, because a local-only enablement is
-- exactly the non-portable fix ENGINEERING.md §2 forbids.
--
-- Depends on: nothing in this repo (the extension is in the image's shared_preload_libraries, and
-- `cron.database_name = 'postgres'` matches both the local CLI database and the hosted one — both
-- re-read from `SHOW` on this stack, not transcribed). Portable standard SQL (D-02): idempotent
-- (`if not exists` + re-runnable GRANTs); no secrets; no local-only settings; no PHI.
-- ════════════════════════════════════════════════════════════════════════════════════════════

create extension if not exists pg_cron with schema pg_catalog;

-- The two lines the official install tab prescribes. Redundant with the image's
-- `issue_pg_cron_access` event trigger (measured present), and idempotent — kept so this migration
-- is still correct on an image whose event trigger is absent. Measured to be a no-op on `cron.job`
-- privileges, so they do not widen the platform's deliberate narrowing of that table.
grant usage on schema cron to postgres;
grant all privileges on all tables in schema cron to postgres;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- The post-assert. Reads the CATALOG, not the statement's own success.
-- ════════════════════════════════════════════════════════════════════════════════════════════
DO $$
DECLARE
  v_version text;
  v_schema  text;
BEGIN
  SELECT e.extversion, n.nspname
    INTO v_version, v_schema
  FROM pg_extension e
  JOIN pg_namespace n ON n.oid = e.extnamespace
  WHERE e.extname = 'pg_cron';

  IF v_version IS NULL THEN
    RAISE EXCEPTION
      'migration 120 FAILED: pg_cron is not present in pg_extension after CREATE EXTENSION. '
      'The reminder spine (migration 121) cannot be scheduled without it. On hosted Supabase, '
      'enable it from the dashboard (Integrations -> Cron -> Enable) and re-run; do NOT relax '
      'this assert and do NOT substitute a local-only enablement.'
      USING ERRCODE = 'P0001';
  END IF;

  -- The `cron` schema is a separate object from the extension's own schema (trap 1): the extension
  -- is pinned to pg_catalog but its tables live in `cron`. `…0121` writes to both.
  IF NOT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'cron') THEN
    RAISE EXCEPTION
      'migration 120 FAILED: pg_cron % exists but schema "cron" does not — cron.schedule() and '
      'cron.job would be unreachable in migration 121.', v_version
      USING ERRCODE = 'P0001';
  END IF;

  RAISE NOTICE 'migration 120: pg_cron % installed in schema %, cron schema present.',
    v_version, v_schema;
END $$;

-- ── NO `COMMENT ON EXTENSION` HERE, AND THAT IS DELIBERATE ──────────────────────────────────
-- The house style documents every object in the catalog, and the statement DOES succeed locally —
-- measured. But `pg_extension.extowner` for pg_cron is **supabase_admin**, not `postgres` (also
-- measured), and COMMENT requires ownership: the local container's role graph lets `postgres`
-- through, and there is no evidence the hosted one does. A decorative comment is not worth a
-- migration that can only fail on the database that actually matters (ENGINEERING.md §2). The
-- documentation lives in this header instead, where it is not a runtime risk.
