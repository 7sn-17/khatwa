-- 2027-01-01 — Adhkar are counted once per agreed time window, not per
-- calendar day / midnight.
--
-- * Sleep and Isha after-prayer cross midnight; their window anchor is the
--   day the window started, and they stay complete until Fajr.
-- * Waking is Fajr–09:00, morning Fajr–18:00 (shown after waking), evening
--   18:00–next Fajr, sleep Isha–next Fajr.
-- * Each after-prayer set is prayer→next prayer (Isha→next Fajr); pre-prayer
--   readings never count for that prayer, and each prayer can score once.
-- * The same Damascus prayer helpers the app already uses for Fajr/Asr now
--   cover sunrise, Dhuhr, Maghrib and Isha.

create or replace function public.damascus_sunrise_hour(p_day date)
returns double precision
language plpgsql immutable
as $fn$
declare
  latitude constant double precision := 33.5138;
  longitude constant double precision := 36.2765;
  jd double precision := public.damascus_julian_day(p_day) - longitude / 360;
  t double precision := 6.0;
  nxt double precision;
  i integer;
begin
  for i in 1..3 loop
    nxt := public.damascus_angle_time(jd, latitude, 0.833, t, -1);
    if nxt is not null then t := nxt; end if;
  end loop;
  return public.damascus_fix24(t);
end;
$fn$;

create or replace function public.damascus_dhuhr_hour(p_day date)
returns double precision
language plpgsql immutable
as $fn$
declare
  longitude constant double precision := 36.2765;
  jd double precision := public.damascus_julian_day(p_day) - longitude / 360;
  t double precision := 12.0;
  nxt double precision;
  i integer;
begin
  for i in 1..3 loop
    nxt := public.damascus_midday(jd, t);
    if nxt is not null then t := nxt; end if;
  end loop;
  return public.damascus_fix24(t);
end;
$fn$;

create or replace function public.damascus_maghrib_hour(p_day date)
returns double precision
language plpgsql immutable
as $fn$
declare
  latitude constant double precision := 33.5138;
  longitude constant double precision := 36.2765;
  jd double precision := public.damascus_julian_day(p_day) - longitude / 360;
  t double precision := 18.0;
  nxt double precision;
  i integer;
begin
  for i in 1..3 loop
    nxt := public.damascus_angle_time(jd, latitude, 0.833, t, 1);
    if nxt is not null then t := nxt; end if;
  end loop;
  return public.damascus_fix24(t);
end;
$fn$;

create or replace function public.damascus_isha_hour(p_day date)
returns double precision
language plpgsql immutable
as $fn$
declare
  latitude constant double precision := 33.5138;
  longitude constant double precision := 36.2765;
  jd double precision := public.damascus_julian_day(p_day) - longitude / 360;
  t double precision := 18.0;
  nxt double precision;
  i integer;
begin
  for i in 1..3 loop
    nxt := public.damascus_angle_time(jd, latitude, 17, t, 1);
    if nxt is not null then t := nxt; end if;
  end loop;
  return public.damascus_fix24(t);
end;
$fn$;

-- Local Damascus wall-clock instant for a prayer hour on a day.
create or replace function public.damascus_hour_ts(
  p_day date,
  p_hour double precision
)
returns timestamptz
language sql
stable
set search_path = ''
as $fn$
  select (p_day + (p_hour * interval '1 hour')) at time zone 'Asia/Damascus';
$fn$;

-- The logical adhkar window containing p_at for a category (and prayer for
-- after_prayer): window_key, anchor day (date the window started) and prayer.
-- No row means the reading is outside the agreed window (except legacy
-- unprefixed after-prayer rows, which have no window).
create or replace function public.adhkar_window_for(
  p_category text,
  p_item_id text,
  p_at timestamptz
)
returns table (window_key text, window_day date, prayer_key text)
language plpgsql
stable
set search_path = ''
as $fn$
declare
  ld date;
  fajr_ts timestamptz;
  isha_ts timestamptz;
  dhuhr_ts timestamptz;
  asr_ts timestamptz;
  maghrib_ts timestamptz;
  nine_ts timestamptz;
  eighteen_ts timestamptz;
  next_fajr_ts timestamptz;
  prev_eighteen_ts timestamptz;
  pray text;
