-- Adhkar windows: once per agreed window (sleep/Isha cross midnight), Fajr
-- starts a new window, after-prayer is prayer→next prayer and five points max.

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
  today date := (now() at time zone 'Asia/Damascus')::date;
  anchor date := today - 2;
  d2 date := today - 3;
  w record;
  n integer;
  ok boolean;
  ok2 boolean;
  x integer;
  pts integer;
  day_pts integer;
  fajr_ts timestamptz;
  dhuhr_ts timestamptz;
  asr_ts timestamptz;
  maghrib_ts timestamptz;
  isha_ts timestamptz;
  night_ts timestamptz;
  after_mid_ts timestamptz;
  fajr_next_ts timestamptz;
  isha_next_ts timestamptz;
  fajr2 timestamptz;
  dhuhr2 timestamptz;
  asr2 timestamptz;
  maghrib2 timestamptz;
  isha2 timestamptz;
  i integer;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (u, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'aw-u@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"نوم"}', now(), now()),
    (v, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'aw-v@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"صلوات"}', now(), now());

  night_ts := (anchor + time '23:50') at time zone 'Asia/Damascus';
  after_mid_ts := (anchor + 1 + time '00:10') at time zone 'Asia/Damascus';
  fajr_ts := public.damascus_hour_ts(anchor, public.damascus_fajr_hour(anchor));
  fajr_next_ts := public.damascus_hour_ts(
    anchor + 1, public.damascus_fajr_hour(anchor + 1)
  );
  isha_next_ts := public.damascus_hour_ts(
    anchor + 1, public.damascus_isha_hour(anchor + 1)
  );

  -- 1. Window boundaries for the fixed groups.
  select * into w from public.adhkar_window_for('sleep', null, night_ts);
  insert into t_check (name, ok, detail)
  values ('sleep 23:50 anchors to its evening date',
    w.window_day = anchor and w.window_key = 'sleep:' || anchor::text,
    coalesce(w.window_key, 'null'));

  select * into w from public.adhkar_window_for('sleep', null, after_mid_ts);
  insert into t_check (name, ok, detail)
  values ('sleep after midnight is the same window until Fajr',
    w.window_day = anchor and w.window_key = 'sleep:' || anchor::text,
    coalesce(w.window_key, 'null'));

  select * into w
  from public.adhkar_window_for('sleep', null, fajr_next_ts + interval '1 minute');
  insert into t_check (name, ok, detail)
  values ('sleep after Fajr has ended; a new night starts after Isha',
    w.window_key is null
      and (select w2.window_day from public.adhkar_window_for(
        'sleep', null, isha_next_ts + interval '1 minute'
      ) w2) = anchor + 1,
    coalesce(w.window_key, 'null'));

  select * into w from public.adhkar_window_for(
    'waking', null, fajr_ts + interval '10 minutes'
  );
  ok := w.window_day = anchor and w.window_key = 'waking:' || anchor::text;
  select * into w from public.adhkar_window_for(
    'waking', null, (anchor + time '08:59') at time zone 'Asia/Damascus'
  );
  ok := ok and w.window_day = anchor;
  select * into w from public.adhkar_window_for(
    'waking', null, (anchor + time '09:00') at time zone 'Asia/Damascus'
  );
  ok := ok and w.window_key is null;
  insert into t_check (name, ok, detail)
  values ('waking is Fajr to 09:00', ok, coalesce(w.window_key, 'null'));

  select * into w from public.adhkar_window_for(
    'morning', null, (anchor + time '09:00') at time zone 'Asia/Damascus'
  );
  ok := w.window_day = anchor and w.window_key = 'morning:' || anchor::text;
  select * into w from public.adhkar_window_for(
    'morning', null, (anchor + time '17:59') at time zone 'Asia/Damascus'
  );
  ok := ok and w.window_day = anchor;
  select * into w from public.adhkar_window_for(
    'morning', null, (anchor + time '18:00') at time zone 'Asia/Damascus'
  );
  ok := ok and w.window_key is null;
  insert into t_check (name, ok, detail)
  values ('morning is Fajr/09:00 to 18:00', ok, coalesce(w.window_key, 'null'));

  select * into w from public.adhkar_window_for(
    'evening', null, (anchor + time '18:01') at time zone 'Asia/Damascus'
  );
  ok := w.window_day = anchor and w.window_key = 'evening:' || anchor::text;
  select * into w from public.adhkar_window_for('evening', null, after_mid_ts);
  ok := ok and w.window_day = anchor;
  select * into w from public.adhkar_window_for(
    'evening', null, fajr_next_ts + interval '1 minute'
  );
  ok := ok and w.window_key is null;
  insert into t_check (name, ok, detail)
  values ('evening 18:00 crosses midnight until Fajr',
    ok, coalesce(w.window_key, 'null'));

  -- 2. After-prayer windows are prayer→next prayer; pre-prayer never counts.
  dhuhr_ts := public.damascus_hour_ts(d2, public.damascus_dhuhr_hour(d2));
  asr_ts := public.damascus_hour_ts(d2, public.damascus_asr_hour(d2));
  maghrib_ts := public.damascus_hour_ts(d2, public.damascus_maghrib_hour(d2));
  isha_ts := public.damascus_hour_ts(d2, public.damascus_isha_hour(d2));
  fajr2 := public.damascus_hour_ts(d2, public.damascus_fajr_hour(d2));

  select * into w
  from public.adhkar_window_for('after_prayer', 'dhuhr:x', dhuhr_ts - interval '1 minute');
  insert into t_check (name, ok, detail)
  values ('after-prayer before its prayer time never counts for that prayer',
    w.window_key is null, coalesce(w.window_key, 'null'));

  select * into w
  from public.adhkar_window_for('after_prayer', 'dhuhr:x', dhuhr_ts + interval '1 minute');
  ok := w.prayer_key = 'dhuhr'
    and w.window_day = d2
    and w.window_key = 'after_prayer:dhuhr:' || d2::text;
  select * into w
  from public.adhkar_window_for('after_prayer', 'dhuhr:x', asr_ts);
  ok := ok and w.window_key is null;
  select * into w
  from public.adhkar_window_for('after_prayer', 'asr:x', asr_ts);
  ok := ok and w.prayer_key = 'asr';
  insert into t_check (name, ok, detail)
  values ('after-prayer ends at the next prayer entry',
    ok, coalesce(w.window_key, 'null'));

  select * into w
  from public.adhkar_window_for('after_prayer', 'maghrib:x',
    isha_ts - interval '1 minute');
  ok := w.prayer_key = 'maghrib';
  select * into w
  from public.adhkar_window_for('after_prayer', 'maghrib:x', isha_ts);
  ok := ok and w.window_key is null;
  select * into w
  from public.adhkar_window_for('after_prayer', 'isha:x', isha_ts);
  ok := ok and w.prayer_key = 'isha' and w.window_day = d2;
  insert into t_check (name, ok, detail)
  values ('Maghrib→Isha and Isha windows overlap independently',
    ok, coalesce(w.window_key, 'null'));

  select * into w
  from public.adhkar_window_for('after_prayer', 'isha:x',
    (d2 + 1 + time '00:10') at time zone 'Asia/Damascus');
  ok := w.prayer_key = 'isha' and w.window_day = d2
    and w.window_key = 'after_prayer:isha:' || d2::text;
  select * into w
  from public.adhkar_window_for(
    'after_prayer', 'isha:x',
    public.damascus_hour_ts(d2 + 1, public.damascus_fajr_hour(d2 + 1))
  );
  ok := ok and w.window_key is null;
  insert into t_check (name, ok, detail)
  values ('after-Isha crosses midnight and ends at Fajr',
    ok, coalesce(w.window_key, 'null'));

  -- 3. Sleep read at 23:50 + 00:10 is one completed window, one point.
  perform set_config('request.jwt.claims',
    json_build_object('sub', u, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  for i in 1..15 loop
    if i <= 7 then
      select public.record_adhkar_item(
        'sleep', 's' || i, 1, 15, night_ts - interval '1 second', night_ts
      ) into ok;
    else
      select public.record_adhkar_item(
        'sleep', 's' || i, 1, 15, after_mid_ts - interval '1 second', after_mid_ts
      ) into ok;
    end if;
    if not ok then
      raise exception 'sleep item % was not accepted', i;
    end if;
  end loop;
  execute 'reset role';
  select count(*)::int into n
  from public.adhkar_item_completions
  where user_id = u and category = 'sleep' and window_key = 'sleep:' || anchor::text;
  select count(*)::int into x
  from public.adhkar_item_completions
  where user_id = u and category = 'sleep' and day = anchor + 1;
  select coalesce(sleep_points, 0) into pts
  from public.global_points_days where user_id = u and day = anchor;
  select count(*)::int into day_pts
  from public.global_points_days where user_id = u and day = anchor + 1;
  insert into t_check (name, ok, detail)
  values ('sleep across midnight is one anchored window with one sleep point',
    n = 15 and x = 0 and pts = 5 and day_pts = 0,
    format('rows=%s nextday=%s points=%s nextdayrows=%s', n, x, pts, day_pts));

  perform set_config('request.jwt.claims',
    json_build_object('sub', u, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select public.record_adhkar_item(
    'sleep', 's1', 1, 15, after_mid_ts - interval '1 second', after_mid_ts
  ) into ok;
  select public.record_adhkar_item(
    'sleep', 's-extra', 1, 15, fajr_next_ts + interval '1 minute',
    fajr_next_ts + interval '2 minutes'
  ) into ok2;
  execute 'reset role';
  select count(*)::int into n
  from public.adhkar_item_completions
  where user_id = u and category = 'sleep';
  insert into t_check (name, ok, detail)
  values ('repeated sleep read is ignored and after Fajr is outside the window',
    coalesce(ok, false) is false and coalesce(ok2, false) is false and n = 15,
    format('dup=%s after=%s rows=%s', ok, ok2, n));

  -- 4. After-prayer: five prayers max, even if the same window is retried.
  perform set_config('request.jwt.claims',
    json_build_object('sub', v, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  for i in 1..13 loop
    select public.record_adhkar_item(
      'after_prayer', 'fajr:i' || i, 1, 13,
      fajr2 + interval '2 minutes', fajr2 + interval '3 minutes'
    ) into ok;
    if not ok then raise exception 'fajr item % failed', i; end if;
  end loop;
  execute 'reset role';
  select count(*)::int into n
  from public.adhkar_item_completions
  where user_id = v and category = 'after_prayer'
    and window_key = 'after_prayer:fajr:' || d2::text;
  select coalesce(after_prayer_points, 0) into pts
  from public.global_points_days where user_id = v and day = d2;
  insert into t_check (name, ok, detail)
  values ('one completed prayer set earns one point in its window',
    n = 13 and pts = 1, format('rows=%s points=%s', n, pts));

  perform set_config('request.jwt.claims',
    json_build_object('sub', v, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select public.record_adhkar_item(
    'after_prayer', 'fajr:i1', 1, 13,
    fajr2 + interval '2 minutes', fajr2 + interval '3 minutes'
  ) into ok;
  select public.record_adhkar_item(
    'after_prayer', 'fajr:pre', 1, 13,
    fajr2 - interval '20 minutes', fajr2 - interval '19 minutes'
  ) into ok2;
  execute 'reset role';
  select count(*)::int into n
  from public.adhkar_item_completions
  where user_id = v and category = 'after_prayer';
  insert into t_check (name, ok, detail)
  values ('pre-prayer and duplicate after-prayer reads are not stored',
    coalesce(ok, false) is false and coalesce(ok2, false) is false and n = 13,
    format('dup=%s pre=%s rows=%s', ok, ok2, n));
  perform set_config('request.jwt.claims',
    json_build_object('sub', v, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';

  -- Daily / Asr / Maghrib / Isha windows complete the five prayers.
  for i in 1..13 loop
    select public.record_adhkar_item(
      'after_prayer', 'dhuhr:i' || i, 1, 13,
      dhuhr_ts + interval '2 minutes', dhuhr_ts + interval '3 minutes'
    ) into ok;
    select public.record_adhkar_item(
      'after_prayer', 'asr:i' || i, 1, 13,
      asr_ts + interval '2 minutes', asr_ts + interval '3 minutes'
    ) into ok;
    select public.record_adhkar_item(
      'after_prayer', 'maghrib:i' || i, 1, 13,
      maghrib_ts + interval '1 minute', maghrib_ts + interval '2 minutes'
    ) into ok;
    if i <= 6 then
      select public.record_adhkar_item(
        'after_prayer', 'isha:i' || i, 1, 13,
        (d2 + time '23:50') at time zone 'Asia/Damascus',
        (d2 + time '23:51') at time zone 'Asia/Damascus'
      ) into ok;
    else
      select public.record_adhkar_item(
        'after_prayer', 'isha:i' || i, 1, 13,
        (d2 + 1 + time '00:10') at time zone 'Asia/Damascus',
        (d2 + 1 + time '00:11') at time zone 'Asia/Damascus'
      ) into ok;
    end if;
  end loop;
  execute 'reset role';
  select coalesce(after_prayer_points, 0) into pts
  from public.global_points_days where user_id = v and day = d2;
  select count(*)::int into n
  from public.adhkar_item_completions
  where user_id = v and category = 'after_prayer'
    and window_key = 'after_prayer:isha:' || d2::text;
  insert into t_check (name, ok, detail)
  values ('five prayer windows give exactly five after-prayer points; Isha spans midnight',
    pts = 5 and n = 13, format('points=%s isha_rows=%s', pts, n));

  -- A sixth attempt inside Isha's already-completed window cannot add points.
  perform set_config('request.jwt.claims',
    json_build_object('sub', v, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  for i in 1..5 loop
    select public.record_adhkar_item(
      'after_prayer', 'isha:extra' || i, 1, 13,
      (d2 + 1 + time '00:20') at time zone 'Asia/Damascus',
      (d2 + 1 + time '00:21') at time zone 'Asia/Damascus'
    ) into ok;
  end loop;
  execute 'reset role';
  select coalesce(after_prayer_points, 0) into pts
  from public.global_points_days where user_id = v and day = d2;
  insert into t_check (name, ok, detail)
  values ('re-counting inside the same prayer window never exceeds five a day',
    pts = 5, format('points=%s', pts));

  delete from auth.users where id in (u, v);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
