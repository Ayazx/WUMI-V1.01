-- Synthetic development/demo fixture only. Apply to a dedicated demo stack.
BEGIN;
INSERT INTO public.facilities (id,name,type,organization_id)
VALUES ('d2500000-0000-0000-0000-000000000000','Wumi Demo Dental','clinic','00000000-0000-0000-0000-0000000000a0')
ON CONFLICT (id) DO NOTHING;

INSERT INTO auth.users (instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,recovery_token,
  email_change_token_new,email_change,email_change_token_current,phone_change,phone_change_token,reauthentication_token)
SELECT '00000000-0000-0000-0000-000000000000',v.id::uuid,'authenticated','authenticated',
  v.email,extensions.crypt('Wumi@DevTest2026',extensions.gen_salt('bf')),now(),
  '{"provider":"email","providers":["email"]}',jsonb_build_object('display_name',v.name),now(),now(),
  '','','','','','','',''
FROM (VALUES
  ('d2500000-0000-0000-0000-000000000001','dentist@wumihealth.dev','Demo Dentist'),
  ('d2500000-0000-0000-0000-000000000002','dental.reception@wumihealth.dev','Demo Dental Reception'),
  ('d2500000-0000-0000-0000-000000000003','dental.admin@wumihealth.dev','Demo Dental Admin'),
  ('d2500000-0000-0000-0000-000000000004','dental.patient@wumihealth.dev','Amina Demo Qureshi')
) v(id,email,name)
ON CONFLICT (id) DO NOTHING;

INSERT INTO auth.identities (provider_id,user_id,identity_data,provider,last_sign_in_at,created_at,updated_at)
SELECT u.id::text,u.id,jsonb_build_object('sub',u.id::text,'email',u.email,'email_verified',true),
  'email',now(),now(),now()
FROM auth.users u WHERE u.id IN (
 'd2500000-0000-0000-0000-000000000001','d2500000-0000-0000-0000-000000000002',
 'd2500000-0000-0000-0000-000000000003','d2500000-0000-0000-0000-000000000004')
ON CONFLICT (provider_id,provider) DO NOTHING;

UPDATE authz.user_coarse_roles r SET role=v.role,status='active'
FROM (VALUES
  ('d2500000-0000-0000-0000-000000000001','doctor'),
  ('d2500000-0000-0000-0000-000000000002','nurse'),
  ('d2500000-0000-0000-0000-000000000003','clinic_admin')
) v(id,role) WHERE r.user_id=v.id::uuid AND (r.role,r.status) IS DISTINCT FROM (v.role,'active'::text);

INSERT INTO public.facility_memberships (user_id,facility_id,role)
VALUES
 ('d2500000-0000-0000-0000-000000000001','d2500000-0000-0000-0000-000000000000','doctor'),
 ('d2500000-0000-0000-0000-000000000002','d2500000-0000-0000-0000-000000000000','nurse'),
 ('d2500000-0000-0000-0000-000000000003','d2500000-0000-0000-0000-000000000000','clinic_admin')
ON CONFLICT (user_id,facility_id,role) DO NOTHING;

INSERT INTO auth.mfa_factors (id,user_id,friendly_name,factor_type,status,secret,created_at,updated_at)
SELECT f.id::uuid,f.user_id::uuid,'Demo authenticator','totp','verified',f.secret,now(),now()
FROM (VALUES
 ('d2500000-0000-0000-0000-000000000011','d2500000-0000-0000-0000-000000000001','KZ4R4CHJY2SY6EJYGT34WYOX65XO75K5'),
 ('d2500000-0000-0000-0000-000000000012','d2500000-0000-0000-0000-000000000002','LH6WHBZXRS6YKBFJVV3XAQ3ZW6KVXRVG'),
 ('d2500000-0000-0000-0000-000000000013','d2500000-0000-0000-0000-000000000003','NCCRQPHYV6SEWK57QECNSLKAYX74JY7F')
) f(id,user_id,secret)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.practitioners (id,user_id,given_name,family_name)
VALUES ('d2500000-0000-0000-0000-000000000020','d2500000-0000-0000-0000-000000000001','Demo','Dentist')
ON CONFLICT (user_id) DO NOTHING;

INSERT INTO authz.dental_enabled_facilities (organization_id)
VALUES ('d2500000-0000-0000-0000-000000000000') ON CONFLICT (organization_id) DO NOTHING;