begin
  if p_at is null then return; end if;
  ld := (p_at at time zone 'Asia/Damascus')::date;
  fajr_ts := public.damascus_hour_ts(ld, public.damascus_fajr_hour(ld));
  isha_ts := public.damascus_hour_ts(ld, public.damascus_isha_hour(ld));
  dhuhr_ts := public.damascus_hour_ts(ld, public.damascus_dhuhr_hour(ld));
  asr_ts := public.damascus_hour_ts(ld, public.damascus_asr_hour(ld));
  maghrib_ts := public.damascus_hour_ts(
    ld, public.damascus_maghrib_hour(ld)
  );
  nine_ts := (ld + time '09:00') at time zone 'Asia/Damascus';
  eighteen_ts := (ld + time '18:00') at time zone 'Asia/Damascus';
  prev_eighteen_ts := (ld - 1 + time '18:00') at time zone 'Asia/Damascus';
  next_fajr_ts := public.damascus_hour_ts(
    ld + 1, public.damascus_fajr_hour(ld + 1)
  );

  if p_category = 'waking' then
    if p_at >= fajr_ts and p_at < nine_ts then
      window_key := 'waking:' || to_char(ld, 'YYYY-MM-DD');
      window_day := ld;
      return next;
    end if;
  elsif p_category = 'morning' then
    if p_at >= fajr_ts and p_at < eighteen_ts then
      window_key := 'morning:' || to_char(ld, 'YYYY-MM-DD');
      window_day := ld;
      return next;
    end if;
  elsif p_category = 'evening' then
    if p_at >= eighteen_ts then
      window_key := 'evening:' || to_char(ld, 'YYYY-MM-DD');
      window_day := ld;
      return next;
    elsif p_at < fajr_ts then
      window_key := 'evening:' || to_char(ld - 1, 'YYYY-MM-DD');
      window_day := ld - 1;
      return next;
    end if;
  elsif p_category = 'sleep' then
    if p_at >= isha_ts then
      window_key := 'sleep:' || to_char(ld, 'YYYY-MM-DD');
      window_day := ld;
      return next;
    elsif p_at < fajr_ts then
      window_key := 'sleep:' || to_char(ld - 1, 'YYYY-MM-DD');
      window_day := ld - 1;
      return next;
    end if;
  elsif p_category = 'after_prayer' then
    if p_item_id is null or position(':' in p_item_id) = 0 then
      return;
    end if;
    pray := split_part(p_item_id, ':', 1);
    if pray not in ('fajr', 'dhuhr', 'asr', 'maghrib', 'isha') then
      return;
    end if;
    if pray = 'fajr' and p_at >= fajr_ts and p_at < dhuhr_ts then
      window_key := 'after_prayer:fajr:' || to_char(ld, 'YYYY-MM-DD');
      window_day := ld;
      prayer_key := 'fajr';
      return next;
    elsif pray = 'dhuhr' and p_at >= dhuhr_ts and p_at < asr_ts then
      window_key := 'after_prayer:dhuhr:' || to_char(ld, 'YYYY-MM-DD');
      window_day := ld;
      prayer_key := 'dhuhr';
      return next;
    elsif pray = 'asr' and p_at >= asr_ts and p_at < maghrib_ts then
      window_key := 'after_prayer:asr:' || to_char(ld, 'YYYY-MM-DD');
      window_day := ld;
      prayer_key := 'asr';
      return next;
    elsif pray = 'maghrib' and p_at >= maghrib_ts and p_at < isha_ts then
      window_key := 'after_prayer:maghrib:' || to_char(ld, 'YYYY-MM-DD');
      window_day := ld;
      prayer_key := 'maghrib';
      return next;
    elsif pray = 'isha' then
      if p_at >= isha_ts then
        window_key := 'after_prayer:isha:' || to_char(ld, 'YYYY-MM-DD');
        window_day := ld;
        prayer_key := 'isha';
        return next;
      elsif p_at < fajr_ts and p_at >= prev_eighteen_ts then
        window_key := 'after_prayer:isha:' || to_char(ld - 1, 'YYYY-MM-DD');
        window_day := ld - 1;
        prayer_key := 'isha';
        return next;
      end if;
    end if;
  end if;
end;
$fn$;

revoke all on function public.damascus_sunrise_hour(date)
  from public, anon, authenticated;
