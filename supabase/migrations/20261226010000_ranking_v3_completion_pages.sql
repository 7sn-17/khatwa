-- Ranking V3 — pages count when reading is finished, not after a 30-second
-- page-display timer.
--
-- The reported defect: finishing a wird (or confirming extra pages) did not
-- credit the pages classification unless every page had also stayed on screen
-- for 30 seconds. A member who read from their own mushaf, or who read quickly
-- in the app, finished the day and still appeared with zero pages.
--
-- The rule now: **finishing/marking the wird and completing a bid credit their
-- pages immediately**, however the member read. `page_reads` remains the
-- server-side credited-page ledger (one row per member/day/page across all
-- groups), written by the completion paths themselves. `record_page_display`
-- is kept as a harmless no-op for clients shipped before this build.
--
-- This migration also audits and repairs the surrounding ranking pipeline:
--   * only completed assignments/bids count (pending assignments cannot leak
--     pages into the board);
--   * a frozen day cannot be completed;
--   * streak counters are kept live whenever a day or streak is recomputed;
--   * adhkar scoring uses canonical category totals and bounds a client-supplied
--     start time;
--   * past completions blocked by the old 30-second rule are credited back,
--     badges and closed seasons are reconciled where they can still be
--     corrected, and a summary row records how many users/days were fixed.

-- ===========================================================================
-- 1. Legacy page-display RPC becomes a no-op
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
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_page is null or p_page not between 1 and 604 then
    raise exception 'invalid_page' using errcode = '22023';
  end if;
  -- Kept only so an installed pre-1.3.4 client does not receive an error.
  -- Pages are credited by completion; a client display event scores nothing.
  return false;
end;
$fn$;

comment on function public.record_page_display(integer, timestamptz, timestamptz, uuid)
  is 'Legacy no-op kept for clients shipped before 1.3.4. Pages are credited immediately when a wird or bid completes; page-display events no longer score anything.';

revoke all on function public.record_page_display(integer, timestamptz, timestamptz, uuid)
  from public, anon;
grant execute on function public.record_page_display(integer, timestamptz, timestamptz, uuid)
  to authenticated;

-- ===========================================================================
-- 2. Server-side credited pages helpers
-- ===========================================================================

-- Credits the billable pages of a completed assignment (today's due portion,
-- or the next unread pages when the member is ahead). Backlog pages remain
-- unbillable, exactly as before.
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
  cross join lateral generate_series(
    greatest(coalesce(a.due_start_page, a.start_page), a.start_page),
    a.end_page
  ) as p(page)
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

-- Credits a completed bid's pages. For a pledged bid the window length is its
-- `extra_pages`; a measured reader session inserts its exact page set itself
-- (see `record_mazayada_session`).
create or replace function public.credit_bid_pages(p_bid uuid)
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
    b.user_id,
    b.day,
    p.page,
    b.group_id,
    coalesce(b.completed_at, now()),
    coalesce(b.completed_at, now())
  from public.bids b
  cross join lateral generate_series(
    b.bid_start_page,
    least(b.bid_end_page, b.bid_start_page + greatest(b.extra_pages, 1) - 1)
  ) as p(page)
  where b.id = p_bid
    and b.status = 'completed'
    and p.page between 1 and 604
  on conflict (user_id, day, page) do nothing;
  get diagnostics inserted = row_count;
  return inserted;
end;
$fn$;

revoke all on function public.credit_bid_pages(uuid)
  from public, anon, authenticated;

-- ===========================================================================
-- 3. Completion paths credit pages immediately
-- ===========================================================================

-- The completion trigger: mark the assignment completed, credit its pages,
-- advance the pointer and recompute the day. A frozen day is never reopened.
create or replace function public.on_completion_inserted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
begin
  select * into a from public.daily_assignments where id = new.assignment_id;
  if a.id is null then
    return new;
  end if;

  update public.daily_assignments
    set status = 'completed',
        completed_at = coalesce(completed_at, new.completed_at_server)
    where id = a.id
      and status not in ('completed', 'frozen');

  if found then
    update public.group_members
      set personal_page_pointer = greatest(personal_page_pointer, a.end_page)
      where group_id = a.group_id and user_id = a.user_id;

    perform public.credit_assignment_pages(a.id);
    perform public.recompute_streaks(a.group_id);
    perform public.enqueue_friend_finished(a.id);
    perform public.recompute_day_points(a.group_id, a.assignment_date);
  end if;

  return new;
