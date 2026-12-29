-- New freeze system: earned by commitment days, automatic consumption at
-- absence, 10-point absence penalty floored at zero, progress preserved on
-- protected absence and reset on unprotected break.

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
  ga uuid := gen_random_uuid();
  gb uuid := gen_random_uuid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  arr integer[];
  up public.user_progress;
  fz record;
  st text;
  n integer;
  bal integer;
  pen integer;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'nf-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"ألف"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'nf-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"باء"}', now(), now());

  -- 1. Requirement table and growth after the fourth freeze.
  select array_agg(public.freeze_requirement_days(i) order by i)
    into arr
  from generate_series(1, 10) as i;
  insert into t_check (name, ok, detail)
  values ('1.1 the ten requirement values match the owner table',
    arr = array[7,14,21,28,42,63,95,142,213,320]
      and public.freeze_cumulative_days(10) = 945
      and public.freeze_requirement_days(11) = 480,
    array_to_string(arr, ',') || ' / cum10='
      || public.freeze_cumulative_days(10));

  insert into public.groups
    (id, name, type, invite_code, pages_per_day, admin_id)
  values
    (ga, 'مج-تجميد-أ', 'private', 'NFA1', 1, ua),
    (gb, 'مج-تجميد-ب', 'private', 'NFB1', 1, ub);
  update public.groups set created_at = now() - interval '40 days'
  where id in (ga, gb);
  insert into public.group_members (group_id, user_id, role)
  values (ga, ua, 'admin'), (gb, ub, 'admin');
  insert into public.points_ledger (user_id, group_id, day, total_points, source)
  values (ua, ga, today - 20, 50, 'daily'),
         (ub, gb, today - 20, 3, 'daily');

  -- 2. Seven completed days earn the first freeze and notify (push on).
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status
  )
  select ga, ua, today - 11 + i, 1, 1, 'completed'
  from generate_series(1, 7) as i;
  perform public.recompute_streaks(ga);
  select * into up from public.user_progress where user_id = ua;
  select * into fz from public.my_freeze() where true;
  select count(*) into n from public.notifications_log
  where user_id = ua and type = 'freeze_earned' and push_enabled;
  insert into t_check (name, ok, detail)
  values ('2.1 7 commitment days earn the first freeze and a push notice',
    up.personal_streak = 7 and up.freeze_cycle_earned = 1
      and up.freeze_available = 1 and up.freeze_earned_total = 1
      and fz.next_freeze_number = 2 and fz.next_required_days = 21
      and fz.next_remaining_days = 14 and n = 1,
    format('streak=%s cycle=%s avail=%s next=%s/%s notice=%s',
           up.personal_streak, up.freeze_cycle_earned, up.freeze_available,
           fz.commitment_days, fz.next_required_days, n));

  -- 3. A pending day at midnight consumes the freeze automatically, protects
  -- the streak, deducts 10 points and sends a push notice.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status
  )
  values (ga, ua, today - 3, 1, 1, 'pending');
  perform public.finalize_group_day(ga, today - 3);
  perform public.recompute_streaks(ga);
  select status into st from public.daily_assignments
  where group_id = ga and user_id = ua and assignment_date = today - 3;
  select * into up from public.user_progress where user_id = ua;
  select * into fz from public.my_freeze() where true;
  select coalesce(sum(a.points_delta), 0)::int into pen
  from public.member_adjustments a
  where a.user_id = ua and a.day = today - 3 and a.reason = 'absence_penalty';
  select count(*) into n from public.notifications_log
  where user_id = ua and type = 'freeze_used' and push_enabled
    and (data ->> 'penalty')::int = 10;
  select public.user_points_balance(ua) into bal;
  insert into t_check (name, ok, detail)
  values ('3.1 absence auto-consumes a freeze, deducts 10 and pushes notice',
    st = 'frozen' and up.freeze_available = 0 and up.streak_frozen
      and up.personal_streak = 7 and up.freeze_cycle_earned = 1
      and pen = -10 and bal = 40 and n = 1,
    format('status=%s avail=%s frozen=%s streak=%s cycle=%s pen=%s bal=%s n=%s',
           st, up.freeze_available, up.streak_frozen, up.personal_streak,
           up.freeze_cycle_earned, pen, bal, n));

  -- 4. Reading again continues the streak; using a freeze did not reset the
  -- difficulty/progress or earned total.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status
  )
  values (ga, ua, today - 2, 1, 1, 'completed');
  perform public.recompute_streaks(ga);
  select * into up from public.user_progress where user_id = ua;
  select * into fz from public.my_freeze() where true;
  insert into t_check (name, ok, detail)
  values ('4.1 protected absence keeps streak difficulty and earned total',
    up.personal_streak = 8 and not up.streak_frozen
      and up.freeze_cycle_earned = 1 and up.freeze_earned_total = 1
      and up.freeze_available = 0
      and fz.next_freeze_number = 2 and fz.next_remaining_days = 13,
    format('streak=%s cycle=%s total=%s next_left=%s',
           up.personal_streak, up.freeze_cycle_earned,
           up.freeze_earned_total, fz.next_remaining_days));

  -- 5. An unprotected absence breaks the streak, resets cycle difficulty,
  -- keeps lifetime earned, and still deducts 10 points.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status
  )
  values (ga, ua, today - 1, 1, 1, 'pending');
  perform public.finalize_group_day(ga, today - 1);
  perform public.recompute_streaks(ga);
  select status into st from public.daily_assignments
  where group_id = ga and user_id = ua and assignment_date = today - 1;
  select * into up from public.user_progress where user_id = ua;
  select * into fz from public.my_freeze() where true;
  select public.user_points_balance(ua) into bal;
  insert into t_check (name, ok, detail)
  values ('5.1 unprotected absence resets streak and cycle but keeps earned',
    st = 'missed' and up.personal_streak = 0
      and not up.streak_frozen and up.freeze_cycle_earned = 0
      and up.freeze_earned_total = 1 and up.freeze_available = 0
      and fz.next_freeze_number = 1 and fz.next_required_days = 7
      and bal = 30,
    format('status=%s streak=%s cycle=%s total=%s next=%s bal=%s',
           st, up.personal_streak, up.freeze_cycle_earned,
           up.freeze_earned_total, fz.next_required_days, bal));

  -- 6. The 10-point deduction never takes the balance below zero.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status
  )
  values (gb, ub, today - 1, 1, 1, 'pending');
  perform public.finalize_group_day(gb, today - 1);
  select public.user_points_balance(ub) into bal;
  select coalesce(sum(a.points_delta), 0)::int into pen
  from public.member_adjustments a
  where a.user_id = ub and a.day = today - 1 and a.reason = 'absence_penalty';
  insert into t_check (name, ok, detail)
  values ('6.1 absence penalty stops at the available balance',
    bal = 0 and pen = -3, format('balance=%s penalty=%s', bal, pen));

  -- 7. The old points-based profile still answers while new fields drive the
  -- new client (backward-compatible my_freeze row).
  insert into t_check (name, ok, detail)
  values ('7.1 my_freeze exposes the new state columns',
    (select freezes_earned_total from public.my_freeze()) = 1,
    'earned=' || (select freezes_earned_total from public.my_freeze()));

  delete from public.notifications_log where user_id in (ua, ub);
  delete from public.member_adjustments where user_id in (ua, ub);
  delete from public.groups where id in (ga, gb);
  delete from auth.users where id in (ua, ub);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
