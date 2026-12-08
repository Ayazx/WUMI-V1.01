-- ════════════════════════════════════════════════════════════════════════════
-- G-37 — tenant-scoped RPC gate (catalog-derived, allow-listed)
-- ════════════════════════════════════════════════════════════════════════════
-- The invariant this file enforces
-- ────────────────────────────────
-- A `public.api_*` function is the ONLY way a client reaches the database. If one of
-- them writes a row into a tenant-scoped table (any `public` table carrying an
-- `organization_id` or `facility_id` column) WITHOUT taking the organisation as a
-- parameter, then the tenant of that write was decided somewhere the caller cannot see:
-- a default, a lookup on a row it was handed, or — the failure this gate exists to stop —
-- nothing at all, in which case a user of facility A can create a row that lands in
-- facility B. That is the shape of G-37, and it shipped once already.
--
-- The rule: an `api_*` function that writes a tenant-scoped table must either
--   (a) declare `p_organization_id` / `p_facility_id` / `p_org_id` — the tenant is then a
--       named argument a reviewer and a test can see, and `authz.has_permission(…, p_org)`
--       can be checked against it; or
--   (b) be listed in `_gate_allowlist` below, with the reason it is safe without one.
--
-- ── Why an allow-list and not "any function that mentions facility_memberships" ──────────────
-- Two dozen RPCs are legitimately tenant-safe without a tenant ARGUMENT, because they take
-- the ROW (`p_encounter_id`, `p_invoice_id`, `p_appointment_id`) and derive the tenant from
-- it, then check permission against the derived value. A text scan cannot tell that apart
-- from "derived nothing", so each of those is written down here once, by name, with its
-- reason — and assertion (4) FAILS if an entry stops being necessary (function renamed,
-- dropped, or given a tenant parameter), so the list cannot rot into a rubber stamp.
--
-- ── What this gate deliberately does NOT do ────────────────────────────────────────────────
-- • It does not read function bodies for correctness — it only looks for a write keyword
--   followed by a tenant-scoped table name. A function that writes through a HELPER
--   (`perform authz.admin_set_override(...)`, which does take p_facility_id) is invisible to
--   the scan and is caught by that helper's own contract instead. A function that builds SQL
--   with `execute format(...)` is also invisible.
-- • It does not check that the parameter is USED, only that it is declared. The permission
--   check on it is each RPC's own test's job (`appointment_booking_test`, `billing_core_test`,
--   `identity_verification_test`, `availability_test`, …).
-- • It does not treat `public.facilities` as tenant-scoped: it IS the tenant (the FHIR
--   Organization row), so it has no `organization_id` of its own.
--   shortcut: body scan is keyword-based, upgrade to a pg_query-based AST walk if a
--   false positive ever blocks a real migration.
--
-- ── The tenant-scoped set is DERIVED, never listed ─────────────────────────────────────────
-- Assertion (1) reads `pg_class`/`pg_attribute` for `organization_id`/`facility_id`. A new
-- tenant table is picked up the next time this file runs; a new `api_*` that writes it
-- without a tenant parameter fails assertion (3) with the function and table named.
--
-- ── The negative check is part of the file ─────────────────────────────────────────────────
-- Assertion (5) creates `public.api__gate_negative_check()` — a function that deletes from a
-- tenant-scoped table and takes no tenant parameter — re-runs the SAME derivation and proves
-- the gate catches it, then drops it. The transaction rolls back, so nothing persists. A gate
-- whose only evidence is a green run has not been shown to be able to fail.
--
-- Run: `supabase test db`. Model: audit_trigger_gate_test.sql (catalog-derived + planted
-- negative check).
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(5);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) Catalog-derived inputs
-- ══════════════════════════════════════════════════════════════════════════════

-- Every public BASE TABLE that carries a tenant column.
CREATE TEMP VIEW _gate_tenant_tables AS
SELECT c.relname::text AS tbl
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public'
  AND c.relkind = 'r'
  AND EXISTS (
    SELECT 1 FROM pg_attribute a
    WHERE a.attrelid = c.oid
      AND a.attnum > 0
      AND NOT a.attisdropped
      AND a.attname IN ('organization_id', 'facility_id')
  );

