-- ════════════════════════════════════════════════════════════════════════════
-- service_role baseline table grants (fix-everywhere — DF-40/02-11 discovery)
-- ════════════════════════════════════════════════════════════════════════════
-- Root cause: `service_role` has `BYPASSRLS` correctly set on this project (verified
-- via `pg_roles`), but was NEVER granted the standard baseline SELECT/INSERT/UPDATE/
-- DELETE table privileges Supabase projects normally provision for it — every one of
-- the 23 `public` schema tables showed only REFERENCES/TRIGGER/TRUNCATE for
-- service_role (confirmed via information_schema.role_table_grants), and no prior
-- migration in this project ever GRANTed or REVOKEd these privileges explicitly. This
-- is an infra baseline gap from this project's initial setup, not a deliberate
-- restriction — service_role is Supabase's documented "full access, bypasses RLS"
-- role, so restoring its standard grants is the correct fix, not a new exposure.
--
-- Found via: integration_test/support/patrol_harness.dart's ConsentRequestSeed
-- (Plan 02-11) hit "permission denied for table patients" (42501) doing a direct
-- PostgREST SELECT as service_role — a legitimate, narrow, test-only use of the
-- service_role key that surfaced a defect affecting EVERY other direct service_role
-- table access in the app (present and future), per ENGINEERING.md §2 fix-everywhere.
--
-- Scoped to `public` only (not `authz`): authz.audit_log deliberately REVOKEs
-- UPDATE/DELETE from service_role for append-only immutability (migration …0018) —
-- that restriction is intentional and must NOT be touched here.
--
-- Cloud-portable: this is a plain SQL migration, not a local-only Docker/config.toml
-- setting, so `supabase db push` reproduces it identically on wumi-health-dev (DF-19).
-- GRANT statements are idempotent — safe to apply even if cloud's baseline already has
-- some of these (e.g. if cloud's own project-creation pipeline set them up correctly).

GRANT USAGE ON SCHEMA public TO service_role;
GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO service_role;
GRANT ALL ON ALL ROUTINES IN SCHEMA public TO service_role;

-- Future tables (Phase 3+) get the same baseline automatically — closes the gap for
-- good rather than requiring every future migration to remember an explicit grant.
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON ROUTINES TO service_role;
