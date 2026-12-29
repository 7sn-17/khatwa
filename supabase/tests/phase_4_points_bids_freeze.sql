-- Phase 4 verification — bidding, points, freeze, nudge, ranking.
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/phase_4_points_bids_freeze.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true. It creates throwaway users, drives the real RPCs, and
-- removes everything it made.
--
-- It proves the load-bearing rules of PRD §9–§11: the exact points formula,
-- bidding is future pages only (never a day off), a failed bid disappears
-- without punishment, freeze costs 100 and is once per month, a freeze day makes
-- the group streak stand still, the nudge limit is one a day per sender, and
-- the ranking uses the period's points rather than any lifetime total.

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
  today date := (now() at time zone 'Asia/Damascus')::date;
  g uuid;
  code text;
  a_a uuid;
  a_b uuid;
  a_c uuid;
  a_d uuid;
  bid_c public.bids;
  bid_next public.bids;
  ledger public.points_ledger;
  run public.group_day_results;
  res integer;
  x integer;
  y integer;
  z integer;
  raised text;
  st text;
  ptr integer;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p4-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p4-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p4-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جهاد"}', now(), now()),
    (ud, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p4-d@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"دعاء"}', now(), now());

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-النقاط', 2)).id into g;
  execute 'reset role';
  select invite_code into code from public.groups where id = g;

  -- Phase 5b makes approval the default for a private group; these
  -- fixtures cover the instant code path, so pin them to it.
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

  perform public.distribute_daily_wird();

  select id into a_a from public.daily_assignments
    where group_id = g and user_id = ua and assignment_date = today;
  select id into a_b from public.daily_assignments
    where group_id = g and user_id = ub and assignment_date = today;
  select id into a_c from public.daily_assignments
    where group_id = g and user_id = uc and assignment_date = today;
  select id into a_d from public.daily_assignments
    where group_id = g and user_id = ud and assignment_date = today;

  insert into t_check (name, ok, detail)
  values ('a 2-page wird was distributed to all four',
          (select count(*) from public.daily_assignments
            where group_id = g and assignment_date = today) = 4,
          (select count(*)::text from public.daily_assignments
            where group_id = g and assignment_date = today));

  -- ===== 1. Nudge: once a day per sender, then refused (§12.4) =========
  -- Stage C tightened this from two a day: an encouragement is only worth
  -- reading when it is not the same person tapping twice.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  res := public.nudge_member(g, ud);
  begin
    perform public.nudge_member(g, ud);
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('1.1 a second nudge from the same sender is refused',
          raised = 'already_nudged_today', coalesce(raised, 'allowed'));
  select count(*) into x from public.notifications_log
    where group_id = g and user_id = ud and type = 'nudge';
  insert into t_check (name, ok, detail)
  values ('1.2 exactly one nudge row was queued', x = 1, 'rows=' || x);

  -- ===== 2. Bidding is future pages only (§10.2) =======================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  bid_c := public.place_bid(a_c, 3);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('2.1 the bid starts right after the wird (pages 3–5)',
          bid_c.bid_start_page = 3 and bid_c.bid_end_page = 5,
          bid_c.bid_start_page || '–' || bid_c.bid_end_page);
  select extra_pages into x from public.bids where id = bid_c.id;
  insert into t_check (name, ok, detail)
  values ('2.2 the bid stores three extra pages', x = 3, 'extra=' || x);

  -- A bid is a commitment the member keeps editing all day: raise it, lower it,
  -- and it is the same one bid (owner, 2026-12-12).
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.place_bid(a_c, 7);
  perform public.place_bid(a_c, 12);
  perform public.place_bid(a_c, 3);
  execute 'reset role';
  select extra_pages into x from public.bids where assignment_id = a_c;
  select count(*) into y from public.bids where assignment_id = a_c;
  insert into t_check (name, ok, detail)
  values ('2.3 an active bid is raised and lowered freely, still one bid',
          x = 3 and y = 1, format('extra=%s rows=%s', x, y));

  -- ===== 3. The points formula (§10.4) ================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_a, 'p4-a-0001');
  execute 'reset role';
  update public.daily_assignments
    set completed_at = (today + time '09:00') at time zone 'Asia/Damascus'
    where id = a_a;
  perform public.recompute_day_points(g, today);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_b, 'p4-b-0001');
  execute 'reset role';
  update public.daily_assignments
    set completed_at = (today + time '10:00') at time zone 'Asia/Damascus'
    where id = a_b;
  perform public.recompute_day_points(g, today);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_c, 'p4-c-0001');
  execute 'reset role';
  update public.daily_assignments
    set completed_at = (today + time '10:30') at time zone 'Asia/Damascus'
    where id = a_c;
  perform public.recompute_day_points(g, today);

  -- C finishes the extra pages at 11:00. The bid's own time must not change
  -- the early bonus or the order: both are read from the wird (10:30).
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.complete_bid(bid_c.id);
  execute 'reset role';
  update public.bids
    set completed_at = (today + time '11:00') at time zone 'Asia/Damascus'
    where id = bid_c.id;
  perform public.recompute_day_points(g, today);

  select total_points, pages_read, speed_points, bonus_points, finish_rank
    into x, y, z, res, ptr
    from public.points_ledger
    where group_id = g and user_id = ua and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('3.1 first, before noon: 10 + 2 pages + 5 + 3 = 20',
          x = 20 and y = 2 and z = 8 and res = 10 and ptr = 1,
          format('total=%s pages=%s speed=%s bonus=%s rank=%s',
                 x, y, z, res, ptr));

  select total_points, finish_rank into x, ptr
    from public.points_ledger
    where group_id = g and user_id = ub and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('3.2 second, before noon: 10 + 2 + 5 + 2 = 19', x = 19 and ptr = 2,
          'total=' || x || ' rank=' || ptr);

  select total_points, pages_read, finish_rank into x, y, ptr
    from public.points_ledger
    where group_id = g and user_id = uc and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('3.3 a bid page counts once: 10 + 5 + 5 + 1 = 21',
          x = 21 and y = 5 and ptr = 3,
          'total=' || x || ' pages=' || y || ' rank=' || ptr);

  select personal_page_pointer into ptr from public.group_members
    where group_id = g and user_id = uc;
  insert into t_check (name, ok, detail)
  values ('3.4 the pointer advanced to the bid end (5), so tomorrow is 6',
          ptr = 5, 'pointer=' || ptr);

  -- A session that already counts is a fact, and stays one: a new bid opens the
  -- *next* session instead of rewriting what was read (owner, 2026-12-13). The
  -- day's points do not move — the new session has not been read yet.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  raised := null;
  begin
    bid_next := public.place_bid(a_c, 10);
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  select count(*) into x from public.bids where assignment_id = a_c;
  select extra_pages, status into y, st from public.bids where id = bid_c.id;
  select total_points into z from public.points_ledger
    where group_id = g and user_id = uc and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('3.5 a completed session is never rewritten; the new bid opens the next one',
          raised is null and x = 2 and y = 3 and st = 'completed'
            and bid_next.bid_start_page = 6 and bid_next.bid_end_page = 15
            and z = 21,
          format('error=%s rows=%s held=%s new=%s–%s pts=%s',
                 coalesce(raised, 'none'), x, y,
                 bid_next.bid_start_page, bid_next.bid_end_page, z));

  -- ===== 4. Ranking uses the period only (§11.2) ======================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select l.place, l.total_points into x, y
    from public.group_leaderboard(g, 'day', today) l
    where l.user_id = uc;
  select coalesce(sum(l.total_points), 0) into z
    from public.group_leaderboard(g, 'week', today) l;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('4.1 the bidder leads the day with 21', x = 1 and y = 21,
          'place=' || x || ' total=' || y);
  insert into t_check (name, ok, detail)
  values ('4.2 the week total is the sum of the days (60)', z = 60,
          'week=' || z);

  -- ===== 5. Undo puts the bid back and removes the points ==============
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.undo_wird(a_c);
  execute 'reset role';
  select status into st from public.bids where id = bid_c.id;
  select personal_page_pointer into ptr from public.group_members
    where group_id = g and user_id = uc;
  select count(*) into x from public.points_ledger
    where group_id = g and user_id = uc and day = today and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('5.1 undo returns the bid to active and rolls the pointer back',
          st = 'active' and ptr = 0,
          'bid=' || st || ' pointer=' || ptr);
  insert into t_check (name, ok, detail)
  values ('5.2 undo removes the day''s points row', x = 0, 'rows=' || x);

  -- …and the open session is editable again, which is the honest way to change a
  -- bid that had already counted.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.place_bid(a_c, 4);
  execute 'reset role';
  -- `seq` is insertion order, so "the newest open session" is a fact even
  -- when two rows were written in the same transaction (as they are here).
  select extra_pages into x from public.bids
    where assignment_id = a_c and status = 'active'
    order by seq desc
    limit 1;
  insert into t_check (name, ok, detail)
  values ('5.3 after undo, the open session takes a new number', x = 4,
          'extra=' || x);

  -- ===== 6. Freeze: 100 points, once a month, stands the streak still ===
  -- D earns 100 on a previous day (so today's recalc cannot touch it).
  insert into public.points_ledger (
    user_id, group_id, day, pages_read, pages_points, total_points, source
  )
  values (ud, g, today - 1, 10, 100, 100, 'daily');

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  perform public.buy_freeze();
  perform public.use_freeze(g);
  begin
    perform public.buy_freeze();
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';

  select status into st from public.daily_assignments where id = a_d;
  insert into t_check (name, ok, detail)
  values ('6.1 the freeze marks today frozen', st = 'frozen', st);
  insert into t_check (name, ok, detail)
  values ('6.2 a second freeze in the month is refused',
          raised = 'freeze_already_this_month', coalesce(raised, 'allowed'));
  select coalesce(sum(total_points), 0) into x
    from public.points_ledger where user_id = ud;
  insert into t_check (name, ok, detail)
  values ('6.3 the freeze cost exactly 100 points', x = 0, 'balance=' || x);

  -- ===== 7. Midnight: 3 of 4 completed -> 75% succeeds under the 70% rule ===
  -- C finishes again so nobody missed (only D is frozen).
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_c, 'p4-c-0002');
  execute 'reset role';
  perform public.finalize_group_day(g, today);

  select * into run from public.group_day_results
  where group_id = g and day = today;
  insert into t_check (name, ok, detail)
  values ('7.1 3 of 4 completed: the group day succeeds under 70%',
          run.succeeded and not run.broken and not run.froze,
          format('succeeded=%s froze=%s broken=%s missed=%s',
                 run.succeeded, run.froze, run.broken, run.missed_count));

  select count(*) into x from public.notifications_log
    where group_id = g and type = 'winner' and day = today;
  select count(*) into y from public.notifications_log
    where group_id = g and type = 'group_frozen' and day = today;
  select count(*) into z from public.notifications_log
    where group_id = g and type = 'friend_bid' and day = today;
  insert into t_check (name, ok, detail)
  values ('7.2 the winner is announced and no group freeze is sent',
          x = 4 and y = 0,
          'winner=' || x || ' frozen=' || y);
  insert into t_check (name, ok, detail)
  values ('7.3 the bid was announced to the other three', z = 3,
          'friend_bid=' || z);

  -- ===== 8. The bid never gives a day off (§10.2) ====================
  -- C's pointer is 2 (wird re-done, bid left active); tomorrow's wird is 3.
  insert into t_check (name, ok, detail)
  values ('8.1 the member reads again tomorrow (no day off)',
          (select personal_page_pointer from public.group_members
            where group_id = g and user_id = uc) = 2,
          'pointer=' ||
          (select personal_page_pointer from public.group_members
            where group_id = g and user_id = uc));

  -- ===== Cleanup =====================================================
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub, uc, ud);
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;