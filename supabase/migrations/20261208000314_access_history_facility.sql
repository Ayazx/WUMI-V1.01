-- D138: the patient's access history named a staff member's first facility, not where the access
-- happened: a break-glass at Al-Shifa showed as the doctor's evening clinic. D139: flag the patient's own
-- actions so they read as "You", not as an unnamed clinician at an unknown facility.
CREATE OR REPLACE FUNCTION public.api_get_my_access_history_unbudgeted(p_limit integer DEFAULT 50, p_offset integer DEFAULT 0, p_type text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_out        jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the caller's OWN patient row (never a parameter — the owner can only
  -- ever read the access history of SELF).
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  -- ── The owner-scoped receipt feed ──────────────────────────────────────────
  -- (1) authz.audit_log rows that resolve to a record the caller owns, UNION
  -- (2) the caller's own break_glass_grants rows (their reason/window). Read
  -- inside the DEFINER context (audit_log has no client grant); NO write occurs.
  WITH audit_receipts AS (
    SELECT
      a.ts                                                    AS ts,
      a.actor_uid                                             AS actor_uid,
      a.actor_role                                            AS actor_role,
      a.table_name                                            AS table_name,
      a.action                                                AS action,
      -- Always a clean boolean (never NULL): COALESCE the HIGH-severity probe so a
      -- row without a severity key flags false, not null (the D3-24 banner + the
      -- Flutter model consume a boolean). break_glass_grants audit rows are NOT
      -- projected here — the grant table itself is UNION'd below with richer data
      -- (its reason/window + actor), so they surface exactly once, enriched.
      COALESCE((a.new_data->>'severity') = 'HIGH', false)     AS is_break_glass,
      NULL::uuid                                              AS facility_id
    FROM authz.audit_log a
    WHERE
      -- Direct-resolve tables: the row is (or FK-references) the caller's patient.
      (
        a.table_name = 'patients'            AND a.row_pk = v_patient_id
      )
      OR (
        a.table_name = 'patient_identifiers' AND EXISTS (
          SELECT 1 FROM public.patient_identifiers pi
          WHERE pi.id = a.row_pk AND pi.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'consents'            AND EXISTS (
          SELECT 1 FROM public.consents c
          WHERE c.id = a.row_pk AND c.patient_id = v_patient_id)
      )
      -- (break_glass_grants audit rows deliberately omitted — see bg_receipts below.)
      -- Clinical tables (approach (a), RESEARCH Open Q2): join row_pk → the
      -- table, keep only rows whose patient_id is the caller's.
      OR (
        a.table_name = 'encounters'          AND EXISTS (
          SELECT 1 FROM public.encounters t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'diagnostic_reports'  AND EXISTS (
          SELECT 1 FROM public.diagnostic_reports t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'observations'        AND EXISTS (
          SELECT 1 FROM public.observations t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'medication_requests' AND EXISTS (
          SELECT 1 FROM public.medication_requests t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'allergy_intolerances' AND to_regclass('public.allergy_intolerances') IS NOT NULL
        AND EXISTS (
          SELECT 1 FROM public.allergy_intolerances t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'conditions'          AND to_regclass('public.conditions') IS NOT NULL
        AND EXISTS (
          SELECT 1 FROM public.conditions t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
      OR (
        a.table_name = 'attachments'         AND to_regclass('public.attachments') IS NOT NULL
        AND EXISTS (
          SELECT 1 FROM public.attachments t
          WHERE t.id = a.row_pk AND t.patient_id = v_patient_id)
      )
  ),
  -- The patient's own break-glass grants (already patient-readable via …0024
  -- RLS) — surfaced directly so the reason/window is available even though a
  -- corresponding 'break_glass_grants' audit row also exists. actor_role is left
  -- NULL here (the grant row has no role column); the enrichment CASE below folds
  -- a NULL actor_role to the generic "clinician" label.
  bg_receipts AS (
    SELECT
      g.started_at    AS ts,
      g.actor_user_id AS actor_uid,
      NULL::text      AS actor_role,
      'break_glass_grants'::text AS table_name,
      'READ'::text    AS action,
      true            AS is_break_glass,
      g.facility_id   AS facility_id
    FROM public.break_glass_grants g
    WHERE g.patient_id = v_patient_id
  ),
  feed AS (
    SELECT * FROM audit_receipts
    UNION ALL
    SELECT * FROM bg_receipts
  ),
  enriched AS (
    SELECT
      f.ts,
      (f.actor_uid = (SELECT auth.uid())) AS is_self,
      f.is_break_glass,
      -- Friendly, closed-vocabulary event_type derived from (table_name, action).
      CASE
        WHEN f.is_break_glass                       THEN 'break-glass'
        WHEN f.table_name = 'consents'              THEN 'consent change'
        WHEN f.action     = 'READ'                  THEN 'viewed'
        WHEN f.action     = 'INSERT'                THEN 'added'
        WHEN f.action     = 'UPDATE'                THEN 'updated'
        WHEN f.action     = 'DELETE'                THEN 'removed'
        ELSE 'viewed'
      END AS event_type,
      f.table_name,
      -- Actor NAME only (never contact/PHI) — mirror api_list_my_consents.
      (SELECT pr.display_name FROM public.profiles pr WHERE pr.id = f.actor_uid) AS actor_name,
      f.actor_role,
      -- Facility NAME only — never contact/PHI. D138: use the facility the row records (break-glass);
      -- otherwise name every facility the actor works at, never one picked at random.
      COALESCE(
        (SELECT fx.name FROM public.facilities fx WHERE fx.id = f.facility_id),
        (SELECT string_agg(fa.name, ' or ' ORDER BY fa.name)
           FROM public.facility_memberships fm
           JOIN public.facilities fa ON fa.id = fm.facility_id
          WHERE fm.user_id = f.actor_uid
            AND fm.valid_from <= now()
            AND (fm.valid_until IS NULL OR fm.valid_until > now()))) AS facility_name
    FROM feed f
  ),
  categorised AS (
    SELECT
      e.*,
      CASE
        WHEN e.is_break_glass                 THEN 'emergency'
        WHEN e.event_type = 'viewed'          THEN 'views'
        ELSE 'changes'   -- added / updated / removed / consent change
      END AS category
    FROM enriched e
  )
  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'ts',            c.ts,
             'actor_name',    c.actor_name,
             'actor_role',    c.actor_role,
             'facility_name', c.facility_name,
             'event_type',    c.event_type,
             'table_name',    c.table_name,
             'is_break_glass', c.is_break_glass,
             'is_self',       COALESCE(c.is_self, false)
           )
           ORDER BY c.ts DESC
         ), '[]'::jsonb)
  INTO v_out
  FROM (
    SELECT *
    FROM categorised
    WHERE (p_type IS NULL OR category = p_type)
    ORDER BY ts DESC
    LIMIT  GREATEST(p_limit, 0)
    OFFSET GREATEST(p_offset, 0)
  ) c;

  RETURN v_out;
END;
$function$;
