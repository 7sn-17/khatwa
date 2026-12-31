-- Reading position = computed read position; browsing is local and separate.
-- Adhkar truth: human taps are accepted at realistic speed, and the stats RPC
-- also reports whether each category is complete today so local optimistic
-- completion can merge without double counting.

alter table public.reading_positions
  add column if not exists scope text;

comment on column public.reading_positions.scope is
  'The reading context of the counted page: assignment id for a wird/mazayada page, or free for free reading. Null on legacy rows written before counted-reading separation.';

drop function if exists public.my_reading_position();
drop function if exists public.set_reading_position(integer, timestamptz);

create function public.my_reading_position()
returns table (page integer, updated_at timestamptz, scope text)
language sql
stable
security definer
set search_path = ''
as $fn$
  select r.page, r.updated_at, r.scope
  from public.reading_positions r
  where r.user_id = auth.uid();
$fn$;

comment on function public.my_reading_position() is
  'The caller''s computed reading position (last page that completed 25s, page, when and scope), or no row.';

revoke all on function public.my_reading_position() from public, anon;
grant execute on function public.my_reading_position() to authenticated;

create function public.set_reading_position(
  p_page integer,
  p_updated_at timestamptz default null,
  p_scope text default null
)
returns table (page integer, updated_at timestamptz, scope text)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  at timestamptz := least(coalesce(p_updated_at, now()), now());
  clean_scope text := nullif(left(btrim(coalesce(p_scope, '')), 120), '');
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  insert into public.reading_positions (user_id, page, updated_at, synced_at, scope)
  values (
    me,
    least(greatest(coalesce(p_page, 1), 1), 604),
    at,
    now(),
    clean_scope
  )
  on conflict (user_id) do update
    set page = excluded.page,
        updated_at = excluded.updated_at,
        synced_at = now(),
        scope = coalesce(excluded.scope, public.reading_positions.scope)
    where public.reading_positions.updated_at < excluded.updated_at;

  return query
  select r.page, r.updated_at, r.scope
  from public.reading_positions r
  where r.user_id = me;
end;
$fn$;

comment on function public.set_reading_position(integer, timestamptz, text) is
  'Saves one counted reading page (page, claimed moment capped at now, scope). An older write is ignored; the answer is the winning row.';

revoke all on function public.set_reading_position(integer, timestamptz, text) from public, anon;
grant execute on function public.set_reading_position(integer, timestamptz, text) to authenticated;

-- Adhkar: 50 ms per repeat is the fastest real human tapping; scripts and
-- impossible bursts are still refused while normal three/ten/100-tap dhikr
-- are never silently dropped.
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
  v_day := (completed_at at time zone 'Asia/Damascus')::date;

  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  values (
    me, v_day, p_category, btrim(p_item_id), p_repeat, v_total,
    started_at, completed_at
  )
  on conflict (user_id, day, category, item_id) do nothing;
  get diagnostics inserted = row_count;

  if inserted > 0
     and p_category in ('morning', 'evening', 'sleep', 'after_prayer') then
    if p_category = 'after_prayer' and btrim(p_item_id) like '%:%' then
      -- Per-prayer sets: recompute whenever this prayer's 13-item set is
      -- completed (one point for that prayer), even though the category-wide
      -- item count grows past 13 with each later prayer.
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
      -- A late offline adhkar completion for yesterday changes yesterday's
      -- final places; refresh its snapshot for today's movement arrows.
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

-- Stats keep their old columns and add today flags for local-first merge.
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
  today date := (now() at time zone 'Asia/Damascus')::date;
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
    exists (select 1 from completed cd where cd.category = 'evening' and cd.day = today),
    exists (select 1 from completed cd where cd.category = 'sleep' and cd.day = today),
    exists (select 1 from completed cd where cd.category = 'after_prayer' and cd.day = today),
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
      where c.user_id = me and c.day = today and c.category = 'after_prayer'
        and c.item_id like 'isha:%');
end;
$fn$;

comment on function public.my_adhkar_stats() is
  'The caller''s own streaks and total completed Damascus days for every dhikr category except du''a (morning, evening, sleep, after_prayer, waking), from real recorded items.';

revoke all on function public.my_adhkar_stats() from public, anon;
grant execute on function public.my_adhkar_stats() to authenticated;

