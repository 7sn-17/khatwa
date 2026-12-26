-- Live reading progress: each page reached inside today's assignment counts
-- on the pages board (and due pages earn their 2 points) before «أنهيت وردي»;
-- reading pages outside the assignment is refused; completion still credits
-- the full range; undoing a completion keeps only the pages really read live.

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
  b boolean;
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
    set start_page = 20, end_page = 70,
        due_start_page = 66, due_end_page = 70,
        status = 'pending', completed_at = null
    where group_id = g and user_id = ua and assignment_date = today
    returning id into a_id;

  -- 1. A backlog page counts on pages but earns 0 points immediately.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select public.record_reading_page(a_id, 20) into b;
  select public.record_reading_page(a_id, 21) into b;
  execute 'reset role';
  select coalesce(pages, 0), coalesce(wird_points, 0), coalesce(points, 0)
    into x, y, z
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('1.1 backlog pages count live and earn no points',
    b and x = 2 and y = 0 and z = 0,
    format('pages=%s wird_points=%s points=%s', x, y, z));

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
    b and x = 3 and y = 2 and z = 2,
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

  -- 4. Pages outside the assignment are refused without changing the day.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select public.record_reading_page(a_id, 10) into b;
  execute 'reset role';
  select coalesce(pages, 0) into x
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('4.1 a page outside the assignment is refused',
    not b and x = 3, format('pages=%s', x));

  -- 5. Completing credits the full assignment range and the due cap.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_id, 'live-wird-0001');
  execute 'reset role';
  select coalesce(pages, 0), coalesce(wird_points, 0)
    into x, y
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('5.1 completion credits all 51 pages and due points',
    x = 51 and y = 10, format('pages=%s wird_points=%s', x, y));

  -- 6. Undo drops completion-credited pages but keeps live-read pages.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.undo_wird(a_id);
  execute 'reset role';
  select coalesce(pages, 0), coalesce(wird_points, 0)
    into x, y
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('6.1 undo keeps only the three pages read live',
    x = 3 and y = 2, format('pages=%s wird_points=%s', x, y));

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