end;
$fn$;

revoke all on function public.on_completion_inserted()
  from public, anon, authenticated;

-- The wird completion RPC: the same hardening as before, plus a frozen day is
-- refused rather than silently converted to a completed day.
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
  end if;

  return a;
end;
$fn$;

revoke all on function public.complete_wird(uuid, text, timestamptz)
  from public, anon;
grant execute on function public.complete_wird(uuid, text, timestamptz)
  to authenticated;

comment on function public.complete_wird(uuid, text, timestamptz) is
  'Marks the caller''s own assignment finished, idempotent per assignment. The day is the assignment''s own and no older than yesterday (Damascus); a frozen day is refused; completion credits the day''s pages immediately.';

-- The pledged-bid confirmation: completing a bid credits its pages at once.
create or replace function public.complete_bid(p_bid uuid)
returns public.bids
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  b public.bids;
  a public.daily_assignments;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into b
  from public.bids
  where id = p_bid and user_id = me
  for update;
  if b.id is null then
    raise exception 'not_your_bid' using errcode = '42501';
  end if;
  if b.status = 'completed' then
    return b;
  end if;
  if b.status <> 'active' then
    raise exception 'bid_not_active' using errcode = 'P0001';
  end if;
  if b.day <> today then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;

  select * into a from public.daily_assignments where id = b.assignment_id;
  if a.status <> 'completed' then
    raise exception 'finish_wird_first' using errcode = 'P0001';
  end if;

  update public.bids
    set status = 'completed', completed_at = now(), updated_at = now()
    where id = b.id
    returning * into b;

  update public.group_members
    set personal_page_pointer = greatest(personal_page_pointer, b.bid_end_page)
    where group_id = b.group_id and user_id = me;

  perform public.credit_bid_pages(b.id);
  perform public.recompute_day_points(b.group_id, b.day);

  return b;
end;
$fn$;

revoke all on function public.complete_bid(uuid) from public, anon;
grant execute on function public.complete_bid(uuid) to authenticated;

-- The measured reader session: credit the exact page set the reader showed,
-- not the gaps between its first and last page.
create or replace function public.record_mazayada_session(
  p_assignment uuid,
  p_pages integer[],
  p_started_at timestamptz,
  p_idempotency_key text
)
returns public.bids
language plpgsql
security definer
set search_path = ''
as $function$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  day_start timestamptz := ((now() at time zone 'Asia/Damascus')::date
    at time zone 'Asia/Damascus');
  a public.daily_assignments;
  m public.group_members;
  existing public.bids;
  floor_page integer;
  counted integer[];
  n integer;
  started timestamptz;
  b public.bids;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;
  if a.assignment_date <> today then
    raise exception 'not_today' using errcode = 'P0001';
  end if;
  if a.status <> 'completed' then
    raise exception 'finish_wird_first' using errcode = 'P0001';
  end if;

  if p_idempotency_key is not null then
    select * into existing
    from public.bids
    where assignment_id = a.id
      and user_id = me
      and idempotency_key = p_idempotency_key;
    if existing.id is not null then
      return existing;
    end if;
  end if;

  select * into m
  from public.group_members
  where group_id = a.group_id and user_id = me;
  floor_page := greatest(a.end_page, coalesce(m.personal_page_pointer, a.end_page));

  select array_agg(p order by p) into counted
  from (
    select distinct p
    from unnest(coalesce(p_pages, '{}'::integer[])) as p
    where p > floor_page and p between 1 and 604
  ) new_pages;
  n := coalesce(array_length(counted, 1), 0);
  if n < 1 then
    raise exception 'nothing_new' using errcode = 'P0001';
  end if;

  update public.bids
    set extra_pages = greatest(1, bid_end_page - counted[n]),
        bid_start_page = least(counted[n] + 1, 604),
        bid_end_page = least(greatest(counted[n] + 1, bid_end_page), 604),
        status = case
          when bid_end_page <= counted[n] then 'cancelled'
          else 'active'
        end,
        updated_at = now()
    where assignment_id = a.id
      and status = 'active'
      and bid_start_page <= counted[n];

  started := coalesce(p_started_at, now());
  if started < day_start then
    started := day_start;
  end if;
  if started > now() then
    started := now();
  end if;

  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status, started_at, completed_at,
    idempotency_key, updated_at
  )
  values (
    a.id, me, a.group_id, a.assignment_date, n,
    counted[1], counted[n], 'completed', started, now(),
    p_idempotency_key, now()
  )
  returning * into b;

  update public.group_members
    set personal_page_pointer = greatest(personal_page_pointer, counted[n])
    where group_id = a.group_id and user_id = me;

  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at
  )
  select
    me, a.assignment_date, p, a.group_id, started, b.completed_at
  from unnest(counted) as p
  where p between 1 and 604
  on conflict (user_id, day, page) do nothing;

  perform public.recompute_day_points(a.group_id, a.assignment_date);
  perform public.enqueue_friend_bid(a.id, n);
  return b;
