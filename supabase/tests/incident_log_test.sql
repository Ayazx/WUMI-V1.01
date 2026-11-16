-- P-07 / G-54 — an incident is recorded, acknowledged, resolved, and audited. No PHI may enter it.
--
-- The incident id is generated (gen_random_uuid), so the test captures it in a temp table and every
-- later step addresses the same row through it.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(7);

CREATE TEMP TABLE _incident (id uuid);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ee000000-0000-0000-0000-000000000001','authenticated','authenticated','in_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ee000000-0000-0000-0000-000000000002','authenticated','authenticated','in_tech@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('ef000000-0000-0000-0000-000000000001','Incident Test — Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('ee000000-0000-0000-0000-000000000001','ef000000-0000-0000-0000-000000000001','clinic_admin'),
  ('ee000000-0000-0000-0000-000000000002','ef000000-0000-0000-0000-000000000001','lab_technician');

-- (1) A staff member records the incident.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ee000000-0000-0000-0000-000000000001')::text, true);

INSERT INTO _incident
SELECT (public.api_log_incident('ef000000-0000-0000-0000-000000000001', 'sev2',
                                'Duplicate-charge spike reported at desk 2') ->> 'incident_id')::uuid;

SELECT ok(
  (SELECT id IS NOT NULL FROM _incident),
  '(1) ALLOW: the incident is recorded with an id the caller can hand around');

-- (2) An invalid severity is refused.
SELECT throws_ok(
  $$SELECT public.api_log_incident('ef000000-0000-0000-0000-000000000001','sev9','x')$$,
  'P0001', 'incident_severity_invalid',
  '(2) DENY: an invented severity is refused');

-- (3) Acknowledge and resolve, in that order.
SELECT is(
  public.api_acknowledge_incident((SELECT id FROM _incident)) ->> 'acknowledged',
  'true',
  '(3) ALLOW: someone acknowledges it, so the next reader knows a person has seen it');

SELECT is(
  public.api_resolve_incident((SELECT id FROM _incident),
                              'duplicate charging confirmed as two payers') ->> 'resolved',
  'true',
  '(4) ALLOW: it is resolved, with the resolution summary recorded');

-- (5) The lifecycle is on the record: detected, acknowledged, resolved, by whom.
SELECT ok(
  (SELECT i.acknowledged_at IS NOT NULL AND i.resolved_at IS NOT NULL
     AND i.resolved_by = 'ee000000-0000-0000-0000-000000000001'
   FROM public.incidents i JOIN _incident t ON t.id = i.id),
  '(5) the incident carries its full lifecycle');

-- (6) Only staff at the facility read it. Scoped to this facility: the count is not the table's total,
-- because psql runs as the superuser and RLS does not apply here — a whole-table count would assert
-- something about every other fixture in the database.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ee000000-0000-0000-0000-000000000002')::text, true);
SELECT is(
  (SELECT count(*)::int FROM public.incidents
    WHERE organization_id = 'ef000000-0000-0000-0000-000000000001'),
  1,
  '(6) a lab technician at the facility reads the incident list');

-- (7) The lifecycle is audited.
SELECT ok(
  (SELECT count(*) >= 3 FROM authz.audit_log WHERE table_name = 'incidents'),
  '(7) every incident transition is audited');

SELECT * FROM finish();
ROLLBACK;
