-- Phase 6b verification — the daily backlog, under the one-group rule.
--
-- Proves: up-to-date, behind and ahead shapes; a behind member's full
-- contiguous range; backlog pages count on the pages board and earn points
-- normally (capped by the existing 20-page/day points cap); a bid continues
-- from the member's own pointer; a closed khatmah hands out nothing; and a
-- new joiner of a group that is ahead owes the full backlog from page 1.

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
  gA uuid; gB uuid; gC uuid; gD uuid;
  created public.groups;
  a_id uuid;
  bid public.bids;
  x int; y int; z int;
  s int; e int; ds int; de int;
  pr int;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'p6b-' || x.n || '@khatwa.test', 'x', now(), now(),
         '{"provider":"google"}',
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'أ','أحمد'),(ub,'ب','بشار'),(uc,'ج','جهاد'),
               (ud,'د','دعاء'),(ue,'ه','هاني')) as x(id, n, nm);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-المتابع', 20, 'public'); gA := created.id;
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-المتأخر', 20, 'public'); gB := created.id;
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-المتقدم', 20, 'public'); gC := created.id;
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-المغلقة', 20, 'public'); gD := created.id;
  execute 'reset role';

  update public.groups
    set current_group_page = 60, created_at = now() - interval '40 days'
    where id in (gA, gB, gC);
  update public.groups
    set current_group_page = 604, created_at = now() - interval '400 days'
    where id = gD;

  update public.group_members set personal_page_pointer = 60
    where group_id = gA and user_id = ua;
  update public.group_members set personal_page_pointer = 40
    where group_id = gB and user_id = ub;
  update public.group_members set personal_page_pointer = 100
    where group_id = gC and user_id = uc;
  update public.group_members set personal_page_pointer = 500
    where group_id = gD and user_id = ud;

  delete from public.daily_assignments
    where group_id in (gA, gB, gC, gD);
  perform public.distribute_daily_wird();

  -- ===== 1. The three shapes of today's wird ============================
  select start_page, end_page, due_start_page, due_end_page
    into s, e, ds, de
  from public.daily_assignments where group_id = gA and user_id = ua;
  insert into t_check (name, ok, detail)
  values ('1.1 up to date: today''s portion only',
          s = 61 and e = 80 and ds = 61 and de = 80,
          format('%s-%s due %s-%s', s, e, ds, de));

  select start_page, end_page, due_start_page, due_end_page
    into s, e, ds, de
  from public.daily_assignments where group_id = gB and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('1.2 one day behind: backlog + today in one range',
          s = 41 and e = 80 and ds = 61 and de = 80,
          format('%s-%s due %s-%s', s, e, ds, de));

  select start_page, end_page, due_start_page, due_end_page
    into s, e, ds, de
  from public.daily_assignments where group_id = gC and user_id = uc;
  insert into t_check (name, ok, detail)
  values ('1.3 ahead (after a bid): their own next pages',
          s = 101 and e = 120 and ds = 61 and de = 80,
          format('%s-%s due %s-%s', s, e, ds, de));

  select count(*) into x from public.daily_assignments
    where group_id = gD and user_id = ud;
  insert into t_check (name, ok, detail)
  values ('1.4 a closed khatmah (604) hands out nothing', x = 0,
          'assignments=' || x);

  -- ===== 2. Backlog pages count and earn points normally =================
  select id into a_id from public.daily_assignments
    where group_id = gB and user_id = ub;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.complete_wird(a_id, 'p6b-b-0001');
  execute 'reset role';
  select pages, wird_points into x, y from public.global_points_days
    where user_id = ub and day = (now() at time zone 'Asia/Damascus')::date;
  insert into t_check (name, ok, detail)
  values ('2.1 a catch-up day credits 40 pages; points capped at 20 pages',
          x = 40 and y = 40, 'pages=' || x || ' wird_points=' || y);

  -- ===== 3. A bid continues from the member's own pointer ===============
  select id into a_id from public.daily_assignments
    where group_id = gC and user_id = uc;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  bid := public.place_bid(a_id, 10);
  perform public.complete_wird(a_id, 'p6b-c-0001');
  perform public.complete_bid(bid.id);
  execute 'reset role';
  select personal_page_pointer into pr from public.group_members
    where group_id = gC and user_id = uc;
  insert into t_check (name, ok, detail)
  values ('3.1 completing a +10 bid raises the pointer to 130',
          pr = 130, 'pointer=' || pr);

  delete from public.daily_assignments where group_id = gC and user_id = uc;
  perform public.distribute_daily_wird();
  select start_page, end_page into s, e from public.daily_assignments
    where group_id = gC and user_id = uc;
  insert into t_check (name, ok, detail)
  values ('3.2 the day after a bid, their next pages are 131-150',
          s = 131 and e = 150, format('%s-%s', s, e));

  -- ===== 4. Joining a group that is ahead owes the full backlog ==========
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';
  perform public.join_public_group(gA);
  execute 'reset role';
  select start_page, end_page, due_start_page, due_end_page
    into s, e, ds, de
  from public.daily_assignments where group_id = gA and user_id = ue;
  insert into t_check (name, ok, detail)
  values ('4.1 a new joiner gets the full backlog 1-80, no cap',
          s = 1 and e = 80 and ds = 61 and de = 80,
          format('%s-%s due %s-%s', s, e, ds, de));

  -- ===== 5. The closed group still hands out nothing ===================
  select count(*) into x from public.daily_assignments where group_id = gD;
  insert into t_check (name, ok, detail)
  values ('5.1 re-running the distribution does not revive a closed khatmah',
          x = 0, 'assignments=' || x);

  -- Cleanup.
  delete from public.notifications_log
    where user_id in (ua, ub, uc, ud, ue) or group_id in (gA, gB, gC, gD);
  delete from public.page_credits where user_id in (ua, ub, uc, ud, ue);
  delete from public.page_reads where user_id in (ua, ub, uc, ud, ue);
  delete from public.global_points_days where user_id in (ua, ub, uc, ud, ue);
  delete from public.points_ledger where user_id in (ua, ub, uc, ud, ue);
  delete from public.bids where user_id in (ua, ub, uc, ud, ue);
  delete from public.completions where user_id in (ua, ub, uc, ud, ue);
  delete from public.daily_assignments where user_id in (ua, ub, uc, ud, ue);
  delete from public.groups where id in (gA, gB, gC, gD);
  delete from public.user_progress where user_id in (ua, ub, uc, ud, ue);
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
