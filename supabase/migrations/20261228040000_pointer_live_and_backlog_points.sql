-- Device-test fixes (owner, 2026-12-28) — pointer, live backlog start and
-- backlog scoring.
--
--  * The displayed backlog/current page follows the reader's current page both
--    ways (daily_assignments.current_page), while the personal pointer stays
--    the furthest legitimately reached page and never regresses on sync or
--    group edits (record_reading_page uses greatest; update_group no longer
--    lowers a pointer; migration/backfill takes the maximum).
--  * Backlog/late pages count in the pages total/ranking but earn no points;
--    points use today's due portion (or the member's own next pages when
--    ahead), as before 2026-12-28.
--  * Reading past the wird end still advances the pointer (bidding rules are
--    unchanged).
--  * A live page is credited once per reading cycle (page_credits claimed
--    before page_reads), so re-reading or re-syncing never double-counts.

alter table public.daily_assignments
  add column if not exists current_page integer;
alter table public.daily_assignments
  add column if not exists current_page_at timestamp with time zone;

do $fix$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'daily_assignments_current_page_check'
      and conrelid = 'public.daily_assignments'::regclass
  ) then
    alter table public.daily_assignments
      add constraint daily_assignments_current_page_check
      check (current_page is null or current_page between 1 and 604);
  end if;
end;
$fix$;

-- Backfill current_page from the newest live page on today's pending rows.
with latest as (
  select distinct on (pr.user_id, pr.day)
    pr.user_id, pr.day, pr.page,
    coalesce(pr.counted_at, pr.first_shown_at, now()) as at
  from public.page_reads pr
  where pr.is_live
  order by pr.user_id, pr.day,
    coalesce(pr.counted_at, pr.first_shown_at) desc nulls last,
    pr.page desc
)
update public.daily_assignments a
   set current_page = least(latest.page, a.end_page),
       current_page_at = latest.at,
       start_page = greatest(
         least(latest.page, a.end_page),
         least(a.start_page, coalesce(a.start_pointer + 1, a.start_page))
       )
  from latest
 where a.user_id = latest.user_id
   and a.assignment_date = latest.day
   and a.status = 'pending'
   and latest.page between 1 and a.end_page;

-- Furthest legitimately reached page wins on every stored conflict.
update public.user_progress upr
   set page_pointer = greatest(
         upr.page_pointer,
         coalesce((
           select max(m.personal_page_pointer)
           from public.group_members m
           where m.user_id = upr.user_id and not m.is_banned
         ), 0),
         coalesce((
           select max(pr.page)
           from public.page_reads pr
           where pr.user_id = upr.user_id and pr.cycle_id = upr.cycle_id
         ), 0)
       ),
       updated_at = now()
 where upr.page_pointer < greatest(
         upr.page_pointer,
         coalesce((
           select max(m.personal_page_pointer)
           from public.group_members m
           where m.user_id = upr.user_id and not m.is_banned
         ), 0),
         coalesce((
           select max(pr.page)
           from public.page_reads pr
           where pr.user_id = upr.user_id and pr.cycle_id = upr.cycle_id
         ), 0)
       );

update public.group_members m
   set personal_page_pointer = greatest(m.personal_page_pointer,
                                        upr.page_pointer)
  from public.user_progress upr
 where upr.user_id = m.user_id
   and not m.is_banned
   and m.personal_page_pointer < upr.page_pointer;

-- ===========================================================================
-- record_reading_page: live current page (both ways), monotonic pointer,
-- one credit per page per cycle.
-- ===========================================================================
drop function if exists public.record_reading_page(uuid, integer);

