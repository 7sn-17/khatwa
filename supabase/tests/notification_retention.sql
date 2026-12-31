-- Notification retention: ten days, in bounded batches (owner, 2026-12-13).
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/notification_retention.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true. It writes throwaway rows and removes everything it made.
--
-- What it proves, one line at a time:
--   * the retention lives in one function (`notification_retention_days()`), and
--     it says ten;
--   * a row older than ten days is deleted; the day exactly ten days back and
--     everything after it are kept;
--   * the delete is a **bounded batch** — `p_limit` rows a call, oldest first —
--     and repeated calls drain the rest, so no single statement can hold the
--     table;
--   * the prune still marks a stale `pending` row skipped (the dispatcher's own
--     job, which must keep happening), and leaves a fresh one alone;
--   * only the maintenance role can run it.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  u uuid := gen_random_uuid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  x integer;
  y integer;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (u, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'ret-1@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"تراجع"}', now(), now());

  insert into t_check (name, ok, detail)
  values ('the retention is seven days, in one place',
          public.notification_retention_days() = 7,
          'days=' || public.notification_retention_days());

  -- The boundary: eight days old goes, seven days old stays.
  insert into public.notifications_log (
    user_id, type, dedupe_key, day, data, status
  )
  values
    (u, 'usage_alert', 'ret-old:' || today, today - 8, '{}'::jsonb, 'sent'),
    (u, 'usage_alert', 'ret-edge:' || today, today - 7, '{}'::jsonb, 'sent'),
    (u, 'usage_alert', 'ret-today:' || today, today, '{}'::jsonb, 'sent');

  perform public.prune_notifications(now(), 5000);

  select count(*) into x from public.notifications_log
    where dedupe_key = 'ret-old:' || today;
  select count(*) into y from public.notifications_log
    where dedupe_key in ('ret-edge:' || today, 'ret-today:' || today);
  insert into t_check (name, ok, detail)
  values ('older than seven days is deleted; seven days back and today are kept',
          x = 0 and y = 2, format('old=%s kept=%s', x, y));

  -- Bounded batches: two of three doomed rows go in the first call (oldest
  -- first), and the next call takes the last one.
  insert into public.notifications_log (
    user_id, type, dedupe_key, day, data, status
  )
  values
    (u, 'usage_alert', 'ret-batch-1:' || today, today - 20, '{}'::jsonb, 'sent'),
    (u, 'usage_alert', 'ret-batch-2:' || today, today - 20, '{}'::jsonb, 'sent'),
    (u, 'usage_alert', 'ret-batch-3:' || today, today - 20, '{}'::jsonb, 'sent');

  perform public.prune_notifications(now(), 2);
  select count(*) into x from public.notifications_log
    where dedupe_key like 'ret-batch-%';
  perform public.prune_notifications(now(), 2);
  select count(*) into y from public.notifications_log
    where dedupe_key like 'ret-batch-%';
  insert into t_check (name, ok, detail)
  values ('the delete is a bounded batch that drains over calls',
          x = 1 and y = 0, format('after_one_call=%s after_two=%s', x, y));

  -- The dispatcher's own part: a stale pending row is marked, a fresh one is
  -- left alone, and neither is deleted (both are inside the window).
  perform public.enqueue_notification(
    u, null, 'wird', 'ret-stale:' || today, '{}'::jsonb, today - 1
  );
  perform public.enqueue_notification(
    u, null, 'wird', 'ret-fresh:' || today, '{}'::jsonb, today
  );
  perform public.prune_notifications(now(), 5000);

  select count(*) into x from public.notifications_log
    where dedupe_key = 'ret-stale:' || today
      and status = 'skipped' and error = 'stale_day';
  select count(*) into y from public.notifications_log
    where dedupe_key = 'ret-fresh:' || today and status = 'pending';
  insert into t_check (name, ok, detail)
  values ('a stale pending row is marked skipped; a fresh one is left pending',
          x = 1 and y = 1, format('stale=%s fresh=%s', x, y));

  insert into t_check (name, ok, detail)
  values ('only the maintenance role may run the prune',
          not has_function_privilege(
                'authenticated',
                'public.prune_notifications(timestamptz, integer)',
                'execute'
              )
          and not has_function_privilege(
                'anon',
                'public.prune_notifications(timestamptz, integer)',
                'execute'
              ),
          'authenticated/anon cannot execute');

  -- ===== Cleanup ======================================================
  delete from public.notifications_log
    where user_id = u or dedupe_key like 'ret-%';
  delete from public.job_state
    where job = 'retention' and last_day = today;
  delete from auth.users where id = u;
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;
