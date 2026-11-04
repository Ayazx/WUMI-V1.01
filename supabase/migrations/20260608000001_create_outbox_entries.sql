-- Migration: 001 — outbox_entries table (FND-07 / D-15) — portable standard SQL — no founder credentials required
--
-- Purpose: Persistent offline action queue matching the drift OutboxEntries table schema.
--          Every offline action queued on the client is persisted in drift (local SQLite)
--          and replayed against this server-side record when connectivity restores.
--          The idempotency_key UNIQUE constraint prevents double-writes when a replay
--          retry reaches the server after a dropped ACK (T-00-11).
--
-- Portability rules (Pattern 8 / D-02):
--   - Standard SQL only — no Postgres extensions, no region-locked features.
--   - No hardcoded project refs, Supabase URLs, or JWT secrets.
--   - CREATE TABLE IF NOT EXISTS — idempotent; safe to run on a fresh DB or retry.
--   - Tested locally via: supabase start && supabase db reset
--     (no cloud project / founder credentials required — Plan 05 CI gate is autonomous)
--
-- Column mapping to drift OutboxEntries table:
--   id              → BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY  (autoIncrement)
--   idempotency_key → TEXT NOT NULL UNIQUE                             (text().unique())
--   operation       → TEXT NOT NULL                                    (text())
--   payload         → TEXT NOT NULL                                    (text())
--   attempt_count   → INTEGER NOT NULL DEFAULT 0                      (integer().withDefault(0))
--   created_at      → TIMESTAMPTZ NOT NULL DEFAULT now()              (dateTime())
--   status          → TEXT NOT NULL DEFAULT 'pending' + CHECK        (text().withDefault('pending'))

CREATE TABLE IF NOT EXISTS outbox_entries (
    id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    idempotency_key TEXT        NOT NULL,
    operation       TEXT        NOT NULL,
    payload         TEXT        NOT NULL,
    attempt_count   INTEGER     NOT NULL DEFAULT 0,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    status          TEXT        NOT NULL DEFAULT 'pending',

    UNIQUE (idempotency_key),

    CONSTRAINT outbox_status_check
        CHECK (status IN ('pending', 'replaying', 'done', 'failed'))
);
