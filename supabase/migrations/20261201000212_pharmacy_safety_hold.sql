-- 20261201000212_pharmacy_safety_hold.sql
--
-- Pharmacy safety hold: a contraindication or an allergy match stops the dispense until a
-- pharmacist documents WHY they are proceeding and re-proves who they are.
--
-- ── What existed ────────────────────────────────────────────────────────────────────────────
-- api_dispense_medication (…0105) re-runs the safety check under the row lock. A `major` finding
-- needs a coded acknowledgment; a `contraindicated` one raised contraindicated_blocked with no way
-- forward at all ("non-overridable in v1 … DF-83"). So the two real outcomes at the counter were
-- "tick a coded reason" or "cannot dispense, ever" — and the second one pushes a pharmacist who has
-- spoken to the prescriber to hand the medicine over outside the system, where nothing is recorded.
-- A drug–allergy cross-reactivity (`major`) needed no more than any other coded tick.
--
-- ── What this migration adds ────────────────────────────────────────────────────────────────
--   1. public.medication_safety_holds — a durable hold with the findings that caused it.
--   2. api_place_medication_safety_hold — the holding pharmacist records the hold; the prescriber
--      is told.
--   3. api_override_medication_safety_hold — requires a coded reason, a written justification and
--      a SERVER-verified password step-up. The override is bound to the exact findings it was
--      given for, to the pharmacist who gave it, and to a short window.
--   4. Enforcement inside api_dispense_medication: hold-level findings without a matching live
--      override still raise contraindicated_blocked — the pre-existing contract — or, for an
--      allergy-only hold, safety_hold_override_required.
--   5. Two table triggers on medication_dispenses, so the rule holds for ANY writer: an un-overridden
--      hold refuses the insert, and a used override is consumed by the dispense it authorised.
--
-- "Hold-level" = every `contraindicated` finding (drug–drug or drug–allergy) plus every
-- drug–allergy finding at `major`. Other `major` findings keep the coded acknowledgment of …0105.
--
-- Depends on: …0104 (api_check_medication_safety), …0105 (api_dispense_medication), …0077.

-- ── 1. what counts as hold-level ────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION authz.safety_hold_findings(p_safety jsonb)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT COALESCE(jsonb_agg(f ORDER BY f ->> 'finding_id'), '[]'::jsonb)
  FROM jsonb_array_elements(COALESCE(p_safety -> 'findings', '[]'::jsonb)) f
  WHERE f ->> 'tier' = 'contraindicated'
     OR (f ->> 'kind' = 'allergy' AND f ->> 'tier' = 'major');
$$;

-- The identity of a set of hold-level findings. An override is valid for exactly one digest.
CREATE OR REPLACE FUNCTION authz.safety_hold_digest(p_hold_findings jsonb)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT md5(COALESCE(string_agg(f ->> 'finding_id', ',' ORDER BY f ->> 'finding_id'), ''))
  FROM jsonb_array_elements(COALESCE(p_hold_findings, '[]'::jsonb)) f;
$$;

