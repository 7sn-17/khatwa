-- Ranking V2 — the new points economy, the 30-second page rule, server-side
-- adhkar scoring, and the 3-day invitation confirmation.
--
-- This migration changes the *rule* for days from today forward. Past days are
-- never re-scored: `global_points_days` keeps the numbers it already has, and
-- only its breakdown columns are backfilled for the statistics screen so the
-- five new sources still add up to the stored total.

-- ===========================================================================
-- 1. Columns and tables
-- ===========================================================================

alter table public.global_totals
  add column if not exists active_days integer not null default 0;
alter table public.global_totals
  add column if not exists best_streak integer not null default 0;

alter table public.global_points_days
  add column if not exists wird_pages integer not null default 0,
  add column if not exists wird_points integer not null default 0,
  add column if not exists extra_pages integer not null default 0,
  add column if not exists extra_points integer not null default 0,
  add column if not exists adhkar_points integer not null default 0,
  add column if not exists streak_points integer not null default 0,
  add column if not exists reward_points integer not null default 0,
  add column if not exists referral_points integer not null default 0;

alter table public.points_ledger
  add column if not exists wird_points integer not null default 0,
  add column if not exists extra_pages integer not null default 0,
  add column if not exists adhkar_points integer not null default 0,
  add column if not exists streak_points integer not null default 0,
  add column if not exists reward_points integer not null default 0;

-- One counted page display per member/day/page. `first_shown_at` and
-- `counted_at` are checked server-side to be at least 30 seconds apart, and the
-- primary key is the "once per day per user across all groups" rule itself.
create table if not exists public.page_reads (
  user_id uuid not null references public.profiles (id) on delete cascade,
  day date not null,
  page integer not null check (page between 1 and 604),
  group_id uuid references public.groups (id) on delete set null,
  first_shown_at timestamptz not null,
  counted_at timestamptz not null,
  created_at timestamptz not null default now(),
  primary key (user_id, day, page)
);

create index if not exists page_reads_day_user_idx
  on public.page_reads (day, user_id);

alter table public.page_reads enable row level security;
revoke all on table public.page_reads from public, anon, authenticated;

-- One row per completed dhikr item; the category's half/full state is derived
-- from these rows, never trusted from the phone as a single boolean.
create table if not exists public.adhkar_item_completions (
  user_id uuid not null references public.profiles (id) on delete cascade,
  day date not null,
  category text not null check (category in (
    'morning', 'evening', 'sleep', 'after_prayer', 'waking', 'duas'
  )),
  item_id text not null check (char_length(item_id) between 1 and 120),
  repeat_count integer not null check (repeat_count between 1 and 200),
  total_items integer not null check (total_items between 1 and 200),
  started_at timestamptz not null,
  completed_at timestamptz not null,
  created_at timestamptz not null default now(),
  primary key (user_id, day, category, item_id)
);

create index if not exists adhkar_item_completions_day_idx
  on public.adhkar_item_completions (user_id, day);

alter table public.adhkar_item_completions enable row level security;
revoke all on table public.adhkar_item_completions from public, anon, authenticated;

-- Bonuses that live on top of a day's 100-point ceiling.
create table if not exists public.weekly_bonuses (
  user_id uuid not null references public.profiles (id) on delete cascade,
  week_start date not null,
  points integer not null default 30 check (points > 0),
  created_at timestamptz not null default now(),
  primary key (user_id, week_start)
);

