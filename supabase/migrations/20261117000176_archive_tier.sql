-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-12 / G-48 — an archive tier for cold encounters. Nothing is deleted, nothing is anonymised, and
-- nothing here picks a retention period (G-42 stays an unsigned decision note — see G-42-retention.md).
--
-- WHAT THIS IS
--   A reversible move. An encounter older than a CONFIGURED age is copied into public.encounters_archive
--   and then removed from public.encounters. The copy carries the same id, the same patient, the same
--   clinical payload (ciphertexts re-bound to the archive table) and the same audit trail. Restore is
--   the exact inverse: copy back, re-bound to encounters, remove the archive copy. Both directions are
--   ordinary audited INSERT/DELETE rows, so a reviewer can reconstruct the whole history.
--
-- WHY NOT NATIVE PARTITIONING (stated, not waved past)
--   Ten tables carry FKs to encounters(id) (observations, service_requests, medication_requests,
--   attachments, invoices, encounter_documentation, …). On PostgreSQL a partitioned table's UNIQUE
--   constraint must include the partition key, so partitioning by an `archived` flag would remove the
--   bare UNIQUE(id) those FKs need. Re-keying ten FKs in one migration is a rewrite nobody asked for.
--   A separate archive table gives the same "gone from active, present in archive" contract with no FK
--   churn and a one-line restore. If a future Postgres lifts the UNIQUE restriction, revisit.
--
-- THE HONEST LIMIT — no child row may be orphaned or cascade-deleted
--   A DELETE from encounters would either be refused by a NO ACTION FK or silently cascade into
--   encounter_documentation/attachments. Both are unacceptable. So the move REFUSES with the stable code
--   `encounter_has_dependents` when any table still points at the encounter, and the age sweep counts
--   those as `skipped_referenced` rather than forcing them. That is a coverage limit, not a data loss:
--   an encounter with results/orders stays exactly where it is until a whole-graph archive is designed.
--
-- THE AGE THRESHOLD IS A JUDGEMENT, NOT A LAW
--   authz.archive_settings holds ONE row: age_threshold = 2 years, is_legal_retention_period = false,
--   with a note naming G-42. Two years is an operational guess about when a chart goes cold. It is not
--   sourced from any regulator or contract ([UNVERIFIED] in G-42). Changing it is a config edit, not a
--   policy decision, and the row's flag exists so nobody mistakes it for a signed retention period.
--
-- DOES NOT: delete or anonymise anything, choose a retention period, touch legal hold (G-50), or
-- archive the child rows of an encounter. The audit trigger and the PHI row binding carry over.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- ── 1. The configuration value (in authz, not public: no client surface) ─────────────────────────
create table if not exists authz.archive_settings (
  id                        uuid primary key default gen_random_uuid(),
  age_threshold             interval not null,
  is_legal_retention_period boolean not null default false,
  note                      text not null,
  updated_at                timestamptz not null default now()
);

drop trigger if exists archive_settings_audit on authz.archive_settings;
create trigger archive_settings_audit
  after insert or update or delete on authz.archive_settings
  for each row execute function authz.audit_row();

insert into authz.archive_settings (age_threshold, is_legal_retention_period, note)
select interval '2 years', false,
       'Operational judgement: when a finished encounter is cold enough to move to the archive tier. '
       'NOT a legal retention period and NOT authority to delete. G-42 (retention) is an unsigned '
       'decision note — see wumi-platform/docs/decisions/G-42-retention.md. Unknown legal minimums '
       'are [UNVERIFIED].'
 where not exists (select 1 from authz.archive_settings);

-- ── 2. The archive table — same shape as encounters, plus move provenance ────────────────────────
create table if not exists public.encounters_archive (
  like public.encounters including defaults
);

alter table public.encounters_archive
  drop constraint if exists encounters_archive_pkey;
alter table public.encounters_archive
  add constraint encounters_archive_pkey primary key (id);

alter table public.encounters_archive
  add column if not exists archived_at    timestamptz not null default now(),
  add column if not exists archived_by    uuid references auth.users(id),
  add column if not exists archived_reason text not null default 'age_threshold';

create index if not exists idx_encounters_archive_patient on public.encounters_archive (patient_id);
create index if not exists idx_encounters_archive_org     on public.encounters_archive (organization_id);

