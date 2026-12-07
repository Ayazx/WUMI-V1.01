-- Patients saw their CNIC as `wumi1.<32-hex tag>.<number>` on the health card. Every identifier is
-- stored bound (migration 135), and authz.decrypt_phi must strip that envelope for every reader. A
-- database still running the 017 body returns it raw. This re-asserts the 135 body; it changes nothing
-- where 135 is already in force.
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
