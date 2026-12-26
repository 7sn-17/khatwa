-- Adhkar consistency in Statistics — all dhikr categories except du'a.
--
-- Proves:
--   * only a fully completed canonical category on a Damascus day counts;
--   * a day with one missing item is not "completed" and breaks the streak;
--   * today-incomplete keeps a live streak through yesterday, while a missed
--     yesterday resets it to zero;
--   * total completed days keep counting older isolated days;
--   * another member sees only their own numbers, and a fresh member gets 0.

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
  r record;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'adhkar-stats-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"ألف"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'adhkar-stats-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"باء"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'adhkar-stats-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جيم"}', now(), now());

  -- ua morning: complete today, yesterday and day-2; day-3 has 28 of 29; day-6
  -- is an older complete day (counts in total, not in the live streak).
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  select ua, d, 'morning', 'm-' || i, 1, 29,
         now() - interval '10 days', now() - interval '10 days'
  from (values (today), (today - 1), (today - 2), (today - 6)) as days(d)
  cross join generate_series(1, 29) as i;

  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  select ua, today - 3, 'morning', 'm-' || i, 1, 29,
         now() - interval '10 days', now() - interval '10 days'
  from generate_series(1, 28) as i;

  -- ua evening: complete yesterday, day-2, day-4 and day-5; today is 29 of 30.
  -- The live streak is yesterday + day-2 (=2); day-4/day-5 are besides the gap.
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  select ua, d, 'evening', 'e-' || i, 1, 30,
         now() - interval '10 days', now() - interval '10 days'
  from (values (today - 1), (today - 2), (today - 4), (today - 5)) as days(d)
  cross join generate_series(1, 30) as i;

  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  select ua, today, 'evening', 'e-' || i, 1, 30,
         now() - interval '10 days', now() - interval '10 days'
  from generate_series(1, 29) as i;

  -- uc: morning complete only on day-2 (yesterday/today missing -> streak 0);
  -- evening complete today only (streak 1).
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  select uc, today - 2, 'morning', 'm-' || i, 1, 29,
         now() - interval '10 days', now() - interval '10 days'
  from generate_series(1, 29) as i;

  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  select uc, today, 'evening', 'e-' || i, 1, 30,
         now() - interval '10 days', now() - interval '10 days'
  from generate_series(1, 30) as i;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select * into r from public.my_adhkar_stats();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('ua: morning 3/4, evening 2/4, other categories 0/0',
    r.morning_streak = 3 and r.morning_days = 4
      and r.evening_streak = 2 and r.evening_days = 4
      and r.sleep_streak = 0 and r.sleep_days = 0
      and r.after_prayer_streak = 0 and r.after_prayer_days = 0
      and r.waking_streak = 0 and r.waking_days = 0,
    format('m=%s/%s e=%s/%s s=%s/%s ap=%s/%s w=%s/%s',
      r.morning_streak, r.morning_days, r.evening_streak, r.evening_days,
      r.sleep_streak, r.sleep_days, r.after_prayer_streak, r.after_prayer_days,
      r.waking_streak, r.waking_days));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select * into r from public.my_adhkar_stats();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('a fresh member gets zeros, never another member''s numbers',
    r.morning_streak = 0 and r.morning_days = 0
      and r.evening_streak = 0 and r.evening_days = 0
      and r.sleep_streak = 0 and r.sleep_days = 0
      and r.after_prayer_streak = 0 and r.after_prayer_days = 0
      and r.waking_streak = 0 and r.waking_days = 0,
    format('m=%s/%s e=%s/%s s=%s/%s ap=%s/%s w=%s/%s',
      r.morning_streak, r.morning_days, r.evening_streak, r.evening_days,
      r.sleep_streak, r.sleep_days, r.after_prayer_streak, r.after_prayer_days,
      r.waking_streak, r.waking_days));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  select * into r from public.my_adhkar_stats();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('a missed yesterday resets morning to 0; evening done today is 1',
    r.morning_streak = 0 and r.morning_days = 1
      and r.evening_streak = 1 and r.evening_days = 1,
    format('m=%s/%s e=%s/%s',
      r.morning_streak, r.morning_days, r.evening_streak, r.evening_days));

  -- All other dhikr categories: sleep complete today (streak 1), after_prayer
  -- complete yesterday but not today (live streak 1, total 1), waking complete
  -- today (1/1). Duas are ignored even when fully recorded.
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  select ub, today, 'sleep', 'sl-' || i, 1, 15,
         now() - interval '10 days', now() - interval '10 days'
  from generate_series(1, 15) as i;
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  select ub, today - 1, 'after_prayer', 'ap-' || i, 1, 13,
         now() - interval '10 days', now() - interval '10 days'
  from generate_series(1, 13) as i;
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  select ub, today, 'waking', 'w-' || i, 1, 3,
         now() - interval '10 days', now() - interval '10 days'
  from generate_series(1, 3) as i;
  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  select ub, today, 'duas', 'd-' || i, 1, 2,
         now() - interval '10 days', now() - interval '10 days'
  from generate_series(1, 2) as i;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select * into r from public.my_adhkar_stats();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('sleep, after-prayer and waking are included; duas are not a column',
    r.sleep_streak = 1 and r.sleep_days = 1
      and r.after_prayer_streak = 1 and r.after_prayer_days = 1
      and r.waking_streak = 1 and r.waking_days = 1
      and r.morning_streak = 0 and r.morning_days = 0,
    format('s=%s/%s ap=%s/%s w=%s/%s',
      r.sleep_streak, r.sleep_days, r.after_prayer_streak, r.after_prayer_days,
      r.waking_streak, r.waking_days));

  -- Cleanup.
  delete from auth.users where id in (ua, ub, uc);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
