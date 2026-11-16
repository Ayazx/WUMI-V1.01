-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-04 / G-06 tail — what was merged into this chart, so an undo is possible and a merge is not silent.
--
-- The merge itself is built and tested (ADR-0012). What was missing on the read side is the answer to
-- "which records were folded into this one" — without it the `/merge` desk can merge and cannot undo,
-- because it has no way to list what it merged.
--
-- ── What is deliberately NOT done here, and why ──────────────────────────────────────────────────
-- The remaining half of G-06 was "use patient_ids() in api_get_clinician_summary and
-- api_get_care_thread". Reading those two functions shows why that is not a safe mechanical edit:
-- every category in the summary is gated on `authz.has_category_consent(p_patient_id, category)` and
-- `authz.is_provider_hidden(..., p_patient_id)`. Consent and hiding are recorded PER PATIENT. Widening
-- the summary to the whole family would let a clinician who holds a consent on the survivor read the
-- duplicate's results under that consent — a consent that was never granted for those rows.
--
-- The honest state is therefore: the record page already redirects a merged id to the survivor, so the
-- summary is reached with a live id in practice; a family-wide summary needs a consent model that says
-- what a family-level consent means, which is a decision (see docs/decisions/), not a resolver.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create or replace function public.api_list_merged_into(p_patient_id uuid)
returns table (
  merged_id    uuid,
  app_id       text,
  given_name   text,
  family_name  text,
  merged_at    timestamptz,
  merge_reason text,
  merged_by    uuid,
  encounter_count integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_root uuid := public.patient_root(p_patient_id);
begin
  -- Same gate as the record: if you cannot read the chart you cannot enumerate its history either.
  if not authz.has_patient_access(v_root) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  return query
    select p.id, p.app_id, p.given_name, p.family_name,
           p.merged_at, p.merge_reason, p.merged_by,
           (select count(*)::integer from public.encounters e where e.patient_id = p.id)
      from public.patients p
     where p.merged_into = v_root
     order by p.merged_at desc;
end;
$$;

revoke all on function public.api_list_merged_into(uuid) from public, anon;
grant execute on function public.api_list_merged_into(uuid) to authenticated;
