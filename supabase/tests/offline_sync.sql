-- Full offline mode server support: delayed actions keep their real day/time,
-- validate future/expired timestamps, repair a frozen day, and credit on the
-- historical day.
create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  um uuid := gen_random_uuid();
  g uuid;
  today date := (now() at time zone 'Asia/Damascus')::date;
  d1 date := (now() at time zone 'Asia/Damascus')::date - 1;
  d2 date := (now() at time zone 'Asia/Damascus')::date - 2;
  a1 uuid;
  a2 uuid;
  a_today uuid;
  b public.bids;
  res jsonb;
  err text;
  x int;
  y bigint;
  z bigint;
  ok boolean;
  stamp timestamptz;
  dcheck date;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  values (um, '00000000-0000-0000-0000-000000000000', 'authenticated',
    'authenticated', 'offline-u@khatwa.test', 'x', now(), now(),
    '{"provider":"google"}', '{"full_name":"دون اتصال"}', now(), now());

  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-دون-اتصال', 5)).id into g;
  execute 'reset role';
  select id into a_today from public.daily_assignments
    where group_id = g and user_id = um and assignment_date = today;
  delete from public.daily_assignments where id = a_today;

  -- Yesterday's wird, finished offline at 23:50 and synced today.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, start_pointer
  ) values (g, um, d1, 1, 5, 1, 5, 0) returning id into a1;
  stamp := (d1 + time '23:50') at time zone 'Asia/Damascus';
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a1, 'offline-wird-0001', stamp);
  execute 'reset role';
  select status, (completed_at at time zone 'Asia/Damascus')::date
    into err, dcheck from public.daily_assignments where id = a1;
  select coalesce(points, 0), coalesce(pages, 0) into y, z
    from public.global_points_days where user_id = um and day = d1;
  select coalesce(page_pointer, 0) into x
    from public.user_progress where user_id = um;
  insert into t_check (name, ok, detail)
  values ('1.1 late offline finish lands on its own day with points/pages/pointer',
    err = 'completed' and dcheck = d1 and z = 5 and y >= 10 and x = 5
      and not exists (select 1 from public.global_points_days
                      where user_id = um and day = today),
    format('status=%s day=%s pts=%s pages=%s ptr=%s', err, dcheck, y, z, x));

  -- A page read offline yesterday is accepted with its real day; a future
  -- timestamp is refused.
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select public.record_reading_page(a1, 2, stamp) into ok;
  begin
    perform public.record_reading_page(
      a1, 3, now() + interval '1 hour'
    );
    err := null;
  exception when others then err := sqlerrm; end;
  execute 'reset role';
  select count(*) into x from public.page_reads
    where user_id = um and day = d1 and page = 2;
  insert into t_check (name, ok, detail)
  values ('1.2 late page keeps its day; future client time is refused',
    x = 1 and err = 'invalid_client_time',
    format('read_rows=%s err=%s', x, coalesce(err, 'none')));

  -- Late adhkar keeps yesterday and refuses too-old/future time.
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select public.record_adhkar_item(
    'sleep', 's1', 1, 15, stamp - interval '1 minute', stamp
  ) into ok;
  execute 'reset role';
  select count(*) into x from public.adhkar_item_completions
    where user_id = um and day = d1 and category = 'sleep' and item_id = 's1';
  insert into t_check (name, ok, detail)
  values ('1.3 late adhkar is stored on its real day',
    ok and x = 1, format('inserted=%s rows=%s', ok, x));

  -- Late bid and confirmation for yesterday's assignment.
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select * into b from public.place_bid(a1, 2, stamp + interval '1 minute');
  select public.complete_mazayada(a1, stamp + interval '2 minutes') into x;
  execute 'reset role';
  select status, day into err, stamp from public.bids where id = b.id;
  select coalesce(personal_page_pointer, 0) into x from public.group_members
    where group_id = g and user_id = um;
  select coalesce(pages, 0), coalesce(extra_points, 0) into y, z
    from public.global_points_days where user_id = um and day = d1;
  insert into t_check (name, ok, detail)
  values ('1.4 offline bid/confirmation stay on yesterday and move the pointer',
    err = 'completed' and (stamp at time zone 'Asia/Damascus')::date = d1
      and x = 7 and y = 7 and z = 2,
    format('status=%s pointer=%s pages=%s extra=%s', err, x, y, z));

  -- A day frozen at midnight is repaired by a late offline finish: freeze
  -- restored, absence penalty cleared, day completed and scored.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, start_pointer, status
  ) values (g, um, d2, 6, 10, 6, 10, 0, 'frozen') returning id into a2;
  insert into public.member_adjustments (
    user_id, day, points_delta, pages_delta, reason
  ) values (um, d2, -10, 0, 'absence_penalty');
  update public.user_progress
    set freeze_available = 0, personal_streak = 1
    where user_id = um;
  perform public.refresh_global_total_for(um);
  stamp := (d2 + time '21:00') at time zone 'Asia/Damascus';
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a2, 'offline-wird-0002', stamp);
  execute 'reset role';
  select status into err from public.daily_assignments where id = a2;
  select freeze_available into x from public.user_progress where user_id = um;
  select count(*) into y from public.member_adjustments
    where user_id = um and day = d2 and reason = 'absence_penalty';
  select coalesce(points, 0) into z from public.global_points_days
    where user_id = um and day = d2;
  insert into t_check (name, ok, detail)
  values ('1.5 late finish repairs a frozen day, restores freeze and clears penalty',
    err = 'completed' and x = 1 and y = 0 and z >= 8,
    format('status=%s freeze=%s penalty_rows=%s points=%s', err, x, y, z));

  -- Undo offline keeps its real day (yesterday), not today.
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.undo_wird(
    a1, (d1 + time '23:55') at time zone 'Asia/Damascus'
  );
  execute 'reset role';
  select status into err from public.daily_assignments where id = a1;
  insert into t_check (name, ok, detail)
  values ('1.6 offline undo applies to its own yesterday assignment',
    err = 'pending', coalesce(err, 'null'));

  -- Future timestamp refused on complete_wird too.
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.complete_wird(
      a1, 'offline-wird-0003', now() + interval '1 hour'
    );
    err := null;
  exception when others then err := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('1.7 future completion time is refused',
    err = 'invalid_client_time', coalesce(err, 'none'));

  delete from public.notifications_log where group_id = g or user_id = um;
  delete from public.leaderboard_days where group_id = g;
  delete from public.points_ledger where group_id = g;
  delete from public.global_points_days where user_id = um;
  delete from public.member_adjustments where user_id = um;
  delete from public.page_reads where user_id = um;
  delete from public.page_credits where user_id = um;
  delete from public.adhkar_item_completions where user_id = um;
  delete from public.bids where group_id = g;
  delete from public.groups where id = g;
  delete from auth.users where id = um;
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
