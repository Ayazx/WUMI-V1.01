-- MASTER-006 / R1 — the CAS migrations added a 7th/9th argument, which created NEW function OIDs while
-- leaving the original, unguarded overloads granted. Any caller omitting p_base_version could bypass
-- compare-and-set. Named-argument callers resolve to the new function's DEFAULT 0, so dropping the old
-- signatures is safe for current clients and closes the mixed-version path.
drop function if exists public.api_grant_consent(uuid, text, uuid, uuid, text, text, timestamp with time zone);
drop function if exists public.api_revoke_consent(uuid);
drop function if exists public.api_add_my_asserted_fact(text, text, text, text, text, text);
drop function if exists public.api_update_my_asserted_fact(text, uuid, text, text);
drop function if exists public.api_delete_my_asserted_fact(text, uuid);
drop function if exists public.api_save_patient_identity(text, text, text, text, text, text, text, date);
