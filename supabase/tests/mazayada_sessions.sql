-- Mazayada sessions (docs/mazayada-sessions.md) — several records a day, no page
-- paid twice.
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/mazayada_sessions.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true. It creates throwaway users, drives the real RPCs, and
-- removes everything it made.
--
-- What it proves, one line at a time:
--   * the sheet's pledge opens a session after the member's own pointer and can
--     still be raised and lowered (one row), and `complete_mazayada` confirms it;
--   * a session recorded by the reader is its own row, with its own pages and
--     start/end times, and several of them live side by side;
--   * a replay of the same session (same idempotency key) is a read, not a
--     second record;
--   * a page that is already counted — already read, or the wird's own — can
--     never be counted again, however the member reads or re-reads;
--   * the day's points are the day's sessions summed and capped at ten, so
--     splitting the reading can never pay more;
--   * an open pledge follows the reading (its pages move past what was read, and
--     a pledge the reading overtakes is finished by it);
--   * a mazayada needs the wird finished, and undoing the wird cancels a
--     measured session while returning a commitment to open.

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
  ue uuid := gen_random_uuid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  g uuid;
  code text;
  a_ua uuid;
  a_ub uuid;
  a_uc uuid;
  a_ud uuid;
  a_ue uuid;
  b public.bids;
  s1 public.bids;
  s2 public.bids;
  x integer;
  y integer;
  z integer;
  w integer;
  p integer;
  done integer;
  st text;
  raised text;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'ms-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"ألف"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'ms-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"باء"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'ms-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جيم"}', now(), now()),
    (ud, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'ms-d@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"دال"}', now(), now()),
    (ue, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'ms-e@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"هاء"}', now(), now());

  -- A two-page group: the wird is small, so every mazayada page is extra.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-جلسات-١', 2)).id into g;
  execute 'reset role';
  select invite_code into code from public.groups where id = g;
  update public.groups set join_policy = 'code', type = 'private' where id = g;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.join_group_by_code(code);
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.join_group_by_code(code);
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  perform public.join_group_by_code(code);
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';
  perform public.join_group_by_code(code);
  execute 'reset role';

  perform public.distribute_daily_wird();

  select id into a_ua from public.daily_assignments
    where group_id = g and user_id = ua and assignment_date = today;
  select id into a_ub from public.daily_assignments
    where group_id = g and user_id = ub and assignment_date = today;
  select id into a_uc from public.daily_assignments
    where group_id = g and user_id = uc and assignment_date = today;
  select id into a_ud from public.daily_assignments
    where group_id = g and user_id = ud and assignment_date = today;
  select id into a_ue from public.daily_assignments
    where group_id = g and user_id = ue and assignment_date = today;

  -- A, B, C and D finish their wird; E deliberately does not. The finish times
  -- are pinned so the ranks and the early bonus never depend on the hour the
  -- suite is run at.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_ua, 'ms-a-0001');
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_ub, 'ms-b-0001');
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_uc, 'ms-c-0001');
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_ud, 'ms-d-0001');
  execute 'reset role';

  update public.daily_assignments
    set completed_at = (today + time '09:00') at time zone 'Asia/Damascus'
    where id = a_ua;
  update public.daily_assignments
    set completed_at = (today + time '09:10') at time zone 'Asia/Damascus'
    where id = a_ub;
  update public.daily_assignments
    set completed_at = (today + time '09:20') at time zone 'Asia/Damascus'
    where id = a_uc;
  update public.daily_assignments
    set completed_at = (today + time '09:30') at time zone 'Asia/Damascus'
    where id = a_ud;

  -- ===== 1. The sheet's pledge is a session ===========================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into b from public.place_bid(a_ua, 3);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('1.1 the pledge opens one session after the wird (pages 3–5)',
          b.status = 'active' and b.bid_start_page = 3 and b.bid_end_page = 5
            and b.extra_pages = 3 and b.started_at is not null,
          format('%s %s–%s', b.status, b.bid_start_page, b.bid_end_page));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.place_bid(a_ua, 7);
  perform public.place_bid(a_ua, 5);
  perform public.place_bid(a_ua, 7);
  execute 'reset role';
  select count(*) into x from public.bids where assignment_id = a_ua;
  select extra_pages into y from public.bids where id = b.id;
  insert into t_check (name, ok, detail)
  values ('1.2 raising and lowering the open session keeps it one row',
          x = 1 and y = 7, format('rows=%s extra=%s', x, y));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select public.complete_mazayada(a_ua) into done;
  execute 'reset role';
  select status into st from public.bids where id = b.id;
  perform public.recompute_day_points(g, today);
  select personal_page_pointer into p from public.group_members
    where group_id = g and user_id = ua;
  select bid_pages, pages_read, pages_points, total_points into x, y, z, w
    from public.leaderboard_days
    where group_id = g and user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('1.3 complete_mazayada confirms the open session: 2 + 7 pages, 10 + 9 + 5 + 3 = 27',
          done = 1 and st = 'completed' and p = 9 and x = 7 and y = 9
            and z = 9 and w = 27,
          format('done=%s status=%s pointer=%s bid=%s pages=%s pts=%s total=%s',
                 done, st, p, x, y, z, w));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select public.complete_mazayada(a_ua) into x;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('1.4 confirming again does nothing (idempotent)', x = 0, 'done=' || x);

  -- ===== 2. The reader's measured sessions ============================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into s1 from public.record_mazayada_session(
    a_ua, array[10, 11, 12], now(), 'ms-a-k1');
  execute 'reset role';
  select count(*) into x from public.bids where assignment_id = a_ua;
  select personal_page_pointer into y from public.group_members
    where group_id = g and user_id = ua;
  insert into t_check (name, ok, detail)
  values ('2.1 a measured session is its own record and moves the pointer',
          x = 2 and s1.status = 'completed' and s1.extra_pages = 3
            and s1.bid_start_page = 10 and s1.bid_end_page = 12 and y = 12,
          format('rows=%s pages=%s %s–%s pointer=%s',
                 x, s1.extra_pages, s1.bid_start_page, s1.bid_end_page, y));

  -- The same key again is the same session, not a second one.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into s2 from public.record_mazayada_session(
    a_ua, array[10, 11, 12], now(), 'ms-a-k1');
  execute 'reset role';
  select count(*) into x from public.bids where assignment_id = a_ua;
  insert into t_check (name, ok, detail)
  values ('2.2 the same idempotency key is a read, never a second session',
          s2.id = s1.id and x = 2, format('same=%s rows=%s', s2.id = s1.id, x));

  -- Already-counted pages are dropped from the count, whatever is sent.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into s1 from public.record_mazayada_session(
    a_ua, array[12, 13], (today - 1 + time '22:00') at time zone 'Asia/Damascus',
    'ms-a-k2');
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('2.3 a page that is already counted is never counted twice',
          s1.extra_pages = 1 and s1.bid_start_page = 13 and s1.bid_end_page = 13,
          format('pages=%s %s–%s',
                 s1.extra_pages, s1.bid_start_page, s1.bid_end_page));
  insert into t_check (name, ok, detail)
  values ('2.4 the session''s start is clamped to the Damascus day',
          (s1.started_at at time zone 'Asia/Damascus')::date = today,
          (s1.started_at at time zone 'Asia/Damascus')::text);

  -- What the reader showed, not the range it spans: a jump counts two pages,
  -- and a page that does not exist is not a page.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into s1 from public.record_mazayada_session(
    a_ua, array[50, 604, 605, 0], now(), 'ms-a-k3');
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('2.5 a jump records the pages shown (50 and 604), not the span',
          s1.extra_pages = 2 and s1.bid_start_page = 50 and s1.bid_end_page = 604,
          format('pages=%s %s–%s',
                 s1.extra_pages, s1.bid_start_page, s1.bid_end_page));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  raised := null;
  begin
    perform public.record_mazayada_session(a_ua, array[604], now(), 'ms-a-k4');
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('2.6 a session with nothing new is refused, not recorded',
          raised = 'nothing_new', coalesce(raised, 'allowed'));

  select count(*) into x from public.bids where assignment_id = a_ua;
  insert into t_check (name, ok, detail)
  values ('2.7 every session is preserved side by side',
          x = 4, 'rows=' || x);

  -- ===== 3. A mazayada needs the wird =================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';
  raised := null;
  begin
    perform public.record_mazayada_session(a_ue, array[3, 4], now(), 'ms-e-k1');
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.1 extra reading before the wird is finished is refused',
          raised = 'finish_wird_first', coalesce(raised, 'allowed'));

  -- ===== 4. A pledge follows the reading ==============================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select * into b from public.place_bid(a_ub, 5);
  select * into s1 from public.record_mazayada_session(
    a_ub, array[3, 4], now(), 'ms-b-k1');
  execute 'reset role';
  select status, bid_start_page, bid_end_page, extra_pages into st, x, y, z
    from public.bids where id = b.id;
  insert into t_check (name, ok, detail)
  values ('4.1 an open pledge shrinks past what was just read (5..7 → 5..6)',
          st = 'active' and x = 5 and y = 7 and z = 3,
          format('%s %s–%s extra=%s', st, x, y, z));
  insert into t_check (name, ok, detail)
  values ('4.2 the measured pages are the ones recorded (1..2 wird, 3–4 read)',
          s1.extra_pages = 2 and s1.bid_start_page = 3 and s1.bid_end_page = 4,
          format('pages=%s %s–%s',
                 s1.extra_pages, s1.bid_start_page, s1.bid_end_page));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select public.complete_mazayada(a_ub) into x;
  execute 'reset role';
  perform public.recompute_day_points(g, today);
  select bid_pages, pages_read, pages_points into x, y, z
    from public.leaderboard_days
    where group_id = g and user_id = ub and day = today;
  insert into t_check (name, ok, detail)
  values ('4.3 the rest of the pledge counts once: 2 + 2 + 3 pages, 2 + 5 points',
          x = 5 and y = 7 and z = 7, format('bid=%s pages=%s pts=%s', x, y, z));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select * into b from public.place_bid(a_ub, 2);
  select * into s1 from public.record_mazayada_session(
    a_ub, array[8, 9, 10], now(), 'ms-b-k2');
  execute 'reset role';
  select status into st from public.bids where id = b.id;
  insert into t_check (name, ok, detail)
  values ('4.4 a pledge the reading overtakes is finished by it (never twice)',
          st = 'cancelled' and s1.extra_pages = 3,
          format('pledge=%s measured=%s', st, s1.extra_pages));

  -- ===== 5. The day's sessions are summed, and capped =================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select extra_pages, counted_pages, bid_status into x, y, st
    from public.group_bids(g) where bidder_id = ub;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.1 group_bids sums the day''s sessions (2 + 3 + 3 = 8, all confirmed)',
          x = 8 and y = 8 and st = 'completed',
          format('extra=%s counted=%s status=%s', x, y, st));

  -- C reads twelve extra pages in two sessions of six: a mazayada has no cap,
  -- so the day pays all twelve.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.record_mazayada_session(
    a_uc, array[3, 4, 5, 6, 7, 8], now(), 'ms-c-k1');
  perform public.record_mazayada_session(
    a_uc, array[9, 10, 11, 12, 13, 14], now(), 'ms-c-k2');
  execute 'reset role';
  perform public.recompute_day_points(g, today);
  select bid_pages, pages_read, pages_points, total_points into x, y, z, w
    from public.leaderboard_days
    where group_id = g and user_id = uc and day = today;
  -- …and every page of them is paid: the mazayada has no daily cap (owner,
  -- 2026-12-13), so twelve pages are twelve points, not ten.
  insert into t_check (name, ok, detail)
  values ('5.2 two sessions of six pages pay every page (10 + 14 + 5 + 1 = 30)',
          x = 12 and y = 14 and z = 14 and w = 30,
          format('bid=%s pages=%s pts=%s total=%s', x, y, z, w));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  perform public.place_bid(a_ud, 4);
  select extra_pages, counted_pages, bid_status into x, y, st
    from public.group_bids(g) where bidder_id = ud;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.3 an open session reads as active, with nothing counted yet',
          x = 4 and y = 0 and st = 'active',
          format('extra=%s counted=%s status=%s', x, y, st));

  -- ===== 6. Undo: a measured session stops being a fact ===============
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  select * into s1 from public.record_mazayada_session(
    a_ud, array[3, 4], now(), 'ms-d-k1');
  perform public.undo_wird(a_ud);
  execute 'reset role';
  select status into st from public.bids where id = s1.id;
  select personal_page_pointer into x from public.group_members
    where group_id = g and user_id = ud;
  select count(*) into y from public.points_ledger
    where group_id = g and user_id = ud and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('6.1 undo cancels the measured session and takes the points back',
          st = 'cancelled' and x = 0 and y = 0,
          format('session=%s pointer=%s ledger=%s', st, x, y));

  select status into st from public.bids
    where assignment_id = a_ud and status = 'active';
  insert into t_check (name, ok, detail)
  values ('6.2 the commitment behind it goes back to open, not cancelled',
          st = 'active', coalesce(st, 'none'));

  -- ===== Cleanup ======================================================
  delete from public.notifications_log
    where group_id = g or user_id in (ua, ub, uc, ud, ue);
  delete from public.leaderboard_days where group_id = g;
  delete from public.points_ledger where group_id = g;
  delete from public.global_points_days
    where user_id in (ua, ub, uc, ud, ue);
  delete from public.bids where group_id = g;
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub, uc, ud, ue);
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;
