-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- ADR-0012, second half — reads resolve, and a resolved read must still see everything.
--
-- The first half (…0146) added the pointer and the two RPCs. This half is the part the ADR calls the
-- real cost: because nothing is re-parented, resolving an id is not enough — the duplicate's own rows
-- still carry the duplicate's id, and a merged chart that hides them would be the very "half a history"
-- problem the merge exists to fix.
--
-- So there are two helpers, not one:
--   patient_root(id)  → the record to show
--   patient_ids(id)   → every record that is now this person (the root plus what was merged into it)
--
-- Wired here: the patient record and the encounter list — the two surfaces the workstation opens first.
-- Not wired (register): clinician summary, care thread, lookup, and writes beyond encounters.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create or replace function public.patient_ids(p_patient_id uuid)
returns uuid[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_root uuid;
begin
  v_root := public.patient_root(p_patient_id);
  return array_prepend(
    v_root,
    coalesce(
      (select array_agg(p.id order by p.merged_at)
         from public.patients p
        where p.merged_into = v_root),
      '{}'::uuid[]
    )
  );
end;
$$;

revoke all on function public.patient_ids(uuid) from public, anon;
grant execute on function public.patient_ids(uuid) to authenticated;

-- ── The patient record ────────────────────────────────────────────────────────────────────────────
-- The implementation is renamed and the public name becomes a thin resolver, so every caller — including
-- api_resolve_card_token, which calls this by name — inherits resolution without being touched.
alter function public.api_get_patient_record(uuid, text)
  rename to api_get_patient_record_for_root;

revoke all on function public.api_get_patient_record_for_root(uuid, text) from public, anon, authenticated;

create or replace function public.api_get_patient_record(
  p_patient_id uuid,
  p_category   text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_root uuid;
  v_ids  uuid[];
  v_out  jsonb;
begin
  v_root := public.patient_root(p_patient_id);
  v_ids  := public.patient_ids(p_patient_id);

  v_out := public.api_get_patient_record_for_root(v_root, p_category);
  if v_out is null then
    return null;
  end if;

  -- Identifiers stay where they were recorded (…0146), so a CNIC entered on the duplicate must still
  -- be visible here — otherwise a desk would merge the records and then not find the patient by the
  -- identifier it just merged away.
  v_out := v_out || jsonb_build_object(
    'identifiers', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'type',   pi.type,
               'system', pi.system,
               'value',  authz.decrypt_phi(pi.value_cipher))), '[]'::jsonb)
      from public.patient_identifiers pi
      where pi.patient_id = any(v_ids)
    )
  );

  if v_root <> p_patient_id then
    v_out := v_out || jsonb_build_object('requested_id', p_patient_id, 'merged', true);
  end if;

  return v_out;
end;
$$;

revoke all on function public.api_get_patient_record(uuid, text) from public, anon;
grant execute on function public.api_get_patient_record(uuid, text) to authenticated;

-- ── The encounter list ────────────────────────────────────────────────────────────────────────────
-- Same shape as …0144 (G-65 added updated_at), one change: the WHERE clause covers the whole family,
-- so a visit recorded before the merge is not lost from the chart after it.
create or replace function public.api_list_patient_encounters(p_patient_id uuid)
returns table (
  id uuid, status text, class_display text, period_start timestamptz,
  practitioner_id uuid, reason text, assessment text, note text,
  updated_at timestamptz
)
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_uid  uuid;
  v_ids  uuid[];
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not (select authz.is_active(v_uid)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  v_ids := public.patient_ids(p_patient_id);
  if not (select authz.has_patient_access(v_ids[1], null)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values (v_uid, (select authz.current_role_at(null)), 'patients', p_patient_id,
          'READ', jsonb_build_object('op', 'list_patient_encounters'));

  return query
  select e.id, e.status, e.class_display, e.period_start, e.practitioner_id,
         case when authz.is_vault_blocked('encounter', e.id, e.patient_id)
              then null else authz.decrypt_phi(e.reason_narrative_cipher) end,
         case when authz.is_vault_blocked('encounter', e.id, e.patient_id)
              then null else authz.decrypt_phi(e.assessment_cipher) end,
         case when authz.is_vault_blocked('encounter', e.id, e.patient_id)
              then null else authz.decrypt_phi(e.note_cipher) end,
         e.updated_at
  from public.encounters e
  where e.patient_id = any(v_ids)
  order by e.period_start desc nulls last;
end
$fn$;

grant execute on function public.api_list_patient_encounters(uuid) to authenticated;
