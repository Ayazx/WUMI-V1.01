-- ════════════════════════════════════════════════════════════════════════════
-- D2-18 catalog-derived audit-trigger coverage gate (Plan 02-04, Task 3)
-- ════════════════════════════════════════════════════════════════════════════
-- Replaces the Wave-0 RED placeholder (Plan 02-01) with the real gate.
--
-- ── Catalog-derived, NOT a hand-maintained prose list (Review W3) ───────────────────────────
-- The candidate "PHI table" set is computed as ALL `public` schema base tables MINUS an
-- EXPLICIT non-PHI allow-list (below) — never a hardcoded list of table names to check. Adding
-- a new table to `public` with NO entry in the allow-list and NO audit trigger will FAIL this
-- gate automatically the next time it runs (CI-enforced drift protection).
--
-- ── The non-PHI allow-list (pinned here — a reviewer must consciously add to it) ────────────
--   code_systems, codes             — Plan 02-04's own reference/lookup terminology catalog
--                                      (zero patient data; explicit non-PHI allow-list entry
--                                      named in the plan objective).
--   icd_crosswalk                   — WHO ICD-11 → ICD-10 map (migration …0348): public reference data,
--                                      no patient data, SELECT-only to authenticated; same rationale as `codes`.
--   reference_ranges                — Plan 03-01's non-PHI vital normal-range lookup (…0050),
--                                      the sibling of `codes` (RLS SELECT-only, NO write policy,
--                                      NO audit trigger — it holds zero patient data, only shared
--                                      band bounds). Same explicit non-PHI allow-list rationale.
--   facilities                      — Organization/facility metadata (name/address/type), not
--                                      patient PHI (Phase 1/2-09 table).
--   facility_memberships            — REMOVED from this allow-list 2026-11-15 (P-01). Who held which
--                                      role at which facility, and who granted it, is an access-control
--                                      record a regulator asks for; it now carries the audit trigger.
--   profiles                        — display_name only, not patient PHI (Phase 1 table).
--   pdpb_consents                   — the Phase-1 PDPB signup privacy-notice acknowledgment
--                                      (privacy_notice_version/consented_at/ip_address), a
--                                      legal-consent-to-signup record, NOT clinical PHI or the
--                                      Phase-2 FHIR Consent resource (public.consents, WHICH IS
--                                      audited — see the coverage assertions below).
--   outbox_entries                  — the device-local offline write-queue (idempotency_key/
--                                      operation/payload as a generic queued-write envelope),
--                                      infrastructure, not a PHI resource table (Phase 0).
--   rate_limit_counters             — P-06's shared rate-limit counters (actor_uid/bucket/window/
--                                      attempt_count). A counter keyed by a user id holds no patient
--                                      data, and an audit row per throttled write would be the very
--                                      denial-of-service the limit exists to prevent.
--   probe_rate_limit                — Plan 02-09's H6 race-free rate-limit bookkeeping
--                                      (actor_uid/probe_window_start/attempt_count), not a PHI/
--                                      clinical resource — the probe RPC itself writes the
--                                      per-attempt 'PROBE' audit_log row (see claim_flow_test.sql).
--   service_request_targets         — Plan 05-02's order→lab visibility-routing map (…0075:
--                                      service_request_id/target_type/target_id). Non-PHI config
--                                      (which labs an order is addressed to), high-churn, written
--                                      ONLY by the DEFINER create-RPC — allow-listed, NOT
--                                      trigger-attached (RESEARCH Pitfall 4 / 05-PATTERNS §H).
--   notifications                   — Plan 05-03's durable recipient-scoped notification store
--                                      (…0077: recipient_uid/kind/resource ref/title/read_at).
--                                      Non-PHI by design (D5-16 — minimal lock-screen-safe title,
--                                      NO cipher), high-churn (read_at flips), written ONLY by the
--                                      DEFINER reject/hold (…0079) + publish (05-08) RPCs — allow-
--                                      listed, NOT trigger-attached (RESEARCH §4 / 05-PATTERNS §H).
--                                      Allow-listing adds NO assertion, so plan(17) is unchanged
--                                      (the 05-02 service_request_targets precedent).
--   panel_components                — Plan 05-06's panel→component auto-expand map (…0081:
--                                      panel/component LOINC + default_unit + display_order). Non-PHI
--                                      reference data (zero patient data — the …0050 reference_ranges
--                                      shape: SELECT-only RLS, NO write policy, NO audit trigger),
--                                      written ONLY by a migration seed. Allow-listed, NOT trigger-attached.
--   analyte_reference_catalog       — Plan 05-06's NON-AUTHORITATIVE range-prefill catalog (…0081:
--                                      loinc/unit/sex/normal_low/high). Non-PHI reference data (the
--                                      …0050 shape) — a lab-confirmable prefill only. Allow-listed.
--   analyte_value_sets              — Plan 05-06's coded-answer value sets (…0081: analyte LOINC →
--                                      permissible answer codes; C15). Non-PHI reference data (the …0050
--                                      shape), the value_type='codeable' dropdown source. Allow-listed.
--                                      Adding the panel_components + analyte_value_sets FK-resolution
--                                      drift guards (assertions 17-18, C13/C15) bumps plan(17)→plan(19).
--   medication_request_targets      — Plan 06-03's script→pharmacy visibility-routing map (…0099:
--                                      medication_request_id/target_type/target_id). Non-PHI config
--                                      (which pharmacies a script is addressed to), written ONLY by the
--                                      DEFINER create-RPC — the exact service_request_targets precedent
--                                      above. Allow-listed, NOT trigger-attached.
--   pharmacy_inbox_feed             — Plan 06-03's MASKED pharmacy inbox projection (…0099, D6-39/C2).
--                                      Non-PHI BY CONSTRUCTION: opaque App-ID + coarse category +
--                                      priority + time + accepted-flag, with NO drug identity, NO dosage
--                                      and NO cipher column (proven at the catalog by
--                                      pharmacy_inbox_rls_test assertion 8). It is a derived PROJECTION —
--                                      its source of truth, public.medication_requests, IS audited
--                                      (assertion 12), so every write is already recorded there; a second
--                                      trigger here would duplicate the audit trail with no new actor
--                                      information, and the table is high-churn (a row is upserted on
--                                      every status flip and DELETEd when the script leaves the inbox).
--                                      Written ONLY by the DEFINER trigger authz.sync_pharmacy_inbox_feed
--                                      (…0100); no client write policy exists. Allow-listed, NOT
--                                      trigger-attached.
--   rxnorm_atc_class,               — Plan 06-05's RX-02 curated reference layer (…0103): the RxNorm
--   formulary_ingredients,            ingredient→ATC keying spine, the formulary product→ingredient
--   drug_interactions,                map, the curated interaction set, and the allergen→member map.
--   allergen_cross_map                Non-PHI reference data (zero patient data — the …0050
--                                     reference_ranges / …0081 panel_components shape: SELECT-only
--                                     RLS, NO write policy, NO audit trigger), written ONLY by the
--                                     …0103 migration seed. Allow-listed, NOT trigger-attached.
--                                     ⚠ drug_interactions is the phase's load-bearing SAFETY table.
--                                     Allow-listing it here is about AUDIT (there is no actor to
--                                     record — no client can write it), NOT about integrity: its
--                                     write boundary is the ABSENCE of any write policy, asserted by
--                                     rx02_reference_layer_test assertion 3, and its content gate is
--                                     the DF-80 pre-production clinical sign-off.
--
--   practitioner_availability,      — Plan 07-07's availability substrate (…0115): a practitioner's
--   practitioner_availability_        RECURRING WEEKLY RULE (weekday + local wall time + slot length),
--     overrides,                      the per-day/holiday exceptions to it, and the staff members
--   availability_delegates            authorised to edit it. ZERO patient data — no patient_id column
--                                     exists on any of the three; they are a provider's working hours,
--                                     a holiday, and a staff delegate list (the …0075
--                                     service_request_targets / …0077 notifications / …0099
--                                     medication_request_targets precedent: non-PHI configuration
--                                     written ONLY by DEFINER RPCs).
--                                     ⚠ ACCOUNTABILITY IS NOT LOST BY ALLOW-LISTING: writes are
--                                     RPC-only (SELECT-only client grants — proven behaviourally in
--                                     availability_test.sql), and EACH of the three editor RPCs
--                                     (api_upsert_availability_template / api_set_availability_override
--                                     / api_set_availability_delegate) writes its OWN explicit
--                                     authz.audit_log row naming the actor, the table and the payload.
--                                     A row trigger would duplicate that with no new actor information.
--                                     ⚠ availability_delegates ADDITIONALLY has no single-column `id`
--                                     (its PK is composite), and authz.audit_row() reads
--                                     COALESCE(NEW.id, OLD.id) — so the trigger is not merely
--                                     unnecessary there, it is not applicable.
--
--   specialties                     — Plan 07-09's PMDC Appendix III specialty catalogue (…0118).
--                                     Non-PHI REFERENCE data (zero patient data — the …0050
--                                     reference_ranges / …0081 panel_components / …0103 rx02 shape:
--                                     SELECT-only RLS, NO write policy, NO write GRANT), written
--                                     ONLY by the …0118 migration seed. Its content gate is the
--                                     migration's own seed-integrity DO block (row counts +
--                                     per-row source locator), not an audit trail — there is no
--                                     actor to record, because no client can write it.
--                                     Allow-listed, NOT trigger-attached.
--
--   practitioner_specialties        — Plan 07-09's practitioner→specialty join (…0118). ZERO
--                                     patient data: it is a doctor's professional attribute (which
--                                     is the whole point of specialty-first discovery being a
--                                     public directory function), with no patient_id column and no
--                                     clinical content. The `availability_delegates` precedent
--                                     exactly: writes are RPC-ONLY (SELECT-only client grant +
--                                     explicit REVOKE, proven behaviourally in
--                                     specialty_discovery_test.sql), and its single writer
--                                     public.api_set_practitioner_specialties emits its OWN
--                                     authz.audit_log row naming the actor, the table and the
--                                     resulting payload — a row trigger would duplicate that with
--                                     no new actor information.
--                                     ⚠ ADDITIONALLY it has no single-column `id` (its PK is
--                                     composite `(practitioner_id, specialty_code)`) and
--                                     authz.audit_row() reads COALESCE(NEW.id, OLD.id) — so the
--                                     trigger is not merely unnecessary, it is not applicable.
--
--   reminder_preferences            — Plan 07-10's reminder trio (…0121). ZERO patient data and
--   appointment_reminders,            ZERO clinical content, individually:
--   provider_notification_ledger      • reminder_preferences = an auth.users id and a list of
--                                       INTEGERS (minutes before an appointment). It names no
--                                       appointment, provider or facility. Writes are RPC-only
--                                       (public.api_set_reminder_preferences), and that RPC writes
--                                       its OWN explicit authz.audit_log row naming the actor, the
--                                       table and the resulting payload — the availability_delegates
--                                       / practitioner_specialties precedent exactly. A row trigger
--                                       would duplicate it with no new actor information.
--                                     • appointment_reminders and provider_notification_ledger are
--                                       DEDUP LEDGERS, not resource tables: their rows exist so a
--                                       */5 cron tick does not re-notify. Their ONLY writer is a
--                                       SCHEDULED JOB running as the owner — **there is no actor to
--                                       record**, which is the one thing an audit row exists to
--                                       capture. They are the …0075 service_request_targets / …0077
--                                       notifications / …0099 medication_request_targets shape:
--                                       high-churn operational metadata written exclusively by
--                                       DEFINER code, allow-listed rather than trigger-attached.
--                                     ⚠ ACCOUNTABILITY IS NOT LOST: every appointment these rows
--                                       point at is itself covered by assertion 15, so the clinical
--                                       fact and every human act on it remain fully audited. What is
--                                       not recorded is a machine tick — by design (a */5 job would
--                                       otherwise bloat authz.audit_log with ~105k actor-less rows a
--                                       year, the exact RESEARCH §4 / 05-PATTERNS §H concern).
--                                     Allow-listed, NOT trigger-attached. Adding an allow-list entry
--                                     adds NO assertion, so plan(19) is UNCHANGED.
--
-- ── PHASE-7 FORWARD NOTE (plan 07-01, Wave 0 — a NOTE ONLY, no live assertion added) ────────
--   Phase 7 introduces availability_templates / availability_overrides / availability_delegates,
--   specialties + practitioner_specialties, and the reminder trio (reminder_preferences,
--   appointment_reminders, provider_notification_ledger).
--   ✅ UPDATE (plan 07-07, 2026-07-28): the availability trio LANDED as `…0115` under the REAL table
--      names public.practitioner_availability / public.practitioner_availability_overrides /
--      public.availability_delegates (the forward note above guessed "availability_templates" /
--      "availability_overrides" — the shipped names are what the allow-list must carry, and they are
--      transcribed from the migration, not from this note). They are allow-listed above with the
--      written non-PHI rationale this file demands, in the SAME edit that created them.
--      Allow-listing adds NO assertion (the 05-02 / 05-03 precedent), so plan(19) is UNCHANGED.
--   ✅ UPDATE (plan 07-10, 2026-07-28): the reminder trio LANDED as `…0121` under the names
--      public.reminder_preferences / public.appointment_reminders /
--      public.provider_notification_ledger — transcribed from the migration, not from this note,
--      which happened to guess all three correctly. All three are allow-listed above with the
--      written non-PHI rationale, in the SAME edit that created them. plan(19) is UNCHANGED.
--      The Phase-7 forward note is now fully discharged: 07-07, 07-09 and 07-10 have each declared
--      their own tables.
--   Each Phase-7 table is decided by ITS OWN CREATING PLAN (07-07 / 07-09 / 07-10), which must, in
--   the SAME edit that creates the table, either attach authz.audit_row() or add an allow-list entry
--   here with a written non-PHI rationale. The gate is CATALOG-DERIVED: any new public base table
--   that is neither triggered nor allow-listed FAILS assertion 1 automatically on the next run —
--   which is the intended behaviour and is why no scaffold row is added now. A pre-emptive
--   allow-list entry would DISARM the gate for tables nobody has yet looked at.
--   ✅ UPDATE (plan 07-09, 2026-07-28): the specialty pair LANDED as `…0118` under the names
--      public.specialties / public.practitioner_specialties (transcribed from the migration, not
--      from this note). Both are allow-listed above with the written non-PHI rationale, in the SAME
--      edit that created them. Allow-listing adds NO assertion, so plan(19) is UNCHANGED.
--   ⚠ public.appointments itself is already covered by assertion 15 and stays covered: D7-12's
--     REVOKE changes who may WRITE the row, never whether the write is AUDITED.
--
--   NOTE: allow-listing adds NO assertion (the 05-02 service_request_targets / 05-03 notifications
--   precedent), so plan(19) is UNCHANGED by the six Phase-6 entries. Do NOT bump it for an allow-list
--   entry alone — the count must equal the assertions actually run, or the file fails on the plan.
--   (Plan 06-05 Task 3 says "bump plan(N)". Doing so WITHOUT adding an assertion would make this
--   file fail its own plan line — this rule, written by 06-03, is the ground truth and wins. The
--   RX-02 drift guards that WOULD justify a bump live in rx02_reference_layer_test.sql, their owner;
--   duplicating them here would give one boundary two owners, which rot apart.)
-- Every PHI/clinical table introduced in Phase 2 (patients, patient_identifiers, consents,
-- break_glass_grants, patient_relationships, practitioners, encounters, service_requests,
-- diagnostic_reports, observations, medication_requests, medication_dispenses, provenance,
-- appointments, patient_claim_codes) is DELIBERATELY ABSENT from the allow-list — the assertions
-- below prove EACH ONE carries the authz.audit_row() AFTER trigger.
--
-- ── The real negative-check assertion (Review #13 — not just documentation) ─────────────────
-- Inside this test's own transaction, CREATE a throwaway `public._gate_negative_check` table
-- that DELIBERATELY has NO audit trigger, run the SAME catalog-derived enumeration query, and
-- assert the gate's own "missing trigger" set is NON-EMPTY and CONTAINS this table — proving
-- the gate actually catches an un-triggered PHI-shaped table, not merely enumerates existing
-- ones that already happen to pass. The table (and the transaction) is rolled back at the end,
-- so nothing persists.
--
-- Model: supabase/tests/auth_rls_test.sql test 14 (pg_proc/pg_namespace enumeration pattern),
-- generalized here to pg_trigger/pg_proc/pg_namespace per RESEARCH.md "pgTAP suites" analog.
-- Run: `supabase test db`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(19);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) Catalog-derived enumeration: EVERY public base table EXCEPT the pinned allow-list
--     must carry an AFTER INSERT/UPDATE/DELETE trigger executing authz.audit_row().
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. The catalog-derived "missing trigger" set (all public base tables minus the allow-list,
--    minus those that DO have the trigger) is EMPTY — every real PHI table is covered.
SELECT is(
  (
    SELECT COALESCE(array_agg(t.table_name::text ORDER BY t.table_name), ARRAY[]::text[])
    FROM information_schema.tables t
    WHERE t.table_schema = 'public'
      AND t.table_type = 'BASE TABLE'
      AND t.table_name NOT IN (
        'code_systems', 'codes', 'icd_crosswalk', 'facilities', 'profiles',
        'pdpb_consents', 'outbox_entries', 'probe_rate_limit', 'rate_limit_counters', 'reference_ranges',
        'service_request_targets', 'notifications',
        'panel_components', 'analyte_reference_catalog', 'analyte_value_sets',
        'medication_request_targets', 'pharmacy_inbox_feed',
        'rxnorm_atc_class', 'formulary_ingredients', 'drug_interactions', 'allergen_cross_map',
        'practitioner_availability', 'practitioner_availability_overrides', 'availability_delegates',
        'specialties', 'practitioner_specialties',
        'reminder_preferences', 'appointment_reminders', 'provider_notification_ledger',
        -- Engine 1 money tables: written ONLY by the audited DEFINER RPCs in
        -- …0131 (each transition inserts its own authz.audit_log row), never by
        -- a client. Allow-listed for the same reason as `notifications`.
        'invoices', 'invoice_lines', 'payments', 'service_catalog',
        -- Engine 2 ledger: written only by authz.accrue_rail_fee from the payment RPC.
        'rails_entries', 'rail_rates',
        -- Identity provider/service registry (…0133): which provider may verify, and
        -- which operation of it is enabled. ZERO patient data, no write grant to any
        -- client role, written only by the migration seed. The event table
        -- identity_verifications is NOT allow-listed — it carries a patient id and a
        -- verification outcome and therefore has the audit trigger attached.
        'identity_providers', 'identity_services'
      )
      AND NOT EXISTS (
        SELECT 1
        FROM pg_trigger trg
        JOIN pg_proc pr ON trg.tgfoid = pr.oid
        JOIN pg_namespace pn ON pr.pronamespace = pn.oid
        WHERE trg.tgrelid = (quote_ident(t.table_schema) || '.' || quote_ident(t.table_name))::regclass
          AND pn.nspname = 'authz'
          AND (
            pr.proname = 'audit_row'
            -- Dental records use a row trigger that persists actor and IDs but
            -- omits clinical content. Keep those tables in this catalog gate.
            OR (pr.proname = 'audit_dental_row' AND t.table_name IN (
              'dental_stages', 'dental_stage_decisions', 'dental_guardian_authorizations'
            ))
            OR (pr.proname = 'audit_dental_chart_row' AND t.table_name = 'dental_chart_entries')
          )
          AND NOT trg.tgisinternal
      )
  ),
  ARRAY[]::text[],
  '(1) D2-18 catalog-derived gate: EVERY non-allow-listed public table has the authz.audit_row() AFTER trigger (empty missing-trigger set)'
);