create table if not exists public.khatmah_bonuses (
  khatmah_id uuid not null references public.khatmahs (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  day date not null,
  points integer not null default 100 check (points > 0),
  created_at timestamptz not null default now(),
  primary key (khatmah_id, user_id)
);

create index if not exists khatmah_bonuses_user_day_idx
  on public.khatmah_bonuses (user_id, day);

alter table public.weekly_bonuses enable row level security;
revoke all on table public.weekly_bonuses from public, anon, authenticated;
alter table public.khatmah_bonuses enable row level security;
revoke all on table public.khatmah_bonuses from public, anon, authenticated;

-- ===========================================================================
-- 2. The two write RPCs: page display and one completed dhikr item
-- ===========================================================================

create or replace function public.record_page_display(
  p_page integer,
  p_shown_at timestamptz,
  p_completed_at timestamptz default null,
  p_group_id uuid default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  shown_at timestamptz := p_shown_at;
  completed_at timestamptz := coalesce(p_completed_at, now());
  v_day date;
  inserted integer := 0;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_page is null or p_page not between 1 and 604 then
    raise exception 'invalid_page' using errcode = '22023';
  end if;
  if shown_at is null then
    raise exception 'invalid_time' using errcode = '22023';
  end if;

  if completed_at > now() then
    completed_at := now();
  end if;
  if completed_at < now() - interval '48 hours' then
    raise exception 'too_old' using errcode = 'P0001';
  end if;
  if shown_at > completed_at then
    raise exception 'invalid_time' using errcode = '22023';
  end if;
  if completed_at - shown_at < interval '30 seconds' then
    raise exception 'too_short' using errcode = 'P0001';
  end if;

  v_day := (completed_at at time zone 'Asia/Damascus')::date;

  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at
  )
  values (me, v_day, p_page, p_group_id, shown_at, completed_at)
  on conflict (user_id, day, page) do nothing;
  get diagnostics inserted = row_count;

  if inserted > 0 then
    perform public.recompute_user_day(me, v_day);
  end if;
  return inserted > 0;
end;
$fn$;

comment on function public.record_page_display(integer, timestamptz, timestamptz, uuid)
  is 'Records a page that stayed on screen at least 30 seconds. Once per member/day/page across every group; offline sync accepted within 48 hours.';

revoke all on function public.record_page_display(integer, timestamptz, timestamptz, uuid)
  from public, anon;
grant execute on function public.record_page_display(integer, timestamptz, timestamptz, uuid)
  to authenticated;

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

  if completed_at > now() then
    completed_at := now();
  end if;
  if completed_at < now() - interval '48 hours' then
    raise exception 'too_old' using errcode = 'P0001';
  end if;
  if started_at is null or started_at > completed_at then
    started_at := completed_at;
  end if;

  -- Humanly possible tapping: every tap after the first has to consume at
  -- least 250ms. A one-tap dhikr is allowed to complete immediately.
  if p_repeat > 1
     and completed_at - started_at < ((p_repeat - 1) * interval '250 milliseconds') then
    raise exception 'too_fast' using errcode = 'P0001';
  end if;

  v_day := (completed_at at time zone 'Asia/Damascus')::date;

  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  values (
    me, v_day, p_category, btrim(p_item_id), p_repeat, p_total_items,
    started_at, completed_at
  )
  on conflict (user_id, day, category, item_id) do nothing;
  get diagnostics inserted = row_count;

  -- Only a scored category changing its half/full state can change points;
  -- waking/duas and intermediate items are just stored facts.
  if inserted > 0
     and p_category in ('morning', 'evening', 'sleep', 'after_prayer') then
    select count(*)::int, max(c.total_items)::int
      into v_done, v_total
    from public.adhkar_item_completions c
    where c.user_id = me and c.day = v_day and c.category = p_category;
    if v_done = v_total or v_done = ((v_total + 1) / 2) then
      perform public.recompute_user_day(me, v_day);
    end if;
  end if;
  return inserted > 0;
end;
$fn$;

comment on function public.record_adhkar_item(text, text, integer, integer, timestamptz, timestamptz)
  is 'Records one completed dhikr item. Fast taps are refused and a replay is idempotent; offline sync accepted within 48 hours.';

revoke all on function public.record_adhkar_item(text, text, integer, integer, timestamptz, timestamptz)
  from public, anon;
grant execute on function public.record_adhkar_item(text, text, integer, integer, timestamptz, timestamptz)
  to authenticated;

-- ===========================================================================
-- 3. Damascus prayer windows for morning/evening adhkar
-- ===========================================================================
-- The app's prayer engine uses MWL (Fajr 18°) for Syria and the majority
-- (shadow factor 1) for Asr. These small pure helpers reproduce the same
-- astronomical window for Damascus on the server so the score never depends on
-- the phone's clock or a client-supplied "in window" flag.

create or replace function public.damascus_fix360(p_a double precision)
returns double precision language sql immutable as $fn$
  select p_a - 360 * floor(p_a / 360);
$fn$;

create or replace function public.damascus_fix24(p_a double precision)
returns double precision language sql immutable as $fn$
  select p_a - 24 * floor(p_a / 24);
$fn$;

create or replace function public.damascus_sun_position(
  p_jd double precision,
  out declination double precision,
  out eot double precision
)
language plpgsql immutable
as $fn$
declare
  d double precision := p_jd - 2451545.0;
  g double precision;
  q double precision;
  l double precision;
  e double precision;
  ra double precision;
begin
  g := radians(public.damascus_fix360(357.529 + 0.98560028 * d));
  q := public.damascus_fix360(280.459 + 0.98564736 * d);
  l := radians(public.damascus_fix360(
    q + 1.915 * sin(g) + 0.020 * sin(2 * g)
  ));
  e := radians(23.439 - 0.00000036 * d);
  ra := public.damascus_fix24(
    degrees(atan2(cos(e) * sin(l), cos(l))) / 15
  );
  declination := degrees(asin(sin(e) * sin(l)));
  eot := q / 15 - ra;
  if eot > 12 then eot := eot - 24; end if;
  if eot < -12 then eot := eot + 24; end if;
end;
$fn$;

create or replace function public.damascus_midday(
  p_jd double precision,
  p_t double precision
)
returns double precision
language plpgsql immutable
as $fn$
declare
  pos record;
begin
  select * into pos from public.damascus_sun_position(p_jd + p_t / 24);
  return public.damascus_fix24(12 - pos.eot);
end;
$fn$;

create or replace function public.damascus_angle_time(
  p_jd double precision,
  p_latitude double precision,
  p_angle double precision,
  p_t double precision,
  p_direction integer
)
returns double precision
language plpgsql immutable
as $fn$
declare
  pos record;
  cos_h double precision;
  h double precision;
begin
  select * into pos from public.damascus_sun_position(p_jd + p_t / 24);
  cos_h := (
    -sin(radians(p_angle))
    - sin(radians(pos.declination)) * sin(radians(p_latitude))
  ) / (
    cos(radians(pos.declination)) * cos(radians(p_latitude))
  );
  if cos_h < -1 or cos_h > 1 then
    return null;
  end if;
  h := degrees(acos(cos_h)) / 15;
  return public.damascus_midday(p_jd, p_t) + p_direction * h;
end;
$fn$;

create or replace function public.damascus_asr_time(
  p_jd double precision,
  p_latitude double precision,
  p_t double precision
)
returns double precision
language plpgsql immutable
as $fn$
declare
  pos record;
  angle double precision;
begin
  select * into pos from public.damascus_sun_position(p_jd + p_t / 24);
  angle := -degrees(atan(
    1 / (1 + tan(radians(abs(p_latitude - pos.declination))))
  ));
  return public.damascus_angle_time(p_jd, p_latitude, angle, p_t, 1);
end;
$fn$;

create or replace function public.damascus_julian_day(p_day date)
returns double precision
language plpgsql immutable
as $fn$
declare
  y integer := extract(year from p_day)::int;
  m integer := extract(month from p_day)::int;
  d integer := extract(day from p_day)::int;
  a integer;
  b integer;
begin
  if m <= 2 then
    y := y - 1;
    m := m + 12;
  end if;
  a := y / 100;
  b := 2 - a + a / 4;
  return floor(365.25 * (y + 4716))
    + floor(30.6001 * (m + 1))
    + d + b - 1524.5;
end;
$fn$;

create or replace function public.damascus_fajr_hour(p_day date)
returns double precision
language plpgsql immutable
as $fn$
declare
  latitude constant double precision := 33.5138;
  longitude constant double precision := 36.2765;
  jd double precision := public.damascus_julian_day(p_day) - longitude / 360;
  t double precision := 5.0;
  nxt double precision;
  i integer;
begin
  for i in 1..3 loop
    nxt := public.damascus_angle_time(jd, latitude, 18, t, -1);
    if nxt is not null then t := nxt; end if;
  end loop;
  return public.damascus_fix24(t);
end;
$fn$;

create or replace function public.damascus_asr_hour(p_day date)
returns double precision
language plpgsql immutable
as $fn$
declare
  latitude constant double precision := 33.5138;
  longitude constant double precision := 36.2765;
  jd double precision := public.damascus_julian_day(p_day) - longitude / 360;
  t double precision := 13.0;
  nxt double precision;
  i integer;
begin
  for i in 1..3 loop
    nxt := public.damascus_asr_time(jd, latitude, t);
    if nxt is not null then t := nxt; end if;
  end loop;
  return public.damascus_fix24(t);
end;
$fn$;

-- ===========================================================================
-- 4. The new scoring
-- ===========================================================================

-- Stubs replaced by the badges migration (20261225020000); defining them here
-- lets `recompute_user_day` call them during this migration without a forward
-- dependency.
create or replace function public.evaluate_user_badges(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  return;
end;
$fn$;

create or replace function public.evaluate_leader_badge()
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  return;
end;
$fn$;

revoke all on function public.evaluate_user_badges(uuid)
  from public, anon, authenticated;
revoke all on function public.evaluate_leader_badge()
  from public, anon, authenticated;

-- The balance a freeze is bought from. The ledger is the balance's source:
-- new daily rows are one canonical row per member/day, referral rows are their
-- own source, and freeze purchases are the only negative rows.
create or replace function public.user_points_balance(p_user uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $fn$
  select coalesce(sum(l.total_points), 0)::int
  from public.points_ledger l
  where l.user_id = p_user;
$fn$;

revoke all on function public.user_points_balance(uuid)
  from public, anon, authenticated;

-- The full rebuild for ONE member and ONE Damascus day. Independent of which
-- group triggered it: the day's ceiling is per member, and every page is
-- counted once across groups by `page_reads`' primary key and the set of
-- page numbers below.
create or replace function public.recompute_user_day(
  p_user uuid,
  p_day date
)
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
  wird_pages_distinct integer := 0;
  wird_pages_read integer := 0;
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
  extra_group_points integer := 0;
begin
  if p_user is null or p_day is null then
    return;
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    return;
  end if;

  -- Only active assignments can score; a banned member's day is zero.
  select
    bool_or(a.status = 'completed'),
    bool_or(a.status = 'frozen'),
    min(a.completed_at) filter (where a.status = 'completed')
  into wird_done, frozen_only, finish_at
  from public.daily_assignments a
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
  where a.user_id = p_user and a.assignment_date = p_day;

  wird_done := coalesce(wird_done, false);
  -- A freeze day earns no daily points, even if adhkar were completed in it.
  frozen_only := coalesce(frozen_only, false) and not wird_done;

  select a.group_id into canonical_group
  from public.daily_assignments a
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
  where a.user_id = p_user and a.assignment_date = p_day
  order by (a.status = 'completed') desc, a.completed_at nulls last, a.group_id
  limit 1;

  if not frozen_only then
    -- Counted pages (the pages classification) follow any non-frozen
    -- assignment's billable range once a page was really displayed for 30s;
    -- point-scoring still requires the wird to be completed below.
    select count(distinct pr.page)
    into wird_pages_read
    from public.page_reads pr
    join public.daily_assignments a
      on a.user_id = pr.user_id
     and a.assignment_date = pr.day
     and a.status <> 'frozen'
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id
     and not m.is_banned
    where pr.user_id = p_user
      and pr.day = p_day
      and pr.page between greatest(
        coalesce(a.due_start_page, a.start_page), a.start_page
      ) and a.end_page;

    if wird_done then
      select count(distinct pr.page)
      into wird_pages_distinct
      from public.page_reads pr
      join public.daily_assignments a
        on a.user_id = pr.user_id
       and a.assignment_date = pr.day
       and a.status = 'completed'
      join public.group_members m
        on m.group_id = a.group_id and m.user_id = a.user_id
       and not m.is_banned
      where pr.user_id = p_user
        and pr.day = p_day
        and pr.page between greatest(
          coalesce(a.due_start_page, a.start_page), a.start_page
        ) and a.end_page;

      select count(distinct pr.page)
      into extra_pages_distinct
      from public.page_reads pr
      join public.bids b
        on b.user_id = pr.user_id
       and b.day = pr.day
       and b.status = 'completed'
      join public.daily_assignments a
        on a.id = b.assignment_id and a.status = 'completed'
      where pr.user_id = p_user
        and pr.day = p_day
        and pr.page between b.bid_start_page and b.bid_end_page
        and not exists (
          select 1
          from public.daily_assignments a2
          join public.group_members m2
            on m2.group_id = a2.group_id and m2.user_id = a2.user_id
           and not m2.is_banned
          where a2.user_id = p_user
            and a2.assignment_date = p_day
            and a2.status = 'completed'
            and pr.page between greatest(
              coalesce(a2.due_start_page, a2.start_page), a2.start_page
            ) and a2.end_page
        );
    end if;

    counted_pages := least(wird_pages_read + extra_pages_distinct, 60);

    if wird_done then
      wird_points_value := least(2 * least(wird_pages_distinct, 20) + 10, 50);
      extra_points_value := least(extra_pages_distinct, 15);

      select coalesce(max(m.personal_streak), 0)::int into streak_value
      from public.group_members m
      where m.user_id = p_user and not m.is_banned;
      streak_points_value := least(greatest(streak_value, 1), 10);
    end if;

    -- Adhkar: morning 10 (Fajr–noon; half 5), evening 10 (Asr–midnight; half
    -- 5), and sleep or after-prayer 5 once a day. Capped at 25.
    fajr_hour := public.damascus_fajr_hour(p_day);
    asr_hour := public.damascus_asr_hour(p_day);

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

      if rec.category in ('morning', 'evening') then
        half_local := (half_at at time zone 'Asia/Damascus')::time;
        complete_local := case when complete_at is null then null
          else (complete_at at time zone 'Asia/Damascus')::time end;

        if rec.category = 'morning' then
          if complete_local is not null
             and extract(epoch from complete_local) >= fajr_hour * 3600
             and complete_local < time '12:00' then
            morning_points := 10;
          elsif half_local is not null
             and extract(epoch from half_local) >= fajr_hour * 3600
             and half_local < time '12:00' then
            morning_points := greatest(morning_points, 5);
          end if;
        else
          if complete_local is not null
             and extract(epoch from complete_local) >= asr_hour * 3600 then
            evening_points := 10;
          elsif half_local is not null
             and extract(epoch from half_local) >= asr_hour * 3600 then
            evening_points := greatest(evening_points, 5);
          end if;
        end if;
      elsif rec.category in ('sleep', 'after_prayer')
            and cat_done >= cat_total then
        extra_group_points := 5;
      end if;
    end loop;

    adhkar_points_value := least(
      morning_points + evening_points + extra_group_points, 25
    );
  end if;

  -- Rewards on top of the day: full-week +30 and completed khatmah +100.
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

  daily_total := wird_points_value + extra_points_value
    + adhkar_points_value + streak_points_value + reward_points_value;
  total_value := daily_total + referral_points_value;

  -- Group/day rows for the group leaderboards, using the member's global day
  -- score so the daily ceiling holds while every group still sees its member.
  delete from public.leaderboard_days d
  where d.user_id = p_user and d.day = p_day;

  if wird_done then
    if canonical_group is not null then
      select count(*)::int + 1 into finish_rank
      from public.daily_assignments a
      join public.group_members m
        on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
      where a.group_id = canonical_group
        and a.assignment_date = p_day
        and a.status = 'completed'
        and a.completed_at < coalesce(finish_at, now());
    end if;

    -- A deterministic group rank inside each group's completed members.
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

  -- One canonical daily ledger row per member/day (the ledger is kept for
  -- legacy readers and freeze purchases; global_points_days is authoritative).
  delete from public.points_ledger l
  where l.user_id = p_user and l.day = p_day and l.source = 'daily';

  if daily_total > 0 or counted_pages > 0 or adhkar_points_value > 0 then
    insert into public.points_ledger (
      user_id, group_id, day, pages_read, pages_points, wird_points,
      bid_points, extra_pages, adhkar_points, streak_points, reward_points,
      speed_points, bonus_points, total_points, finish_rank, finished_at,
      source
    )
    values (
      p_user, canonical_group, p_day, counted_pages,
      wird_points_value + extra_points_value, wird_points_value,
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
      referral_points
    )
    values (
      p_user, p_day, total_value, counted_pages, wird_pages_read,
      wird_points_value, extra_pages_distinct, extra_points_value,
      adhkar_points_value, streak_points_value, reward_points_value,
      referral_points_value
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
          referral_points = excluded.referral_points;
  end if;

  perform public.enqueue_freeze_available(p_user);
  perform public.evaluate_user_badges(p_user);
  perform public.evaluate_leader_badge();
end;
$fn$;

revoke all on function public.recompute_user_day(uuid, date)
  from public, anon, authenticated;

create or replace function public.recompute_day_points(p_group uuid, p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  u uuid;
begin
  for u in
    select distinct x.user_id
    from (
      select a.user_id
      from public.daily_assignments a
      where a.group_id = p_group and a.assignment_date = p_day
      union
      select l.user_id
      from public.points_ledger l
      where l.group_id = p_group and l.day = p_day and l.source = 'daily'
    ) x
  loop
    perform public.recompute_user_day(u, p_day);
  end loop;
end;
$fn$;

comment on function public.recompute_day_points(uuid, date)
  is 'Rebuilds the new global per-member day score for every member touched by a group/day (wird 2/page up to 20 + 10, extra up to 15, adhkar up to 25, streak 1-10, rewards, counted pages up to 60).';

revoke all on function public.recompute_day_points(uuid, date) from public, anon;

-- ===========================================================================
-- 5. All-time totals and counters follow the new shape
-- ===========================================================================

create or replace function public.refresh_global_total_for(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if p_user is null then
    return;
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    return;
  end if;
  insert into public.global_totals (
    user_id, points, pages, khatmahs, active_days, best_streak, updated_at
  )
  select
    p_user,
    coalesce((select sum(d.points) from public.global_points_days d
              where d.user_id = p_user), 0)::bigint,
    coalesce((select sum(d.pages) from public.global_points_days d
              where d.user_id = p_user), 0)::bigint,
    coalesce((select count(*) from public.khatmah_members k
              where k.user_id = p_user), 0)::int,
    coalesce((select count(*) from public.global_points_days d
              where d.user_id = p_user
                and (d.points > 0 or d.pages > 0)), 0)::int,
    greatest(
      coalesce((select gt.best_streak from public.global_totals gt
                where gt.user_id = p_user), 0),
      coalesce((select max(m.personal_streak) from public.group_members m
                where m.user_id = p_user and not m.is_banned), 0)
    ),
    now()
  on conflict (user_id) do update
    set points = excluded.points,
        pages = excluded.pages,
        khatmahs = excluded.khatmahs,
        active_days = excluded.active_days,
        best_streak = greatest(
          public.global_totals.best_streak, excluded.best_streak
        ),
        updated_at = excluded.updated_at;
end;
$fn$;

revoke all on function public.refresh_global_total_for(uuid)
  from public, anon, authenticated;

create or replace function public.sync_global_totals_counters(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  current_streak integer;
  invited integer;
begin
  if p_user is null
     or not exists (select 1 from public.profiles p where p.id = p_user) then
    return;
  end if;

  select coalesce(max(m.personal_streak), 0)::int into current_streak
  from public.group_members m
  where m.user_id = p_user and not m.is_banned;

  select count(*)::int into invited
  from public.referrals r
  where r.inviter_id = p_user and r.status = 'confirmed';

  insert into public.global_totals (
    user_id, streak, best_streak, invitations, active_days
  )
  values (
    p_user, current_streak, current_streak, invited,
    coalesce((select count(*) from public.global_points_days d
              where d.user_id = p_user
                and (d.points > 0 or d.pages > 0)), 0)::int
  )
  on conflict (user_id) do update
    set streak = excluded.streak,
        best_streak = greatest(
          public.global_totals.best_streak, excluded.best_streak
        ),
        invitations = excluded.invitations,
        active_days = excluded.active_days,
        updated_at = now();
end;
$fn$;

revoke all on function public.sync_global_totals_counters(uuid)
  from public, anon, authenticated;

create or replace function public.refresh_global_totals()
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.global_totals (
    user_id, points, pages, khatmahs, streak, best_streak, invitations,
    active_days, updated_at
  )
  select
    p.id,
    coalesce(g.points, 0),
    coalesce(g.pages, 0),
    coalesce(k.n, 0),
    coalesce(st.s, 0),
    greatest(
      coalesce(gt.best_streak, 0),
      coalesce(st.s, 0)
    ),
    coalesce(rf.n, 0),
    coalesce(g.days, 0),
    now()
  from public.profiles p
  left join public.global_totals gt on gt.user_id = p.id
  left join (
    select d.user_id, sum(d.points)::bigint as points,
           sum(d.pages)::bigint as pages,
           count(*) filter (where d.points > 0 or d.pages > 0)::int as days
    from public.global_points_days d group by d.user_id
  ) g on g.user_id = p.id
  left join (
    select m.user_id, count(*)::int as n
    from public.khatmah_members m group by m.user_id
  ) k on k.user_id = p.id
  left join (
    select m.user_id, max(m.personal_streak)::int as s
    from public.group_members m
    where not m.is_banned
    group by m.user_id
  ) st on st.user_id = p.id
  left join (
    select r.inviter_id as user_id, count(*)::int as n
    from public.referrals r
    where r.status = 'confirmed' and r.inviter_id is not null
    group by r.inviter_id
  ) rf on rf.user_id = p.id
  on conflict (user_id) do update
    set points = excluded.points,
        pages = excluded.pages,
        khatmahs = excluded.khatmahs,
        streak = excluded.streak,
        best_streak = excluded.best_streak,
        invitations = excluded.invitations,
        active_days = excluded.active_days,
        updated_at = excluded.updated_at;
end;
$fn$;

revoke all on function public.refresh_global_totals()
  from public, anon, authenticated;

-- ===========================================================================
-- 6. Freeze balance, totals and statistics read the new sources
-- ===========================================================================

create or replace function public.my_points_balance()
returns integer
language sql
stable
security definer
set search_path = ''
as $fn$
  select public.user_points_balance(auth.uid());
$fn$;

create or replace function public.buy_freeze()
returns public.freezes
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  month_start date := date_trunc('month', today)::date;
  balance integer;
  price integer := public.freeze_price();
  f public.freezes;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if exists (
    select 1 from public.freezes fr
    where fr.user_id = me and fr.period = month_start
  ) then
    raise exception 'freeze_already_this_month' using errcode = 'P0001';
  end if;

  balance := public.user_points_balance(me);
  if balance < price then
    raise exception 'not_enough_points' using errcode = 'P0001';
  end if;

  insert into public.freezes (
    user_id, period, purchased_on, points_spent, status
  )
  values (me, month_start, today, price, 'active')
  returning * into f;

  insert into public.points_ledger (user_id, group_id, day, total_points, source)
  values (me, null, today, -price, 'freeze_purchase');

  return f;
end;
$fn$;

create or replace function public.enqueue_freeze_available(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  today date := (now() at time zone 'Asia/Damascus')::date;
  month_start date := date_trunc('month', today)::date;
  balance integer;
begin
  balance := public.user_points_balance(p_user);
  if balance < public.freeze_price() then
    return;
  end if;
  if exists (
    select 1 from public.freezes f
    where f.user_id = p_user and f.period = month_start
  ) then
    return;
  end if;

  perform public.enqueue_notification(
    p_user, null, 'freeze_available',
    'freeze_available:' || p_user || ':' || month_start,
    jsonb_build_object('balance', balance),
    today
  );
end;
$fn$;

create or replace function public.my_freeze()
returns table (
  balance integer,
  price integer,
  active_freezes integer,
  used_this_month boolean,
  can_buy boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  month_start date := date_trunc('month', (now() at time zone 'Asia/Damascus')::date)::date;
  price integer := public.freeze_price();
  bal integer;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  bal := public.user_points_balance(me);
  return query
  select
    bal,
    price,
    (select count(*) from public.freezes f
      where f.user_id = me and f.status = 'active')::int,
    exists (select 1 from public.freezes f
            where f.user_id = me and f.period = month_start),
    bal >= price
      and not exists (select 1 from public.freezes f
                      where f.user_id = me and f.period = month_start);
end;
$fn$;

create or replace function public.my_totals()
returns table(points integer, pages_read integer)
language sql
stable
security definer
set search_path = ''
as $fn$
  select
    coalesce(sum(l.total_points), 0)::int,
    coalesce(sum(l.pages_read), 0)::int
  from public.points_ledger l
  where l.user_id = auth.uid();
$fn$;

revoke all on function public.my_totals() from public, anon;
grant execute on function public.my_totals() to authenticated;

drop function if exists public.my_stats(integer);

create or replace function public.my_stats(p_days integer default 180)
returns table (
  day date,
  status text,
  pages_read integer,
  points integer,
  froze boolean,
  wird_points integer,
  speed_points integer,
  bid_points integer,
  bonus_points integer,
  referral_points integer,
  adhkar_points integer,
  streak_points integer,
  reward_points integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with me as (select auth.uid() as uid),
  span as (
    select ((now() at time zone 'Asia/Damascus')::date - offset_days)::date as d
    from generate_series(
      0,
      least(greatest(coalesce(p_days, 180), 1), 366) - 1
    ) as offset_days
  ),
  marks as (
    select
      s.d,
      bool_or(a.status = 'completed') as did_complete,
      bool_or(a.status = 'frozen') as did_freeze,
      bool_or(a.status = 'pending') as is_pending,
      bool_or(a.status = 'missed') as did_miss
    from span s
    cross join me
    left join public.daily_assignments a
      on a.user_id = me.uid and a.assignment_date = s.d
    group by s.d
  )
  select
    m.d as day,
    case
      when m.did_complete then 'completed'
      when m.did_freeze then 'frozen'
      when m.is_pending then 'pending'
      when m.did_miss then 'missed'
      else 'none'
    end as status,
    coalesce(g.pages, 0)::int as pages_read,
    coalesce(g.points, 0)::int as points,
    coalesce(m.did_freeze, false) as froze,
    coalesce(g.wird_points, 0)::int as wird_points,
    0::int as speed_points,
    coalesce(g.extra_points, 0)::int as bid_points,
    (coalesce(g.reward_points, 0) + coalesce(g.referral_points, 0))::int
      as bonus_points,
    coalesce(g.referral_points, 0)::int as referral_points,
    coalesce(g.adhkar_points, 0)::int as adhkar_points,
    coalesce(g.streak_points, 0)::int as streak_points,
    (coalesce(g.reward_points, 0) + coalesce(g.referral_points, 0))::int
      as reward_points
  from marks m
  cross join me
  left join public.global_points_days g
    on g.user_id = me.uid and g.day = m.d
  where me.uid is not null
  order by m.d;
$fn$;

comment on function public.my_stats(integer) is
  'The caller''s own last N Damascus days across every group, with the new five-part breakdown: wird, extra, adhkar, streak and rewards (weekly/khatmah/referral).';

revoke all on function public.my_stats(integer) from public, anon;
grant execute on function public.my_stats(integer) to authenticated;

create or replace function public.my_points_sources()
returns table (
  wird integer,
  extra integer,
  adhkar integer,
  streak integer,
  rewards integer,
  total integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select
    coalesce(sum(g.wird_points), 0)::int,
    coalesce(sum(g.extra_points), 0)::int,
    coalesce(sum(g.adhkar_points), 0)::int,
    coalesce(sum(g.streak_points), 0)::int,
    coalesce(sum(g.reward_points + g.referral_points), 0)::int,
    coalesce(sum(g.points), 0)::int
  from public.global_points_days g
  where g.user_id = auth.uid();
$fn$;

revoke all on function public.my_points_sources() from public, anon;
grant execute on function public.my_points_sources() to authenticated;

-- ===========================================================================
-- 7. Invitations confirm after the invitee completes 3 days
-- ===========================================================================

create or replace function public.referral_qualifies(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select (
    select count(distinct d)::int
    from (
      select a.assignment_date as d
      from public.daily_assignments a
      where a.user_id = p_user and a.status = 'completed'
      union
      select a.assignment_date as d
      from public.completions c
      join public.daily_assignments a on a.id = c.assignment_id
      where c.user_id = p_user
    ) days
  ) >= 3;
$fn$;

revoke all on function public.referral_qualifies(uuid)
  from public, anon, authenticated;

create or replace function public.confirm_referral_on_first_wird()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  inviter uuid;
begin
  if not public.referral_qualifies(new.user_id) then
    return null;
  end if;
  update public.referrals r
     set status = 'confirmed', confirmed_at = coalesce(r.confirmed_at, now())
   where r.invitee_id = new.user_id and r.status = 'pending'
   returning r.inviter_id into inviter;
  if inviter is not null then
    perform public.sync_global_totals_counters(inviter);
    perform public.evaluate_user_badges(inviter);
  end if;
  return null;
end;
$fn$;

create or replace function public.credit_referral_points(
  p_user uuid,
  p_day date
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  invited integer;
  bonus integer := public.referral_points();
begin
  if p_user is null or p_day is null then
    return;
  end if;

  select count(*) into invited
  from public.referrals r
  where r.day = p_day
    and (r.inviter_id = p_user or r.invitee_id = p_user);

  if invited = 0 then
    return;
  end if;

  insert into public.points_ledger (
    user_id, group_id, day, referral_points, total_points, source
  )
  values (p_user, null, p_day, invited * bonus, invited * bonus, 'referral')
  on conflict (user_id, day) where source = 'referral'
  do update set referral_points = excluded.referral_points,
                total_points = excluded.total_points;

  perform public.recompute_user_day(p_user, p_day);
end;
$fn$;

revoke all on function public.credit_referral_points(uuid, date)
  from public, anon, authenticated;

-- Latest referral redemption definition, updated only where the invitee's
-- qualification is decided (3 completed days, not one).
create or replace function public.enter_referral_code(p_code text)
returns table (inviter_name text, points integer)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  normalised text := upper(btrim(coalesce(p_code, '')));
  inviter public.profiles;
  my_code text;
  today date := (now() at time zone 'Asia/Damascus')::date;
  bonus integer := public.referral_points();
  my_name text;
  existing public.referrals;
  prior public.profiles;
  has_qualified boolean;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if normalised !~ '^[A-Z0-9]{4}$' then
    raise exception 'invalid_code' using errcode = '22023';
  end if;

  select p.referral_code, p.display_name
    into my_code, my_name
  from public.profiles p where p.id = me;

  if my_code is not null and my_code = normalised then
    raise exception 'own_code' using errcode = '22023';
  end if;

  select * into existing from public.referrals r where r.invitee_id = me;
  if existing.invitee_id is not null then
    if existing.code_used = normalised then
      select * into prior from public.profiles p where p.id = existing.inviter_id;
      return query select coalesce(prior.display_name, ''), bonus;
      return;
    end if;
    raise exception 'already_referred' using errcode = '23505';
  end if;

  select * into inviter
  from public.profiles p where p.referral_code = normalised;
  if inviter.id is null then
    raise exception 'invalid_code' using errcode = '22023';
  end if;

  has_qualified := public.referral_qualifies(me);

  begin
    insert into public.referrals (
      invitee_id, inviter_id, code_used, day, status, confirmed_at
    )
    values (
      me, inviter.id, normalised, today,
      case when has_qualified then 'confirmed' else 'pending' end,
      case when has_qualified then now() end
    );
  exception when unique_violation then
    raise exception 'already_referred' using errcode = '23505';
  end;

  update public.profiles p set has_redeemed_invite = true where p.id = me;

  perform public.credit_referral_points(inviter.id, today);
  perform public.credit_referral_points(me, today);

  if has_qualified then
    perform public.sync_global_totals_counters(inviter.id);
    perform public.evaluate_user_badges(inviter.id);
  end if;

  perform public.enqueue_notification(
    inviter.id, null, 'referral_joined', 'referral:inviter:' || me,
    jsonb_build_object(
      'name', coalesce(my_name, ''), 'points', bonus, 'role', 'inviter'
    ), today
  );
  perform public.enqueue_notification(
    me, null, 'referral_joined', 'referral:invitee:' || me,
    jsonb_build_object('points', bonus, 'role', 'invitee'), today
  );

  return query select coalesce(inviter.display_name, ''), bonus;
end;
$fn$;

revoke all on function public.enter_referral_code(text) from public, anon;
grant execute on function public.enter_referral_code(text) to authenticated;

-- Re-evaluate every existing referral under the 3-day rule.
do $referrals$
declare
  r record;
begin
  for r in
    select rf.invitee_id, rf.inviter_id, public.referral_qualifies(rf.invitee_id) as ok,
           rf.status
    from public.referrals rf
  loop
    if r.ok and r.status <> 'confirmed' then
      update public.referrals set status = 'confirmed',
        confirmed_at = coalesce(confirmed_at, now())
      where invitee_id = r.invitee_id;
    elsif not r.ok and r.status = 'confirmed' then
      update public.referrals set status = 'pending', confirmed_at = null
      where invitee_id = r.invitee_id;
    end if;
    if r.inviter_id is not null then
      perform public.sync_global_totals_counters(r.inviter_id);
    end if;
  end loop;
end;
$referrals$;

-- ===========================================================================
-- 8. Khatmah completion bonus (future archives only; history is not rescored)
-- ===========================================================================

create or replace function public.grant_khatmah_bonus()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  finished date;
  inserted integer := 0;
begin
  if not new.completed then
    return null;
  end if;
  select k.finished_day into finished
  from public.khatmahs k where k.id = new.khatmah_id;
  if finished is null then
    return null;
  end if;
  insert into public.khatmah_bonuses (khatmah_id, user_id, day, points)
  values (new.khatmah_id, new.user_id, finished, 100)
  on conflict (khatmah_id, user_id) do nothing;
  get diagnostics inserted = row_count;
  if inserted > 0 then
    perform public.recompute_user_day(new.user_id, finished);
  end if;
  return null;
end;
$fn$;

revoke all on function public.grant_khatmah_bonus()
  from public, anon, authenticated;

drop trigger if exists khatmah_members_bonus on public.khatmah_members;
create trigger khatmah_members_bonus
after insert on public.khatmah_members
for each row execute function public.grant_khatmah_bonus();

-- ===========================================================================
-- 9. Backfill breakdown columns for existing days (never changes old scores)
-- ===========================================================================

update public.points_ledger l
set wird_points = greatest(coalesce(l.pages_points, 0) - coalesce(l.bid_points, 0), 0)
      + coalesce(l.bonus_points, 0),
    reward_points = coalesce(l.speed_points, 0)
where l.source = 'daily'
  and l.wird_points = 0
  and l.adhkar_points = 0
  and l.streak_points = 0
  and l.reward_points = 0;

with old as (
  select
    l.user_id,
    l.day,
    sum(case when l.source = 'daily'
             then greatest(coalesce(l.pages_points, 0) - coalesce(l.bid_points, 0), 0)
                  + coalesce(l.bonus_points, 0)
             else 0 end)::int as wird_points,
    sum(case when l.source = 'daily' then coalesce(l.bid_points, 0)
             else 0 end)::int as extra_points,
    sum(case when l.source = 'daily' then coalesce(l.speed_points, 0)
             else 0 end)::int as reward_points,
    sum(case when l.source = 'referral' then l.total_points else 0 end)::int
      as referral_points
  from public.points_ledger l
  where l.source in ('daily', 'referral')
  group by l.user_id, l.day
)
update public.global_points_days g
set wird_points = old.wird_points,
    extra_points = old.extra_points,
    reward_points = old.reward_points,
    referral_points = old.referral_points
from old
where g.user_id = old.user_id and g.day = old.day
  and g.wird_points = 0 and g.extra_points = 0
  and g.adhkar_points = 0 and g.streak_points = 0
  and g.reward_points = 0 and g.referral_points = 0;

-- Seed today's already-read pages so deploying mid-day does not wipe the
-- day's page points on the next recompute. Only today is seeded; history is
-- never rescored.
insert into public.page_reads (
  user_id, day, page, group_id, first_shown_at, counted_at
)
select distinct
  a.user_id, a.assignment_date, p.page, a.group_id,
  now() - interval '30 seconds', now()
from public.daily_assignments a
join public.group_members m
  on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
cross join lateral generate_series(
  greatest(coalesce(a.due_start_page, a.start_page), a.start_page),
  a.end_page
) as p(page)
where a.assignment_date = (now() at time zone 'Asia/Damascus')::date
  and a.status = 'completed'
  and p.page between 1 and 604
on conflict (user_id, day, page) do nothing;

insert into public.page_reads (
  user_id, day, page, group_id, first_shown_at, counted_at
)
select distinct
  b.user_id, b.day, p.page, b.group_id,
  now() - interval '30 seconds', now()
from public.bids b
join public.daily_assignments a
  on a.id = b.assignment_id and a.status = 'completed'
cross join lateral generate_series(
  b.bid_start_page, b.bid_end_page
) as p(page)
where b.day = (now() at time zone 'Asia/Damascus')::date
  and b.status = 'completed'
  and p.page between 1 and 604
on conflict (user_id, day, page) do nothing;

-- Freeze day: mark it frozen AND settle the day to zero daily points.
create or replace function public.use_freeze(p_group uuid)
returns public.freezes
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  f public.freezes;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if not exists (
    select 1 from public.group_members
    where group_id = p_group and user_id = me and not is_banned
  ) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  select * into a
  from public.daily_assignments
  where group_id = p_group and user_id = me and assignment_date = today
  for update;
  if a.id is null then
    raise exception 'no_assignment_today' using errcode = 'P0001';
  end if;
  if a.status <> 'pending' then
    raise exception 'freeze_too_late' using errcode = 'P0001';
  end if;
  select * into f
  from public.freezes
  where user_id = me and status = 'active'
  for update;
  if f.id is null then
    raise exception 'no_freeze' using errcode = 'P0001';
  end if;

  update public.freezes
    set status = 'used', group_id = p_group, used_on = today, used_at = now()
    where id = f.id
    returning * into f;
  update public.daily_assignments set status = 'frozen' where id = a.id;
  perform public.recompute_streaks(p_group);
  perform public.recompute_day_points(p_group, today);
  return f;
end;
$fn$;

revoke all on function public.use_freeze(uuid) from public, anon;
grant execute on function public.use_freeze(uuid) to authenticated;

-- Backfill active_days and current streak once from existing rows.
select public.refresh_global_totals();
