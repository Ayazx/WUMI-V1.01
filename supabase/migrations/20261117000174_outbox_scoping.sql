-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-05 / G-12 — a desk can see only the pending writes that belong to it.
--
-- `public.outbox_entries` has carried RLS with NO policy since …0002 (deny-by-default),
-- so there is no read path at all: a staff member cannot answer "did my offline edit
-- reach the server?" This adds the two scoping columns the client already knows
-- (who queued the write, at which facility) and ONE read RPC that returns only the
-- caller's rows. It deliberately does NOT widen table-level RLS: no direct SELECT,
-- INSERT or UPDATE policy is granted, so the only way in stays this named RPC.
--
-- The failure this prevents: a queue surface that lists every patient's queued
-- writes on a shared workstation (a tenant leak), or that leaks the queued payload
-- (which may name a patient) to anyone holding an authenticated token.
--
-- Set-in-stone contract: `api_get_outbox_status` is a READ. It returns no payload,
-- no idempotency-key-to-payload mapping and no patient identifier. It is STABLE
-- because it writes nothing — a function that audits its own reads must NOT be
-- STABLE (G-87), and this one does not audit.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

alter table public.outbox_entries
  add column if not exists user_id         uuid,
  add column if not exists organization_id uuid;

create index if not exists idx_outbox_entries_user_created
  on public.outbox_entries (user_id, created_at desc);

create or replace function public.api_get_outbox_status()
returns table (
  id              bigint,
  idempotency_key text,
  operation       text,
  status          text,
  attempt_count   integer,
  created_at      timestamptz,
  user_id         uuid,
  organization_id uuid
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  return query
    select e.id, e.idempotency_key, e.operation, e.status, e.attempt_count,
           e.created_at, e.user_id, e.organization_id
    from public.outbox_entries e
    where e.user_id = v_uid
      -- A row stamped with a facility is visible only while the caller still has
      -- a CURRENT membership there (authz.current_role_at answers '' — never NULL —
      -- for an authenticated caller with no active membership, G-86). A row with no
      -- facility is the caller's own patient-scoped queue row and stays visible.
      and (e.organization_id is null
           or coalesce(authz.current_role_at(e.organization_id), '') <> '')
    order by e.created_at desc;
end;
$$;

revoke all on function public.api_get_outbox_status() from public, anon;
grant execute on function public.api_get_outbox_status() to authenticated;