-- Audit trigger on the new table — without it audit_trigger_gate_test assertion (1) fails.
drop trigger if exists encounters_archive_audit on public.encounters_archive;
create trigger encounters_archive_audit
  after insert or update or delete on public.encounters_archive
  for each row execute function authz.audit_row();

-- PHI binding carries over. The context tag names the table, so a ciphertext copied verbatim from
-- encounters would be refused; the move/restore helpers re-bind explicitly before insert.
drop trigger if exists trg_encounters_archive_bind_note on public.encounters_archive;
create trigger trg_encounters_archive_bind_note
  before insert or update of note_cipher on public.encounters_archive
  for each row execute function authz.bind_row_cipher('note_cipher');
drop trigger if exists trg_encounters_archive_bind_reason on public.encounters_archive;
create trigger trg_encounters_archive_bind_reason
  before insert or update of reason_narrative_cipher on public.encounters_archive
  for each row execute function authz.bind_row_cipher('reason_narrative_cipher');
drop trigger if exists trg_encounters_archive_bind_assessment on public.encounters_archive;
create trigger trg_encounters_archive_bind_assessment
  before insert or update of assessment_cipher on public.encounters_archive
  for each row execute function authz.bind_row_cipher('assessment_cipher');

-- ── 3. RLS: archived rows never leak across a tenant ──────────────────────────────────────────────
alter table public.encounters_archive enable row level security;
revoke all on public.encounters_archive from anon, authenticated;
grant select on public.encounters_archive to authenticated;

drop policy if exists p_encounters_archive_select on public.encounters_archive;
create policy p_encounters_archive_select on public.encounters_archive
  for select to authenticated
  using (
    (select authz.is_active((select auth.uid())))
    and (
      (select authz.is_patient_self(patient_id))
      or (select authz.has_permission('encounter.write', organization_id))
    )
  );