REVOKE ALL ON FUNCTION authz.safety_hold_findings(jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION authz.safety_hold_digest(jsonb)   FROM PUBLIC, anon, authenticated;

-- ── 2. the hold ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.medication_safety_holds (
  id                          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  medication_request_id       uuid NOT NULL REFERENCES public.medication_requests(id) ON DELETE CASCADE,
  patient_id                  uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  organization_id             uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  status                      text NOT NULL DEFAULT 'active'
                                CHECK (status IN ('active', 'overridden', 'dispensed', 'released', 'expired')),
  findings                    jsonb NOT NULL,
  result_digest               text NOT NULL,
  dispensed_ingredient_rxcuis text[],
  placed_by                   uuid NOT NULL,
  placed_at                   timestamptz NOT NULL DEFAULT now(),
  override_coded_reason       text CHECK (override_coded_reason IS NULL OR override_coded_reason IN (
                                'prescriber_confirmed', 'allergy_history_reviewed',
                                'benefit_outweighs_risk', 'monitoring_plan_in_place', 'other')),
  override_reason_cipher      bytea,
  overridden_by               uuid,
  overridden_at               timestamptz,
  override_expires_at         timestamptz,
  dispense_id                 uuid REFERENCES public.medication_dispenses(id) ON DELETE SET NULL,
  resolved_at                 timestamptz,
  CONSTRAINT medication_safety_holds_override_complete CHECK (
    status NOT IN ('overridden', 'dispensed')
    OR (override_coded_reason IS NOT NULL AND override_reason_cipher IS NOT NULL
        AND overridden_by IS NOT NULL AND overridden_at IS NOT NULL AND override_expires_at IS NOT NULL))
);

-- At most one OPEN hold per prescription.
CREATE UNIQUE INDEX IF NOT EXISTS medication_safety_holds_open_uq
  ON public.medication_safety_holds (medication_request_id) WHERE status IN ('active', 'overridden');
CREATE INDEX IF NOT EXISTS idx_medication_safety_holds_org
  ON public.medication_safety_holds (organization_id, status, placed_at DESC);

ALTER TABLE public.medication_safety_holds ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.medication_safety_holds FROM PUBLIC, anon, authenticated;
-- No direct client read: `findings` names the drug and the allergen. api_list_medication_safety_holds
-- checks the pharmacy's dispensing permission and audits the read.

DROP TRIGGER IF EXISTS medication_safety_holds_audit ON public.medication_safety_holds;
CREATE TRIGGER medication_safety_holds_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.medication_safety_holds
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

DROP TRIGGER IF EXISTS rate_limit_write ON public.medication_safety_holds;
CREATE TRIGGER rate_limit_write
  BEFORE INSERT OR UPDATE ON public.medication_safety_holds
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

DROP TRIGGER IF EXISTS trg_medication_safety_holds_bind_override_reason ON public.medication_safety_holds;
CREATE TRIGGER trg_medication_safety_holds_bind_override_reason
  BEFORE INSERT OR UPDATE OF override_reason_cipher ON public.medication_safety_holds
  FOR EACH ROW EXECUTE FUNCTION authz.bind_row_cipher('override_reason_cipher');

-- ── 3. shared guards ────────────────────────────────────────────────────────────────────────
-- The pharmacist must belong to the pharmacy that HOLDS THE CLAIM on this prescription (the …0105
-- order-scoped authority) and that pharmacy must be the one named in the call. Locks the
-- prescription so a hold cannot be placed or overridden while a dispense of it is in flight.
CREATE OR REPLACE FUNCTION authz.assert_holding_pharmacist(
  p_medication_request_id uuid,
  p_organization_id       uuid
)
RETURNS public.medication_requests
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_mr  public.medication_requests;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) OR p_organization_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT mr.* INTO v_mr
  FROM public.medication_requests mr
  WHERE mr.id = p_medication_request_id
  FOR UPDATE;

  IF v_mr.id IS NULL
     OR v_mr.accepted_by_org IS DISTINCT FROM p_organization_id
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid AND fm.facility_id = p_organization_id AND fm.role = 'pharmacist')
     OR NOT (SELECT authz.has_permission('medication_dispense.write', p_organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  RETURN v_mr;
END;
$$;

-- The safety check, fail-closed. Any error inside it, a NULL, or a denied record read is a refusal —
-- never an all-clear (the …0105 step-11 rule, restated once here for both hold RPCs).
CREATE OR REPLACE FUNCTION authz.checked_medication_safety(
  p_medication_request_id       uuid,
  p_dispensed_ingredient_rxcuis text[]
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_safety   jsonb;
  v_sqlstate text;
BEGIN
  BEGIN
    v_safety := public.api_check_medication_safety_unbudgeted(
                  p_medication_request_id       := p_medication_request_id,
                  p_dispensed_ingredient_rxcuis := p_dispensed_ingredient_rxcuis);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    RAISE EXCEPTION 'safety_check_failed'
      USING ERRCODE = 'P0001', DETAIL = 'check_sqlstate=' || COALESCE(v_sqlstate, 'unknown');
  END;

  IF v_safety IS NULL
     OR COALESCE(v_safety -> 'coverage' ->> 'record_access', 'denied') <> 'granted' THEN
    RAISE EXCEPTION 'safety_check_failed'
      USING ERRCODE = 'P0001', DETAIL = 'record_access_denied';
  END IF;

  RETURN v_safety;
END;
$$;

REVOKE ALL ON FUNCTION authz.assert_holding_pharmacist(uuid, uuid)   FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION authz.checked_medication_safety(uuid, text[]) FROM PUBLIC, anon, authenticated;

-- ── 4. api_place_medication_safety_hold ─────────────────────────────────────────────────────
-- Evaluates the prescription (against the product actually about to be handed over, when the
-- pharmacist is substituting) and records a hold if anything hold-level fires. Calling it again is
-- how a hold is refreshed after the findings change, and how it is released once they clear.
CREATE OR REPLACE FUNCTION public.api_place_medication_safety_hold(
  p_medication_request_id       uuid,
  p_organization_id             uuid,
  p_dispensed_ingredient_rxcuis text[] DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid := (SELECT auth.uid());
  v_mr       public.medication_requests;
  v_safety   jsonb;
  v_findings jsonb;
  v_digest   text;
  v_open     public.medication_safety_holds;
  v_hold_id  uuid;
  v_provider uuid;
BEGIN
  v_mr := authz.assert_holding_pharmacist(p_medication_request_id, p_organization_id);

  IF v_mr.intent <> 'order' OR v_mr.status NOT IN ('active', 'on-hold') THEN
    RAISE EXCEPTION 'prescription_not_dispensable' USING ERRCODE = 'P0001';
  END IF;

  v_safety   := authz.checked_medication_safety(p_medication_request_id, p_dispensed_ingredient_rxcuis);
  v_findings := authz.safety_hold_findings(v_safety);
  v_digest   := authz.safety_hold_digest(v_findings);

  SELECT h.* INTO v_open
  FROM public.medication_safety_holds h
  WHERE h.medication_request_id = p_medication_request_id
    AND h.status IN ('active', 'overridden');

  -- Nothing hold-level any more: an open hold has nothing left to hold.
  IF jsonb_array_length(v_findings) = 0 THEN
    IF v_open.id IS NOT NULL THEN
      UPDATE public.medication_safety_holds SET status = 'released', resolved_at = now()
       WHERE id = v_open.id;
    END IF;
    RETURN jsonb_build_object('hold', false, 'released_hold_id', v_open.id, 'findings', '[]'::jsonb);
  END IF;

  -- The same findings are already on hold (or already overridden and still usable): report it.
  IF v_open.id IS NOT NULL
     AND v_open.result_digest = v_digest
     AND (v_open.status = 'active' OR v_open.override_expires_at > now()) THEN
    RETURN jsonb_build_object(
      'hold',          true,
      'hold_id',       v_open.id,
      'status',        v_open.status,
      'result_digest', v_digest,
      'already_held',  true,
      'findings',      v_findings);
  END IF;

  -- Different findings, or an override that ran out: close the stale hold and open a fresh one.
  IF v_open.id IS NOT NULL THEN
    UPDATE public.medication_safety_holds
       SET status = CASE WHEN v_open.status = 'overridden' AND v_open.result_digest = v_digest
                         THEN 'expired' ELSE 'released' END,
           resolved_at = now()
     WHERE id = v_open.id;
  END IF;

  INSERT INTO public.medication_safety_holds (
    medication_request_id, patient_id, organization_id, findings, result_digest,
    dispensed_ingredient_rxcuis, placed_by)
  VALUES (
    p_medication_request_id, v_mr.patient_id, p_organization_id, v_findings, v_digest,
    p_dispensed_ingredient_rxcuis, v_uid)
  RETURNING id INTO v_hold_id;

  -- The prescriber is told a hold exists. No drug name: it reveals the condition on a lock screen.
  IF v_mr.encounter_id IS NOT NULL THEN
    SELECT e.recorded_by INTO v_provider FROM public.encounters e WHERE e.id = v_mr.encounter_id;
  END IF;
  IF v_provider IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_provider, 'prescription_safety_hold', 'medication_request', p_medication_request_id,
            'A prescription you issued is on a pharmacy safety hold');
  END IF;

  RETURN jsonb_build_object(
    'hold',          true,
    'hold_id',       v_hold_id,
    'status',        'active',
    'result_digest', v_digest,
    'already_held',  false,
    'findings',      v_findings);
END;
$$;

REVOKE ALL ON FUNCTION public.api_place_medication_safety_hold(uuid, uuid, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_place_medication_safety_hold(uuid, uuid, text[]) TO authenticated;

-- ── 5. api_override_medication_safety_hold ──────────────────────────────────────────────────
-- Order of checks matters and mirrors …0105: the password is verified BEFORE any row is read or
-- locked, so an unauthenticated-in-practice session learns nothing about the hold.
CREATE OR REPLACE FUNCTION public.api_override_medication_safety_hold(
  p_hold_id         uuid,
  p_organization_id uuid,
  p_coded_reason    text,
  p_override_reason text,
  p_stepup_password text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid      uuid := (SELECT auth.uid());
  v_hold     public.medication_safety_holds;
  v_mr       public.medication_requests;
  v_safety   jsonb;
  v_expires  timestamptz;
  v_provider uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Step-up: SERVER-verified against auth.users (…0016). A client-side prompt is not a boundary.
  IF NOT COALESCE(public.api_verify_password_unbudgeted(p_stepup_password), false) THEN
    RAISE EXCEPTION 'reauth_required' USING ERRCODE = 'P0001';
  END IF;

  SELECT h.* INTO v_hold
  FROM public.medication_safety_holds h
  WHERE h.id = p_hold_id AND h.organization_id = p_organization_id;
  IF v_hold.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_mr := authz.assert_holding_pharmacist(v_hold.medication_request_id, p_organization_id);

  -- Re-read under the prescription lock taken above.
  SELECT h.* INTO v_hold FROM public.medication_safety_holds h WHERE h.id = p_hold_id FOR UPDATE;
  IF v_hold.status <> 'active' THEN
    RAISE EXCEPTION 'hold_not_active' USING ERRCODE = 'P0001';
  END IF;
  IF v_mr.intent <> 'order' OR v_mr.status NOT IN ('active', 'on-hold') THEN
    RAISE EXCEPTION 'prescription_not_dispensable' USING ERRCODE = 'P0001';
  END IF;

  IF p_coded_reason IS NULL OR p_coded_reason NOT IN (
       'prescriber_confirmed', 'allergy_history_reviewed',
       'benefit_outweighs_risk', 'monitoring_plan_in_place', 'other') THEN
    RAISE EXCEPTION 'invalid_override_reason' USING ERRCODE = 'P0001';
  END IF;
  -- The written justification is the documented reason; a coded tick alone is not one.
  IF p_override_reason IS NULL OR length(btrim(p_override_reason)) < 20 THEN
    RAISE EXCEPTION 'override_reason_required' USING ERRCODE = 'P0001';
  END IF;

  -- The override is for the findings the pharmacist was SHOWN. If the patient's record changed
  -- since the hold was placed, the hold must be re-placed and the new findings read.
  v_safety := authz.checked_medication_safety(v_hold.medication_request_id, v_hold.dispensed_ingredient_rxcuis);
  IF authz.safety_hold_digest(authz.safety_hold_findings(v_safety)) IS DISTINCT FROM v_hold.result_digest THEN
    RAISE EXCEPTION 'safety_findings_changed' USING ERRCODE = 'P0001';
  END IF;

  v_expires := now() + interval '15 minutes';

  UPDATE public.medication_safety_holds SET
         status                 = 'overridden',
         override_coded_reason  = p_coded_reason,
         override_reason_cipher = authz.encrypt_phi(btrim(p_override_reason)),
         overridden_by          = v_uid,
         overridden_at          = now(),
         override_expires_at    = v_expires
   WHERE id = p_hold_id;

  -- A HIGH audit row in addition to the row-level one: an overridden contraindication is the event
  -- a medication-safety review looks for, and it should not have to be reconstructed from a diff.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(p_organization_id)),
    'medication_safety_holds',
    p_hold_id,
    'UPDATE',
    jsonb_build_object(
      'severity',              'HIGH',
      'event',                 'safety_hold_overridden',
      'medication_request_id', v_hold.medication_request_id,
      'patient_id',            v_hold.patient_id,
      'organization_id',       p_organization_id,
      'coded_reason',          p_coded_reason,
      'result_digest',         v_hold.result_digest,
      'finding_count',         jsonb_array_length(v_hold.findings),
      'stepup_verified',       true,
      'expires_at',            v_expires)
  );

  IF v_mr.encounter_id IS NOT NULL THEN
    SELECT e.recorded_by INTO v_provider FROM public.encounters e WHERE e.id = v_mr.encounter_id;
  END IF;
  IF v_provider IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_provider, 'prescription_safety_override', 'medication_request', v_hold.medication_request_id,
            'A pharmacy safety hold on a prescription you issued was overridden');
  END IF;

  RETURN jsonb_build_object(
    'overridden',          true,
    'hold_id',             p_hold_id,
    'result_digest',       v_hold.result_digest,
    'override_expires_at', v_expires);
END;
$$;

REVOKE ALL ON FUNCTION public.api_override_medication_safety_hold(uuid, uuid, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_override_medication_safety_hold(uuid, uuid, text, text, text) TO authenticated;

-- ── 6. api_list_medication_safety_holds ─────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_list_medication_safety_holds(
  p_organization_id uuid,
  p_status          text    DEFAULT 'open',
  p_limit           integer DEFAULT 50
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid   uuid;
  v_items jsonb;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid))
     OR p_organization_id IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid AND fm.facility_id = p_organization_id AND fm.role = 'pharmacist')
     OR NOT (SELECT authz.has_permission('medication_dispense.write', p_organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_status IS NULL OR p_status NOT IN ('open', 'closed', 'all') THEN
    RAISE EXCEPTION 'invalid_status' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(x.item ORDER BY x.placed_at DESC), '[]'::jsonb)
  INTO v_items
  FROM (
    SELECT h.placed_at,
           jsonb_build_object(
             'hold_id',               h.id,
             'medication_request_id', h.medication_request_id,
             'patient_app_id',        p.app_id,
             'status',                h.status,
             'findings',              h.findings,
             'result_digest',         h.result_digest,
             'placed_at',             h.placed_at,
             'placed_by_name',        (SELECT pr.display_name FROM public.profiles pr WHERE pr.id = h.placed_by),
             'override', CASE WHEN h.overridden_at IS NULL THEN NULL ELSE jsonb_build_object(
                           'coded_reason', h.override_coded_reason,
                           'reason',       authz.decrypt_phi(h.override_reason_cipher),
                           'by_name',      (SELECT pr.display_name FROM public.profiles pr WHERE pr.id = h.overridden_by),
                           'at',           h.overridden_at,
                           'expires_at',   h.override_expires_at,
                           'usable',       h.status = 'overridden' AND h.override_expires_at > now()) END,
             'dispense_id',           h.dispense_id,
             'resolved_at',           h.resolved_at
           ) AS item
    FROM public.medication_safety_holds h
    JOIN public.patients p ON p.id = h.patient_id
    WHERE h.organization_id = p_organization_id
      AND (p_status = 'all'
           OR (p_status = 'open'   AND h.status IN ('active', 'overridden'))
           OR (p_status = 'closed' AND h.status NOT IN ('active', 'overridden')))
    ORDER BY h.placed_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200)
  ) x;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(p_organization_id)), 'medication_safety_holds', NULL, 'READ',
          jsonb_build_object('op', 'list_medication_safety_holds', 'organization_id', p_organization_id,
                             'status', p_status, 'returned', jsonb_array_length(v_items)));

  RETURN jsonb_build_object(
    'organization_id', p_organization_id,
    'status',          p_status,
    'count',           jsonb_array_length(v_items),
    'items',           v_items);
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_medication_safety_holds(uuid, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_medication_safety_holds(uuid, text, integer) TO authenticated;

-- ── 7. enforcement at dispense ──────────────────────────────────────────────────────────────
-- Called by api_dispense_medication with the safety result it has just computed UNDER THE LOCK,
-- against the product actually being dispensed. Returns only when the dispense may proceed.
CREATE OR REPLACE FUNCTION authz.enforce_dispense_safety_hold(
  p_medication_request_id uuid,
  p_safety                jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_findings jsonb := authz.safety_hold_findings(p_safety);
  v_digest   text;
BEGIN
  IF jsonb_array_length(v_findings) = 0 THEN
    -- The reason for any open hold has gone (an allergy refuted, an interacting course ended).
    UPDATE public.medication_safety_holds SET status = 'released', resolved_at = now()
     WHERE medication_request_id = p_medication_request_id
       AND status IN ('active', 'overridden');
    RETURN;
  END IF;

  v_digest := authz.safety_hold_digest(v_findings);

  -- A live override: for THESE findings, by THIS pharmacist, not yet used, not yet lapsed.
  IF EXISTS (
    SELECT 1 FROM public.medication_safety_holds h
    WHERE h.medication_request_id = p_medication_request_id
      AND h.status = 'overridden'
      AND h.result_digest = v_digest
      AND h.overridden_by = (SELECT auth.uid())
      AND h.override_expires_at > now()
  ) THEN
    RETURN;
  END IF;

  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_findings) f WHERE f ->> 'tier' = 'contraindicated') THEN
    RAISE EXCEPTION 'contraindicated_blocked' USING ERRCODE = 'P0001';
  END IF;
  RAISE EXCEPTION 'safety_hold_override_required' USING ERRCODE = 'P0001';
