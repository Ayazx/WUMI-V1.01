-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- G-25 — the two clinical events that deserve a Provenance row had none.
--
-- public.provenance exists to answer "who released this, and when" as a first-class, RLS-gated clinical
-- resource (…0036: the FHIR-export surface, distinct from authz.audit_log which no app role can read).
-- Only one writer existed: api_add_encounter_addendum. So a released lab report had no provenance at
-- all — the fact that a named technician released it lived only in audit_log, which is unreachable.
--
-- Written as triggers rather than inside publish_report / api_save_encounter, for the same reason as
-- G-67: a screen is not a rule, and a future writer that forgets must still leave the trail.
--
-- Two events, nothing else. Provenance is append-only (no UPDATE/DELETE policy), so a correction is a
-- new row, and a rule that wrote on every status change would bury the meaningful ones.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create or replace function authz.provenance_on_report_release()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  insert into public.provenance (patient_id, target_table, target_row_id, agent_user_id, activity)
  values (new.patient_id, 'diagnostic_reports', new.id, (select auth.uid()), 'RELEASE');
  return null;
end;
$$;

drop trigger if exists trg_provenance_report_release on public.diagnostic_reports;
create trigger trg_provenance_report_release
  after update on public.diagnostic_reports
  for each row
  when (old.status is distinct from 'final' and new.status = 'final')
  execute function authz.provenance_on_report_release();

create or replace function authz.provenance_on_encounter_create()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  insert into public.provenance (patient_id, target_table, target_row_id, agent_user_id, activity)
  values (new.patient_id, 'encounters', new.id, (select auth.uid()), 'CREATE');
  return null;
end;
$$;

drop trigger if exists trg_provenance_encounter_create on public.encounters;
create trigger trg_provenance_encounter_create
  after insert on public.encounters
  for each row
  execute function authz.provenance_on_encounter_create();
