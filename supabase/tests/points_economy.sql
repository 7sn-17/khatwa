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
--   * a 20-page wird is capped at 10 page points;
--   * a 15-page bid is paid 1 a page with **no cap** (owner, 2026-12-13) and is
--     paid **once** (no flat bonus); the wird's own part keeps its cap of 10;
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
  today date := (now() at time zone 'Asia/Damascus')::date;
  g uuid;
  code text;
  a_ua uuid;
  a_ub uuid;
  a_uc uuid;
  a_ud uuid;
  a_ue uuid;
  a_uf uuid;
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
     '{"provider":"google"}', '{"full_name":"واو"}', now(), now());

  -- A 20-page group: wide enough to hit the page cap.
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
  values ('1.1 A: 10 + (20→10) + 15 + 5 + 3 = 43; the bid''s 15:00 time did not cost the early bonus',
          x = 43 and y = 35 and z = 25 and w = 8 and p1 = 1,
          format('total=%s pages=%s pages_pts=%s speed=%s rank=%s',
                 x, y, z, w, p1));

  select total_points, pages_read, pages_points, speed_points, finish_rank
    into x, y, z, w, p1
    from public.points_ledger
    where group_id = g and user_id = ub and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('1.2 B: a 20-page wird is capped at 10 page points (10+10+5+2=27)',
          x = 27 and y = 20 and z = 10 and w = 7 and p1 = 2,
          format('total=%s pages=%s pages_pts=%s speed=%s rank=%s',
                 x, y, z, w, p1));

  select total_points, pages_read, pages_points, speed_points, finish_rank
    into x, y, z, w, p1
    from public.points_ledger
    where group_id = g and user_id = uc and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('1.3 C: a 3-page bid adds exactly 3, once (10+13+5+1=29)',
          x = 29 and y = 23 and z = 13 and w = 6 and p1 = 3,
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
  values ('1.5 the six days total 43+27+29+10+20+20 = 149', x = 149,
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
  values ('3.1 the recompute is idempotent (149 again)', y = 149 and z = 149,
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
  values ('4.2 43 points cannot buy a 100-point freeze',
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
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;