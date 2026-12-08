-- Matrix D73: one chart render spends about 14 clinical_read calls (summary, timeline, care thread,
-- consultation, diagnoses, care plans, immunizations, certificates, referrals, refills, reported
-- history, symptom summaries, ...) against a shared 600/hour budget: about 40 renders. Every save,
-- order or sign re-renders the chart, so a doctor ran out mid-clinic and then every chart read, and
-- the prescribing safety check, failed with rate_limited.
-- The general 600/hour clinical_read budget becomes 3000/hour here, in one place. Stricter limits on
-- the same bucket (certificate verification's 120/hour) are kept as written.
-- DECISION for the owner: the exact budget (anti-bulk-read control vs a full outpatient list).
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
$function$

;
