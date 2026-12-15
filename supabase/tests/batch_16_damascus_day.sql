-- Batch 16 — the Damascus day, with the server on UTC (owner, 2026-12-16).
--
-- Found by accident, and it is a live defect: production's PostgreSQL
-- `TimeZone` is **UTC**, while the whole app reasons in `Asia/Damascus`. Between
-- 21:00 and 24:00 UTC the two dates differ, and `report_member`'s "one report
-- per person per group per day" compared a **Damascus** day against a
-- `created_at::date` that PostgreSQL derived in UTC — so for three hours every
-- night the dedupe missed, and a member could file the same report twice.
--
-- This suite is deliberately written to fail in **any** hour, not only in that
-- window: it runs with the session timezone set to UTC (as production does) and
-- plants the first report at **00:30 Damascus today**, which is always
-- 21:30 UTC *yesterday*. A UTC-derived day therefore cannot match, and only the
-- Damascus cast can.
--
-- Run against the isolated harness; it cleans up after itself.

drop table if exists public.zz_day_check;
create table public.zz_day_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  -- The server's own timezone, exactly as production runs it.
  ua uuid := gen_random_uuid();
  ub uuid := gen_random_uuid();
  g1 uuid;
  first_created timestamptz;
  raised text;
  n int;
begin
  perform set_config('timezone', 'UTC', true);

  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-day-' || x.id || '@khatwa.test', 'x', now(),
         now(), jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua, 'حسن'), (ub, 'بشار')) as x(id, nm);

  -- The group must exist before the report, and `create_group` knows the caller
  -- from the claims — so as in production, `create_group` and `report_member`
  -- run as the authenticated member while the fixtures around them do not.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  g1 := (public.create_group('مجموعة اليوم', 10, 'private')).id;
  execute 'reset role';
  insert into public.group_members (group_id, user_id, role)
  values (g1, ub, 'member');

  -- 00:30 Damascus today: its UTC date is *yesterday*, always.
  first_created := (
    ((now() at time zone 'Asia/Damascus')::date + time '00:30')
      at time zone 'Asia/Damascus'
  );
  insert into public.reports (reporter_id, reported_id, group_id, reason,
                              created_at)
  values (ua, ub, g1, 'اسم مخالف', first_created);

  insert into public.zz_day_check (name, ok, detail)
  values ('the fixture sits in today''s Damascus day, on yesterday''s UTC day',
    (first_created at time zone 'Asia/Damascus')::date
      = (now() at time zone 'Asia/Damascus')::date
    and first_created::date <> (now() at time zone 'Asia/Damascus')::date,
    'damascus=' || (first_created at time zone 'Asia/Damascus')::date
      || ' utc=' || first_created::date);

  -- The second report must be refused: it is the same person, the same group,
  -- the same Damascus day.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.report_member(g1, ub, 'سبب آخر');
    raised := 'accepted';
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';

  insert into public.zz_day_check (name, ok, detail)
  values ('a second report in the same Damascus day is refused, on a UTC server',
          raised = 'already_reported_today', coalesce(raised, 'no answer'));

  -- And the app-wide report's own cap is a rolling window, so it is unaffected:
  -- the same day cannot make it stricter or looser.
  select count(*) into n from public.reports where reporter_id = ua;
  insert into public.zz_day_check (name, ok, detail)
  values ('the refused second report wrote nothing', n = 1, 'rows=' || n);

  -- Cleanup
  delete from public.reports where group_id = g1;
  delete from public.groups where id = g1;
  delete from auth.users where id in (ua, ub);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_day_check order by n;

drop table public.zz_day_check;