INSERT INTO public.dental_resources (id,organization_id,kind,label)
VALUES
 ('d2500000-0000-0000-0000-000000000021','d2500000-0000-0000-0000-000000000000','chair','Operatory 1'),
 ('d2500000-0000-0000-0000-000000000022','d2500000-0000-0000-0000-000000000000','assistant','Duty assistant'),
 ('d2500000-0000-0000-0000-000000000023','d2500000-0000-0000-0000-000000000000','chair','Operatory 2')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.practitioner_availability
  (id,practitioner_id,organization_id,weekday,starts_at_local,ends_at_local,
  slot_minutes,effective_from,active,created_by)
SELECT ('d2500000-0000-0000-0000-00000000003'||day)::uuid,p.id,
  'd2500000-0000-0000-0000-000000000000',day,time '09:00',time '17:00',30,
  (now() AT TIME ZONE 'Asia/Karachi')::date,true,p.user_id
FROM public.practitioners p CROSS JOIN generate_series(1,6) AS day
WHERE p.user_id='d2500000-0000-0000-0000-000000000001'
ON CONFLICT DO NOTHING;

-- Fill the already-provisioned dental workspace. History and future bookings
-- are relative to the first seed run in the facility's time zone. The
-- transaction and fixed lead appointment make reruns preserve demo edits.
DO $$
DECLARE
  facility constant uuid := 'd2500000-0000-0000-0000-000000000000';
  dentist constant uuid := 'd2500000-0000-0000-0000-000000000001';
  receptionist constant uuid := 'd2500000-0000-0000-0000-000000000002';
  administrator constant uuid := 'd2500000-0000-0000-0000-000000000003';
  patient_user constant uuid := 'd2500000-0000-0000-0000-000000000004';
  practitioner constant uuid := 'd2500000-0000-0000-0000-000000000020';
  chair constant uuid := 'd2500000-0000-0000-0000-000000000021';
  assistant constant uuid := 'd2500000-0000-0000-0000-000000000022';
  amina constant uuid := 'd2500000-0000-0000-0000-000000000101';
  sami constant uuid := 'd2500000-0000-0000-0000-000000000102';
  hira constant uuid := 'd2500000-0000-0000-0000-000000000103';
  bilal constant uuid := 'd2500000-0000-0000-0000-000000000104';
  zara constant uuid := 'd2500000-0000-0000-0000-000000000105';
  noman constant uuid := 'd2500000-0000-0000-0000-000000000106';
  fitting constant uuid := 'd2500000-0000-0000-0000-000000000111';
  amina_visit constant uuid := 'd2500000-0000-0000-0000-000000000121';
  noman_visit constant uuid := 'd2500000-0000-0000-0000-000000000122';
  prep_service constant uuid := 'd2500000-0000-0000-0000-000000000141';
  crown_service constant uuid := 'd2500000-0000-0000-0000-000000000142';
  clean_service constant uuid := 'd2500000-0000-0000-0000-000000000143';
  zone text := authz.facility_zone(facility);
  today date := (now() AT TIME ZONE zone)::date;
  -- Never put future fitting reservations on the demo dentist's Sunday off.
  next_open_day date := today + CASE WHEN extract(isodow FROM today) = 6 THEN 2 ELSE 1 END;
  previous_claims text := current_setting('request.jwt.claims', true);
  prep_stage uuid;
  crown_stage uuid;
  plan_id uuid;
  invoice_id uuid;
  paid_invoice_id uuid;
  stock_item uuid;
  purchase_id uuid;
  lab_case_id uuid;
  receipt jsonb;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('wumi:dental-demo:records'));
  IF EXISTS (SELECT 1 FROM public.appointments WHERE id = fitting AND organization_id = facility) THEN
    RETURN;
  END IF;

  INSERT INTO public.patients (id,user_id,app_id,given_name,family_name,gender,birth_date,managing_organization)
  SELECT id,user_id,authz.issue_app_id(),given_name,family_name,gender,birth_date,facility
  FROM (VALUES
    (amina,patient_user,'Amina Demo','Qureshi','female',DATE '1990-02-14'),
    (sami,NULL,'Sami Demo','Khan','male',DATE '1984-06-10'),
    (hira,NULL,'Hira Demo','Malik','female',DATE '1998-08-28'),
    (bilal,NULL,'Bilal Demo','Shah','male',DATE '1992-05-04'),
    (zara,NULL,'Zara Demo','Ali','female',DATE '1989-12-09'),
    (noman,NULL,'Noman Demo','Iqbal','male',DATE '1978-11-22')
  ) AS fixture(id,user_id,given_name,family_name,gender,birth_date)
  ON CONFLICT (id) DO NOTHING;

  -- All-zero region prefixes are synthetic. Store them through the same
  -- encrypted identifier path as the medical demo. No deliverable contacts.
  INSERT INTO public.patient_identifiers(patient_id,type,system,value_cipher,value_bidx)
  SELECT patient_id,'cnic','urn:pk:nadra:cnic',authz.encrypt_phi(cnic),authz.cnic_blind_index(cnic)
  FROM (VALUES
    (amina,'0000002500101'),(sami,'0000002500102'),(hira,'0000002500103'),
    (bilal,'0000002500104'),(zara,'0000002500105'),(noman,'0000002500106')
  ) AS fixture(patient_id,cnic)
  WHERE NOT EXISTS (SELECT 1 FROM public.patient_identifiers i
    WHERE i.patient_id = fixture.patient_id AND i.type = 'cnic');

  INSERT INTO public.service_catalog(id,organization_id,code,display,category,unit_price,currency)
  VALUES
    (prep_service,facility,'DEMO-DENT-CROWN-PREP','Crown preparation','procedure',4500,'PKR'),
    (crown_service,facility,'DEMO-DENT-CROWN-FIT','Crown fitting','procedure',12000,'PKR'),
    (clean_service,facility,'DEMO-DENT-CLEAN','Scaling and polishing','procedure',2500,'PKR')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.appointments (id,patient_id,organization_id,practitioner_id,status,start_time,end_time,timezone,description,booked_by_uid,cancellation_reason)
  SELECT id,patient_id,facility,practitioner,status,
    (day + slot) AT TIME ZONE zone,(day + slot + duration) AT TIME ZONE zone,zone,
    description,receptionist,cancellation_reason
  FROM (VALUES
    (fitting,amina,'booked',next_open_day,time '11:00',interval '30 min','Crown fitting',NULL),
    ('d2500000-0000-0000-0000-000000000112',sami,'arrived',today,time '09:00',interval '30 min','Scaling and polishing',NULL),
    ('d2500000-0000-0000-0000-000000000113',hira,'booked',today,time '10:00',interval '30 min','New patient examination',NULL),
    ('d2500000-0000-0000-0000-000000000114',bilal,'booked',next_open_day,time '09:30',interval '30 min','Restoration review',NULL),
    ('d2500000-0000-0000-0000-000000000115',zara,'noshow',today-2,time '11:00',interval '30 min','Recall examination',NULL),
    ('d2500000-0000-0000-0000-000000000116',noman,'fulfilled',today-3,time '10:00',interval '30 min','Scaling and polishing',NULL),
    ('d2500000-0000-0000-0000-000000000117',bilal,'cancelled',today-4,time '12:00',interval '30 min','Restoration review','rescheduled')
  ) AS fixture(id,patient_id,status,day,slot,duration,description,cancellation_reason);

  INSERT INTO public.dental_reservations(id,organization_id,practitioner_id,chair_id,assistant_id,occupied,active)
  SELECT a.id,facility,practitioner,chair,assistant,tstzrange(a.start_time,a.end_time,'[)'),
    a.status IN ('booked','arrived','fulfilled')
  FROM public.appointments a WHERE a.organization_id = facility AND a.id IN (
    fitting,'d2500000-0000-0000-0000-000000000112','d2500000-0000-0000-0000-000000000113',
    'd2500000-0000-0000-0000-000000000114','d2500000-0000-0000-0000-000000000115',
    'd2500000-0000-0000-0000-000000000116','d2500000-0000-0000-0000-000000000117');

  INSERT INTO public.encounters (id,patient_id,organization_id,practitioner_id,status,class_code,period_start,period_end,note_cipher,recorded_by)
  VALUES
    (amina_visit,amina,facility,practitioner,'in-progress','AMB',now()-interval '2 days',NULL,
     authz.encrypt_phi('Demo visit: crown preparation documented. Next appointment is the fitting.'),dentist),
    (noman_visit,noman,facility,practitioner,'finished','AMB',
     (today-3 + time '10:00') AT TIME ZONE zone,(today-3 + time '10:30') AT TIME ZONE zone,
     authz.encrypt_phi('Demo visit: routine cleaning completed. Follow-up discussed.'),dentist);

  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',dentist,'role','authenticated','aal','aal2')::text,true);
  PERFORM public.api_record_dental_chart_finding(facility,amina_visit,'16','whole','fractured','d2500000-0000-0000-0000-000000000151');
  PERFORM public.api_record_dental_chart_finding(facility,amina_visit,'36','occlusal','restored','d2500000-0000-0000-0000-000000000152');
  PERFORM public.api_record_dental_periodontal_measurement(facility,amina_visit,'16',ARRAY[2,3,3,2,3,4],'d2500000-0000-0000-0000-000000000153');

  plan_id := (public.api_create_dental_plan(facility,amina_visit,'Upper molar crown',
    'd2500000-0000-0000-0000-000000000154')->>'plan_id')::uuid;
  prep_stage := (public.api_create_dental_stage(facility,amina_visit,prep_service,'16','whole',today+14,
    'd2500000-0000-0000-0000-000000000155')->>'stage_id')::uuid;
  crown_stage := (public.api_create_dental_stage(facility,amina_visit,crown_service,'16','whole',today+180,
    'd2500000-0000-0000-0000-000000000156')->>'stage_id')::uuid;
  PERFORM public.api_link_dental_plan_stage(facility,amina_visit,prep_stage,plan_id,NULL);
  PERFORM public.api_link_dental_plan_stage(facility,amina_visit,crown_stage,plan_id,fitting);

  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',patient_user,'role','authenticated','aal','aal1')::text,true);
  PERFORM public.api_decide_dental_stage(facility,prep_stage,'approved');

  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',dentist,'role','authenticated','aal','aal2')::text,true);
  PERFORM public.api_complete_dental_stage(facility,prep_stage);

  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',receptionist,'role','authenticated','aal','aal2')::text,true);
  receipt := public.api_add_dental_waitlist(facility,zara,next_open_day);
  IF receipt->>'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Dental demo waitlist could not be seeded'; END IF;
  lab_case_id := (public.api_create_dental_lab_case(facility,fitting,'Demo Dental Lab','DEMO-CROWN-016',
    next_open_day + time '12:00','d2500000-0000-0000-0000-000000000157',crown_stage)->>'id')::uuid;
  PERFORM public.api_update_dental_lab_case(facility,lab_case_id,1,'dispatched');

  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',administrator,'role','authenticated','aal','aal2')::text,true);
  invoice_id := (public.api_bill_dental_stage(facility,prep_stage)->>'invoice_id')::uuid;
  PERFORM public.api_issue_invoice(invoice_id);
  PERFORM public.api_record_payment(invoice_id,2000,'cash',NULL,'d2500000-0000-0000-0000-000000000158');
  paid_invoice_id := (public.api_create_invoice(noman,facility,noman_visit)->>'id')::uuid;
  PERFORM public.api_add_invoice_line(paid_invoice_id,1,clean_service);
  PERFORM public.api_issue_invoice(paid_invoice_id);
  PERFORM public.api_record_payment(paid_invoice_id,2500,'cash',NULL,'d2500000-0000-0000-0000-000000000159');

  stock_item := (public.api_add_dental_stock_item(facility,'DEMO-GLOVES','Exam gloves','box',4)->>'item_id')::uuid;
  purchase_id := (public.api_create_dental_purchase(facility,stock_item,'Demo Dental Supplies','DEMO-PO-GLOVE',16,850)->>'purchase_id')::uuid;
  PERFORM public.api_receive_dental_stock(facility,purchase_id,'GLOVE-DEMO-1','DEMO-GLOVE-IN-1',today+180,16,'d2500000-0000-0000-0000-000000000161');
  stock_item := (public.api_add_dental_stock_item(facility,'DEMO-CEMENT','Temporary crown cement','kit',8)->>'item_id')::uuid;
  purchase_id := (public.api_create_dental_purchase(facility,stock_item,'Demo Dental Supplies','DEMO-PO-CEMENT',12,1750)->>'purchase_id')::uuid;
  PERFORM public.api_receive_dental_stock(facility,purchase_id,'CEMENT-DEMO-1','DEMO-CEMENT-IN-1',today+90,4,'d2500000-0000-0000-0000-000000000162');
  PERFORM public.api_record_dental_expense(facility,'external_lab','Demo Dental Lab','DEMO-LAB-EXP-016',today-1,3200);
  PERFORM set_config('request.jwt.claims',coalesce(previous_claims,''),true);
END;
$$;
COMMIT;
