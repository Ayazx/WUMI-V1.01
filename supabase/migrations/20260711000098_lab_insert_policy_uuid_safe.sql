-- Migration 098 (Phase 5 — fix a regression introduced by …0091 W-1) — the lab INSERT policy must not
-- CAST a non-uuid path segment.
--
-- REGRESSION (caught by write_storage_test.sql test 21a): …0091 re-scoped p_reports_object_insert_lab from
-- foldername[1] (the patient — ALWAYS a uuid on any reports path) to foldername[2] (the report id) via a
-- raw `((storage.foldername(name))[2])::uuid`. But the `reports` bucket ALSO holds NON-report objects whose
-- 2nd segment is NOT a uuid — the patient photo path is `<patient>/photo/<uuid>.jpg` (…0063 D4-09). For such
-- an object the `::uuid` cast raises 22P02, and because a policy-expression ERROR aborts the whole INSERT
-- (even when another PERMISSIVE policy — the consent-gated p_reports_object_insert — would allow it), a
-- legitimate patient photo upload broke.
--
-- FIX: gate the lab INSERT policy on a DEFINER helper authz.lab_can_insert_report_object(name) that extracts
-- the 2nd path segment, returns FALSE (no cast, no error) when it is absent or NOT uuid-shaped (a photo /
-- non-report object → the lab policy simply doesn't apply, leaving the consent policy to decide), and only
-- casts + calls authz.lab_holds_report when the segment IS a uuid. All W-1 behaviour is preserved (a lab may
-- INSERT only into its OWN report's <patient>/<report_uuid>/… folder; a cross-lab / malformed path → false).
--
-- Depends on: 091 (authz.lab_holds_report + the policy this replaces), 063 (the reports bucket + the
-- consent-gated p_reports_object_insert this composes with). Portable standard SQL (D-02): idempotent; no
-- secrets; no data migration; applies on top of …0097.

CREATE OR REPLACE FUNCTION authz.lab_can_insert_report_object(p_object_name text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_seg text;
BEGIN
  -- The server-minted lab report path is <patient>/<report_uuid>/<uuid>.<ext> (…0083 C5). Extract the 2nd
  -- segment (the report id). If it is absent, or NOT uuid-shaped (a photo path <patient>/photo/…, or any
  -- other non-report object in the reports bucket), the lab INSERT policy does NOT apply → return false
  -- WITHOUT casting (a raw ::uuid on a non-uuid segment would raise 22P02 and abort the whole INSERT, even
  -- for an object the consent-gated policy would allow — the regression this fixes).
  v_seg := (storage.foldername(p_object_name))[2];
  IF v_seg IS NULL
     OR v_seg !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  RETURN (SELECT authz.lab_holds_report(v_seg::uuid));
END;
$$;

REVOKE ALL ON FUNCTION authz.lab_can_insert_report_object(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.lab_can_insert_report_object(text) TO authenticated;

DROP POLICY IF EXISTS p_reports_object_insert_lab ON storage.objects;
CREATE POLICY p_reports_object_insert_lab ON storage.objects
  FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'reports'
    AND (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.lab_can_insert_report_object(name))
  );
