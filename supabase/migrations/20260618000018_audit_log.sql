-- Migration 018 — append-only audit_log + AFTER-trigger writer + UPDATE/DELETE/TRUNCATE
-- immutability (D2-16, AUDIT-01/03)
--
-- One JSONB-based table in the unexposed `authz` schema captures every INSERT/UPDATE/DELETE
-- on any table that attaches authz.audit_row() as an AFTER trigger (every PHI table from
-- Plan 02-04 onward attaches it). This generalizes the proven authz.security_events
-- convention (migration 013 — S4): base table in `authz`, REVOKEd from client roles, writer
-- captures the actor server-side from (SELECT auth.uid()), never trusts a client-supplied id.
--
-- ── Immutability boundary — stated honestly (code review: "immutable even for owner" was
-- overstated) ──────────────────────────────────────────────────────────────────────────────
-- REVOKE UPDATE/DELETE on authz.audit_log FROM anon/authenticated/service_role, PLUS the
-- BEFORE UPDATE/DELETE (row-level) and BEFORE TRUNCATE (statement-level) triggers below make
-- the log append-only for every APP ROLE — anon, authenticated, and service_role. That is the
-- practical threat surface this migration defends (T-02-03).
--
-- What this migration explicitly does NOT defend, and MUST NOT be claimed to defend: a
-- Postgres table OWNER or SUPERUSER (the `postgres` role) CAN still run
-- `ALTER TABLE authz.audit_log DISABLE TRIGGER ALL` or `DROP TABLE authz.audit_log` — no SQL
-- mechanism inside a single Postgres database can prevent its own owner from doing this
-- (T-02-03b, disposition: accept in Phase 2 → detect in Phase 9). The Phase-9 seam is
-- hash-chaining (prev_hash/row_hash columns + a chained-hash trigger) which makes owner-level
-- tampering EVIDENT after the fact (a broken hash chain proves tampering occurred) — it does
-- NOT prevent it, and it is explicitly NOT built here. This append-only base + the BRIN(ts)
-- index below is the foundation Phase 9 extends.
--
-- Depends on: migration 003 (authz schema), migration 008 (authz.current_role_at, reused
-- here for actor_role — NOT redefined).

CREATE TABLE authz.audit_log (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  ts         timestamptz NOT NULL DEFAULT now(),
  actor_uid  uuid,                                     -- (SELECT auth.uid()) captured server-side in the trigger
  actor_role text,                                      -- authz.current_role_at(NULL) captured server-side
  table_name text NOT NULL,
  row_pk     uuid,
  action     text NOT NULL CHECK (action IN ('INSERT', 'UPDATE', 'DELETE', 'READ')),
  old_data   jsonb,
  new_data   jsonb
);

-- ENABLE RLS with NO policy defined for any client role ⇒ the table is unreadable via
-- PostgREST/RLS entirely, on top of the REVOKE below (belt-and-suspenders — matches the
-- authz.security_events precedent, migration 013).
ALTER TABLE authz.audit_log ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON authz.audit_log FROM anon, authenticated;

-- BRIN(ts): the table is physically insert-ordered (append-only) ⇒ a BRIN index on ts is
-- ~100s of times smaller than a BTREE and is the correct choice for "audit entries in this
-- time range" queries at scale.
CREATE INDEX audit_log_ts_brin ON authz.audit_log USING BRIN (ts);

-- BTREE(table_name, row_pk): the correct index for "full history of this specific record".
CREATE INDEX audit_log_row_btree ON authz.audit_log (table_name, row_pk);

-- ── authz.audit_row: the AFTER INSERT/UPDATE/DELETE writer, attached to every PHI table ──
CREATE OR REPLACE FUNCTION authz.audit_row()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, old_data, new_data)
  VALUES (
    (SELECT auth.uid()),
    (SELECT authz.current_role_at(NULL)),
    TG_TABLE_NAME,
    COALESCE(NEW.id, OLD.id),
    TG_OP,
    CASE WHEN TG_OP IN ('UPDATE', 'DELETE') THEN to_jsonb(OLD) END,
    CASE WHEN TG_OP IN ('INSERT', 'UPDATE') THEN to_jsonb(NEW) END
  );
  RETURN COALESCE(NEW, OLD);
END;
$$;

-- authz.audit_row is invoked only as a trigger (never called directly by a client), but lock
-- direct EXECUTE down anyway for defense-in-depth, matching the helper convention (S1).
REVOKE ALL ON FUNCTION authz.audit_row() FROM PUBLIC, anon, authenticated;

-- ── authz.audit_block: RAISEs on any attempt to mutate an existing audit_log row ─────────
CREATE OR REPLACE FUNCTION authz.audit_block()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'audit_log is append-only' USING ERRCODE = 'P0001';
END;
$$;

-- Row-level: blocks UPDATE/DELETE on any existing row.
CREATE TRIGGER audit_log_no_mutate
  BEFORE UPDATE OR DELETE ON authz.audit_log
  FOR EACH ROW EXECUTE FUNCTION authz.audit_block();

-- Statement-level: a row-level trigger does NOT fire on TRUNCATE (it has no per-row target),
-- so a bare TRUNCATE would silently bypass audit_log_no_mutate above and wipe the table. This
-- explicit BEFORE TRUNCATE statement-level trigger closes that gap (code review finding).
CREATE TRIGGER audit_log_no_truncate
  BEFORE TRUNCATE ON authz.audit_log
  FOR EACH STATEMENT EXECUTE FUNCTION authz.audit_block();

-- Phase-9 seam (AUDIT-03 tamper-EVIDENCE, not tamper-prevention): add prev_hash/row_hash
-- columns + a chained-hash trigger later. Do NOT build hash-chaining in Phase 2 — the
-- append-only base + BRIN(ts) here is the complete foundation for it.