-- Every api_* function that WRITES a tenant-scoped table and does NOT declare a tenant
-- argument. This is the set the allow-list subtracts from; assertion (4) reads it the other
-- way round to prove no entry is dead weight.
CREATE TEMP VIEW _gate_api_writers AS
SELECT p.proname::text AS fn,
       t.tbl           AS tbl
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
CROSS JOIN _gate_tenant_tables t
WHERE n.nspname = 'public'
  AND p.prokind = 'f'
  AND p.proname LIKE 'api\_%'
  AND p.prosrc ~* ('\m(insert\s+into|update|delete\s+from)\s+(public\.)?' || t.tbl || '\M')
  AND NOT EXISTS (
    SELECT 1
    FROM unnest(COALESCE(p.proargnames, '{}'::text[])) AS a(nm)
    WHERE a.nm ~ '^p_(organization|facility|org)_id$'
  );

-- ── The allow-list: RPCs that are tenant-safe WITHOUT a tenant argument ────────────────────
-- `why` is NOT NULL so an entry cannot be added without its reason. Each one takes a ROW and
-- derives the tenant from it (or from the caller's own membership), then checks permission
-- against the derived value — the tenant is never chosen by the caller.
CREATE TEMP TABLE _gate_allowlist (
  fn  text PRIMARY KEY,
  why text NOT NULL
);

INSERT INTO _gate_allowlist (fn, why) VALUES
  ('api_mark_outbox_applied',
   'tenant = user_id of the outbox row, re-checked against auth.uid() inside the RPC; the key is not a facility id'),
  ('api_acknowledge_incident',
   'tenant = v_inc.organization_id of p_incident_id, then has_permission(staff.view, v_inc.organization_id)'),
  ('api_resolve_incident',
   'tenant = v_inc.organization_id of p_incident_id, then has_permission(staff.view, v_inc.organization_id)'),
  ('api_change_membership_role',
   'tenant = v_fm.facility_id of p_membership_id, then has_permission(staff.manage, v_fm.facility_id)'),
  ('api_end_membership',
   'tenant = v_fm.facility_id of p_membership_id, then has_permission(staff.manage, v_fm.facility_id); the history row copies that same facility_id'),
  ('api_release_legal_hold',
   'tenant = v_hold.organization_id of p_hold_id, then has_permission(staff.manage, v_hold.organization_id)'),
  ('api_retract_observation',
   'tenant = v_obs.organization_id of p_observation_id, then has_permission(observation.write, v_obs.organization_id) and has_patient_access(v_obs.patient_id, labs)'),
  ('api_add_encounter_addendum',
   'tenant = e.organization_id of p_encounter_id, then authz.has_permission(encounter.write, v_org)'),
  ('api_amend_observation',
   'tenant = the lab org on the caller''s own facility_memberships row, then has_permission(observation.write, v_lab_org)'),
  ('api_arrive_appointment',
   'tenant = v_appt.organization_id of p_appointment_id; the encounter it opens is stamped with the same org'),
  ('api_cancel_appointment',
   'tenant = v_appt.organization_id of p_appointment_id, then has_permission(appointment.write, …) or has_facility_access(…)'),
  ('api_cancel_service_request',
   'tenant = the parent encounter''s organization_id of p_service_request_id, then has_permission(service_request.write, v_org)'),
  ('api_create_catalog_medication_request',
   'tenant = the locked encounter of p_encounter_id, with active medication_request.write and prescription access verified before the nested scoped write or update of its returned id'),
  ('api_create_medication_request',
   'tenant = e.organization_id of p_encounter_id, then has_permission(medication_request.write, v_org)'),
  ('api_create_service_request',
   'tenant = e.organization_id of p_encounter_id, then has_permission(service_request.write, v_org)'),
  ('api_decline_medication_request',
   'tenant = the caller''s own pharmacy membership (facility_memberships), never a caller-supplied org'),
  ('api_dispense_medication',
   'tenant = the caller''s own pharmacy membership, then has_permission(medication_dispense.write, v_pharmacy_org)'),
  ('api_finalize_encounter',
   'tenant = e.organization_id of p_encounter_id, then has_permission(encounter.write, v_org)'),
  ('api_get_or_create_lab_diagnostic_report',
   'tenant = the caller''s own lab membership (v_lab_org); the order must target that same org and the report is stamped with it'),
  ('api_hold_medication_request',
   'tenant = the caller''s own pharmacy membership (facility_memberships), never a caller-supplied org'),
  ('api_hold_service_request',
   'tenant = the caller''s own lab membership (facility_memberships), never a caller-supplied org'),
  ('api_resume_service_request',
   'tenant = the caller''s own lab membership (facility_memberships), never a caller-supplied org'),
  ('api_issue_invoice',
   'tenant = v_invoice.organization_id of p_invoice_id, then has_permission(billing.manage, …)'),
  ('api_mark_dispense_entered_in_error',
   'tenant = the dispense row''s org via p_dispense_id, re-checked against the caller''s membership and medication_dispense.write'),
  ('api_mark_noshow',
   'tenant = v_appt.organization_id of p_appointment_id, then has_permission(appointment.write, …) or has_facility_access(…)'),
  ('api_record_identity_verification',
   'service_role-only provider callback (no client may call it); tenant = the verification row named by p_verification_id'),
  ('api_record_observation',
   'tenant = e.organization_id of p_encounter_id, then has_permission(observation.write, v_org)'),
  ('api_record_payment',
   'tenant = v_invoice.organization_id of p_invoice_id, then has_permission(billing.manage, …); the payment row is stamped with it'),
  ('api_reject_service_request',
   'tenant = the caller''s own lab membership (facility_memberships), never a caller-supplied org'),
  ('api_reschedule_appointment_before_dental',
   'private canonical writer reached through api_reschedule_appointment; tenant = v_appt.organization_id, then checks patient, active proxy, or scoped staff authority'),
  ('api_start_episode',
   'tenant = the p_encounter_id row''s organization_id, else the caller''s own membership; then has_permission(encounter.write, v_org)'),
  ('api_void_invoice',
   'tenant = v_invoice.organization_id of p_invoice_id, then has_permission(billing.manage, …)'),
  ('api_submit_organization_application',
   'onboarding RPC that creates a brand-new pending organization and inactive facility for the caller (no pre-existing tenant)'),
  ('api_accept_staff_invite',
   'tenant = v_invite.facility_id derived from the locked active staff_invites row matched by p_invite_code'),
  ('api_request_prescription_refill',
   'patient/proxy-only RPC; tenant = mr.organization_id derived from p_medication_request_id after verifying is_patient_self or is_patient_proxy on patient_root(mr.patient_id)'),
  ('api_cancel_prescription_refill',
   'patient/proxy-only RPC; tenant = r.facility_id derived from p_refill_request_id after verifying requested_by = auth.uid() or is_patient_self/is_patient_proxy'),
  -- wave13:T2
  ('api_submit_intake',
   'tenant = facility_id from authz.intake_actor(): NULL for self/proxy, else the caller''s own membership facility that passes intake_staff_link (patient.register or encounter.write plus an appointment or open encounter there); never caller-chosen'),
  -- wave13:T4
  ('api_publish_listing',
   'platform moderation, not tenant work: only a global super_admin on aal2 may call it; the listing row (p_id) is the subject, and a moderator holding any membership at that facility is refused'),
  -- wave13:T6 (…0266)
  ('api_cancel_lab_booking',
   'patient/proxy-only RPC; tenant = b.facility_id derived from p_booking_id after authz.lab_can_act_for_patient(b.patient_id)'),
  ('api_lab_confirm_booking',
   'tenant = b.facility_id derived from p_booking_id, then authz.require_lab_governance_access(b.facility_id, lab.booking.manage); the order it creates or claims is held by that same facility'),
  ('api_lab_start_accession_from_booking',
   'tenant = b.facility_id derived from p_booking_id, then authz.require_lab_governance_access(b.facility_id, lab.booking.manage); accession goes through api_accession_lab_specimen with that facility');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) The assertions
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. The derivation is live: the catalog really does report tenant-scoped tables, and the
--    three clinical ones this gate was written against are among them.
SELECT ok(
  (SELECT count(*) FROM _gate_tenant_tables) > 0
  AND (SELECT count(*) FROM _gate_tenant_tables
       WHERE tbl IN ('encounters', 'appointments', 'observations')) = 3,
  '(1) tenant-scoped tables are derived from pg_attribute (organization_id/facility_id), not listed'
);

