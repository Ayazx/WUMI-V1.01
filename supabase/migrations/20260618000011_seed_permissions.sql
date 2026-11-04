-- Migration 011 — seed permissions catalog + role_permissions defaults + super_admin template
-- (AUTHZ-02/03, D-31/D-33)
--
-- D-33: AUTHZ-03 is demonstrated by seeding REAL permissions (users.view, audit.view, staff.manage)
--       that the Phase-1 admin screen gates; Plan 04/Wave-A then gives one hospital_admin a GRANT
--       override and another a DENY override over users.view → two same-role users visibly differ.
--       billing.manage is seeded UNUSED now so the Phase-8 ADMIN-02 demo is a data-only continuation.
-- D-28: the first super_admin is bootstrapped OUT-OF-BAND (never a self-service UI). The template at
--       the bottom shows exactly how — it is COMMENTED OUT and must not run with a placeholder UUID.
--
-- Idempotent: ON CONFLICT DO NOTHING throughout. Depends on migrations 003 (catalogs) + 004 (facilities).
-- Runs before migration 012 (signup trigger) so role_permissions exist when the perm_version trigger
-- and the resolver first run.

-- ── Permissions catalog (D-31: resource.action strings) ─────────────────────
INSERT INTO authz.permissions (permission, description) VALUES
  ('users.view',     'View user profiles and list'),
  ('audit.view',     'View audit logs'),
  ('staff.manage',   'Manage staff memberships and approvals'),
  ('billing.manage', 'Manage billing settings — seeded unused for the Phase-8 ADMIN-02 demo')
ON CONFLICT (permission) DO NOTHING;

-- ── Role → permission defaults ──────────────────────────────────────────────
-- clinic_admin + hospital_admin manage staff and view users at their facility. super_admin holds all
-- four (including billing.manage and audit.view). Every other role gets NO management permission —
-- absence is deny-by-default under the deny-wins formula.
INSERT INTO authz.role_permissions (role, permission) VALUES
  ('hospital_admin', 'users.view'),
  ('hospital_admin', 'staff.manage'),
  ('clinic_admin',   'users.view'),
  ('clinic_admin',   'staff.manage'),
  ('super_admin',    'users.view'),
  ('super_admin',    'audit.view'),
  ('super_admin',    'staff.manage'),
  ('super_admin',    'billing.manage')
ON CONFLICT (role, permission) DO NOTHING;

-- ── Seed facility (HQ) — stable id for local dev + the Phase-1 admin proof ───
INSERT INTO public.facilities (id, name) VALUES
  ('00000000-0000-0000-0000-000000000001', 'Wumi Health HQ')
ON CONFLICT (id) DO NOTHING;

-- ── First super_admin bootstrap (D-28) — OUT-OF-BAND, never a UI ────────────
-- After creating the founder's super_admin auth.users row (Supabase dashboard or the auth admin
-- API), bind it here. The signup trigger will have written a patient/active coarse-role row for a
-- normal signup; for the bootstrap super_admin you set the coarse role to super_admin AND add a
-- GLOBAL (facility_id NULL) super_admin membership so the resolver treats them as all-facility.
--
--   -- REPLACE <founder_user_id> with the real auth.users.id. DO NOT run with the placeholder UUID.
--   UPDATE authz.user_coarse_roles
--     SET role = 'super_admin', status = 'active'
--     WHERE user_id = '<founder_user_id>'::uuid;
--   INSERT INTO public.facility_memberships (user_id, facility_id, role)
--     VALUES ('<founder_user_id>'::uuid, NULL, 'super_admin')
--     ON CONFLICT (user_id, facility_id, role) DO NOTHING;
--
-- For the LOCAL dev seed, the real seeded super_admin + per-role test accounts (ENGINEERING.md §9
-- testing backdoor) are created in supabase/seed.sql (Wave-A plan), which can run a concrete
-- version of the two statements above against the dev-only seeded user ids.
