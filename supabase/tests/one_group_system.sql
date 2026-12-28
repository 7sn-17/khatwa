-- One-group system verification.
--
-- Proves: personal progress survives leaving/joining/deleting; one active
-- group per user; ahead-of-group refusal with the bidder exception; full
-- backlog + live start movement + trust completion; admin transfer/sole
-- deletion; new khatmah cycle credits new reading; migration is idempotent.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();  -- member who moves
  ub uuid := gen_random_uuid();  -- owner of target groups
  uc uuid := gen_random_uuid();  -- another member
  g1 uuid; g2 uuid; g3 uuid; g4 uuid;
  created public.groups;
  today date := (now() at time zone 'Asia/Damascus')::date;
  a_id uuid;
  bid_id uuid;
  ptr int; st int; x int; y int; z int; ptr2 int; is_xfer boolean;
  pages_before int; points_before int; streak_before int;
  jr jsonb; raised text; report jsonb;
  s int; e int; ds int; de int;
  cycle1 uuid; cycle2 uuid;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'og-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'og-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'og-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جهاد"}', now(), now());

  -- ===== fixtures: ua owns g1 (5/day), ub owns g2 (20 pages reached) =====
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-أ', 5, 'public');
  g1 := created.id;
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-ب', 5, 'public');
  g2 := created.id;
  execute 'reset role';
  update public.groups set current_group_page = 20 where id = g2;
  update public.group_members set personal_page_pointer = 20
    where group_id = g2 and user_id = ub;
  update public.user_progress set page_pointer = 20 where user_id = ub;

  -- ua completes pages 1-5 in g1: pointer 5, streak 1, pages 5, points.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select id into a_id from public.daily_assignments
    where group_id = g1 and user_id = ua and assignment_date = today;
  perform public.complete_wird(a_id, 'og-g1-0001');
  execute 'reset role';

  select up.page_pointer, up.personal_streak
    into ptr, st
  from public.user_progress up where up.user_id = ua;
  select pages, points into pages_before, points_before
  from public.global_points_days where user_id = ua and day = today;
  streak_before := st;
  insert into t_check (name, ok, detail)
  values ('1.1 fixture: ua has 5 pages, a streak and points',
    ptr = 5 and st = 1 and pages_before = 5 and points_before > 0,
    format('ptr=%s streak=%s pages=%s points=%s',
      ptr, st, pages_before, points_before));

  -- ===== 1. joining a group ahead keeps personal progress ================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.join_public_group(g2);
  execute 'reset role';

  select count(*) into x from public.group_members m
    where m.user_id = ua and not m.is_banned;
  select up.page_pointer, up.personal_streak into ptr, st
    from public.user_progress up where up.user_id = ua;
  select pages, points into y, z from public.global_points_days
    where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('1.2 joining g2 leaves g1 and keeps pointer/streak/pages/points',
    x = 1 and ptr = 5 and st = streak_before
      and y = pages_before and z = points_before,
    format('memberships=%s ptr=%s streak=%s pages=%s points=%s',
      x, ptr, st, y, z));

  select start_page, end_page, due_start_page, due_end_page
    into s, e, ds, de
  from public.daily_assignments
  where group_id = g2 and user_id = ua and assignment_date = today;
  insert into t_check (name, ok, detail)
  values ('1.3 the backlog is the full range from the pointer to group end',
    s = 6 and e = 25 and ds = 21 and de = 25,
    format('%s-%s due %s-%s', s, e, ds, de));

  -- g1 was sole-member: deleted, but ua's history and progress stay.
  insert into t_check (name, ok, detail)
  values ('1.4 sole member leaving deletes the group, not the progress',
    not exists (select 1 from public.groups where id = g1)
      and exists (select 1 from public.user_progress where user_id = ua),
    'g1 deleted=' || not exists (select 1 from public.groups where id = g1));

  -- ===== 2. live backlog start moves with in-app reading ==================
  select id into a_id from public.daily_assignments
    where group_id = g2 and user_id = ua and assignment_date = today;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.record_reading_page(a_id, 6);
  perform public.record_reading_page(a_id, 7);
  execute 'reset role';
  select personal_page_pointer into ptr from public.group_members
    where group_id = g2 and user_id = ua;
  select start_page, current_page into s, ptr2
  from public.daily_assignments where id = a_id;
  insert into t_check (name, ok, detail)
  values ('2.1 reading pages 6-7 moves pointer and current page live',
    ptr = 7 and s = 7 and ptr2 = 7,
    format('ptr=%s start=%s current=%s', ptr, s, ptr2));

  -- ===== 3. trust rule: finishing credits the whole backlog ==============
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_id, 'og-g2-0001');
  execute 'reset role';
  select personal_page_pointer into ptr from public.group_members
    where group_id = g2 and user_id = ua;
  select pages, wird_points into x, y from public.global_points_days
    where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('3.1 finishing credits all 20 backlog pages, only 5 due pages score',
    ptr = 25 and x = 25 and y = 10,
    format('ptr=%s pages=%s wird_points=%s', ptr, x, y));

  -- ===== 4. ahead-of-group refusal is server-side =========================
  -- ua is at 25. A fresh target g3 sits at 10.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-ج', 5, 'public');
  g3 := created.id;
  execute 'reset role';
  update public.groups set current_group_page = 10 where id = g3;
  update public.group_members set personal_page_pointer = 10
    where group_id = g3 and user_id = ub;
  update public.user_progress set page_pointer = 10 where user_id = ub;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.join_public_group(g3);
    raised := null;
  exception when others then raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('4.1 ahead of every member is refused with both page numbers',
    coalesce(raised, '') = 'ahead_of_group:25:10',
    coalesce(raised, '-'));

  -- Refusal changed nothing: still in g2.
  insert into t_check (name, ok, detail)
  values ('4.2 a refused join leaves the current group untouched',
    exists (select 1 from public.group_members
             where group_id = g2 and user_id = ua and not is_banned)
      and not exists (select 1 from public.group_members
                       where group_id = g3 and user_id = ua),
    'still in g2');

  -- ===== 5. bidder exception allows joining, with no new points for old pages
  -- ub bids in g3 to page 25 (beyond ua's 25).
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select id into a_id from public.daily_assignments
    where group_id = g3 and user_id = ub and assignment_date = today;
  execute 'reset role';
  update public.daily_assignments
    set start_page = 11, end_page = 15,
        due_start_page = 11, due_end_page = 15
    where id = a_id;
  update public.group_members set personal_page_pointer = 10
    where group_id = g3 and user_id = ub;
  update public.user_progress set page_pointer = 10 where user_id = ub;
  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status, started_at, completed_at
  )
  values (a_id, ub, g3, today, 15, 11, 25, 'active', now(), null)
  returning id into bid_id;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.join_public_group(g3);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.1 a bidder reaching the user page allows the join',
    exists (select 1 from public.group_members
             where group_id = g3 and user_id = ua and not is_banned),
    'joined g3');

  -- ua is ahead (25 > group 10): own next pages 26-30, not old pages 1-25.
  select start_page, end_page into s, e
  from public.daily_assignments
  where group_id = g3 and user_id = ua and assignment_date = today;
  insert into t_check (name, ok, detail)
  values ('5.2 advanced pages are bidding ahead: 26-30',
    s = 26 and e = 30, format('%s-%s', s, e));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select extra_pages, counted_pages, is_transfer into x, y, is_xfer
  from public.group_bids(g3) where bidder_id = ua;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.2b already-read pages show as completed bidding (15)',
    x = 15 and y = 15 and is_xfer,
    format('extra=%s counted=%s transfer=%s', x, y, is_xfer));

  -- Pages 1-25 were credited in ua's current cycle already: a new day must
  -- not re-credit them.
  delete from public.page_reads where user_id = ua;
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at
  )
  select ua, today - 1, p, null::uuid, now(), now()
  from generate_series(1, 25) p
  on conflict do nothing;
  update public.page_reads set cycle_id = (
    select cycle_id from public.user_progress where user_id = ua
  ) where user_id = ua;
  delete from public.global_points_days where user_id = ua;

  select id into a_id from public.daily_assignments
    where group_id = g3 and user_id = ua and assignment_date = today;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_id, 'og-g3-0001');
  execute 'reset role';
  select count(*) into x from public.page_reads
    where user_id = ua and day = today and page between 26 and 30;
  select count(*) into y from public.page_reads
    where user_id = ua and day = today and page <= 25;
  select pages, extra_pages into z, ptr2 from public.global_points_days
    where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('5.3 only genuinely new pages 26-30 are credited',
    x = 5 and y = 0 and z = 5 and ptr2 = 0,
    format('new=%s old=%s pages_today=%s extra=%s', x, y, z, ptr2));

  -- ===== 6. admin transfer notifies the oldest remaining member ==========
  -- ub owns g3 with ua (and uc joined later). ub leaves; ua (oldest) takes it.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.join_public_group(g3);
  execute 'reset role';
  update public.group_members set joined_at = now() - interval '2 days'
    where group_id = g3 and user_id = ua;
  update public.group_members set joined_at = now() - interval '1 day'
    where group_id = g3 and user_id = uc;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.leave_group(g3);
  execute 'reset role';
  select count(*) into x from public.notifications_log
    where user_id = ua and group_id = g3 and type = 'admin_transferred';
  insert into t_check (name, ok, detail)
  values ('6.1 admin passes to the oldest member, who is notified',
    (select admin_id from public.groups where id = g3) = ua
      and exists (select 1 from public.group_members
                   where group_id = g3 and user_id = ua and role = 'owner')
      and x = 1,
    format('admin_is_ua=%s notices=%s',
      (select admin_id from public.groups where id = g3) = ua, x));

  -- ===== 7. new khatmah cycle credits genuinely new reading ===============
  -- ua finishes the round: pointer 604, group 604; restart, read 1-5 next day.
  update public.group_members set personal_page_pointer = 604
    where group_id = g3 and user_id = ua;
  update public.user_progress set page_pointer = 604 where user_id = ua;
  update public.groups set current_group_page = 604 where id = g3;
  update public.daily_assignments set assignment_date = today - 1,
         start_page = 1, end_page = 604, status = 'completed'
    where group_id = g3 and user_id = ua;
  select cycle_id into cycle1 from public.user_progress where user_id = ua;
  insert into public.global_points_days (user_id, day, pages, points)
  values (ua, today - 1, 604, 0)
  on conflict (user_id, day) do update set pages = 604;
  select pages into pages_before from public.global_points_days
    where user_id = ua and day = today - 1;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.restart_khatmah(g3);
  execute 'reset role';
  select cycle_id into cycle2 from public.user_progress where user_id = ua;
  insert into t_check (name, ok, detail)
  values ('7.1 restart resets the pointer and starts a fresh reading cycle',
    created.current_group_page = 0 and created.khatmah_number = 2
      and (select personal_page_pointer from public.group_members
            where group_id = g3 and user_id = ua) = 0
      and cycle2 <> cycle1,
    format('page=%s round=%s new_cycle=%s',
      created.current_group_page, created.khatmah_number, cycle2 <> cycle1));

  select id into a_id from public.daily_assignments
    where group_id = g3 and user_id = ua and assignment_date = today;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_id, 'og-new-cycle-0001');
  execute 'reset role';
  select pages into z from public.global_points_days
    where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('7.2 new cycle pages 1-5 add on top of the previous total (609)',
    z = 5 and (select count(*) from public.page_reads
                where user_id = ua and cycle_id = cycle2
                  and page between 1 and 5) = 5
      and (select sum(pages) from public.global_points_days
            where user_id = ua) = 609,
    format('new_day_pages=%s total=%s', z,
      (select sum(pages) from public.global_points_days where user_id = ua)));

  -- ===== 8. migration report is idempotent ================================
  report := public.migrate_to_one_group();
  insert into t_check (name, ok, detail)
  values ('8.1 re-running the migration changes nothing',
    (report ->> 'users_migrated')::int = 0
      and (report ->> 'memberships_removed')::int = 0
      and (report ->> 'groups_deleted')::int = 0,
    report::text);

  -- ===== Cleanup ========================================================
  delete from public.notifications_log
    where user_id in (ua, ub, uc) or group_id in (g2, g3, g4);
  delete from public.page_credits where user_id in (ua, ub, uc);
  delete from public.page_reads where user_id in (ua, ub, uc);
  delete from public.global_points_days where user_id in (ua, ub, uc);
  delete from public.points_ledger where user_id in (ua, ub, uc);
  delete from public.khatmah_bonuses where user_id in (ua, ub, uc);
  delete from public.bids where user_id in (ua, ub, uc);
  delete from public.completions where user_id in (ua, ub, uc);
  delete from public.daily_assignments where user_id in (ua, ub, uc);
  delete from public.groups where id in (g2, g3, g4);
  delete from public.user_progress where user_id in (ua, ub, uc);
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