-- 2. The tenant-argument test is live: at least one api_* declares one. Without this, a
--    typo in the regex would silently make every function look exempt.
SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname LIKE 'api\_%'
      AND EXISTS (
        SELECT 1 FROM unnest(COALESCE(p.proargnames, '{}'::text[])) AS a(nm)
        WHERE a.nm ~ '^p_(organization|facility|org)_id$'
      )
  ),
  '(2) at least one api_* declares p_organization_id/p_facility_id — the tenant-argument test is live'
);

-- 3. THE GATE. Empty offender set = every writer of a tenant-scoped table either names the
--    tenant or is allow-listed above. A failure here names each `function -> table` pair.
SELECT diag(
  'G-37 offenders (api_* writing a tenant-scoped table with no tenant argument): '
  || COALESCE((
       SELECT string_agg(w.fn || ' -> ' || w.tbl, ', ' ORDER BY w.fn, w.tbl)
       FROM _gate_api_writers w
       WHERE NOT EXISTS (SELECT 1 FROM _gate_allowlist al WHERE al.fn = w.fn)
     ), 'none')
);

SELECT is(
  (
    SELECT COALESCE(array_agg(w.fn || ' -> ' || w.tbl ORDER BY w.fn, w.tbl), ARRAY[]::text[])
    FROM _gate_api_writers w
    WHERE NOT EXISTS (SELECT 1 FROM _gate_allowlist al WHERE al.fn = w.fn)
  ),
  ARRAY[]::text[],
  '(3) G-37: no api_* writes a tenant-scoped table without taking an organisation/facility parameter (or being allow-listed with a reason)'
);

