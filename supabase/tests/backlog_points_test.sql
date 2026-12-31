-- Backlog pages: every two completed backlog pages today earn one point; an odd
-- page waits for a second backlog page the same day. Due pages and mazayada
-- stay separate, and the points source matches the day's total.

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
  g uuid;
  a_id uuid;
  ps record;
  pts integer;
  wp integer;
  bp integer;
  expected integer;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values (
    u, '00000000-0000-0000-0000-000000000000', 'authenticated',
    'authenticated', 'backlog@khatwa.test', 'x', now(), now(),
    '{"provider":"google"}', '{"full_name":"متأخر"}', now(), now()
  );
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-التراكم', 5)).id into g;
  execute 'reset role';
  update public.daily_assignments
    set start_page = 20, end_page = 30, start_pointer = 19,
        due_start_page = 26, due_end_page = 30,
        status = 'pending', completed_at = null
    where group_id = g and user_id = u and assignment_date = today
    returning id into a_id;

  -- 1 backlog page: 0 backlog points.
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  perform public.record_reading_page(a_id, 20);
  execute 'reset role';
  select coalesce(points, 0), coalesce(backlog_points, 0)
    into pts, bp from public.global_points_days where user_id = u and day = today;
  insert into t_check (name, ok, detail)
  values ('one backlog page earns zero',
    pts = 0 and bp = 0,
    format('points=%s backlog=%s', pts, bp));

  -- 2nd backlog page: 1 point.
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  perform public.record_reading_page(a_id, 21);
  execute 'reset role';
  select coalesce(points, 0), coalesce(backlog_points, 0)
    into pts, bp from public.global_points_days where user_id = u and day = today;
  insert into t_check (name, ok, detail)
  values ('two backlog pages earn one point',
    pts = 1 and bp = 1,
    format('points=%s backlog=%s', pts, bp));

  -- 3rd backlog page: still 1 point.
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  perform public.record_reading_page(a_id, 22);
  execute 'reset role';
  select coalesce(points, 0), coalesce(backlog_points, 0)
    into pts, bp from public.global_points_days where user_id = u and day = today;
  insert into t_check (name, ok, detail)
  values ('three backlog pages keep one point',
    pts = 1 and bp = 1,
    format('points=%s backlog=%s', pts, bp));

  -- 4th backlog page: 2 points; due page adds its own 2 points on top.
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  perform public.record_reading_page(a_id, 23);
  perform public.record_reading_page(a_id, 26);
  execute 'reset role';
  select coalesce(points, 0), coalesce(wird_points, 0), coalesce(backlog_points, 0)
    into pts, wp, bp from public.global_points_days where user_id = u and day = today;
  insert into t_check (name, ok, detail)
  values ('four backlog pages = 2 points, due page = 2 due points',
    pts = 4 and wp = 2 and bp = 2,
    format('points=%s wird=%s backlog=%s', pts, wp, bp));

  -- Points source names backlog separately and sums exactly to the day.
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  select * into ps from public.my_points_sources_today();
  execute 'reset role';
  expected := ps.wird + ps.extra + ps.adhkar + ps.streak + ps.weekly
    + ps.invitations + ps.adjustments + ps.losses + ps.backlog;
  insert into t_check (name, ok, detail)
  values ('points source displays backlog and matches today ranking total',
    ps.backlog = 2 and ps.wird = 2 and ps.total = 4 and expected = ps.total
      and ps.total = (
        select points::int from public.adjusted_global_points_days
        where user_id = u and day = today
      ),
    format('total=%s backlog=%s sum=%s', ps.total, ps.backlog, expected));

  delete from public.notifications_log where user_id = u or group_id = g;
  delete from public.global_points_days where user_id = u;
  delete from public.page_reads where user_id = u;
  delete from public.groups where id = g;
  delete from auth.users where id = u;
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
