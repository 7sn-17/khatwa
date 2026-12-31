-- Points source details: rewards once by type/reason/date, deductions by
-- cause/date, itemized sums equal the source rows and classification totals,
-- and deduction notifications are immediate, deduped and switch-aware.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  u uuid := gen_random_uuid();
  v uuid := gen_random_uuid();
  d date := (now() at time zone 'Asia/Damascus')::date;
  g uuid;
  kh uuid;
  r record;
  ps record;
  dr record;
  notified record;
  deduct integer;
  cnt integer;
  admin_cnt integer;
  rewards_today integer;
  rewards_all integer;
  rewards_khatmah integer;
  rewards_week integer;
  rewards_legacy integer;
  deductions_today integer;
  deductions_all integer;
  freeze_rows integer;
  rewards_achievement_count integer;
  rewards_encouragement_count integer;
  adjustment_rows integer;
  v_rows integer;
  u_notices integer;
  v_notices integer;
  u_after_clear integer;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (u, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'details@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"تفاصيل"}', now(), now()),
    (v, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'details2@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"تفاصيل٢"}', now(), now());

  -- User u: a group/khatmah, one full-week reward + one khatmah reward today,
  -- and a historical day carrying only the legacy speed reward column.
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  select (public.create_group('مج-تفاصيل', 5)).id into g;
  execute 'reset role';
  insert into public.khatmahs (
    group_id, number, group_name, pages, member_count, finished_day
  ) values (g, 1, 'مج-تفاصيل', 604, 1, d)
  returning id into kh;

  insert into public.weekly_bonuses (user_id, week_start, points)
  values (u, d - 6, 15);
  insert into public.khatmah_bonuses (khatmah_id, user_id, day, points)
  values (kh, u, d, 100);
  insert into public.global_points_days (
    user_id, day, points, pages, wird_pages, wird_points, extra_pages,
    extra_points, adhkar_points, streak_points, reward_points,
    referral_points, backlog_points
  ) values (u, d - 1, 5, 0, 0, 0, 0, 0, 0, 0, 5, 0, 0);
  perform public.recompute_user_day(u, d);
  -- Now mark today frozen so the absence penalty is classified as a freeze.
  update public.daily_assignments
    set status = 'frozen'
    where group_id = g and user_id = u and assignment_date = d;

  -- Reward details: both types once, with their dates, and exact sums.
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  select count(*)::int, coalesce(sum(points), 0)::int into cnt, rewards_today
    from public.my_points_reward_details('today');
  select count(*)::int, coalesce(sum(points), 0)::int into cnt, rewards_all
    from public.my_points_reward_details('all');
  select coalesce(sum(points) filter (where kind = 'achievement' and reason = 'khatmah'), 0)::int,
         coalesce(sum(points) filter (where kind = 'encouragement' and reason = 'full_week'), 0)::int,
         coalesce(sum(points) filter (where reason = 'legacy_speed'), 0)::int
    into rewards_khatmah, rewards_week, rewards_legacy
  from public.my_points_reward_details('all');
  execute 'reset role';
  select count(*) filter (where kind = 'achievement')::int,
         count(*) filter (where kind = 'encouragement')::int
    into rewards_achievement_count, rewards_encouragement_count
  from public.my_points_reward_details('today');
  insert into t_check (name, ok, detail)
  values ('today rewards detail names achievement and encouragement once',
    rewards_today = 115 and rewards_achievement_count = 1
      and rewards_encouragement_count = 1,
    format('today=%s achievement=%s encouragement=%s', rewards_today,
      rewards_achievement_count, rewards_encouragement_count));
  insert into t_check (name, ok, detail)
  values ('all-time rewards detail includes khatmah, full week and legacy once',
    rewards_all = 120 and rewards_khatmah = 100 and rewards_week = 15
      and rewards_legacy = 5,
    format('all=%s khatmah=%s week=%s legacy=%s',
      rewards_all, rewards_khatmah, rewards_week, rewards_legacy));

  -- Deductions: freeze penalty (idempotent), admin deduction, and details.
  deduct := public.apply_absence_penalty(u, d);
  deduct := public.apply_absence_penalty(u, d);
  insert into public.member_adjustments (
    user_id, day, points_delta, pages_delta, reason, created_by
  ) values (u, d, -5, 0, 'تسوية يدوية', null);

  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  select count(*)::int, coalesce(sum(points), 0)::int into cnt, deductions_today
    from public.my_points_deduction_details('today');
  select count(*) filter (where kind = 'freeze')::int,
         count(*) filter (where kind = 'adjustment')::int,
         coalesce(sum(points), 0)::int
    into freeze_rows, adjustment_rows, deductions_all
    from public.my_points_deduction_details('all');
  select * into ps from public.my_points_sources_today();
  execute 'reset role';
  select count(*)::int into cnt from public.notifications_log
    where user_id = u and type = 'points_deduction';
  select count(*)::int into admin_cnt from public.notifications_log
    where user_id = u and type = 'points_deduction_admin';
  select * into notified from public.notifications_log
    where user_id = u and type = 'points_deduction';
  insert into t_check (name, ok, detail)
  values ('freeze deduction is idempotent, itemized with its cause, and notified once',
    deduct = 10 and cnt = 1 and admin_cnt = 1
      and notified.dedupe_key like 'points_deduction:%'
      and (notified.data ->> 'kind') = 'freeze'
      and (notified.data ->> 'amount') = '10'
      and freeze_rows = 1,
    format('deduct=%s notices=%s admin=%s kind=%s amount=%s',
      deduct, cnt, admin_cnt, notified.data ->> 'kind', notified.data ->> 'amount'));
  insert into t_check (name, ok, detail)
  values ('today source names every item, shows losses, and sums to the total',
    ps.wird = 0 and ps.extra = 0 and ps.adhkar = 0 and ps.streak = 0
      and ps.weekly = 115 and ps.invitations = 0 and ps.adjustments = 0
      and ps.losses = -15 and ps.backlog = 0 and ps.legacy = 0
      and ps.total = 100
      and ps.wird + ps.extra + ps.adhkar + ps.streak + ps.weekly
          + ps.invitations + ps.adjustments + ps.losses + ps.backlog
          + ps.legacy = ps.total
      and ps.total = (
        select points::int from public.adjusted_global_points_days
        where user_id = u and day = d
      )
      and deductions_today = -15 and deductions_all = -15
      and adjustment_rows = 1,
    format('total=%s weekly=%s losses=%s sum=%s', ps.total, ps.weekly,
      ps.losses, ps.wird + ps.extra + ps.adhkar + ps.streak + ps.weekly
        + ps.invitations + ps.adjustments + ps.losses + ps.backlog + ps.legacy));

  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  select * into ps from public.my_points_sources();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('all-time source matches reward/deduction detail sums and classification',
    ps.weekly = 120 and ps.losses = -15 and ps.legacy = 0 and ps.total = 105
      and rewards_all = ps.weekly and deductions_all = ps.losses
      and ps.wird + ps.extra + ps.adhkar + ps.streak + ps.weekly
          + ps.invitations + ps.adjustments + ps.losses + ps.backlog
          + ps.legacy = ps.total,
    format('total=%s rewards=%s losses=%s', ps.total, ps.weekly, ps.losses));

  -- User v: «السلسلة» switch off silences absence notices, but administrative
  -- deductions always arrive; legacy remainder is displayed and sums exactly.
  insert into public.global_points_days (
    user_id, day, points, pages, wird_pages, wird_points, extra_pages,
    extra_points, adhkar_points, streak_points, reward_points,
    referral_points, backlog_points
  ) values (v, d, 50, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
  insert into public.notification_prefs (user_id, kind, enabled)
  values (v, 'streak', false);
  insert into public.member_adjustments (
    user_id, day, points_delta, pages_delta, reason, created_by
  ) values
    (v, d, -10, 0, 'absence_penalty', null),
    (v, d, -3, 0, 'خصم إداري', null);
  select count(*)::int into v_notices from public.notifications_log
    where user_id = v;
  perform set_config('request.jwt.claims', json_build_object('sub', v)::text, true);
  execute 'set local role authenticated';
  select * into ps from public.my_points_sources_today();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('switch-off suppresses absence notice, admin notice still arrives; legacy sums',
    v_notices = 1 and ps.losses = -13 and ps.legacy = 50
      and ps.total = 37 and ps.total = ps.weekly + ps.losses + ps.legacy,
    format('notices=%s total=%s losses=%s legacy=%s',
      v_notices, ps.total, ps.losses, ps.legacy));

  -- Clearing the penalty (late offline repair) removes its notice too.
  perform public.clear_absence_penalty(u, d);
  select count(*)::int into u_after_clear from public.notifications_log
    where user_id = u and type = 'points_deduction';
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  select * into ps from public.my_points_sources_today();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('clearing a deduction removes its notice and updates losses',
    u_after_clear = 0 and ps.losses = -5 and ps.total = 110,
    format('notices=%s losses=%s total=%s', u_after_clear, ps.losses, ps.total));

  delete from public.notifications_log where user_id in (u, v);
  delete from public.global_points_days where user_id in (u, v);
  delete from public.weekly_bonuses where user_id in (u, v);
  delete from public.khatmah_bonuses where user_id in (u, v);
  delete from public.groups where id = g;
  delete from auth.users where id in (u, v);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