END;
$$;

REVOKE ALL ON FUNCTION authz.enforce_dispense_safety_hold(uuid, jsonb) FROM PUBLIC, anon, authenticated;

-- Swap the unconditional hard stop in api_dispense_medication for the call above. Patched from the
-- catalog (see …0209 §4 for why): the rest of that 400-line function — locking, idempotency, fill
-- episodes, the major-finding acknowledgments — is deliberately left exactly as …0105 wrote it.
DO $patch$
DECLARE
  v_oid     oid;
  v_def     text;
  v_pattern text :=
    '-- Contraindicated → hard stop.*?Phase 9\.\s+'
    || 'IF EXISTS \(\s+SELECT 1 FROM jsonb_array_elements\(v_gating\) g WHERE g ->> ''tier'' = ''contraindicated''\s+\) THEN\s+'
    || 'RAISE EXCEPTION ''contraindicated_blocked'' USING ERRCODE = ''P0001'';\s+END IF;';
BEGIN
  SELECT p.oid INTO STRICT v_oid
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname = 'api_dispense_medication';

  v_def := pg_get_functiondef(v_oid);
  IF regexp_count(v_def, v_pattern) <> 1 THEN
    RAISE EXCEPTION 'pharmacy_safety_hold: api_dispense_medication no longer contains the expected contraindicated hard stop';
  END IF;

  EXECUTE regexp_replace(
    v_def,
    v_pattern,
    '-- Hold-level findings (every contraindicated; every drug–allergy at major) need a live safety-hold' || E'\n'
    || '  -- override (…0212): documented reason + step-up, bound to these findings and this pharmacist.' || E'\n'
    || '  -- Without one this still raises contraindicated_blocked, exactly as before.' || E'\n'
    || '  PERFORM authz.enforce_dispense_safety_hold(p_medication_request_id, v_safety);');
