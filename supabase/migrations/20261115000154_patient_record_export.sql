-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-01 / G-43 — a patient's record can leave the building, whole, as one file.
--
-- Portability is not a feature request; it is the answer to "what happens to my data if we stop using
-- you". Today the only way to get a patient's history out is to read it off six screens.
--
-- This is NOT the FHIR export (P-09 owns that). This is the record as Wumi holds it, in a shape a
-- clinician can read and a spreadsheet can open.
--
-- Three rules it obeys:
--   1. The gate is the same gate as the record read (authz.has_patient_access). An export is not a
--      second, wider door to the chart.
--   2. A merged patient exports whole — patient_ids() gives the family, so a duplicate that was merged
--      away does not vanish from the file the patient is handed.
--   3. Every export is audited, with the patient and the caller, because a download is a disclosure.
--
-- Free text is decrypted here (`authz.decrypt_phi`) because the export is the same read as the chart,
-- just serialised. The cipher columns themselves never appear in the bundle — a recipient gets the
-- note, not the ciphertext.
--
-- Deliberately absent, and stated so nobody assumes otherwise: the audit log itself, internal cipher
-- columns, other patients' rows, and anything belonging to a facility the caller cannot reach.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- ── A distinct action, because an export is not a row read ────────────────────────────────────────
-- The audit log's action CHECK allowed INSERT/UPDATE/DELETE/READ. An export is a read that produces a
-- copy, and an access review wants to list those separately from ordinary reads — so it gets its own
-- value rather than being disguised as 'READ'.
alter table authz.audit_log drop constraint if exists audit_log_action_check;
alter table authz.audit_log
  add constraint audit_log_action_check
  check (action = any (array['INSERT','UPDATE','DELETE','READ','EXPORT']));

create or replace function public.api_export_patient_record(p_patient_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_root   uuid := public.patient_root(p_patient_id);
  v_family uuid[] := public.patient_ids(p_patient_id);
  v_patient public.patients;
  v_bundle jsonb;
begin
  if not authz.has_patient_access(p_patient_id) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  select * into v_patient from public.patients where id = v_root;
  if not found then
    raise exception 'patient_not_found' using errcode = 'P0001';
  end if;

  select jsonb_build_object(
    'format',      'wumi.patient-record/1',
    'exported_at', now(),
    'exported_by', (select auth.uid()),
    'patient', jsonb_build_object(
      'id',          v_patient.id,
      'app_id',      v_patient.app_id,
      'given_name',  v_patient.given_name,
      'family_name', v_patient.family_name,
      'gender',      v_patient.gender,
      'birth_date',  v_patient.birth_date,
      'phone',       v_patient.phone,
      'merged_from', (
        select coalesce(jsonb_agg(jsonb_build_object(
                 'id', p.id, 'app_id', p.app_id, 'merged_at', p.merged_at)), '[]'::jsonb)
          from public.patients p
         where p.merged_into = v_root)
    ),
    'identifiers', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'type', i.type, 'system', i.system,
               'value', authz.decrypt_phi(i.value_cipher),
               'verification_status', i.verification_status,
               'verified_at', i.verified_at)
             order by i.created_at), '[]'::jsonb)
        from public.patient_identifiers i
       where i.patient_id = any(v_family)
    ),
    'encounters', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', e.id, 'status', e.status, 'class', e.class_code,
               'period_start', e.period_start, 'period_end', e.period_end,
               'diagnosis_display', e.diagnosis_display,
               'note', authz.decrypt_phi(e.note_cipher),
               'reason', authz.decrypt_phi(e.reason_narrative_cipher))
             order by e.period_start), '[]'::jsonb)
        from public.encounters e
       where e.patient_id = any(v_family)
    ),
    'observations', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', o.id, 'encounter_id', o.encounter_id,
               'code_system', o.code_system, 'code', o.code_code, 'display', o.code_display,
               'value_type', o.value_type,
               'value_quantity', o.value_quantity, 'value_unit', o.value_unit,
               'value_string', o.value_string, 'value_integer', o.value_integer,
               'value_boolean', o.value_boolean,
               'reference_range_low', o.reference_range_low,
               'reference_range_high', o.reference_range_high,
               'interpretation', o.interpretation,
               'effective_time', o.effective_time)
             order by o.effective_time), '[]'::jsonb)
        from public.observations o
       where o.patient_id = any(v_family)
    ),
    'service_requests', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', s.id, 'status', s.status,
               'code_system', s.code_system, 'code', s.code_code, 'display', s.code_display,
               'authored_on', s.authored_on,
               'note', authz.decrypt_phi(s.note_cipher))
             order by s.authored_on), '[]'::jsonb)
        from public.service_requests s
       where s.patient_id = any(v_family)
    ),
    'medication_requests', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', m.id, 'status', m.status,
               'code_system', m.medication_code_system,
               'code', m.medication_code_code, 'display', m.medication_code_display,
               'authored_on', m.authored_on,
               'dose_quantity', m.dose_quantity, 'dose_unit', m.dose_unit,
               'route', m.route, 'frequency', m.frequency, 'duration_days', m.duration_days,
               'instruction', authz.decrypt_phi(m.dosage_instruction_narrative_cipher))
             order by m.authored_on), '[]'::jsonb)
        from public.medication_requests m
       where m.patient_id = any(v_family)
    ),
    'invoices', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', v.id, 'number', v.number, 'status', v.status,
               'currency', v.currency, 'total', v.total,
               'amount_paid', v.amount_paid, 'issued_at', v.issued_at)
             order by v.issued_at), '[]'::jsonb)
        from public.invoices v
       where v.patient_id = any(v_family)
    ),
    'consents', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'category', c.category, 'status', c.status, 'purpose', c.purpose,
               'granted_at', c.created_at, 'expires_at', c.expires_at)
             order by c.created_at), '[]'::jsonb)
        from public.consents c
       where c.patient_id = any(v_family)
    ),
    -- The privacy notice the patient accepted at signup, which is what "which version did they agree
    -- to" is actually asking (G-45). Absent means they never had an account — stated, not faked.
    'privacy_notice', (
      select jsonb_build_object('version', pc.privacy_notice_version, 'consented_at', pc.consented_at)
        from public.pdpb_consents pc
       where pc.user_id = v_patient.user_id
       order by pc.consented_at desc
       limit 1
    )
  ) into v_bundle;

  -- A download is a disclosure. It is recorded as one, with the patient, so an access review can list
  -- every export rather than trusting that nobody made one.
  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values ((select auth.uid()), authz.current_role_at(null), 'patient_record_export', v_root,
          'EXPORT', jsonb_build_object('patient_id', v_root, 'format', 'wumi.patient-record/1'));

  return v_bundle;
end;
$$;

revoke all on function public.api_export_patient_record(uuid) from public, anon;
grant execute on function public.api_export_patient_record(uuid) to authenticated;
