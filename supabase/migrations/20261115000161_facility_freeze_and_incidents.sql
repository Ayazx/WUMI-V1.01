-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-07 / G-52 + G-54 — a facility can freeze its own writes mid-incident, and incidents are recorded.
--
-- The kill switch answers one question: something is wrong at Facility X and every extra write makes it
-- worse — how does a person stop the bleeding without stopping the facility's ability to READ (reading
-- the chart during an incident is usually the point)?
--
-- ── Where the check lives ─────────────────────────────────────────────────────────────────────────
-- In `authz.rate_limit_write()`, the shared BEFORE-trigger already attached to all 63 public tables
-- (…158). Replacing the function body is enough; the triggers reference it by name. A rule that must
-- hold for every writer cannot live in one writer — the same argument that put rate limiting here.
--
-- The frozen facility is resolved from the ROW being written (facility_id / organization_id when the
-- table has one), falling back to the caller's own membership. Freezing the owner of the row is what
-- actually contains the incident; freezing the caller is the fallback for tables without an org column.
--
-- `facility_freezes` itself carries NO rate_limit_write trigger — by design: the trigger would see the
-- frozen org in NEW.organization_id and refuse the very write that unfreezes it. It DOES carry the
-- audit trigger, because a freeze is an administrative act against a facility.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- `id` exists because authz.audit_row() records row_pk from NEW.id/OLD.id; the natural key would make
-- every audit row for a freeze NULL-keyed.
create table if not exists public.facility_freezes (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null unique references public.facilities(id),
  frozen          boolean     not null default true,
  reason          text        not null,
  frozen_by       uuid        not null references auth.users(id),
  frozen_at       timestamptz not null default now(),
  unfrozen_at     timestamptz,
  unfrozen_by     uuid        references auth.users(id)
);

alter table public.facility_freezes enable row level security;
revoke all on public.facility_freezes from anon, authenticated;

create trigger facility_freezes_audit
  after insert or update or delete on public.facility_freezes
  for each row execute function authz.audit_row();