END
$patch$;

-- ── 8. table-level backstop ─────────────────────────────────────────────────────────────────
-- Whatever writes a completed dispense, an un-overridden hold on that prescription refuses it.
CREATE OR REPLACE FUNCTION authz.block_dispense_on_active_safety_hold()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.status = 'completed' AND EXISTS (
    SELECT 1 FROM public.medication_safety_holds h
    WHERE h.medication_request_id = NEW.medication_request_id
      AND h.status = 'active'
  ) THEN
    RAISE EXCEPTION 'safety_hold_active' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;

-- An override authorises ONE dispense. The next fill is a new clinical decision.
CREATE OR REPLACE FUNCTION authz.consume_safety_hold_override()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.status = 'completed' THEN
    UPDATE public.medication_safety_holds
       SET status = 'dispensed', dispense_id = NEW.id, resolved_at = now()
     WHERE medication_request_id = NEW.medication_request_id
       AND status = 'overridden';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION authz.block_dispense_on_active_safety_hold() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION authz.consume_safety_hold_override()         FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_medication_dispenses_safety_hold ON public.medication_dispenses;
CREATE TRIGGER trg_medication_dispenses_safety_hold
  BEFORE INSERT ON public.medication_dispenses
  FOR EACH ROW EXECUTE FUNCTION authz.block_dispense_on_active_safety_hold();

DROP TRIGGER IF EXISTS trg_medication_dispenses_consume_override ON public.medication_dispenses;
CREATE TRIGGER trg_medication_dispenses_consume_override
  AFTER INSERT ON public.medication_dispenses
  FOR EACH ROW EXECUTE FUNCTION authz.consume_safety_hold_override();
