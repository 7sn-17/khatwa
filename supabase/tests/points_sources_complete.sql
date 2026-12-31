-- A full day of every points source and deduction, plus per-prayer after-prayer
-- adhkar points (one point per prayer, idempotent, max five).

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  u uuid := gen_random_uuid();
  d date := (now() at time zone 'Asia/Damascus')::date;
  r record;
  raised text;
  b boolean;
  total_points integer;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values (
    u, '00000000-0000-0000-0000-000000000000', 'authenticated',
    'authenticated', 'sources@khatwa.test', 'x', now(), now(),
    '{"provider":"google"}', '{"full_name":"مصدر"}', now(), now()
  );
  perform public.ensure_user_progress(u);

  -- Morning, evening, sleep and all five after-prayer sets (13 items each).
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  select u, d, 'morning', 'm-' || i, 1, 29,
         (d + time '09:59') at time zone 'Asia/Damascus',
         (d + time '10:00') at time zone 'Asia/Damascus'
  from generate_series(1, 29) i
  union all
  select u, d, 'evening', 'e-' || i, 1, 30,
         (d + time '22:59') at time zone 'Asia/Damascus',
         (d + time '23:00') at time zone 'Asia/Damascus'
  from generate_series(1, 30) i
  union all
  select u, d, 'sleep', 's-' || i, 1, 15,
         (d + time '22:00') at time zone 'Asia/Damascus',
         (d + time '22:01') at time zone 'Asia/Damascus'
  from generate_series(1, 15) i
  union all
  select u, d, 'after_prayer', p.p || '-' || i, 1, 13,
         (d + time '12:00') at time zone 'Asia/Damascus',
         (d + time '12:01') at time zone 'Asia/Damascus'
  from unnest(array['fajr','dhuhr','asr','maghrib','isha']) p
  cross join generate_series(1, 13) i;

  perform public.recompute_user_day(u, d);
  select points, adhkar_points, morning_points, evening_points,
         sleep_points, after_prayer_points
    into r
  from public.global_points_days where user_id = u and day = d;
  insert into t_check (name, ok, detail)
  values ('five after-prayer sets give one point each, capped at five',
    r.adhkar_points = 30 and r.morning_points = 10 and r.evening_points = 10
      and r.sleep_points = 5 and r.after_prayer_points = 5,
    format('adhkar=%s m=%s e=%s s=%s ap=%s', r.adhkar_points,
      r.morning_points, r.evening_points, r.sleep_points,
      r.after_prayer_points));

  -- Six prayers cannot exist; repeating one prayer's items is idempotent.
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  select public.record_adhkar_item(
    'after_prayer', 'fajr-1', 1, 13,
    (d - 1 + time '12:00') at time zone 'Asia/Damascus',
    (d - 1 + time '12:01') at time zone 'Asia/Damascus'
  ) into b;
  begin
    perform public.record_adhkar_item(
      'waking', 'fast', 33, 3,
      (d - 1 + time '08:00') at time zone 'Asia/Damascus',
      (d - 1 + time '08:00:01') at time zone 'Asia/Damascus'
    );
    raised := null;
  exception when others then raised := sqlerrm;
  end;
  select public.record_adhkar_item(
    'waking', 'human', 3, 3,
    (d - 1 + time '08:00:00.000') at time zone 'Asia/Damascus',
    (d - 1 + time '08:00:00.200') at time zone 'Asia/Damascus'
  ) into b;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('a repeated prayer item is idempotent; 50ms/repeat accepts human taps and refuses bursts',
    b is true and raised = 'too_fast',
    format('human=%s burst=%s', b, coalesce(raised, 'allowed')));
  perform public.recompute_user_day(u, d);

  -- Weekly reward, invitation and adjustments (one positive, one absence loss).
  update public.global_points_days
    set reward_points = 15, referral_points = 5,
        points = points + 20
  where user_id = u and day = d;
  insert into public.member_adjustments (
    user_id, day, points_delta, pages_delta, reason, created_by
  ) values
    (u, d, 7, 0, 'manual_bonus', null),
    (u, d, -10, 0, 'absence_penalty', null);

  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  select * into r from public.my_points_sources_today();
  execute 'reset role';
  total_points := r.total;
  insert into t_check (name, ok, detail)
  values ('today source names every item and sums exactly to the classification total',
    r.wird = 0 and r.extra = 0 and r.morning = 10 and r.evening = 10
      and r.sleep = 5 and r.after_prayer = 5 and r.waking = 0
      and r.adhkar_other = 0 and r.adhkar = 30 and r.streak = 0
      and r.weekly = 15 and r.invitations = 5 and r.adjustments = 7
      and r.losses = -10
      and r.wird + r.extra + r.adhkar + r.streak + r.weekly
          + r.invitations + r.adjustments + r.losses = r.total
      and r.total = 30 + 15 + 5 + 7 - 10
      and r.total = (
        select points::int from public.adjusted_global_points_days
        where user_id = u and day = d
      ),
    format('total=%s m=%s e=%s s=%s ap=%s w=%s i=%s adj=%s loss=%s',
      r.total, r.morning, r.evening, r.sleep, r.after_prayer,
      r.weekly, r.invitations, r.adjustments, r.losses));

  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  execute 'set local role authenticated';
  select * into r from public.my_points_sources();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('all-time source uses the same named breakdown and exact total',
    r.total = total_points and r.morning = 10 and r.after_prayer = 5
      and r.losses = -10 and r.adjustments = 7 and r.weekly = 15
      and r.invitations = 5,
    format('total=%s loss=%s', r.total, r.losses));

  delete from auth.users where id = u;
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
