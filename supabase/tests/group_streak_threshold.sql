-- Group streak threshold (owner, 2026-12-29): a day succeeds when at least
-- 70% of expected members completed their wird; below 70% breaks the streak.
-- Personal freezes do not rescue or block the group outcome.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  uids uuid[] := '{}'::uuid[];
  u uuid;
  i integer;
  g uuid := gen_random_uuid();
  d date := (now() at time zone 'Asia/Damascus')::date - 10;
  n integer;
  streak integer;
  row public.group_day_results;
begin
  for i in 1..10 loop
    u := gen_random_uuid();
    uids := array_append(uids, u);
    insert into auth.users (
      id, instance_id, aud, role, email, encrypted_password,
      email_confirmed_at, last_sign_in_at, raw_app_meta_data,
      raw_user_meta_data, created_at, updated_at
    )
    values (
      u, '00000000-0000-0000-0000-000000000000', 'authenticated',
      'authenticated', 'gst-' || i || '@khatwa.test', 'x', now(), now(),
      '{"provider":"google"}'::jsonb,
      ('{"full_name":"عضو ' || i || '"}')::jsonb,
      now(), now()
    );
  end loop;

  insert into public.groups
    (id, name, type, invite_code, pages_per_day, admin_id)
  values
    (g, 'مج-عتبة-70', 'private',
     lpad((random() * 8999 + 1000)::int::text, 4, '0'), 1, uids[1]);
  update public.groups
  set created_at = now() - interval '30 days'
  where id = g;
  insert into public.group_members (group_id, user_id, role)
  select g, x, case when x = uids[1] then 'admin' else 'member' end
  from unnest(uids) as x;

  -- Day 1: 7 of 10 completed = exactly 70% -> succeeds.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status
  )
  select g, x, d, 1, 1,
    case when row_number() over (order by x) <= 7
      then 'completed' else 'missed' end
  from unnest(uids) as x;
  perform public.finalize_group_day(g, d);
  select * into row from public.group_day_results
  where group_id = g and day = d;
  perform public.recompute_streaks(g);
  select group_streak into streak from public.groups where id = g;
  insert into t_check (name, ok, detail)
  values ('1.1 exactly 70% completed succeeds and increments the streak',
    row.succeeded and not row.broken and not row.froze and streak = 1,
    format('succeeded=%s broken=%s streak=%s',
           row.succeeded, row.broken, streak));

  -- Day 2: 6 of 10 completed = 60% -> breaks and notifies once per member.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status
  )
  select g, x, d + 1, 1, 1,
    case when row_number() over (order by x) <= 6
      then 'completed' else 'pending' end
  from unnest(uids) as x;
  perform public.finalize_group_day(g, d + 1);
  select * into row from public.group_day_results
  where group_id = g and day = d + 1;
  select count(*) into n from public.notifications_log
  where group_id = g and day = d + 1 and type = 'group_broken';
  insert into t_check (name, ok, detail)
  values ('1.2 60% completed breaks and queues group_broken for every member',
    row.broken and not row.succeeded and n = 10,
    format('broken=%s notices=%s', row.broken, n));

  -- A late completion repairs day 2 to 7 of 10 (70%): re-finalize succeeds
  -- and clears the still-pending break notices.
  update public.daily_assignments
  set status = 'completed'
  where group_id = g and assignment_date = d + 1
    and user_id = (
      select a.user_id
      from public.daily_assignments a
      where a.group_id = g and a.assignment_date = d + 1
        and a.status = 'missed'
      order by a.user_id
      limit 1
    );
  perform public.finalize_group_day(g, d + 1);
  select * into row from public.group_day_results
  where group_id = g and day = d + 1;
  select count(*) into n from public.notifications_log
  where group_id = g and day = d + 1 and type = 'group_broken';
  perform public.recompute_streaks(g);
  select group_streak into streak from public.groups where id = g;
  insert into t_check (name, ok, detail)
  values ('1.3 repairing the day to 70% succeeds and clears pending breaks',
    row.succeeded and not row.broken and n = 0 and streak = 2,
    format('succeeded=%s notices=%s streak=%s',
           row.succeeded, n, streak));

  -- A frozen member is not a completion: 7 completed + 1 frozen + 2 missed
  -- still succeeds (7 of 10 = 70%), and no group_frozen notice is emitted.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status
  )
  select g, x, d + 2, 1, 1,
    case
      when row_number() over (order by x) <= 7 then 'completed'
      when row_number() over (order by x) = 8 then 'frozen'
      else 'missed'
    end
  from unnest(uids) as x;
  perform public.finalize_group_day(g, d + 2);
  select * into row from public.group_day_results
  where group_id = g and day = d + 2;
  select count(*) into n from public.notifications_log
  where group_id = g and day = d + 2 and type = 'group_frozen';
  insert into t_check (name, ok, detail)
  values ('1.4 a frozen member does not lower a 70% success or send freeze',
    row.succeeded and not row.broken and n = 0,
    format('succeeded=%s frozen_notices=%s', row.succeeded, n));

  -- Below the threshold a frozen member does not rescue the group.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status
  )
  select g, x, d + 3, 1, 1,
    case
      when row_number() over (order by x) <= 6 then 'completed'
      when row_number() over (order by x) = 7 then 'frozen'
      else 'missed'
    end
  from unnest(uids) as x;
  perform public.finalize_group_day(g, d + 3);
  select * into row from public.group_day_results
  where group_id = g and day = d + 3;
  insert into t_check (name, ok, detail)
  values ('1.5 60% completed with a frozen member still breaks the group',
    row.broken and not row.succeeded and not row.froze,
    format('broken=%s succeeded=%s froze=%s',
           row.broken, row.succeeded, row.froze));

  delete from public.notifications_log where group_id = g;
  delete from public.groups where id = g;
  delete from auth.users where id = any(uids);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