-- 4. The allow-list cannot rot: every entry must still be a real api_* that really writes a
--    tenant-scoped table with no tenant argument. A renamed function, a dropped function, or
--    a function that has since been given p_organization_id FAILS here until the entry is
--    removed — so an exemption cannot outlive the reason for it.
SELECT is(
  (
    SELECT COALESCE(array_agg(al.fn ORDER BY al.fn), ARRAY[]::text[])
    FROM _gate_allowlist al
    WHERE NOT EXISTS (SELECT 1 FROM _gate_api_writers w WHERE w.fn = al.fn)
  ),
  ARRAY[]::text[],
  '(4) every _gate_allowlist entry is still necessary (a live api_* writing a tenant table with no tenant argument)'
);

-- 5. NEGATIVE CHECK — the gate can fail. Plant a tenant-writing api_* with no tenant
--    argument and prove the SAME derivation picks it up. Never executed; dropped immediately.
CREATE FUNCTION public.api__gate_negative_check() RETURNS void
LANGUAGE sql AS $$ DELETE FROM public.encounters WHERE false $$;

SELECT ok(
  EXISTS (
    SELECT 1 FROM _gate_api_writers w
    WHERE w.fn = 'api__gate_negative_check' AND w.tbl = 'encounters'
  ),
  '(5) G-37 NEGATIVE CHECK: a planted api_* that writes a tenant-scoped table with no tenant argument IS caught'
);

DROP FUNCTION public.api__gate_negative_check();

SELECT * FROM finish();

ROLLBACK;
