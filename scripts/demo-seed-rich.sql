-- ════════════════════════════════════════════════════════════════════════════
-- WUMI HEALTH — Rich 14-Day Hospital Demo Seeder (LOCAL DEMO ONLY)
-- ════════════════════════════════════════════════════════════════════════════
-- Populates 14 days of realistic Pakistani clinical, billing/rails, lab,
-- pharmacy, governance, and platform-onboarding data for Wumi Dev Clinic
-- (00000000-0000-0000-0000-0000000000c1).
--
-- Rules:
--   • Strictly idempotent (deterministic UUIDs in de000000-0000-4000-8000-...
--     namespace + ON CONFLICT DO NOTHING). Safe to re-run multiple times.
--   • Never modifies supabase/seed.sql or any migration; pgTAP tests stay
--     100% green on a plain `scripts/demo-reset.sh`.
--   • Anchored to Asia/Karachi facility wall-clock date so all 14 days
--     (v_today - 13 .. v_today) align with api_get_facility_dashboard_metrics.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

-- Serialize full rich-seed runs, including stock movement posting.
DO $$ BEGIN PERFORM pg_advisory_xact_lock(256, 11); END $$;

DO $$
DECLARE
  -- Seeded facility & user UUIDs (from supabase/seed.sql)
  v_clinic_id     CONSTANT uuid := '00000000-0000-0000-0000-0000000000c1'; -- Wumi Dev Clinic
  v_lab_id        CONSTANT uuid := '00000000-0000-0000-0000-0000000000fa'; -- Wumi Dev Diagnostic Lab
  v_pharmacy_id   CONSTANT uuid := '00000000-0000-0000-0000-0000000000fb'; -- Wumi Dev Pharmacy

  v_patient_uid   CONSTANT uuid := 'd0000000-0000-0000-0000-000000000001'; -- patient@wumihealth.dev
  v_doctor_uid    CONSTANT uuid := 'd0000000-0000-0000-0000-000000000002'; -- doctor@wumihealth.dev
  v_nurse_uid     CONSTANT uuid := 'd0000000-0000-0000-0000-000000000003'; -- nurse@wumihealth.dev
  v_lab_tech_uid  CONSTANT uuid := 'd0000000-0000-0000-0000-000000000004'; -- lab.tech@wumihealth.dev
  v_pharm_uid     CONSTANT uuid := 'd0000000-0000-0000-0000-000000000006'; -- pharmacist@wumihealth.dev
  v_admin_uid     CONSTANT uuid := 'd0000000-0000-0000-0000-000000000007'; -- clinic.admin@wumihealth.dev

  v_primary_pat   CONSTANT uuid := 'e0000000-0000-0000-0000-0000000000d1'; -- Dev Patient

  -- Seeded billing service_catalog IDs (from supabase/seed.sql)
  v_svc_consult   CONSTANT uuid := 'c1000000-0000-0000-0000-000000000001'; -- Outpatient consultation (1500)
  v_svc_cbc       CONSTANT uuid := 'c1000000-0000-0000-0000-000000000002'; -- Complete blood count (800)
  v_svc_hba1c     CONSTANT uuid := 'c1000000-0000-0000-0000-000000000003'; -- HbA1c (1200)
  v_svc_metf      CONSTANT uuid := 'c1000000-0000-0000-0000-000000000004'; -- Metformin 500mg (350)
  v_svc_ecg       CONSTANT uuid := 'c1000000-0000-0000-0000-000000000005'; -- Electrocardiogram (1000)

  v_tz            CONSTANT text := 'Asia/Karachi';
  v_today         date;
  v_doc_prac_id   uuid;

  -- Patient pool (primary Dev Patient + 8 realistic Pakistani demo patients)
  v_patients      uuid[] := ARRAY[
    'e0000000-0000-0000-0000-0000000000d1'::uuid,
    'de000000-0000-4000-8000-000000000101'::uuid,
    'de000000-0000-4000-8000-000000000102'::uuid,
    'de000000-0000-4000-8000-000000000103'::uuid,
    'de000000-0000-4000-8000-000000000104'::uuid,
    'de000000-0000-4000-8000-000000000105'::uuid,
    'de000000-0000-4000-8000-000000000106'::uuid,
    'de000000-0000-4000-8000-000000000107'::uuid,
    'de000000-0000-4000-8000-000000000108'::uuid
  ];

  -- 14-day organic appointment & encounter counts (index 1 = today-13 .. index 14 = today)
  v_day_appts     int[] := ARRAY[2, 3, 2, 4, 3, 1, 4, 3, 5, 3, 2, 4, 2, 4];
  v_day_encs      int[] := ARRAY[2, 3, 2, 4, 3, 1, 3, 3, 4, 3, 2, 3, 2, 2];
  -- Slot start times in PKT chosen to avoid all seed.sql slots (09:00,10:00,11:00,12:00,17:30,23:00)
  v_slot_times    time[] := ARRAY[
    time '13:00', time '14:00', time '15:00', time '16:00', time '18:30'
  ];

  -- ICD-10 diagnosis pool (all verified in public.codes)
  v_dx_codes      text[] := ARRAY[
    'I10', 'E11.9', 'J06.9', 'A09', 'J45.909',
    'N39.0', 'R50.9', 'A01.0', 'J20.9', 'B54'
  ];
  v_dx_displays   text[] := ARRAY[
    'Essential (primary) hypertension',
    'Type 2 diabetes mellitus without complications',
    'Acute upper respiratory infection, unspecified',
    'Infectious gastroenteritis and colitis, unspecified',
    'Unspecified asthma, uncomplicated',
    'Urinary tract infection, site not specified',
    'Fever, unspecified',
    'Typhoid fever',
    'Acute bronchitis, unspecified',
    'Unspecified malaria'
  ];

  -- Lab LOINC pool (all verified in public.codes)
  v_lab_codes     text[] := ARRAY['58410-2', '4548-4', '24331-1', '24323-8', '3016-3', '1558-6'];
  v_lab_displays  text[] := ARRAY[
    'CBC panel - Blood by Automated count',
    'Hemoglobin A1c/Hemoglobin.total in Blood',
    'Lipid 1996 panel - Serum or Plasma',
    'Comprehensive metabolic 2000 panel - Serum or Plasma',
    'Thyrotropin [Units/volume] in Serum or Plasma',
    'Fasting glucose [Mass/volume] in Serum or Plasma'
  ];
  v_lab_results   text[] := ARRAY[
    'Hb 13.8 g/dL, WBC 7.1 x10^9/L, Platelets 245 x10^9/L — within normal limits.',
    'HbA1c 6.7% — improved glycaemic control on oral therapy; repeat in 3 months.',
    'Total cholesterol 186 mg/dL, LDL 108 mg/dL, HDL 48 mg/dL, TG 142 mg/dL — borderline.',
    'Creatinine 0.9 mg/dL, eGFR >90, ALT 28 U/L, Electrolytes normal — renal and hepatic function intact.',
    'TSH 2.4 mIU/L — euthyroid state maintained.',
    'Fasting blood glucose 104 mg/dL — near target; continue dietary adherence.'
  ];

  -- Formulary pool (all verified in public.codes under urn:wumi:formulary)
  v_rx_codes      text[] := ARRAY[
    'METF-500', 'AMLO-5', 'LOSA-50', 'OMEP-20', 'AZITH-500',
    'COAMOX-625', 'PARA-650', 'GLIM-2', 'ASP-75', 'CIPRO-500'
  ];
  v_rx_displays   text[] := ARRAY[
    'Metformin 500mg tablet',
    'Amlodipine 5mg tablet',
    'Losartan 50mg tablet',
    'Omeprazole 20mg capsule',
    'Azithromycin 500mg tablet',
    'Amoxicillin/clavulanate 625mg tablet',
    'Paracetamol 650mg tablet',
    'Glimepiride 2mg tablet',
    'Aspirin 75mg tablet',
    'Ciprofloxacin 500mg tablet'
  ];
  v_rx_dosages    text[] := ARRAY[
    'Take 1 tablet twice daily with meals for 30 days.',
    'Take 1 tablet once daily in the morning for 30 days.',
    'Take 1 tablet once daily at bedtime for 30 days.',
    'Take 1 capsule once daily 30 minutes before breakfast for 14 days.',
    'Take 1 tablet once daily for 5 days.',
    'Take 1 tablet every 12 hours after food for 7 days.',
    'Take 1 tablet every 8 hours as needed for fever or pain (max 3g/day).',
    'Take 1 tablet once daily before breakfast for 30 days.',
    'Take 1 tablet once daily after lunch for 30 days.',
    'Take 1 tablet twice daily for 7 days with plenty of water.'
  ];

  -- 14 paid invoice amounts totaling exactly PKR 145,000.00 (2.5% rail take = PKR 3,625.00)
  v_paid_amounts  numeric[] := ARRAY[
    9500, 11000, 8500, 12500, 10000, 7500, 11500,
    9000, 13000, 10500, 9500, 12000, 10000, 10500
  ];
  v_pay_methods   text[] := ARRAY['bank_transfer', 'card', 'wallet', 'cash'];

  -- 3 open/issued invoice amounts (PKR 20,000.00 outstanding)
  v_open_amounts  numeric[] := ARRAY[6500, 8000, 5500];
  v_open_offsets  int[]     := ARRAY[2, 1, 0];

  -- Loop cursors & temporaries
  i               int;
  j               int;
  v_day_offset    int;
  v_appt_seq      int := 0;
  v_enc_seq       int := 0;
  v_pat_id        uuid;
  v_appt_id       uuid;
  v_enc_id        uuid;
  v_inv_id        uuid;
  v_pay_id        uuid;
  v_sr_id         uuid;
  v_mr_id         uuid;
  v_start_ts      timestamptz;
  v_end_ts        timestamptz;
  v_appt_status   text;
  v_dx_idx        int;
  v_lab_idx       int;
  v_rx_idx        int;
  v_amt           numeric(12,2);
  v_fee           numeric(12,2);
  v_rem           numeric(12,2);
  v_enc_ids       uuid[] := ARRAY[]::uuid[];
  v_primary_encs  uuid[] := ARRAY[]::uuid[];
