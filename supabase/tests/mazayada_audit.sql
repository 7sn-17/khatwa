-- Comprehensive mazayada / page-dwell / notification / admin-adjust audit.
create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();
  u1 uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid();
  u3 uuid := gen_random_uuid();
  u4 uuid := gen_random_uuid();
  g uuid;
  g4 uuid;
  today date := (now() at time zone 'Asia/Damascus')::date;
  tomorrow date := (now() at time zone 'Asia/Damascus')::date + 1;
  a1 uuid;
  a2 uuid;
  a3 uuid;
  a4 uuid;
  b public.bids;
  s public.bids;
  s2 public.bids;
  res jsonb;
  err text;
  x int;
  y int;
  z int;
  ptr int;
  p bigint;
  pg bigint;
  n bigint;
  before_points bigint;
  code text;
  x_live int;
  x_reads int;
  st text;
  before_streak int;
  after_streak int;
  ok1 boolean;
  ok2 boolean;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'ma-' || x.id || '@khatwa.test', 'x', now(), now(),
         '{"provider":"google"}', jsonb_build_object('full_name', x.nm),
         now(), now()
  from (values (ua,'مدير'),(u1,'قارئ1'),(u2,'قارئ2'),(u3,'قارئ3'),(u4,'قارئ4'))
    as x(id, nm);
  update public.profiles set is_app_admin = true where id = ua;

  -- Group 1: u1 owner, u2/u3 members (5 pages/day, pages 1..5)
  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-تدقيق-المزايدة', 5)).id into g;
  execute 'reset role';
  select invite_code into code from public.groups where id = g;
  update public.groups set join_policy = 'code', type = 'private' where id = g;
  perform set_config('request.jwt.claims',
    json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.join_group_by_code(code);
  execute 'reset role';
  perform set_config('request.jwt.claims',
    json_build_object('sub', u3, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.join_group_by_code(code);
  execute 'reset role';
  perform public.distribute_daily_wird();
  select id into a1 from public.daily_assignments
    where group_id = g and user_id = u1 and assignment_date = today;
  select id into a2 from public.daily_assignments
    where group_id = g and user_id = u2 and assignment_date = today;
  select id into a3 from public.daily_assignments
    where group_id = g and user_id = u3 and assignment_date = today;

  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a1, 'ma-u1-0001');
  execute 'reset role';
  perform set_config('request.jwt.claims',
    json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a2, 'ma-u2-0001');
  execute 'reset role';

  -- ===== 1. Bid notices: first, repeat no-op, increase delta, decrease/cancel silent
  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select * into b from public.place_bid(a1, 3);
  execute 'reset role';
  select count(*) into x from public.notifications_log l
   where l.group_id = g and l.type = 'friend_bid' and l.user_id = u2;
  select count(*) into y from public.notifications_log l
   where l.group_id = g and l.type = 'friend_bid' and l.user_id = u2
     and (l.data->>'is_addition')::boolean = false
     and (l.data->>'extra_pages')::int = 3;
  insert into t_check (name, ok, detail)
  values ('1.1 first bid announces the total pages once',
    x = 1 and y = 1, format('all=%s first=%s', x, y));

  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.place_bid(a1, 3);
  execute 'reset role';
  select count(*) into x from public.notifications_log l
   where l.group_id = g and l.type = 'friend_bid' and l.user_id = u2;
  insert into t_check (name, ok, detail)
  values ('1.2 repeating the same bid sends no duplicate notice',
    x = 1, x::text);

  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.place_bid(a1, 5);
  execute 'reset role';
  select count(*) into x from public.notifications_log l
   where l.group_id = g and l.type = 'friend_bid' and l.user_id = u2;
  select count(*) into y from public.notifications_log l
   where l.group_id = g and l.type = 'friend_bid' and l.user_id = u2
     and (l.data->>'is_addition')::boolean = true
     and (l.data->>'extra_pages')::int = 2;
  insert into t_check (name, ok, detail)
  values ('1.3 an increase announces only the added delta (2 pages)',
    x = 2 and y = 1, format('all=%s delta=%s', x, y));

  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.place_bid(a1, 4);
  execute 'reset role';
  select count(*) into x from public.notifications_log l
   where l.group_id = g and l.type = 'friend_bid' and l.user_id = u2;
  insert into t_check (name, ok, detail)
  values ('1.4 a decrease sends no notice', x = 2, x::text);

  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.cancel_bid(b.id);
  execute 'reset role';
  select count(*) into x from public.notifications_log l
   where l.group_id = g and l.type = 'friend_bid' and l.user_id = u2;
  select count(*) into y from public.group_bids(g) where bidder_id = u1;
  insert into t_check (name, ok, detail)
  values ('1.5 cancelling is silent and removes the active row',
    x = 2 and y = 0, format('notices=%s rows=%s', x, y));

  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select * into b from public.place_bid(a1, 2);
  execute 'reset role';
  select count(*) into x from public.notifications_log l
   where l.group_id = g and l.type = 'friend_bid' and l.user_id = u2;
  insert into t_check (name, ok, detail)
  values ('1.6 a fresh bid after cancel announces again',
    x = 3, x::text);

  -- ===== 2. Confirm and open a new session: an addition notice =====
  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select public.complete_mazayada(a1) into x;
  execute 'reset role';
  select extra_pages, counted_pages, bid_status into x, y, st
  from public.group_bids(g) where bidder_id = u1;
  insert into t_check (name, ok, detail)
  values ('2.1 confirming the pledge makes it count as 2 pages',
    x = 2 and y = 2 and st = 'completed',
    format('extra=%s counted=%s status=%s', x, y, st));

  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select * into b from public.place_bid(a1, 3);
  execute 'reset role';
  select count(*) into x from public.notifications_log l
   where l.group_id = g and l.type = 'friend_bid' and l.user_id = u2;
  select count(*) into y from public.notifications_log l
   where l.group_id = g and l.type = 'friend_bid' and l.user_id = u2
     and (l.data->>'is_addition')::boolean = true
     and (l.data->>'extra_pages')::int = 3;
  insert into t_check (name, ok, detail)
  values ('2.2 a new session after a completed one announces its 3 pages as an addition',
    x = 4 and y = 1 and b.bid_start_page = 8 and b.bid_end_page = 10,
    format('all=%s add=%s %s-%s', x, y, b.bid_start_page, b.bid_end_page));

  -- ===== 3. Measured session accepts live-credited pages (25s reader) =====
  perform set_config('request.jwt.claims',
    json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select public.record_reading_page(a2, 6) into ok1;
  select public.record_reading_page(a2, 7) into ok2;
  select * into s from public.record_mazayada_session(
    a2, array[6, 7], now(), 'ma-u2-k1');
  execute 'reset role';
  select count(*) into x_reads from public.page_reads
   where user_id = u2 and day = today and page in (6, 7) and not is_live;
  select count(*) into x_live from public.page_reads
   where user_id = u2 and day = today and page in (6, 7) and is_live;
  select count(*) into x from public.bids
   where assignment_id = a2 and idempotency_key = 'ma-u2-k1';
  insert into t_check (name, ok, detail)
  values ('3.1 a session records pages already credited live, without double rows',
    ok1 and ok2 and s.extra_pages = 2 and s.bid_start_page = 6
      and s.bid_end_page = 7 and x = 1 and x_reads = 2 and x_live = 0,
    format('pages=%s %s-%s rows=%s reads=%s live=%s',
      s.extra_pages, s.bid_start_page, s.bid_end_page, x, x_reads, x_live));

  perform set_config('request.jwt.claims',
    json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select * into s2 from public.record_mazayada_session(
    a2, array[6, 7], now(), 'ma-u2-k1');
  execute 'reset role';
  select count(*) into x from public.bids
   where assignment_id = a2 and idempotency_key = 'ma-u2-k1';
  select count(*) into y from public.notifications_log l
   where l.group_id = g and l.type = 'friend_bid'
     and l.data->>'name' = 'قارئ2';
  insert into t_check (name, ok, detail)
  values ('3.2 replaying the session key neither duplicates nor re-notifies',
    s2.id = s.id and x = 1 and y = 2,
    format('same=%s rows=%s notices=%s', s2.id = s.id, x, y));

  -- ===== 4. Undo drops measured pages but keeps separate live pages =====
  perform set_config('request.jwt.claims',
    json_build_object('sub', u3, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a3, 'ma-u3-0001');
  perform public.record_reading_page(a3, 6);
  execute 'reset role';
  perform set_config('request.jwt.claims',
    json_build_object('sub', u3, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.undo_wird(a3);
  execute 'reset role';
  select coalesce(pages, 0), coalesce(points, 0) into pg, p
  from public.global_points_days where user_id = u3 and day = today;
  select personal_page_pointer into ptr from public.group_members
   where group_id = g and user_id = u3;
  insert into t_check (name, ok, detail)
  values ('4.1 undo keeps an independently live extra page and its pointer',
    pg = 1 and p = 0 and ptr = 6,
    format('pages=%s points=%s ptr=%s', pg, p, ptr));

  -- ===== 5. Uncapped points and pages: 60 extra pages + 5 wird = 65 pages =====
  perform set_config('request.jwt.claims',
    json_build_object('sub', u3, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a3, 'ma-u3-0002');
  select * into s from public.record_mazayada_session(
    a3,
    (select array_agg(gs) from generate_series(10, 69) gs),
    now(), 'ma-u3-k-big');
  execute 'reset role';
  select coalesce(extra_points, 0), coalesce(pages, 0), coalesce(points, 0)
    into x, y, z
  from public.global_points_days where user_id = u3 and day = today;
  insert into t_check (name, ok, detail)
  values ('5.1 sixty mazayada pages plus a live page pay 61 uncapped points and 66 pages',
    s.extra_pages = 60 and x = 61 and y = 66 and z = 72,
    format('extra_points=%s pages=%s points=%s', x, y, z));

  -- ===== 6. Admin special case: pointer 120/pages 120, history preserved =====
  perform set_config('request.jwt.claims',
    json_build_object('sub', u4, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-تصحيح-المؤشر', 5)).id into g4;
  execute 'reset role';
  perform public.distribute_daily_wird();
  select id into a4 from public.daily_assignments
   where group_id = g4 and user_id = u4 and assignment_date = today;
  perform set_config('request.jwt.claims',
    json_build_object('sub', u4, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a4, 'ma-u4-0001');
  select * into b from public.place_bid(a4, 140);
  perform public.complete_mazayada(a4);
  execute 'reset role';
  select coalesce(points, 0), coalesce(pages, 0) into before_points, pg
  from public.global_points_days where user_id = u4 and day = today;
  select count(*) into x_reads from public.page_reads where user_id = u4;
  select coalesce(personal_streak, 0) into before_streak from public.user_progress
   where user_id = u4;

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  res := public.admin_adjust_user_totals(u4, '', 120, null, false, 120);
  execute 'reset role';

  select coalesce(points, 0), coalesce(pages, 0) into p, pg
  from public.adjusted_global_points_days where user_id = u4;
  select page_pointer into ptr from public.user_progress where user_id = u4;
  select count(*) into n from public.completions where assignment_id = a4;
  select count(*) into y from public.page_reads where user_id = u4;
  select coalesce(personal_streak, 0) into after_streak from public.user_progress
   where user_id = u4;
  select count(*) into x from public.bids
   where assignment_id = a4 and status = 'completed';
  select public.member_progress_base(g4, u4, tomorrow) into y;
  insert into t_check (name, ok, detail)
  values ('6.1 safe admin correction sets pages/pointer 120 and tomorrow base is 120 (first page 121)',
    pg = 120 and ptr = 120 and y = 120
      and (res->>'reading_page_after')::int = 120
      and (res->>'next_page_after')::int = 121,
    format('pages=%s ptr=%s next_base=%s res=%s', pg, ptr, y, res));
  insert into t_check (name, ok, detail)
  values ('6.2 safe correction preserves points, streak, completion and reading history',
    p = before_points and after_streak = before_streak
      and n = 1 and x = 1 and coalesce((select count(*) from public.page_reads where user_id = u4), 0) = x_reads,
    format('points=%s/%s streak=%s/%s completion=%s bid=%s reads=%s/%s',
      p, before_points, after_streak, before_streak, n, x, x_reads,
      (select count(*) from public.page_reads where user_id = u4)));

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  res := public.admin_adjust_member_days(
    u4, '',
    jsonb_build_array(jsonb_build_object('day', today, 'pages', 2, 'points', 3)),
    118
  );
  execute 'reset role';
  select coalesce(points,0), coalesce(pages,0) into p, pg
  from public.adjusted_global_points_days where user_id = u4;
  select page_pointer into ptr from public.user_progress where user_id = u4;
  insert into t_check (name, ok, detail)
  values ('6.3 multi-day increase with empty reason and explicit pointer works',
    pg = 122 and p = before_points + 3 and ptr = 118
      and (res->>'next_page_after')::int = 119,
    format('pages=%s points=%s ptr=%s res=%s', pg, p, ptr, res));

  -- Cleanup
  delete from public.notifications_log
    where group_id in (g, g4) or user_id in (ua, u1, u2, u3, u4);
  delete from public.app_admin_actions where target in (ua, u1, u2, u3, u4);
  delete from public.leaderboard_days where group_id in (g, g4);
  delete from public.points_ledger where group_id in (g, g4);
  delete from public.global_points_days where user_id in (ua, u1, u2, u3, u4);
  delete from public.member_adjustments where user_id in (ua, u1, u2, u3, u4);
  delete from public.page_reads where user_id in (ua, u1, u2, u3, u4);
  delete from public.page_credits where user_id in (ua, u1, u2, u3, u4);
  delete from public.bids where group_id in (g, g4);
  delete from public.groups where id in (g, g4);
  delete from auth.users where id in (ua, u1, u2, u3, u4);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