revoke all on function public.damascus_dhuhr_hour(date)
  from public, anon, authenticated;
revoke all on function public.damascus_maghrib_hour(date)
  from public, anon, authenticated;
revoke all on function public.damascus_isha_hour(date)
  from public, anon, authenticated;
revoke all on function public.damascus_hour_ts(date, double precision)
  from public, anon, authenticated;
revoke all on function public.adhkar_window_for(text, text, timestamptz)
  from public, anon, authenticated;

alter table public.adhkar_item_completions
  add column if not exists window_key text;

create index if not exists adhkar_item_completions_window_idx
  on public.adhkar_item_completions (user_id, window_key, category);

-- Backfill only rows whose completion already maps to the same anchor day;
-- historical rows stored after midnight under the next day stay legacy day
-- facts (no data rewrite / no double counting).
do $backfill$
declare
  r record;
  w record;
begin
  for r in
    select user_id, day, category, item_id, completed_at
    from public.adhkar_item_completions
    where window_key is null
      and category in (
        'waking', 'morning', 'evening', 'sleep', 'after_prayer'
      )
  loop
    select * into w
    from public.adhkar_window_for(r.category, r.item_id, r.completed_at)
    limit 1;
    if w.window_key is not null and w.window_day = r.day then
      update public.adhkar_item_completions c
      set window_key = w.window_key
      where c.user_id = r.user_id
        and c.day = r.day
        and c.category = r.category
        and c.item_id = r.item_id;
    end if;
  end loop;
end;
$backfill$;

create or replace function public.record_adhkar_item(
  p_category text,
  p_item_id text,
  p_repeat integer,
  p_total_items integer,
  p_started_at timestamptz,
  p_completed_at timestamptz default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  started_at timestamptz := p_started_at;
  completed_at timestamptz := coalesce(p_completed_at, now());
  v_day date;
  v_done integer;
  v_total integer;
  v_expected integer;
  v_window_key text;
  v_window_day date;
  v_window record;
  inserted integer := 0;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_category is null or p_category not in (
    'morning', 'evening', 'sleep', 'after_prayer', 'waking', 'duas'
  ) then
    raise exception 'invalid_category' using errcode = '22023';
  end if;
  if p_item_id is null or char_length(btrim(p_item_id)) not between 1 and 120 then
    raise exception 'invalid_item' using errcode = '22023';
  end if;
  if p_repeat is null or p_repeat not between 1 and 200 then
    raise exception 'invalid_repeat' using errcode = '22023';
  end if;
  if p_total_items is null or p_total_items not between 1 and 200 then
    raise exception 'invalid_total' using errcode = '22023';
  end if;

  completed_at := public.offline_client_time(p_completed_at);
  if completed_at < now() - interval '7 days' then
    raise exception 'too_old' using errcode = 'P0001';
  end if;
  if started_at is null or started_at > completed_at then
    started_at := completed_at;
  end if;
  -- A client-supplied start older than the offline window cannot be used to
  -- defeat the human-speed check.
  if started_at < completed_at - interval '7 days' then
    started_at := completed_at;
  end if;

  if p_repeat > 1
     and completed_at - started_at < ((p_repeat - 1) * interval '50 milliseconds') then
    raise exception 'too_fast' using errcode = 'P0001';
  end if;

  v_expected := public.adhkar_category_total(p_category);
  v_total := coalesce(v_expected, p_total_items);

  if p_category = 'after_prayer' and btrim(p_item_id) not like '%:%' then
    -- Legacy unprefixed after-prayer rows keep day storage.
    v_day := (completed_at at time zone 'Asia/Damascus')::date;
    v_window_key := null;
  elsif p_category in (
    'morning', 'evening', 'sleep', 'waking', 'after_prayer'
  ) then
    select * into v_window
    from public.adhkar_window_for(p_category, btrim(p_item_id), completed_at)
    limit 1;
    if v_window.window_day is null then
      -- Outside this group's agreed window: reading is not counted.
      return false;
    end if;
    v_day := v_window.window_day;
    v_window_key := v_window.window_key;
  else
    v_day := (completed_at at time zone 'Asia/Damascus')::date;
    v_window_key := null;
  end if;

  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at, window_key
  )
  values (
    me, v_day, p_category, btrim(p_item_id), p_repeat, v_total,
    started_at, completed_at, v_window_key
  )
  on conflict (user_id, day, category, item_id) do nothing;
  get diagnostics inserted = row_count;

  if inserted > 0
     and p_category in ('morning', 'evening', 'sleep', 'after_prayer') then
    if p_category = 'after_prayer' and btrim(p_item_id) like '%:%' then
      -- Per-prayer sets: each prayer's 13-item set is one window anchored to
      -- the day its prayer entered; completing it triggers that day's points.
      select count(distinct split_part(c.item_id, ':', 2))::int into v_done
      from public.adhkar_item_completions c
      where c.user_id = me and c.day = v_day and c.category = 'after_prayer'
        and split_part(c.item_id, ':', 1) = split_part(btrim(p_item_id), ':', 1);
      v_total := 13;
    else
      select count(*)::int, max(c.total_items)::int
        into v_done, v_total
      from public.adhkar_item_completions c
      where c.user_id = me and c.day = v_day and c.category = p_category;
    end if;
    if v_done >= v_total or v_done = ((v_total + 1) / 2) then
      perform public.recompute_user_day(me, v_day);
      -- A late offline adhkar completion for an earlier window changes that
      -- day's final places; refresh its snapshot for movement arrows.
      if v_day < (now() at time zone 'Asia/Damascus')::date then
        perform public.snapshot_ranking_places(v_day);
      end if;
    end if;
  end if;
  return inserted > 0;