-- 2-14. Explicit per-table confirmations (belt-and-suspenders — names every Phase-2 PHI/
--       clinical table so a reviewer sees exactly which tables the gate is proving covered).
SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.patients'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(2) patients has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.patient_identifiers'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(3) patient_identifiers has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.consents'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(4) consents has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.break_glass_grants'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(5) break_glass_grants has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.patient_relationships'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(6) patient_relationships has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.practitioners'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(7) practitioners has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.encounters'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(8) encounters has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.service_requests'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(9) service_requests has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.diagnostic_reports'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(10) diagnostic_reports has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.observations'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(11) observations has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.medication_requests'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(12) medication_requests has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.medication_dispenses'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(13) medication_dispenses has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.provenance'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(14) provenance has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.appointments'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(15) appointments has authz.audit_row()');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg JOIN pg_proc pr ON trg.tgfoid = pr.oid JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.patient_claim_codes'::regclass AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(15b) patient_claim_codes has authz.audit_row() (Plan 02-09)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) The REAL negative-check (Review #13): a PHI-shaped table with NO trigger IS caught.
-- ══════════════════════════════════════════════════════════════════════════════

-- Create a throwaway table that mimics a PHI-shaped clinical table (patient_id FK-less column,
-- for simplicity) but deliberately attaches NO audit trigger.
CREATE TABLE public._gate_negative_check (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id uuid
);

-- 16. The SAME catalog-derived query (allow-list unchanged — _gate_negative_check is NOT in
--     it) now reports a NON-EMPTY missing-trigger set THAT CONTAINS _gate_negative_check —
--     proving the gate actually detects an un-triggered PHI-shaped table, not just lists
--     tables that already happen to pass.
SELECT ok(
  (
    SELECT '_gate_negative_check' = ANY (
      COALESCE(array_agg(t.table_name::text), ARRAY[]::text[])
    )
    FROM information_schema.tables t
    WHERE t.table_schema = 'public'
      AND t.table_type = 'BASE TABLE'
      AND t.table_name NOT IN (
        'code_systems', 'codes', 'icd_crosswalk', 'facilities', 'profiles',
        'pdpb_consents', 'outbox_entries', 'probe_rate_limit', 'rate_limit_counters', 'reference_ranges',
        'service_request_targets', 'notifications',
        'panel_components', 'analyte_reference_catalog', 'analyte_value_sets',
        'medication_request_targets', 'pharmacy_inbox_feed',
        'rxnorm_atc_class', 'formulary_ingredients', 'drug_interactions', 'allergen_cross_map',
        'practitioner_availability', 'practitioner_availability_overrides', 'availability_delegates',
        'specialties', 'practitioner_specialties',
        'reminder_preferences', 'appointment_reminders', 'provider_notification_ledger',
        -- Engine 1 money tables: written ONLY by the audited DEFINER RPCs in
        -- …0131 (each transition inserts its own authz.audit_log row), never by
        -- a client. Allow-listed for the same reason as `notifications`.
        'invoices', 'invoice_lines', 'payments', 'service_catalog',
        -- Engine 2 ledger: written only by authz.accrue_rail_fee from the payment RPC.
        'rails_entries', 'rail_rates',
        -- Identity provider/service registry (…0133): which provider may verify, and
        -- which operation of it is enabled. ZERO patient data, no write grant to any
        -- client role, written only by the migration seed. The event table
        -- identity_verifications is NOT allow-listed — it carries a patient id and a
        -- verification outcome and therefore has the audit trigger attached.
        'identity_providers', 'identity_services'
      )
      AND NOT EXISTS (
        SELECT 1
        FROM pg_trigger trg
        JOIN pg_proc pr ON trg.tgfoid = pr.oid
        JOIN pg_namespace pn ON pr.pronamespace = pn.oid
        WHERE trg.tgrelid = (quote_ident(t.table_schema) || '.' || quote_ident(t.table_name))::regclass
          AND pn.nspname = 'authz'
          AND (
            pr.proname = 'audit_row'
            -- Dental records use a row trigger that persists actor and IDs but
            -- omits clinical content. Keep those tables in this catalog gate.
            OR (pr.proname = 'audit_dental_row' AND t.table_name IN (
              'dental_stages', 'dental_stage_decisions', 'dental_guardian_authorizations'
            ))
            OR (pr.proname = 'audit_dental_chart_row' AND t.table_name = 'dental_chart_entries')
          )
          AND NOT trg.tgisinternal
      )
  ),
  '(16) D2-18 NEGATIVE CHECK: a PHI-shaped table with NO audit trigger (_gate_negative_check) IS caught by the gate''s missing-trigger set'
);

DROP TABLE public._gate_negative_check;

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) C13/C15 terminology drift guards (Plan 05-06) — the new reference-mapping tables are seeded
--     AND every code they reference FK-resolves in public.codes (guards FUTURE map/answer additions).
--     The composite FKs enforce resolution at insert; these are the explicit, readable drift guards.
-- ══════════════════════════════════════════════════════════════════════════════

