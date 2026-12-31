-- Live reading progress: pages dwelt on inside today's assignment count on the
-- pages board (due pages earn their 2 points) before «أنهيت وردي»; pages read
-- outside the assignment count as extra pages (not deleted when going back to
-- an earlier page) and appear on the pages ranking; completion still credits the
-- full assignment; undoing keeps every live-read page.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  g uuid;
  a_id uuid;
  x int;
  y int;
  z int;
  e int;
  cp int;
  ptr int;
  b boolean;
  fr record;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'live-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"قارئ"}', now(), now());

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-القراءة-الحية', 5)).id into g;
  execute 'reset role';

  -- A backlog assignment 20..70 with today's due portion 66..70.
  update public.daily_assignments
    set start_page = 20, end_page = 70, start_pointer = 19,
        due_start_page = 66, due_end_page = 70,
        status = 'pending', completed_at = null
    where group_id = g and user_id = ua and assignment_date = today
    returning id into a_id;

  -- 1. A backlog page counts on pages and earns no points.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select public.record_reading_page(a_id, 20) into b;
  select public.record_reading_page(a_id, 21) into b;
  execute 'reset role';
  select coalesce(pages, 0), coalesce(wird_points, 0), coalesce(points, 0)
    into x, y, z
  from public.global_points_days where user_id = ua and day = today;
  select current_page into cp from public.daily_assignments where id = a_id;
  insert into t_check (name, ok, detail)
  values ('1.1 backlog pages count live, earn one point per two, move current page',
    b and x = 2 and y = 0 and z = 1 and cp = 21,
    format('pages=%s wird_points=%s points=%s current=%s', x, y, z, cp));

  -- 2. A due page earns its 2 points immediately, before completion.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select public.record_reading_page(a_id, 66) into b;
  execute 'reset role';
  select coalesce(pages, 0), coalesce(wird_points, 0), coalesce(points, 0)
    into x, y, z
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('2.1 a due page earns 2 points before completion',
    b and x = 3 and y = 2 and z = 3,
    format('pages=%s wird_points=%s points=%s', x, y, z));

  -- 3. Re-reading the same page is idempotent.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select public.record_reading_page(a_id, 66) into b;
  execute 'reset role';
  select coalesce(pages, 0), coalesce(wird_points, 0)
    into x, y
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('3.1 the same page counts once',
    not b and x = 3 and y = 2, format('pages=%s wird_points=%s', x, y));

  -- 4. A page after the assignment counts as an extra live page.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select public.record_reading_page(a_id, 80) into b;
  execute 'reset role';
  select coalesce(pages, 0), coalesce(points, 0)
    into x, z
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('4.1 an extra page after the assignment counts on pages only',
    b and x = 4 and z = 3, format('pages=%s points=%s', x, z));

  -- 5. Going back to a lower page keeps page 80 counted and counts 10 too.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select public.record_reading_page(a_id, 10) into b;
  execute 'reset role';
  select coalesce(pages, 0), coalesce(points, 0)
    into x, z
  from public.global_points_days where user_id = ua and day = today;
  select count(*)::int into e
  from public.page_reads
  where user_id = ua and day = today and page in (80, 10) and is_live;
  select current_page into cp from public.daily_assignments where id = a_id;
  select personal_page_pointer into ptr from public.group_members
    where group_id = g and user_id = ua;
  insert into t_check (name, ok, detail)
  values ('5.1 going back to page 10 never deletes page 80 and moves current page',
    b and x = 5 and z = 3 and e = 2 and cp = 10 and ptr = 80,
    format('pages=%s points=%s extra_rows=%s current=%s ptr=%s',
      x, z, e, cp, ptr));

  -- 6. Extra live pages appear on the pages ranking immediately.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.get_ranking_board(
    'pages', 'weekly', 100, 0
  ) where user_id = ua;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('6.1 extra live pages count on the weekly pages board',
    fr.value = 5, format('value=%s', fr.value));

  -- 7. Completing credits the full assignment plus the extra live pages.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_id, 'live-wird-0001');
  execute 'reset role';
  select coalesce(pages, 0), coalesce(wird_points, 0), extra_pages,
         coalesce(points, 0)
    into x, y, e, z
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('7.1 completion credits 51 assignment + 2 extra pages, due+backlog+extra points',
    x = 53 and y = 10 and e = 2 and z = 36,
    format('pages=%s wird_points=%s extra_pages=%s points=%s',
      x, y, e, z));

  -- 8. Undo drops completion-credited pages but keeps every live page.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.undo_wird(a_id);
  execute 'reset role';
  select coalesce(pages, 0), coalesce(wird_points, 0)
    into x, y
  from public.global_points_days where user_id = ua and day = today;
  select count(*)::int into e
  from public.page_reads
  where user_id = ua and day = today and is_live;
  insert into t_check (name, ok, detail)
  values ('8.1 undo keeps all five live pages including page 80',
    x = 5 and y = 2 and e = 5,
    format('pages=%s wird_points=%s live_rows=%s', x, y, e));

  delete from public.notifications_log
    where user_id = ua or group_id = g;
  delete from public.global_points_days where user_id = ua;
  delete from public.page_reads where user_id = ua;
  delete from public.groups where id = g;
  delete from auth.users where id = ua;
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
