-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- G-79 — row-bound ciphertext for the remaining clinical `*_cipher` columns.
--
-- …0135 proved the pattern on patient_identifiers.value_cipher: the plaintext carries
-- `wumi1.<context-tag>.` and a BEFORE trigger refuses a ciphertext whose tag names a different row.
-- authz.decrypt_phi strips the tag, so all 58 readers are unchanged.
--
-- This generalises it. One trigger function, one argument (the column), and the context is
-- `<table>|<row id>|<column>` — the minimum that makes a copied ciphertext fail. The identifier
-- trigger keeps its stricter tag (patient + type, not just the row) because an identifier row's
-- identity is not only its id; that is a deliberate difference, not an oversight.
--
-- What this does NOT do: backfill. Pre-existing rows are unbound and read normally; they bind on
-- their next write. A backfill needs a maintenance window and a decrypt-all pass, which is its own
-- decision (see G-79's next step).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create or replace function authz.bind_row_cipher()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_col    text := tg_argv[0];
  v_ctx    text;
  v_row    jsonb;
  v_cipher bytea;
  v_plain  text;
  v_tag    text;
begin
  v_row := to_jsonb(new);
  v_cipher := (v_row ->> v_col)::bytea;
  if v_cipher is null then
    return new;
  end if;

  v_ctx := tg_table_name || '|' || (v_row ->> 'id') || '|' || v_col;

  v_plain := extensions.pgp_sym_decrypt(
    v_cipher,
    (select decrypted_secret from vault.decrypted_secrets where name = 'phi_dek_v1'));

  if v_plain like 'wumi1.%.%' then
    v_tag := split_part(v_plain, '.', 2);
    if v_tag <> authz.phi_context_tag(v_ctx) then
      raise exception 'ciphertext_context_mismatch' using errcode = 'P0001';
    end if;
    return new;
  end if;

  v_row := jsonb_set(v_row, array[v_col], to_jsonb(authz.encrypt_phi_bound(v_plain, v_ctx)));
  return jsonb_populate_record(new, v_row);
end;
$$;

revoke all on function authz.bind_row_cipher() from public, anon, authenticated;

-- ── the first table: encounters carries three of the eighteen ────────────────────────────────────
drop trigger if exists trg_encounters_bind_note on public.encounters;
create trigger trg_encounters_bind_note
  before insert or update of note_cipher on public.encounters
  for each row execute function authz.bind_row_cipher('note_cipher');

drop trigger if exists trg_encounters_bind_reason on public.encounters;
create trigger trg_encounters_bind_reason
  before insert or update of reason_narrative_cipher on public.encounters
  for each row execute function authz.bind_row_cipher('reason_narrative_cipher');

drop trigger if exists trg_encounters_bind_assessment on public.encounters;
create trigger trg_encounters_bind_assessment
  before insert or update of assessment_cipher on public.encounters
  for each row execute function authz.bind_row_cipher('assessment_cipher');

-- ── the remaining 14 columns, generated rather than hand-copied ───────────────────────────────────
-- One trigger per column, all sharing authz.bind_row_cipher. Each fires only when its own column is
-- written, so an unrelated UPDATE does not decrypt anything.
drop trigger if exists trg_allergy_intolerances_bind_note on public.allergy_intolerances;
create trigger trg_allergy_intolerances_bind_note
  before insert or update of note_cipher on public.allergy_intolerances
  for each row execute function authz.bind_row_cipher('note_cipher');
drop trigger if exists trg_conditions_bind_note on public.conditions;
create trigger trg_conditions_bind_note
  before insert or update of note_cipher on public.conditions
  for each row execute function authz.bind_row_cipher('note_cipher');
drop trigger if exists trg_diagnostic_reports_bind_conclusion on public.diagnostic_reports;
create trigger trg_diagnostic_reports_bind_conclusion
  before insert or update of conclusion_cipher on public.diagnostic_reports
  for each row execute function authz.bind_row_cipher('conclusion_cipher');
drop trigger if exists trg_diagnostic_reports_bind_specimen_note on public.diagnostic_reports;
create trigger trg_diagnostic_reports_bind_specimen_note
  before insert or update of specimen_note_cipher on public.diagnostic_reports
  for each row execute function authz.bind_row_cipher('specimen_note_cipher');
drop trigger if exists trg_encounter_addenda_bind_note on public.encounter_addenda;
create trigger trg_encounter_addenda_bind_note
  before insert or update of note_cipher on public.encounter_addenda
  for each row execute function authz.bind_row_cipher('note_cipher');
drop trigger if exists trg_encounter_diagnoses_bind_note on public.encounter_diagnoses;
create trigger trg_encounter_diagnoses_bind_note
  before insert or update of note_cipher on public.encounter_diagnoses
  for each row execute function authz.bind_row_cipher('note_cipher');
drop trigger if exists trg_medication_dispenses_bind_interaction_override_reason on public.medication_dispenses;
create trigger trg_medication_dispenses_bind_interaction_override_reason
  before insert or update of interaction_override_reason_cipher on public.medication_dispenses
  for each row execute function authz.bind_row_cipher('interaction_override_reason_cipher');
drop trigger if exists trg_medication_requests_bind_decline_reason on public.medication_requests;
create trigger trg_medication_requests_bind_decline_reason
  before insert or update of decline_reason_cipher on public.medication_requests
  for each row execute function authz.bind_row_cipher('decline_reason_cipher');
drop trigger if exists trg_medication_requests_bind_dosage_instruction_narrative on public.medication_requests;
create trigger trg_medication_requests_bind_dosage_instruction_narrative
  before insert or update of dosage_instruction_narrative_cipher on public.medication_requests
  for each row execute function authz.bind_row_cipher('dosage_instruction_narrative_cipher');
drop trigger if exists trg_medication_requests_bind_note on public.medication_requests;
create trigger trg_medication_requests_bind_note
  before insert or update of note_cipher on public.medication_requests
  for each row execute function authz.bind_row_cipher('note_cipher');
drop trigger if exists trg_medication_requests_bind_prescribe_interaction_override on public.medication_requests;
create trigger trg_medication_requests_bind_prescribe_interaction_override
  before insert or update of prescribe_interaction_override_cipher on public.medication_requests
  for each row execute function authz.bind_row_cipher('prescribe_interaction_override_cipher');
drop trigger if exists trg_observations_bind_note on public.observations;
create trigger trg_observations_bind_note
  before insert or update of note_cipher on public.observations
  for each row execute function authz.bind_row_cipher('note_cipher');
drop trigger if exists trg_service_requests_bind_note on public.service_requests;
create trigger trg_service_requests_bind_note
  before insert or update of note_cipher on public.service_requests
  for each row execute function authz.bind_row_cipher('note_cipher');
drop trigger if exists trg_service_requests_bind_reason_narrative on public.service_requests;
create trigger trg_service_requests_bind_reason_narrative
  before insert or update of reason_narrative_cipher on public.service_requests
  for each row execute function authz.bind_row_cipher('reason_narrative_cipher');

-- ── measurement: G-79 is a number, not a hope ────────────────────────────────────────────────────
-- Keeps the identifiers_* keys …0135 introduced (a test reads them) and adds the whole-schema count.
create or replace function authz.phi_binding_report()
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  r         record;
  v_total   int := 0;
  v_bound   int := 0;
  v_cols    int := 0;
  v_unbound jsonb := '[]'::jsonb;
  v_t       int;
  v_b       int;
  v_key     text := (select decrypted_secret from vault.decrypted_secrets where name = 'phi_dek_v1');
begin
  for r in
    select c.table_name, c.column_name
      from information_schema.columns c
     where c.table_schema = 'public'
       and c.column_name like '%\_cipher'
     order by c.table_name, c.column_name
  loop
    execute format(
      'select count(*) filter (where %1$I is not null), count(*) filter (where %1$I is not null and split_part(extensions.pgp_sym_decrypt(%1$I, $1), %2$L, 1) = %3$L) from public.%4$I',
      r.column_name, '.', 'wumi1', r.table_name)
      into v_t, v_b using v_key;

    v_cols  := v_cols + 1;
    v_total := v_total + coalesce(v_t, 0);
    v_bound := v_bound + coalesce(v_b, 0);
    if coalesce(v_t, 0) > coalesce(v_b, 0) then
      v_unbound := v_unbound || to_jsonb(r.table_name || '.' || r.column_name);
    end if;
  end loop;

  return jsonb_build_object(
    'identifiers_bound',   (select count(*) from public.patient_identifiers
                             where value_cipher is not null
                               and split_part(extensions.pgp_sym_decrypt(
                                     value_cipher, v_key), '.', 1) = 'wumi1'),
    'identifiers_total',   (select count(*) from public.patient_identifiers
                             where value_cipher is not null),
    'identifiers_unbound', (select count(*) from public.patient_identifiers
                             where value_cipher is not null
                               and split_part(extensions.pgp_sym_decrypt(
                                     value_cipher, v_key), '.', 1) <> 'wumi1'),
    'columns_with_triggers', (select count(*) from pg_trigger
                               where not tgisinternal
                                 and (tgname like 'trg\_%\_bind\_%'
                                      or tgname = 'trg_patient_identifiers_bind')),
    'rows_total',   v_total,
    'rows_bound',   v_bound,
    'columns_unbound', v_unbound);
end;
$$;

revoke all on function authz.phi_binding_report() from public, anon, authenticated;
