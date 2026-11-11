-- 20261111000135_ciphertext_row_binding.sql
--
-- E-07. `authz.encrypt_phi` produces a bare pgp_sym_encrypt envelope: it proves the
-- ciphertext was written by someone holding the DEK, not that it belongs to the row
-- it sits on. A writer that can touch a row (a compromised RPC, a bad migration, a
-- future admin tool) can copy patient A's CNIC ciphertext onto patient B's row and
-- it decrypts cleanly — a silent identity swap.
--
-- Fix in three parts, with NO change to any of the 58 read sites:
--
--   1. Bound envelope: the plaintext carries `wumi1.<tag>.` in front of the value,
--      tag = sha256('patient_identifiers|<patient>|<type>|value_cipher').
--   2. `authz.decrypt_phi` strips that prefix, so every existing reader keeps
--      working and never renders the tag.
--   3. A BEFORE INSERT/UPDATE trigger on patient_identifiers binds every write and
--      REFUSES a ciphertext whose tag names a different patient. The write boundary
--      is the only place a swap can happen (clients have no write policy), so that
--      is where it is caught — including when the writer is an RPC.
--
-- Honest limits (G-79):
--   * Rows written before this migration have no tag. They read normally and are
--     re-bound on their next write; `authz.phi_binding_report()` counts them, so the
--     gap is measurable instead of assumed closed.
--   * `decrypt_phi` cannot verify context; only `decrypt_phi_bound` can. The
--     guarantee is "a move is refused at the write boundary", not "a reader detects
--     a move that already happened".
--   * Binding is per patient+type, not per tenant: a patient legitimately exists
--     across facilities, so tenant is not part of the identifier's identity.

-- ── context tag ─────────────────────────────────────────────────────────────
create or replace function authz.phi_context_tag(p_context text)
returns text
language sql
immutable
set search_path to ''
as $$
  select substr(encode(extensions.digest(p_context, 'sha256'), 'hex'), 1, 32);
$$;

revoke all on function authz.phi_context_tag(text) from public, anon, authenticated;

-- ── bound envelope ──────────────────────────────────────────────────────────
create or replace function authz.encrypt_phi_bound(p_plain text, p_context text)
returns bytea
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_key text;
begin
  if p_plain is null then
    return null;
  end if;
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'phi_dek_v1';
  if v_key is null then
    raise exception 'phi_key_not_found' using errcode = 'P0001';
  end if;
  return extensions.pgp_sym_encrypt(
    'wumi1.' || authz.phi_context_tag(p_context) || '.' || p_plain, v_key);
end;
$$;

revoke all on function authz.encrypt_phi_bound(text, text) from public, anon, authenticated;

-- Reads through this helper verify the tag. A mismatch is a security event, not a
-- rendering problem, so it raises rather than returning null.
create or replace function authz.decrypt_phi_bound(p_cipher bytea, p_context text)
returns text
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_key   text;
  v_plain text;
  v_tag   text;
begin
  if p_cipher is null then
    return null;
  end if;
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'phi_dek_v1';
  if v_key is null then
    raise exception 'phi_key_not_found' using errcode = 'P0001';
  end if;

  v_plain := extensions.pgp_sym_decrypt(p_cipher, v_key);

  -- Untagged (legacy) values pass: they predate the binding and cannot be checked.
  if v_plain not like 'wumi1.%.%' then
    return v_plain;
  end if;

  v_tag := split_part(v_plain, '.', 2);
  if v_tag <> authz.phi_context_tag(p_context) then
    raise exception 'ciphertext_context_mismatch' using errcode = 'P0001';
  end if;
  return substr(v_plain, length('wumi1.' || v_tag || '.') + 1);
end;
$$;

revoke all on function authz.decrypt_phi_bound(bytea, text) from public, anon, authenticated;

-- ── decrypt_phi: strip the binding so existing readers are untouched ────────
create or replace function authz.decrypt_phi(p_cipher bytea, p_key_name text default 'phi_dek_v1')
returns text
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_key   text;
  v_plain text;
  v_tag   text;
begin
  if p_cipher is null then
    return null;
  end if;
  select decrypted_secret into v_key from vault.decrypted_secrets where name = p_key_name;
  if v_key is null then
    raise exception 'phi_key_not_found' using errcode = 'P0001';
  end if;

  v_plain := extensions.pgp_sym_decrypt(p_cipher, v_key);

  if v_plain not like 'wumi1.%.%' then
    return v_plain;
  end if;
  v_tag := split_part(v_plain, '.', 2);
  return substr(v_plain, length('wumi1.' || v_tag || '.') + 1);
end;
$$;

revoke all on function authz.decrypt_phi(bytea, text) from public, anon, authenticated;

-- ── the write boundary: bind, or refuse a moved ciphertext ──────────────────
create or replace function authz.bind_identifier_cipher()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_context text;
  v_plain   text;
  v_tag     text;
begin
  if new.value_cipher is null then
    return new;
  end if;

  v_context := 'patient_identifiers|' || new.patient_id::text || '|' || new.type || '|value_cipher';

  v_plain := extensions.pgp_sym_decrypt(
    new.value_cipher,
    (select decrypted_secret from vault.decrypted_secrets where name = 'phi_dek_v1'));

  if v_plain like 'wumi1.%.%' then
    -- Already bound: the tag must name THIS row. A ciphertext copied from another
    -- patient (or another identifier type) fails here, whatever wrote it.
    v_tag := split_part(v_plain, '.', 2);
    if v_tag <> authz.phi_context_tag(v_context) then
      raise exception 'ciphertext_context_mismatch' using errcode = 'P0001';
    end if;
    return new;
  end if;

  new.value_cipher := authz.encrypt_phi_bound(v_plain, v_context);
  return new;
end;
$$;

revoke all on function authz.bind_identifier_cipher() from public, anon, authenticated;

drop trigger if exists trg_patient_identifiers_bind on public.patient_identifiers;
create trigger trg_patient_identifiers_bind
  before insert or update of value_cipher on public.patient_identifiers
  for each row execute function authz.bind_identifier_cipher();

-- ── measurement, so G-79 is a number and not a hope ────────────────────────
create or replace function authz.phi_binding_report()
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select jsonb_build_object(
    'identifiers_total', count(*),
    'identifiers_bound', count(*) filter (
      where value_cipher is not null
        and extensions.pgp_sym_decrypt(value_cipher,
              (select decrypted_secret from vault.decrypted_secrets where name = 'phi_dek_v1'))
            like 'wumi1.%.%'),
    'identifiers_unbound', count(*) filter (
      where value_cipher is not null
        and extensions.pgp_sym_decrypt(value_cipher,
              (select decrypted_secret from vault.decrypted_secrets where name = 'phi_dek_v1'))
            not like 'wumi1.%.%'))
  from public.patient_identifiers;
$$;

revoke all on function authz.phi_binding_report() from public, anon, authenticated;
