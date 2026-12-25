-- Phase 6b verification — the daily backlog.
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/phase_6b_backlog.sql
--
-- It proves the model the owner approved: a member's wird ends where the group's
-- portion for the day ends, so a miss becomes a contiguous backlog that one
-- finish clears; a member who read ahead keeps reading their own next pages; a
-- closed khatmah hands out nothing; and owed pages earn no points while the
-- day's portion and a bid's extra pages are billed in full.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();  -- member of gA, gB, gC
  ub uuid := gen_random_uuid();  -- joins gA later
  uc uuid := gen_random_uuid();  -- admin of the closed gD
  gA uuid;
  gB uuid;
  gC uuid;
  gD uuid;
  created public.groups;
  a_id uuid;
  bid public.bids;
  x int;
  y int;
  s int;
  e int;
  ds int;
  de int;
  pr int;
  raised text;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p6b-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p6b-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p6b-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جهاد"}', now(), now());

  -- ===== fixtures: four groups frozen at page 60 (and one closed at 604) ===
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-المتابع', 20, 'public'); gA := created.id;
  created := public.create_group('مج-المتأخر', 20, 'public'); gB := created.id;
  created := public.create_group('مج-المتقدم', 20, 'public'); gC := created.id;
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-المغلقة', 20, 'public'); gD := created.id;
  execute 'reset role';

  update public.groups
    set current_group_page = 60, created_at = now() - interval '40 days'
    where id in (gA, gB, gC);
  update public.groups
    set current_group_page = 604, created_at = now() - interval '400 days'
    where id = gD;

  update public.group_members set personal_page_pointer = 60
    where group_id = gA and user_id = ua;
  update public.group_members set personal_page_pointer = 40
    where group_id = gB and user_id = ua;
  update public.group_members set personal_page_pointer = 100
    where group_id = gC and user_id = ua;
  update public.group_members set personal_page_pointer = 500
    where group_id = gD and user_id = uc;

  delete from public.daily_assignments
    where group_id in (gA, gB, gC, gD);

  perform public.distribute_daily_wird();

  -- ===== 1. The three shapes of today's wird ============================
  select start_page, end_page, due_start_page, due_end_page
    into s, e, ds, de
  from public.daily_assignments
  where group_id = gA and user_id = ua;
  insert into t_check (name, ok, detail)
  values ('1.1 up to date: today''s portion only',
          s = 61 and e = 80 and ds = 61 and de = 80,
          format('%s-%s due %s-%s', s, e, ds, de));

  select start_page, end_page, due_start_page, due_end_page
    into s, e, ds, de
  from public.daily_assignments
  where group_id = gB and user_id = ua;
  insert into t_check (name, ok, detail)
  values ('1.2 one day behind: backlog + today in one range',
          s = 41 and e = 80 and ds = 61 and de = 80,
          format('%s-%s due %s-%s', s, e, ds, de));

  select start_page, end_page, due_start_page, due_end_page
    into s, e, ds, de
  from public.daily_assignments
  where group_id = gC and user_id = ua;
  insert into t_check (name, ok, detail)
  values ('1.3 ahead (after a bid): their own next pages',
          s = 101 and e = 120 and ds = 61 and de = 80,
          format('%s-%s due %s-%s', s, e, ds, de));

  select count(*) into x from public.daily_assignments
    where group_id = gD and user_id = uc;
  insert into t_check (name, ok, detail)
  values ('1.4 a closed khatmah (604) hands out nothing', x = 0,
          'assignments=' || x);

  -- ===== 2. Points: the portion is billed, the backlog is not ===========
  -- A page counts only after it was displayed for 30 seconds.
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at
  )
  select ua, (now() at time zone 'Asia/Damascus')::date, p, gA,
    now() - interval '31 seconds', now() - interval '1 second'
  from generate_series(61, 80) p;

  select id into a_id from public.daily_assignments
    where group_id = gA and user_id = ua;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_id, 'p6b-a-0001');
  execute 'reset role';
  select pages_read, pages_points into x, y from public.points_ledger
    where user_id = ua and source = 'daily'
      and day = (now() at time zone 'Asia/Damascus')::date;
  insert into t_check (name, ok, detail)
  values ('2.1 a normal day: 20 counted pages, 2/page + 10 = 50 (+1 streak)',
          x = 20 and y = 50,
          'pages=' || coalesce(x::text, 'null')
            || ' points=' || coalesce(y::text, 'null'));

  select id into a_id from public.daily_assignments
    where group_id = gB and user_id = ua;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_id, 'p6b-b-0001');
  execute 'reset role';
  select pages_read, pages_points into x, y from public.points_ledger
    where user_id = ua and source = 'daily'
      and day = (now() at time zone 'Asia/Damascus')::date;
  insert into t_check (name, ok, detail)
  values ('2.2 a catch-up day counts unique pages once across groups',
          x = 20 and y = 50, 'pages=' || x || ' points=' || y);

  -- ===== 3. A bid's extra pages are billed in full =====================
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at
  )
  select ua, (now() at time zone 'Asia/Damascus')::date, p, gC,
    now() - interval '31 seconds', now() - interval '1 second'
  from generate_series(101, 130) p;

  select id into a_id from public.daily_assignments
    where group_id = gC and user_id = ua;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  bid := public.place_bid(a_id, 10);
  perform public.complete_wird(a_id, 'p6b-c-0001');
  perform public.complete_bid(bid.id);
  execute 'reset role';
  select pages_read, pages_points into x, y from public.points_ledger
    where user_id = ua and source = 'daily'
      and day = (now() at time zone 'Asia/Damascus')::date;
  select personal_page_pointer into pr from public.group_members
    where group_id = gC and user_id = ua;
  insert into t_check (name, ok, detail)
  values ('3.1 the bid''s ten extra pages add 10 points and keep pointer 130',
          x = 50 and y = 60 and pr = 130,
          'pages=' || x || ' points=' || y || ' pointer=' || pr);

  -- The next day's wird continues from the bid, not from the group.
  delete from public.daily_assignments
    where group_id = gC and user_id = ua;
  perform public.distribute_daily_wird();
  select start_page, end_page into s, e from public.daily_assignments
    where group_id = gC and user_id = ua;
  insert into t_check (name, ok, detail)
  values ('3.2 the day after a bid, their next pages are 131-150',
          s = 131 and e = 150, format('%s-%s', s, e));

  -- ===== 4. Joining mid-khatmah joins today's portion ==================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.join_public_group(gA);
  execute 'reset role';
  select start_page, end_page, due_start_page, due_end_page
    into s, e, ds, de
  from public.daily_assignments
  where group_id = gA and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('4.1 a new member starts at today''s portion, no backlog',
          s = 61 and e = 80 and ds = 61 and de = 80,
          format('%s-%s due %s-%s', s, e, ds, de));

  -- ===== 5. The closed group still hands out nothing ===================
  select count(*) into x from public.daily_assignments
    where group_id = gD;
  insert into t_check (name, ok, detail)
  values ('5.1 re-running the distribution does not revive a closed khatmah',
          x = 0, 'assignments=' || x);

  -- ===== Cleanup ========================================================
  delete from public.groups where admin_id in (ua, uc);
  delete from auth.users where id in (ua, ub, uc);
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;