-- ── 4. The dependent guard ────────────────────────────────────────────────────────────────────────
-- Derived from pg_constraint, not a hand list: any future FK to encounters is covered automatically.
-- ALL referential actions are checked, not just NO ACTION — CASCADE/SET NULL children would be
-- silently deleted or detached by a DELETE, which this tier explicitly forbids.
create or replace function authz.encounter_has_dependents(p_encounter_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ref  record;
  v_has  boolean;
begin
  for v_ref in
    select c.conrelid::regclass::text as child, a.attname as col
      from pg_constraint c
      join pg_attribute a
        on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
     where c.confrelid = 'public.encounters'::regclass
       and c.contype = 'f'
       and cardinality(c.conkey) = 1
  loop
    execute format('select exists(select 1 from %s where %I = $1)', v_ref.child, v_ref.col)
       into v_has using p_encounter_id;
    if v_has then
      return true;
    end if;
  end loop;
  return false;
end;
$$;

revoke all on function authz.encounter_has_dependents(uuid) from public, anon, authenticated;

-- ── 5. Move / restore helpers (authz schema — not client-callable) ────────────────────────────────
-- Both are plain audited INSERT+DELETE pairs. Ciphertexts are re-bound to the destination table's
-- context so the destination bind triggers accept them and the payload decrypts identically.
create or replace function authz.move_encounter_to_archive(
  p_encounter_id uuid,
  p_actor uuid,
  p_reason text default 'age_threshold'
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_enc public.encounters%rowtype;
begin
  select * into v_enc from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'encounter_not_found' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.encounters_archive a where a.id = p_encounter_id) then
    raise exception 'already_archived' using errcode = 'P0001';
  end if;
  if authz.encounter_has_dependents(p_encounter_id) then
    raise exception 'encounter_has_dependents' using errcode = 'P0001';
  end if;

  insert into public.encounters_archive (
    id, patient_id, organization_id, practitioner_id, status, class_code, class_display,
    period_start, period_end, diagnosis_system, diagnosis_code, diagnosis_display,
    note_cipher, reason_narrative_cipher, assessment_cipher, recorded_by, fhir_extensions,
    part_of_encounter_id, episode_of_care_id, created_at, updated_at,
    archived_at, archived_by, archived_reason
  ) values (
    v_enc.id, v_enc.patient_id, v_enc.organization_id, v_enc.practitioner_id, v_enc.status,
    v_enc.class_code, v_enc.class_display, v_enc.period_start, v_enc.period_end,
    v_enc.diagnosis_system, v_enc.diagnosis_code, v_enc.diagnosis_display,
    authz.encrypt_phi_bound(authz.decrypt_phi(v_enc.note_cipher),
      'encounters_archive|' || v_enc.id || '|note_cipher'),
    authz.encrypt_phi_bound(authz.decrypt_phi(v_enc.reason_narrative_cipher),
      'encounters_archive|' || v_enc.id || '|reason_narrative_cipher'),
    authz.encrypt_phi_bound(authz.decrypt_phi(v_enc.assessment_cipher),
      'encounters_archive|' || v_enc.id || '|assessment_cipher'),
    v_enc.recorded_by, v_enc.fhir_extensions, v_enc.part_of_encounter_id, v_enc.episode_of_care_id,
    v_enc.created_at, v_enc.updated_at,
    now(), p_actor, p_reason
  );

  delete from public.encounters where id = p_encounter_id;
  return true;
end;
$$;

revoke all on function authz.move_encounter_to_archive(uuid, uuid, text) from public, anon, authenticated;

create or replace function authz.restore_encounter_from_archive(p_encounter_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_arch public.encounters_archive%rowtype;
begin
  select * into v_arch from public.encounters_archive where id = p_encounter_id for update;
  if not found then
    raise exception 'not_archived' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.encounters e where e.id = p_encounter_id) then
    raise exception 'already_active' using errcode = 'P0001';
  end if;

  insert into public.encounters (
    id, patient_id, organization_id, practitioner_id, status, class_code, class_display,
    period_start, period_end, diagnosis_system, diagnosis_code, diagnosis_display,
    note_cipher, reason_narrative_cipher, assessment_cipher, recorded_by, fhir_extensions,
    part_of_encounter_id, episode_of_care_id, created_at, updated_at
  ) values (
    v_arch.id, v_arch.patient_id, v_arch.organization_id, v_arch.practitioner_id, v_arch.status,
    v_arch.class_code, v_arch.class_display, v_arch.period_start, v_arch.period_end,
    v_arch.diagnosis_system, v_arch.diagnosis_code, v_arch.diagnosis_display,
    authz.encrypt_phi_bound(authz.decrypt_phi(v_arch.note_cipher),
      'encounters|' || v_arch.id || '|note_cipher'),
    authz.encrypt_phi_bound(authz.decrypt_phi(v_arch.reason_narrative_cipher),
      'encounters|' || v_arch.id || '|reason_narrative_cipher'),
    authz.encrypt_phi_bound(authz.decrypt_phi(v_arch.assessment_cipher),
      'encounters|' || v_arch.id || '|assessment_cipher'),
    v_arch.recorded_by, v_arch.fhir_extensions, v_arch.part_of_encounter_id, v_arch.episode_of_care_id,
    v_arch.created_at, v_arch.updated_at
  );

  delete from public.encounters_archive where id = p_encounter_id;
  return true;
end;
$$;

revoke all on function authz.restore_encounter_from_archive(uuid) from public, anon, authenticated;

-- ── 6. The age sweep — maintenance, not a client RPC (no api_ prefix, no client grant) ────────────
-- p_age NULL means "use the configured value". p_dry_run reports what WOULD move and changes nothing.
create or replace function public.archive_old_encounters(
  p_age interval default null,
  p_dry_run boolean default false,
  p_limit integer default 500
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_age      interval;
  v_eligible integer := 0;
  v_moved    integer := 0;
  v_skipped  integer := 0;
  r          record;
begin
  select age_threshold into v_age from authz.archive_settings limit 1;
  v_age := coalesce(p_age, v_age, interval '2 years'); -- fallback only if settings were wiped

  for r in
    select e.id
      from public.encounters e
     where e.status in ('finished', 'amended', 'cancelled')
       and coalesce(e.period_end, e.created_at) < now() - v_age
     order by coalesce(e.period_end, e.created_at)
     limit greatest(coalesce(p_limit, 500), 0)
  loop
    v_eligible := v_eligible + 1;
    if p_dry_run then
      continue;
    end if;
    if authz.encounter_has_dependents(r.id) then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    perform authz.move_encounter_to_archive(r.id, null, 'age_threshold');
    v_moved := v_moved + 1;
  end loop;

  return jsonb_build_object(
    'age_threshold',              v_age::text,
    'is_legal_retention_period',  false,
    'dry_run',                    p_dry_run,
    'eligible',                   v_eligible,
    'moved',                      v_moved,
    'skipped_referenced',         v_skipped
  );
end;
$$;

revoke all on function public.archive_old_encounters(interval, boolean, integer)
  from public, anon, authenticated;
