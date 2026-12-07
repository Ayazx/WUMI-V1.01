BEGIN;
SELECT plan(2);

-- Every authz.* helper function referenced inside any RLS policy MUST have an EXPLICIT
-- EXECUTE grant to authenticated (not merely relying on PostgreSQL default PUBLIC execute,
-- which Supabase Cloud revokes on non-public schemas).
SELECT is(
  (
    WITH policy_funcs AS (
      SELECT DISTINCT (regexp_matches(COALESCE(qual, '') || ' ' || COALESCE(with_check, ''), 'authz\.([a-z0-9_]+)\(', 'g'))[1] AS fn_name
      FROM pg_policies
    )
    SELECT count(*)::int
    FROM policy_funcs pf
    JOIN pg_proc p ON p.proname = pf.fn_name
    JOIN pg_namespace n ON n.oid = p.pronamespace AND n.nspname = 'authz'
    WHERE NOT EXISTS (
      SELECT 1
      FROM unnest(COALESCE(p.proacl, ARRAY[]::aclitem[])) AS acl
      WHERE acl::text LIKE 'authenticated=%X%'
    )
  ),
  0,
  'Every authz.* function referenced in pg_policies has an explicit GRANT EXECUTE TO authenticated'
);

-- Verify authenticated can evaluate key patient & clinician RLS helper functions cleanly
SELECT ok(
  has_function_privilege('authenticated', 'authz.is_patient_self(uuid)', 'EXECUTE')
  AND has_function_privilege('authenticated', 'authz.is_patient_proxy(uuid)', 'EXECUTE')
  AND has_function_privilege('authenticated', 'authz.has_patient_access(uuid, text)', 'EXECUTE')
  AND has_function_privilege('authenticated', 'authz.provider_sees_appointment(uuid, uuid)', 'EXECUTE'),
  'authenticated holds EXECUTE on core patient/clinician RLS helpers'
);

SELECT * FROM finish();
ROLLBACK;
