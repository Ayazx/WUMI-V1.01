-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- api_get_dispense_draft gains `prescribed_unit`.
--
-- Why: the workstation's dispense form read medication_requests directly to learn the unit, and RLS
-- refuses that read to a pharmacist (no policy grants it). The select returned NULL, the action posted
-- p_quantity_unit = NULL, and every dispense died on `unit_mismatch` — a screen that could never work.
-- The draft RPC is the authorised surface for exactly this state, so the unit it needs travels here.
--
-- Additive only: one column into the projection, one key into the jsonb. No gate, no write, no new
-- authority — a caller that can read the draft can already see the drug and the quantity.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.api_get_dispense_draft(
  p_medication_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid       uuid;
  v_org       uuid;
  v_status    text;
  v_n         numeric;
  v_unit      text;
  v_dose_unit text;
  v_max_fills int;
  v_cur_fill  int;
  v_sum_cur   numeric;
  v_fill_next int;
  v_rows      jsonb;
  v_count     int;
  v_total     numeric;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT mr.accepted_by_org, mr.status, mr.dispense_quantity, mr.dispense_unit, mr.dose_unit,
         COALESCE(mr.refills_allowed, 0) + 1
    INTO v_org, v_status, v_n, v_unit, v_dose_unit, v_max_fills
  FROM public.medication_requests mr
  WHERE mr.id = p_medication_request_id
    AND mr.intent = 'order';

  -- Holding-org gate — the SAME predicate …0105 dispenses with (D6-30). A non-holding pharmacy, a
  -- non-pharmacy caller, and a missing/unclaimed script all → not_authorized, BEFORE any projection
  -- (M-003: test the bypass; the …0085 0-leak convention — never an existence oracle).
  IF v_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id     = v_uid
         AND fm.facility_id = v_org
         AND fm.role        = 'pharmacist'
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- The fill-episode state, recomputed exactly as …0105 computes it (episodes, never rows).
  SELECT COALESCE(MAX(d.fill_number), 0)
    INTO v_cur_fill
  FROM public.medication_dispenses d
  WHERE d.medication_request_id = p_medication_request_id
    AND d.status = 'completed';

  v_sum_cur := 0;
  IF v_cur_fill > 0 THEN
    SELECT COALESCE(SUM(d.quantity_value), 0)
      INTO v_sum_cur
    FROM public.medication_dispenses d
    WHERE d.medication_request_id = p_medication_request_id
      AND d.status = 'completed'
      AND d.fill_number = v_cur_fill;
  END IF;

  -- Which episode the NEXT dispense joins — …0105 step (10), mirrored. An open-ended script (v_n NULL)
  -- can never satisfy an episode, so every dispense opens its own.
  IF v_cur_fill = 0 THEN
    v_fill_next := 1;
  ELSIF v_n IS NULL OR v_sum_cur >= v_n THEN
    v_fill_next := v_cur_fill + 1;
  ELSE
    v_fill_next := v_cur_fill;
  END IF;

  -- The dispense rows so far. Corrected (entered-in-error) rows ARE returned, flagged by their status,
  -- so the pharmacist can SEE that a correction happened rather than watch a row vanish (D6-17 keeps
  -- the record; hiding it here would be a soft delete by another name). They are excluded from every
  -- rollup above, as everywhere else.
  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'id',                     d.id,
             'status',                 d.status,
             'quantity_value',         d.quantity_value,
             'quantity_unit',          d.quantity_unit,
             'fill_number',            d.fill_number,
             'handed_over_at',         d.handed_over_at,
             'dispensed_code_system',  d.dispensed_code_system,
             'dispensed_code_code',    d.dispensed_code_code,
             'dispensed_code_display', d.dispensed_code_display,
             'dispensed_brand_text',   d.dispensed_brand_text
           )
           ORDER BY d.created_at
         ), '[]'::jsonb)
  INTO v_rows
  FROM public.medication_dispenses d
  WHERE d.medication_request_id = p_medication_request_id;

  SELECT COUNT(*) FILTER (WHERE d.status = 'completed')::int,
         COALESCE(SUM(d.quantity_value) FILTER (WHERE d.status = 'completed'), 0)
    INTO v_count, v_total
  FROM public.medication_dispenses d
  WHERE d.medication_request_id = p_medication_request_id;

  RETURN jsonb_build_object(
    'medication_request_id', p_medication_request_id,
    'prescription_status',   v_status,
    'dispense_quantity',     v_n,
    'dispense_unit',         v_unit,
    -- The unit the PRESCRIBER wrote the dose in. Not the dispense unit (the script may declare
    -- none, and the first fill then fixes it) — but it is the only unit the holding pharmacy is
    -- entitled to see before it decides what to hand over.
    'prescribed_unit',       v_dose_unit,
    'fills_authorized',      v_max_fills,
    'fill_number_next',      v_fill_next,
    -- The balance owed WITHIN the episode the next dispense joins — the number the Resume screen
    -- pre-fills. NULL (not 0) on an open-ended script: the balance is genuinely UNKNOWN without an
    -- authorised quantity, and 0 would be a fabricated answer (ENGINEERING.md §2).
    'balance_this_fill',     CASE WHEN v_n IS NULL THEN NULL
                                  WHEN v_fill_next > v_cur_fill THEN v_n
                                  ELSE GREATEST(v_n - v_sum_cur, 0) END,
    'dispensed_this_fill',   CASE WHEN v_fill_next > v_cur_fill THEN 0 ELSE v_sum_cur END,
    'dispensed_total',       v_total,
    'dispense_count',        v_count,
    'refills_remaining',     GREATEST(v_max_fills - GREATEST(v_cur_fill, 1), 0),
    'dispenses',             v_rows
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_dispense_draft(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_dispense_draft(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.api_get_dispense_draft(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_dispense_draft(uuid) TO authenticated;

