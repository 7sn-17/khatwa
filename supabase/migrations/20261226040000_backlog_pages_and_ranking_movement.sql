-- Backlog pages count on completion + truthful ranking movement.
--
-- 1. Completing a catch-up assignment credits and counts its FULL range
--    (backlog + today's portion) — pages and points — instead of only today's
--    due portion. Existing completed catch-up days since launch are repaired by
--    the updated backfill_completion_pages() (run below).
-- 2. Movement arrows compare the live place with yesterday's ranking_places
--    snapshot on every day (including a new week/month's first day), instead of
--    forcing 0 outside the current season. Late yesterday writes refresh
--    yesterday's snapshot, and past-day all-time snapshots are computed from
--    dated facts rather than today's live totals.
--
-- The existing daily points cap (wird pages up to 20 pages, daily ceiling 100),
-- pages cap 60/day, once-per-day-per-page rule, freeze rule and reward bonuses
-- are unchanged.

-- ===========================================================================
-- 1. Backlog pages count like every other assigned page
-- ===========================================================================
-- The reported defect: a member with unread backlog finished the whole
-- assignment (backlog + today's due portion), but only today's portion was
-- credited (e.g. 5 pages) while the pages actually read before it were ignored.
-- The assignment's full range (start_page..end_page) is the member's wird for
-- the day and every page in it is now credited and counted — pages and points —
-- once per member/day across groups, under the existing 20-page points cap and
-- 60-page daily cap.
create or replace function public.credit_assignment_pages(p_assignment uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  inserted integer := 0;
begin
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at
  )
  select
    a.user_id,
    a.assignment_date,
    p.page,
    a.group_id,
    coalesce(a.completed_at, now()),
    coalesce(a.completed_at, now())
  from public.daily_assignments a
  cross join lateral generate_series(a.start_page, a.end_page) as p(page)
  where a.id = p_assignment
    and a.status = 'completed'
    and p.page between 1 and 604
  on conflict (user_id, day, page) do nothing;
  get diagnostics inserted = row_count;
  return inserted;
end;
$fn$;

revoke all on function public.credit_assignment_pages(uuid)
  from public, anon, authenticated;

-- ===========================================================================
-- 2. Day recomputation counts the full completed assignment range
-- ===========================================================================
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
    -- Credited pages: every page of a completed assignment counts (the full
    -- assignment range, including backlog and ahead pages). The PK on
    -- page_reads makes one page count once per member/day across every group.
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
      and pr.page between a.start_page and a.end_page;

    if wird_done then
      -- Extra pages: pages in completed bids that are not already credited to
      -- a completed assignment. Distinct across every bid and group.
      select count(distinct pr.page)
      into extra_pages_distinct
      from public.page_reads pr
      join public.bids b
        on b.user_id = pr.user_id
       and b.day = pr.day
       and b.status = 'completed'
      join public.daily_assignments a
        on a.id = b.assignment_id and a.status = 'completed'
      join public.group_members m
        on m.group_id = a.group_id and m.user_id = a.user_id
       and not m.is_banned
      where pr.user_id = p_user
        and pr.day = p_day
        and pr.page between b.bid_start_page and b.bid_end_page
        and not exists (
          select 1
          from public.page_reads pr2
          join public.daily_assignments a2
            on a2.user_id = pr2.user_id
           and a2.assignment_date = pr2.day
           and a2.status = 'completed'
          join public.group_members m2
            on m2.group_id = a2.group_id and m2.user_id = a2.user_id
           and not m2.is_banned
          where pr2.user_id = p_user
            and pr2.day = p_day
            and pr2.page = pr.page
            and pr2.page between a2.start_page and a2.end_page
        );
    end if;

    counted_pages := least(wird_pages_distinct + extra_pages_distinct, 60);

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
      p_user, p_day, total_value, counted_pages, wird_pages_distinct,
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

  perform public.sync_global_totals_counters(p_user);
  perform public.enqueue_freeze_available(p_user);
  perform public.evaluate_user_badges(p_user);
  perform public.evaluate_leader_badge();
end;
$fn$;


revoke all on function public.recompute_user_day(uuid, date)
  from public, anon, authenticated;

-- ===========================================================================
-- 3. Backfill repair covers backlog pages too (idempotent)
-- ===========================================================================
create or replace function public.backfill_completion_pages(
  p_launch date default date '2026-12-25'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_launch date := coalesce(p_launch, date '2026-12-25');
  v_users integer := 0;
  v_days integer := 0;
  v_assign_missing integer := 0;
  v_bid_missing integer := 0;
  v_closed integer := 0;
  v_changed integer;
  v_today date := (now() at time zone 'Asia/Damascus')::date;
  r record;
  u uuid;
  v_summary jsonb;
begin
  drop table if exists pg_temp._ranking_backfill_affected;
  create temp table _ranking_backfill_affected (
    user_id uuid not null,
    day date not null,
    primary key (user_id, day)
  ) on commit drop;

  insert into _ranking_backfill_affected (user_id, day)
  select x.user_id, x.day
  from (
    select a.user_id, a.assignment_date as day
    from public.daily_assignments a
    where a.assignment_date >= v_launch and a.status = 'completed'
    union
    select b.user_id, b.day
    from public.bids b
    join public.daily_assignments a on a.id = b.assignment_id
    where b.day >= v_launch and b.status = 'completed'
      and a.status = 'completed'
    union
    select g.user_id, g.day
    from public.global_points_days g
    where g.day >= v_launch
  ) x
  on conflict do nothing;

  drop table if exists pg_temp._ranking_backfill_before;
  create temp table _ranking_backfill_before on commit drop as
  select
    a.user_id,
    a.day,
    coalesce(g.points, 0)::int as points,
    coalesce(g.pages, 0)::int as pages
  from _ranking_backfill_affected a
  left join public.global_points_days g
    on g.user_id = a.user_id and g.day = a.day;

  -- Count assignments whose full assigned page set is incomplete (including
  -- backlog pages, which older builds did not credit).
  select count(*)::int into v_assign_missing
  from (
    select
      a.id,
      greatest(a.end_page - a.start_page + 1, 0) as expected,
      (
        select count(*)
        from public.page_reads pr
        where pr.user_id = a.user_id
          and pr.day = a.assignment_date
          and pr.page between a.start_page and a.end_page
      ) as have
    from public.daily_assignments a
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    where a.status = 'completed' and a.assignment_date >= v_launch
  ) x
  where x.have < x.expected;

  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at
  )
  select
    a.user_id,
    a.assignment_date,
    p.page,
    a.group_id,
    coalesce(a.completed_at, now()),
    coalesce(a.completed_at, now())
  from public.daily_assignments a
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
  cross join lateral generate_series(
    a.start_page, a.end_page
  ) as p(page)
  where a.status = 'completed'
    and a.assignment_date >= v_launch
    and a.end_page >= a.start_page
    and p.page between 1 and 604
  on conflict (user_id, day, page) do nothing;

  -- Count completed bids whose credited page set is incomplete. A measured
  -- session's `extra_pages` is the number of pages it really counted, so a
  -- gap is never filled by guessing beyond that count.
  with completed_bids as (
    select
      b.id,
      b.user_id,
      b.day,
      b.group_id,
      b.bid_start_page,
      b.bid_end_page,
      b.extra_pages,
      (
        select count(*)
        from public.page_reads pr
        where pr.user_id = b.user_id
          and pr.day = b.day
          and pr.page between b.bid_start_page and b.bid_end_page
      ) as have
    from public.bids b
    join public.daily_assignments a
      on a.id = b.assignment_id and a.status = 'completed'
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    where b.status = 'completed' and b.day >= v_launch
  )
  select count(*)::int into v_bid_missing
  from completed_bids
  where have < extra_pages;

  with completed_bids as (
    select
      b.id,
      b.user_id,
      b.day,
      b.group_id,
      b.bid_start_page,
      b.bid_end_page,
      b.extra_pages,
      (
        select count(*)
        from public.page_reads pr
        where pr.user_id = b.user_id
          and pr.day = b.day
          and pr.page between b.bid_start_page and b.bid_end_page
      ) as have
    from public.bids b
    join public.daily_assignments a
      on a.id = b.assignment_id and a.status = 'completed'
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    where b.status = 'completed' and b.day >= v_launch
  ),
  need as (
    select id, user_id, day, group_id, bid_start_page, bid_end_page,
           greatest(extra_pages - have, 0) as need
    from completed_bids
    where have < extra_pages
  ),
  missing as (
    select
      n.id,
      n.user_id,
      n.day,
      n.group_id,
      p.page,
      row_number() over (partition by n.id order by p.page) as rn
    from need n
    cross join lateral generate_series(
      n.bid_start_page, n.bid_end_page
    ) as p(page)
    where not exists (
      select 1 from public.page_reads pr
      where pr.user_id = n.user_id
        and pr.day = n.day
        and pr.page = p.page
    )
  )
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at
  )
  select m.user_id, m.day, m.page, m.group_id, now(), now()
  from missing m
  join need n on n.id = m.id and m.rn <= n.need
  on conflict (user_id, day, page) do nothing;

  -- Recompute every affected day; the recompute itself refreshes global_totals
  -- through its trigger and evaluates one-time badges.
  for r in
    select user_id, day from _ranking_backfill_affected
    order by day, user_id
  loop
    perform public.recompute_user_day(r.user_id, r.day);
  end loop;

  select count(*)::int, count(distinct a.user_id)::int
    into v_days, v_users
  from _ranking_backfill_affected a
  join _ranking_backfill_before b
    on b.user_id = a.user_id and b.day = a.day
  left join public.global_points_days g
    on g.user_id = a.user_id and g.day = a.day
  where coalesce(g.points, 0) <> b.points
     or coalesce(g.pages, 0) <> b.pages;

  for u in
    select distinct user_id from _ranking_backfill_affected
  loop
    perform public.refresh_global_total_for(u);
    perform public.sync_global_totals_counters(u);
    perform public.evaluate_user_badges(u);
  end loop;
  perform public.evaluate_leader_badge();

  -- Keep yesterday's movement snapshot truthful after a backfill.
  for r in
    select distinct day from _ranking_backfill_affected
    where day < v_today
    order by day
  loop
    perform public.snapshot_ranking_places(r.day);
  end loop;

  -- Reconcile closed seasons whose range includes a corrected day.
  for r in
    select sc.kind, sc.season_key, sc.start_day, sc.end_day
    from public.season_closures sc
    where sc.start_day is not null
      and sc.end_day >= v_launch
      and exists (
        select 1 from _ranking_backfill_affected a
        where a.day between sc.start_day and sc.end_day
      )
    order by sc.end_day, sc.kind
  loop
    v_changed := public.reconcile_season_badges(
      r.kind, r.season_key, r.start_day, r.end_day
    );
    if v_changed > 0 then
      v_closed := v_closed + 1;
    end if;
  end loop;

  v_summary := jsonb_build_object(
    'launch_day', v_launch,
    'users_fixed', v_users,
    'days_fixed', v_days,
    'assignments_backfilled', v_assign_missing,
    'bids_backfilled', v_bid_missing,
    'closed_seasons_reconciled', v_closed
  );

  insert into public.ranking_backfill_log (
    launch_day, users_fixed, days_fixed, assignments_backfilled,
    bids_backfilled, closed_seasons_reconciled, details
  )
  values (
    v_launch, v_users, v_days, v_assign_missing, v_bid_missing, v_closed,
    v_summary
  );

  raise notice 'ranking completion-page backfill: %', v_summary;
  return v_summary;
end;
$fn$;


revoke all on function public.backfill_completion_pages(date)
  from public, anon, authenticated;

-- ===========================================================================
-- 4. Late finishes refresh yesterday's movement snapshot
-- ===========================================================================
create or replace function public.complete_wird(
  p_assignment uuid,
  p_idempotency_key text,
  p_client_time timestamp with time zone default null
)
returns public.daily_assignments
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  a public.daily_assignments;
  effective timestamptz;
  inserted integer;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_idempotency_key is null
     or char_length(p_idempotency_key) not between 8 and 128 then
    raise exception 'invalid_key' using errcode = '22023';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;
  if a.status = 'completed' then
    return a;
  end if;
  if a.status = 'frozen' then
    raise exception 'day_frozen' using errcode = 'P0001';
  end if;

  effective := coalesce(least(p_client_time, now()), now());

  if a.assignment_date
       < (now() at time zone 'Asia/Damascus')::date - 1 then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;
  if (effective at time zone 'Asia/Damascus')::date <> a.assignment_date then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;

  insert into public.completions (
    assignment_id, user_id, idempotency_key, completed_at_server,
    completed_at_client
  )
  values (a.id, me, p_idempotency_key, now(), p_client_time)
  on conflict (assignment_id) do nothing;
  get diagnostics inserted = row_count;

  select * into a from public.daily_assignments where id = a.id;

  if exists (
    select 1 from public.group_day_results r
    where r.group_id = a.group_id and r.day = a.assignment_date
  ) then
    perform public.finalize_group_day(a.group_id, a.assignment_date, false);
    if exists (
      select 1 from public.group_day_results r
      where r.group_id = a.group_id and r.day = a.assignment_date + 1
    ) then
      perform public.finalize_group_day(a.group_id, a.assignment_date + 1, false);
    end if;
    perform public.recompute_streaks(a.group_id);
  end if;

  if inserted > 0 then
    perform public.prune_notifications();
    perform public.poke_notifier();
    -- A late offline finish for yesterday changes yesterday's final places;
    -- refresh its snapshot so today's movement arrows compare with the truth.
    if a.assignment_date < (now() at time zone 'Asia/Damascus')::date then
      perform public.snapshot_ranking_places(a.assignment_date);
    end if;
  end if;

  return a;
end;
$fn$;


revoke all on function public.complete_wird(uuid, text, timestamptz)
  from public, anon;
grant execute on function public.complete_wird(uuid, text, timestamptz)
  to authenticated;

comment on function public.complete_wird(uuid, text, timestamptz) is
  'Marks the caller''s own assignment finished, idempotent per assignment. The day is the assignment''s own and no older than yesterday (Damascus); a frozen day is refused; completion credits the full assignment range (backlog included) immediately and refreshes yesterday''s movement snapshot when a late finish lands.';

-- ===========================================================================
-- 5. Late offline adhkar completions refresh yesterday's movement snapshot
-- ===========================================================================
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

  if completed_at > now() then
    completed_at := now();
  end if;
  if completed_at < now() - interval '48 hours' then
    raise exception 'too_old' using errcode = 'P0001';
  end if;
  if started_at is null or started_at > completed_at then
    started_at := completed_at;
  end if;
  -- A client-supplied start older than the offline window cannot be used to
  -- defeat the human-speed check.
  if started_at < completed_at - interval '48 hours' then
    started_at := completed_at;
  end if;

  if p_repeat > 1
     and completed_at - started_at < ((p_repeat - 1) * interval '250 milliseconds') then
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
    select count(*)::int, max(c.total_items)::int
      into v_done, v_total
    from public.adhkar_item_completions c
    where c.user_id = me and c.day = v_day and c.category = p_category;
    if v_done = v_total or v_done = ((v_total + 1) / 2) then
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

-- ===========================================================================
-- 6. Movement is always against yesterday's real snapshot
-- ===========================================================================
create or replace function public.get_ranking_board(
  p_classification text,
  p_period text default 'weekly',
  p_limit integer default 100,
  p_offset integer default 0,
  p_day date default null
)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  place integer,
  value bigint,
  movement integer,
  active_days integer,
  pages bigint,
  is_me boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  d date := coalesce(p_day, (now() at time zone 'Asia/Damascus')::date);
  per text := case when p_classification = 'streak'
    then 'all_time' else coalesce(p_period, 'all_time') end;
  prev_day date := d - 1;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_classification is null or p_classification not in (
    'pages', 'points', 'khatmahs', 'streak', 'invitations'
  ) then
    raise exception 'invalid_classification' using errcode = '22023';
  end if;
  if per not in ('weekly', 'monthly', 'all_time') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;


  return query
  with vals as (
    select * from public.ranking_values(d, p_classification, per)
  ),
  ranked as (
    select
      v.user_id, v.value, v.active_days, v.pages,
      rank() over (
        order by v.value desc, v.active_days desc, v.pages desc
      )::int as place
    from vals v
    where v.value > 0
  )
  select
    r.user_id,
    p.display_name,
    p.avatar_url,
    r.place,
    r.value,
    -- Movement always compares today's live place with the previous day's
    -- snapshot (including the first day of a new week/month: the previous
    -- day's snapshot exists and is the real baseline; forcing 0 there made
    -- every row read «ثابت» all day). New entrants with no prior snapshot are
    -- stable (0).
    coalesce((
      select rp.place from public.ranking_places rp
      where rp.day = prev_day
        and rp.classification = p_classification
        and rp.period = per
        and rp.user_id = r.user_id
    ), r.place) - r.place as movement,
    r.active_days,
    r.pages,
    r.user_id = me as is_me
  from ranked r
  join public.profiles p on p.id = r.user_id
  order by r.place, r.value desc, r.active_days desc, r.pages desc, r.user_id
  limit least(greatest(coalesce(p_limit, 100), 1), 200)
  offset greatest(coalesce(p_offset, 0), 0);
end;
$fn$;

comment on function public.get_ranking_board(text, text, integer, integer, date)
  is 'The app-wide ranking board for a classification (pages, points, khatmahs, streak, invitations) and fixed season (weekly Sat-Fri, monthly, all_time), with movement since yesterday from ranking_places.';


revoke all on function public.get_ranking_board(text, text, integer, integer, date)
  from public, anon;
grant execute on function public.get_ranking_board(text, text, integer, integer, date)
  to authenticated;

comment on function public.get_ranking_board(text, text, integer, integer, date)
  is 'The app-wide ranking board for a classification (pages, points, khatmahs, streak, invitations) and fixed season (weekly Sat-Fri, monthly, all_time). Movement compares the live place with the previous day''s ranking_places snapshot on every day, including a season''s first day; 0 only when no prior snapshot exists for the member.';

-- ===========================================================================
-- 6b. Badge withdrawal at count 1 deletes the row (CHECK count >= 1)
-- ===========================================================================
create or replace function public.reconcile_season_badges(
  p_kind text,
  p_season_key text,
  p_start date,
  p_end date
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  award_kind text;
  badge text;
  old_users uuid[];
  new_users uuid[];
  u uuid;
  changed integer := 0;
begin
  foreach award_kind in array array['champion', 'top_three', 'top_ten'] loop
    badge := case award_kind
      when 'champion' then case p_kind
        when 'week' then 'champion_week' else 'champion_month' end
      when 'top_three' then 'top_three'
      else 'top_ten'
    end;

    select coalesce(array_agg(distinct x.user_id), '{}'::uuid[])
      into old_users
    from (
      select split_part(bc.event_key, ':', 6)::uuid as user_id
      from public.badge_celebrations bc
      where bc.event_key like
        'season:' || p_kind || ':' || award_kind || ':'
          || p_season_key || ':%'
        and split_part(bc.event_key, ':', 6) <> ''
    ) x;

    select coalesce(array_agg(r2.user_id), '{}'::uuid[])
      into new_users
    from public.season_standings(p_start, p_end) r2
    where (award_kind = 'champion' and r2.place = 1)
       or (award_kind = 'top_three' and r2.place <= 3)
       or (award_kind = 'top_ten' and r2.place <= 10);

    foreach u in array old_users loop
      if not (u = any(new_users)) then
        -- Remove the award when its last copy is being withdrawn; the table
        -- CHECK requires count >= 1, so decrementing 1 -> 0 must be a delete.
        delete from public.badge_awards ba
          where ba.user_id = u and ba.badge_id = badge and ba.count <= 1;
        update public.badge_awards ba
          set count = ba.count - 1
          where ba.user_id = u and ba.badge_id = badge and ba.count > 1;
        delete from public.badge_celebrations bc
          where bc.user_id = u
            and bc.event_key = 'season:' || p_kind || ':' || award_kind
              || ':' || p_season_key || ':' || u::text;
        changed := changed + 1;
      end if;
    end loop;

    foreach u in array new_users loop
      if not (u = any(old_users)) then
        perform public.award_badge(
          u, badge, public.badge_reason(badge),
          'season:' || p_kind || ':' || award_kind || ':'
            || p_season_key || ':' || u::text,
          1
        );
        changed := changed + 1;
      end if;
    end loop;
  end loop;
  return changed;
end;
$fn$;


revoke all on function public.reconcile_season_badges(text, text, date, date)
  from public, anon, authenticated;

-- ===========================================================================
-- 7. Historical all-time values for truthful past-day snapshots
-- ===========================================================================
create or replace function public.ranking_values(
  p_day date,
  p_classification text,
  p_period text
)
returns table (
  user_id uuid,
  value bigint,
  active_days integer,
  pages bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  per text := case when p_classification = 'streak'
    then 'all_time' else coalesce(p_period, 'all_time') end;
  bounds record;
begin
  if p_classification is null or p_classification not in (
    'pages', 'points', 'khatmahs', 'streak', 'invitations'
  ) then
    raise exception 'invalid_classification' using errcode = '22023';
  end if;
  if per not in ('weekly', 'monthly', 'all_time') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;

  -- Past all-time snapshots must describe that day, not today: compute the
  -- lifetime board as of p_day from dated facts when p_day is before today.
  if p_day < (now() at time zone 'Asia/Damascus')::date then
    if p_classification = 'pages' then
      return query
      with totals as (
        select g.user_id, sum(g.pages)::bigint as pages,
               count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
        from public.global_points_days g
        where g.day <= p_day
        group by g.user_id
      )
      select t.user_id, t.pages, t.active_days, t.pages
      from totals t
      join public.profiles p on p.id = t.user_id
      where t.pages > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = t.user_id
      );
    elsif p_classification = 'points' then
      return query
      with totals as (
        select g.user_id, sum(g.points)::bigint as points,
               sum(g.pages)::bigint as pages,
               count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
        from public.global_points_days g
        where g.day <= p_day
        group by g.user_id
      )
      select t.user_id, t.points, t.active_days, t.pages
      from totals t
      join public.profiles p on p.id = t.user_id
      where t.points > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = t.user_id
      );
    elsif p_classification = 'khatmahs' then
      return query
      with totals as (
        select g.user_id, sum(g.pages)::bigint as pages,
               count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
        from public.global_points_days g
        where g.day <= p_day
        group by g.user_id
      ),
      khat as (
        select km.user_id, count(*)::bigint as value
        from public.khatmah_members km
        join public.khatmahs k on k.id = km.khatmah_id
        where k.finished_day <= p_day
        group by km.user_id
      )
      select k.user_id, k.value, coalesce(t.active_days, 0), coalesce(t.pages, 0)
      from khat k
      left join totals t on t.user_id = k.user_id
      join public.profiles p on p.id = k.user_id
      where k.value > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = k.user_id
      );
    elsif p_classification = 'invitations' then
      return query
      with totals as (
        select g.user_id, sum(g.pages)::bigint as pages,
               count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
        from public.global_points_days g
        where g.day <= p_day
        group by g.user_id
      ),
      invites as (
        select r.inviter_id as user_id, count(*)::bigint as value
        from public.referrals r
        where r.status = 'confirmed'
          and r.inviter_id is not null
          and (r.confirmed_at at time zone 'Asia/Damascus')::date <= p_day
        group by r.inviter_id
      )
      select i.user_id, i.value, coalesce(t.active_days, 0), coalesce(t.pages, 0)
      from invites i
      left join totals t on t.user_id = i.user_id
      join public.profiles p on p.id = i.user_id
      where i.value > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = i.user_id
      );
    else
      -- Historical streak is not stored per day; keep the live counter.
      return query
      select gt.user_id, gt.streak::bigint, gt.active_days, gt.pages
      from public.global_totals gt
      join public.profiles p on p.id = gt.user_id
      where gt.streak > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      );
    end if;
    return;
  end if;

  if per = 'all_time' then
    if p_classification = 'pages' then
      return query
      select gt.user_id, gt.pages, gt.active_days, gt.pages
      from public.global_totals gt
      join public.profiles p on p.id = gt.user_id
      where gt.pages > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      );
    elsif p_classification = 'points' then
      return query
      select gt.user_id, gt.points, gt.active_days, gt.pages
      from public.global_totals gt
      join public.profiles p on p.id = gt.user_id
      where gt.points > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      );
    elsif p_classification = 'khatmahs' then
      return query
      select gt.user_id, gt.khatmahs::bigint, gt.active_days, gt.pages
      from public.global_totals gt
      join public.profiles p on p.id = gt.user_id
      where gt.khatmahs > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      );
    elsif p_classification = 'streak' then
      return query
      select gt.user_id, gt.streak::bigint, gt.active_days, gt.pages
      from public.global_totals gt
      join public.profiles p on p.id = gt.user_id
      where gt.streak > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      );
    else
      return query
      select gt.user_id, gt.invitations::bigint, gt.active_days, gt.pages
      from public.global_totals gt
      join public.profiles p on p.id = gt.user_id
      where gt.invitations > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      );
    end if;
    return;
  end if;

  select * into bounds from public.season_bounds(per, p_day);

  if p_classification = 'pages' then
    return query
    with totals as (
      select
        g.user_id,
        sum(g.pages)::bigint as pages,
        count(*) filter (where g.points > 0 or g.pages > 0)::int
          as active_days
      from public.global_points_days g
      where g.day between bounds.start_day and bounds.end_day
      group by g.user_id
    )
    select t.user_id, t.pages, t.active_days, t.pages
    from totals t
    join public.profiles p on p.id = t.user_id
    where t.pages > 0 and not exists (
      select 1 from public.blocked_users b where b.user_id = t.user_id
    );
  elsif p_classification = 'points' then
    return query
    with totals as (
      select
        g.user_id,
        sum(g.points)::bigint as points,
        sum(g.pages)::bigint as pages,
        count(*) filter (where g.points > 0 or g.pages > 0)::int
          as active_days
      from public.global_points_days g
      where g.day between bounds.start_day and bounds.end_day
      group by g.user_id
    )
    select t.user_id, t.points, t.active_days, t.pages
    from totals t
    join public.profiles p on p.id = t.user_id
    where t.points > 0 and not exists (
      select 1 from public.blocked_users b where b.user_id = t.user_id
    );
  elsif p_classification = 'khatmahs' then
    return query
    with totals as (
      select
        g.user_id,
        sum(g.pages)::bigint as pages,
        count(*) filter (where g.points > 0 or g.pages > 0)::int
          as active_days
      from public.global_points_days g
      where g.day between bounds.start_day and bounds.end_day
      group by g.user_id
    ),
    khat as (
      select km.user_id, count(*)::bigint as value
      from public.khatmah_members km
      join public.khatmahs k on k.id = km.khatmah_id
      where k.finished_day between bounds.start_day and bounds.end_day
      group by km.user_id
    )
    select k.user_id, k.value, coalesce(t.active_days, 0),
           coalesce(t.pages, 0)
    from khat k
    left join totals t on t.user_id = k.user_id
    join public.profiles p on p.id = k.user_id
    where k.value > 0 and not exists (
      select 1 from public.blocked_users b where b.user_id = k.user_id
    );
  else
    return query
    with totals as (
      select
        g.user_id,
        sum(g.pages)::bigint as pages,
        count(*) filter (where g.points > 0 or g.pages > 0)::int
          as active_days
      from public.global_points_days g
      where g.day between bounds.start_day and bounds.end_day
      group by g.user_id
    ),
    invites as (
      select r.inviter_id as user_id, count(*)::bigint as value
      from public.referrals r
      where r.status = 'confirmed'
        and r.inviter_id is not null
        and (r.confirmed_at at time zone 'Asia/Damascus')::date
            between bounds.start_day and bounds.end_day
      group by r.inviter_id
    )
    select i.user_id, i.value, coalesce(t.active_days, 0),
           coalesce(t.pages, 0)
    from invites i
    left join totals t on t.user_id = i.user_id
    join public.profiles p on p.id = i.user_id
    where i.value > 0 and not exists (
      select 1 from public.blocked_users b where b.user_id = i.user_id
    );
  end if;
end;
$fn$;


revoke all on function public.ranking_values(date, text, text)
  from public, anon, authenticated;

-- Repair completed catch-up days since launch and refresh their snapshots.
select public.backfill_completion_pages(date '2026-12-25');
