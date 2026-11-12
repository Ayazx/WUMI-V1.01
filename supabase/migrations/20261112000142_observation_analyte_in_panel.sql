-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- G-67 — a result line must belong to the panel that was ordered.
--
-- api_upsert_result_observation accepted any LOINC code, so a report could carry an analyte nobody
-- ordered: a haemoglobin under a lipid panel, or a code typed from memory. The workstation only ever
-- offers the panel's own components, which is exactly why this belongs in the database — a screen is
-- not a rule, and the RPC is reachable without the screen.
--
-- Enforced by trigger rather than inside the RPC so it holds for every writer, including a future one
-- that forgets. Fires only when a coded result line is inserted or its code/order changes.
--
-- Two deliberate non-rules:
--   • A panel with NO component map (a free-text order) accepts any code — the product cannot know
--     what belongs there, and refusing would make an unmapped panel unusable.
--   • A NULL code (a free-text result line) is untouched.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create or replace function authz.observation_analyte_in_panel()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_panel_system text;
  v_panel_code   text;
  v_has_map      boolean;
begin
  if new.service_request_id is null or new.code_code is null then
    return new;
  end if;

  select sr.code_system, sr.code_code
    into v_panel_system, v_panel_code
  from public.service_requests sr
  where sr.id = new.service_request_id;

  if v_panel_code is null then
    return new;                      -- an order with no coded panel cannot constrain anything
  end if;

  select exists (
    select 1 from public.panel_components pc
     where pc.panel_system is not distinct from v_panel_system
       and pc.panel_code = v_panel_code
  ) into v_has_map;

  if not v_has_map then
    return new;                      -- unmapped panel: free-text entry is the only way to work
  end if;

  if not exists (
    select 1 from public.panel_components pc
     where pc.panel_system is not distinct from v_panel_system
       and pc.panel_code = v_panel_code
       and pc.component_code = new.code_code
  ) then
    raise exception 'analyte_not_in_panel' using errcode = 'P0001';
  end if;

  return new;
end;
$$;

revoke all on function authz.observation_analyte_in_panel() from public, anon, authenticated;

drop trigger if exists trg_observations_analyte_in_panel on public.observations;
create trigger trg_observations_analyte_in_panel
  before insert or update of code_code, service_request_id on public.observations
  for each row execute function authz.observation_analyte_in_panel();
