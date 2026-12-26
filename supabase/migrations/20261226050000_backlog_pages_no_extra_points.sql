-- Owner economy adjustments (2026-12-26):
--   * Backlog pages count in the pages total (capped 60/day) but earn 0 points;
--     page points use only the billable due range.
--   * Extra reading pays 1 point per page up to 30 pages/day (was 15).
--   * Streak points are unlimited and sublinear: ceil(sqrt(streak days));
--     no 10-point cap and no flat 1 point per day.
--   * Full-week bonus is 15 points (was 30), future closes only.
--   * Invitations confirm after the invitee's first completed wird (was 3
--     distinct days); existing pending referrals are re-evaluated now.
-- Other rules/caps unchanged. The repair run recomputes launch days.
--
-- Run the existing backfill repair again so completed catch-up days from
-- 2026-12-25 have their points recomputed under this rule (their pages stay).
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

    -- Billable pages for points: today's due portion (or the member's own next
    -- pages when ahead), never backlog pages. Backlog pages still count in the
    -- pages total above, but they earn no page points — missing a day must not
    -- pay like reading today's wird.
    select count(distinct pr.page)
    into billable_wird_pages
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
      wird_points_value := least(2 * least(billable_wird_pages, 20) + 10, 50);
      extra_points_value := least(extra_pages_distinct, 30);

      select coalesce(max(m.personal_streak), 0)::int into streak_value
      from public.group_members m
      where m.user_id = p_user and not m.is_banned;
      -- Unlimited, sublinear streak reward: ceil(sqrt(days)).
      -- 1 day = 1, 10 days = 4, 100 days = 10, 1000 days = 32 — never capped,
      -- and never a flat 1 point for every consecutive day.
      streak_points_value := ceil(
        sqrt(greatest(streak_value, 1)::double precision)
      )::int;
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
-- 7. Full-week bonus lowered to 15
-- ===========================================================================
create or replace function public.close_season(
  p_kind text,
  p_day date
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  period text := case p_kind when 'week' then 'weekly' else 'monthly' end;
  bounds record;
  r record;
  inserted integer;
begin
  if p_kind = 'week' then
    if extract(dow from p_day)::int <> 5 then
      raise exception 'not_week_end' using errcode = '22023';
    end if;
  elsif p_kind = 'month' then
    if p_day <> (
      date_trunc('month', p_day) + interval '1 month - 1 day'
    )::date then
      raise exception 'not_month_end' using errcode = '22023';
    end if;
  else
    raise exception 'invalid_kind' using errcode = '22023';
  end if;

  select * into bounds from public.season_bounds(period, p_day);
  if exists (
    select 1 from public.season_closures sc
    where sc.kind = p_kind and sc.season_key = bounds.season_key
  ) then
    return;
  end if;

  if p_kind = 'week' then
    for r in
      select x.user_id
      from (
        select a.user_id
        from public.daily_assignments a
        join public.group_members m
          on m.group_id = a.group_id and m.user_id = a.user_id
         and not m.is_banned
        where a.assignment_date between bounds.start_day and bounds.end_day
          and a.status = 'completed'
        group by a.user_id
        having count(distinct a.assignment_date) = 7
      ) x
    loop
      insert into public.weekly_bonuses (user_id, week_start, points)
      values (r.user_id, bounds.start_day, 15)
      on conflict (user_id, week_start) do nothing;
      get diagnostics inserted = row_count;
      if inserted > 0 then
        perform public.recompute_user_day(r.user_id, p_day);
        perform public.award_badge(
          r.user_id, 'perfect_week',
          public.badge_reason('perfect_week'),
          'season:perfect_week:' || bounds.season_key || ':' || r.user_id,
          1
        );
      end if;
    end loop;
  end if;

  for r in
    select * from public.season_standings(bounds.start_day, bounds.end_day)
    where place <= 10
  loop
    if r.place = 1 then
      perform public.award_badge(
        r.user_id,
        case when p_kind = 'week' then 'champion_week' else 'champion_month' end,
        public.badge_reason(case when p_kind = 'week'
          then 'champion_week' else 'champion_month' end),
        'season:' || p_kind || ':champion:' || bounds.season_key
          || ':' || r.user_id,
        1
      );
    end if;
    if r.place <= 3 then
      perform public.award_badge(
        r.user_id, 'top_three', public.badge_reason('top_three'),
        'season:' || p_kind || ':top_three:' || bounds.season_key
          || ':' || r.user_id,
        1
      );
    end if;
    perform public.award_badge(
      r.user_id, 'top_ten', public.badge_reason('top_ten'),
      'season:' || p_kind || ':top_ten:' || bounds.season_key
        || ':' || r.user_id,
      1
    );
  end loop;

  insert into public.season_closures (kind, season_key, start_day, end_day)
  values (p_kind, bounds.season_key, bounds.start_day, bounds.end_day)
  on conflict (kind, season_key) do nothing;
end;
$fn$;


revoke all on function public.close_season(text, date)
  from public, anon, authenticated;

-- ===========================================================================
-- 8. Invitations confirm on the first completed wird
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
  ) >= 1;
$fn$;


revoke all on function public.referral_qualifies(uuid)
  from public, anon, authenticated;

do $referrals$
declare
  r record;
  u uuid;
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
  end loop;
  for u in
    select distinct inviter_id from public.referrals
    where inviter_id is not null and status = 'confirmed'
  loop
    perform public.sync_global_totals_counters(u);
    perform public.evaluate_user_badges(u);
  end loop;
end;
$referrals$;

select public.backfill_completion_pages(date '2026-12-25');
