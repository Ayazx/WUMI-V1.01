-- Explicit EXECUTE grants for authenticated on all authz.* RLS policy helper functions.
-- Local Postgres inherits PUBLIC execute by default, whereas hosted Supabase Cloud
-- strips PUBLIC execute on non-public schemas via ALTER DEFAULT PRIVILEGES.
-- RLS policies execute under the calling role (authenticated), so missing explicit
-- EXECUTE grants cause 42501 permission denied on SELECT/INSERT/UPDATE across
-- appointments, invoices, encounters, observations, lab orders, and prescriptions.

GRANT EXECUTE ON FUNCTION authz.can_edit_availability(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION authz.can_grant_availability_delegate(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION authz.can_read_report_object(text) TO authenticated;
GRANT EXECUTE ON FUNCTION authz.has_patient_access(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION authz.is_patient_proxy(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION authz.is_patient_self(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION authz.is_vault_blocked(text, uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION authz.lab_can_insert_report_object(text) TO authenticated;
GRANT EXECUTE ON FUNCTION authz.lab_can_read_report_object(text) TO authenticated;
GRANT EXECUTE ON FUNCTION authz.lab_sees_service_request(uuid, text, uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION authz.pharmacy_sees_medication_request(uuid, text, uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION authz.provider_sees_appointment(uuid, uuid) TO authenticated;