create or replace function public.record_reading_page(
  p_assignment uuid,
  p_page integer,
  p_seen_at timestamp with time zone default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  up public.user_progress;
  v_seen timestamptz := least(coalesce(p_seen_at, now()), now());
  claimed integer := 0;
  inserted integer := 0;
  changed boolean := false;
  floor_page integer;
  next_pointer integer;
  next_start integer;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_page is null or p_page not between 1 and 604 then
    raise exception 'invalid_page' using errcode = '22023';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;
  if a.status not in ('pending', 'completed') then
    return false;
  end if;
  if a.assignment_date <> today then
    return false;
  end if;

  up := public.ensure_user_progress(me);
  floor_page := least(a.start_page,
                      coalesce(a.start_pointer + 1, a.start_page));

  -- One credit per page per reading cycle: claim the credit first so a page
  -- already credited in this cycle (another day, group, trusted finish or
  -- re-sync) never gets a second page_reads row today.
  insert into public.page_credits (
    user_id, cycle_id, page, day, group_id, credited_at
  )
  values (
    me, up.cycle_id, p_page, a.assignment_date, a.group_id, now()
  )
  on conflict (user_id, cycle_id, page) do nothing;
  get diagnostics claimed = row_count;

  if claimed > 0 then
    insert into public.page_reads (
      user_id, day, page, group_id, first_shown_at, counted_at, is_live,
      cycle_id
    )
    values (
      me, a.assignment_date, p_page, a.group_id, v_seen, now(), true,
      up.cycle_id
    )
    on conflict (user_id, day, page, cycle_id) do update
      set is_live = true
      where public.page_reads.is_live = false;
    get diagnostics inserted = row_count;
  end if;

  -- The furthest legitimately reached page only ever moves forward.
  next_pointer := greatest(up.page_pointer, p_page);
  if next_pointer > up.page_pointer then
    update public.group_members
       set personal_page_pointer = greatest(personal_page_pointer, p_page)
     where group_id = a.group_id and user_id = me;
    update public.user_progress
       set page_pointer = greatest(page_pointer, p_page),
           updated_at = now()
     where user_id = me;
    changed := true;
  end if;

  -- The displayed backlog start follows the reader's current page both ways;
  -- newest shown page wins (offline/out-of-order sync cannot resurrect an
  -- older page over a newer one). Reading past the end only advances the
  -- pointer (bidding territory) and never stretches the assignment range.
  if a.status = 'pending' and p_page <= a.end_page
     and (a.current_page_at is null or v_seen >= a.current_page_at) then
    next_start := greatest(p_page, floor_page);
    if a.current_page is distinct from p_page
       or a.start_page is distinct from next_start
       or a.current_page_at is null then
      update public.daily_assignments
         set current_page = p_page,
             current_page_at = v_seen,
             start_page = next_start
       where id = a.id and status = 'pending';
      changed := true;
    end if;
  end if;

  if inserted > 0 or changed then
    perform public.recompute_day_points(a.group_id, a.assignment_date);
  end if;
  return inserted > 0 or changed;
end;
$fn$;

revoke all on function public.record_reading_page(uuid, integer, timestamptz)
  from public, anon;
grant execute on function public.record_reading_page(uuid, integer, timestamptz)
  to authenticated;

-- ===========================================================================
-- Points: backlog/late pages count in pages but earn no points (due-only).
-- ===========================================================================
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
      extra_points_value := least(extra_pages_distinct, 30);
    end if;

    counted_pages := least(wird_pages_distinct + extra_pages_distinct, 60);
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
      elsif rec.category in ('sleep', 'after_prayer')
            and cat_done >= cat_total then
        extra_group_points := 5;
      end if;
    end loop;

    adhkar_points_value := least(
      morning_points + evening_points + extra_group_points, 25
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



-- ===========================================================================
-- Group edits never move a personal pointer backwards.
-- ===========================================================================
create or replace function public.update_group(
  p_group uuid,
  p_name text default null,
  p_pages integer default null,
  p_join_policy text default null,
  p_max_members integer default null,
  p_encourage boolean default null,
  p_bidding boolean default null,
  p_freeze boolean default null,
  p_ranking boolean default null,
  p_icon_name text default null,
  p_cover integer default null,
  p_picture_url text default null,
  p_start_page integer default null
)
returns public.groups
language plpgsql
security definer
set search_path to ''
as $function$
declare
  updated public.groups;
  clean_name text := nullif(btrim(coalesce(p_name, '')), '');
  cur public.groups;
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  -- The row is locked for the rest of the transaction: two admins saving at the
  -- same moment serialise here, so the second sees the first one's re-base and
  -- cannot classify a parked pointer against a stale start page.
  select * into cur from public.groups where id = p_group for update;
  if cur.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;

  if p_name is not null
     and (clean_name is null or char_length(clean_name) not between 2 and 40) then
    raise exception 'invalid_name' using errcode = '22023';
  end if;
  if p_pages is not null and p_pages not between 1 and 604 then
    raise exception 'invalid_pages_per_day' using errcode = '22023';
  end if;
  if p_start_page is not null and p_start_page not between 1 and 604 then
    raise exception 'invalid_start_page' using errcode = '22023';
  end if;
  if p_join_policy is not null
     and p_join_policy not in ('open', 'code', 'approval') then
    raise exception 'invalid_policy' using errcode = '22023';
  end if;

  -- A group admin self-serves up to 10. Above that is the app admin's decision
  -- (through a member-limit request), but a limit already granted must be
  -- keepable: refusing it here made every later settings save fail.
  if p_max_members is not null
     and p_max_members not between 2 and greatest(10, cur.max_members) then
    raise exception 'limit_requires_request' using errcode = 'P0001';
  end if;

  -- Moving the start page re-bases the khatmah for everyone, and it is done
  -- **before** the group row is written, so it can still read the old start.
  --
  --   * a member parked at the old beginning (`<= old start - 1`) is parked at
  --     the new one — this is the creator whose pointer was 0, and the joiner
  --     who was seeded at 22 before the group was rewound to 20;
  --   * anyone who has read past the old beginning keeps their reading, but is
  --     never left behind a forward move.
  --
  -- A day that is already settled is not history to rewrite: its row is left
  -- alone by `refresh_today_assignments` below, and the pointer keeps whatever
  -- that member actually read to.
  if p_start_page is not null then
    -- A group edit may move a parked member forward to the new start, but it
    -- never moves any personal pointer backwards (2026-12-28).
    update public.group_members m
       set personal_page_pointer = greatest(m.personal_page_pointer,
                                            p_start_page - 1)
     where m.group_id = p_group
       and not m.is_banned;
  end if;

  update public.groups g
    set name = coalesce(clean_name, g.name),
        pages_per_day = coalesce(p_pages, g.pages_per_day),
        -- `current_group_page` is the last page already handed out, so a
        -- "start from page N" is stored as N - 1. It is never 0 here because
        -- the parameter is validated above.
        current_group_page = case
          when p_start_page is null then g.current_group_page
          else p_start_page - 1
        end,
        khatmah_start_page = case
          when p_start_page is null then g.khatmah_start_page
          else p_start_page
        end,
        join_policy = coalesce(p_join_policy, g.join_policy),
        type = case
                 when p_join_policy is null then g.type
                 when p_join_policy = 'open' then 'public'
                 else 'private'
               end,
        max_members = coalesce(p_max_members, g.max_members),
        encourage_on = coalesce(p_encourage, g.encourage_on),
        bidding_on = coalesce(p_bidding, g.bidding_on),
        freeze_on = coalesce(p_freeze, g.freeze_on),
        ranking_on = coalesce(p_ranking, g.ranking_on),
        icon_name = coalesce(p_icon_name, g.icon_name),
        cover = coalesce(p_cover, g.cover),
        picture_url = coalesce(p_picture_url, g.picture_url)
    where g.id = p_group and g.status = 'active'
    returning * into updated;

  if updated.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;

  -- The wird changed: today's unread range follows in the same transaction, so
  -- Today can never show the range the old settings produced.
  if p_pages is not null or p_start_page is not null then
    perform public.refresh_today_assignments(updated.id);
  end if;

  return updated;
end;
$function$;



revoke all on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  text, integer, text, integer
) from public;
grant execute on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  text, integer, text, integer
) to authenticated;

