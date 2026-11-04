-- pgTAP smoke test: verifies the outbox_entries migration (Plan 03) applied
-- cleanly on a fresh local Postgres stack.
--
-- Run: supabase start && supabase db reset && supabase test db
-- (CI: step "supabase test db" in .github/workflows/ci.yml)
--
-- No founder credentials required — this runs against the local Docker stack.
-- The migration under test: supabase/migrations/20260608000001_create_outbox_entries.sql

BEGIN;

SELECT plan(6);

-- ── Table existence ────────────────────────────────────────────────────────

SELECT has_table(
  'public',
  'outbox_entries',
  'outbox_entries table exists (Plan 03 migration applied)'
);

-- ── Required columns ───────────────────────────────────────────────────────

SELECT has_column(
  'public',
  'outbox_entries',
  'idempotency_key',
  'idempotency_key column exists'
);

SELECT has_column(
  'public',
  'outbox_entries',
  'status',
  'status column exists'
);

SELECT has_column(
  'public',
  'outbox_entries',
  'payload',
  'payload column exists'
);

SELECT has_column(
  'public',
  'outbox_entries',
  'operation',
  'operation column exists'
);

-- ── Primary key ────────────────────────────────────────────────────────────

SELECT has_pk(
  'public',
  'outbox_entries',
  'outbox_entries has primary key'
);

SELECT * FROM finish();

ROLLBACK;
