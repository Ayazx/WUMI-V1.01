-- G-79 backfill — bind the ciphertext rows written before the triggers existed.
--
--   psql -v mode=dry_run -f scripts/backfill_phi_binding.sql   -- counts only, writes nothing
--   psql -v mode=apply   -f scripts/backfill_phi_binding.sql   -- rewrites unbound rows
--
-- A script, not a migration: it decrypts and re-encrypts every ciphertext row, which belongs in a
-- maintenance window with a number read out first, not in a deploy that runs unattended.
-- Safe to run twice: bound rows are skipped, and a trigger accepts a row's own bound value.
\set ON_ERROR_STOP on

select set_config('wumi.mode', coalesce(:'mode', 'dry_run'), false);

do $$
declare
  r      record;
  v_key  text := (select decrypted_secret from vault.decrypted_secrets where name = 'phi_dek_v1');
  v_n    int;
  v_mode text := current_setting('wumi.mode', true);
begin
  for r in
    select c.table_name, c.column_name
      from information_schema.columns c
     where c.table_schema = 'public'
       and c.column_name like '%\_cipher'
     order by c.table_name, c.column_name
  loop
    execute format(
      'select count(*) from public.%1$I where %2$I is not null
         and split_part(extensions.pgp_sym_decrypt(%2$I, %3$L), %4$L, 1) <> %5$L',
      r.table_name, r.column_name, v_key, '.', 'wumi1') into v_n;

    if v_n = 0 then
      continue;
    end if;

    raise notice '%: % unbound row(s)', r.table_name || '.' || r.column_name, v_n;

    if v_mode = 'apply' then
      -- Re-assign the column to itself: the BEFORE trigger decrypts, sees no tag, and binds it to
      -- this row. The write path is the one every future save takes, so the backfill cannot produce
      -- an envelope the triggers would later reject.
      execute format('update public.%1$I set %2$I = %2$I where %2$I is not null', r.table_name, r.column_name);
    end if;
  end loop;
end;
$$;

select authz.phi_binding_report() as report;
