-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- G-87 — `api_get_patient_record` was declared STABLE in …162. It is not: reading a chart writes an
-- audit row (…0147 → `api_get_patient_record_for_root` → `INSERT INTO authz.audit_log`). PostgREST runs
-- a STABLE function inside a read-only transaction, so the INSERT was refused with
-- `cannot execute INSERT in a read-only transaction` and **every chart read failed** — the workstation
-- rendered "This record is not open to you" for a patient the caller could open.
--
-- Found by the browser suite, not by pgTAP: pgTAP calls the function inside an ordinary read-write
-- transaction, where a STABLE function may still write. The only honest test is the one PostgREST
-- applies, so `patient_record_read_only_test.sql` now calls the chart read inside `BEGIN READ ONLY`.
--
-- The rule: a function that audits its own reads is VOLATILE. Never mark a read path STABLE to please a
-- planner while it writes.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create or replace function public.api_get_patient_record(p_patient_id uuid, p_category text default null)
returns jsonb
language plpgsql
security definer          -- deliberately not STABLE: it records the read in authz.audit_log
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

  -- G-45: which privacy notice the patient accepted, exactly as the export states it (…154).
  v_out := v_out || jsonb_build_object(
    'privacy_notice', (
      select jsonb_build_object('version', pc.privacy_notice_version, 'consented_at', pc.consented_at)
        from public.pdpb_consents pc
       where pc.user_id = (select p.user_id from public.patients p where p.id = v_root)
       order by pc.consented_at desc
       limit 1
    )
  );

  return v_out;
end;
$$;

revoke all on function public.api_get_patient_record(uuid, text) from public, anon;
grant execute on function public.api_get_patient_record(uuid, text) to authenticated;
