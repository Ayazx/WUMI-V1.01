-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-06 / G-18 + G-30 + G-35 — the read half, continued: the remaining client-callable `api_*` reads.
--
-- …168 wired the seven most expensive reads and fixed the coverage counter so it measures only what
-- `authenticated` can actually execute. It left 49 client-callable functions unwired: 97 others in the
-- detector's writing set are already covered by the table trigger of …158 and need no second charge.
--
-- Shape is exactly …168's: rename the original to `<name>_unbudgeted`, revoke its client grant, and put
-- a thin wrapper under the original name that charges a bucket and delegates. No body is retyped. The
-- wrapper's parameter names and defaults are copied from `pg_get_function_arguments()` in the catalog —
-- a guessed name (p_kinds instead of p_types, p_facility instead of p_facility_id) silently breaks every
-- named-argument caller, so nothing here is hand-spelled.
--
-- Every wrapper is VOLATILE, including the ones that delegate to a STABLE original: charging a bucket
-- INSERTs a counter row, and a function that writes cannot be STABLE (the G-87 lesson). Where the
-- original itself writes an audit row, that write stays inside the internal.
--
-- The ceilings are JUDGEMENT, not measurement. No clinic has used this system; there is no traffic to
-- fit a curve to. Each is high enough that a person doing their job never sees it and low enough that a
-- loop cannot walk the database. They are written down in docs/operations/LIMITS.md with this caveat.
--
-- Three functions are deliberately NOT wrapped and are pinned with reasons in …179: the two pre-auth
-- auth-attempt writers already carry a per-email rolling lockout in authz.auth_attempts, and the public
-- specialty catalogue has no auth.uid() to key a user budget on. No role is exempt — a super_admin has
-- an auth.uid() like anyone else and is charged on every function below.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- ── api_has_permission ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_has_permission(p_permission text, p_facility_id uuid) rename to api_has_permission_unbudgeted;
revoke all on function public.api_has_permission_unbudgeted(p_permission text, p_facility_id uuid) from public, anon, authenticated;

