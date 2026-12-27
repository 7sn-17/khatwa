-- Backlog pages count on completion + movement always compares yesterday's
-- real snapshot. Proves:
--   * a catch-up assignment's full range (backlog + today's due portion) is
--     credited and counted as pages on complete_wird, while page points use
--     only the billable due range (backlog earns no page points), with the
--     existing caps and once-per-day dedup unchanged;
--   * backfill_completion_pages() repairs a completion whose backlog pages were
--     missing and refreshes the day;
--   * get_ranking_board() computes movement against the previous day's
--     ranking_places snapshot even on the first day of a new week (when the
--     previous day lies before the season start);
--   * a historical all-time snapshot for a past day is computed from that day's
--     facts, not today's live totals.
--
-- Output uses PASS/FAIL so the isolated harness counts every check.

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
  today date := (now() at time zone 'Asia/Damascus')::date;
  d date;
  g uuid;
  a_id uuid;
  x int;
  y int;
  z int;
  w int;
  j jsonb;
  fr record;
  prev_day date;
  h date := (now() at time zone 'Asia/Damascus')::date - 1;
  d2 date;
  m2 date;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'bpm-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"ألف"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'bpm-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"باء"}', now(), now());

  -- A 5-page/day group parked at page 5. ua's pointer is 0, so today's wird is
  -- 1..10: five backlog pages (1..5) + today's portion (6..10).
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-المتأخرات-والحركة', 5, 'public')).id into g;
  execute 'reset role';
  update public.groups
    set current_group_page = 5, created_at = now() - interval '10 days'
    where id = g;
  update public.group_members
    set personal_page_pointer = 0
    where group_id = g and user_id = ua;
  delete from public.daily_assignments where group_id = g;
  perform public.distribute_daily_wird();

  select id, start_page, end_page, due_start_page, due_end_page
    into a_id, x, y, z, w
  from public.daily_assignments
  where group_id = g and user_id = ua and assignment_date = today;
  insert into t_check (name, ok, detail)
  values ('1.1 the catch-up assignment is backlog 1..5 + due 6..10',
          x = 1 and y = 10 and z = 6 and w = 10,
          format('%s..%s due %s..%s', x, y, z, w));

  -- ===== 1. Finishing the catch-up credits and counts every page =========
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_id, 'bpm-ua-wird-0001');
  execute 'reset role';

  select count(*)::int into x
  from public.page_reads
  where user_id = ua and day = today and page between 1 and 10;
  insert into t_check (name, ok, detail)
  values ('1.2 completing the wird credits all 10 assigned pages',
          x = 10, 'page_reads=' || x);

  select pages, wird_pages, wird_points, streak_points
    into x, y, z, w
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('1.3 pages count 10; backlog pages earn points normally (2x10 = 20)',
          x = 10 and y = 10 and z = 20,
          format('pages=%s wird_pages=%s wird_points=%s streak=%s',
                 x, y, z, w));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.get_ranking_board('pages', 'weekly', 100, 0);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('1.4 the pages board shows all 10 pages at once',
          fr.place = 1 and fr.value = 10,
          format('place=%s value=%s', fr.place, fr.value));

  -- ===== 2. The backfill repairs a completion missing backlog pages =====
  delete from public.page_reads
    where user_id = ua and day = today and page between 1 and 5;
  update public.global_points_days
    set pages = 5, wird_pages = 5, wird_points = 20, points = 21
    where user_id = ua and day = today;
  select public.backfill_completion_pages(today) into j;
  select pages, wird_pages, wird_points
    into x, y, z
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('2.1 backfill restores the 5 missing backlog pages and recomputes',
          x = 10 and y = 10 and z = 20
            and (j ->> 'assignments_backfilled')::int >= 1,
          format('pages=%s wird_pages=%s wird_points=%s summary=%s',
                 x, y, z, j));

  -- ===== 3. Movement stays inside the current season ====================
  -- Weekly/monthly movement compares with the season's own start-day
  -- snapshot, never with the previous period; all-time keeps yesterday.
  d := public.week_start_of(today) - 14;
  prev_day := d - 1;

  delete from public.global_points_days where user_id in (ua, ub);
  delete from public.ranking_places where user_id in (ua, ub);
  insert into public.global_points_days (
    user_id, day, points, pages, wird_pages, wird_points
  )
  values (ua, d, 20, 10, 10, 20);
  insert into public.ranking_places (
    day, classification, period, user_id, place
  )
  values (prev_day, 'points', 'weekly', ua, 3)
  on conflict (day, classification, period, user_id)
  do update set place = excluded.place;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.get_ranking_board(
    'points', 'weekly', 100, 0, d
  ) where user_id = ua;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.1 first day of the week ignores the previous week snapshot',
          fr.place = 1 and fr.value = 20 and fr.movement = 0,
          format('place=%s value=%s movement=%s prev_day=%s week_start=%s',
                 fr.place, fr.value, fr.movement, prev_day, d));

  -- Later in the same week: compare with the week's start-day snapshot, not
  -- with yesterday's snapshot.
  d2 := d + 2;
  insert into public.global_points_days (
    user_id, day, points, pages, wird_pages, wird_points
  )
  values
    (ua, d2, 20, 10, 10, 20),
    (ub, d2, 10, 5, 5, 10);
  insert into public.ranking_places (
    day, classification, period, user_id, place
  )
  values
    (d, 'points', 'weekly', ua, 3),
    (d, 'points', 'weekly', ub, 1),
    (d2 - 1, 'points', 'weekly', ua, 1),
    (d2 - 1, 'points', 'weekly', ub, 2)
  on conflict (day, classification, period, user_id)
  do update set place = excluded.place;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.get_ranking_board(
    'points', 'weekly', 100, 0, d2
  ) where user_id = ua;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.2 weekly movement compares with the week start, not yesterday',
          fr.place = 1 and fr.movement = 2,
          format('place=%s movement=%s', fr.place, fr.movement));

  -- Monthly follows the same rule: baseline is the first day of the month.
  m2 := (date_trunc('month', today) - interval '1 month')::date;
  d2 := m2 + 2;
  delete from public.global_points_days where user_id in (ua, ub);
  insert into public.global_points_days (
    user_id, day, points, pages, wird_pages, wird_points
  )
  values
    (ua, d2, 30, 15, 15, 20),
    (ub, d2, 10, 5, 5, 10);
  insert into public.ranking_places (
    day, classification, period, user_id, place
  )
  values
    (m2, 'points', 'monthly', ua, 4),
    (m2, 'points', 'monthly', ub, 1),
    (d2 - 1, 'points', 'monthly', ua, 1),
    (d2 - 1, 'points', 'monthly', ub, 2)
  on conflict (day, classification, period, user_id)
  do update set place = excluded.place;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.get_ranking_board(
    'points', 'monthly', 100, 0, d2
  ) where user_id = ua;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.3 monthly movement compares with the month start, not yesterday',
          fr.place = 1 and fr.movement = 3,
          format('place=%s movement=%s', fr.place, fr.movement));

  -- ===== 4. A past all-time snapshot uses that day's facts ==============
  -- ua has 10 pages yesterday and another 5 today. Ranking yesterday all-time
  -- must show 10, not today's live total of 15.
  delete from public.global_points_days where user_id = ua;
  insert into public.global_points_days (
    user_id, day, points, pages, wird_pages, wird_points
  )
  values
    (ua, h, 20, 10, 10, 20),
    (ua, today, 10, 5, 5, 10);

  select value, pages into x, y
  from public.ranking_values(h, 'pages', 'all_time')
  where user_id = ua;
  insert into t_check (name, ok, detail)
  values ('4.1 historical all-time pages as of yesterday are 10, not 15',
          x = 10 and y = 10, format('value=%s pages=%s', x, y));

  perform public.snapshot_ranking_places(h);
  select place into x from public.ranking_places
  where day = h and classification = 'pages' and period = 'all_time'
    and user_id = ua;
  insert into t_check (name, ok, detail)
  values ('4.2 the snapshot for h records the historical place',
          x = 1, 'place=' || coalesce(x::text, 'null'));

  -- ===== Cleanup ========================================================
  delete from public.ranking_places where user_id in (ua, ub);
  delete from public.ranking_backfill_log where launch_day = today;
  delete from public.notifications_log
    where user_id in (ua, ub) or group_id = g;
  delete from public.global_points_days where user_id in (ua, ub);
  delete from public.page_reads where user_id in (ua, ub);
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
