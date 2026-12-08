-- FB-D46: functions that cap clinical_read below the general budget (120/h or 300/h) shared the general
-- counter, which one doctor's chart renders push past 120 within minutes. Certificate verification then
-- answered rate_limited on its first use, and the rehabilitation page silently lost its entitlement panel.
-- Each stricter cap now counts in its own bucket; the general 3000/h budget is unchanged.
CREATE OR REPLACE FUNCTION authz.rate_limit(p_bucket text, p_limit integer, p_window_seconds integer)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid    uuid := (select auth.uid());
  v_window timestamptz;
  v_count  integer;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  -- The window is anchored to the epoch so two concurrent callers always compute the same bucket start
  -- without a lock or a round trip.
  if p_bucket = 'clinical_read' and p_limit >= 600 then
    p_limit := greatest(p_limit, 3000);
  elsif p_bucket = 'clinical_read' then
    -- A stricter cap (certificate verification 120/h, rehab governance 300/h, ...) counts its own calls:
    -- on the shared counter, ordinary chart renders used it up and those reads failed (FB-D46).
    p_bucket := 'clinical_read:' || p_limit::text;
  end if;

  v_window := to_timestamp(floor(extract(epoch from now()) / p_window_seconds) * p_window_seconds);

  -- INSERT ... ON CONFLICT, never count-then-insert: the race-free shape the claim probe already uses.
  insert into public.rate_limit_counters (actor_uid, bucket, window_start, attempt_count)
  values (v_uid, p_bucket, v_window, 1)
  on conflict (actor_uid, bucket, window_start)
  do update set attempt_count = public.rate_limit_counters.attempt_count + 1
  returning attempt_count into v_count;

  if v_count > p_limit then
    raise exception 'rate_limited' using errcode = 'P0001';
  end if;

  return v_count;
end;
$function$;
