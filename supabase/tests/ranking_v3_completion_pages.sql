-- Ranking V3 — finishing/marking the wird and completing bids credit their
-- pages immediately (no 30-second display rule), with an explicit audit of
-- the pages/points/streak boards, double-counting, idempotency, frozen days,
-- undo and the retroactive backfill.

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
  today date := (now() at time zone 'Asia/Damascus')::date;
  g1 uuid;
  g2 uuid;
  code1 text;
  code2 text;
  a_ua uuid;
  a_ub1 uuid;
  a_ub2 uuid;
  a_uc uuid;
  b record;
  x integer;
  y integer;
  z integer;
  w integer;
  v1 integer;
  raised text;
  j jsonb;
  fr record;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'r3-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"ألف"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'r3-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"باء"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'r3-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جيم"}', now(), now());

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-الترتيب-٣-أ', 5)).id into g1;
  select (public.create_group('مج-الترتيب-٣-ب', 5)).id into g2;
  execute 'reset role';
  select invite_code into code1 from public.groups where id = g1;
  select invite_code into code2 from public.groups where id = g2;
  update public.groups set join_policy = 'code', type = 'private'
    where id in (g1, g2);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.join_group_by_code(code1);
  perform public.join_group_by_code(code2);
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.join_group_by_code(code1);
  execute 'reset role';

  perform public.distribute_daily_wird();

  select id into a_ua from public.daily_assignments
    where group_id = g1 and user_id = ua and assignment_date = today;
  select id into a_ub1 from public.daily_assignments
    where group_id = g1 and user_id = ub and assignment_date = today;
  select id into a_ub2 from public.daily_assignments
    where group_id = g2 and user_id = ub and assignment_date = today;
  select id into a_uc from public.daily_assignments
    where group_id = g1 and user_id = uc and assignment_date = today;

  -- ===== 1. Finishing the wird credits its pages immediately =============
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_ua, 'r3-ua-wird-0001');
  perform public.complete_wird(a_ua, 'r3-ua-wird-0001');
  execute 'reset role';

  select coalesce(pages, 0), coalesce(points, 0), coalesce(wird_pages, 0),
         coalesce(streak_points, 0)
    into x, y, z, w
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('1.1 a completed 5-page wird credits 5 pages and 21 points at once',
    x = 5 and y = 21 and z = 5 and w = 1,
    format('pages=%s points=%s wird_pages=%s streak=%s', x, y, z, w));

  -- Completing again is idempotent and changes nothing.
  insert into t_check (name, ok, detail)
  values ('1.2 finishing the same wird again does not double count',
    (select count(*) from public.completions where assignment_id = a_ua) = 1
      and (select coalesce(sum(pages), 0) from public.global_points_days
           where user_id = ua and day = today) = 5,
    format('completions=%s pages=%s',
      (select count(*) from public.completions where assignment_id = a_ua),
      (select coalesce(sum(pages), 0) from public.global_points_days
       where user_id = ua and day = today)));

  -- ===== 2. Completing a bid credits its pages immediately ===============
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into b from public.place_bid(a_ua, 4);
  perform public.complete_bid(b.id);
  perform public.complete_bid(b.id);
  execute 'reset role';

  select coalesce(pages, 0), coalesce(points, 0), coalesce(extra_pages, 0),
         coalesce(extra_points, 0)
    into x, y, z, w
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('2.1 a completed 4-page bid credits 4 extra pages immediately',
    x = 9 and y = 25 and z = 4 and w = 4,
    format('pages=%s points=%s extra_pages=%s extra_points=%s',
      x, y, z, w));

  insert into t_check (name, ok, detail)
  values ('2.2 completing the same bid again does not double count',
    (select coalesce(sum(pages), 0) from public.global_points_days
     where user_id = ua and day = today) = 9,
    format('pages=%s',
      (select coalesce(sum(pages), 0) from public.global_points_days
       where user_id = ua and day = today)));

  -- ===== 3. Boards reflect the corrected facts ============================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.get_ranking_board('pages', 'weekly', 100, 0);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.1 the pages board counts the completed wird and bid at once',
    fr.place = 1 and fr.value = 9, format('place=%s value=%s',
      fr.place, fr.value));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.get_ranking_board('pages', 'monthly', 100, 0);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.2 the monthly pages board counts the same 9 pages',
    fr.place = 1 and fr.value = 9, format('place=%s value=%s',
      fr.place, fr.value));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.get_ranking_board('pages', 'all_time', 100, 0);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.3 the all-time pages board counts the same 9 pages',
    fr.place = 1 and fr.value = 9, format('place=%s value=%s',
      fr.place, fr.value));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.get_ranking_board('points', 'weekly', 100, 0);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.4 the points board follows the completed day',
    fr.place = 1 and fr.value = 25, format('place=%s value=%s',
      fr.place, fr.value));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into fr from public.get_ranking_board('streak', 'all_time', 100, 0);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.5 the streak board is live without waiting for midnight',
    fr.place = 1 and fr.value = 1, format('place=%s value=%s',
      fr.place, fr.value));

  -- ===== 4. One page is counted once across groups =======================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_ub1, 'r3-ub-wird-0001');
  perform public.complete_wird(a_ub2, 'r3-ub-wird-0002');
  execute 'reset role';
  select coalesce(pages, 0), coalesce(points, 0), coalesce(wird_pages, 0)
    into x, y, z
  from public.global_points_days where user_id = ub and day = today;
  insert into t_check (name, ok, detail)
  values ('4.1 the same page completed in two groups counts once',
    x = 5 and y = 21 and z = 5,
    format('pages=%s points=%s wird_pages=%s', x, y, z));

  -- ===== 5. Undo takes the credited pages back ============================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_uc, 'r3-uc-wird-0001');
  execute 'reset role';
  select coalesce(pages, 0), coalesce(points, 0) into x, y
  from public.global_points_days where user_id = uc and day = today;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.undo_wird(a_uc);
  execute 'reset role';
  select coalesce(max(pages), 0), coalesce(max(points), 0) into z, w
  from public.global_points_days where user_id = uc and day = today;
  insert into t_check (name, ok, detail)
  values ('5.1 undo removes the completed pages and points from the day',
    x = 5 and y = 21 and z = 0 and w = 0,
    format('before=%s/%s after=%s/%s', x, y, z, w));

  -- ===== 6. Frozen days cannot be completed ==============================
  update public.daily_assignments set status = 'frozen' where id = a_uc;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.complete_wird(a_uc, 'r3-uc-frozen-0001');
    raised := null;
  exception when others then raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('6.1 a frozen day cannot be completed into points',
    raised = 'day_frozen', coalesce(raised, 'allowed'));

  -- ===== 7. Adhkar scoring uses the canonical category total =============
  update public.daily_assignments set status = 'pending' where id = a_uc;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.record_adhkar_item(
    'morning', 'r3-m1', 1, 1, now() - interval '1 second', now()
  );
  execute 'reset role';
  select total_items into x from public.adhkar_item_completions
    where user_id = uc and category = 'morning' and item_id = 'r3-m1';
  insert into t_check (name, ok, detail)
  values ('7.1 a client cannot shrink the morning category total',
    x = 29, format('stored_total=%s', coalesce(x::text, 'null')));

  -- ===== 8. Retroactive backfill restores blocked pages ====================
  delete from public.page_reads where user_id = ua and day = today;
  update public.global_points_days
    set pages = 0, points = 0
    where user_id = ua and day = today;
  select public.backfill_completion_pages(today) into j;
  select coalesce(pages, 0), coalesce(points, 0) into x, y
  from public.global_points_days where user_id = ua and day = today;
  insert into t_check (name, ok, detail)
  values ('8.1 backfill credits past completions blocked by the 30s rule',
    x = 9 and y = 25
      and (j ->> 'users_fixed')::int >= 1
      and (j ->> 'days_fixed')::int >= 1
      and (j ->> 'assignments_backfilled')::int >= 1
      and (j ->> 'bids_backfilled')::int >= 1,
    format('pages=%s points=%s summary=%s', x, y, j));

  -- Cleanup.
  delete from public.ranking_backfill_log where launch_day = today;
  delete from public.notifications_log
    where user_id in (ua, ub, uc) or group_id in (g1, g2);
  delete from public.groups where admin_id in (ua, ub, uc);
  delete from auth.users where id in (ua, ub, uc);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