end;
$fn$;
revoke all on function public.record_adhkar_item(text, text, integer, integer, timestamptz, timestamptz)
  from public, anon;
grant execute on function public.record_adhkar_item(text, text, integer, integer, timestamptz, timestamptz)
  to authenticated;

create or replace function public.recompute_user_day(p_user uuid, p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  today date := (now() at time zone 'Asia/Damascus')::date;
  wird_done boolean := false;
  frozen_only boolean := false;
  finish_at timestamptz;
  canonical_group uuid;
  finish_rank integer;
  cycle uuid;
  wird_pages_distinct integer := 0;
  billable_wird_pages integer := 0;
  backlog_pages_distinct integer := 0;
  backlog_points_value integer := 0;
  extra_pages_distinct integer := 0;
  counted_pages integer := 0;
  wird_points_value integer := 0;
  extra_points_value integer := 0;
  adhkar_points_value integer := 0;
  streak_points_value integer := 0;
  reward_points_value integer := 0;
  referral_points_value integer := 0;
  daily_total integer := 0;
  total_value integer := 0;
  streak_value integer := 0;
  fajr_hour double precision;
  asr_hour double precision;
  rec record;
  cat_done integer;
  cat_total integer;
  half_at timestamptz;
  complete_at timestamptz;
  half_local time;
  complete_local time;
  morning_points integer := 0;
  evening_points integer := 0;
  morning_start_ts timestamptz;
  morning_end_ts timestamptz;
  evening_start_ts timestamptz;
  evening_end_ts timestamptz;
  sleep_points_value integer := 0;
  after_prayer_points_value integer := 0;
  waking_points_value integer := 0;
  extra_group_points integer := 0;
begin
  if p_user is null or p_day is null then
    return;
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    return;
  end if;

  select up.cycle_id into cycle
  from public.ensure_user_progress(p_user) up;

  select
    bool_or(a.status = 'completed'),
    bool_or(a.status = 'frozen'),
    min(a.completed_at) filter (where a.status = 'completed')
  into wird_done, frozen_only, finish_at
  from public.daily_assignments a
  left join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id
  where a.user_id = p_user and a.assignment_date = p_day
    and (a.group_id is null or (m.user_id is not null and not m.is_banned));

  wird_done := coalesce(wird_done, false);
  frozen_only := coalesce(frozen_only, false) and not wird_done;

  select a.group_id into canonical_group
  from public.daily_assignments a
  left join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id
  where a.user_id = p_user and a.assignment_date = p_day
    and (a.group_id is null or (m.user_id is not null and not m.is_banned))
  order by (a.status = 'completed') desc, a.completed_at nulls last,
           a.group_id nulls last
  limit 1;

  if not frozen_only then
    select count(distinct pr.page)
    into wird_pages_distinct
    from public.page_reads pr
    join public.daily_assignments a
      on a.user_id = pr.user_id
     and a.assignment_date = pr.day
     and pr.cycle_id = cycle
     and pr.page between
       least(a.start_page, coalesce(a.start_pointer + 1, a.start_page))
       and a.end_page
     and (
       a.status = 'completed'
       or (a.status = 'pending' and pr.is_live)
     )
    left join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id
    where pr.user_id = p_user
      and pr.day = p_day
      and (a.group_id is null or (m.user_id is not null and not m.is_banned));

    -- Billable pages for points: today's due portion (or the member's own
    -- next pages when ahead), never backlog/late pages. Backlog pages still
    -- count in the pages total above, but earn no page points (2026-12-28).
    select count(distinct pr.page)
    into billable_wird_pages
    from public.page_reads pr
    join public.daily_assignments a
      on a.user_id = pr.user_id
     and a.assignment_date = pr.day
     and pr.cycle_id = cycle
     and pr.page between greatest(
       coalesce(
         a.due_start_page,
         least(a.start_page, coalesce(a.start_pointer + 1, a.start_page))
       ),
       least(a.start_page, coalesce(a.start_pointer + 1, a.start_page))
     ) and a.end_page
     and (
       a.status = 'completed'
       or (a.status = 'pending' and pr.is_live)
     )
    left join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id
    where pr.user_id = p_user
      and pr.day = p_day
      and (a.group_id is null or (m.user_id is not null and not m.is_banned));

    -- Backlog pages (before the due pointer): every two completed backlog
    -- pages earn one point today; an odd leftover page waits for another
    -- backlog page on the same day (never half a point, never lost across
    -- days).
    backlog_pages_distinct := greatest(wird_pages_distinct - billable_wird_pages, 0);
    backlog_points_value := backlog_pages_distinct / 2;

    select count(*)::int
    into extra_pages_distinct
    from (
      select pr.page
      from public.page_reads pr
      join public.bids b
        on b.user_id = pr.user_id
       and b.day = pr.day
       and b.status = 'completed'
      join public.daily_assignments a
        on a.id = b.assignment_id and a.status = 'completed'
      where pr.user_id = p_user
        and pr.day = p_day
        and pr.cycle_id = cycle
        and pr.page between b.bid_start_page and b.bid_end_page
        and not exists (
          select 1
          from public.page_reads pr2
          join public.daily_assignments a2
            on a2.user_id = pr2.user_id
           and a2.assignment_date = pr2.day
           and a2.status = 'completed'
          where pr2.user_id = p_user
            and pr2.day = p_day
            and pr2.cycle_id = cycle
            and pr2.page = pr.page
            and pr2.page between
              least(a2.start_page, coalesce(a2.start_pointer + 1, a2.start_page))
              and a2.end_page
        )
      union
      select pr.page
      from public.page_reads pr
      join public.daily_assignments a
        on a.user_id = pr.user_id
       and a.assignment_date = pr.day
       and pr.cycle_id = cycle
      where pr.user_id = p_user
        and pr.day = p_day
        and pr.is_live
        and not exists (
          select 1
          from public.daily_assignments a2
          where a2.user_id = pr.user_id
            and a2.assignment_date = pr.day
            and a2.status in ('pending', 'completed')
            and pr.page between
              least(a2.start_page, coalesce(a2.start_pointer + 1, a2.start_page))
              and a2.end_page
        )
    ) x;

    if wird_done then
      extra_points_value := extra_pages_distinct;
    end if;

    counted_pages := wird_pages_distinct + extra_pages_distinct;
    wird_points_value := least(2 * least(billable_wird_pages, 20), 40);

    if wird_done then
      select coalesce(up.personal_streak, 0)::int into streak_value
      from public.ensure_user_progress(p_user) up;
      streak_points_value := ceil(
        sqrt(greatest(streak_value, 1)::double precision)
      )::int;
    end if;

    fajr_hour := public.damascus_fajr_hour(p_day);
    asr_hour := public.damascus_asr_hour(p_day);
    morning_start_ts := public.damascus_hour_ts(p_day, fajr_hour);
    morning_end_ts := (p_day + time '18:00') at time zone 'Asia/Damascus';
    evening_start_ts := morning_end_ts;
    evening_end_ts := public.damascus_hour_ts(
      p_day + 1, public.damascus_fajr_hour(p_day + 1)
    );

    for rec in
      select
        c.category,
        count(*)::int as done,
        max(c.total_items)::int as total,
        max(c.completed_at) as last_done,
        (array_agg(c.completed_at order by c.completed_at, c.item_id))[
          ((max(c.total_items) + 1) / 2)::int
        ] as half_at
      from public.adhkar_item_completions c
      where c.user_id = p_user and c.day = p_day
      group by c.category
    loop
      cat_done := rec.done;
      cat_total := rec.total;
      half_at := rec.half_at;
      complete_at := case when cat_done >= cat_total then rec.last_done end;

      if rec.category = 'morning' then
        if complete_at is not null
           and complete_at >= morning_start_ts
           and complete_at < morning_end_ts then
          morning_points := 10;
        elsif half_at is not null
           and half_at >= morning_start_ts
           and half_at < morning_end_ts then
          morning_points := greatest(morning_points, 5);
        end if;
      elsif rec.category = 'evening' then
        if complete_at is not null
           and complete_at >= evening_start_ts
           and complete_at < evening_end_ts then
          evening_points := 10;
        elsif half_at is not null
           and half_at >= evening_start_ts
           and half_at < evening_end_ts then
          evening_points := greatest(evening_points, 5);
        end if;
      elsif rec.category = 'sleep'
            and cat_done >= cat_total then
        sleep_points_value := 5;
      end if;
    end loop;

    -- After-prayer adhkar: one point per prayer whose 13-item set is
    -- complete (max five prayers a day). Legacy unprefixed completions from
    -- older builds keep their old one-time 5-point credit.
    select least(count(*), 5)::int into after_prayer_points_value
    from (
      select split_part(c.item_id, ':', 1) as prayer
      from public.adhkar_item_completions c
      where c.user_id = p_user and c.day = p_day
        and c.category = 'after_prayer'
        and split_part(c.item_id, ':', 1) in
          ('fajr', 'dhuhr', 'asr', 'maghrib', 'isha')
        and c.item_id like '%:%'
      group by split_part(c.item_id, ':', 1)
      having count(distinct split_part(c.item_id, ':', 2)) >= 13
    ) completed_prayers;
    if exists (
      select 1
      from public.adhkar_item_completions c
      where c.user_id = p_user and c.day = p_day
        and c.category = 'after_prayer'
        and c.item_id not like '%:%'
      group by c.category
      having count(distinct c.item_id) >= max(c.total_items)
    ) then
      after_prayer_points_value := 5;
    end if;
    extra_group_points := sleep_points_value + after_prayer_points_value;

    adhkar_points_value := least(
      morning_points + evening_points + extra_group_points, 30
    );
  end if;

  select coalesce(sum(w.points), 0)::int into reward_points_value
  from public.weekly_bonuses w
  where w.user_id = p_user and w.week_start + 6 = p_day;
  reward_points_value := reward_points_value + coalesce((
    select sum(k.points)::int from public.khatmah_bonuses k
    where k.user_id = p_user and k.day = p_day
  ), 0);

  select coalesce(sum(l.total_points), 0)::int into referral_points_value
  from public.points_ledger l
  where l.user_id = p_user and l.day = p_day and l.source = 'referral';

  daily_total := wird_points_value + backlog_points_value + extra_points_value
    + adhkar_points_value + streak_points_value + reward_points_value;
  total_value := daily_total + referral_points_value;

  delete from public.leaderboard_days d
  where d.user_id = p_user and d.day = p_day;

  if wird_done and canonical_group is not null then
    select count(*)::int + 1 into finish_rank
    from public.daily_assignments a
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    where a.group_id = canonical_group
      and a.assignment_date = p_day
      and a.status = 'completed'
      and a.completed_at < coalesce(finish_at, now());

    insert into public.leaderboard_days (
      group_id, day, user_id, pages_read, pages_points, speed_points,
      bonus_points, total_points, finish_rank, finished_at, bid_pages
    )
    select
      a.group_id, p_day, p_user, counted_pages,
      wird_points_value + extra_points_value, 0, reward_points_value,
      daily_total,
      (
        select count(*)::int + 1
        from public.daily_assignments a2
        join public.group_members m2
          on m2.group_id = a2.group_id and m2.user_id = a2.user_id
         and not m2.is_banned
        where a2.group_id = a.group_id
          and a2.assignment_date = p_day
          and a2.status = 'completed'
          and a2.completed_at < coalesce(a.completed_at, now())
      ),
      a.completed_at,
      coalesce((
        select sum(b.extra_pages)::int from public.bids b
        where b.assignment_id = a.id and b.status = 'completed'
      ), 0)
    from public.daily_assignments a
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    where a.user_id = p_user and a.assignment_date = p_day
      and a.status = 'completed'
      and a.group_id = canonical_group
    limit 1
    on conflict (group_id, day, user_id) do update
      set pages_read = excluded.pages_read,
          pages_points = excluded.pages_points,
          speed_points = excluded.speed_points,
          bonus_points = excluded.bonus_points,
          total_points = excluded.total_points,
          finish_rank = excluded.finish_rank,
          finished_at = excluded.finished_at,
          bid_pages = excluded.bid_pages;
  end if;

  delete from public.points_ledger l
  where l.user_id = p_user and l.day = p_day and l.source = 'daily';

  if daily_total > 0 or counted_pages > 0 or adhkar_points_value > 0 then
    insert into public.points_ledger (
      user_id, group_id, day, pages_read, pages_points, wird_points,
      backlog_points, bid_points, extra_pages, adhkar_points, streak_points,
      reward_points,
      speed_points, bonus_points, total_points, finish_rank, finished_at,
      source
    )
    values (
      p_user, canonical_group, p_day, counted_pages,
      wird_points_value + backlog_points_value + extra_points_value,
      wird_points_value, backlog_points_value,
      extra_points_value, extra_pages_distinct, adhkar_points_value,
      streak_points_value, reward_points_value,
      0, reward_points_value, daily_total, finish_rank, finish_at, 'daily'
    );
  end if;

  if total_value = 0 and counted_pages = 0 then
    delete from public.global_points_days g
    where g.user_id = p_user and g.day = p_day;
  else
    insert into public.global_points_days (
      user_id, day, points, pages, wird_pages, wird_points, extra_pages,
      extra_points, adhkar_points, streak_points, reward_points,
      referral_points, morning_points, evening_points, sleep_points,
      after_prayer_points, waking_points, backlog_points
    )
    values (
      p_user, p_day, total_value, counted_pages, wird_pages_distinct,
      wird_points_value, extra_pages_distinct, extra_points_value,
      adhkar_points_value, streak_points_value, reward_points_value,
      referral_points_value, morning_points, evening_points,
      sleep_points_value, after_prayer_points_value, waking_points_value,
      backlog_points_value
    )
    on conflict (user_id, day) do update
      set points = excluded.points,
          pages = excluded.pages,
          wird_pages = excluded.wird_pages,
          wird_points = excluded.wird_points,
          extra_pages = excluded.extra_pages,
          extra_points = excluded.extra_points,
          adhkar_points = excluded.adhkar_points,
          streak_points = excluded.streak_points,
          reward_points = excluded.reward_points,
          referral_points = excluded.referral_points,
          morning_points = excluded.morning_points,
          evening_points = excluded.evening_points,
          sleep_points = excluded.sleep_points,
          after_prayer_points = excluded.after_prayer_points,
          waking_points = excluded.waking_points,
          backlog_points = excluded.backlog_points;
  end if;

  perform public.sync_global_totals_counters(p_user);
  perform public.enqueue_freeze_available(p_user);
  perform public.evaluate_user_badges(p_user);
  perform public.evaluate_leader_badge();
