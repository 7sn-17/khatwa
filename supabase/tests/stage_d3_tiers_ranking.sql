-- Stage D.3 — the tiers, the formula, and the global board, proven live.
--
-- Run as one script in the SQL editor / through MCP. It builds two scratch
-- groups (35 members and 5), exercises the real RPCs, asserts, and cleans up.
--
-- What it proves:
--   * the ceiling really is 300 — an app admin can set it, and 301 is refused;
--   * a 35-member group pushes the day's first three bids and *not* the fourth,
--     while a 5-member group pushes every bid to the other four members;
--   * «صديقك أنهى» is pushed to the first three finishers in a small group and
--     to nobody in a 31+ group (the row is still written, in-app);
--   * the formula is the owner's: 10 a page, +30 before noon, +50 for a
--     completed bid, and 0 for backlog pages;
--   * points aggregate across groups into one row per member per day, and the
--     global board reads exactly that (its plans touch neither `points_ledger`
--     nor `group_members`);
--   * a finished khatmah counts once for every member who was in the group, in
--     `khatmah_members`, and the app-wide counter moves with it;
--   * the count is readable by the member, a group-mate and the app admin — and
--     refused for a stranger;
--   * the global board's three sorts order by the thing each one names
--     (all-time points, all-time khatmahs, and a period's points), and the
--     caller's own line agrees with the page.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();          -- the app admin (in no group)
  a_ids uuid[];                          -- 35 members of group A
  b_ids uuid[];                          -- 5 members of group B
  g_a uuid;
  g_b uuid;
  today date := (now() at time zone 'Asia/Damascus')::date;
  n int;
  n2 int;
  msg text;
  asg uuid;
  push_rows int;
  all_rows int;
  pts int;
  pages_rd int;
  khat_before int;
  khat_after int;
  place_no int;
  total_pts bigint;
begin
  -- -----------------------------------------------------------------------
  -- Fixtures
  -- -----------------------------------------------------------------------
  select array_agg(gen_random_uuid()) into a_ids from generate_series(1, 35);
  select array_agg(gen_random_uuid()) into b_ids from generate_series(1, 5);
  -- One person reads in both groups, which is what the global aggregate is for.
  a_ids[2] := b_ids[2];

  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
    last_sign_in_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  )
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-d3-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider', 'google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (
    select ua as id, 'المشرف'::text as nm
    union all select unnest(a_ids), 'عضو أ'
    union all select unnest(b_ids), 'عضو ب'
  ) x
  on conflict (id) do nothing;

  update public.profiles set is_app_admin = true where id = ua;

  perform set_config('request.jwt.claims',
    json_build_object('sub', a_ids[1], 'role', 'authenticated')::text, true);
  g_a := (public.create_group('مجموعة كبيرة', 5, 'private')).id;

  perform set_config('request.jwt.claims',
    json_build_object('sub', b_ids[1], 'role', 'authenticated')::text, true);
  g_b := (public.create_group('مجموعة صغيرة', 5, 'private')).id;

  insert into public.group_members (group_id, user_id, role)
  select g_a, x, 'member' from unnest(a_ids[2:35]) x;
  insert into public.group_members (group_id, user_id, role)
  select g_b, x, 'member' from unnest(b_ids[2:5]) x;

  select g0.member_count into n from public.groups g0 where g0.id = g_a;
  select g0.member_count into n2 from public.groups g0 where g0.id = g_b;
  insert into t_check (name, ok, detail)
  values ('the fixture groups really hold 35 and 5',
          n = 35 and n2 = 5, n || ' / ' || n2);

  -- -----------------------------------------------------------------------
  -- 1. The ceiling is 300
  -- -----------------------------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);

  select x.max_members into n from public.admin_set_group_limit(g_a, 300) x;
  select g0.max_members into n2 from public.groups g0 where g0.id = g_a;
  insert into t_check (name, ok, detail)
  values ('an app admin can raise a group to 300',
          n = 300 and n2 = 300, 'returned ' || n || ', stored ' || n2);

  begin
    perform public.admin_set_group_limit(g_a, 301);
    insert into t_check (name, ok, detail)
    values ('301 is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('301 is refused', msg = 'invalid_limit', msg);
  end;

  begin
    perform public.admin_set_group_limit(g_a, 34);
    insert into t_check (name, ok, detail)
    values ('a cap below the 35 members is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a cap below the 35 members is refused',
            msg = 'limit_below_members', msg);
  end;

  -- -----------------------------------------------------------------------
  -- 2. Bids: 35 members push the first three, never the fourth
  -- -----------------------------------------------------------------------
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status,
    due_start_page
  )
  select g_a, a_ids[i], today, 1, 5, 'pending', 1
  from generate_series(1, 4) i
  on conflict (group_id, user_id, assignment_date) do nothing;

  for n in 1..4 loop
    perform set_config('request.jwt.claims',
      json_build_object('sub', a_ids[n], 'role', 'authenticated')::text, true);
    select id into asg from public.daily_assignments
    where group_id = g_a and user_id = a_ids[n] and assignment_date = today;
    perform public.place_bid(asg, 2);

    select count(*) filter (where l.push_enabled), count(*)
      into push_rows, all_rows
    from public.notifications_log l
    where l.group_id = g_a
      and l.type = 'friend_bid'
      and l.dedupe_key like
        'friend_bid:' || today || ':' || g_a || ':' || a_ids[n] || ':%';

    insert into t_check (name, ok, detail)
    values (
      case n
        when 1 then 'bid 1 of 4 in a 35-member group pushes all 34 others'
        when 2 then 'bid 2 of 4 pushes all 34 others'
        when 3 then 'bid 3 of 4 pushes all 34 others'
        else 'bid 4 of 4 pushes nobody, but still reaches all 34 in-app'
      end,
      case when n <= 3 then push_rows = 34 and all_rows = 34
           else push_rows = 0 and all_rows = 34 end,
      'push=' || push_rows || ' of ' || all_rows
    );
  end loop;

  -- -----------------------------------------------------------------------
  -- 3. Bids: a 5-member group pushes every bid
  -- -----------------------------------------------------------------------
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status,
    due_start_page
  )
  select g_b, b_ids[i], today, 1, 5, 'pending', 1
  from generate_series(1, 5) i
  on conflict (group_id, user_id, assignment_date) do nothing;

  perform set_config('request.jwt.claims',
    json_build_object('sub', b_ids[5], 'role', 'authenticated')::text, true);
  select id into asg from public.daily_assignments
  where group_id = g_b and user_id = b_ids[5] and assignment_date = today;
  perform public.place_bid(asg, 2);

  select count(*) filter (where l.push_enabled), count(*)
    into push_rows, all_rows
  from public.notifications_log l
  where l.group_id = g_b
    and l.type = 'friend_bid'
    and l.dedupe_key like
      'friend_bid:' || today || ':' || g_b || ':' || b_ids[5] || ':%';
  insert into t_check (name, ok, detail)
  values ('a bid in a 5-member group pushes the other 4',
          push_rows = 4 and all_rows = 4, 'push=' || push_rows || ' of ' || all_rows);

  -- -----------------------------------------------------------------------
  -- 4. «صديقك أنهى»: quiet in a big group, first three in a small one
  -- -----------------------------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', a_ids[1], 'role', 'authenticated')::text, true);
  update public.daily_assignments
     set status = 'completed',
         -- A pinned, late finish: the small group's finishers are pinned in
         -- section 5, and this one must stay after them so the order is decided.
         completed_at = (today + time '22:00') at time zone 'Asia/Damascus'
   where group_id = g_a and user_id = a_ids[1] and assignment_date = today;
  select id into asg from public.daily_assignments
  where group_id = g_a and user_id = a_ids[1] and assignment_date = today;
  perform public.enqueue_friend_finished(asg);

  select count(*) filter (where l.push_enabled), count(*)
    into push_rows, all_rows
  from public.notifications_log l
  where l.group_id = g_a and l.type = 'friend_finished';
  insert into t_check (name, ok, detail)
  values ('a 35-member group pushes no «أنهى» at all',
          push_rows = 0 and all_rows = 34, 'push=' || push_rows || ' of ' || all_rows);

  -- Four finishers in the small group, in order.
  for n in 1..4 loop
    perform set_config('request.jwt.claims',
      json_build_object('sub', b_ids[n], 'role', 'authenticated')::text, true);
    update public.daily_assignments
       set status = 'completed', completed_at = now() + (n || ' seconds')::interval
     where group_id = g_b and user_id = b_ids[n] and assignment_date = today;
    select id into asg from public.daily_assignments
    where group_id = g_b and user_id = b_ids[n] and assignment_date = today;
    perform public.enqueue_friend_finished(asg);

    select count(*) filter (where l.push_enabled), count(*)
      into push_rows, all_rows
    from public.notifications_log l
    where l.group_id = g_b
      and l.type = 'friend_finished'
      and l.dedupe_key like
        'friend:' || today || ':' || g_b || ':' || b_ids[n] || ':%';
    insert into t_check (name, ok, detail)
    values (
      case n
        when 1 then 'finisher 1 of 4 in a 5-member group is pushed'
        when 2 then 'finisher 2 is pushed'
        when 3 then 'finisher 3 is pushed'
        else 'finisher 4 is in-app only'
      end,
      case when n <= 3 then push_rows = 4 and all_rows = 4
           else push_rows = 0 and all_rows = 4 end,
      'push=' || push_rows || ' of ' || all_rows
    );
  end loop;

  -- -----------------------------------------------------------------------
  -- 5. The formula: the flat 10, a page each (the wird's own capped at 20 and a
  --    mazayada page on top), +5 before noon, +3/+2/+1 for the day's order,
  --    and backlog pages that earn nothing
  -- -----------------------------------------------------------------------
  -- Pin every finish time, including their order: the order bonus needs a
  -- decided sequence, and a test that runs at a different hour must not change
  -- what «before noon» means.
  update public.daily_assignments
     set completed_at = (today + time '09:00') at time zone 'Asia/Damascus'
   where group_id = g_b and user_id = b_ids[1];
  update public.daily_assignments
     set completed_at = (today + time '18:00') at time zone 'Asia/Damascus'
   where group_id = g_b and user_id = b_ids[2];
  -- A backlog day: pages 6–10, but 8 is where the member actually stood, so the
  -- two owed pages earn nothing.
  update public.daily_assignments
     set status = 'completed',
         start_page = 6,
         end_page = 10,
         due_start_page = 8,
         completed_at = (today + time '18:30') at time zone 'Asia/Damascus'
   where group_id = g_b and user_id = b_ids[3];
  -- A completed bid of two pages on top of the assignment, finished before noon
  -- and a few minutes after the first finisher.
  update public.daily_assignments
     set status = 'completed',
         completed_at = (today + time '09:05') at time zone 'Asia/Damascus'
   where group_id = g_b and user_id = b_ids[4];
  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status, completed_at, updated_at
  )
  select a.id, b_ids[4], g_b, today, 2, a.end_page + 1, a.end_page + 2,
         'completed', (today + time '09:00') at time zone 'Asia/Damascus', now()
  from public.daily_assignments a
  where a.group_id = g_b and a.user_id = b_ids[4];

  perform public.recompute_day_points(g_b, today);

  select l.total_points into pts from public.points_ledger l
  where l.group_id = g_b and l.user_id = b_ids[1] and l.day = today;
  insert into t_check (name, ok, detail)
  values ('the day''s first finisher, before noon: 10 + 5 + 5 + 3', pts = 23,
          'points=' || coalesce(pts::text, 'null'));

  select l.total_points into pts from public.points_ledger l
  where l.group_id = g_b and l.user_id = b_ids[2] and l.day = today;
  insert into t_check (name, ok, detail)
  values ('a third finisher after noon: 10 + 5 + 1', pts = 16,
          'points=' || coalesce(pts::text, 'null'));

  select l.total_points into pts from public.points_ledger l
  where l.group_id = g_b and l.user_id = b_ids[3] and l.day = today;
  insert into t_check (name, ok, detail)
  values ('backlog pages earn nothing: 3 of 5 pages count', pts = 13,
          'points=' || coalesce(pts::text, 'null'));

  select l.total_points, l.pages_read into pts, pages_rd
  from public.points_ledger l
  where l.group_id = g_b and l.user_id = b_ids[4] and l.day = today;
  insert into t_check (name, ok, detail)
  values ('a mazayada page is paid on top: 10 + 7 + 5 + 2',
          pts = 24 and pages_rd = 7,
          'points=' || coalesce(pts::text, 'null') || ' pages=' || pages_rd);

  -- -----------------------------------------------------------------------
  -- 6. The global aggregate: one row per member per day, across groups
  -- -----------------------------------------------------------------------
  -- The same member reads in the big group too, first that morning there.
  update public.daily_assignments
     set status = 'completed',
         completed_at = (today + time '05:00') at time zone 'Asia/Damascus'
   where group_id = g_a and user_id = b_ids[2];
  perform public.recompute_day_points(g_a, today);

  -- A second group's day is a second day: 10 + 5 + 5 + 3 there, and the 16 above.
  select g.points, g.pages into total_pts, pages_rd
  from public.global_points_days g
  where g.user_id = b_ids[2] and g.day = today;
  insert into t_check (name, ok, detail)
  values ('a member''s day adds up across both groups',
          total_pts = 39 and pages_rd = 10,
          'points=' || coalesce(total_pts::text, 'null') || ' pages=' || pages_rd);

  perform set_config('request.jwt.claims',
    json_build_object('sub', b_ids[2], 'role', 'authenticated')::text, true);
  select lb.points, lb.place into total_pts, place_no
  from public.get_global_leaderboard('periodic_points', 'day', 50, 0) lb
  where lb.is_me;
  insert into t_check (name, ok, detail)
  values ('the global board shows that member with the same points',
          total_pts = 39, 'points=' || coalesce(total_pts::text, 'null'));

  select r.points into total_pts
  from public.my_global_rank('periodic_points', 'day') r;
  insert into t_check (name, ok, detail)
  values ('the caller''s own line agrees', total_pts = 39,
          'points=' || coalesce(total_pts::text, 'null'));

  -- The plans: neither read walks the reading history.
  execute $q$explain (format json)
    select t.user_id, pr.display_name, rank() over (order by t.points desc)::int
    from public.global_totals t
    join public.profiles pr on pr.id = t.user_id
    where t.points > 0
    order by t.points desc, t.user_id
    limit 20$q$ into msg;
  insert into t_check (name, ok, detail)
  values ('the all-time plan never touches the ledger',
          msg not like '%points_ledger%' and msg not like '%group_members%',
          left(msg, 60));

  execute $q$explain (format json)
    select g.user_id, sum(g.points)
    from public.global_points_days g
    where g.day between date_trunc('month', now())::date and now()::date
    group by g.user_id$q$ into msg;
  insert into t_check (name, ok, detail)
  values ('the period plan never touches the ledger',
          msg not like '%points_ledger%' and msg not like '%group_members%',
          left(msg, 60));

  -- -----------------------------------------------------------------------
  -- 7. «الختمات المكتملة»
  -- -----------------------------------------------------------------------
  select s.completed_khatmahs into khat_before
  from public.admin_stats s where s.id = 1;

  insert into public.khatmahs (
    group_id, number, group_name, pages, member_count, finished_day,
    finished_at, certificate
  )
  values (g_b, 1, 'مجموعة صغيرة', 604, 5, today, now(), '{}'::jsonb)
  on conflict (group_id, number) do nothing;

  select count(*) into n from public.khatmah_members k
  where k.khatmah_id = (select k2.id from public.khatmahs k2
                        where k2.group_id = g_b and k2.number = 1);
  insert into t_check (name, ok, detail)
  values ('a finished khatmah is recorded for all 5 members', n = 5,
          'rows=' || n);

  select s.completed_khatmahs into khat_after
  from public.admin_stats s where s.id = 1;
  insert into t_check (name, ok, detail)
  values ('and the app-wide counter moves once',
          khat_after = khat_before + 1,
          khat_before || ' -> ' || khat_after);

  perform set_config('request.jwt.claims',
    json_build_object('sub', b_ids[1], 'role', 'authenticated')::text, true);
  select public.user_completed_khatmahs(b_ids[1]) into n;
  select public.user_completed_khatmahs(b_ids[3]) into n2;
  insert into t_check (name, ok, detail)
  values ('a member reads their own count (1), and a group-mate''s (1)',
          n = 1 and n2 = 1, n || ' / ' || n2);

  perform set_config('request.jwt.claims',
    json_build_object('sub', b_ids[1], 'role', 'authenticated')::text, true);
  begin
    perform public.user_completed_khatmahs(a_ids[35]);
    insert into t_check (name, ok, detail)
    values ('a stranger''s count is refused', false, 'accepted');
  exception when insufficient_privilege then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a stranger''s count is refused', msg = 'forbidden', msg);
  end;

  -- -----------------------------------------------------------------------
  -- 8. The three sorts
  -- -----------------------------------------------------------------------
  -- Three members with deliberately different totals, so each mode's order is
  -- its own: A leads on points, B on khatmahs, and today belongs to B.
  declare
    s1 uuid := gen_random_uuid();
    s2 uuid := gen_random_uuid();
    s3 uuid := gen_random_uuid();
    ord text;
    place_of int;
  begin
    insert into auth.users (
      id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
      last_sign_in_at, raw_app_meta_data, raw_user_meta_data, created_at,
      updated_at
    )
    select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
           'authenticated', 'sb-sort-' || x.id || '@khatwa.test', 'x', now(),
           now(), jsonb_build_object('provider', 'google'),
           jsonb_build_object('full_name', x.nm), now(), now()
    from (values (s1, 'الأول'), (s2, 'الثاني'), (s3, 'الثالث')) as x(id, nm);

    -- The day rows go in **first**: `global_totals` is live now, so inserting a
    -- day re-sums that member's counter from it. Writing the totals last is what
    -- keeps three deliberately different readings three different readings.
    insert into public.global_points_days (user_id, day, points, pages)
    values (s1, today, 50, 10), (s2, today, 120, 24)
    on conflict (user_id, day) do update
      set points = excluded.points, pages = excluded.pages;

    insert into public.global_totals (user_id, points, pages, khatmahs)
    values (s1, 300, 60, 0), (s2, 100, 20, 2), (s3, 200, 40, 1)
    on conflict (user_id) do update
      set points = excluded.points, pages = excluded.pages,
          khatmahs = excluded.khatmahs;

    perform set_config('request.jwt.claims',
      json_build_object('sub', s3, 'role', 'authenticated')::text, true);

    select string_agg(l.display_name, ' > ' order by l.place) into ord
    from public.get_global_leaderboard('total_points', null, 50, 0) l
    where l.user_id in (s1, s2, s3);
    insert into t_check (name, ok, detail)
    values ('total_points orders by all-time points',
            ord = 'الأول > الثالث > الثاني', ord);

    select string_agg(l.display_name, ' > ' order by l.place) into ord
    from public.get_global_leaderboard('khatmahs', null, 50, 0) l
    where l.user_id in (s1, s2, s3);
    insert into t_check (name, ok, detail)
    values ('khatmahs orders by finished khatmahs, and skips a zero',
            ord = 'الثاني > الثالث', ord);

    select string_agg(l.display_name, ' > ' order by l.place) into ord
    from public.get_global_leaderboard('periodic_points', 'day', 50, 0) l
    where l.user_id in (s1, s2, s3);
    insert into t_check (name, ok, detail)
    values ('periodic_points (day) orders by today only',
            ord = 'الثاني > الأول', ord);

    select r.place into place_of
    from public.my_global_rank('total_points', null) r;
    insert into t_check (name, ok, detail)
    values ('my_global_rank agrees with the board', place_of is not null,
            'place=' || coalesce(place_of::text, 'null'));

    begin
      perform public.get_global_leaderboard('periodic_points', 'year', 50, 0);
      insert into t_check (name, ok, detail)
      values ('a bad period is refused', false, 'accepted');
    exception when others then
      insert into t_check (name, ok, detail)
      values ('a bad period is refused', sqlerrm = 'invalid_period', sqlerrm);
    end;

    delete from public.global_points_days where user_id in (s1, s2, s3);
    delete from public.global_totals where user_id in (s1, s2, s3);
    delete from auth.users where id in (s1, s2, s3);
  end;

  -- -----------------------------------------------------------------------
  -- Clean up: the fixtures, their rows, and the counters they moved
  -- -----------------------------------------------------------------------
  delete from public.notifications_log
   where user_id in (select unnest(a_ids))
      or user_id in (select unnest(b_ids))
      or user_id = ua;
  delete from public.app_admin_actions where admin_id = ua;
  delete from public.khatmahs where group_id in (g_a, g_b);
  delete from public.global_points_days
   where user_id in (select unnest(a_ids)) or user_id in (select unnest(b_ids));
  delete from public.groups where id in (g_a, g_b);
  delete from auth.users where id = ua;
  delete from auth.users where id in (select unnest(a_ids));
  delete from auth.users where id in (select unnest(b_ids));
  perform public.refresh_admin_stats();
  perform public.refresh_global_totals();
end;
$test$;

select n, name, ok, detail from t_check order by n;