-- ===========================================================================
-- Admin page reset stays the explicit exception and mirrors into
-- user_progress (the one-group source of truth).
-- ===========================================================================
create or replace function public.admin_reset_user_pages(
  p_group uuid,
  p_user uuid,
  p_scope text,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  me uuid := auth.uid();
  scope text := lower(btrim(coalesce(p_scope, 'group')));
  reason text := nullif(btrim(coalesce(p_reason, '')), '');
  marker_group uuid;
  groups_reset integer;
  pointers jsonb;
begin
  if p_user is null then
    raise exception 'target_required' using errcode = '22023';
  end if;
  if scope not in ('group', 'global') then
    raise exception 'invalid_scope' using errcode = '22023';
  end if;
  if reason is null or length(reason) < 5 then
    raise exception 'reason_required' using errcode = '22023';
  end if;
  if scope = 'group' and p_group is null then
    raise exception 'group_required' using errcode = '22023';
  end if;

  perform public.assert_may_reset(p_group, p_user, scope);

  marker_group := case when scope = 'global' then null else p_group end;

  -- What the pointers were, for the audit trail: a reset is a decision, and a
  -- decision that changed nothing should be visible as such.
  select coalesce(jsonb_agg(jsonb_build_object(
           'group_id', m.group_id, 'from', m.personal_page_pointer,
           'to', g.current_group_page)), '[]'::jsonb)
    into pointers
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = p_user
    and (scope = 'global' or m.group_id = p_group);

  delete from public.member_resets r
   where r.user_id = p_user and r.kind = 'pages'
     and r.group_id is not distinct from marker_group;
  insert into public.member_resets
    (user_id, group_id, kind, reset_at, reset_day, reset_by, reason)
  values
    (p_user, marker_group, 'pages', now(),
     (now() at time zone 'Asia/Damascus')::date, me, reason);

  -- The documented rule: a member's wird ends where that day's portion ends,
  -- `least(greatest(pointer, group_page) + pages_per_day, 604)`. Pointing them
  -- at the group's current page is what makes the next wird start there, with
  -- no backlog owed and no pages skipped ahead.
  with moved as (
    update public.group_members m
       set personal_page_pointer = g.current_group_page
      from public.groups g
     where g.id = m.group_id
       and m.user_id = p_user
       and (scope = 'global' or m.group_id = p_group)
    returning 1
  )
  select count(*) into groups_reset from moved;

  -- The personal progress row is the one-group source of truth: the admin
  -- reset (the explicit exception to the never-regress rule) carries into it.
  update public.user_progress upr
     set page_pointer = g.current_group_page,
         updated_at = now()
    from public.group_members m
    join public.groups g on g.id = m.group_id
   where m.user_id = p_user
     and upr.user_id = m.user_id
     and (scope = 'global' or m.group_id = p_group);

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'user_pages_reset', p_user, jsonb_build_object(
    'scope', scope,
    'group_id', marker_group,
    'reason', reason,
    'groups_reset', groups_reset,
    'pointers', pointers
  ));
end;
$fn$;


revoke all on function public.admin_reset_user_pages(uuid, uuid, text, text)
  from public, anon;
grant execute on function public.admin_reset_user_pages(uuid, uuid, text, text)
  to authenticated;