end;
$fn$;

drop function if exists public.my_adhkar_stats();

create function public.my_adhkar_stats()
returns table (
  morning_streak integer,
  morning_days integer,
  evening_streak integer,
  evening_days integer,
  sleep_streak integer,
  sleep_days integer,
  after_prayer_streak integer,
  after_prayer_days integer,
  waking_streak integer,
  waking_days integer,
  morning_today boolean,
  evening_today boolean,
  sleep_today boolean,
  after_prayer_today boolean,
  waking_today boolean,
  after_prayer_fajr_today boolean,
  after_prayer_dhuhr_today boolean,
  after_prayer_asr_today boolean,
  after_prayer_maghrib_today boolean,
  after_prayer_isha_today boolean
)
language plpgsql
security definer
set search_path = ''
stable
as $fn$
declare
  me uuid := auth.uid();
  local_now timestamp := now() at time zone 'Asia/Damascus';
  today date := local_now::date;
  before_fajr boolean :=
    extract(epoch from local_now::time)
      < public.damascus_fajr_hour(local_now::date) * 3600;
  night_anchor date := case when before_fajr then today - 1 else today end;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  return query
  with recursive categories(category, ord) as (
    values
      ('morning', 1),
      ('evening', 2),
      ('sleep', 3),
      ('after_prayer', 4),
      ('waking', 5)
  ),
  completed as (
    select c.day, c.category
    from public.adhkar_item_completions c
    join categories cat on cat.category = c.category
    where c.user_id = me
    group by c.day, c.category
    having count(distinct c.item_id) >=
      public.adhkar_category_total(c.category)
  ),
  anchors as (
    select cat.category,
           case
             when exists (
               select 1 from completed cd
               where cd.category = cat.category and cd.day = today
             ) then today
             else today - 1
           end as anchor
    from categories cat
  ),
  walk as (
    select a.category, a.anchor as day, 1 as len
    from anchors a
    where exists (
      select 1 from completed cd
      where cd.category = a.category and cd.day = a.anchor
    )
    union all
    select w.category, w.day - 1, w.len + 1
    from walk w
    join completed cd
      on cd.category = w.category and cd.day = w.day - 1
  ),
  streaks as (
    select category, max(len)::integer as streak
    from walk
    group by category
  ),
  totals as (
    select category, count(*)::integer as days
    from completed
    group by category
  )
  select
    coalesce((select s.streak from streaks s where s.category = 'morning'), 0),
    coalesce((select t.days from totals t where t.category = 'morning'), 0),
    coalesce((select s.streak from streaks s where s.category = 'evening'), 0),
    coalesce((select t.days from totals t where t.category = 'evening'), 0),
    coalesce((select s.streak from streaks s where s.category = 'sleep'), 0),
    coalesce((select t.days from totals t where t.category = 'sleep'), 0),
    coalesce((select s.streak from streaks s where s.category = 'after_prayer'), 0),
    coalesce((select t.days from totals t where t.category = 'after_prayer'), 0),
    coalesce((select s.streak from streaks s where s.category = 'waking'), 0),
    coalesce((select t.days from totals t where t.category = 'waking'), 0),
    exists (select 1 from completed cd where cd.category = 'morning' and cd.day = today),
    exists (select 1 from completed cd where cd.category = 'evening' and cd.day = night_anchor),
    exists (select 1 from completed cd where cd.category = 'sleep' and cd.day = night_anchor),
    exists (select 1 from completed cd where cd.category = 'after_prayer' and cd.day = night_anchor),
    exists (select 1 from completed cd where cd.category = 'waking' and cd.day = today),
    (select count(distinct split_part(c.item_id, ':', 2)) >= 13
      from public.adhkar_item_completions c
      where c.user_id = me and c.day = today and c.category = 'after_prayer'
        and c.item_id like 'fajr:%'),
    (select count(distinct split_part(c.item_id, ':', 2)) >= 13
      from public.adhkar_item_completions c
      where c.user_id = me and c.day = today and c.category = 'after_prayer'
        and c.item_id like 'dhuhr:%'),
    (select count(distinct split_part(c.item_id, ':', 2)) >= 13
      from public.adhkar_item_completions c
      where c.user_id = me and c.day = today and c.category = 'after_prayer'
        and c.item_id like 'asr:%'),
    (select count(distinct split_part(c.item_id, ':', 2)) >= 13
      from public.adhkar_item_completions c
      where c.user_id = me and c.day = today and c.category = 'after_prayer'
        and c.item_id like 'maghrib:%'),
    (select count(distinct split_part(c.item_id, ':', 2)) >= 13
      from public.adhkar_item_completions c
      where c.user_id = me and c.day = night_anchor and c.category = 'after_prayer'
        and c.item_id like 'isha:%');
end;
$fn$;

comment on function public.my_adhkar_stats() is
  'The caller''s own window-based streaks, completed anchors and active-window today flags for every dhikr category except du''a, from real recorded items.';

revoke all on function public.my_adhkar_stats() from public, anon;
grant execute on function public.my_adhkar_stats() to authenticated;
