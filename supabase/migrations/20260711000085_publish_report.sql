-- Migration 085 (Phase 5, Plan 05-08) — PUBLISH REPORT (LAB-04, AUTH-07, D5-14..20/34/35).
-- The LAB-04 composition: ONE SECURITY DEFINER RPC that turns a lab-held draft report into a published,
-- patient-visible result and fans out notifications. Publishing is the highest-stakes cross-actor write in
-- the labs vertical — it posts a clinical result into the patient's lifelong record — so it composes FOUR
-- hardening properties adjudicated in the external code review (05-REVIEW-TRIAGE.md):
--
--   ── C10 / AUTH-07 (Review HIGH) — SERVER-VERIFIED recent re-auth BEFORE any write ─────────────────────
--     publish_report takes p_stepup_password and bcrypt-verifies it against auth.users.encrypted_password
--     via extensions.crypt (the EXACT api_verify_password …0016 / api_set_record_sharing_posture …0065:365-
--     373 pattern — NOT an invented helper). A wrong/absent/no-password-credential proof → reauth_required
--     and NOTHING is written. This is the DF-49 "server ALWAYS verifies; bind the proof to the mutation"
--     lesson (…0056): the client re-auth is never trusted. This server check is what EARNS AUTH-07.
--
--   ── C8 (Review HIGH) — the publish gate counts REAL content only ──────────────────────────────────────
--     Publish is refused (empty_report) unless the report carries at least ONE observation whose typed
--     value is non-null FOR ITS value_type, OR at least ONE attachment WHERE status='current'. A blank
--     auto-seeded observation (value_type set, no value) and a soft-removed-only attachment
--     (status='entered-in-error') do NOT count — a bare EXISTS(observation) OR EXISTS(attachment) would
--     have let either publish. value_type='boolean' with value_boolean=false IS a real value (footguns:
--     false is data, not emptiness).
--
--   ── C9 (Review HIGH) — idempotent double-publish ────────────────────────────────────────────────────
--     The report/observation flips use `WHERE status <> 'final' RETURNING id`. A second publish on an
--     already-final report matches 0 rows → RETURN {published:false, reason:'already_final'} (RETURN, never
--     RAISE — the …0042/…0079 claim-RPC idiom) with NO re-fan-out and NO re-audit. (The service_requests
--     'completed' enum ALREADY exists in the …0031:28-30 CHECK — it is NOT altered here; that half of the
--     review note was a MISREAD, per the triage.)
--
--   ── C11 (Review MED) — ONE canonical critical marker ──────────────────────────────────────────
--     A result is critical iff EXISTS(obs WHERE interpretation IN ('LL','HH') OR (interpretation_overridden
--     AND interpretation='A')) — the SAME marker defined in …0082 (05-06) and mirrored in 05-09. A bare
--     non-overridden 'A' is abnormal, NOT critical. A critical publish emits kind='result_critical'
--     (distinct from 'result_ready') to each recipient.
--
-- ── Order-scoped authority ON TOP of the capability gate (D5-34/35) ──────────────────────────────────────
-- Only a lab_technician/lab_admin at the org that HOLDS the order (service_requests.accepted_by_org ∈ the
-- caller's facility_memberships) may publish that order's report — a lab that does not hold it gets
-- not_authorized BEFORE any write (T-05-26, the report EoP threat "publish to a patient you hold no order
-- for"). The order self-consents for its holder (D5-36), so the DEFINER role writes past the direct-table
-- RLS — exactly like …0061/…0082; no consent/vault gate on this write path.
--
-- ── Fan-out + auto-flow (D5-14/15/16/17/19) ──────────────────────────────────────────────────────────────
-- On success: diagnostic_report→final (+issued_at, +D5-19 auto-link to the order's visit/episode in the
-- SAME atomic UPDATE), its observations→final (interpretation refreshed — see the guarded recompute below),
-- the service_request→completed; then EXACTLY ONE minimal non-PHI notification per recipient — the patient
-- (patients.user_id) + the ordering provider (encounters.recorded_by via the order's encounter_id, NULL-safe
-- → patient only), kind result_critical/result_ready. The published report + final observations AUTO-FLOW
-- into the Phase-3 api_get_my_timeline / trends (D5-15) with NO new projection code (…0055/…0061 UNION over
-- the patient's own diagnostic_reports + observations) — 05-08 VERIFIES that auto-flow, it does not rebuild it.
--
-- ── Interpretation refresh on publish (D5-09, the footguns checklist) ────────────────────────────────────────────
-- Interpretation is computed+stored at ENTRY (…0082 upsert). On publish we re-store it with a UNIT-GUARDED
-- refresh that ONLY recomputes a pure auto flag (non-overridden, not a directional LL/HH), so an amended
-- value's auto flag is refreshed while a manual override (interpretation_overridden) and a manual critical
-- (LL/HH) are PRESERVED — a naive recompute-from-value would DOWNGRADE a manual-critical 'LL' to a plain
-- 'L' (the observation row stores the RESULT, not the manual_critical/override INPUTS). The unit guard
-- (range_unit = value_unit) is preserved verbatim from …0082 so a mismatched-unit value is never flagged.
--
-- ── No RLS recursion / advisor parity (ENGINEERING "What NOT to Use" / …0047) ─────────────────────────────────
-- plpgsql SECURITY DEFINER SET search_path = '' · fully-qualified (public.* / auth.users / extensions.crypt
-- / authz.*; pg_catalog builtins jsonb_build_object/jsonb_strip_nulls/now resolve implicitly) · (SELECT
-- auth.uid()) initPlan-wrapped · REVOKE-FROM-PUBLIC,anon + GRANT-TO-authenticated footer. The AFTER audit
-- triggers on diagnostic_reports/observations/service_requests (…0032/…0033/…0031) record every write
-- append-only with the caller as actor (T-05-29) — no explicit publish audit row is needed.
--
-- Depends on: 008 (authz.is_active/has_permission), 016/065 (the api_verify_password bcrypt-vs-auth.users
-- step-up pattern), 031 (public.service_requests + the 'completed' status CHECK — unaltered), 032 (public.
-- diagnostic_reports + diagnostic_report.write seed + audit trigger), 033/080 (public.observations +
-- interpretation/range cols + audit trigger), 053/083 (public.attachments + status), 075 (accepted_by_org),
-- 077 (public.notifications — the fan-out target), 082 (the upsert/interpretation semantics mirrored here),
-- 030 (public.encounters.recorded_by — the ordering-provider uid), 004/019 (facility_memberships). Portable
-- standard SQL (D-02): idempotent (CREATE OR REPLACE); no secrets; no forward reference; applies on …0084.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- public.publish_report(p_diagnostic_report_id, p_stepup_password) — the LAB-04 publish composition.
--   Returns {published:true, report_id, service_request_id, critical, kind, recipients}
--        OR {published:false, reason:'already_final'} (C9 idempotent no-op — RETURN, never RAISE).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.publish_report(
  p_diagnostic_report_id uuid,
  p_stepup_password      text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_pwd_hash     text;
  v_pid          uuid;
  v_sr           uuid;
  v_lab_org      uuid;
  v_enc          uuid;
  v_has_value    boolean;
  v_has_file     boolean;
  v_id           uuid;
  v_critical     boolean;
  v_kind         text;
  v_title        text;
  v_patient_uid  uuid;
  v_provider_uid uuid;
  v_recipients   int := 0;
BEGIN
  -- (1) Auth + active. A suspended lab staffer keeps their membership, so is_active is the gate.
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- (1b) C10 / AUTH-07 — server-verified recent re-auth BEFORE any write (DF-49: bind the proof to the
  --      mutation; the server ALWAYS verifies). bcrypt-vs auth.users.encrypted_password via extensions.crypt
  --      (the api_set_record_sharing_posture …0065 pattern). Wrong / absent / OAuth-only → reauth_required.
  IF p_stepup_password IS NULL OR p_stepup_password = '' THEN
    RAISE EXCEPTION 'reauth_required' USING ERRCODE = 'P0001';
  END IF;
  SELECT u.encrypted_password INTO v_pwd_hash FROM auth.users u WHERE u.id = v_uid;
  IF v_pwd_hash IS NULL OR v_pwd_hash = ''
     OR v_pwd_hash <> extensions.crypt(p_stepup_password, v_pwd_hash) THEN
    RAISE EXCEPTION 'reauth_required' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the report → patient + order (0-leak: a missing report → not_authorized, never "not found").
  SELECT dr.patient_id, dr.service_request_id
    INTO v_pid, v_sr
  FROM public.diagnostic_reports dr
  WHERE dr.id = p_diagnostic_report_id;
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- (2) Order-scoped publish authority (D5-34/35): the report's order must be a LAB order this caller
  --     HOLDS — accepted_by_org ∈ the caller's lab_technician/lab_admin memberships. A non-holding lab
  --     (or a report with no lab order) → not_authorized BEFORE any write (T-05-26). Resolve the order's
  --     accepting org + encounter here (the encounter resolves the ordering provider for the fan-out).
  SELECT sr.accepted_by_org, sr.encounter_id
    INTO v_lab_org, v_enc
  FROM public.service_requests sr
  WHERE sr.id = v_sr AND sr.fulfillment_actor = 'lab';

  IF v_lab_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_lab_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- (3) Capability gate: diagnostic_report.write (seeded to lab_technician/lab_admin, …0032) at the lab org.
  IF NOT (SELECT authz.has_permission('diagnostic_report.write', v_lab_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- (4) C8 publish gate — the report MUST carry a real result: ≥1 observation with a NON-NULL value
  --     matching its value_type, OR ≥1 attachment WHERE status='current'. A blank auto-seeded observation
  --     (typed, valueless) and a soft-removed-only attachment ('entered-in-error') are excluded → a report
  --     with neither is empty_report (D5-20/T-05-27). boolean=false counts (footguns: false is a value).
  v_has_value := EXISTS (
    SELECT 1 FROM public.observations o
    WHERE o.diagnostic_report_id = p_diagnostic_report_id
      AND (
        (o.value_type = 'quantity' AND o.value_quantity      IS NOT NULL)
        OR (o.value_type = 'string'   AND o.value_string        IS NOT NULL)
        OR (o.value_type = 'integer'  AND o.value_integer       IS NOT NULL)
        OR (o.value_type = 'boolean'  AND o.value_boolean       IS NOT NULL)
        OR (o.value_type = 'codeable' AND o.value_codeable_code IS NOT NULL)
      )
  );
  v_has_file := EXISTS (
    SELECT 1 FROM public.attachments a
    WHERE a.diagnostic_report_id = p_diagnostic_report_id
      AND a.status = 'current'
  );
  IF NOT (v_has_value OR v_has_file) THEN
    RAISE EXCEPTION 'empty_report' USING ERRCODE = 'P0001';
  END IF;

  -- (5) C9 idempotent flip + D5-19 episode auto-link (ONE atomic UPDATE). The report goes final ONLY when
  --     it is not already final; a second publish matches 0 rows → RETURN already_final (no fan-out/re-audit).
  --     The report auto-links to the order's visit (encounter_id) + care-thread episode (part_of) via the
  --     order's fhir_extensions — jsonb_strip_nulls drops either when the order carries none.
  UPDATE public.diagnostic_reports dr
     SET status          = 'final',
         issued_at       = now(),
         effective_time  = COALESCE(dr.effective_time, dr.collected_at, now()),
         organization_id = v_lab_org,
         fhir_extensions = COALESCE(dr.fhir_extensions, '{}'::jsonb)
           || jsonb_strip_nulls(jsonb_build_object(
                'part_of_encounter_id',
                  (SELECT sr.encounter_id::text
                     FROM public.service_requests sr WHERE sr.id = dr.service_request_id),
                'part_of_episode_encounter_id',
                  (SELECT sr.fhir_extensions ->> 'part_of_encounter_id'
                     FROM public.service_requests sr WHERE sr.id = dr.service_request_id)
              )),
         updated_at      = now()
   WHERE dr.id = p_diagnostic_report_id
     AND dr.status <> 'final'
  RETURNING dr.id INTO v_id;

  IF v_id IS NULL THEN
    -- Already final: a re-publish is a no-op (RETURN, never RAISE) — no re-fan-out, no re-audit (C9).
    RETURN jsonb_build_object('published', false, 'reason', 'already_final');
  END IF;

  -- Observations → final, interpretation refreshed with the UNIT-GUARDED recompute (D5-09/footguns):
  --   • interpretation_overridden → preserve (a manual override is authoritative);
  --   • a directional LL/HH        → preserve (a manual critical; auto-compute never yields LL/HH);
  --   • else, IF unit-matched quantity → recompute L/H/N from the stored value+range; else keep as stored.
  UPDATE public.observations o
     SET status = 'final',
         interpretation = CASE
           WHEN o.interpretation_overridden       THEN o.interpretation
           WHEN o.interpretation IN ('LL', 'HH')  THEN o.interpretation
           WHEN o.value_type = 'quantity'
                AND o.value_quantity       IS NOT NULL
                AND o.reference_range_low  IS NOT NULL
                AND o.reference_range_high IS NOT NULL
                AND o.reference_range_unit IS NOT NULL
                AND o.value_unit           IS NOT NULL
                AND o.reference_range_unit = o.value_unit
             THEN CASE
               WHEN o.value_quantity < o.reference_range_low  THEN 'L'
               WHEN o.value_quantity > o.reference_range_high THEN 'H'
               ELSE 'N'
             END
           ELSE o.interpretation
         END,
         updated_at = now()
   WHERE o.diagnostic_report_id = p_diagnostic_report_id
     AND o.status <> 'final';

  -- The order is fulfilled → completed (the enum already exists in the …0031 CHECK; NOT altered — C9 note).
  UPDATE public.service_requests
     SET status = 'completed', updated_at = now()
   WHERE id = v_sr
     AND status <> 'completed';

  -- (6) C11 canonical critical marker (read from the now-final, refreshed interpretations) + fan-out.
  v_critical := EXISTS (
    SELECT 1 FROM public.observations o
    WHERE o.diagnostic_report_id = p_diagnostic_report_id
      AND (o.interpretation IN ('LL', 'HH')
           OR (o.interpretation_overridden AND o.interpretation = 'A'))
  );
  v_kind  := CASE WHEN v_critical THEN 'result_critical'                ELSE 'result_ready'          END;
  v_title := CASE WHEN v_critical THEN 'A critical lab result is ready' ELSE 'New lab result ready'  END;

  -- Patient recipient (NULL-safe: an unclaimed patient has no user_id → skip).
  SELECT p.user_id INTO v_patient_uid FROM public.patients p WHERE p.id = v_pid;
  IF v_patient_uid IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_patient_uid, v_kind, 'diagnostic_report', p_diagnostic_report_id, v_title);
    v_recipients := v_recipients + 1;
  END IF;

  -- Ordering-provider recipient via encounters.recorded_by (D5-14; NULL-safe — a standalone/patient-fulfilled
  -- order with no encounter or no recorder → patient only). Deduped against the patient (never double-notify).
  IF v_enc IS NOT NULL THEN
    SELECT e.recorded_by INTO v_provider_uid FROM public.encounters e WHERE e.id = v_enc;
  END IF;
  IF v_provider_uid IS NOT NULL AND v_provider_uid IS DISTINCT FROM v_patient_uid THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_provider_uid, v_kind, 'diagnostic_report', p_diagnostic_report_id, v_title);
    v_recipients := v_recipients + 1;
  END IF;

  -- (7) Audit is automatic: the AFTER triggers on diagnostic_reports/observations/service_requests recorded
  --     every status flip append-only with (SELECT auth.uid()) as the actor (T-05-29). No explicit row needed.
  RETURN jsonb_build_object(
    'published',          true,
    'report_id',          v_id,
    'service_request_id', v_sr,
    'critical',           v_critical,
    'kind',               v_kind,
    'recipients',         v_recipients
  );
END;
$$;

REVOKE ALL ON FUNCTION public.publish_report(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.publish_report(uuid, text) TO authenticated;