BEGIN
  v_today := (now() AT TIME ZONE v_tz)::date;

  SELECT id INTO v_doc_prac_id
  FROM public.practitioners
  WHERE user_id = v_doctor_uid
  LIMIT 1;

  IF v_doc_prac_id IS NULL THEN
    RAISE EXCEPTION 'Dev Doctor practitioner row not found; run scripts/demo-reset.sh first.';
  END IF;

  -- ── 1. Demo Pakistani Patients (8 additional patients + CNICs) ────────────
  INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
  VALUES
    ('de000000-0000-4000-8000-000000000101', NULL, authz.issue_app_id(), 'Ayesha',  'Siddiqui', 'female', '1986-03-14'),
    ('de000000-0000-4000-8000-000000000102', NULL, authz.issue_app_id(), 'Bilal',   'Mahmood',  'male',   '1979-11-02'),
    ('de000000-0000-4000-8000-000000000103', NULL, authz.issue_app_id(), 'Fatima',  'Tariq',    'female', '1993-07-21'),
    ('de000000-0000-4000-8000-000000000104', NULL, authz.issue_app_id(), 'Usman',   'Qureshi',  'male',   '1982-09-09'),
    ('de000000-0000-4000-8000-000000000105', NULL, authz.issue_app_id(), 'Zainab',  'Hussain',  'female', '1991-01-28'),
    ('de000000-0000-4000-8000-000000000106', NULL, authz.issue_app_id(), 'Hamza',   'Farooq',   'male',   '1975-06-17'),
    ('de000000-0000-4000-8000-000000000107', NULL, authz.issue_app_id(), 'Sana',    'Mir',      'female', '1989-12-05'),
    ('de000000-0000-4000-8000-000000000108', NULL, authz.issue_app_id(), 'Imran',   'Butt',     'male',   '1968-04-30')
  ON CONFLICT (id) DO NOTHING;

  FOR i IN 1..8 LOOP
    v_pat_id := v_patients[i + 1];
    INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
    SELECT
      v_pat_id,
      'cnic',
      'urn:pk:nadra:cnic',
      authz.encrypt_phi('352021000010' || i::text),
      authz.cnic_blind_index('352021000010' || i::text)
    WHERE NOT EXISTS (
      SELECT 1 FROM public.patient_identifiers
      WHERE patient_id = v_pat_id AND type = 'cnic'
    );
  END LOOP;

  -- ── 2. 14 Days of Appointments (42 total) & Signed Encounters (37 total) ──
  FOR i IN 1..14 LOOP
    v_day_offset := 14 - i; -- 13 down to 0

    FOR j IN 1..v_day_appts[i] LOOP
      v_appt_seq := v_appt_seq + 1;
      v_appt_id  := ('de000000-0000-4000-8000-0000000002' || lpad(v_appt_seq::text, 2, '0'))::uuid;

      -- Ensure primary Dev Patient appears on days -12, -9, -6, -3, 0 for vitals linkage
      IF j = 1 AND v_day_offset IN (12, 9, 6, 3, 0) THEN
        v_pat_id := v_primary_pat;
      ELSE
        v_pat_id := v_patients[1 + ((v_appt_seq) % array_length(v_patients, 1))];
      END IF;

      v_start_ts := ((v_today - v_day_offset)::timestamp + v_slot_times[j]) AT TIME ZONE v_tz;
      v_end_ts   := v_start_ts + interval '30 minutes';

      IF v_day_offset = 0 AND j = 4 THEN
        v_appt_status := 'booked';
      ELSIF v_day_offset = 0 AND j = 3 THEN
        v_appt_status := 'arrived';
      ELSIF j <= v_day_encs[i] THEN
        v_appt_status := 'fulfilled';
      ELSE
        v_appt_status := 'arrived';
      END IF;

      INSERT INTO public.appointments (
        id, patient_id, organization_id, practitioner_id, status,
        start_time, end_time, description, timezone, booked_by_uid,
        is_overbook, created_at, updated_at
      )
      VALUES (
        v_appt_id, v_pat_id, v_clinic_id, v_doc_prac_id, v_appt_status,
        v_start_ts, v_end_ts,
        CASE (v_appt_seq % 4)
          WHEN 0 THEN 'OPD follow-up consultation'
          WHEN 1 THEN 'Hypertension & diabetes review'
          WHEN 2 THEN 'General medicine OPD visit'
          ELSE 'Lab results & medication review'
        END,
        v_tz, v_admin_uid, false, v_start_ts - interval '2 hours', v_start_ts
      )
      ON CONFLICT DO NOTHING;

      -- Create a signed/finished encounter for the first v_day_encs[i] slots
      IF j <= v_day_encs[i] THEN
        v_enc_seq := v_enc_seq + 1;
        v_enc_id  := ('de000000-0000-4000-8000-0000000003' || lpad(v_enc_seq::text, 2, '0'))::uuid;
        v_dx_idx  := 1 + ((v_enc_seq - 1) % array_length(v_dx_codes, 1));

        PERFORM set_config('wumi.appointment_stamp', v_appt_id::text, true);

        INSERT INTO public.encounters (
          id, patient_id, organization_id, practitioner_id, appointment_id,
          status, class_code, class_display, period_start, period_end,
          diagnosis_system, diagnosis_code, diagnosis_display,
          note_cipher, reason_narrative_cipher, assessment_cipher,
          recorded_by, created_at, updated_at
        )
        VALUES (
          v_enc_id, v_pat_id, v_clinic_id, v_doc_prac_id, v_appt_id,
          'finished', 'AMB', 'Ambulatory', v_start_ts, v_end_ts,
          'http://hl7.org/fhir/sid/icd-10', v_dx_codes[v_dx_idx], v_dx_displays[v_dx_idx],
          authz.encrypt_phi('Patient examined in OPD. Vitals reviewed and stable. Counseling provided on adherence and red-flag symptoms.'),
          authz.encrypt_phi('Scheduled outpatient clinic visit for ' || lower(v_dx_displays[v_dx_idx]) || '.'),
          authz.encrypt_phi('Primary assessment: ' || v_dx_displays[v_dx_idx] || '. Plan signed and shared with patient.'),
          v_doctor_uid, v_start_ts, v_end_ts
        )
        ON CONFLICT (id) DO NOTHING;

        v_enc_ids := array_append(v_enc_ids, v_enc_id);
        IF v_pat_id = v_primary_pat AND v_day_offset IN (12, 9, 6, 3, 0) THEN
          v_primary_encs := array_append(v_primary_encs, v_enc_id);
        END IF;
      END IF;
    END LOOP;
  END LOOP;

  -- Clear appointment stamp
  PERFORM set_config('wumi.appointment_stamp', '', true);

  -- ── 3. Multi-Point Vitals on Primary Seeded Patient (5 timestamps x 6 vitals) ─
  -- Renders crisp sparkline trends on /patients/e0000000-0000-0000-0000-0000000000d1
  DECLARE
    v_vital_offsets int[]     := ARRAY[12, 9, 6, 3, 0];
    v_sys_bp        numeric[] := ARRAY[144, 138, 134, 129, 124];
    v_dia_bp        numeric[] := ARRAY[92,  88,  85,  82,  79];
    v_hr            numeric[] := ARRAY[86,  82,  79,  76,  72];
    v_spo2          numeric[] := ARRAY[96,  97,  97,  98,  99];
    v_temp          numeric[] := ARRAY[37.6, 37.3, 37.0, 36.8, 36.7];
    v_weight        numeric[] := ARRAY[81.5, 81.2, 80.8, 80.5, 80.2];
    v_obs_ts        timestamptz;
    v_obs_enc       uuid;
    v_obs_base      int;
  BEGIN
    FOR i IN 1..5 LOOP
      v_obs_ts   := ((v_today - v_vital_offsets[i])::timestamp + time '13:10') AT TIME ZONE v_tz;
      v_obs_enc  := v_primary_encs[i];
      v_obs_base := (i - 1) * 6;

      INSERT INTO public.observations (
        id, patient_id, organization_id, encounter_id, performer_id,
        status, code_system, code_code, code_display,
        value_type, value_quantity, value_unit, effective_time, created_at
      )
      VALUES
        (('de000000-0000-4000-8000-0000000004' || lpad((v_obs_base + 1)::text, 2, '0'))::uuid,
         v_primary_pat, v_clinic_id, v_obs_enc, v_doc_prac_id,
         'final', 'http://loinc.org', '8480-6', 'Systolic blood pressure',
         'quantity', v_sys_bp[i], 'mmHg', v_obs_ts, v_obs_ts),
        (('de000000-0000-4000-8000-0000000004' || lpad((v_obs_base + 2)::text, 2, '0'))::uuid,
         v_primary_pat, v_clinic_id, v_obs_enc, v_doc_prac_id,
         'final', 'http://loinc.org', '8462-4', 'Diastolic blood pressure',
         'quantity', v_dia_bp[i], 'mmHg', v_obs_ts, v_obs_ts),
        (('de000000-0000-4000-8000-0000000004' || lpad((v_obs_base + 3)::text, 2, '0'))::uuid,
         v_primary_pat, v_clinic_id, v_obs_enc, v_doc_prac_id,
         'final', 'http://loinc.org', '8867-4', 'Heart rate',
         'quantity', v_hr[i], 'beats/min', v_obs_ts, v_obs_ts),
        (('de000000-0000-4000-8000-0000000004' || lpad((v_obs_base + 4)::text, 2, '0'))::uuid,
         v_primary_pat, v_clinic_id, v_obs_enc, v_doc_prac_id,
         'final', 'http://loinc.org', '59408-5', 'Oxygen saturation in Arterial blood by Pulse oximetry',
         'quantity', v_spo2[i], '%', v_obs_ts, v_obs_ts),
        (('de000000-0000-4000-8000-0000000004' || lpad((v_obs_base + 5)::text, 2, '0'))::uuid,
         v_primary_pat, v_clinic_id, v_obs_enc, v_doc_prac_id,
         'final', 'http://loinc.org', '8310-5', 'Body temperature',
         'quantity', v_temp[i], '°C', v_obs_ts, v_obs_ts),
        (('de000000-0000-4000-8000-0000000004' || lpad((v_obs_base + 6)::text, 2, '0'))::uuid,
         v_primary_pat, v_clinic_id, v_obs_enc, v_doc_prac_id,
         'final', 'http://loinc.org', '29463-7', 'Body weight',
         'quantity', v_weight[i], 'kg', v_obs_ts, v_obs_ts)
      ON CONFLICT (id) DO NOTHING;
    END LOOP;
  END;

  -- ── 4. Billing & Wumi Rails: 14 Paid Invoices (PKR 145,000) + 3 Open ──────
  -- 2.5% Wumi Rails take on PKR 145,000 = PKR 3,625.00 accrued.
  FOR i IN 1..14 LOOP
    v_day_offset := 14 - i; -- 13 down to 0
    v_start_ts   := ((v_today - v_day_offset)::timestamp + time '15:45') AT TIME ZONE v_tz;
    v_inv_id     := ('de000000-0000-4000-8000-0000000005' || lpad(i::text, 2, '0'))::uuid;
    v_pay_id     := ('de000000-0000-4000-8000-0000000006' || lpad(i::text, 2, '0'))::uuid;
    v_pat_id     := v_patients[1 + ((i - 1) % array_length(v_patients, 1))];
    v_enc_id     := v_enc_ids[1 + ((i - 1) % array_length(v_enc_ids, 1))];
    v_amt        := v_paid_amounts[i];
    v_fee        := round(v_amt * 0.025, 2);
    v_rem        := v_amt - 3500.00; -- remainder after Consultation(1500) + HbA1c(1200) + CBC(800)

    INSERT INTO public.invoices (
      id, organization_id, patient_id, encounter_id, number, status,
      currency, subtotal, total, amount_paid, issued_at, created_by, created_at, updated_at
    )
    VALUES (
      v_inv_id, v_clinic_id, v_pat_id, v_enc_id,
      'INV-DEMO-2026-' || lpad(i::text, 3, '0'),
      'paid', 'PKR', v_amt, v_amt, v_amt,
      v_start_ts, v_admin_uid, v_start_ts, v_start_ts + interval '10 minutes'
    )
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.invoice_lines (id, invoice_id, service_id, description, quantity, unit_price, amount, created_at)
    VALUES
      (('de000000-0000-4000-8000-0000000015' || lpad((i * 3 - 2)::text, 2, '0'))::uuid,
       v_inv_id, v_svc_consult, 'Outpatient consultation', 1, 1500.00, 1500.00, v_start_ts),
      (('de000000-0000-4000-8000-0000000015' || lpad((i * 3 - 1)::text, 2, '0'))::uuid,
       v_inv_id, v_svc_hba1c, 'HbA1c + CBC diagnostic workup', 1, 2000.00, 2000.00, v_start_ts),
      (('de000000-0000-4000-8000-0000000015' || lpad((i * 3)::text, 2, '0'))::uuid,
       v_inv_id, v_svc_ecg, 'Comprehensive OPD & diagnostic care package', 1, v_rem, v_rem, v_start_ts)
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.payments (
      id, invoice_id, organization_id, amount, method, reference,
      received_by, received_at, idempotency_key
    )
    VALUES (
      v_pay_id, v_inv_id, v_clinic_id, v_amt,
      v_pay_methods[1 + ((i - 1) % array_length(v_pay_methods, 1))],
      'RAAST-PK-' || lpad((202600 + i)::text, 6, '0'),
      v_admin_uid, v_start_ts + interval '10 minutes',
      'demo-pay-idemp-' || lpad(i::text, 3, '0')
    )
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.rails_entries (
      id, organization_id, payment_id, invoice_id, kind, source,
      base_amount, rate, fee_amount, currency, status, accrued_at
    )
    VALUES (
      ('de000000-0000-4000-8000-0000000007' || lpad(i::text, 2, '0'))::uuid,
      v_clinic_id, v_pay_id, v_inv_id,
      'rail_fee', 'payment', v_amt, 0.02500, v_fee,
      'PKR', 'accrued', v_start_ts + interval '10 minutes'
    )
    ON CONFLICT (id) DO NOTHING;
  END LOOP;

  -- 3 Issued / Open PKR Invoices (PKR 20,000.00 outstanding)
  FOR i IN 1..3 LOOP
    v_start_ts := ((v_today - v_open_offsets[i])::timestamp + time '16:40') AT TIME ZONE v_tz;
    v_inv_id   := ('de000000-0000-4000-8000-0000000005' || lpad((14 + i)::text, 2, '0'))::uuid;
    v_pat_id   := v_patients[1 + ((i + 3) % array_length(v_patients, 1))];
    v_amt      := v_open_amounts[i];

    INSERT INTO public.invoices (
      id, organization_id, patient_id, number, status,
      currency, subtotal, total, amount_paid, issued_at, created_by, created_at, updated_at
    )
    VALUES (
      v_inv_id, v_clinic_id, v_pat_id,
      'INV-DEMO-2026-' || lpad((14 + i)::text, 3, '0'),
      'issued', 'PKR', v_amt, v_amt, 0.00,
      v_start_ts, v_admin_uid, v_start_ts, v_start_ts
    )
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.invoice_lines (id, invoice_id, service_id, description, quantity, unit_price, amount, created_at)
    VALUES
      (('de000000-0000-4000-8000-0000000015' || lpad((42 + i * 2 - 1)::text, 2, '0'))::uuid,
       v_inv_id, v_svc_consult, 'Outpatient consultation', 1, 1500.00, 1500.00, v_start_ts),
      (('de000000-0000-4000-8000-0000000015' || lpad((42 + i * 2)::text, 2, '0'))::uuid,
       v_inv_id, v_svc_cbc, 'Specialist diagnostic panel', 1, v_amt - 1500.00, v_amt - 1500.00, v_start_ts)
    ON CONFLICT (id) DO NOTHING;
  END LOOP;

  -- ── 5. Lab Orders: 24 Completed/Released + 2 Active Pending (~80% gauge) ──
  -- Note: seed.sql already seeds 4 active lab orders in the 14-day window,
  -- so 24 completed + 2 active yields 24/30 = 80% released on the dashboard.
  FOR i IN 1..24 LOOP
    v_day_offset := (i - 1) % 14;
    v_start_ts   := ((v_today - v_day_offset)::timestamp + time '14:20') AT TIME ZONE v_tz;
    v_sr_id      := ('de000000-0000-4000-8000-0000000008' || lpad(i::text, 2, '0'))::uuid;
    v_pat_id     := v_patients[1 + ((i - 1) % array_length(v_patients, 1))];
    v_enc_id     := v_enc_ids[1 + ((i - 1) % array_length(v_enc_ids, 1))];
    v_lab_idx    := 1 + ((i - 1) % array_length(v_lab_codes, 1));

    INSERT INTO public.service_requests (
      id, patient_id, organization_id, requester_id, encounter_id,
      status, intent, code_system, code_code, code_display,
      note_cipher, authored_on, priority, fulfillment_actor,
      accepted_by, accepted_by_org, accepted_at, visibility_scope,
      created_at, updated_at
    )
    VALUES (
      v_sr_id, v_pat_id, v_clinic_id, v_doc_prac_id, v_enc_id,
      'completed', 'order', 'http://loinc.org', v_lab_codes[v_lab_idx], v_lab_displays[v_lab_idx],
      authz.encrypt_phi('Routine OPD diagnostic workup ordered by Wumi Dev Clinic.'),
      v_start_ts, CASE WHEN i % 5 = 0 THEN 'urgent' ELSE 'routine' END, 'lab',
      v_lab_tech_uid, v_lab_id, v_start_ts + interval '90 minutes', 'global',
      v_start_ts, v_start_ts + interval '4 hours'
    )
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.diagnostic_reports (
      id, patient_id, organization_id, service_request_id, status,
      code_system, code_code, code_display, conclusion_cipher,
      effective_time, issued_at, collected_at, specimen_type,
      created_at, updated_at
    )
    VALUES (
      ('de000000-0000-4000-8000-0000000018' || lpad(i::text, 2, '0'))::uuid,
      v_pat_id, v_lab_id, v_sr_id, 'final',
      'http://loinc.org', v_lab_codes[v_lab_idx], v_lab_displays[v_lab_idx],
      authz.encrypt_phi(v_lab_results[v_lab_idx]),
      v_start_ts + interval '3 hours', v_start_ts + interval '4 hours',
      v_start_ts + interval '2 hours', 'venous_blood',
      v_start_ts + interval '3 hours', v_start_ts + interval '4 hours'
    )
    ON CONFLICT (id) DO NOTHING;
  END LOOP;

  -- 2 Active Pending Lab Orders
  FOR i IN 1..2 LOOP
    v_start_ts := ((v_today)::timestamp + time '16:15' + (i * interval '15 minutes')) AT TIME ZONE v_tz;
    v_sr_id    := ('de000000-0000-4000-8000-0000000008' || lpad((24 + i)::text, 2, '0'))::uuid;
    v_pat_id   := v_patients[i + 1];
    v_lab_idx  := i;

    INSERT INTO public.service_requests (
      id, patient_id, organization_id, requester_id,
      status, intent, code_system, code_code, code_display,
      note_cipher, authored_on, priority, fulfillment_actor,
      visibility_scope, created_at, updated_at
    )
    VALUES (
      v_sr_id, v_pat_id, v_clinic_id, v_doc_prac_id,
      'active', 'order', 'http://loinc.org', v_lab_codes[v_lab_idx], v_lab_displays[v_lab_idx],
      authz.encrypt_phi('Awaiting specimen collection at Wumi Dev Diagnostic Lab.'),
      v_start_ts, 'routine', 'lab', 'global', v_start_ts, v_start_ts
    )
    ON CONFLICT (id) DO NOTHING;
  END LOOP;

  -- ── 6. Prescriptions: 42 Completed/Dispensed + 3 Active (~78% gauge) ──────
  -- Note: seed.sql already seeds 9 active Rx in the 14-day window,
  -- so 42 dispensed + 3 active yields 42/54 = 77.8% dispensed on the dashboard.
  FOR i IN 1..42 LOOP
    v_day_offset := (i - 1) % 14;
    v_start_ts   := ((v_today - v_day_offset)::timestamp + time '15:10' + ((i % 3) * interval '10 minutes')) AT TIME ZONE v_tz;
    v_mr_id      := ('de000000-0000-4000-8000-000000000a' || lpad(i::text, 2, '0'))::uuid;
    v_pat_id     := v_patients[1 + ((i - 1) % array_length(v_patients, 1))];
    v_enc_id     := v_enc_ids[1 + ((i - 1) % array_length(v_enc_ids, 1))];
    v_rx_idx     := 1 + ((i - 1) % array_length(v_rx_codes, 1));

    INSERT INTO public.medication_requests (
      id, patient_id, organization_id, encounter_id, prescriber_id,
      status, intent, medication_code_system, medication_code_code, medication_code_display,
      note_cipher, dosage_instruction_narrative_cipher, authored_on,
      dose_quantity, dose_unit, route, frequency, duration_days, dispense_quantity, dispense_unit,
      accepted_by, accepted_by_org, accepted_at, visibility_scope,
      created_at, updated_at
    )
    VALUES (
      v_mr_id, v_pat_id, v_clinic_id, v_enc_id, v_doc_prac_id,
      'completed', 'order', 'urn:wumi:formulary', v_rx_codes[v_rx_idx], v_rx_displays[v_rx_idx],
      authz.encrypt_phi('Dispensed via Wumi Dev Pharmacy.'),
      authz.encrypt_phi(v_rx_dosages[v_rx_idx]),
      v_start_ts,
      1, 'tablet', 'oral', 'daily', 30, 30, 'tablet',
      v_pharm_uid, v_pharmacy_id, v_start_ts + interval '45 minutes', 'global',
      v_start_ts, v_start_ts + interval '1 hour'
    )
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.medication_dispenses (
      id, patient_id, organization_id, medication_request_id, status,
      quantity_value, quantity_unit, handed_over_at,
      dispensed_code_system, dispensed_code_code, dispensed_code_display,
      fill_number, idempotency_key, created_at, updated_at
    )
    VALUES (
      ('de000000-0000-4000-8000-000000001a' || lpad(i::text, 2, '0'))::uuid,
      v_pat_id, v_pharmacy_id, v_mr_id, 'completed',
      30, 'tablet', v_start_ts + interval '1 hour',
      'urn:wumi:formulary', v_rx_codes[v_rx_idx], v_rx_displays[v_rx_idx],
      1, 'demo-disp-idemp-' || lpad(i::text, 3, '0'),
      v_start_ts + interval '1 hour', v_start_ts + interval '1 hour'
    )
    ON CONFLICT (id) DO NOTHING;
  END LOOP;

  -- 3 Active Prescriptions
  FOR i IN 1..3 LOOP
    v_start_ts := ((v_today)::timestamp + time '17:00' + (i * interval '10 minutes')) AT TIME ZONE v_tz;
    v_mr_id    := ('de000000-0000-4000-8000-000000000a' || lpad((42 + i)::text, 2, '0'))::uuid;
    v_pat_id   := v_patients[i + 2];
    v_rx_idx   := i;

    INSERT INTO public.medication_requests (
      id, patient_id, organization_id, prescriber_id,
      status, intent, medication_code_system, medication_code_code, medication_code_display,
      note_cipher, dosage_instruction_narrative_cipher, authored_on,
      dose_quantity, dose_unit, route, frequency, duration_days, dispense_quantity, dispense_unit,
      visibility_scope, created_at, updated_at
    )
    VALUES (
      v_mr_id, v_pat_id, v_clinic_id, v_doc_prac_id,
      'active', 'order', 'urn:wumi:formulary', v_rx_codes[v_rx_idx], v_rx_displays[v_rx_idx],
      authz.encrypt_phi('Ready for pharmacy pickup.'),
      authz.encrypt_phi(v_rx_dosages[v_rx_idx]),
      v_start_ts,
      1, 'tablet', 'oral', 'daily', 30, 30, 'tablet',
      'global', v_start_ts, v_start_ts
    )
    ON CONFLICT (id) DO NOTHING;
  END LOOP;

  -- ── 7. Governance: 9 Active Consents + 18 Audited Chart Reads ─────────────
  FOR i IN 1..array_length(v_patients, 1) LOOP
    v_pat_id := v_patients[i];
    INSERT INTO public.consents (
      id, patient_id, grantee_type, grantee_facility_id, scope, category,
      status, expires_at, granted_by, purpose, created_at
    )
    VALUES (
      ('de000000-0000-4000-8000-000000000b' || lpad(i::text, 2, '0'))::uuid,
      v_pat_id, 'facility', v_clinic_id, 'whole', NULL,
      'active', now() + interval '180 days',
      CASE WHEN v_pat_id = v_primary_pat THEN v_patient_uid ELSE v_admin_uid END,
      'records.share',
      ((v_today - (14 - i))::timestamp + time '10:00') AT TIME ZONE v_tz
    )
    ON CONFLICT DO NOTHING;
  END LOOP;

  FOR i IN 1..18 LOOP
    v_day_offset := (i - 1) % 14;
    v_start_ts   := ((v_today - v_day_offset)::timestamp + time '14:05' + ((i % 3) * interval '12 minutes')) AT TIME ZONE v_tz;
    v_pat_id     := v_patients[1 + ((i - 1) % array_length(v_patients, 1))];

    INSERT INTO authz.audit_log (
      id, ts, actor_uid, actor_role, table_name, row_pk, action, new_data
    )
    VALUES (
      ('de000000-0000-4000-8000-000000000c' || lpad(i::text, 2, '0'))::uuid,
      v_start_ts,
      CASE WHEN i % 3 = 0 THEN v_nurse_uid ELSE v_doctor_uid END,
      CASE WHEN i % 3 = 0 THEN 'nurse' ELSE 'doctor' END,
      CASE (i % 3) WHEN 0 THEN 'patients' WHEN 1 THEN 'encounters' ELSE 'diagnostic_reports' END,
      v_pat_id,
      'READ',
      jsonb_build_object(
        'organization_id', v_clinic_id::text,
        'patient_id', v_pat_id::text,
        'purpose', 'clinical_care'
      )
    )
    ON CONFLICT (id) DO NOTHING;
  END LOOP;

  -- ── 8. Platform Onboarding: 1 Pending Organization Application ──────────────
  INSERT INTO public.organizations (
    id, name, legal_registration_no, country_code, city,
    verification_status, verification_docs, submitted_by, created_at, updated_at
  )
  VALUES (
    'de000000-0000-4000-8000-000000000901',
    'Smile Center Dental Clinic',
    'PHC-LHR-2026-08421',
    'PK',
    'Lahore',
    'pending',
    jsonb_build_array(
      jsonb_build_object('type', 'phc_license', 'filename', 'phc-registration-2026.pdf', 'uploaded_at', to_char(now() - interval '2 days', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
      jsonb_build_object('type', 'ntn_certificate', 'filename', 'fbr-ntn-smile-center.pdf', 'uploaded_at', to_char(now() - interval '2 days', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
    ),
    v_admin_uid,
    now() - interval '2 days',
    now() - interval '2 days'
  )
  ON CONFLICT (id) DO NOTHING;

  -- ── 9. Emergency Break-Glass Events (1 reviewed + 1 pending review) ───────
  INSERT INTO public.break_glass_grants (
    id, patient_id, actor_user_id, facility_id, reason, reason_code, started_at, expires_at
  )
  VALUES
    ('de000000-0000-4000-8000-000000001001',
     v_patients[2], v_doctor_uid, v_clinic_id,
     'Acute chest tightness in ER triage; patient unable to recall allergy history.',
     'emergency_treatment',
     now() - interval '3 days', now() - interval '3 days' + interval '1 hour'),
    ('de000000-0000-4000-8000-000000001002',
     v_primary_pat, v_doctor_uid, v_clinic_id,
     'Urgent handover review for abnormal outpatient electrolytes prior to clinic callback.',
     'care_continuity',
     now() - interval '2 hours', now() - interval '1 hour')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.break_glass_reviews (
    id, grant_id, facility_id, reviewer_user_id, outcome, note_cipher, reviewed_at
  )
  VALUES (
    'de000000-0000-4000-8000-000000001011',
    'de000000-0000-4000-8000-000000001001',
    v_clinic_id,
    v_admin_uid,
    'justified',
    authz.encrypt_phi('Verified against ER intake log; acute presentation justified emergency chart access.'),
    now() - interval '2 days'
  )
  ON CONFLICT DO NOTHING;

  -- ── 10. Critical Lab Alert (HH Potassium 6.4 mmol/L; trigger raises alert) ─
  DECLARE
    v_crit_ts  timestamptz := ((v_today)::timestamp + time '14:00') AT TIME ZONE v_tz;
    v_crit_sr  CONSTANT uuid := 'de000000-0000-4000-8000-000000000899';
    v_crit_dr  CONSTANT uuid := 'de000000-0000-4000-8000-000000001899';
    v_crit_obs CONSTANT uuid := 'de000000-0000-4000-8000-000000000499';
  BEGIN
    INSERT INTO public.service_requests (
      id, patient_id, organization_id, requester_id, encounter_id,
      status, intent, code_system, code_code, code_display,
      note_cipher, authored_on, priority, fulfillment_actor,
      accepted_by, accepted_by_org, accepted_at, visibility_scope,
      created_at, updated_at
    )
    VALUES (
      v_crit_sr, v_primary_pat, v_clinic_id, v_doc_prac_id, v_primary_encs[5],
      'completed', 'order', 'http://loinc.org', '24323-8',
      'Comprehensive metabolic 2000 panel - Serum or Plasma',
      authz.encrypt_phi('STAT serum electrolytes ordered for hyperkalaemia workup.'),
      v_crit_ts - interval '45 minutes', 'stat', 'lab',
      v_lab_tech_uid, v_lab_id, v_crit_ts - interval '35 minutes', 'global',
      v_crit_ts - interval '45 minutes', v_crit_ts
    )
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.diagnostic_reports (
      id, patient_id, organization_id, service_request_id, status,
      code_system, code_code, code_display, conclusion_cipher,
      effective_time, issued_at, collected_at, specimen_type,
      created_at, updated_at
    )
    VALUES (
      v_crit_dr, v_primary_pat, v_lab_id, v_crit_sr, 'final',
      'http://loinc.org', '24323-8',
      'Comprehensive metabolic 2000 panel - Serum or Plasma',
      authz.encrypt_phi('CRITICAL HIGH Potassium 6.4 mmol/L (ref 3.5-5.1). Immediate clinician review required.'),
      v_crit_ts - interval '10 minutes', v_crit_ts,
      v_crit_ts - interval '25 minutes', 'venous_blood',
      v_crit_ts - interval '10 minutes', v_crit_ts
    )
    ON CONFLICT (id) DO NOTHING;

    -- trg_observations_flag_critical automatically inserts the open lab_critical_alerts row.
    INSERT INTO public.observations (
      id, patient_id, organization_id, encounter_id, service_request_id, diagnostic_report_id,
      performer_id, status, code_system, code_code, code_display,
      value_type, value_quantity, value_unit,
      reference_range_low, reference_range_high, reference_range_unit,
      interpretation, interpretation_overridden, effective_time, created_at
    )
    VALUES (
      v_crit_obs, v_primary_pat, v_lab_id, v_primary_encs[5], v_crit_sr, v_crit_dr,
      v_doc_prac_id, 'final', 'http://loinc.org', '2823-3',
      'Potassium [Moles/volume] in Serum or Plasma',
      'quantity', 6.4, 'mmol/L',
      3.5, 5.1, 'mmol/L',
      'HH', false, v_crit_ts, v_crit_ts
    )
    ON CONFLICT (id) DO NOTHING;
  END;

  -- ── 11. Pharmacy Safety Hold (1 active hold on claimed demo prescription) ─
  DECLARE
    v_hold_rx       CONSTANT uuid := 'de000000-0000-4000-8000-000000000a45';
    v_hold_findings jsonb;
    v_hold_digest   text;
  BEGIN
    UPDATE public.medication_requests
       SET accepted_by     = v_pharm_uid,
           accepted_by_org = v_pharmacy_id,
           accepted_at     = COALESCE(accepted_at, created_at + interval '15 minutes')
     WHERE id = v_hold_rx
       AND accepted_by_org IS NULL;

    v_hold_findings := jsonb_build_array(
      jsonb_build_object(
        'finding_id', 'demo-ddi-losartan-potassium',
        'kind',       'ddi',
        'tier',       'contraindicated',
        'summary',    'Losartan 50mg with hyperkalaemia risk — pharmacist verification required'
      )
    );
    v_hold_digest := authz.safety_hold_digest(v_hold_findings);

    INSERT INTO public.medication_safety_holds (
      id, medication_request_id, patient_id, organization_id,
      status, findings, result_digest, placed_by, placed_at
    )
    VALUES (
      'de000000-0000-4000-8000-000000001051',
      v_hold_rx,
      v_patients[5],
      v_pharmacy_id,
      'active',
      v_hold_findings,
      v_hold_digest,
      v_pharm_uid,
      now() - interval '35 minutes'
    )
    ON CONFLICT DO NOTHING;
  END;

  -- ── 12. Settlement Batches (2 closed past days: 1 settled + 1 reconciled) ─
  DECLARE
    v_b_idx    int;
    v_b_date   date;
    v_b_start  timestamptz;
    v_b_end    timestamptz;
    v_b_id     uuid;
    v_b_item   uuid;
    v_b_pay    uuid;
    v_b_inv    uuid;
    v_b_rail   uuid;
    v_b_rec    jsonb;
    v_b_status text;
  BEGIN
    FOR v_b_idx IN 1..2 LOOP
      v_b_date   := v_today - (14 - v_b_idx); -- today - 13, today - 12 (closed days)
      v_b_start  := v_b_date::timestamp AT TIME ZONE v_tz;
      v_b_end    := (v_b_date + 1)::timestamp AT TIME ZONE v_tz;
      v_b_id     := ('de000000-0000-4000-8000-00000000110' || v_b_idx::text)::uuid;
      v_b_item   := ('de000000-0000-4000-8000-00000000120' || v_b_idx::text)::uuid;
      v_b_inv    := ('de000000-0000-4000-8000-00000000050' || v_b_idx::text)::uuid;
      v_b_pay    := ('de000000-0000-4000-8000-00000000060' || v_b_idx::text)::uuid;
      v_b_rail   := ('de000000-0000-4000-8000-00000000070' || v_b_idx::text)::uuid;
      v_b_status := CASE WHEN v_b_idx = 1 THEN 'settled' ELSE 'reconciled' END;

      v_b_rec := authz.settlement_reconcile(v_clinic_id, ARRAY[v_b_pay]);

      INSERT INTO public.settlement_batches (
        id, organization_id, period_kind, period_start, period_end,
        window_start, window_end, currency,
        payment_count, invoice_count, gross_collected, fee_rate,
        ledger_fee_total, rounding_adjustment, platform_fee, net_payable,
        status, reconciliation, created_by, created_at, settled_by, settled_at
      )
      VALUES (
        v_b_id, v_clinic_id, 'daily', v_b_date, v_b_date,
        v_b_start, v_b_end, (v_b_rec ->> 'currency')::char(3),
        (v_b_rec ->> 'payment_count')::int, (v_b_rec ->> 'invoice_count')::int,
        (v_b_rec ->> 'gross_collected')::numeric, (v_b_rec ->> 'fee_rate')::numeric,
        (v_b_rec ->> 'ledger_fee_total')::numeric, (v_b_rec ->> 'rounding_adjustment')::numeric,
        (v_b_rec ->> 'platform_fee')::numeric, (v_b_rec ->> 'net_payable')::numeric,
        v_b_status, v_b_rec, v_admin_uid, v_b_end + interval '1 hour',
        CASE WHEN v_b_status = 'settled' THEN v_admin_uid ELSE NULL END,
        CASE WHEN v_b_status = 'settled' THEN v_b_end + interval '2 hours' ELSE NULL END
      )
      ON CONFLICT DO NOTHING;

      INSERT INTO public.settlement_batch_items (
        id, batch_id, organization_id, payment_id, invoice_id, rails_entry_id,
        amount, rate, fee_amount, received_at
      )
      SELECT
        v_b_item, v_b_id, v_clinic_id, pay.id, pay.invoice_id, e.id,
        pay.amount, e.rate, e.fee_amount, pay.received_at
      FROM public.payments pay
      JOIN public.rails_entries e ON e.id = v_b_rail AND e.payment_id = pay.id
      WHERE pay.id = v_b_pay
        AND EXISTS (SELECT 1 FROM public.settlement_batches sb WHERE sb.id = v_b_id)
      ON CONFLICT DO NOTHING;
    END LOOP;
  END;

  -- ── 13. Cross-Facility Clinical Referrals (3 for Dev Patient) ────────────
  INSERT INTO public.clinical_referrals (
    id, patient_id, encounter_id, from_facility_id, to_facility_id,
    referring_user_id, target_specialty, priority, status,
    reason_text, clinical_notes, response_note, responded_by, responded_at,
    created_at, updated_at
  )
  VALUES
    (
      'de000000-0000-4000-8000-000000001301',
      v_primary_pat,
      v_primary_encs[5],
      v_clinic_id,
      NULL,
      v_doctor_uid,
      'Cardiology',
      'urgent',
      'pending',
      'Persistent exertional dyspnoea and borderline elevated blood pressure despite oral therapy; request urgent cardiology evaluation and echocardiography.',
      'Recent vitals trending down to 124/79 mmHg; baseline ECG performed at Wumi Dev Clinic. Serum potassium 6.4 mmol/L flagged today.',
      NULL,
      NULL,
      NULL,
      ((v_today)::timestamp + time '14:30') AT TIME ZONE v_tz,
      ((v_today)::timestamp + time '14:30') AT TIME ZONE v_tz
    ),
    (
      'de000000-0000-4000-8000-000000001302',
      v_primary_pat,
      v_primary_encs[4],
      v_clinic_id,
      NULL,
      v_doctor_uid,
      'Endocrinology',
      'routine',
      'accepted',
      'Routine endocrinology follow-up for Type 2 diabetes mellitus medication titration and HbA1c review.',
      'HbA1c improved to 6.7% on Metformin 500mg BD. Evaluate need for SGLT2 inhibitor given cardiovascular risk profile.',
      'Referral accepted; scheduled for next available diabetes clinic slot with fasting lipid and renal panel review.',
      v_doctor_uid,
      ((v_today - 2)::timestamp + time '11:15') AT TIME ZONE v_tz,
      ((v_today - 3)::timestamp + time '14:00') AT TIME ZONE v_tz,
      ((v_today - 2)::timestamp + time '11:15') AT TIME ZONE v_tz
    ),
    (
      'de000000-0000-4000-8000-000000001303',
      v_primary_pat,
      v_primary_encs[3],
      v_clinic_id,
      NULL,
      v_doctor_uid,
      'Ophthalmology',
      'routine',
      'completed',
      'Annual dilated fundoscopy and diabetic retinopathy screening for Type 2 diabetes mellitus.',
      'No visual complaints reported; baseline screening due per ADA/PK diabetes guidelines.',
      'Dilated fundoscopy completed: bilateral optic discs healthy, no microaneurysms or diabetic retinopathy detected. Repeat annually.',
      v_doctor_uid,
      ((v_today - 5)::timestamp + time '16:20') AT TIME ZONE v_tz,
      ((v_today - 6)::timestamp + time '13:45') AT TIME ZONE v_tz,
      ((v_today - 5)::timestamp + time '16:20') AT TIME ZONE v_tz
    )
  ON CONFLICT (id) DO NOTHING;

  -- ── 14. Chronic Care Plans (2 active plans for Dev Patient) ──────────────
  INSERT INTO public.chronic_care_plans (
    id, patient_id, facility_id, authored_by,
    title, condition_code, category, status,
    target_metric, target_value, current_value,
    review_interval_days, next_review_date, care_instructions,
    created_at, updated_at
  )
  VALUES
    (
      'de000000-0000-4000-8000-000000001401',
      v_primary_pat,
      v_clinic_id,
      v_doctor_uid,
      'Type 2 Diabetes Glycaemic Control',
      'E11.9',
      'diabetes',
      'active',
      'HbA1c',
      '< 7.0 %',
      '6.7 %',
      90,
      v_today + 45,
      'Continue Metformin 500mg twice daily with meals, check fasting blood glucose twice weekly, follow low-glycaemic diet, and repeat HbA1c every 3 months.',
      ((v_today - 10)::timestamp + time '14:15') AT TIME ZONE v_tz,
      ((v_today - 1)::timestamp + time '10:30') AT TIME ZONE v_tz
    ),
    (
      'de000000-0000-4000-8000-000000001402',
      v_primary_pat,
      v_clinic_id,
      v_doctor_uid,
      'Essential Hypertension Blood Pressure Control',
      'I10',
      'hypertension',
      'active',
      'Blood pressure',
      '< 130/80 mmHg',
      '124/79 mmHg',
      30,
      v_today + 14,
      'Maintain daily morning antihypertensive therapy, limit dietary sodium below 2 g/day, log home blood pressure readings 3 times weekly, and monitor serum electrolytes.',
      ((v_today - 8)::timestamp + time '15:00') AT TIME ZONE v_tz,
      ((v_today)::timestamp + time '14:20') AT TIME ZONE v_tz
    )
  ON CONFLICT (id) DO NOTHING;

  -- ── 15. Care Messages (3) & Immunization Passport (3) for Dev Patient (0218) ─
  -- Folds in scripts/seed_wave6_demo.sql using deterministic UUIDs and natural-key
  -- NOT EXISTS guards so repeated runs (and combined runs with seed_wave6_demo.sql)
  -- remain strictly idempotent.
  DECLARE
    v_msg1_id uuid := 'de000000-0000-4000-8000-000000001501';
    v_msg2_id uuid := 'de000000-0000-4000-8000-000000001502';
    v_msg3_id uuid := 'de000000-0000-4000-8000-000000001503';
    v_msg1_ts timestamptz := ((v_today - 1)::timestamp + time '10:00') AT TIME ZONE v_tz;
    v_msg2_ts timestamptz := ((v_today - 1)::timestamp + time '10:35') AT TIME ZONE v_tz;
    v_msg3_ts timestamptz := ((v_today - 1)::timestamp + time '11:10') AT TIME ZONE v_tz;
    v_existing_msg uuid;
  BEGIN
    -- Message 1: Patient -> Clinic
    SELECT id INTO v_existing_msg
    FROM public.care_messages
    WHERE patient_id = v_primary_pat
      AND facility_id = v_clinic_id
      AND sender_user_id = v_patient_uid
      AND category = 'follow_up'
      AND body = 'Should I bring my vaccination card to my follow-up visit?'
      AND reply_to_id IS NULL
    ORDER BY created_at, id
    LIMIT 1;
    IF v_existing_msg IS NOT NULL THEN
      v_msg1_id := v_existing_msg;
    ELSE
      INSERT INTO public.care_messages (
        id, patient_id, facility_id, sender_user_id, sender_role,
        category, body, reply_to_id,
        read_by_patient_at, read_by_facility_at, created_at
      )
      VALUES (
        v_msg1_id, v_primary_pat, v_clinic_id, v_patient_uid, 'patient',
        'follow_up', 'Should I bring my vaccination card to my follow-up visit?', NULL,
        v_msg1_ts, v_msg2_ts, v_msg1_ts
      )
      ON CONFLICT (id) DO NOTHING;
    END IF;

    -- Message 2: Doctor -> Patient reply
    SELECT id INTO v_existing_msg
    FROM public.care_messages
    WHERE patient_id = v_primary_pat
      AND facility_id = v_clinic_id
      AND sender_user_id = v_doctor_uid
      AND category = 'follow_up'
      AND body = 'Yes, please bring your card. We can check it against your clinic record together.'
      AND reply_to_id IS NOT DISTINCT FROM v_msg1_id
    ORDER BY created_at, id
    LIMIT 1;
    IF v_existing_msg IS NOT NULL THEN
      v_msg2_id := v_existing_msg;
    ELSE
      INSERT INTO public.care_messages (
        id, patient_id, facility_id, sender_user_id, sender_role,
        category, body, reply_to_id,
        read_by_patient_at, read_by_facility_at, created_at
      )
      VALUES (
        v_msg2_id, v_primary_pat, v_clinic_id, v_doctor_uid, 'clinician',
        'follow_up', 'Yes, please bring your card. We can check it against your clinic record together.', v_msg1_id,
        v_msg3_ts, v_msg2_ts, v_msg2_ts
      )
      ON CONFLICT (id) DO NOTHING;
    END IF;

    -- Message 3: Patient -> Clinic confirmation
    IF NOT EXISTS (
      SELECT 1 FROM public.care_messages
      WHERE patient_id = v_primary_pat
        AND facility_id = v_clinic_id
        AND sender_user_id = v_patient_uid
        AND category = 'follow_up'
        AND body = 'Thank you. I found the card and will bring it to the clinic.'
        AND reply_to_id IS NOT DISTINCT FROM v_msg2_id
    ) THEN
      INSERT INTO public.care_messages (
        id, patient_id, facility_id, sender_user_id, sender_role,
        category, body, reply_to_id,
        read_by_patient_at, read_by_facility_at, created_at
      )
      VALUES (
        v_msg3_id, v_primary_pat, v_clinic_id, v_patient_uid, 'patient',
        'follow_up', 'Thank you. I found the card and will bring it to the clinic.', v_msg2_id,
        v_msg3_ts, NULL, v_msg3_ts
      )
      ON CONFLICT (id) DO NOTHING;
    END IF;

    -- 3 WHO / EPI immunizations (matches seed_wave6_demo.sql lots & CVX codes)
    INSERT INTO public.patient_immunizations (
      id, patient_id, facility_id, recorded_by,
      vaccine_code, vaccine_name, dose_number, administered_on,
      lot_number, site, next_due_date, notes, status, created_at, updated_at
    )
    SELECT
      v.id, v_primary_pat, v_clinic_id, v_doctor_uid,
      v.vaccine_code, v.vaccine_name, v.dose_number, v.administered_on,
      v.lot_number, v.site, v.next_due_date, v.notes, 'completed',
      v.recorded_at, v.recorded_at
    FROM (
      VALUES
        (
          'de000000-0000-4000-8000-000000001511'::uuid,
          'CVX-08', 'Hepatitis B', 3, v_today - 720,
          'WUMI-DEMO-HB-03', 'left_deltoid', NULL::date,
          'Completed 3-dose primary Hepatitis B series.',
          ((v_today - 12)::timestamp + time '10:00') AT TIME ZONE v_tz
        ),
        (
          'de000000-0000-4000-8000-000000001512'::uuid,
          'CVX-141', 'Seasonal Influenza', 1, v_today - 351,
          'WUMI-DEMO-FLU-01', 'right_deltoid', v_today + 14,
          'Annual influenza booster due within 14 days.',
          ((v_today - 10)::timestamp + time '11:30') AT TIME ZONE v_tz
        ),
        (
          'de000000-0000-4000-8000-000000001513'::uuid,
          'CVX-190', 'Typhoid TCV', 1, v_today - 120,
          'WUMI-DEMO-TCV-01', 'left_deltoid', NULL::date,
          'WHO/EPI Typhoid Conjugate Vaccine recorded at clinic.',
          ((v_today - 6)::timestamp + time '15:15') AT TIME ZONE v_tz
        )
    ) AS v(id, vaccine_code, vaccine_name, dose_number, administered_on, lot_number, site, next_due_date, notes, recorded_at)
    WHERE NOT EXISTS (
      SELECT 1 FROM public.patient_immunizations pi
      WHERE pi.patient_id = v_primary_pat
        AND pi.facility_id = v_clinic_id
        AND pi.vaccine_code = v.vaccine_code
        AND pi.dose_number = v.dose_number
        AND pi.lot_number = v.lot_number
    )
    ON CONFLICT (id) DO NOTHING;
  END;

  -- ── 16. Digital Medical Certificates (2 for Dev Patient, migration 0219) ──
  -- Folds in scripts/seed_wave7_demo.sql (1 active Medical Fitness Certificate
  -- + 1 3-day Sick Leave Certificate for Dev Patient at Wumi Dev Clinic) using
  -- deterministic UUIDs, valid Crockford Base32 WMC- verification codes, and
  -- natural-key NOT EXISTS + ON CONFLICT DO NOTHING guards so repeated runs
  -- (and combined runs with seed_wave7_demo.sql) remain strictly idempotent.
  INSERT INTO public.medical_certificates (
    id, verification_code, patient_id, facility_id, encounter_id, issued_by,
    certificate_type, title, summary_text, clinical_notes,
    valid_from, valid_until, status, issued_at, created_at, updated_at
  )
  SELECT
    v.id, v.verification_code, v_primary_pat, v_clinic_id, v.encounter_id, v_doctor_uid,
    v.certificate_type, v.title, v.summary_text, v.clinical_notes,
    v.valid_from, v.valid_until, 'issued', v.issued_at, v.issued_at, v.issued_at
  FROM (
    VALUES
      (
        'de000000-0000-4000-8000-000000001601'::uuid,
        'WMC-7DEM0F01',
        v_primary_encs[5],
        'medical_fitness',
        'Medical fitness for routine duties',
        'At today''s assessment the patient was fit to resume routine duties.',
        'Vitals stable (BP 124/79 mmHg); cleared for regular occupational duties.',
        v_today,
        NULL::date,
        ((v_today)::timestamp + time '14:40') AT TIME ZONE v_tz
      ),
      (
        'de000000-0000-4000-8000-000000001602'::uuid,
        'WMC-7DEM0S02',
        v_primary_encs[4],
        'sick_leave',
        'Three-day medical leave',
        'The patient was assessed and advised to take three calendar days of medical rest.',
        'Acute viral upper respiratory illness; advised 3 calendar days rest and hydration.',
        v_today - 3,
        v_today - 1,
        ((v_today - 3)::timestamp + time '14:15') AT TIME ZONE v_tz
      )
  ) AS v(id, verification_code, encounter_id, certificate_type, title, summary_text, clinical_notes, valid_from, valid_until, issued_at)
  WHERE NOT EXISTS (
    SELECT 1 FROM public.medical_certificates mc
    WHERE mc.patient_id = v_primary_pat
      AND mc.facility_id = v_clinic_id
      AND mc.issued_by = v_doctor_uid
      AND mc.certificate_type = v.certificate_type
      AND mc.title = v.title
      AND mc.summary_text = v.summary_text
  )
  ON CONFLICT DO NOTHING;

  -- ── 17. Family Dependents & Proxy Care (1 child dependent for Dev Patient, migration 0220) ──
  -- Folds in scripts/seed_wave8_demo.sql using the same natural-key NOT EXISTS
  -- guard and advisory transaction lock so repeated runs — or combined runs
  -- with seed_wave8_demo.sql — remain strictly idempotent. Immediately resets
  -- ROLE and clears request.jwt.claims afterward so the session remains postgres.
  PERFORM pg_catalog.pg_advisory_xact_lock(220, 1);
  IF EXISTS (SELECT 1 FROM auth.users AS u WHERE u.id = v_patient_uid)
     AND NOT EXISTS (
       SELECT 1 FROM public.patient_relationships AS r
       JOIN public.patients AS p ON p.id = r.patient_id
       WHERE r.proxy_user_id = v_patient_uid
         AND r.relationship = 'child'
         AND p.given_name = 'Amina'
         AND p.family_name = 'Patient'
         AND p.birth_date = DATE '2021-05-14'
     )
  THEN
    SET LOCAL ROLE authenticated;
    PERFORM set_config(
      'request.jwt.claims',
      jsonb_build_object(
        'sub', v_patient_uid,
        'role', 'authenticated',
        'aal', 'aal1'
      )::text,
      true
    );
    PERFORM public.api_create_dependent_patient(
      'Amina', 'Patient', 'female', DATE '2021-05-14', 'child'
    );
    PERFORM set_config('request.jwt.claims', '', true);
    RESET ROLE;
  END IF;

  -- ── 18. Medication Adherence & Prescription Refills (migration 0221) ─────
  -- Folds in scripts/seed_wave9_demo.sql (1 pending prescription refill request
  -- + 5-day adherence diary: 1 delayed dose 4 days ago + 4 consecutive taken
  -- doses for a 4-day streak on Dev Patient's active clinic prescription) using
  -- the same advisory lock and encrypted demo-diary natural-key guard so
  -- repeated runs — or combined runs with seed_wave9_demo.sql — remain strictly
  -- idempotent. Immediately clears request.jwt.claims and resets ROLE afterward.
  DECLARE
    v_w9_user           uuid;
    v_w9_rx             uuid;
    v_w9_request_needed boolean;
    v_w9_refill_note    CONSTANT text := '3 days remaining before next follow-up visit';
    v_w9_delayed_note   CONSTANT text := 'Demo diary: I took this dose later than planned.';
  BEGIN
    PERFORM pg_catalog.pg_advisory_xact_lock(221, 1);

    SELECT m.id, p.user_id INTO v_w9_rx, v_w9_user
    FROM public.medication_requests AS m
    JOIN public.patients AS p ON p.id = m.patient_id
    WHERE p.id = v_primary_pat
      AND p.user_id IS NOT NULL
      AND p.merged_into IS NULL
      AND m.organization_id = v_clinic_id
      AND m.status = 'active'
    ORDER BY EXISTS (
      SELECT 1 FROM public.prescription_refill_requests AS r
      WHERE r.medication_request_id = m.id AND r.status = 'requested'
    ) DESC, m.id
    LIMIT 1 FOR UPDATE OF m;

    IF FOUND AND NOT EXISTS (
      SELECT 1 FROM public.medication_adherence_logs AS l
      WHERE l.patient_id = v_primary_pat
        AND l.logged_by = v_w9_user
        AND l.status = 'delayed'
        AND l.note_cipher IS NOT NULL
        AND authz.decrypt_phi(l.note_cipher) = v_w9_delayed_note
    ) THEN
      SELECT NOT EXISTS (
        SELECT 1 FROM public.prescription_refill_requests AS r
        WHERE r.medication_request_id = v_w9_rx
          AND (
            r.status = 'requested'
            OR (
              r.requested_by = v_w9_user
              AND r.patient_note_cipher IS NOT NULL
              AND authz.decrypt_phi(r.patient_note_cipher) = v_w9_refill_note
            )
          )
      ) INTO v_w9_request_needed;

      SET LOCAL ROLE authenticated;
      PERFORM set_config(
        'request.jwt.claims',
        jsonb_build_object(
          'sub', v_w9_user,
          'role', 'authenticated',
          'aal', 'aal1'
        )::text,
        true
      );

      IF v_w9_request_needed THEN
        PERFORM public.api_request_prescription_refill(v_w9_rx, v_w9_refill_note);
      END IF;

      PERFORM public.api_log_medication_adherence(
        v_w9_rx, 'delayed', now() - interval '4 days', v_w9_delayed_note
      );
      FOR days_ago IN 0..3 LOOP
        PERFORM public.api_log_medication_adherence(
          v_w9_rx, 'taken', now() - days_ago * interval '1 day'
        );
      END LOOP;

      PERFORM set_config('request.jwt.claims', '', true);
      RESET ROLE;
    END IF;
  END;

END $$;


-- ── 19. Wave 10 workstations (synthetic teaching records) ────────────────────
CREATE OR REPLACE FUNCTION pg_temp.wave10_demo_id(label text)
RETURNS uuid LANGUAGE sql IMMUTABLE STRICT AS $$
  SELECT md5('wumi:demo:wave10:' || label)::uuid
$$;

DO $$
DECLARE
  demo_org constant uuid := pg_temp.wave10_demo_id('hospital-operator');
  hospital constant uuid := pg_temp.wave10_demo_id('hospital');
  clinic constant uuid := '00000000-0000-0000-0000-0000000000c1';
  lab constant uuid := '00000000-0000-0000-0000-0000000000fa';
  pharmacy constant uuid := '00000000-0000-0000-0000-0000000000fb';
  doctor constant uuid := 'd0000000-0000-0000-0000-000000000002';
  nurse constant uuid := 'd0000000-0000-0000-0000-000000000003';
  lab_tech constant uuid := 'd0000000-0000-0000-0000-000000000004';
  lab_admin constant uuid := 'd0000000-0000-0000-0000-000000000005';
  pharmacist constant uuid := 'd0000000-0000-0000-0000-000000000006';
  clinic_admin constant uuid := 'd0000000-0000-0000-0000-000000000007';
  hospital_admin constant uuid := 'd0000000-0000-0000-0000-000000000008';
  training_nurse constant uuid := pg_temp.wave10_demo_id('nurse-evening');
  inpatient constant uuid := 'de000000-0000-4000-8000-000000000101';
  airway_case constant uuid := 'de000000-0000-4000-8000-000000000102';
  stable_case constant uuid := 'de000000-0000-4000-8000-000000000103';
  episode constant uuid := pg_temp.wave10_demo_id('ward-episode');
  stay constant uuid := pg_temp.wave10_demo_id('ward-stay');
  ward_encounter constant uuid := pg_temp.wave10_demo_id('ward-encounter');
  ward_order constant uuid := pg_temp.wave10_demo_id('ward-order');
  lab_order constant uuid := pg_temp.wave10_demo_id('lab-cbc-open');
  complete_order constant uuid := pg_temp.wave10_demo_id('lab-cbc-completed');
  lab_report constant uuid := pg_temp.wave10_demo_id('lab-cbc-report');
  lab_observation constant uuid := pg_temp.wave10_demo_id('lab-cbc-hemoglobin');
  release_id constant uuid := pg_temp.wave10_demo_id('training-product-release');
  slot_done constant uuid := pg_temp.wave10_demo_id('mar-given-slot');
  slot_due constant uuid := pg_temp.wave10_demo_id('mar-due-slot');
  slot_held constant uuid := pg_temp.wave10_demo_id('mar-held-slot');
  seeded_at timestamptz;
  created_training_nurse uuid;
  fixture record;
BEGIN
  -- The baseline shared demo accounts are required. Never adopt an arbitrary
  -- tenant or user with a similar name.
  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id=doctor AND email='doctor@wumihealth.dev')
     OR NOT EXISTS (SELECT 1 FROM auth.users WHERE id=pharmacist AND email='pharmacist@wumihealth.dev')
     OR NOT EXISTS (SELECT 1 FROM public.facilities WHERE id=lab AND type='lab')
     OR NOT EXISTS (SELECT 1 FROM public.facilities WHERE id=pharmacy AND type='pharmacy') THEN
    RAISE EXCEPTION 'wave_10_demo_requires_the_base_demo_seed';
  END IF;

  INSERT INTO public.organizations(id,name,legal_registration_no,country_code,city,verification_status,verified_by,verified_at)
  VALUES (demo_org,'Wumi Demo Training Hospital','WUMI-DEMO-W10-HOSPITAL','PK','Lahore','verified',hospital_admin,now())
  ON CONFLICT (id) DO NOTHING;
  SELECT date_trunc('minute',created_at) INTO STRICT seeded_at
  FROM public.organizations WHERE id=demo_org AND legal_registration_no='WUMI-DEMO-W10-HOSPITAL';

  INSERT INTO public.facilities(id,name,type,status,organization_id,timezone)
  VALUES (hospital,'Wumi Demo Training Hospital','hospital','active',demo_org,'Asia/Karachi')
  ON CONFLICT (id) DO NOTHING;

  -- A distinct outgoing shift participant with no password or login identity.
  -- The existing nurse demo login receives its pending handover.
  INSERT INTO auth.users(instance_id,id,aud,role,email,raw_user_meta_data,banned_until)
  VALUES ('00000000-0000-0000-0000-000000000000',training_nurse,'authenticated','authenticated',
    'nurse.shift.record@wumihealth.dev','{"display_name":"Demo Night Shift Nurse"}','infinity')
  ON CONFLICT (id) DO NOTHING
  RETURNING id INTO created_training_nurse;
  IF created_training_nurse IS NOT NULL THEN
    UPDATE authz.user_coarse_roles SET role='nurse',status='active' WHERE user_id=created_training_nurse;
  END IF;

  INSERT INTO public.facility_memberships(id,user_id,facility_id,role)
  VALUES
    (pg_temp.wave10_demo_id('member-doctor'),doctor,hospital,'doctor'),
    (pg_temp.wave10_demo_id('member-nurse'),nurse,hospital,'nurse'),
    (pg_temp.wave10_demo_id('member-training-nurse'),training_nurse,hospital,'nurse'),
    (pg_temp.wave10_demo_id('member-hospital-admin'),hospital_admin,hospital,'hospital_admin')
  ON CONFLICT DO NOTHING;

  INSERT INTO authz.user_permission_overrides(id,user_id,permission,effect,facility_id)
  SELECT pg_temp.wave10_demo_id('grant:'||actor::text||':'||permission),actor,permission,'grant',hospital
  FROM (VALUES
    (doctor,'ed.triage.write'),(doctor,'inpatient.operate'),
    (doctor,'inpatient.mar.administer'),(doctor,'inpatient.transfer.external'),
    (nurse,'inpatient.mar.administer'),(nurse,'inpatient.handover.sign'),
    (training_nurse,'inpatient.handover.sign')
  ) grants(actor,permission)
  ON CONFLICT DO NOTHING;

  -- ED episodes use canonical visits for verified identities and no patient or
  -- encounter link for the emergency alias. The ward stays tied to its own visit.
  INSERT INTO public.episode_of_care(id,patient_id,organization_id,status,type_code,type_display,title,period_start)
  VALUES (episode,inpatient,hospital,'active','inpatient','Inpatient','Synthetic medical ward admission',seeded_at-interval '10 hours')
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.encounters(id,patient_id,organization_id,status,class_code,period_start,recorded_by,part_of_encounter_id,episode_of_care_id)
  VALUES
    (pg_temp.wave10_demo_id('ed-canonical-admission'),inpatient,hospital,'in-progress','EMER',seeded_at-interval '11 hours',doctor,NULL,NULL),
    (pg_temp.wave10_demo_id('ed-canonical-esi2'),airway_case,hospital,'in-progress','EMER',seeded_at-interval '20 minutes',doctor,NULL,NULL),
    (pg_temp.wave10_demo_id('ed-canonical-esi4'),stable_case,hospital,'in-progress','EMER',seeded_at-interval '45 minutes',doctor,NULL,NULL),
    (ward_encounter,inpatient,hospital,'in-progress','IMP',seeded_at-interval '10 hours',doctor,
      pg_temp.wave10_demo_id('ed-canonical-admission'),episode)
  ON CONFLICT (id) DO NOTHING;

  FOR fixture IN SELECT * FROM (VALUES
    (2,airway_case,pg_temp.wave10_demo_id('ed-canonical-esi2'),'in_bay',NULL,
      'Synthetic case: worsening breathlessness with wheeze',
      '{"heart_rate_bpm":116,"respiratory_rate_bpm":28,"spo2_percent":92,"systolic_mmhg":128,"diastolic_mmhg":78}'::jsonb,20),
    (3,NULL,NULL,'waiting','Demo temporary ED identity 03',
      'Synthetic case: vomiting and dizziness after reduced intake',
      '{"heart_rate_bpm":101,"respiratory_rate_bpm":18,"spo2_percent":98,"systolic_mmhg":112,"diastolic_mmhg":70}'::jsonb,32),
    (4,stable_case,pg_temp.wave10_demo_id('ed-canonical-esi4'),'waiting',NULL,
      'Synthetic case: ankle pain after twisting injury',
      '{"heart_rate_bpm":84,"respiratory_rate_bpm":16,"spo2_percent":99,"systolic_mmhg":122,"diastolic_mmhg":76}'::jsonb,45)
  ) cases(acuity,pid,encounter,disposition,alias,complaint,vitals,minutes) LOOP
    INSERT INTO authz.ed_triage_episodes(id,facility_id,patient_id,encounter_id,temp_alias,acuity_level,
      chief_complaint_cipher,vitals_snapshot,identity_status,disposition,escalated_at,created_at,request_id)
    VALUES (pg_temp.wave10_demo_id('ed-case-'||fixture.acuity),hospital,fixture.pid,fixture.encounter,
      CASE WHEN fixture.alias IS NOT NULL THEN authz.encrypt_phi_bound(fixture.alias,'ed_alias:'||pg_temp.wave10_demo_id('ed-case-'||fixture.acuity)) END,
      fixture.acuity,authz.encrypt_phi_bound(fixture.complaint,'ed_complaint:'||pg_temp.wave10_demo_id('ed-case-'||fixture.acuity)),
      fixture.vitals,CASE WHEN fixture.pid IS NULL THEN 'unverified_emergency' ELSE 'verified' END,fixture.disposition,
      CASE WHEN fixture.acuity=2 THEN seeded_at-interval '20 minutes' END,
      seeded_at-make_interval(mins=>fixture.minutes),pg_temp.wave10_demo_id('ed-request-'||fixture.acuity))
    ON CONFLICT DO NOTHING;
  END LOOP;
  INSERT INTO public.notifications(id,recipient_uid,kind,resource_type,resource_id,title,created_at)
  VALUES (pg_temp.wave10_demo_id('urgent-notification'),doctor,'ed_urgent_triage','ed_triage_episode',
    pg_temp.wave10_demo_id('ed-case-2'),'Urgent ED triage requires review',seeded_at-interval '20 minutes')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO authz.inpatient_escalations(id,facility_id,ed_id,trigger_type,concern_cipher,specialty_cipher,
    fallback_protocol,transfer_status,created_by,created_at,updated_at)
  VALUES (pg_temp.wave10_demo_id('transfer-fallback'),hospital,pg_temp.wave10_demo_id('ed-case-2'),'clinician_concern',
    authz.encrypt_phi_bound('Synthetic case: escalation for worsening respiratory symptoms.','hospital_escalation:'||pg_temp.wave10_demo_id('transfer-fallback')||':concern'),
    authz.encrypt_phi_bound('Respiratory medicine','hospital_escalation:'||pg_temp.wave10_demo_id('transfer-fallback')||':specialty'),
    authz.encrypt_phi_bound('Demo fallback: continue monitored care and contact the duty clinician for reassessment.','hospital_escalation:'||pg_temp.wave10_demo_id('transfer-fallback')||':fallback'),
    'no_service_available',doctor,seeded_at-interval '15 minutes',seeded_at-interval '12 minutes')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO authz.inpatient_beds(id,facility_id,ward,label,active)
  VALUES
    (pg_temp.wave10_demo_id('bed-a'),hospital,'Medicine','M-01',true),
    (pg_temp.wave10_demo_id('bed-b'),hospital,'Medicine','M-02',true),
    (pg_temp.wave10_demo_id('bed-c'),hospital,'Medicine','M-03',false)
  ON CONFLICT DO NOTHING;
  INSERT INTO authz.inpatient_stays(id,facility_id,patient_id,encounter_id,episode_id,bed_id,admitted_at)
  VALUES (stay,hospital,inpatient,ward_encounter,episode,pg_temp.wave10_demo_id('bed-a'),seeded_at-interval '10 hours')
  ON CONFLICT DO NOTHING;

  INSERT INTO public.medication_requests(id,patient_id,organization_id,encounter_id,episode_of_care_id,
    status,intent,medication_code_display,dose_quantity,dose_unit,route,frequency,authored_on)
  VALUES (ward_order,inpatient,hospital,ward_encounter,episode,'active','order',
    'Paracetamol 500 mg tablet (synthetic order)',500,'mg','oral','Every six hours as prescribed',seeded_at-interval '9 hours')
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO authz.inpatient_mar_slots(id,stay_id,medication_request_id,scheduled_for,dose_quantity,dose_unit,route,product,scheduled_by)
  VALUES
    (slot_done,stay,ward_order,seeded_at-interval '8 hours',500,'mg','oral','Paracetamol 500 mg tablet (synthetic order)',doctor),
    (slot_held,stay,ward_order,seeded_at-interval '2 hours',500,'mg','oral','Paracetamol 500 mg tablet (synthetic order)',doctor),
    (slot_due,stay,ward_order,seeded_at+interval '4 hours',500,'mg','oral','Paracetamol 500 mg tablet (synthetic order)',doctor)
  ON CONFLICT DO NOTHING;
  INSERT INTO authz.inpatient_mar_administrations(id,slot_id,stay_id,medication_request_id,scheduled_for,outcome,
    patient_identity_verified,product_verified,dose_verified,route_verified,time_verified,dose_given,dose_unit,route_given,
    reason_cipher,administered_by,administered_at,request_id)
  VALUES
    (pg_temp.wave10_demo_id('mar-given'),slot_done,stay,ward_order,seeded_at-interval '8 hours','administered',
      true,true,true,true,true,500,'mg','oral',NULL,nurse,seeded_at-interval '7 hours 57 minutes',pg_temp.wave10_demo_id('mar-given-request')),
    (pg_temp.wave10_demo_id('mar-held'),slot_held,stay,ward_order,seeded_at-interval '2 hours','held',
      true,false,false,false,true,NULL,NULL,NULL,
      authz.encrypt_phi_bound('Synthetic training note: patient was temporarily fasting; prescriber informed.','mar_reason:'||pg_temp.wave10_demo_id('mar-held')),
      nurse,seeded_at-interval '2 hours',pg_temp.wave10_demo_id('mar-held-request'))
  ON CONFLICT DO NOTHING;

  INSERT INTO authz.inpatient_shift_handovers(id,facility_id,stay_id,shift_label,sbar_cipher,
    outgoing_nurse_id,outgoing_signed_at,incoming_nurse_id,incoming_acknowledged_at,status)
  VALUES
    (pg_temp.wave10_demo_id('handover-pending'),hospital,stay,
      authz.encrypt_phi_bound('Demo night to morning handover','shift_label:'||pg_temp.wave10_demo_id('handover-pending')),
      authz.encrypt_phi_bound(jsonb_build_object('situation','Synthetic patient remains on the medicine ward under observation.',
        'background','Admitted overnight with dehydration after poor oral intake.',
        'assessment','Oral intake improving. An earlier scheduled dose was held while fasting.',
        'recommendation','Review intake and symptoms with the ward clinician on rounds.',
        'open_actions','Incoming nurse to reassess comfort and document the next dose outcome.')::text,
        'shift_sbar:'||pg_temp.wave10_demo_id('handover-pending')),
      training_nurse,seeded_at-interval '35 minutes',nurse,NULL,'pending_ack'),
    (pg_temp.wave10_demo_id('handover-acknowledged'),hospital,stay,
      authz.encrypt_phi_bound('Demo evening to night handover','shift_label:'||pg_temp.wave10_demo_id('handover-acknowledged')),
      authz.encrypt_phi_bound(jsonb_build_object('situation','Synthetic patient transferred from ED to medicine.',
        'background','Intake reduced before presentation.',
        'assessment','Initial ward observations recorded and reviewed.',
        'recommendation','Continue the documented observation plan.',
        'open_actions','Review fluid intake at the next observation round.')::text,
        'shift_sbar:'||pg_temp.wave10_demo_id('handover-acknowledged')),
      nurse,seeded_at-interval '8 hours',training_nurse,seeded_at-interval '7 hours 50 minutes','acknowledged')
  ON CONFLICT DO NOTHING;

  -- Training products are historical synthetic stock fixtures. This withdrawn
  -- training release cannot be selected as a current national formulary.
  INSERT INTO authz.medication_catalog_releases(id,country_code,authority,source_url,source_version,verified_by,verified_at,valid_until,withdrawn_at)
  VALUES (release_id,'XZ','Wumi synthetic training fixture','https://wumi-training.invalid/catalog','W10-SYNTHETIC',
    pharmacist,seeded_at-interval '9 days',seeded_at+interval '1 year',seeded_at)
  ON CONFLICT (id) DO NOTHING;
  FOR fixture IN SELECT * FROM (VALUES
    ('paracetamol','PARA-650','Paracetamol','650 mg','tablet','PK-DEMO-PA-2401',120,210),
    ('amoxicillin','AMOX-250','Amoxicillin','250 mg','capsule','PK-DEMO-AM-1802',60,145),
    ('omeprazole','OMEP-20','Omeprazole','20 mg','capsule','PK-DEMO-OM-3024',96,85),
    ('recall','PARA-650','Paracetamol','650 mg','tablet','PK-DEMO-PA-2402',24,120)
  ) lots(item,code,generic,strength,form,lot_number,quantity,expires_days) LOOP
    INSERT INTO authz.medication_catalog_products(id,release_id,registration_id,generic_name,manufacturer,strength,dosage_form,route,formulary_code)
    VALUES (pg_temp.wave10_demo_id('product-'||fixture.code),release_id,'SYNTHETIC-'||fixture.code,
      fixture.generic,'Synthetic Training Manufacturer',fixture.strength,fixture.form,'oral',fixture.code)
    ON CONFLICT (id) DO NOTHING;
    INSERT INTO authz.pharmacy_inventory_lots(id,facility_id,catalog_product_id,formulary_code,lot_number,
      expiry_date,unit,supplier_ref,received_by,received_at,request_id,request_digest)
    VALUES (pg_temp.wave10_demo_id('lot-'||fixture.item),pharmacy,pg_temp.wave10_demo_id('product-'||fixture.code),
      fixture.code,fixture.lot_number,(seeded_at AT TIME ZONE 'Asia/Karachi')::date+fixture.expires_days,fixture.form,
      'DEMO-SUPPLY-W10',pharmacist,seeded_at-interval '4 days',pg_temp.wave10_demo_id('lot-request-'||fixture.item),
      encode(sha256(convert_to('wave10:lot:'||fixture.item,'UTF8')),'hex'))
    ON CONFLICT DO NOTHING;

    -- A BEFORE INSERT trigger posts the balance before conflict resolution.
    -- Skip existing movements before issuing INSERT, under the seed lock.
    IF NOT EXISTS (SELECT 1 FROM authz.pharmacy_inventory_movements WHERE id=pg_temp.wave10_demo_id('receipt-'||fixture.item)) THEN
      INSERT INTO authz.pharmacy_inventory_movements(id,facility_id,lot_id,kind,quantity_delta,actor_uid,created_at,request_id)
      VALUES (pg_temp.wave10_demo_id('receipt-'||fixture.item),pharmacy,pg_temp.wave10_demo_id('lot-'||fixture.item),
        'receive',fixture.quantity,pharmacist,seeded_at-interval '4 days',pg_temp.wave10_demo_id('receipt-key-'||fixture.item))
      ON CONFLICT DO NOTHING;
    END IF;
  END LOOP;
  IF NOT EXISTS (SELECT 1 FROM authz.pharmacy_inventory_movements WHERE id=pg_temp.wave10_demo_id('recall-ledger')) THEN
    UPDATE authz.pharmacy_inventory_lots SET status='quarantined_recall',recall_reference='SYNTHETIC-RECALL-W10-01'
      WHERE id=pg_temp.wave10_demo_id('lot-recall') AND status='available';
    INSERT INTO authz.pharmacy_inventory_movements(id,facility_id,lot_id,kind,quantity_delta,actor_uid,created_at,request_id)
    VALUES (pg_temp.wave10_demo_id('recall-ledger'),pharmacy,pg_temp.wave10_demo_id('lot-recall'),
      'recall_quarantine',0,pharmacist,seeded_at-interval '18 hours',pg_temp.wave10_demo_id('recall-key'))
    ON CONFLICT DO NOTHING;
  END IF;

  INSERT INTO public.medication_requests(id,patient_id,organization_id,encounter_id,status,intent,medication_code_display,
    dose_quantity,dose_unit,route,frequency,accepted_by,accepted_by_org,accepted_at,dispense_quantity,authored_on)
  VALUES (pg_temp.wave10_demo_id('pharmacy-unowned-rx'),stable_case,hospital,pg_temp.wave10_demo_id('ed-canonical-esi4'),
    'active','order','Paracetamol 650 mg tablet (synthetic discharge prescription)',650,'mg','oral','As prescribed',
    NULL,pharmacy,NULL,6,seeded_at-interval '90 minutes')
  ON CONFLICT (id) DO NOTHING;

  -- Synthetic policy is a proposal for a training-only specimen code.
  INSERT INTO authz.lab_analyzer_policies(id,facility_id,loinc_code,analyzer_name,method_name,specimen_type,unit,age_group,sex_scope,
    ref_low,ref_high,decision_limit_note,proposed_by,proposed_at,effective_from,request_id,request_digest)
  VALUES (pg_temp.wave10_demo_id('lab-policy'),lab,'718-7','Synthetic demo analyzer','Training photometry',
    'demo_edta_whole_blood','g/dL','adult','all',12,16,'Synthetic example interval. No clinical thresholds are approved.',
    lab_tech,seeded_at-interval '2 days',seeded_at,pg_temp.wave10_demo_id('lab-policy-key'),
    encode(sha256(convert_to('wave10:lab-policy','UTF8')),'hex'))
  ON CONFLICT DO NOTHING;

  INSERT INTO public.service_requests(id,patient_id,organization_id,encounter_id,status,intent,code_system,code_code,code_display,
    authored_on,priority,fulfillment_actor,accepted_by,accepted_by_org,accepted_at,visibility_scope)
  VALUES
    (lab_order,airway_case,hospital,pg_temp.wave10_demo_id('ed-canonical-esi2'),'active','order','http://loinc.org','58410-2',
      'CBC by automated count (synthetic training order)',seeded_at-interval '2 hours','routine','lab',
      lab_tech,lab,seeded_at-interval '100 minutes','global'),
    (complete_order,inpatient,hospital,ward_encounter,'completed','order','http://loinc.org','718-7',
      'Hemoglobin (synthetic training order)',seeded_at-interval '7 hours','routine','lab',
      lab_tech,lab,seeded_at-interval '6 hours','global')
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.diagnostic_reports(id,patient_id,organization_id,service_request_id,status,
    code_system,code_code,code_display,specimen_type,collected_at,issued_at)
  VALUES (lab_report,inpatient,lab,complete_order,'amended','http://loinc.org','718-7',
    'Hemoglobin (synthetic training report)','demo_edta_whole_blood',seeded_at-interval '6 hours',seeded_at-interval '4 hours')
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.observations(id,patient_id,organization_id,encounter_id,service_request_id,diagnostic_report_id,status,
    code_system,code_code,code_display,value_type,value_quantity,value_unit,effective_time)
  VALUES (lab_observation,inpatient,lab,ward_encounter,complete_order,lab_report,'amended',
    'http://loinc.org','718-7','Hemoglobin (synthetic value)','quantity',13.4,'g/dL',seeded_at-interval '6 hours')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO authz.lab_specimens(id,facility_id,service_request_id,accession_barcode,specimen_type,collected_at,status,
    rejection_reason,rejection_note_cipher,rejected_by,rejected_at,replaces_specimen_id,
    accessioned_by,accessioned_at,completed_at,request_id,request_digest)
  VALUES
    (pg_temp.wave10_demo_id('specimen-clotted'),lab,lab_order,'DEMO-W10-CBC-001','demo_edta_whole_blood',seeded_at-interval '95 minutes',
      'recollect_requested','clotted',
      authz.encrypt_phi_bound('Synthetic specimen with a visible clot; recollection requested.','lab_specimens:'||pg_temp.wave10_demo_id('specimen-clotted')),
      lab_tech,seeded_at-interval '75 minutes',NULL,lab_tech,seeded_at-interval '90 minutes',NULL,
      pg_temp.wave10_demo_id('specimen-clotted-key'),encode(sha256(convert_to('wave10:specimen-clotted','UTF8')),'hex'))
  ON CONFLICT DO NOTHING;
  INSERT INTO authz.lab_specimens(id,facility_id,service_request_id,accession_barcode,specimen_type,collected_at,status,
    replaces_specimen_id,accessioned_by,accessioned_at,completed_at,request_id,request_digest)
  VALUES
    (pg_temp.wave10_demo_id('specimen-recollected'),lab,lab_order,'DEMO-W10-CBC-002','demo_edta_whole_blood',seeded_at-interval '45 minutes',
      'accessioned',pg_temp.wave10_demo_id('specimen-clotted'),lab_tech,seeded_at-interval '35 minutes',NULL,
      pg_temp.wave10_demo_id('specimen-recollected-key'),encode(sha256(convert_to('wave10:specimen-recollected','UTF8')),'hex')),
    (pg_temp.wave10_demo_id('specimen-completed'),lab,complete_order,'DEMO-W10-HGB-001','demo_edta_whole_blood',seeded_at-interval '6 hours',
      'completed',NULL,lab_tech,seeded_at-interval '5 hours 55 minutes',seeded_at-interval '4 hours',
      pg_temp.wave10_demo_id('specimen-completed-key'),encode(sha256(convert_to('wave10:specimen-completed','UTF8')),'hex'))
  ON CONFLICT DO NOTHING;
  INSERT INTO authz.lab_report_amendments(id,facility_id,diagnostic_report_id,amendment_seq,prior_status,new_status,
    reason_cipher,changes_cipher,changed_observation_ids,critical_after,signature_digest,amended_by,amended_at,request_id,request_digest)
  VALUES (pg_temp.wave10_demo_id('lab-amendment'),lab,lab_report,1,'final','amended',
    authz.encrypt_phi_bound('Synthetic analyzer rerun corrected a transposed hemoglobin result.',
      'lab_report_amendments:'||pg_temp.wave10_demo_id('lab-amendment')),
    authz.encrypt_phi_bound(jsonb_build_array(jsonb_build_object('observation_id',lab_observation,
      'code','718-7','display','Hemoglobin (synthetic value)','prior_value','13.1','new_value','13.4','unit','g/dL'))::text,
      'lab_report_amendments:changes:'||pg_temp.wave10_demo_id('lab-amendment')),ARRAY[lab_observation],false,
    encode(sha256(convert_to('wave10:lab-amendment:synthetic','UTF8')),'hex'),lab_admin,seeded_at-interval '3 hours',
    pg_temp.wave10_demo_id('lab-amendment-key'),encode(sha256(convert_to('wave10:lab-amendment','UTF8')),'hex'))
  ON CONFLICT DO NOTHING;
  INSERT INTO authz.lab_accession_charges(id,facility_id,service_request_id,specimen_id,accession_barcode,
    partner_facility_id,amount,currency,posted_by,posted_at,request_id,request_digest)
  VALUES (pg_temp.wave10_demo_id('lab-charge'),lab,complete_order,pg_temp.wave10_demo_id('specimen-completed'),'DEMO-W10-HGB-001',
    hospital,450,'PKR',lab_admin,seeded_at-interval '3 hours',pg_temp.wave10_demo_id('lab-charge-key'),
    encode(sha256(convert_to('wave10:lab-charge','UTF8')),'hex'))
  ON CONFLICT DO NOTHING;

  -- The quality dashboard uses the live suppression policy, even for demos.
  INSERT INTO authz.quality_measure_definitions(id,facility_id,measure_code,title,numerator_definition,denominator_definition,approved_by,approved_at,active)
  VALUES
    (pg_temp.wave10_demo_id('quality-measure-ed'),hospital,'DEMO-ED-TRIAGE','Synthetic ED triage timeliness',
      'Eligible arrivals with triage time recorded within the demo target','Eligible ED arrivals in the review period',hospital_admin,seeded_at-interval '14 days',true),
    (pg_temp.wave10_demo_id('quality-measure-handover'),hospital,'DEMO-SBAR','Synthetic handover acknowledgement',
      'Shift transfers with receiving nurse acknowledgement','Shift transfers in the demo ward cohort',hospital_admin,seeded_at-interval '14 days',true)
  ON CONFLICT DO NOTHING;
  INSERT INTO authz.quality_measure_observations(id,measure_id,facility_id,numerator_count,denominator_count,period_start,period_end,recorded_by,recorded_at)
  VALUES
    (pg_temp.wave10_demo_id('quality-observation-ed'),pg_temp.wave10_demo_id('quality-measure-ed'),hospital,10,12,
      seeded_at-interval '8 days',seeded_at-interval '1 day',hospital_admin,seeded_at),
    (pg_temp.wave10_demo_id('quality-observation-handover'),pg_temp.wave10_demo_id('quality-measure-handover'),hospital,2,3,
      seeded_at-interval '8 days',seeded_at-interval '1 day',hospital_admin,seeded_at)
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO authz.quality_incidents(id,facility_id,title,severity,root_cause_cipher,closure_owner,status,occurred_at,created_by,request_id)
  VALUES (pg_temp.wave10_demo_id('quality-incident'),hospital,'Synthetic delayed specimen handoff','moderate',
    authz.encrypt_phi_bound('Demo review: the transfer checklist lacked a receiving-team confirmation.',
      'quality_incident|'||hospital||'|'||pg_temp.wave10_demo_id('quality-incident-key')),hospital_admin,'investigating',
    seeded_at-interval '2 days',hospital_admin,pg_temp.wave10_demo_id('quality-incident-key'))
  ON CONFLICT DO NOTHING;

  -- Leave every external channel disabled. These are staffed-queue records only.
  INSERT INTO authz.comms_handoff_queue(id,facility_id,channel,reason_code,caller_ref_hash,status,request_id,created_at,updated_at)
  SELECT pg_temp.wave10_demo_id('handoff-'||channel),clinic,channel,reason,
    encode(sha256(convert_to('synthetic:wave10:'||channel,'UTF8')),'hex'),'open',
    pg_temp.wave10_demo_id('handoff-key-'||channel),seeded_at-make_interval(mins=>age),seeded_at-make_interval(mins=>age)
  FROM (VALUES ('voice','missed_call',35),('whatsapp','expired_channel_window',90)) handoffs(channel,reason,age)
  ON CONFLICT DO NOTHING;
  INSERT INTO authz.operational_follow_up_tasks(id,facility_id,source_type,title,assigned_to,created_by,due_at,status,request_id,created_at,updated_at)
  VALUES
    (pg_temp.wave10_demo_id('follow-up-lab'),clinic,'lab_followup','Demo: confirm repeat sample collection with the lab desk',
      clinic_admin,clinic_admin,seeded_at-interval '2 hours','open',pg_temp.wave10_demo_id('follow-up-lab-key'),seeded_at-interval '1 day',seeded_at-interval '1 day'),
    (pg_temp.wave10_demo_id('follow-up-referral'),clinic,'referral','Demo: confirm specialist appointment availability',
      clinic_admin,clinic_admin,seeded_at+interval '7 days','open',pg_temp.wave10_demo_id('follow-up-referral-key'),seeded_at,seeded_at)
  ON CONFLICT DO NOTHING;
END $$;

COMMIT;
