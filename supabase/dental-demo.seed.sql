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
  ('d2500000-0000-0000-0000-000000000003','dental.admin@wumihealth.dev','Demo Dental Admin')
) v(id,email,name)
ON CONFLICT (id) DO NOTHING;

INSERT INTO auth.identities (provider_id,user_id,identity_data,provider,last_sign_in_at,created_at,updated_at)
SELECT u.id::text,u.id,jsonb_build_object('sub',u.id::text,'email',u.email,'email_verified',true),
  'email',now(),now(),now()
FROM auth.users u WHERE u.id IN (
 'd2500000-0000-0000-0000-000000000001','d2500000-0000-0000-0000-000000000002','d2500000-0000-0000-0000-000000000003')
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
 ('d2500000-0000-0000-0000-000000000022','d2500000-0000-0000-0000-000000000000','assistant','Duty assistant')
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
COMMIT;
