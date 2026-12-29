-- Owner corrections (2026-12-29): historical-day adjustments, multi-day
-- increase, full reset, historical ranking values, dense season standings and
-- app-admin group-profile access.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();
  um uuid := gen_random_uuid();
  ux uuid := gen_random_uuid();
  uo uuid := gen_random_uuid();
  uy uuid := gen_random_uuid();
  g uuid;
  today date := (now() at time zone 'Asia/Damascus')::date;
  ws date;
  d1 date;
  d2 date;
  res jsonb;
  err text;
  n int;
  p bigint;
  pg bigint;
  out jsonb;
  places integer[];
  ptr integer;
  before_week_pages bigint;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'arf-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'مدير'),(um,'عضو'),(ux,'غريب'),(uo,'مالك'),(uy,'ثاني'))
    as x(id, nm);
  update public.profiles set is_app_admin = true where id = ua;

  -- Group with owner + member + second member; app admin is NOT a member.
  perform set_config('request.jwt.claims',
    json_build_object('sub', uo, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مجموعة-اختبار-الإدارة', 5, 'private')).id into g;
  execute 'reset role';
  insert into public.group_members (group_id, user_id, role)
  values (g, um, 'member'), (g, uy, 'member')
  on conflict (group_id, user_id) do update set role = excluded.role;

  -- ===== 1. Historical decrease distributes over dated days, never negative
  delete from public.global_points_days where user_id = um;
  delete from public.member_adjustments where user_id = um;
  delete from public.page_reads where user_id = um;
  insert into public.global_points_days (user_id, day, points, pages)
  values
    (um, today - 2, 20, 10),
    (um, today - 1, 20, 10),
    (um, today, 10, 5);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  res := public.admin_adjust_user_totals(um, 'تصحيح تاريخي', 17, 15, false);

  select count(*) into n from public.member_adjustments
   where user_id = um and day = today and (points_delta < 0 or pages_delta < 0);
  select count(*) into n from public.adjusted_global_points_days
   where user_id = um and (points < 0 or pages < 0);
  select coalesce(sum(pages), 0), coalesce(sum(points), 0)
    into pg, p from public.adjusted_global_points_days where user_id = um;
  insert into t_check (name, ok, detail)
  values ('1.1 historical decrease distributes on past days, no negative day',
    not exists (select 1 from public.member_adjustments
                where user_id = um and day = today
                  and (points_delta < 0 or pages_delta < 0))
      and n = 0 and pg = 17 and p = 15
      and exists (select 1 from public.member_adjustments
                  where user_id = um and day < today and pages_delta < 0),
    format('neg_days=%s totals=%s/%s res=%s', n, pg, p, res));

  -- ===== 2. Multi-day increase, independent pages/points, future refused
  delete from public.member_adjustments where user_id = um;
  delete from public.global_points_days where user_id = um;
  insert into public.global_points_days (user_id, day, points, pages)
  values (um, today - 2, 10, 5);
  perform public.refresh_global_total_for(um);

  res := public.admin_adjust_member_days(um, 'زيادة موزعة', jsonb_build_array(
    jsonb_build_object('day', today - 2, 'pages', 3, 'points', 4),
    jsonb_build_object('day', today - 1, 'pages', 2, 'points', 0)
  ));
  select count(*) into n from public.member_adjustments
   where user_id = um and day in (today - 2, today - 1)
     and (pages_delta > 0 or points_delta > 0);
  select coalesce(sum(pages), 0), coalesce(sum(points), 0)
    into pg, p from public.adjusted_global_points_days where user_id = um;
  insert into t_check (name, ok, detail)
  values ('2.1 multi-day increase stores one dated row per day',
    n = 2 and pg = 10 and p = 14,
    format('rows=%s totals=%s/%s res=%s', n, pg, p, res));

  select page_pointer into ptr from public.user_progress where user_id = um;
  insert into t_check (name, ok, detail)
  values ('2.2 pages increase moves reading pointer to new total',
    ptr = 10, coalesce(ptr::text, 'null'));

  -- Points-only increase must not move the reading pointer.
  update public.user_progress set page_pointer = 7 where user_id = um;
  update public.group_members set personal_page_pointer = 7
   where user_id = um;
  res := public.admin_adjust_member_days(um, 'نقاط فقط', jsonb_build_array(
    jsonb_build_object('day', today, 'pages', 0, 'points', 5)
  ));
  select page_pointer into ptr from public.user_progress where user_id = um;
  insert into t_check (name, ok, detail)
  values ('2.3 points-only increase leaves the reading pointer alone',
    ptr = 7 and (res ->> 'points_after')::bigint = 19,
    format('ptr=%s res=%s', ptr, res));

  -- A pages decrease also moves the reading pointer and reopens today's wird.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, start_pointer, current_page, status
  ) values (g, um, today, 1, 10, 1, 10, 0, 1, 'pending')
  on conflict (group_id, user_id, assignment_date) do update
    set start_page = 1, end_page = 10, due_start_page = 1, due_end_page = 10,
        start_pointer = 0, current_page = 1, status = 'pending',
        completed_at = null;
  res := public.admin_adjust_user_totals(um, 'خفض الصفحات', 7, null, false);
  select up.page_pointer into ptr
  from public.user_progress up where up.user_id = um;
  select count(*) into n from public.daily_assignments a
  where a.group_id = g and a.user_id = um and a.assignment_date = today
    and a.status = 'pending' and a.start_pointer = 7 and a.current_page = 8;
  insert into t_check (name, ok, detail)
  values ('2.3b pages decrease moves pointer and reopens today''s wird',
    ptr = 7 and n = 1 and (res ->> 'pages_after')::bigint = 7,
    format('ptr=%s pending=%s res=%s', ptr, n, res));

  begin
    perform public.admin_adjust_member_days(um, 'يوم مستقبلي', jsonb_build_array(
      jsonb_build_object('day', today + 1, 'pages', 1, 'points', 0)
    ));
    err := null;
  exception when others then err := SQLERRM; end;
  insert into t_check (name, ok, detail)
  values ('2.4 future day is refused', err = 'future_day_not_allowed',
    coalesce(err, 'no error'));

  -- ===== 3. Full reset clears progress, preserves account/group/badge/role
  update public.profiles
    set verification_badge = 'blue', total_points_lifetime = 19
    where id = um;
  update public.group_members set role = 'admin'
   where group_id = g and user_id = um;
  insert into public.user_progress (
    user_id, page_pointer, personal_streak, freeze_available,
    freeze_earned_total, freeze_cycle_earned, streak_frozen
  ) values (um, 30, 4, 2, 3, 1, true)
  on conflict (user_id) do update
    set page_pointer = 30, personal_streak = 4, freeze_available = 2,
        freeze_earned_total = 3, freeze_cycle_earned = 1, streak_frozen = true;
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  ) values (um, today, 'morning', 'x1', 1, 1, now(), now());
  insert into public.badge_awards (user_id, badge_id) values (um, 'dhakir')
  on conflict do nothing;
  insert into public.reading_positions (user_id, page, updated_at)
  values (um, 30, now())
  on conflict (user_id) do update set page = 30;
  insert into public.khatmah_members (khatmah_id, user_id)
  select k.id, um from public.khatmahs k limit 1
  on conflict do nothing;

  perform public.admin_reset_user_all(um, 'تصفير كامل للاختبار');
  select coalesce(sum(d.points), 0), coalesce(sum(d.pages), 0)
    into p, pg from public.adjusted_global_points_days d where d.user_id = um;
  select page_pointer, personal_streak, freeze_available, freeze_earned_total
    into ptr, n, p, pg
  from public.user_progress where user_id = um;
  select count(*) into n from public.badge_awards where user_id = um;
  select count(*) into p from public.adhkar_item_completions where user_id = um;
  select count(*) into pg from public.reading_positions where user_id = um;
  insert into t_check (name, ok, detail)
  values ('3.1 full reset clears totals/streak/freeze/badges/adhkar/position',
    n = 0 and p = 0 and pg = 0
      and ptr = 0
      and exists (select 1 from public.user_progress up
                  where up.user_id = um and up.personal_streak = 0
                    and up.freeze_available = 0 and not up.streak_frozen)
      and exists (select 1 from public.global_totals gt
                  where gt.user_id = um and gt.points = 0 and gt.pages = 0),
    format('badges=%s adhkar=%s pos=%s ptr=%s', n, p, pg, ptr));

  insert into t_check (name, ok, detail)
  values ('3.2 full reset preserves account/group role/verification badge',
    exists (select 1 from public.profiles pr
            where pr.id = um and pr.verification_badge = 'blue'
              and pr.total_points_lifetime = 0)
      and exists (select 1 from public.group_members gm
                  where gm.group_id = g and gm.user_id = um
                    and gm.role = 'admin')
      and exists (select 1 from public.member_resets mr
                  where mr.user_id = um and mr.group_id is null
                    and mr.kind = 'points')
      and exists (select 1 from public.app_admin_actions aa
                  where aa.target = um and aa.action = 'user_full_reset'),
    'checked');

  -- ===== 4. Historical ranking_values respects weekly/monthly bounds
  ws := public.week_start_of(today);
  d1 := ws - 3;      -- previous week, same month usually
  d2 := ws - 10;     -- older day
  delete from public.global_points_days where user_id = uy;
  delete from public.member_adjustments where user_id = uy;
  insert into public.global_points_days (user_id, day, points, pages)
  values (uy, d1, 11, 3), (uy, d2, 22, 4);
  select value into p from public.ranking_values(d1, 'points', 'weekly')
   where user_id = uy;
  select value into pg from public.ranking_values(d1, 'points', 'all_time')
   where user_id = uy;
  select value into n from public.ranking_values(d1, 'points', 'monthly')
   where user_id = uy;
  insert into t_check (name, ok, detail)
  values ('4.1 historical weekly stays in its week; all-time accumulates',
    p = 11 and pg = 33 and (n = 11 or n = 33),
    format('weekly=%s all=%s monthly=%s', p, pg, n));

  -- ===== 5. season_standings uses dense_rank like the board
  delete from public.global_points_days where user_id in (um, uy, ux);
  insert into public.global_points_days (user_id, day, points, pages)
  values
    (um, today, 20, 10), (uy, today, 20, 10), (ux, today, 20, 10),
    (uo, today, 10, 5);
  select array_agg(place order by case when user_id = uo then 1 else 0 end,
    user_id)
    into places
  from public.season_standings(ws, today);
  insert into t_check (name, ok, detail)
  values ('5.1 season_standings uses dense_rank and adjusted source',
    places = array[1, 1, 1, 2], coalesce(places::text, 'null'));

  -- ===== 6. App admin reads group context without membership
  update public.user_progress set page_pointer = 42 where user_id = um;
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  out := public.member_profile_summary(g, um);
  insert into t_check (name, ok, detail)
  values ('6.1 app admin non-member opens member profile in group',
    out ->> 'role' = 'admin'
      and (out ->> 'in_group')::boolean
      and (out ->> 'group_streak') is not null
      and (out #>> '{capabilities,can_nudge}')::boolean = false
      and (out #>> '{capabilities,can_report}')::boolean = false
      and (out #>> '{capabilities,can_view_penalties}')::boolean = true
      and (out ->> 'reading_page')::int = 42,
    coalesce(out::text, 'null'));

  perform set_config('request.jwt.claims',
    json_build_object('sub', ux, 'role', 'authenticated')::text, true);
  begin
    perform public.member_profile_summary(g, um);
    err := null;
  exception when others then err := SQLERRM; end;
  insert into t_check (name, ok, detail)
  values ('6.2 ordinary non-member is still forbidden',
    err = 'forbidden', coalesce(err, 'no error'));

  -- Cleanup
  delete from public.notifications_log where user_id in (ua, um, ux, uo, uy);
  delete from public.app_admin_actions
   where target in (ua, um, ux, uo, uy) or admin_id in (ua, um, ux, uo, uy);
  delete from public.member_resets where user_id in (ua, um, ux, uo, uy);
  delete from public.penalties where target_id in (ua, um, ux, uo, uy);
  delete from public.global_points_days where user_id in (ua, um, ux, uo, uy);
  delete from public.member_adjustments where user_id in (ua, um, ux, uo, uy);
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, um, ux, uo, uy);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
