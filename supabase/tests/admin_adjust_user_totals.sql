-- Admin totals adjustment — points/pages reductions and additions, auto points
-- from page recompute, explicit targets, history removal, audit and reset
-- clearing.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- app admin
  um uuid := gen_random_uuid();   -- member being adjusted
  ug uuid := gen_random_uuid();   -- ordinary group owner (not app admin)
  ux uuid := gen_random_uuid();   -- member with a day but no page_reads
  today date := (now() at time zone 'Asia/Damascus')::date;
  g uuid;
  g2 uuid;
  a_id uuid;
  n integer;
  p bigint;
  pg bigint;
  balance integer;
  res jsonb;
  err text;
  src_total integer;
  src_wird integer;
  src_rewards integer;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'adj-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"مدير التطبيق"}', now(), now()),
    (um, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'adj-m@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"عضو"}', now(), now()),
    (ug, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'adj-g@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"مالك مجموعة"}', now(), now()),
    (ux, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'adj-x@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بلا صفحات"}', now(), now());

  update public.profiles set is_app_admin = true where id = ua;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', um)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-تعديل-النقاط', 5)).id into g;
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ug)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-مالك-عادي', 5)).id into g2;
  execute 'reset role';

  update public.daily_assignments
    set start_page = 1, end_page = 10,
        due_start_page = 1, due_end_page = 10,
        status = 'pending', completed_at = null
    where group_id = g and user_id = um and assignment_date = today
    returning id into a_id;

  -- Ten live due pages = 10 pages and 20 points.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', um)::text, true);
  execute 'set local role authenticated';
  for n in 1..10 loop
    perform public.record_reading_page(a_id, n);
  end loop;
  execute 'reset role';

  select coalesce(points, 0), coalesce(pages, 0)
    into p, pg
  from public.global_points_days where user_id = um and day = today;
  insert into t_check (name, ok, detail)
  values ('1.0 setup: ten live due pages give 10 pages and 20 points',
    p = 20 and pg = 10, format('points=%s pages=%s', p, pg));

  -- 1. Points-only reduction leaves pages and page_reads untouched.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  res := public.admin_adjust_user_totals(
    um, 'تصحيح النقاط فقط', null, 10, false
  );
  select count(*) into n from public.page_reads where user_id = um;
  select coalesce(points, 0), coalesce(pages, 0)
    into p, pg
  from public.global_totals where user_id = um;
  insert into t_check (name, ok, detail)
  values ('1.1 points-only reduction changes points and not pages',
    (res->>'points_after')::bigint = 10
      and (res->>'pages_after')::bigint = 10
      and p = 10 and pg = 10 and n = 10,
    format('result=%s totals=%s/%s page_reads=%s', res, p, pg, n));

  select count(*) into n from public.member_adjustments
   where user_id = um and points_delta = -10 and pages_delta = 0;
  insert into t_check (name, ok, detail)
  values ('1.2 the points reduction is a durable adjustment row',
    n = 1, n::text);

  -- 2. Points addition works too.
  res := public.admin_adjust_user_totals(
    um, 'إضافة نقاط', null, 25, false
  );
  select points into p from public.global_totals where user_id = um;
  insert into t_check (name, ok, detail)
  values ('2.1 points can be added without touching pages',
    p = 25 and (res->>'pages_after')::bigint = 10,
    format('points=%s pages=%s', p, res->>'pages_after'));

  -- 3. Pages addition is a durable pages adjustment, not a fake history.
  res := public.admin_adjust_user_totals(
    um, 'إضافة صفحات', 15, null, false
  );
  select coalesce(points, 0), coalesce(pages, 0)
    into p, pg
  from public.global_totals where user_id = um;
  select count(*) into n from public.page_reads where user_id = um;
  insert into t_check (name, ok, detail)
  values ('3.1 pages can be added without changing points or history',
    p = 25 and pg = 15 and n = 10,
    format('totals=%s/%s page_reads=%s', p, pg, n));

  -- 4. Reducing pages with auto points removes newest pages and recomputes.
  res := public.admin_adjust_user_totals(
    um, 'خصم الصفحات بنقاطها', 8, null, true
  );
  select coalesce(points, 0), coalesce(pages, 0)
    into p, pg
  from public.global_totals where user_id = um;
  select count(*) into n from public.page_reads where user_id = um;
  insert into t_check (name, ok, detail)
  values ('4.1 auto points reduction deletes two base pages and keeps the rest',
    pg = 8 and p = 21 and n = 8
      and (res->>'pages_removed')::bigint = 2,
    format('totals=%s/%s page_reads=%s result=%s', p, pg, n, res));

  -- 5. Reducing pages without auto points preserves the member's points.
  res := public.admin_adjust_user_totals(
    um, 'خصم الصفحات فقط', 5, null, false
  );
  select coalesce(points, 0), coalesce(pages, 0)
    into p, pg
  from public.global_totals where user_id = um;
  select count(*) into n from public.page_reads where user_id = um;
  insert into t_check (name, ok, detail)
  values ('5.1 pages-only reduction preserves points and deletes three pages',
    pg = 5 and p = 21 and n = 5,
    format('totals=%s/%s page_reads=%s', p, pg, n));

  -- 6. Pages and points can be set together explicitly.
  res := public.admin_adjust_user_totals(
    um, 'تعديل الصفحات والنقاط معاً', 7, 15, false
  );
  select coalesce(points, 0), coalesce(pages, 0)
    into p, pg
  from public.global_totals where user_id = um;
  select count(*) into n from public.page_reads where user_id = um;
  insert into t_check (name, ok, detail)
  values ('6.1 explicit pages and points targets both land',
    p = 15 and pg = 7 and n = 5,
    format('totals=%s/%s page_reads=%s result=%s', p, pg, n, res));

  -- 7. Period ranking, my_totals, sources and admin list include adjustments.
  select coalesce(value, 0) into p
  from public.ranking_values(today, 'points', 'weekly')
  where user_id = um;
  select coalesce(value, 0) into pg
  from public.ranking_values(today, 'pages', 'weekly')
  where user_id = um;
  insert into t_check (name, ok, detail)
  values ('7.1 weekly ranking reflects the adjusted points and pages',
    p = 15 and pg = 7, format('points=%s pages=%s', p, pg));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', um)::text, true);
  execute 'set local role authenticated';
  select t.points, t.pages_read into p, pg from public.my_totals() t;
  select public.my_points_balance() into balance;
  select s.total, s.wird, s.rewards into src_total, src_wird, src_rewards
  from public.my_points_sources() s;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('7.2 my_totals, balance and sources include the adjustment',
    p = 15 and pg = 7 and balance = 15
      and src_total = 15 and src_wird = 10 and src_rewards = 5,
    format('totals=%s/%s balance=%s sources=%s/%s/%s',
      p, pg, balance, src_total, src_wird, src_rewards));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  select pages_read into pg from public.admin_users_list('عضو', 10, 0)
  where id = um;
  insert into t_check (name, ok, detail)
  values ('7.3 admin users list shows adjusted pages',
    pg = 7, pg::text);

  -- 8. Every allowed call is audited with before/after.
  select count(*) into n from public.app_admin_actions
   where target = um and action = 'user_totals_adjusted';
  select (details->>'points_before')::bigint,
         (details->>'points_after')::bigint
    into p, pg
  from public.app_admin_actions
  where target = um and action = 'user_totals_adjusted'
    and details->>'reason' = 'تعديل الصفحات والنقاط معاً';
  insert into t_check (name, ok, detail)
  values ('8.1 all calls are audited with before/after',
    n = 6 and p = 21 and pg = 15,
    format('count=%s points=%s/%s', n, p, pg));

  -- 9. Non-app-admins (ordinary member and group owner) are refused.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ug)::text, true);
  begin
    perform public.admin_adjust_user_totals(um, 'محاولة', 1, null, false);
    err := null;
  exception when others then err := SQLERRM; end;
  insert into t_check (name, ok, detail)
  values ('9.1 a group owner is refused',
    err = 'forbidden', coalesce(err, 'no error'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', um)::text, true);
  begin
    perform public.admin_adjust_user_totals(um, 'محاولة', 1, null, false);
    err := null;
  exception when others then err := SQLERRM; end;
  insert into t_check (name, ok, detail)
  values ('9.2 a regular member is refused',
    err = 'forbidden', coalesce(err, 'no error'));

  -- 10. Validation errors and rollback.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  res := public.admin_adjust_user_totals(um, '', null, 16, false);
  err := null;
  perform public.admin_adjust_user_totals(um, 'استرجاع', null, 15, false);
  insert into t_check (name, ok, detail)
  values ('10.1 an empty reason is accepted as optional',
    err is null and (res ->> 'points_after')::bigint = 16,
    coalesce(res::text, 'null'));

  begin
    perform public.admin_adjust_user_totals(um, 'قيمة سالبة', -1, null, false);
    err := null;
  exception when others then err := SQLERRM; end;
  insert into t_check (name, ok, detail)
  values ('10.2 a negative target is refused', err = 'invalid_target',
    coalesce(err, 'no error'));

  begin
    perform public.admin_adjust_user_totals(um, 'بلا تغيير', 7, 15, false);
    err := null;
  exception when others then err := SQLERRM; end;
  insert into t_check (name, ok, detail)
  values ('10.3 an unchanged target is refused', err = 'nothing_changed',
    coalesce(err, 'no error'));

  begin
    perform public.admin_adjust_user_totals(um, 'إضافة تلقائية', 9, null, true);
    err := null;
  exception when others then err := SQLERRM; end;
  insert into t_check (name, ok, detail)
  values ('10.4 auto points requires a page reduction',
    err = 'auto_points_requires_page_reduction',
    coalesce(err, 'no error'));

  begin
    perform public.admin_adjust_user_totals(um, 'تعارض', 5, 10, true);
    err := null;
  exception when others then err := SQLERRM; end;
  insert into t_check (name, ok, detail)
  values ('10.5 auto points conflicts with an explicit points target',
    err = 'invalid_adjustment', coalesce(err, 'no error'));

  -- A member with historical pages but no page_reads can still be reduced:
  -- the residual is carried by a durable negative pages adjustment.
  insert into public.global_points_days (user_id, day, points, pages)
  values (ux, today, 0, 10);
  begin
    res := public.admin_adjust_user_totals(ux, 'خصم صفحات قديمة', 5, null, false);
    err := null;
  exception when others then err := SQLERRM; end;
  select coalesce(sum(pages_delta), 0) into n
  from public.member_adjustments where user_id = ux;
  select coalesce(pages, 0) into pg
  from public.global_totals where user_id = ux;
  insert into t_check (name, ok, detail)
  values ('10.6 historical pages without page_reads reduce cleanly',
    err is null and n = -5 and pg = 5
      and (res->>'pages_after')::bigint = 5,
    format('err=%s adjustments=%s pages=%s result=%s', err, n, pg, res));

  -- 11. A global reset clears the manual adjustments.
  perform public.admin_reset_user_points(null, um, 'global', 'تصفير شامل');
  select count(*) into n from public.member_adjustments where user_id = um;
  select coalesce(points, 0), coalesce(pages, 0)
    into p, pg
  from public.global_totals where user_id = um;
  insert into t_check (name, ok, detail)
  values ('11.1 global reset clears adjustments and totals',
    n = 0 and p = 0 and pg = 0,
    format('adjustments=%s totals=%s/%s', n, p, pg));

  -- Cleanup (profile cascades remove the member's rows).
  delete from public.notifications_log
    where user_id in (ua, um, ug, ux) or group_id in (g, g2);
  delete from public.groups where id in (g, g2);
  delete from auth.users where id in (ua, um, ug, ux);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
