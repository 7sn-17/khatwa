-- The usage alert tells the truth, and rings at most once a day (owner,
-- 2026-12-13).
--
-- **What actually happened.** No fake numbers were ever *computed*: the free
-- plan's limit is 500 MB and the database is 18 MB, so the real percentage is
-- 3.65 %. The fake 9999.99 % came from a **test**: `tests/phase_1_5_notifications.sql`
-- temporarily sets `usage_limits.db_bytes = 1` to exercise the threshold, which
-- makes the real 19 MB read as 1,911,774,700 % — and the hard cap
-- `least(…, 9999.99)` turned that into exactly the number that reached the
-- owner's phone. The alert itself was then queued to **every app admin** (the
-- owner included) and its cleanup deleted the rows of the suite's *fixture*
-- users only, so the owner's copy survived and was pushed.
--
-- **The fixes.**
--   * the test cleans up every recipient it caused (see the suite), so no alert
--     from a test can reach a phone again;
--   * the `least(…, 9999.99)` cap is gone: a percentage is what it is, and the
--     notification now carries the measurement itself — the used value in a
--     human unit, next to the limit — so an alert never has to be read as a bare
--     percent (and a misconfigured limit is visible at sight);
--   * **one alert per metric per day**: the dedupe key drops the threshold, so
--     crossing 70 % and then 90 % on the same day still records both bands in
--     `usage_alerts` and still pauses non-essential notifications, but the admin
--     is notified once (the owner's rule).
--
-- The threshold logic, the 70/90 bands, the pause flag and the alert table are
-- otherwise untouched.

-- The alert to the app admins, now carrying the measurement it is about.
drop function if exists public.enqueue_usage_alert(date, text, integer, numeric, bigint);

create function public.enqueue_usage_alert(
  p_day date,
  p_metric text,
  p_threshold integer,
  p_percent numeric,
  p_used bigint,
  p_limit bigint
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer;
begin
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    p.id,
    null,
    'usage_alert',
    -- One per metric per day per admin: the threshold is deliberately *not* in
    -- the key, so a breach that deepens through the day tells the admin once.
    'usage:' || p_day || ':' || p_metric || ':' || p.id,
    (now() at time zone 'Asia/Damascus')::date,
    jsonb_build_object(
      'metric', p_metric,
      'threshold', p_threshold,
      'percent', p_percent,
      'used', p_used,
      'limit', p_limit
    )
  from public.profiles p
  where p.is_app_admin
  on conflict (dedupe_key) do nothing;
  get diagnostics created = row_count;
  return created;
end;
$fn$;

comment on function public.enqueue_usage_alert(date, text, integer, numeric, bigint, bigint) is
  'Queues one usage alert per metric per day to every app admin (the key drops the threshold on purpose). Carries the percentage, the used value and the limit, so the notification can say the measurement rather than a bare percent.';

revoke all on function public.enqueue_usage_alert(date, text, integer, numeric, bigint, bigint)
  from public;
revoke all on function public.enqueue_usage_alert(date, text, integer, numeric, bigint, bigint)
  from anon, authenticated;

-- The threshold check: the same bands, an honest percentage, the measurement
-- passed on with it.
create or replace function public.check_usage_thresholds(p_day date)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  u public.usage_daily;
  rec record;
  pct numeric;
  band integer;
  created integer := 0;
begin
  select * into u from public.usage_daily where day = p_day;
  if u.day is null then
    return 0;
  end if;

  for rec in
    select
      l.metric,
      l.limit_value,
      case l.metric
        when 'db_bytes' then u.db_bytes
        when 'mau' then u.mau::bigint
        when 'edge_invocations' then u.notify_pokes::bigint
        when 'realtime_messages' then u.realtime_messages
        else 0
      end as used
    from public.usage_limits l
  loop
    if rec.limit_value <= 0 or rec.used is null then
      continue;
    end if;

    -- The percentage is what it is: no display cap turns a real breach into a
    -- strange-looking number, and the alert carries the measurement too.
    pct := round(rec.used * 100.0 / rec.limit_value, 2);
    if pct >= 90 then
      band := 90;
    elsif pct >= 70 then
      band := 70;
    else
      continue;
    end if;

    insert into public.usage_alerts (
      day, metric, threshold, used, limit_value, percent
    )
    values (p_day, rec.metric, band, rec.used, rec.limit_value, pct)
    on conflict (day, metric, threshold) do nothing;

    if found then
      created := created + 1;

      if band = 90 then
        insert into public.feature_flags (key, enabled, note, updated_at)
        values (
          'notifications_paused', true,
          'auto: ' || rec.metric || ' at ' || pct || '% on ' || p_day,
          now()
        )
        on conflict (key) do update
          set enabled = true, note = excluded.note, updated_at = now();
      end if;

      created := created + public.enqueue_usage_alert(
        p_day, rec.metric, band, pct, rec.used, rec.limit_value
      );
    end if;
  end loop;

  return created;
end;
$fn$;

comment on function public.check_usage_thresholds(date) is
  'Records the 70/90 bands a day crossed, pauses non-essential notifications at 90, and queues one usage alert per metric per day (the alert carries the measurement, and an honest percentage).';

revoke all on function public.check_usage_thresholds(date) from public;
revoke all on function public.check_usage_thresholds(date) from anon, authenticated;

-- ===========================================================================
-- The poke trigger is a trigger, not an RPC
-- ===========================================================================

-- `notify_after_insert` is fired by the `notifications_poke_once` trigger on
-- `notifications_log` and needs no EXECUTE grant to do its job (a trigger runs
-- as the table's owner). It has been carrying the default PUBLIC grant, so a
-- client could call it directly and poke the sender with nothing written — the
-- one leak the phase 1.5 suite's "every internal RPC is hidden" check kept
-- flagging while its list drifted behind the newer client API.
revoke all on function public.notify_after_insert() from public;
revoke all on function public.notify_after_insert() from anon, authenticated;