create or replace function public.api_set_facility_freeze(
  p_organization_id uuid,
  p_frozen          boolean,
  p_reason          text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_allowed boolean;
begin
  -- An administrator at the facility freezes their own house mid-incident; a super_admin freezes any
  -- facility. Nobody else. The permission is the gate, not chart access.
  v_allowed := (select authz.current_role_at(null) = 'super_admin')
            or (select authz.has_permission('staff.manage', p_organization_id)
                and authz.current_role_at(p_organization_id) in ('clinic_admin','hospital_admin'));

  if not v_allowed then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  if p_frozen and coalesce(length(trim(p_reason)), 0) = 0 then
    raise exception 'freeze_reason_required' using errcode = 'P0001';
  end if;

  insert into public.facility_freezes
    (organization_id, frozen, reason, frozen_by)
  values
    (p_organization_id, p_frozen, p_reason, (select auth.uid()))
  on conflict (organization_id) do update
    set frozen      = excluded.frozen,
        reason      = excluded.reason,
        frozen_by   = excluded.frozen_by,
        frozen_at   = case when excluded.frozen then now() else public.facility_freezes.frozen_at end,
        unfrozen_at = case when excluded.frozen then null else now() end,
        unfrozen_by = case when excluded.frozen then null else excluded.frozen_by end;

  return jsonb_build_object('organization_id', p_organization_id, 'frozen', p_frozen);
end;
$$;

revoke all on function public.api_set_facility_freeze(uuid, boolean, text) from public, anon;
grant execute on function public.api_set_facility_freeze(uuid, boolean, text) to authenticated;

-- ── The guard, extended ───────────────────────────────────────────────────────────────────────────
create or replace function authz.rate_limit_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row jsonb;
  v_org uuid;
begin
  -- No caller identity → infrastructure, not a person. Skipped on purpose: migrations, the seed,
  -- pg_cron and pgTAP fixtures must keep working, and freezing them protects nobody.
  if (select auth.uid()) is null then
    return coalesce(new, old);
  end if;

  -- The facility that owns the row being written, else the caller's own. `to_jsonb(NEW)` because not
  -- every table has an org column, and a missing key is null rather than an error.
  v_row := to_jsonb(new);
  v_org := coalesce((v_row ->> 'facility_id')::uuid, (v_row ->> 'organization_id')::uuid);
  if v_org is null then
    select fm.facility_id into v_org
      from public.facility_memberships fm
     where fm.user_id = (select auth.uid())
     order by fm.facility_id nulls last
     limit 1;
  end if;

  -- The freeze, before the budget: an incident stops everything regardless of how few writes it takes.
  if v_org is not null
     and exists (select 1 from public.facility_freezes f
                  where f.organization_id = v_org and f.frozen) then
    raise exception 'facility_frozen' using errcode = 'P0001';
  end if;

  perform authz.rate_limit('db_write', 240, 60);
  return coalesce(new, old);
end;
$$;

-- ── G-54: incidents, no PHI ───────────────────────────────────────────────────────────────────────
-- What went wrong, when it was noticed, who acknowledged it, how it ended. A patient identifier in
-- here is a breach of the log-hygiene rule (G-31's gate now scans new code, but the rule applies to
-- people too): reference the patient by chart number in the ticket system, never by row id here.
create table if not exists public.incidents (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid references public.facilities(id),
  severity        text not null check (severity in ('sev1','sev2','sev3')),
  title           text not null,
  summary         text,
  detected_at     timestamptz not null default now(),
  acknowledged_at timestamptz,
  resolved_at     timestamptz,
  resolved_by     uuid references auth.users(id),
  created_by      uuid not null references auth.users(id),
  created_at      timestamptz not null default now()
);

alter table public.incidents enable row level security;
revoke all on public.incidents from anon, authenticated;

create policy incidents_select on public.incidents
  for select to authenticated
  using ((select authz.has_permission('staff.view', organization_id))
         or (select authz.current_role_at(null) = 'super_admin'));

create trigger incidents_audit
  after insert or update or delete on public.incidents
  for each row execute function authz.audit_row();

create or replace function public.api_log_incident(
  p_organization_id uuid,
  p_severity        text,
  p_title           text,
  p_summary         text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  if not (authz.has_permission('staff.view', p_organization_id)
          or authz.current_role_at(null) = 'super_admin') then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  if p_severity not in ('sev1','sev2','sev3') then
    raise exception 'incident_severity_invalid' using errcode = 'P0001';
  end if;

  insert into public.incidents (organization_id, severity, title, summary, created_by)
  values (p_organization_id, p_severity, p_title, p_summary, (select auth.uid()))
  returning id into v_id;

  return jsonb_build_object('incident_id', v_id);
end;
$$;

create or replace function public.api_acknowledge_incident(p_incident_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_inc public.incidents;
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select * into v_inc from public.incidents where id = p_incident_id;
  if not found then
    raise exception 'incident_not_found' using errcode = 'P0001';
  end if;

  if not (authz.has_permission('staff.view', v_inc.organization_id)
          or authz.current_role_at(null) = 'super_admin') then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  update public.incidents
     set acknowledged_at = now()
   where id = p_incident_id and acknowledged_at is null;

  return jsonb_build_object('incident_id', p_incident_id, 'acknowledged', true);
end;
$$;

create or replace function public.api_resolve_incident(p_incident_id uuid, p_summary text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_inc public.incidents;
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select * into v_inc from public.incidents where id = p_incident_id;
  if not found then
    raise exception 'incident_not_found' using errcode = 'P0001';
  end if;

  if not (authz.has_permission('staff.view', v_inc.organization_id)
          or authz.current_role_at(null) = 'super_admin') then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  update public.incidents
     set resolved_at = now(), resolved_by = (select auth.uid()),
         summary = coalesce(p_summary, summary)
   where id = p_incident_id;

  return jsonb_build_object('incident_id', p_incident_id, 'resolved', true);
end;
$$;

revoke all on function public.api_log_incident(uuid, text, text, text) from public, anon;
revoke all on function public.api_acknowledge_incident(uuid) from public, anon;
revoke all on function public.api_resolve_incident(uuid, text) from public, anon;
grant execute on function public.api_log_incident(uuid, text, text, text) to authenticated;
grant execute on function public.api_acknowledge_incident(uuid) to authenticated;
grant execute on function public.api_resolve_incident(uuid, text) to authenticated;
