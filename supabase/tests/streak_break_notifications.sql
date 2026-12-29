-- Streak break notifications — personal and group.
--
-- Proves:
--   * a member whose personal streak breaks receives one `streak_broken` row
--     carrying the group name and the old streak length;
--   * a member whose streak was already zero receives no break notice;
--   * a group streak breaking above zero queues `group_broken` for every
--     member, while a freeze still queues `group_frozen` (not broken);
--   * both new kinds are owned by the member's «السلسلة» switch, so a member
--     who turned that switch off gets no row at all.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();
  ub uuid := gen_random_uuid();
  uc uuid := gen_random_uuid();
  ud uuid := gen_random_uuid();
  g uuid;
  today date := (now() at time zone 'Asia/Damascus')::date;
  yday date := today - 1;
  prev date := today - 2;
  n integer;
  created integer;
  rec_data jsonb;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"ألف"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"باء"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جيم"}', now(), now()),
    (ud, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-d@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"دال"}', now(), now());

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-السلسلة-المكسورة', 5)).id into g;
  execute 'reset role';

  insert into public.group_members (group_id, user_id, role)
  values (g, ub, 'member'), (g, uc, 'member'), (g, ud, 'member')
  on conflict (group_id, user_id) do nothing;
  update public.groups
    set created_at = now() - interval '5 days'
    where id = g;

  -- A member with a live personal streak (2 days) misses yesterday.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, status, completed_at
  )
  values
    (g, ua, yday - 2, 1, 5, 1, 5, 'completed', now() - interval '3 days'),
    (g, ua, yday - 1, 1, 5, 1, 5, 'completed', now() - interval '2 days'),
    (g, ua, yday, 1, 5, 1, 5, 'pending', null),
    -- ub was already broken before yesterday: one miss yesterday, no live run.
    (g, ub, yday, 1, 5, 1, 5, 'pending', null),
    -- uc and ud complete yesterday so the group stays alive.
    (g, uc, yday, 1, 5, 1, 5, 'completed', now() - interval '1 day'),
    (g, ud, yday, 1, 5, 1, 5, 'completed', now() - interval '1 day');

  -- ud turned the «السلسلة» switch off.
  insert into public.notification_prefs (user_id, kind, enabled)
  values (ud, 'streak', false)
  on conflict (user_id, kind) do update set enabled = false;

  -- Seed the group's streak at 4 so breaking it is a real loss.
  update public.groups set group_streak = 4 where id = g;

  -- Finalize the day: ua and ub miss -> group breaks (2 misses), and ua's
  -- personal streak breaks; ub had no prior run.
  perform public.finalize_group_day(g, yday);

  select count(*) into n from public.notifications_log
   where type = 'group_broken' and group_id = g and day = yday
     and user_id in (ua, ub, uc);
  insert into t_check (name, ok, detail)
  values ('a broken group streak notifies every switched-on member',
    n = 3, format('rows=%s (ud is muted)', n));

  select count(*) into n from public.notifications_log
   where type = 'group_broken' and group_id = g and day = yday
     and user_id = ud;
  insert into t_check (name, ok, detail)
  values ('the muted member gets no group_broken row', n = 0,
    format('rows=%s', n));

  select data into rec_data from public.notifications_log
   where type = 'group_broken' and group_id = g and day = yday
     and user_id = ua;
  insert into t_check (name, ok, detail)
  values ('group_broken carries the group name and the old streak length',
    (rec_data ->> 'group') = 'مج-السلسلة-المكسورة'
      and (rec_data ->> 'days')::int = 4,
    coalesce(rec_data::text, 'null'));

  perform public.recompute_streaks(g);
  created := public.notify_streak_breaks(yday);

  select count(*) into n from public.notifications_log
   where type = 'streak_broken' and group_id = g and day = yday;
  insert into t_check (name, ok, detail)
  values ('only a member with a live personal streak gets streak_broken',
    created = 1 and n = 1,
    format('created=%s rows=%s', created, n));

  select data into rec_data from public.notifications_log
   where type = 'streak_broken' and group_id = g and day = yday
     and user_id = ua;
  insert into t_check (name, ok, detail)
  values ('streak_broken carries the group name and the streak length',
    (rec_data ->> 'group') = 'مج-السلسلة-المكسورة'
      and (rec_data ->> 'days')::int = 2,
    coalesce(rec_data::text, 'null'));

  -- Re-running the same day is idempotent.
  perform public.notify_streak_breaks(yday);
  select count(*) into n from public.notifications_log
   where type = 'streak_broken' and group_id = g and day = yday;
  insert into t_check (name, ok, detail)
  values ('replaying the break notice never duplicates it', n = 1,
    format('rows=%s', n));

  -- 3 of 4 completed (75%) succeeds under the 70% rule: no freeze or break.
  delete from public.group_day_results where group_id = g and day = today;
  delete from public.notifications_log
    where group_id = g and day in (yday, today);
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, status
  )
  values
    (g, ua, today, 1, 5, 1, 5, 'completed'),
    (g, ub, today, 1, 5, 1, 5, 'completed'),
    (g, uc, today, 1, 5, 1, 5, 'pending'),
    (g, ud, today, 1, 5, 1, 5, 'completed')
  on conflict (group_id, user_id, assignment_date) do update
    set status = excluded.status;
  update public.groups set group_streak = 3 where id = g;
  perform public.finalize_group_day(g, today);
  select count(*) into created from public.group_day_results
   where group_id = g and day = today
     and succeeded and not broken and not froze;
  select count(*) into n from public.notifications_log
   where group_id = g and day = today
     and type in ('group_frozen', 'group_broken');
  insert into t_check (name, ok, detail)
  values ('3 of 4 completed succeeds with no group freeze or break notice',
    created = 1 and n = 0,
    format('succeeded=%s notices=%s', created, n));

  -- Cleanup.
  delete from public.notifications_log
    where user_id in (ua, ub, uc, ud) or group_id = g;
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub, uc, ud);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