-- Breakdown columns for a truthful points-source card (each source by name).
alter table public.global_points_days
  add column if not exists morning_points integer not null default 0,
  add column if not exists evening_points integer not null default 0,
  add column if not exists sleep_points integer not null default 0,
  add column if not exists after_prayer_points integer not null default 0,
  add column if not exists waking_points integer not null default 0;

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

  daily_total := wird_points_value + extra_points_value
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
      referral_points, morning_points, evening_points, sleep_points,
      after_prayer_points, waking_points
    )
    values (
      p_user, p_day, total_value, counted_pages, wird_pages_distinct,
      wird_points_value, extra_pages_distinct, extra_points_value,
      adhkar_points_value, streak_points_value, reward_points_value,
      referral_points_value, morning_points, evening_points,
      sleep_points_value, after_prayer_points_value, waking_points_value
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
          waking_points = excluded.waking_points;
  end if;

  perform public.sync_global_totals_counters(p_user);
  perform public.enqueue_freeze_available(p_user);
  perform public.evaluate_user_badges(p_user);
  perform public.evaluate_leader_badge();
end;
$fn$;

drop function if exists public.my_points_sources();
drop function if exists public.my_points_sources_today();

create function public.my_points_sources_today()
returns table (
  wird integer, extra integer, adhkar integer, streak integer,
  rewards integer, total integer,
  morning integer, evening integer, sleep integer, after_prayer integer,
  waking integer, adhkar_other integer, weekly integer, invitations integer,
  adjustments integer, losses integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with me as (select auth.uid() as uid),
  today as (select (now() at time zone 'Asia/Damascus')::date as day),
  g as (
    select * from public.global_points_days x
    where x.user_id = (select uid from me)
      and x.day = (select day from today)
  ),
  adj as (
    select
      coalesce(sum(a.points_delta) filter (where a.points_delta > 0), 0)::int as pos,
      coalesce(sum(a.points_delta) filter (where a.points_delta < 0), 0)::int as neg
    from public.member_adjustments a
    where a.user_id = (select uid from me)
      and a.day = (select day from today)
  )
  select
    coalesce((select wird_points from g), 0),
    coalesce((select extra_points from g), 0),
    coalesce((select adhkar_points from g), 0),
    coalesce((select streak_points from g), 0),
    (coalesce((select reward_points + referral_points from g), 0)
      + (select pos + neg from adj)),
    (coalesce((select points from g), 0) + (select pos + neg from adj)),
    coalesce((select morning_points from g), 0),
    coalesce((select evening_points from g), 0),
    coalesce((select sleep_points from g), 0),
    coalesce((select after_prayer_points from g), 0),
    coalesce((select waking_points from g), 0),
    greatest(
      coalesce((select adhkar_points from g), 0)
      - (coalesce((select morning_points + evening_points + sleep_points
                         + after_prayer_points + waking_points from g), 0)),
      0
    ),
    coalesce((select reward_points from g), 0),
    coalesce((select referral_points from g), 0),
    (select pos from adj),
    (select neg from adj)
  where exists (select 1 from me);
$fn$;

comment on function public.my_points_sources_today() is
  'Every source of today''s points by name (wird, extra, adhkar groups, streak, rewards, invitations, adjustments, losses); total equals the ranking day row.';

revoke all on function public.my_points_sources_today() from public, anon;
grant execute on function public.my_points_sources_today() to authenticated;

create function public.my_points_sources()
returns table (
  wird integer, extra integer, adhkar integer, streak integer,
  rewards integer, total integer,
  morning integer, evening integer, sleep integer, after_prayer integer,
  waking integer, adhkar_other integer, weekly integer, invitations integer,
  adjustments integer, losses integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with me as (select auth.uid() as uid),
  g as (
    select
      coalesce(sum(wird_points), 0)::int as wird,
      coalesce(sum(extra_points), 0)::int as extra,
      coalesce(sum(adhkar_points), 0)::int as adhkar,
      coalesce(sum(streak_points), 0)::int as streak,
      coalesce(sum(reward_points), 0)::int as weekly,
      coalesce(sum(referral_points), 0)::int as invitations,
      coalesce(sum(points), 0)::int as points,
      coalesce(sum(morning_points), 0)::int as morning,
      coalesce(sum(evening_points), 0)::int as evening,
      coalesce(sum(sleep_points), 0)::int as sleep,
      coalesce(sum(after_prayer_points), 0)::int as after_prayer,
      coalesce(sum(waking_points), 0)::int as waking
    from public.global_points_days x
    where x.user_id = (select uid from me)
  ),
  adj as (
    select
      coalesce(sum(a.points_delta) filter (where a.points_delta > 0), 0)::int as pos,
      coalesce(sum(a.points_delta) filter (where a.points_delta < 0), 0)::int as neg
    from public.member_adjustments a
    where a.user_id = (select uid from me)
  )
  select
    g.wird,
    g.extra,
    g.adhkar,
    g.streak,
    (g.weekly + g.invitations + adj.pos + adj.neg),
    (g.points + adj.pos + adj.neg),
    g.morning,
    g.evening,
    g.sleep,
    g.after_prayer,
    g.waking,
    greatest(g.adhkar - (g.morning + g.evening + g.sleep + g.after_prayer + g.waking), 0),
    g.weekly,
    g.invitations,
    adj.pos,
    adj.neg
  from g, adj, me
  where me.uid is not null;
$fn$;

comment on function public.my_points_sources() is
  'Every lifetime source of points by name; total equals the ranking total (global days plus adjustments).';

revoke all on function public.my_points_sources() from public, anon;
grant execute on function public.my_points_sources() to authenticated;
