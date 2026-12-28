-- Owner device-test fixes (2026-12-28): current page follows the reader both
-- ways, pointer never regresses on live/sync/group edits, backlog pages count
-- in pages ranking without points, and a page already credited in the cycle is
-- never double-counted.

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
  a_id uuid;
  a2 uuid;
  ptr int; cp int; sp int;
  x int; y int; z int; e int;
  b boolean;
  j jsonb;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'dtf-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'dtf-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now());

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-البوب', 5, 'private')).id into g;
  execute 'reset role';

  -- Shape like the owner's backlog: personal pointer 19 -> start 20, end 89,
  -- today's due 85..89.
  update public.group_members set personal_page_pointer = 19
    where group_id = g and user_id = ua;
  update public.user_progress set page_pointer = 19 where user_id = ua;
  update public.daily_assignments
    set start_page = 20, end_page = 89, start_pointer = 19,
        due_start_page = 85, due_end_page = 89,
        status = 'pending', completed_at = null,
        current_page = null, current_page_at = null
    where group_id = g and user_id = ua and assignment_date = today
    returning id into a_id;

  -- 1. No live reading: start is 20, never 19.
  select start_page, current_page into sp, cp
    from public.my_today_assignment(g);
  insert into t_check (name, ok, detail)
  values ('1.1 the initial backlog starts at start_page 20, not 19',
    sp = 20 and cp is null, format('start=%s current=%s', sp, cp));

  -- 2. Reading page 34 advances pointer and current page to 34.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.record_reading_page(a_id, 20);
  perform public.record_reading_page(a_id, 34);
  execute 'reset role';
  select personal_page_pointer into ptr from public.group_members
    where group_id = g and user_id = ua;
  select start_page, current_page into sp, cp
    from public.daily_assignments where id = a_id;
  select coalesce(pages, 0), coalesce(wird_points, 0), coalesce(points, 0)
    into x, y, z from public.global_points_days
    where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('2.1 reading advances pointer/current page live, backlog earns no points',
    ptr = 34 and sp = 34 and cp = 34 and x = 2 and y = 0 and z = 0,
    format('ptr=%s start=%s current=%s pages=%s points=%s',
      ptr, sp, cp, x, z));

  -- 3. Going back to 30 moves current page/start back but never pointer.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.record_reading_page(a_id, 30);
  execute 'reset role';
  select personal_page_pointer into ptr from public.group_members
    where group_id = g and user_id = ua;
  select start_page, current_page into sp, cp
    from public.daily_assignments where id = a_id;
  insert into t_check (name, ok, detail)
  values ('3.1 going back moves the displayed number both ways, pointer stays furthest',
    ptr = 34 and sp = 30 and cp = 30,
    format('ptr=%s start=%s current=%s', ptr, sp, cp));

  -- 4. Re-reading an already credited page never adds a second page credit.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.record_reading_page(a_id, 34);
  execute 'reset role';
  select count(*) into e from public.page_reads
    where user_id = ua and day = today and page = 34;
  select current_page into cp from public.daily_assignments where id = a_id;
  select pages into x from public.global_points_days
    where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('4.1 re-reading a page never double-counts it',
    e = 1 and x = 3 and cp = 34,
    format('page_rows=%s pages=%s current=%s', e, x, cp));

  -- 5. Going back before the assignment floor leaves start_page at the floor,
  -- while the current page shows 19 (the member may restart from there).
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.record_reading_page(a_id, 19);
  execute 'reset role';
  select start_page, current_page into sp, cp
    from public.daily_assignments where id = a_id;
  insert into t_check (name, ok, detail)
  values ('5.1 going below the original floor shows 19 but keeps the credit floor',
    sp = 20 and cp = 19, format('start=%s current=%s', sp, cp));

  -- 6. A due page earns points immediately, then trusted finish credits the
  -- full backlog to pages while only due pages score.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.record_reading_page(a_id, 85);
  perform public.complete_wird(a_id, 'dtf-wird-0001');
  execute 'reset role';
  select pages, wird_points, extra_pages, points into x, y, e, z
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('6.1 trusted finish credits all backlog pages; only due pages earn points',
    x = 60 and y = 10 and e = 1 and z = 12,
    format('pages=%s wird_points=%s extra_pages=%s points=%s', x, y, e, z));

  -- 7. Group start edit backwards never lowers the personal pointer.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.update_group(g, p_start_page => 10);
  execute 'reset role';
  select personal_page_pointer into ptr from public.group_members
    where group_id = g and user_id = ua;
  select page_pointer into cp from public.user_progress where user_id = ua;
  insert into t_check (name, ok, detail)
  values ('7.1 a backward group start edit never moves the pointer backwards',
    ptr = 89 and cp = 89, format('ptr=%s progress=%s', ptr, cp));

  -- 8. A page already credited in the same cycle (another day) is not counted
  -- again when re-read today.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-الثاني', 5, 'private')).id into g2;
  execute 'reset role';
  update public.group_members set personal_page_pointer = 4
    where group_id = g2 and user_id = ub;
  update public.user_progress set page_pointer = 4 where user_id = ub;
  update public.daily_assignments
    set start_page = 5, end_page = 9, start_pointer = 4,
        due_start_page = 5, due_end_page = 9, current_page = null
    where group_id = g2 and user_id = ub and assignment_date = today
    returning id into a2;
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at, cycle_id
  )
  values (
    ub, today - 1, 5, g2, now(), now(),
    (select cycle_id from public.user_progress where user_id = ub)
  )
  on conflict do nothing;
  delete from public.global_points_days where user_id = ub;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.record_reading_page(a2, 5);
  execute 'reset role';
  select count(*) into e from public.page_reads
    where user_id = ub and day = today and page = 5;
  select coalesce(
    (select pages from public.global_points_days
      where user_id = ub and day = today), 0
  ) into x;
  select current_page into cp from public.daily_assignments where id = a2;
  insert into t_check (name, ok, detail)
  values ('8.1 an already-credited cycle page is not counted again today',
    e = 0 and x = 0 and cp = 5,
    format('today_rows=%s pages=%s current=%s', e, x, cp));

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

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;
