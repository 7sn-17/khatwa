-- Ranking V2 — points math, page/adhkar anti-cheat, seasons, badges,
-- rankings, profile facts and the celebration queue.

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
  d1 date := today - 1;
  d2 date := today - 2;
  d3 date := today - 3;
  d4 date := today - 4;
  d5 date := today - 5;
  d6 date := today - 6;
  week_end_date date := public.week_start_of(today - 60) + 6;
  week_start_date date := week_end_date - 6;
  g uuid;
  code text;
  brole text;
  st text;
  j jsonb;
  x integer;
  y integer;
  z integer;
  w integer;
  v1 integer;
  v2 integer;
  v3 integer;
  v4 integer;
  v5 integer;
  fr record;
  rec record;
  raised text;
  b1 boolean;
  b2 boolean;
  inviter_code text;
  first_celebration bigint;
  pending_count integer;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'rv-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"ألف"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'rv-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"باء"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'rv-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جيم"}', now(), now()),
    (ud, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'rv-d@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"دال"}', now(), now()),
    (ue, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'rv-e@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"هاء"}', now(), now()),
    (uf, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'rv-f@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"واو"}', now(), now());

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-الترتيب-٢', 20)).id into g;
  execute 'reset role';
  select invite_code into code from public.groups where id = g;
  update public.groups set join_policy = 'code', type = 'private'
    where id = g;

  foreach brole in array array['b', 'c', 'd', 'f'] loop
    perform set_config('request.jwt.claims',
      json_build_object('sub', case brole
        when 'b' then ub when 'c' then uc when 'd' then ud else uf end
      )::text, true);
    execute 'set local role authenticated';
    perform public.join_group_by_code(code);
    execute 'reset role';
  end loop;

  insert into t_check (name, ok, detail)
  values ('1.1 Damascus Fajr and Asr windows are real times',
    public.damascus_fajr_hour(date '2026-12-25') between 4 and 7
      and public.damascus_asr_hour(date '2026-12-25') between 13 and 17,
    'fajr=' || round(public.damascus_fajr_hour(date '2026-12-25')::numeric, 2)
      || ' asr=' || round(
        public.damascus_asr_hour(date '2026-12-25')::numeric, 2
      ));

  -- ===== 2. Worked examples =============================================
  -- Example 1: 5-page wird + morning/evening adhkar + streak day 3 = 43.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, status, completed_at
  )
  values (
    g, ua, d1, 1, 5, 1, 5, 'completed',
    (d1 + time '10:00') at time zone 'Asia/Damascus'
  );
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at
  )
  select ua, d1, p, g,
    ((d1 + time '09:50') at time zone 'Asia/Damascus'),
    ((d1 + time '09:51') at time zone 'Asia/Damascus')
  from generate_series(1, 5) p;
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  values
    (ua, d1, 'morning', 'm1', 1, 2,
     ((d1 + time '08:59') at time zone 'Asia/Damascus'),
     ((d1 + time '09:00') at time zone 'Asia/Damascus')),
    (ua, d1, 'morning', 'm2', 1, 2,
     ((d1 + time '08:59') at time zone 'Asia/Damascus'),
     ((d1 + time '09:00') at time zone 'Asia/Damascus')),
    (ua, d1, 'evening', 'e1', 1, 2,
     ((d1 + time '17:59') at time zone 'Asia/Damascus'),
     ((d1 + time '18:00') at time zone 'Asia/Damascus')),
    (ua, d1, 'evening', 'e2', 1, 2,
     ((d1 + time '17:59') at time zone 'Asia/Damascus'),
     ((d1 + time '18:00') at time zone 'Asia/Damascus'));
  update public.group_members set personal_streak = 3
    where group_id = g and user_id = ua;
  perform public.recompute_user_day(ua, d1);
  select points, pages, wird_points, extra_points, adhkar_points,
         streak_points, reward_points
    into x, y, z, w, v1, v2, v3
  from public.global_points_days where user_id = ua and day = d1;
  insert into t_check (name, ok, detail)
  values ('2.1 5-page wird + morning/evening + streak 3 = 32 (no completion bonus)',
    x = 32 and y = 5 and z = 10 and w = 0 and v1 = 20 and v2 = 2 and v3 = 0,
    format('points=%s pages=%s wird=%s extra=%s adhkar=%s streak=%s',
      x, y, z, w, v1, v2, v3));

  -- Example 2: 20-page wird + streak day 10 = 44.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, status, completed_at
  )
  values (
    g, ub, d2, 1, 20, 1, 20, 'completed',
    (d2 + time '10:00') at time zone 'Asia/Damascus'
  );
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at
  )
  select ub, d2, p, g,
    ((d2 + time '09:50') at time zone 'Asia/Damascus'),
    ((d2 + time '09:51') at time zone 'Asia/Damascus')
  from generate_series(1, 20) p;
  update public.group_members set personal_streak = 10
    where group_id = g and user_id = ub;
  perform public.recompute_user_day(ub, d2);
  select points, wird_points, extra_points, adhkar_points, streak_points
    into x, y, z, w, v1
  from public.global_points_days where user_id = ub and day = d2;
  insert into t_check (name, ok, detail)
  values ('2.2 20-page wird + streak 10 = 44 (ceil sqrt 10 = 4)',
    x = 44 and y = 40 and z = 0 and w = 0 and v1 = 4,
    format('points=%s wird=%s extra=%s adhkar=%s streak=%s',
      x, y, z, w, v1));

  -- Example 3: 10-page wird + 15 extra + half morning + sleep = 46.
  insert into public.daily_assignments (
    id, group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, status, completed_at
  )
  values (
    gen_random_uuid(), g, uc, d3, 1, 10, 1, 10, 'completed',
    (d3 + time '10:00') at time zone 'Asia/Damascus'
  );
  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status, completed_at
  )
  select a.id, uc, g, d3, 15, 11, 25, 'completed',
    (d3 + time '14:00') at time zone 'Asia/Damascus'
  from public.daily_assignments a
  where a.group_id = g and a.user_id = uc and a.assignment_date = d3;
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at
  )
  select uc, d3, p, g,
    ((d3 + time '09:50') at time zone 'Asia/Damascus'),
    ((d3 + time '09:51') at time zone 'Asia/Damascus')
  from generate_series(1, 25) p;
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  values
    (uc, d3, 'morning', 'm1', 1, 2,
     ((d3 + time '08:59') at time zone 'Asia/Damascus'),
     ((d3 + time '09:00') at time zone 'Asia/Damascus')),
    (uc, d3, 'sleep', 's1', 1, 1,
     ((d3 + time '21:59') at time zone 'Asia/Damascus'),
     ((d3 + time '22:00') at time zone 'Asia/Damascus'));
  update public.group_members set personal_streak = 1
    where group_id = g and user_id = uc;
  perform public.recompute_user_day(uc, d3);
  select points, pages, wird_points, extra_points, adhkar_points, streak_points
    into x, y, z, w, v1, v2
  from public.global_points_days where user_id = uc and day = d3;
  insert into t_check (name, ok, detail)
  values ('2.3 10-page wird + 15 extra + half morning + sleep = 46',
    x = 46 and y = 25 and z = 20 and w = 15 and v1 = 10 and v2 = 1,
    format('points=%s pages=%s wird=%s extra=%s adhkar=%s streak=%s',
      x, y, z, w, v1, v2));

  -- Live-read pages earn due-page points before completion; adhkar still count.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, status
  )
  values (g, ua, d4, 1, 5, 1, 5, 'pending');
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at, is_live
  )
  select ua, d4, p, g,
    ((d4 + time '09:50') at time zone 'Asia/Damascus'),
    ((d4 + time '09:51') at time zone 'Asia/Damascus'),
    true
  from generate_series(1, 5) p;
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  values
    (ua, d4, 'morning', 'm1', 1, 2,
     ((d4 + time '08:59') at time zone 'Asia/Damascus'),
     ((d4 + time '09:00') at time zone 'Asia/Damascus')),
    (ua, d4, 'morning', 'm2', 1, 2,
     ((d4 + time '08:59') at time zone 'Asia/Damascus'),
     ((d4 + time '09:00') at time zone 'Asia/Damascus'));
  perform public.recompute_user_day(ua, d4);
  select points, wird_points, adhkar_points into x, y, z
  from public.global_points_days where user_id = ua and day = d4;
  insert into t_check (name, ok, detail)
  values ('2.4 live-read due pages earn page points before completion; adhkar 10',
    x = 20 and y = 10 and z = 10,
    format('points=%s wird=%s adhkar=%s', x, y, z));

  -- Freeze day earns no daily points at all.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, status
  )
  values (g, ud, d5, 1, 20, 1, 20, 'frozen');
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  values
    (ud, d5, 'morning', 'm1', 1, 2,
     ((d5 + time '08:59') at time zone 'Asia/Damascus'),
     ((d5 + time '09:00') at time zone 'Asia/Damascus')),
    (ud, d5, 'morning', 'm2', 1, 2,
     ((d5 + time '08:59') at time zone 'Asia/Damascus'),
     ((d5 + time '09:00') at time zone 'Asia/Damascus'));
  perform public.recompute_user_day(ud, d5);
  select coalesce(points, 0), coalesce(adhkar_points, 0) into x, y
  from public.global_points_days where user_id = ud and day = d5;
  insert into t_check (name, ok, detail)
  values ('2.5 freeze day preserves the streak but earns no points',
    coalesce(x, 0) = 0 and coalesce(y, 0) = 0,
    format('points=%s adhkar=%s', x, y));

  -- Component caps: 40 wird + uncapped extra + 25 adhkar + unlimited streak
  -- (ceil sqrt 12 = 4 here); every counted page is counted (no 60/day cap).
  insert into public.daily_assignments (
    id, group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, status, completed_at
  )
  values (
    gen_random_uuid(), g, ud, d6, 1, 20, 1, 20, 'completed',
    (d6 + time '10:00') at time zone 'Asia/Damascus'
  );
  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status, completed_at
  )
  select a.id, ud, g, d6, 60, 21, 80, 'completed',
    (d6 + time '14:00') at time zone 'Asia/Damascus'
  from public.daily_assignments a
  where a.group_id = g and a.user_id = ud and a.assignment_date = d6;
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at
  )
  select ud, d6, p, g,
    ((d6 + time '09:50') at time zone 'Asia/Damascus'),
    ((d6 + time '09:51') at time zone 'Asia/Damascus')
  from generate_series(1, 80) p;
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  values
    (ud, d6, 'morning', 'm1', 1, 2,
     ((d6 + time '08:59') at time zone 'Asia/Damascus'),
     ((d6 + time '09:00') at time zone 'Asia/Damascus')),
    (ud, d6, 'morning', 'm2', 1, 2,
     ((d6 + time '08:59') at time zone 'Asia/Damascus'),
     ((d6 + time '09:00') at time zone 'Asia/Damascus')),
    (ud, d6, 'evening', 'e1', 1, 2,
     ((d6 + time '17:59') at time zone 'Asia/Damascus'),
     ((d6 + time '18:00') at time zone 'Asia/Damascus')),
    (ud, d6, 'evening', 'e2', 1, 2,
     ((d6 + time '17:59') at time zone 'Asia/Damascus'),
     ((d6 + time '18:00') at time zone 'Asia/Damascus')),
    (ud, d6, 'after_prayer', 'p1', 1, 1,
     ((d6 + time '20:59') at time zone 'Asia/Damascus'),
     ((d6 + time '21:00') at time zone 'Asia/Damascus'));
  update public.group_members set personal_streak = 12
    where group_id = g and user_id = ud;
  perform public.recompute_user_day(ud, d6);
  select points, pages, wird_points, extra_points, adhkar_points, streak_points
    into x, y, z, w, v1, v2
  from public.global_points_days where user_id = ud and day = d6;
  insert into t_check (name, ok, detail)
  values ('2.6 wird/adhkar caps stay; mazayada points and pages are uncapped',
    x = 129 and y = 80 and z = 40 and w = 60 and v1 = 25 and v2 = 4,
    format('points=%s pages=%s wird=%s extra=%s adhkar=%s streak=%s',
      x, y, z, w, v1, v2));

  -- ===== 3. Page and adhkar RPC anti-cheat ==============================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';

  -- A page-display call is a harmless no-op now: pages are credited by
  -- finishing the wird or a bid, never by a display timer.
  select public.record_page_display(
    10, now() - interval '1 second', now()
  ) into b1;
  execute 'reset role';
  select count(*)::int into x from public.page_reads
    where user_id = ue and page = 10;
  insert into t_check (name, ok, detail)
  values ('3.1 legacy page-display RPC no longer enforces 30 seconds or scores',
    b1 is false and x = 0, format('returned=%s page_reads=%s', b1, x));

  execute 'set local role authenticated';
  begin
    perform public.record_adhkar_item(
      'waking', 'fast-item', 33, 3,
      (d1 + time '07:00') at time zone 'Asia/Damascus',
      (d1 + time '07:00:01') at time zone 'Asia/Damascus'
    );
    raised := null;
  exception when others then raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.3 inhumanly fast adhkar taps are refused',
    raised = 'too_fast', coalesce(raised, 'allowed'));

  execute 'set local role authenticated';
  select public.record_adhkar_item(
    'waking', 'w1', 1, 3,
    (d1 + time '07:00') at time zone 'Asia/Damascus',
    (d1 + time '07:00:01') at time zone 'Asia/Damascus'
  ) into b1;
  select public.record_adhkar_item(
    'waking', 'w1', 1, 3,
    (d1 + time '07:00') at time zone 'Asia/Damascus',
    (d1 + time '07:00:01') at time zone 'Asia/Damascus'
  ) into b2;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.4 a completed dhikr is idempotent',
    b1 and not b2, format('first=%s second=%s', b1, b2));

  -- ===== 4. Invitations confirm after the first completed wird =========
  select referral_code into inviter_code from public.profiles where id = ue;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uf)::text, true);
  execute 'set local role authenticated';
  perform public.enter_referral_code(inviter_code);
  execute 'reset role';

  insert into public.daily_assignments (
    id, group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, status
  )
  values (
    gen_random_uuid(), g, uf, today - 28, 1, 20, 1, 20, 'pending'
  );
  select status into st from public.referrals where invitee_id = uf;
  insert into t_check (name, ok, detail)
  values ('4.0 the invitation is pending before the first wird',
    st = 'pending', coalesce(st, 'null'));

  insert into public.completions (
    assignment_id, user_id, idempotency_key, completed_at_server
  )
  select a.id, uf, 'rv-ref-first-day', now()
  from public.daily_assignments a
  where a.user_id = uf and a.assignment_date = today - 28;
  select status into st from public.referrals where invitee_id = uf;
  insert into t_check (name, ok, detail)
  values ('4.1 an invitation confirms on the invitee''s first completed wird',
    st = 'confirmed', coalesce(st, 'null'));

  select invitations into x from public.global_totals where user_id = ue;
  insert into t_check (name, ok, detail)
  values ('4.2 the inviter''s invitation counter follows',
    x = 1, 'invitations=' || coalesce(x::text, 'null'));

  -- ===== 5. Seasons, bonuses, badges and ranking ========================
  -- A past week: ua reads 7/7, ub reads 2 days, uc 1 day.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, status, completed_at
  )
  select g, ua, (week_start_date + off)::date, 1, 20, 1, 20, 'completed',
    ((week_start_date + off)::date + time '10:00') at time zone 'Asia/Damascus'
  from generate_series(0, 6) off;

  insert into public.global_points_days (user_id, day, points, pages)
  select ua, (week_start_date + off)::date, 20, 10
  from generate_series(0, 6) off;
  insert into public.global_points_days (user_id, day, points, pages)
  values
    (ub, week_start_date, 15, 10),
    (ub, week_start_date + 1, 15, 10),
    (uc, week_start_date, 5, 5);

  perform public.close_season('week', week_end_date);
  select count(*)::int into x from public.weekly_bonuses
    where user_id = ua and week_start_date = week_start_date and points = 15;
  select count(*)::int into y from public.badge_awards
    where user_id = ua and badge_id = 'perfect_week' and count = 1;
  select count(*)::int into z from public.badge_awards
    where user_id = ua and badge_id = 'champion_week' and count = 1;
  select count(*)::int into w from public.badge_awards
    where user_id = ub and badge_id = 'top_three' and count = 1;
  insert into t_check (name, ok, detail)
  values ('5.1 week close awards full-week bonus, perfect week, champion',
    x = 1 and y = 1 and z = 1 and w = 1,
    format('bonus=%s perfect=%s champion=%s top3=%s', x, y, z, w));

  -- Closing twice must not double-count.
  perform public.close_season('week', week_end_date);
  select count(*)::int into x from public.badge_awards
    where user_id = ua and badge_id = 'champion_week';
  insert into t_check (name, ok, detail)
  values ('5.2 closing the same season twice is idempotent',
    x = 1 and (select count from public.badge_awards
      where user_id = ua and badge_id = 'champion_week') = 1,
    'awards=' || x);

  -- Monthly bounds and close.
  select * into fr from public.season_bounds('monthly', date '2026-12-25');
  insert into t_check (name, ok, detail)
  values ('5.3 month season is calendar month',
    fr.start_day = date '2026-12-01' and fr.end_day = date '2026-12-31',
    format('%s..%s', fr.start_day, fr.end_day));

  -- Ranking board: movement, ties and my position.
  insert into public.ranking_places (
    day, classification, period, user_id, place
  )
  values
    (week_start_date, 'points', 'weekly', ua, 3),
    (week_start_date, 'points', 'weekly', ub, 1),
    (week_end_date - 1, 'points', 'weekly', ua, 1),
    (week_end_date - 1, 'points', 'weekly', ub, 2);
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.get_ranking_board(
    'points', 'weekly', 100, 0, week_end_date
  ) where user_id = ua;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.4 the board ranks real points and computes movement',
    fr.place = 1 and fr.value > 0 and fr.movement = 2,
    format('place=%s value=%s move=%s', fr.place, fr.value, fr.movement));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.my_ranking_position(
    'points', 'weekly', week_end_date
  );
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.5 my position is the server''s own line',
    fr.place >= 1 and fr.participants >= 2 and fr.value > 0,
    format('place=%s participants=%s value=%s',
      fr.place, fr.participants, fr.value));

  select * into fr from public.ranking_season_clock('weekly', week_end_date);
  insert into t_check (name, ok, detail)
  values ('5.6 last day clock has a season close and days_left 0',
    fr.days_left = 0 and fr.season_end = week_end_date
      and fr.season_end_at is not null,
    format('days_left=%s end=%s', fr.days_left, fr.season_end));

  -- ===== 6. One-time badges, leader transfer, celebrations =============
  update public.global_totals
    set points = 0, pages = 0, active_days = 0, khatmahs = 0,
        best_streak = 0, invitations = 0
    where user_id in (ua, ub, uc, ud, ue, uf);
  update public.global_totals
    set points = 1000, pages = 1000, active_days = 30,
        best_streak = 100, invitations = 10
    where user_id = ue;
  insert into public.global_points_days (
    user_id, day, points, pages, extra_pages, adhkar_points
  )
  values (ue, today - 50, 1, 1000, 100, 1);
  insert into public.global_points_days (
    user_id, day, points, pages, adhkar_points
  )
  select ue, today - 100 - off, 1, 0, 1 from generate_series(0, 28) off;
  perform public.evaluate_user_badges(ue);
  select count(*)::int into x from public.badge_awards
    where user_id = ue and badge_id in (
      'thousand_pages', 'bidder', 'dhakir', 'inviter',
      'streak_30', 'streak_60', 'streak_90', 'streak_100'
    );
  insert into t_check (name, ok, detail)
  values ('6.1 threshold badges are awarded once from real facts',
    x = 8, 'awarded=' || x);

  perform public.evaluate_user_badges(ue);
  select count(*)::int into y from public.badge_celebrations
    where user_id = ue and badge_id = 'thousand_pages';
  insert into t_check (name, ok, detail)
  values ('6.2 re-evaluating never duplicates a one-time celebration',
    y = 1, 'celebrations=' || y);

  -- Leader badge transfers from A to B and does not stay with A.
  update public.global_totals set points = 500, pages = 100, active_days = 5
    where user_id = ua;
  update public.global_totals set points = 400, pages = 100, active_days = 5
    where user_id = ub;
  perform public.evaluate_leader_badge();
  select count(*)::int into x from public.badge_leaders
    where badge_id = 'khatwa_leader' and user_id = ua;
  select count(*)::int into y from public.badge_leaders
    where badge_id = 'khatwa_leader' and user_id = ub;
  update public.global_totals set points = 600 where user_id = ub;
  perform public.evaluate_leader_badge();
  select count(*)::int into z from public.badge_leaders
    where badge_id = 'khatwa_leader' and user_id = ua;
  select count(*)::int into w from public.badge_leaders
    where badge_id = 'khatwa_leader' and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('6.3 the all-time leader badge transfers and never stays behind',
    x = 1 and y = 0 and z = 0 and w = 1,
    format('before=%s/%s after=%s/%s', x, y, z, w));

  -- Profile V2: general board shows real streak/join date/rank, no role,
  -- week strip, earned badges; leader badge is current-only.
  select public.member_profile_summary(null, ua) into j;
  insert into t_check (name, ok, detail)
  values ('6.4 general profile has real streak and join date, no role',
    (j ->> 'personal_streak') is not null
      and (j ->> 'joined_at') is not null
      and (j ->> 'role') is null
      and jsonb_array_length(j -> 'week') = 7,
    format('streak=%s joined=%s role=%s week=%s',
      j ->> 'personal_streak', j ->> 'joined_at', j ->> 'role',
      jsonb_array_length(j -> 'week')));
  select public.member_profile_summary(null, ua) into j;
  insert into t_check (name, ok, detail)
  values ('6.5 a former leader no longer shows the leader badge in profile',
    not exists (
      select 1 from jsonb_array_elements(j -> 'badges') b
      where b ->> 'badge_id' = 'khatwa_leader'
    ),
    'badges=' || coalesce(j ->> 'badges', 'null'));

  -- Celebration queue: oldest pending, mark shown once.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';
  select id into first_celebration from public.my_badge_celebrations()
    order by id limit 1;
  select count(*)::int into pending_count from public.my_badge_celebrations();
  perform public.mark_badge_celebration_shown(first_celebration);
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';
  select count(*)::int into v1 from public.my_badge_celebrations();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('6.6 dismissing a celebration marks it shown server-side',
    pending_count > 0 and v1 = pending_count - 1,
    format('before=%s after=%s', pending_count, v1));

  -- Stats: all 16 badges with locked state and progress.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';
  select count(*)::int into v1 from public.my_badge_stats();
  select progress, target into v2, v3 from public.my_badge_stats()
    where badge_id = 'streak_100';
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('6.7 statistics lists all 16 badges with progress',
    v1 = 16 and v3 = 100 and v2 = 100,
    format('count=%s progress=%s/%s', v1, v2, v3));

  -- General profile must not expose a role «—»; group profile keeps role.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  select public.member_profile_summary(g, ub) into j;
  insert into t_check (name, ok, detail)
  values ('6.8 group profile keeps the real role and no null streak',
    (j ->> 'role') is not null and (j ->> 'personal_streak') is not null,
    format('role=%s streak=%s', j ->> 'role', j ->> 'personal_streak'));

  -- Today's points source breakdown: only the current Damascus day, from the
  -- authoritative global_points_days row, and the five rows sum to the total.
  insert into public.global_points_days (
    user_id, day, points, pages, wird_points, extra_points, adhkar_points,
    streak_points, reward_points, referral_points
  )
  values (ua, today, 75, 7, 20, 5, 15, 5, 10, 20)
  on conflict (user_id, day) do update
    set points = excluded.points,
        pages = excluded.pages,
        wird_points = excluded.wird_points,
        extra_points = excluded.extra_points,
        adhkar_points = excluded.adhkar_points,
        streak_points = excluded.streak_points,
        reward_points = excluded.reward_points,
        referral_points = excluded.referral_points;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.my_points_sources_today();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('6.9 today''s points sources come from today''s ledger and sum to the total',
    fr.wird = 20 and fr.extra = 5 and fr.adhkar = 15 and fr.streak = 5
      and fr.rewards = 30 and fr.total = 75
      and fr.total = fr.wird + fr.extra + fr.adhkar + fr.streak + fr.rewards,
    format('wird=%s extra=%s adhkar=%s streak=%s rewards=%s total=%s',
      fr.wird, fr.extra, fr.adhkar, fr.streak, fr.rewards, fr.total));

  -- A member with no row today gets a clean row of zeroes, not an error.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', gen_random_uuid())::text, true);
  execute 'set local role authenticated';
  select * into fr from public.my_points_sources_today();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('6.10 a day with no points returns five zeroes and zero total',
    fr.wird = 0 and fr.extra = 0 and fr.adhkar = 0 and fr.streak = 0
      and fr.rewards = 0 and fr.total = 0,
    format('total=%s', fr.total));

  -- Cleanup.
  delete from public.notifications_log
    where user_id in (ua, ub, uc, ud, ue, uf) or group_id = g;
  delete from public.groups where admin_id in (ua, ub, uc, ud, ue, uf);
  delete from auth.users
    where id in (ua, ub, uc, ud, ue, uf);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
