-- The points economy (docs/points-economy.md) — the formula, the caps, the
-- freeze price and the tie-break.
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/points_economy.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true. It creates throwaway users, drives the real RPCs, and
-- removes everything it made.
--
-- What it proves, one line at a time:
--   * the wird's own pages are capped at 20 (owner, 2026-12-13): a 15-page wird
--     pays 15, a 25-page one pays 20;
--   * a 15-page bid is paid 1 a page with **no cap** (owner, 2026-12-13) and is
--     paid **once** (no flat bonus); the mazayada is never capped, at any size;
--   * the early bonus and the finish order come from the **wird**, so a bid
--     finished at 15:00 neither steals a place nor costs one;
--   * a pure catch-up day still earns the 10 of showing up, and no page point;
--   * recomputing twice changes nothing;
--   * the freeze costs 100 and cannot be bought below it;
--   * two identical days share their place instead of being split by a UUID.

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
  uf uuid := gen_random_uuid();
  ug uuid := gen_random_uuid();
  uh uuid := gen_random_uuid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  g uuid;
  g2 uuid;
  code text;
  code2 text;
  a_ua uuid;
  a_ub uuid;
  a_uc uuid;
  a_ud uuid;
  a_ue uuid;
  a_uf uuid;
  a_ug uuid;
  a_uh uuid;
  b_ua public.bids;
  b_uc public.bids;
  x integer;
  y integer;
  z integer;
  w integer;
  p1 integer;
  p2 integer;
  raised text;
  fr record;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'pe-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"ألف"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'pe-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"باء"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'pe-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جيم"}', now(), now()),
    (ud, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'pe-d@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"دال"}', now(), now()),
    (ue, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'pe-e@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"هاء"}', now(), now()),
    (uf, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'pe-f@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"واو"}', now(), now()),
    (ug, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'pe-g@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"زاي"}', now(), now()),
    (uh, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'pe-h@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"حاء"}', now(), now());

  -- A 20-page group: wide enough to *reach* the wird's cap exactly (section 6
  -- is the one that goes past it).
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-النقاط-٢', 20)).id into g;
  execute 'reset role';
  select invite_code into code from public.groups where id = g;
  update public.groups set join_policy = 'code', type = 'private'
    where id = g;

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
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uf)::text, true);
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
  select id into a_uf from public.daily_assignments
    where group_id = g and user_id = uf and assignment_date = today;

  insert into t_check (name, ok, detail)
  values ('0.1 a 20-page wird reached all six',
          (select count(*) from public.daily_assignments
            where group_id = g and assignment_date = today) = 6,
          (select count(*)::text from public.daily_assignments
            where group_id = g and assignment_date = today));

  -- Everyone finishes their wird, then the times are pinned so the suite does
  -- not depend on the hour it is run at.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_ua, 'pe-a-0001');
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_ub, 'pe-b-0001');
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_uc, 'pe-c-0001');
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_ud, 'pe-d-0001');
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_ue, 'pe-e-0001');
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uf)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_uf, 'pe-f-0001');
  execute 'reset role';

  update public.daily_assignments
    set completed_at = (today + time '09:30') at time zone 'Asia/Damascus'
    where id = a_ua;
  update public.daily_assignments
    set completed_at = (today + time '09:40') at time zone 'Asia/Damascus'
    where id = a_ub;
  update public.daily_assignments
    set completed_at = (today + time '11:30') at time zone 'Asia/Damascus'
    where id = a_uc;
  update public.daily_assignments
    set completed_at = (today + time '14:00') at time zone 'Asia/Damascus'
    where id = a_ud;
  update public.daily_assignments
    set completed_at = (today + time '15:00') at time zone 'Asia/Damascus'
    where id = a_ue;
  update public.daily_assignments
    set completed_at = (today + time '15:00') at time zone 'Asia/Damascus'
    where id = a_uf;

  -- D spent the day paying off owed pages: the group's due window starts after
  -- their own portion, so every page they read today was owed (billable 0).
  update public.daily_assignments
    set due_start_page = end_page + 1,
        due_end_page = end_page + 20
    where id = a_ud;

  -- Two bids: A commits to 15 (above the cap), C to 3 (inside it).
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into b_ua from public.place_bid(a_ua, 15);
  perform public.complete_bid(b_ua.id);
  execute 'reset role';
  update public.bids
    set completed_at = (today + time '15:00') at time zone 'Asia/Damascus'
    where id = b_ua.id;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  select * into b_uc from public.place_bid(a_uc, 3);
  perform public.complete_bid(b_uc.id);
  execute 'reset role';
  update public.bids
    set completed_at = (today + time '11:00') at time zone 'Asia/Damascus'
    where id = b_uc.id;

  perform public.recompute_day_points(g, today);

  -- ===== 1. The caps and the bid =====================================
  select total_points, pages_read, pages_points, speed_points, finish_rank
    into x, y, z, w, p1
    from public.points_ledger
    where group_id = g and user_id = ua and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('1.1 A: 10 + 20 + 15 + 5 + 3 = 53; the bid''s 15:00 time did not cost the early bonus',
          x = 53 and y = 35 and z = 35 and w = 8 and p1 = 1,
          format('total=%s pages=%s pages_pts=%s speed=%s rank=%s',
                 x, y, z, w, p1));

  select total_points, pages_read, pages_points, speed_points, finish_rank
    into x, y, z, w, p1
    from public.points_ledger
    where group_id = g and user_id = ub and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('1.2 B: a 20-page wird is paid in full under the cap of 20 (10+20+5+2=37)',
          x = 37 and y = 20 and z = 20 and w = 7 and p1 = 2,
          format('total=%s pages=%s pages_pts=%s speed=%s rank=%s',
                 x, y, z, w, p1));

  select total_points, pages_read, pages_points, speed_points, finish_rank
    into x, y, z, w, p1
    from public.points_ledger
    where group_id = g and user_id = uc and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('1.3 C: a 3-page bid adds exactly 3, once (10+23+5+1=39)',
          x = 39 and y = 23 and z = 23 and w = 6 and p1 = 3,
          format('total=%s pages=%s pages_pts=%s speed=%s rank=%s',
                 x, y, z, w, p1));

  select total_points, pages_read, pages_points, speed_points, finish_rank
    into x, y, z, w, p1
    from public.points_ledger
    where group_id = g and user_id = ud and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('1.4 D: a pure catch-up day keeps the 10 of showing up and no page point',
          x = 10 and y = 20 and z = 0 and w = 0 and p1 = 4,
          format('total=%s pages=%s pages_pts=%s speed=%s rank=%s',
                 x, y, z, w, p1));

  select coalesce(sum(total_points), 0) into x
    from public.points_ledger where group_id = g and day = today
      and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('1.5 the six days total 53+37+39+10+30+30 = 199', x = 199,
          'sum=' || x);

  -- ===== 2. Every row adds up =========================================
  select count(*) into x
    from public.leaderboard_days
    where group_id = g and day = today
      and total_points <> (pages_points + speed_points + bonus_points);
  insert into t_check (name, ok, detail)
  values ('2.1 total = pages + speed + attendance on every row', x = 0,
          'bad_rows=' || x);

  -- ===== 3. Recomputing twice changes nothing =========================
  perform public.recompute_day_points(g, today);
  select coalesce(sum(total_points), 0) into y
    from public.points_ledger where group_id = g and day = today
      and source = 'daily';
  select coalesce(sum(points), 0) into z
    from public.global_points_days
    where user_id in (ua, ub, uc, ud, ue, uf) and day = today;
  insert into t_check (name, ok, detail)
  values ('3.1 the recompute is idempotent (199 again)', y = 199 and z = 199,
          format('ledger=%s global=%s', y, z));

  -- ===== 4. The freeze costs 100 ======================================
  insert into t_check (name, ok, detail)
  values ('4.1 the freeze price is one function and it says 100',
          public.freeze_price() = 100, 'price=' || public.freeze_price());

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.my_freeze();
  raised := null;
  begin
    perform public.buy_freeze();
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('4.2 53 points cannot buy a 100-point freeze',
          fr.price = 100 and fr.can_buy = false and raised = 'not_enough_points',
          format('price=%s can_buy=%s error=%s',
                 fr.price, fr.can_buy, coalesce(raised, 'none')));

  -- ===== 5. Identical days share the place ============================
  -- E and F finished at the same minute, same pages, same points: the board
  -- must rank them equal instead of splitting them by id.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select l.place into p1 from public.group_leaderboard(g, 'day', today) l
    where l.user_id = ue;
  select l.place into p2 from public.group_leaderboard(g, 'day', today) l
    where l.user_id = uf;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.1 two identical days share the place (rank, not row_number)',
          p1 = p2 and p1 = 4, format('e=%s f=%s', p1, p2));

  -- ===== 6. The wird's own cap is 20 (owner, 2026-12-13) =============
  -- A second, deliberately tiny group: one member whose portion is the group's
  -- 25 pages, one whose portion is 15. The mazayada on top is not capped at all,
  -- whatever size it is.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ug)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-السقف-٢٠', 25)).id into g2;
  execute 'reset role';
  select invite_code into code2 from public.groups where id = g2;
  update public.groups set join_policy = 'code', type = 'private' where id = g2;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uh)::text, true);
  execute 'set local role authenticated';
  perform public.join_group_by_code(code2);
  execute 'reset role';
  perform public.distribute_daily_wird();

  select id into a_ug from public.daily_assignments
    where group_id = g2 and user_id = ug and assignment_date = today;
  select id into a_uh from public.daily_assignments
    where group_id = g2 and user_id = uh and assignment_date = today;

  -- G's portion is fifteen of the group's twenty-five pages.
  update public.daily_assignments
    set start_page = 1, end_page = 15,
        due_start_page = 1, due_end_page = 15
    where id = a_ug;

  insert into t_check (name, ok, detail)
  values ('6.1 the fixtures are a 25-page portion and a 15-page one',
          (select end_page - start_page + 1 from public.daily_assignments
            where id = a_uh) = 25
          and (select end_page - start_page + 1 from public.daily_assignments
            where id = a_ug) = 15,
          'wird=' || (select end_page - start_page + 1
                       from public.daily_assignments where id = a_uh)
            || '/' || (select end_page - start_page + 1
                        from public.daily_assignments where id = a_ug));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uh)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_uh, 'pe-h-0001');
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ug)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_ug, 'pe-g-0001');
  execute 'reset role';
  update public.daily_assignments
    set completed_at = (today + time '09:00') at time zone 'Asia/Damascus'
    where id = a_uh;
  update public.daily_assignments
    set completed_at = (today + time '09:05') at time zone 'Asia/Damascus'
    where id = a_ug;
  perform public.recompute_day_points(g2, today);

  select pages_read, pages_points, total_points into x, y, z
    from public.leaderboard_days
    where group_id = g2 and user_id = uh and day = today;
  insert into t_check (name, ok, detail)
  values ('6.2 a 25-page wird is capped at 20 (10 + 20 + 5 + 3 = 38)',
          x = 25 and y = 20 and z = 38,
          format('pages=%s pts=%s total=%s', x, y, z));

  select pages_read, pages_points, total_points into x, y, z
    from public.leaderboard_days
    where group_id = g2 and user_id = ug and day = today;
  insert into t_check (name, ok, detail)
  values ('6.3 a 15-page wird is paid in full (10 + 15 + 5 + 2 = 32)',
          x = 15 and y = 15 and z = 32,
          format('pages=%s pts=%s total=%s', x, y, z));

  -- Thirty mazayada pages on the capped wird, twenty-five on the small one: the
  -- cap never touches them.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uh)::text, true);
  execute 'set local role authenticated';
  perform public.record_mazayada_session(
    a_uh, array(select generate_series(26, 55)), now(), 'pe-h-k1');
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ug)::text, true);
  execute 'set local role authenticated';
  perform public.record_mazayada_session(
    a_ug, array(select generate_series(16, 40)), now(), 'pe-g-k1');
  execute 'reset role';
  perform public.recompute_day_points(g2, today);

  select pages_read, pages_points, total_points into x, y, z
    from public.leaderboard_days
    where group_id = g2 and user_id = uh and day = today;
  insert into t_check (name, ok, detail)
  values ('6.4 the mazayada is unlimited on top (20 capped + 30 read: 10+50+5+3=68)',
          x = 55 and y = 50 and z = 68,
          format('pages=%s pts=%s total=%s', x, y, z));

  select pages_read, pages_points, total_points into x, y, z
    from public.leaderboard_days
    where group_id = g2 and user_id = ug and day = today;
  insert into t_check (name, ok, detail)
  values ('6.5 …and on a small wird too (15 + 25 read: 10+40+5+2=57)',
          x = 40 and y = 40 and z = 57,
          format('pages=%s pts=%s total=%s', x, y, z));

  -- ===== 7. The breakdown the statistics screen reads =================
  -- The ledger says what it paid, and the two identities hold: the wird's own
  -- part plus the mazayada's is the page part, and the page part plus speed
  -- plus attendance is the total.
  select pages_points, bid_points, speed_points, bonus_points, total_points
    into x, y, z, w, p1
    from public.points_ledger
    where group_id = g and user_id = ua and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('7.1 a row splits into 20 wird + 15 mazayada, 8 speed, 10 attendance',
          x = 35 and y = 15 and z = 8 and w = 10 and p1 = 53
          and p1 = x + z + w and (x - y) = 20,
          format('pages=%s bid=%s speed=%s bonus=%s total=%s',
                 x, y, z, w, p1));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.my_stats(1) s where s.day = today;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('7.2 my_stats answers today''s breakdown in one read',
          fr.pages_read = 35 and fr.points = 53 and fr.wird_points = 20
          and fr.speed_points = 8 and fr.bid_points = 15
          and fr.bonus_points = 10,
          format('pages=%s total=%s wird=%s speed=%s bid=%s bonus=%s',
                 fr.pages_read, fr.points, fr.wird_points, fr.speed_points,
                 fr.bid_points, fr.bonus_points));

  select pages_points, bid_points into x, y
    from public.points_ledger
    where group_id = g2 and user_id = uh and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('7.3 a capped wird under a big mazayada reads 20 + 30',
          x = 50 and y = 30 and (x - y) = 20,
          format('pages=%s bid=%s wird=%s', x, y, x - y));

  -- ===== Cleanup ======================================================
  delete from public.notifications_log
    where group_id = g or user_id in (ua, ub, uc, ud, ue, uf);
  delete from public.leaderboard_days where group_id = g;
  delete from public.points_ledger where group_id = g;
  delete from public.global_points_days
    where user_id in (ua, ub, uc, ud, ue, uf);
  delete from public.bids where group_id = g;
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub, uc, ud, ue, uf);

  delete from public.notifications_log
    where group_id = g2 or user_id in (ug, uh);
  delete from public.leaderboard_days where group_id = g2;
  delete from public.points_ledger where group_id = g2;
  delete from public.global_points_days where user_id in (ug, uh);
  delete from public.bids where group_id = g2;
  delete from public.groups where id = g2;
  delete from auth.users where id in (ug, uh);
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;