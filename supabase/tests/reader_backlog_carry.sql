-- Reader backlog carry (owner, 2026-12-29): the next day's assignment starts
-- from the last page the member actually stopped on (current_page), not from
-- a furthest pointer advanced by a page that was merely opened. The trusted
-- finish («أنهيت وردي») still credits the whole assignment.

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
  g uuid;
  g2 uuid;
  today date := (now() at time zone 'Asia/Damascus')::date;
  r public.daily_assignments;
  s int; e int; ds int; de int; sp int;
  ptr int; up_ptr int;
  pg_count int; wp int; pnt int;
  fixed int;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'rbc-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'rbc-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now());

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  g := (public.create_group('مج-التراكم', 5, 'private')).id;
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  g2 := (public.create_group('مج-التراكم-2', 5, 'private')).id;
  execute 'reset role';

  -- A group at page 89 (due today 90..94) for both test members.
  update public.groups
    set current_group_page = 89, khatmah_start_page = 20
    where id in (g, g2);
  update public.group_members set personal_page_pointer = 89
    where user_id in (ua, ub);
  update public.user_progress set page_pointer = 89
    where user_id in (ua, ub);

  -- Yesterday's missed row stopped at page 37 although the stale pointer is
  -- 89 (the old today row is removed so creation is exercised live).
  delete from public.daily_assignments where user_id in (ua, ub);
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, status, start_pointer, current_page
  )
  values
    (g, ua, today - 1, 20, 89, 85, 89, 'missed', 19, 37),
    (g2, ub, today - 1, 20, 89, 85, 89, 'missed', 19, 37);

  -- 1. Lazy Today read carries the last stopped page, not the pointer 89.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into r from public.my_today_assignment(g);
  execute 'reset role';
  s := r.start_page; e := r.end_page; ds := r.due_start_page;
  de := r.due_end_page; sp := r.start_pointer;
  insert into t_check (name, ok, detail)
  values ('1.1 today carries yesterday current_page 37 -> 38..94',
    s = 38 and e = 94 and ds = 90 and de = 94 and sp = 37,
    format('range=%s..%s due=%s..%s start_pointer=%s', s, e, ds, de, sp));

  -- 2. The 06:00 batch carries it too when today's row has not been created.
  perform public.distribute_daily_wird();
  select start_page, end_page, due_start_page, due_end_page, start_pointer
    into s, e, ds, de, sp
  from public.daily_assignments
  where group_id = g2 and user_id = ub and assignment_date = today;
  insert into t_check (name, ok, detail)
  values ('2.1 distribute creates 38..94 due 90..94 for the behind member',
    s = 38 and e = 94 and ds = 90 and de = 94 and sp = 37,
    format('range=%s..%s due=%s..%s start_pointer=%s', s, e, ds, de, sp));

  -- 3. An unopened missed day still carries its own start (38), not a worse
  --    pointer, across more than one missed day.
  delete from public.daily_assignments
    where group_id = g and user_id = ua and assignment_date = today;
  update public.daily_assignments
    set start_page = 38, end_page = 94, start_pointer = 37,
        current_page = null, status = 'missed'
    where group_id = g and user_id = ua and assignment_date = today - 1;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into r from public.my_today_assignment(g);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.1 unopened missed day still starts at 38 the next day',
    r.start_page = 38 and r.end_page = 94 and r.start_pointer = 37,
    format('%s..%s from %s', r.start_page, r.end_page, r.start_pointer));

  -- 4. The one-time repair fixes an already-created stale row and pointer,
  --    without touching the trusted finish.
  delete from public.daily_assignments
    where group_id = g and user_id = ua and assignment_date = today;
  update public.daily_assignments
    set start_page = 20, end_page = 89, start_pointer = 19,
        current_page = 37, status = 'missed'
    where group_id = g and user_id = ua and assignment_date = today - 1;
  update public.group_members set personal_page_pointer = 89
    where group_id = g and user_id = ua;
  update public.user_progress set page_pointer = 89 where user_id = ua;
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, status, start_pointer, current_page
  )
  values (g, ua, today, 90, 94, 90, 94, 'pending', 89, null);

  fixed := public.repair_reader_backlog_carry();
  select start_page, end_page, due_start_page, due_end_page, start_pointer
    into s, e, ds, de, sp
  from public.daily_assignments
  where group_id = g and user_id = ua and assignment_date = today;
  select personal_page_pointer into ptr from public.group_members
    where group_id = g and user_id = ua;
  select page_pointer into up_ptr from public.user_progress where user_id = ua;
  insert into t_check (name, ok, detail)
  values ('4.1 repair restores current_page carry and lowers the stale pointer',
    fixed >= 1 and s = 38 and e = 94 and ds = 90 and de = 94
      and sp = 37 and ptr = 37 and up_ptr = 37,
    format('fixed=%s range=%s..%s ptr=%s/%s', fixed, s, e, ptr, up_ptr));
  insert into t_check (name, ok, detail)
  values ('4.2 repair is idempotent',
    public.repair_reader_backlog_carry() = 0, 'rerun');

  -- 5. «أنهيت وردي» is unchanged: it still credits the whole assignment
  --    (38..94 = 57 pages) and advances the pointer to its end.
  select id into r from public.daily_assignments
  where group_id = g and user_id = ua and assignment_date = today;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(r.id, 'rbc-finish-0001');
  execute 'reset role';
  select personal_page_pointer into ptr from public.group_members
    where group_id = g and user_id = ua;
  select coalesce(gpd.pages, 0), coalesce(gpd.wird_points, 0),
         coalesce(gpd.points, 0)
    into pg_count, wp, pnt
  from public.global_points_days gpd
  where gpd.user_id = ua and gpd.day = today;
  insert into t_check (name, ok, detail)
  values ('5.1 trusted finish credits all 57 pages and advances pointer to 94',
    ptr = 94 and pg_count = 57 and wp = 10 and pnt >= 10,
    format('ptr=%s pages=%s wird_points=%s points=%s',
      ptr, pg_count, wp, pnt));

  -- Cleanup.
  delete from public.notifications_log
    where user_id in (ua, ub) or group_id in (g, g2);
  delete from public.page_credits where user_id in (ua, ub);
  delete from public.page_reads where user_id in (ua, ub);
  delete from public.global_points_days where user_id in (ua, ub);
  delete from public.global_totals where user_id in (ua, ub);
  delete from public.points_ledger where user_id in (ua, ub);
  delete from public.khatmah_bonuses where user_id in (ua, ub);
  delete from public.bids where user_id in (ua, ub);
  delete from public.completions where user_id in (ua, ub);
  delete from public.daily_assignments where user_id in (ua, ub);
  delete from public.groups where id in (g, g2);
  delete from public.user_progress where user_id in (ua, ub);
  delete from auth.users where id in (ua, ub);
end;
$test$;

select
  n,
  name,
  case when ok then 'PASS' else 'FAIL' end as result,
  detail
from t_check
order by n;
