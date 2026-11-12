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