end;
$function$;

revoke all on function public.record_mazayada_session(uuid, integer[], timestamptz, text)
  from public, anon;
grant execute on function public.record_mazayada_session(uuid, integer[], timestamptz, text)
  to authenticated;

comment on function public.record_mazayada_session(uuid, integer[], timestamptz, text) is
  'Records one measured mazayada session: the pages the reader showed, filtered to what is new (above the member''s own pointer), stored as one completed row on the Damascus day, shrinking any open pledge past what was read, and crediting those exact pages immediately. Idempotent per (assignment, member, key).';

-- Confirming every open pledge credits each newly completed bid's pages.
create or replace function public.complete_mazayada(p_assignment uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  open_count integer;
  furthest integer;
  r record;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;
  if a.assignment_date <> today then
    raise exception 'not_today' using errcode = 'P0001';
  end if;
  if a.status <> 'completed' then
    raise exception 'finish_wird_first' using errcode = 'P0001';
  end if;

  select count(*), max(bid_end_page) into open_count, furthest
  from public.bids
  where assignment_id = a.id and status = 'active';

  if coalesce(open_count, 0) = 0 then
    return 0;
  end if;

  for r in
    update public.bids
      set status = 'completed', completed_at = now(), updated_at = now()
      where assignment_id = a.id and status = 'active'
      returning id
  loop
    perform public.credit_bid_pages(r.id);
  end loop;

  update public.group_members
    set personal_page_pointer = greatest(personal_page_pointer, furthest)
    where group_id = a.group_id and user_id = me;

  perform public.recompute_day_points(a.group_id, a.assignment_date);
  return open_count;
end;
$function$;

revoke all on function public.complete_mazayada(uuid) from public, anon;
grant execute on function public.complete_mazayada(uuid) to authenticated;

comment on function public.complete_mazayada(uuid) is
  'Confirms every mazayada session still open on the caller''s assignment (the «أنهيت مزايدتي» step): they become facts together, their pages are credited immediately, the pointer moves past the furthest, and the day is recomputed. Idempotent — a second call has nothing to confirm.';

-- ===========================================================================
-- 4. Day recomputation: completed pages only, distinct across groups, cap 60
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
    -- Credited pages: only completed assignments' billable ranges count.
    -- The PK on page_reads makes one page count once per member/day across
    -- every group.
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
            and pr2.page between greatest(
              coalesce(a2.due_start_page, a2.start_page), a2.start_page
            ) and a2.end_page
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
-- 5. Streaks stay live on the ranking board
-- ===========================================================================

create or replace function public.recompute_streaks(p_group uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  u uuid;
begin
  update public.groups g
    set group_streak = coalesce((
          select count(*)
          from public.group_day_results r
          where r.group_id = g.id
            and r.succeeded
            and r.day > coalesce((
              select max(r2.day)
              from public.group_day_results r2
              where r2.group_id = g.id and r2.broken
            ), '0001-01-01'::date)
        ), 0),
        last_group_success_date = (
          select max(r.day)
          from public.group_day_results r
          where r.group_id = g.id and r.succeeded
        )
    where g.id = p_group;

  update public.streaks s
    set personal_streak = coalesce((
          select count(*)
          from public.daily_assignments a
          where a.group_id = p_group
            and a.user_id = s.user_id
            and a.status = 'completed'
            and a.assignment_date > coalesce((
              select max(a2.assignment_date)
              from public.daily_assignments a2
              where a2.group_id = p_group
                and a2.user_id = s.user_id
                and a2.status = 'missed'
            ), '0001-01-01'::date)
        ), 0),
        last_personal_completed_date = (
          select max(a.assignment_date)
          from public.daily_assignments a
          where a.group_id = p_group
            and a.user_id = s.user_id
            and a.status = 'completed'
        ),
        updated_at = now()
    where s.group_id = p_group;

  update public.group_members m
    set personal_streak = s.personal_streak
    from public.streaks s
    where m.group_id = p_group
      and s.group_id = p_group
      and m.user_id = s.user_id;

  for u in
    select distinct m.user_id
    from public.group_members m
    where m.group_id = p_group
  loop
    perform public.sync_global_totals_counters(u);
  end loop;
end;
$fn$;

revoke all on function public.recompute_streaks(uuid)
  from public, anon, authenticated;

-- ===========================================================================
-- 6. Adhkar scoring hardening
-- ===========================================================================

-- The canonical size of each scored adhkar category. A client may not shrink
-- a category's total to reach the half/full threshold after one or two items.
create or replace function public.adhkar_category_total(p_category text)
returns integer
language sql
immutable
as $fn$
  select case p_category
    when 'morning' then 29
    when 'evening' then 30
    when 'sleep' then 15
    when 'after_prayer' then 13
    when 'waking' then 3
    else null
  end;
$fn$;

revoke all on function public.adhkar_category_total(text)
  from public, anon, authenticated;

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
-- 7. Backfill: credit past completions blocked by the 30-second rule
-- ===========================================================================

create table if not exists public.ranking_backfill_log (
  id bigint generated always as identity primary key,
  applied_at timestamptz not null default now(),
  launch_day date not null,
  users_fixed integer not null,
  days_fixed integer not null,
  assignments_backfilled integer not null,
  bids_backfilled integer not null,
  closed_seasons_reconciled integer not null,
  details jsonb not null default '{}'::jsonb
);

alter table public.ranking_backfill_log enable row level security;
revoke all on table public.ranking_backfill_log
  from public, anon, authenticated;

-- Reconcile the badges of one already-closed season after its daily rows were
-- corrected. Old winners are read from the season's own celebration keys; a
-- winner who is no longer in the corrected standings loses one award, and a
-- new winner receives one. Seasons whose rows were not affected are untouched.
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
        update public.badge_awards ba
          set count = ba.count - 1
          where ba.user_id = u and ba.badge_id = badge and ba.count > 0;
        delete from public.badge_awards ba
          where ba.user_id = u and ba.badge_id = badge and ba.count <= 0;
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

  -- Count assignments whose billable page set is incomplete.
  select count(*)::int into v_assign_missing
  from (
    select
      a.id,
      greatest(
        a.end_page - greatest(
          coalesce(a.due_start_page, a.start_page), a.start_page
        ) + 1,
        0
      ) as expected,
      (
        select count(*)
        from public.page_reads pr
        where pr.user_id = a.user_id
          and pr.day = a.assignment_date
          and pr.page between greatest(
            coalesce(a.due_start_page, a.start_page), a.start_page
          ) and a.end_page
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
    greatest(coalesce(a.due_start_page, a.start_page), a.start_page),
    a.end_page
  ) as p(page)
  where a.status = 'completed'
    and a.assignment_date >= v_launch
    and a.end_page >= greatest(
      coalesce(a.due_start_page, a.start_page), a.start_page
    )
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

-- Run the repair once now.
select public.backfill_completion_pages(date '2026-12-25');