create or replace function public.api_has_permission(p_permission text, p_facility_id uuid DEFAULT NULL::uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 2000/h: the permission predicate runs on nearly every screen render; 33/min leaves a loop no room but no clinician short.
  perform authz.rate_limit('perm_check', 2000, 3600);
  return public.api_has_permission_unbudgeted(p_permission, p_facility_id);
end;
$$;

revoke all on function public.api_has_permission(p_permission text, p_facility_id uuid) from public, anon;
grant execute on function public.api_has_permission(p_permission text, p_facility_id uuid) to authenticated;

-- ── api_get_user_role ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_user_role(p_facility_id uuid) rename to api_get_user_role_unbudgeted;
revoke all on function public.api_get_user_role_unbudgeted(p_facility_id uuid) from public, anon, authenticated;

create or replace function public.api_get_user_role(p_facility_id uuid DEFAULT NULL::uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 2000/h: a cheap role lookup made on every navigation.
  perform authz.rate_limit('perm_check', 2000, 3600);
  return public.api_get_user_role_unbudgeted(p_facility_id);
end;
$$;

revoke all on function public.api_get_user_role(p_facility_id uuid) from public, anon;
grant execute on function public.api_get_user_role(p_facility_id uuid) to authenticated;

-- ── api_record_security_event ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_record_security_event(p_event_type text, p_metadata jsonb) rename to api_record_security_event_unbudgeted;
revoke all on function public.api_record_security_event_unbudgeted(p_event_type text, p_metadata jsonb) from public, anon, authenticated;

create or replace function public.api_record_security_event(p_event_type text, p_metadata jsonb DEFAULT NULL::jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: a security-event write; also counted by the write trigger.
  perform authz.rate_limit('staff_state_change', 300, 3600);
  return public.api_record_security_event_unbudgeted(p_event_type, p_metadata);
end;
$$;

revoke all on function public.api_record_security_event(p_event_type text, p_metadata jsonb) from public, anon;
grant execute on function public.api_record_security_event(p_event_type text, p_metadata jsonb) to authenticated;

-- ── api_get_perm_version ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_perm_version() rename to api_get_perm_version_unbudgeted;
revoke all on function public.api_get_perm_version_unbudgeted() from public, anon, authenticated;

create or replace function public.api_get_perm_version()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 2000/h: a one-column lookup used to invalidate a client permission cache.
  perform authz.rate_limit('perm_check', 2000, 3600);
  return public.api_get_perm_version_unbudgeted();
end;
$$;

revoke all on function public.api_get_perm_version() from public, anon;
grant execute on function public.api_get_perm_version() to authenticated;

-- ── api_admin_set_override ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_admin_set_override(p_target_user_id uuid, p_permission text, p_effect text, p_facility_id uuid) rename to api_admin_set_override_unbudgeted;
revoke all on function public.api_admin_set_override_unbudgeted(p_target_user_id uuid, p_permission text, p_effect text, p_facility_id uuid) from public, anon, authenticated;

create or replace function public.api_admin_set_override(p_target_user_id uuid, p_permission text, p_effect text, p_facility_id uuid DEFAULT NULL::uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: a permission override write; also carries its own write audit.
  perform authz.rate_limit('staff_state_change', 300, 3600);
  perform public.api_admin_set_override_unbudgeted(p_target_user_id, p_permission, p_effect, p_facility_id);
  return;
end;
$$;

revoke all on function public.api_admin_set_override(p_target_user_id uuid, p_permission text, p_effect text, p_facility_id uuid) from public, anon;
grant execute on function public.api_admin_set_override(p_target_user_id uuid, p_permission text, p_effect text, p_facility_id uuid) to authenticated;

-- ── api_verify_password ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_verify_password(p_password text) rename to api_verify_password_unbudgeted;
revoke all on function public.api_verify_password_unbudgeted(p_password text) from public, anon, authenticated;

create or replace function public.api_verify_password(p_password text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 60/h: a step-up confirmation a person performs a handful of times a day.
  perform authz.rate_limit('auth_stepup', 60, 3600);
  return public.api_verify_password_unbudgeted(p_password);
end;
$$;

revoke all on function public.api_verify_password(p_password text) from public, anon;
grant execute on function public.api_verify_password(p_password text) to authenticated;

-- ── api_get_permission_catalog ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_permission_catalog() rename to api_get_permission_catalog_unbudgeted;
revoke all on function public.api_get_permission_catalog_unbudgeted() from public, anon, authenticated;

create or replace function public.api_get_permission_catalog()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: a two-table catalogue, read on sign-in and after a permission change.
  perform authz.rate_limit('perm_catalog', 300, 3600);
  return public.api_get_permission_catalog_unbudgeted();
end;
$$;

revoke all on function public.api_get_permission_catalog() from public, anon;
grant execute on function public.api_get_permission_catalog() to authenticated;

-- ── api_list_admin_users ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_list_admin_users() rename to api_list_admin_users_unbudgeted;
revoke all on function public.api_list_admin_users_unbudgeted() from public, anon, authenticated;

create or replace function public.api_list_admin_users()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: the staff roster with its override detail; expensive to assemble.
  perform authz.rate_limit('perm_catalog', 300, 3600);
  return public.api_list_admin_users_unbudgeted();
end;
$$;

revoke all on function public.api_list_admin_users() from public, anon;
grant execute on function public.api_list_admin_users() to authenticated;

-- ── api_revoke_consent ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_revoke_consent(p_consent_id uuid) rename to api_revoke_consent_unbudgeted;
revoke all on function public.api_revoke_consent_unbudgeted(p_consent_id uuid) from public, anon, authenticated;

create or replace function public.api_revoke_consent(p_consent_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: a consent state change; also counted by the write trigger.
  perform authz.rate_limit('staff_state_change', 300, 3600);
  perform public.api_revoke_consent_unbudgeted(p_consent_id);
  return;
end;
$$;

revoke all on function public.api_revoke_consent(p_consent_id uuid) from public, anon;
grant execute on function public.api_revoke_consent(p_consent_id uuid) to authenticated;

-- ── api_resolve_card_token ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_resolve_card_token(p_card_token text) rename to api_resolve_card_token_unbudgeted;
revoke all on function public.api_resolve_card_token_unbudgeted(p_card_token text) from public, anon, authenticated;

create or replace function public.api_resolve_card_token(p_card_token text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: a card scan resolves through a chart read; charged here as well.
  perform authz.rate_limit('clinical_read', 600, 3600);
  return public.api_resolve_card_token_unbudgeted(p_card_token);
end;
$$;

revoke all on function public.api_resolve_card_token(p_card_token text) from public, anon;
grant execute on function public.api_resolve_card_token(p_card_token text) to authenticated;

-- ── api_list_my_consents ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_list_my_consents() rename to api_list_my_consents_unbudgeted;
revoke all on function public.api_list_my_consents_unbudgeted() from public, anon, authenticated;

create or replace function public.api_list_my_consents()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: the patient's own consent list.
  perform authz.rate_limit('patient_self_read', 300, 3600);
  return public.api_list_my_consents_unbudgeted();
end;
$$;

revoke all on function public.api_list_my_consents() from public, anon;
grant execute on function public.api_list_my_consents() to authenticated;

-- ── api_approve_consent_request ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_approve_consent_request(p_consent_id uuid) rename to api_approve_consent_request_unbudgeted;
revoke all on function public.api_approve_consent_request_unbudgeted(p_consent_id uuid) from public, anon, authenticated;

create or replace function public.api_approve_consent_request(p_consent_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: a consent state change; also counted by the write trigger.
  perform authz.rate_limit('staff_state_change', 300, 3600);
  perform public.api_approve_consent_request_unbudgeted(p_consent_id);
  return;
end;
$$;

revoke all on function public.api_approve_consent_request(p_consent_id uuid) from public, anon;
grant execute on function public.api_approve_consent_request(p_consent_id uuid) to authenticated;

-- ── api_get_my_medical_info ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_my_medical_info() rename to api_get_my_medical_info_unbudgeted;
revoke all on function public.api_get_my_medical_info_unbudgeted() from public, anon, authenticated;

create or replace function public.api_get_my_medical_info()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: the patient's whole allergy/condition/observation set; costly and personal.
  perform authz.rate_limit('patient_self_read', 300, 3600);
  return public.api_get_my_medical_info_unbudgeted();
end;
$$;

revoke all on function public.api_get_my_medical_info() from public, anon;
grant execute on function public.api_get_my_medical_info() to authenticated;

-- ── api_get_my_trend_series ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_my_trend_series(p_code text, p_unit text) rename to api_get_my_trend_series_unbudgeted;
revoke all on function public.api_get_my_trend_series_unbudgeted(p_code text, p_unit text) from public, anon, authenticated;

create or replace function public.api_get_my_trend_series(p_code text, p_unit text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: a full time series for one metric.
  perform authz.rate_limit('patient_self_read', 300, 3600);
  return public.api_get_my_trend_series_unbudgeted(p_code, p_unit);
end;
$$;

revoke all on function public.api_get_my_trend_series(p_code text, p_unit text) from public, anon;
grant execute on function public.api_get_my_trend_series(p_code text, p_unit text) to authenticated;

-- ── api_get_my_access_history ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_my_access_history(p_limit integer, p_offset integer, p_type text) rename to api_get_my_access_history_unbudgeted;
revoke all on function public.api_get_my_access_history_unbudgeted(p_limit integer, p_offset integer, p_type text) from public, anon, authenticated;

create or replace function public.api_get_my_access_history(p_limit integer DEFAULT 50, p_offset integer DEFAULT 0, p_type text DEFAULT NULL::text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: a join over the audit receipt feed; personal but bounded.
  perform authz.rate_limit('patient_self_read', 300, 3600);
  return public.api_get_my_access_history_unbudgeted(p_limit, p_offset, p_type);
end;
$$;

revoke all on function public.api_get_my_access_history(p_limit integer, p_offset integer, p_type text) from public, anon;
grant execute on function public.api_get_my_access_history(p_limit integer, p_offset integer, p_type text) to authenticated;

-- ── api_has_vault_pin ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_has_vault_pin() rename to api_has_vault_pin_unbudgeted;
revoke all on function public.api_has_vault_pin_unbudgeted() from public, anon, authenticated;

create or replace function public.api_has_vault_pin()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 2000/h: a boolean existence check made before each vault read.
  perform authz.rate_limit('perm_check', 2000, 3600);
  return public.api_has_vault_pin_unbudgeted();
end;
$$;

revoke all on function public.api_has_vault_pin() from public, anon;
grant execute on function public.api_has_vault_pin() to authenticated;

-- ── api_resolve_provider_badge ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_resolve_provider_badge(p_token text) rename to api_resolve_provider_badge_unbudgeted;
revoke all on function public.api_resolve_provider_badge_unbudgeted(p_token text) from public, anon, authenticated;

create or replace function public.api_resolve_provider_badge(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: a badge scan; a queue of scans is still bounded.
  perform authz.rate_limit('clinical_read', 600, 3600);
  return public.api_resolve_provider_badge_unbudgeted(p_token);
end;
$$;

revoke all on function public.api_resolve_provider_badge(p_token text) from public, anon;
grant execute on function public.api_resolve_provider_badge(p_token text) to authenticated;

-- ── api_list_encounter_attachments ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_list_encounter_attachments(p_encounter_id uuid) rename to api_list_encounter_attachments_unbudgeted;
revoke all on function public.api_list_encounter_attachments_unbudgeted(p_encounter_id uuid) from public, anon, authenticated;

create or replace function public.api_list_encounter_attachments(p_encounter_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: the attachment manifest for one visit.
  perform authz.rate_limit('clinical_read', 600, 3600);
  return public.api_list_encounter_attachments_unbudgeted(p_encounter_id);
end;
$$;

revoke all on function public.api_list_encounter_attachments(p_encounter_id uuid) from public, anon;
grant execute on function public.api_list_encounter_attachments(p_encounter_id uuid) to authenticated;

-- ── api_get_lab_inbox ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_lab_inbox(p_limit integer, p_offset integer) rename to api_get_lab_inbox_unbudgeted;
revoke all on function public.api_get_lab_inbox_unbudgeted(p_limit integer, p_offset integer) from public, anon, authenticated;

create or replace function public.api_get_lab_inbox(p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: the masked pharmacy_inbox-style lab worklist a technician pages through.
  perform authz.rate_limit('staff_inbox', 600, 3600);
  return public.api_get_lab_inbox_unbudgeted(p_limit, p_offset);
end;
$$;

revoke all on function public.api_get_lab_inbox(p_limit integer, p_offset integer) from public, anon;
grant execute on function public.api_get_lab_inbox(p_limit integer, p_offset integer) to authenticated;

-- ── api_list_my_notifications ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_list_my_notifications(p_limit integer, p_offset integer) rename to api_list_my_notifications_unbudgeted;
revoke all on function public.api_list_my_notifications_unbudgeted(p_limit integer, p_offset integer) from public, anon, authenticated;

create or replace function public.api_list_my_notifications(p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: a paged inbox the app refreshes on a poll.
  perform authz.rate_limit('patient_self_read', 300, 3600);
  return public.api_list_my_notifications_unbudgeted(p_limit, p_offset);
end;
$$;

revoke all on function public.api_list_my_notifications(p_limit integer, p_offset integer) from public, anon;
grant execute on function public.api_list_my_notifications(p_limit integer, p_offset integer) to authenticated;

-- ── api_accept_service_request ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_accept_service_request(p_service_request_id uuid, p_organization_id uuid) rename to api_accept_service_request_unbudgeted;
revoke all on function public.api_accept_service_request_unbudgeted(p_service_request_id uuid, p_organization_id uuid) from public, anon, authenticated;

create or replace function public.api_accept_service_request(p_service_request_id uuid, p_organization_id uuid DEFAULT NULL::uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: a first-writer-wins claim; also counted by the write trigger.
  perform authz.rate_limit('staff_state_change', 300, 3600);
  return public.api_accept_service_request_unbudgeted(p_service_request_id, p_organization_id);
end;
$$;

revoke all on function public.api_accept_service_request(p_service_request_id uuid, p_organization_id uuid) from public, anon;
grant execute on function public.api_accept_service_request(p_service_request_id uuid, p_organization_id uuid) to authenticated;

-- ── api_list_lab_facilities ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_list_lab_facilities() rename to api_list_lab_facilities_unbudgeted;
revoke all on function public.api_list_lab_facilities_unbudgeted() from public, anon, authenticated;

create or replace function public.api_list_lab_facilities()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: a small active-lab directory.
  perform authz.rate_limit('staff_inbox', 600, 3600);
  return public.api_list_lab_facilities_unbudgeted();
end;
$$;

revoke all on function public.api_list_lab_facilities() from public, anon;
grant execute on function public.api_list_lab_facilities() to authenticated;

-- ── api_get_lab_results ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_lab_results(p_status_filter text, p_search text, p_limit integer, p_offset integer) rename to api_get_lab_results_unbudgeted;
revoke all on function public.api_get_lab_results_unbudgeted(p_status_filter text, p_search text, p_limit integer, p_offset integer) from public, anon, authenticated;

create or replace function public.api_get_lab_results(p_status_filter text DEFAULT NULL::text, p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: the lab results list with filters and pagination.
  perform authz.rate_limit('staff_inbox', 600, 3600);
  return public.api_get_lab_results_unbudgeted(p_status_filter, p_search, p_limit, p_offset);
end;
$$;

revoke all on function public.api_get_lab_results(p_status_filter text, p_search text, p_limit integer, p_offset integer) from public, anon;
grant execute on function public.api_get_lab_results(p_status_filter text, p_search text, p_limit integer, p_offset integer) to authenticated;

-- ── api_get_lab_result_draft ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_lab_result_draft(p_diagnostic_report_id uuid) rename to api_get_lab_result_draft_unbudgeted;
revoke all on function public.api_get_lab_result_draft_unbudgeted(p_diagnostic_report_id uuid) from public, anon, authenticated;

create or replace function public.api_get_lab_result_draft(p_diagnostic_report_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: one report draft rehydrated into the results grid.
  perform authz.rate_limit('staff_inbox', 600, 3600);
  return public.api_get_lab_result_draft_unbudgeted(p_diagnostic_report_id);
end;
$$;

revoke all on function public.api_get_lab_result_draft(p_diagnostic_report_id uuid) from public, anon;
grant execute on function public.api_get_lab_result_draft(p_diagnostic_report_id uuid) to authenticated;

-- ── api_get_lab_specimen ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_lab_specimen(p_service_request_id uuid) rename to api_get_lab_specimen_unbudgeted;
revoke all on function public.api_get_lab_specimen_unbudgeted(p_service_request_id uuid) from public, anon, authenticated;

create or replace function public.api_get_lab_specimen(p_service_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: the specimen note and draft for one order.
  perform authz.rate_limit('staff_inbox', 600, 3600);
  return public.api_get_lab_specimen_unbudgeted(p_service_request_id);
end;
$$;

revoke all on function public.api_get_lab_specimen(p_service_request_id uuid) from public, anon;
grant execute on function public.api_get_lab_specimen(p_service_request_id uuid) to authenticated;

-- ── api_get_pharmacy_inbox ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_pharmacy_inbox(p_limit integer, p_offset integer) rename to api_get_pharmacy_inbox_unbudgeted;
revoke all on function public.api_get_pharmacy_inbox_unbudgeted(p_limit integer, p_offset integer) from public, anon, authenticated;

create or replace function public.api_get_pharmacy_inbox(p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: the masked pharmacy_inbox_feed worklist a pharmacist pages through.
  perform authz.rate_limit('staff_inbox', 600, 3600);
  return public.api_get_pharmacy_inbox_unbudgeted(p_limit, p_offset);
end;
$$;

revoke all on function public.api_get_pharmacy_inbox(p_limit integer, p_offset integer) from public, anon;
grant execute on function public.api_get_pharmacy_inbox(p_limit integer, p_offset integer) to authenticated;

-- ── api_accept_medication_request ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_accept_medication_request(p_medication_request_id uuid, p_organization_id uuid) rename to api_accept_medication_request_unbudgeted;
revoke all on function public.api_accept_medication_request_unbudgeted(p_medication_request_id uuid, p_organization_id uuid) from public, anon, authenticated;

create or replace function public.api_accept_medication_request(p_medication_request_id uuid, p_organization_id uuid DEFAULT NULL::uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: the atomic claim whose UPDATE keeps `accepted_by IS NULL`; also counted by the write trigger.
  perform authz.rate_limit('staff_state_change', 300, 3600);
  return public.api_accept_medication_request_unbudgeted(p_medication_request_id, p_organization_id);
end;
$$;

revoke all on function public.api_accept_medication_request(p_medication_request_id uuid, p_organization_id uuid) from public, anon;
grant execute on function public.api_accept_medication_request(p_medication_request_id uuid, p_organization_id uuid) to authenticated;

-- ── api_get_pharmacy_prescriptions ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_pharmacy_prescriptions(p_filter text, p_search text, p_limit integer, p_offset integer) rename to api_get_pharmacy_prescriptions_unbudgeted;
revoke all on function public.api_get_pharmacy_prescriptions_unbudgeted(p_filter text, p_search text, p_limit integer, p_offset integer) from public, anon, authenticated;

create or replace function public.api_get_pharmacy_prescriptions(p_filter text DEFAULT NULL::text, p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: the filtered/paged prescription list a pharmacist works from.
  perform authz.rate_limit('staff_inbox', 600, 3600);
  return public.api_get_pharmacy_prescriptions_unbudgeted(p_filter, p_search, p_limit, p_offset);
end;
$$;

revoke all on function public.api_get_pharmacy_prescriptions(p_filter text, p_search text, p_limit integer, p_offset integer) from public, anon;
grant execute on function public.api_get_pharmacy_prescriptions(p_filter text, p_search text, p_limit integer, p_offset integer) to authenticated;

-- ── api_get_dispense_draft ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_dispense_draft(p_medication_request_id uuid) rename to api_get_dispense_draft_unbudgeted;
revoke all on function public.api_get_dispense_draft_unbudgeted(p_medication_request_id uuid) from public, anon, authenticated;

create or replace function public.api_get_dispense_draft(p_medication_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: the fill state recomputed for one prescription.
  perform authz.rate_limit('staff_inbox', 600, 3600);
  return public.api_get_dispense_draft_unbudgeted(p_medication_request_id);
end;
$$;

revoke all on function public.api_get_dispense_draft(p_medication_request_id uuid) from public, anon;
grant execute on function public.api_get_dispense_draft(p_medication_request_id uuid) to authenticated;

-- ── api_list_pharmacy_facilities ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_list_pharmacy_facilities() rename to api_list_pharmacy_facilities_unbudgeted;
revoke all on function public.api_list_pharmacy_facilities_unbudgeted() from public, anon, authenticated;

create or replace function public.api_list_pharmacy_facilities()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: a small active-pharmacy directory.
  perform authz.rate_limit('staff_inbox', 600, 3600);
  return public.api_list_pharmacy_facilities_unbudgeted();
end;
$$;

revoke all on function public.api_list_pharmacy_facilities() from public, anon;
grant execute on function public.api_list_pharmacy_facilities() to authenticated;

-- ── api_list_booking_subjects ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_list_booking_subjects() rename to api_list_booking_subjects_unbudgeted;
revoke all on function public.api_list_booking_subjects_unbudgeted() from public, anon, authenticated;

create or replace function public.api_list_booking_subjects()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: the self-plus-dependents picker shown when booking.
  perform authz.rate_limit('patient_self_read', 300, 3600);
  return public.api_list_booking_subjects_unbudgeted();
end;
$$;

revoke all on function public.api_list_booking_subjects() from public, anon;
grant execute on function public.api_list_booking_subjects() to authenticated;

-- ── api_get_appointment_labels ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_appointment_labels(p_appointment_ids uuid[]) rename to api_get_appointment_labels_unbudgeted;
revoke all on function public.api_get_appointment_labels_unbudgeted(p_appointment_ids uuid[]) from public, anon, authenticated;

create or replace function public.api_get_appointment_labels(p_appointment_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: labels for up to 200 appointment ids, bounded in the body.
  perform authz.rate_limit('scheduling_read', 600, 3600);
  return public.api_get_appointment_labels_unbudgeted(p_appointment_ids);
end;
$$;

revoke all on function public.api_get_appointment_labels(p_appointment_ids uuid[]) from public, anon;
grant execute on function public.api_get_appointment_labels(p_appointment_ids uuid[]) to authenticated;

-- ── api_get_availability_editor ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_availability_editor(p_practitioner_id uuid, p_organization_id uuid) rename to api_get_availability_editor_unbudgeted;
revoke all on function public.api_get_availability_editor_unbudgeted(p_practitioner_id uuid, p_organization_id uuid) from public, anon, authenticated;

create or replace function public.api_get_availability_editor(p_practitioner_id uuid, p_organization_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: a week of availability, overrides and delegates for one practitioner.
  perform authz.rate_limit('scheduling_read', 600, 3600);
  return public.api_get_availability_editor_unbudgeted(p_practitioner_id, p_organization_id);
end;
$$;

revoke all on function public.api_get_availability_editor(p_practitioner_id uuid, p_organization_id uuid) from public, anon;
grant execute on function public.api_get_availability_editor(p_practitioner_id uuid, p_organization_id uuid) to authenticated;

-- ── api_get_closed_days ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_closed_days(p_practitioner_id uuid, p_organization_id uuid, p_from date, p_to date) rename to api_get_closed_days_unbudgeted;
revoke all on function public.api_get_closed_days_unbudgeted(p_practitioner_id uuid, p_organization_id uuid, p_from date, p_to date) from public, anon, authenticated;

create or replace function public.api_get_closed_days(p_practitioner_id uuid, p_organization_id uuid, p_from date, p_to date)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: a bounded date-range read for one practitioner.
  perform authz.rate_limit('scheduling_read', 600, 3600);
  return public.api_get_closed_days_unbudgeted(p_practitioner_id, p_organization_id, p_from, p_to);
end;
$$;

revoke all on function public.api_get_closed_days(p_practitioner_id uuid, p_organization_id uuid, p_from date, p_to date) from public, anon;
grant execute on function public.api_get_closed_days(p_practitioner_id uuid, p_organization_id uuid, p_from date, p_to date) to authenticated;

-- ── api_list_service_catalog ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_list_service_catalog(p_organization_id uuid) rename to api_list_service_catalog_unbudgeted;
revoke all on function public.api_list_service_catalog_unbudgeted(p_organization_id uuid) from public, anon, authenticated;

create or replace function public.api_list_service_catalog(p_organization_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: the active service/price list for one facility.
  perform authz.rate_limit('ops_read', 600, 3600);
  return public.api_list_service_catalog_unbudgeted(p_organization_id);
end;
$$;

revoke all on function public.api_list_service_catalog(p_organization_id uuid) from public, anon;
grant execute on function public.api_list_service_catalog(p_organization_id uuid) to authenticated;

-- ── api_find_patient_for_merge ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_find_patient_for_merge(p_app_id text) rename to api_find_patient_for_merge_unbudgeted;
revoke all on function public.api_find_patient_for_merge_unbudgeted(p_app_id text) from public, anon, authenticated;

create or replace function public.api_find_patient_for_merge(p_app_id text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: a demographics-only merge search.
  perform authz.rate_limit('clinical_read', 600, 3600);
  return public.api_find_patient_for_merge_unbudgeted(p_app_id);
end;
$$;

revoke all on function public.api_find_patient_for_merge(p_app_id text) from public, anon;
grant execute on function public.api_find_patient_for_merge(p_app_id text) to authenticated;

-- ── api_get_access_matrix ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_access_matrix(p_facility_id uuid) rename to api_get_access_matrix_unbudgeted;
revoke all on function public.api_get_access_matrix_unbudgeted(p_facility_id uuid) from public, anon, authenticated;

create or replace function public.api_get_access_matrix(p_facility_id uuid)
returns TABLE(role text, permission text)
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: the full role x permission matrix; an admin screen, not a per-row call.
  perform authz.rate_limit('perm_catalog', 300, 3600);
  return query select * from public.api_get_access_matrix_unbudgeted(p_facility_id);
end;
$$;

revoke all on function public.api_get_access_matrix(p_facility_id uuid) from public, anon;
grant execute on function public.api_get_access_matrix(p_facility_id uuid) to authenticated;

-- ── api_get_user_permissions ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_user_permissions(p_user_id uuid, p_facility_id uuid) rename to api_get_user_permissions_unbudgeted;
revoke all on function public.api_get_user_permissions_unbudgeted(p_user_id uuid, p_facility_id uuid) from public, anon, authenticated;

create or replace function public.api_get_user_permissions(p_user_id uuid, p_facility_id uuid)
returns TABLE(permission text, granted boolean, source text)
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: the resolved permission list for one user at one facility.
  perform authz.rate_limit('perm_catalog', 300, 3600);
  return query select * from public.api_get_user_permissions_unbudgeted(p_user_id, p_facility_id);
end;
$$;

revoke all on function public.api_get_user_permissions(p_user_id uuid, p_facility_id uuid) from public, anon;
grant execute on function public.api_get_user_permissions(p_user_id uuid, p_facility_id uuid) to authenticated;

-- ── api_list_my_sessions ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_list_my_sessions() rename to api_list_my_sessions_unbudgeted;
revoke all on function public.api_list_my_sessions_unbudgeted() from public, anon, authenticated;

create or replace function public.api_list_my_sessions()
returns TABLE(session_id uuid, created_at timestamp with time zone, refreshed_at timestamp without time zone, not_after timestamp with time zone, user_agent text, ip inet, is_current boolean)
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: the sign-out-everywhere list, opened rarely.
  perform authz.rate_limit('patient_self_read', 300, 3600);
  return query select * from public.api_list_my_sessions_unbudgeted();
end;
$$;

revoke all on function public.api_list_my_sessions() from public, anon;
grant execute on function public.api_list_my_sessions() to authenticated;

-- ── api_get_encounter_visit ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_encounter_visit(p_encounter_id uuid) rename to api_get_encounter_visit_unbudgeted;
revoke all on function public.api_get_encounter_visit_unbudgeted(p_encounter_id uuid) from public, anon, authenticated;

create or replace function public.api_get_encounter_visit(p_encounter_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: one signed visit with its observations and addenda.
  perform authz.rate_limit('clinical_read', 600, 3600);
  return public.api_get_encounter_visit_unbudgeted(p_encounter_id);
end;
$$;

revoke all on function public.api_get_encounter_visit(p_encounter_id uuid) from public, anon;
grant execute on function public.api_get_encounter_visit(p_encounter_id uuid) to authenticated;

-- ── api_list_merged_into ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_list_merged_into(p_patient_id uuid) rename to api_list_merged_into_unbudgeted;
revoke all on function public.api_list_merged_into_unbudgeted(p_patient_id uuid) from public, anon, authenticated;

create or replace function public.api_list_merged_into(p_patient_id uuid)
returns TABLE(merged_id uuid, app_id text, given_name text, family_name text, merged_at timestamp with time zone, merge_reason text, merged_by uuid, encounter_count integer)
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: the merge children of one chart.
  perform authz.rate_limit('clinical_read', 600, 3600);
  return query select * from public.api_list_merged_into_unbudgeted(p_patient_id);
end;
$$;

revoke all on function public.api_list_merged_into(p_patient_id uuid) from public, anon;
grant execute on function public.api_list_merged_into(p_patient_id uuid) to authenticated;

-- ── api_get_lineage ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_lineage(p_target_table text, p_target_row uuid) rename to api_get_lineage_unbudgeted;
revoke all on function public.api_get_lineage_unbudgeted(p_target_table text, p_target_row uuid) from public, anon, authenticated;

create or replace function public.api_get_lineage(p_target_table text, p_target_row uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: a recursive provenance walk over one record chain.
  perform authz.rate_limit('clinical_read', 600, 3600);
  return public.api_get_lineage_unbudgeted(p_target_table, p_target_row);
end;
$$;

revoke all on function public.api_get_lineage(p_target_table text, p_target_row uuid) from public, anon;
grant execute on function public.api_get_lineage(p_target_table text, p_target_row uuid) to authenticated;

-- ── api_list_processors ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_list_processors() rename to api_list_processors_unbudgeted;
revoke all on function public.api_list_processors_unbudgeted() from public, anon, authenticated;

create or replace function public.api_list_processors()
returns TABLE(name text, role text, data_processed text, data_location text, contract_status text, retention_note text, verified_at timestamp with time zone)
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300/h: a small static register with no patient data.
  perform authz.rate_limit('perm_catalog', 300, 3600);
  return query select * from public.api_list_processors_unbudgeted();
end;
$$;

revoke all on function public.api_list_processors() from public, anon;
grant execute on function public.api_list_processors() to authenticated;

-- ── api_get_facility_state ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_get_facility_state(p_organization_id uuid) rename to api_get_facility_state_unbudgeted;
revoke all on function public.api_get_facility_state_unbudgeted(p_organization_id uuid) from public, anon, authenticated;

create or replace function public.api_get_facility_state(p_organization_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: the freeze state of one facility; read on every desk load.
  perform authz.rate_limit('ops_read', 600, 3600);
  return public.api_get_facility_state_unbudgeted(p_organization_id);
end;
$$;

revoke all on function public.api_get_facility_state(p_organization_id uuid) from public, anon;
grant execute on function public.api_get_facility_state(p_organization_id uuid) to authenticated;

-- ── api_list_incidents ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_list_incidents(p_organization_id uuid, p_open_only boolean) rename to api_list_incidents_unbudgeted;
revoke all on function public.api_list_incidents_unbudgeted(p_organization_id uuid, p_open_only boolean) from public, anon, authenticated;

create or replace function public.api_list_incidents(p_organization_id uuid, p_open_only boolean DEFAULT true)
returns TABLE(id uuid, severity text, title text, detected_at timestamp with time zone, acknowledged_at timestamp with time zone, resolved_at timestamp with time zone, resolved_by uuid, summary text)
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: the incident list on the operations desk.
  perform authz.rate_limit('ops_read', 600, 3600);
  return query select * from public.api_list_incidents_unbudgeted(p_organization_id, p_open_only);
end;
$$;

revoke all on function public.api_list_incidents(p_organization_id uuid, p_open_only boolean) from public, anon;
grant execute on function public.api_list_incidents(p_organization_id uuid, p_open_only boolean) to authenticated;

-- ── api_list_identity_services ─────────────────────────────────────────────────────────────────────────────────
alter function public.api_list_identity_services(p_organization_id uuid) rename to api_list_identity_services_unbudgeted;
revoke all on function public.api_list_identity_services_unbudgeted(p_organization_id uuid) from public, anon, authenticated;

create or replace function public.api_list_identity_services(p_organization_id uuid)
returns TABLE(service_code text, provider_code text, provider_name text, service_status text, provider_status text, usable boolean)
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600/h: which identity providers are enabled at one facility.
  perform authz.rate_limit('ops_read', 600, 3600);
  return query select * from public.api_list_identity_services_unbudgeted(p_organization_id);
end;
$$;

revoke all on function public.api_list_identity_services(p_organization_id uuid) from public, anon;
grant execute on function public.api_list_identity_services(p_organization_id uuid) to authenticated;

-- ── what this deliberately leaves ────────────────────────────────────────────────────────────────
-- `authz.rate_limit_unwired()` still reports the three pre-auth functions above. …179 pins them with a
-- reason each and adds the gate that fails if any OTHER client-callable function ever appears there.