-- 17. panel_components is seeded AND every panel + component LOINC resolves in public.codes (C13).
SELECT ok(
  (SELECT count(*) FROM public.panel_components) > 0
  AND NOT EXISTS (
    SELECT 1 FROM public.panel_components pc
    WHERE NOT EXISTS (SELECT 1 FROM public.codes c WHERE c.system = pc.panel_system     AND c.code = pc.panel_code)
       OR NOT EXISTS (SELECT 1 FROM public.codes c WHERE c.system = pc.component_system AND c.code = pc.component_code)
  ),
  '(17) panel_components is seeded and every panel+component LOINC FK-resolves in public.codes (C13 drift guard)');

-- 18. analyte_value_sets is seeded AND every analyte LOINC + every answer code resolves in public.codes
--     (C15 — the value_type=codeable dropdown source; a fabricated/typo answer code would be caught here).
SELECT ok(
  (SELECT count(*) FROM public.analyte_value_sets) > 0
  AND NOT EXISTS (
    SELECT 1 FROM public.analyte_value_sets avs
    WHERE NOT EXISTS (SELECT 1 FROM public.codes c WHERE c.system = avs.loinc_system  AND c.code = avs.loinc_code)
       OR NOT EXISTS (SELECT 1 FROM public.codes c WHERE c.system = avs.answer_system AND c.code = avs.answer_code)
  ),
  '(18) analyte_value_sets is seeded and every analyte LOINC + answer code FK-resolves in public.codes (C15 drift guard)');

SELECT * FROM finish();

ROLLBACK;
