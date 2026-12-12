-- The points economy, rebalanced (owner, 2026-12-12).
--
-- What was wrong with the old one:
--   * `pages × 10` made the score a function of the group's own pages_per_day,
--     so a member of a 20-page group out-scored four members of a 5-page one on
--     the app-wide board, and the numbers ran to thousands a month.
--   * A completed bid paid its pages at the same 10 **and** a flat +50, so a
--     bidder could add more than half a day's score twice over.
--   * `finish_rank` was recorded but paid nothing, while the 40/30/20/10 the
--     PRD described was never implemented.
--
-- The new economy, in one sentence: **showing up is the reward, volume is a
-- small signal, and the race is a nudge — never the point.**
--
--   total = 10                      -- you finished the day's wird (attendance)
--         + least(billable, 10)     -- 1 a page, capped: fair across groups
--         + least(bid_pages, 10)    -- 1 a completed bid page, same cap
--         + 5                       -- your wird was finished before 12:00
--         + 3 / 2 / 1               -- the day's first three finishers
--
-- A day is worth 0–29 instead of 0–300, a perfect month is around 700, and the
-- three components keep their old columns (`pages_points`, `speed_points`,
-- `bonus_points`) so every board, chart and screen that reads them stays true.
--
-- Two deliberate calls:
--   * attendance (10) does **not** depend on `billable`: a member who spends the
--     day catching up owed pages still showed up, and motivating that is worth
--     more than the strictness of "owed pages earn nothing" (which still holds
--     for the page-by-page part).
--   * the early bonus and the finish order are decided by the **wird's** own
--     completion, never by a bid's: a bid is extra reading, and it must not cost
--     a member the place they earned at 10:00. (`finished_at` is the wird's.)
--
-- The freeze price moves with the scale: 70 → 100 (about four perfect days),
-- and lives in exactly one place, `freeze_price()`, which the three functions
-- that mention it now call.

create or replace function public.freeze_price()
returns integer
language sql
immutable
as $function$ select 100 $function$;

revoke all on function public.freeze_price() from public;
grant execute on function public.freeze_price() to anon, authenticated;

create or replace function public.recompute_day_points(p_group uuid, p_day date)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  touched uuid[];
begin
  with base as (
    select
      a.user_id,
      (a.end_page - a.start_page + 1) + coalesce(b.bid_pages, 0) as pages,
      greatest(
        (a.end_page - a.start_page + 1)
          - greatest(0, coalesce(a.due_start_page, a.start_page) - a.start_page),
        0
      ) as billable,
      coalesce(b.bid_pages, 0) as bid_pages,
      a.completed_at as finished_at,
      (a.completed_at at time zone 'Asia/Damascus')::time < time '12:00'
        as before_noon,
      row_number() over (order by a.completed_at, a.user_id) as rank
    from public.daily_assignments a
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    left join (
      select assignment_id, extra_pages as bid_pages, completed_at
      from public.bids
      where status = 'completed' and day = p_day
    ) b on b.assignment_id = a.id
    where a.group_id = p_group
      and a.assignment_date = p_day
      and a.status = 'completed'
      and a.completed_at is not null
  ),
  scored as (
    select
      base.user_id, base.pages, base.bid_pages, base.finished_at, base.rank,
      least(base.billable, 10) + least(base.bid_pages, 10) as pages_points,
      (case when base.before_noon then 5 else 0 end)
        + (case base.rank
             when 1 then 3
             when 2 then 2
             when 3 then 1
             else 0
           end) as speed_points
    from base
  ),
  t as (
    select
      scored.user_id,
      scored.pages,
      scored.pages_points,
      scored.speed_points,
      10 as bonus_points,
      scored.pages_points + scored.speed_points + 10 as total_points,
      scored.rank,
      scored.finished_at,
      scored.bid_pages
    from scored
  ),
  lb as (
    insert into public.leaderboard_days (
      group_id, day, user_id, pages_read, pages_points, speed_points,
      bonus_points, total_points, finish_rank, finished_at, bid_pages
    )
    select p_group, p_day, t.user_id, t.pages, t.pages_points, t.speed_points,
           t.bonus_points, t.total_points, t.rank, t.finished_at, t.bid_pages
    from t
    on conflict (group_id, day, user_id) do update
      set pages_read = excluded.pages_read, pages_points = excluded.pages_points,
          speed_points = excluded.speed_points, bonus_points = excluded.bonus_points,
          total_points = excluded.total_points, finish_rank = excluded.finish_rank,
          finished_at = excluded.finished_at, bid_pages = excluded.bid_pages
      where (public.leaderboard_days.pages_read, public.leaderboard_days.pages_points,
             public.leaderboard_days.speed_points, public.leaderboard_days.bonus_points,
             public.leaderboard_days.total_points, public.leaderboard_days.finish_rank,
             public.leaderboard_days.finished_at, public.leaderboard_days.bid_pages)
        is distinct from (excluded.pages_read, excluded.pages_points,
                          excluded.speed_points, excluded.bonus_points,
                          excluded.total_points, excluded.finish_rank,
                          excluded.finished_at, excluded.bid_pages)
    returning user_id
  ),
  lb_gone as (
    delete from public.leaderboard_days d
     where d.group_id = p_group and d.day = p_day
       and not exists (select 1 from t where t.user_id = d.user_id)
    returning d.user_id
  ),
  pl as (
    insert into public.points_ledger (
      user_id, group_id, day, pages_read, pages_points, speed_points,
      bonus_points, total_points, finish_rank, finished_at, source
    )
    select t.user_id, p_group, p_day, t.pages, t.pages_points, t.speed_points,
           t.bonus_points, t.total_points, t.rank, t.finished_at, 'daily'
    from t
    on conflict (user_id, group_id, day) where source = 'daily' do update
      set pages_read = excluded.pages_read, pages_points = excluded.pages_points,
          speed_points = excluded.speed_points, bonus_points = excluded.bonus_points,
          total_points = excluded.total_points, finish_rank = excluded.finish_rank,
          finished_at = excluded.finished_at
      where (public.points_ledger.pages_read, public.points_ledger.pages_points,
             public.points_ledger.speed_points, public.points_ledger.bonus_points,
             public.points_ledger.total_points, public.points_ledger.finish_rank,
             public.points_ledger.finished_at)
        is distinct from (excluded.pages_read, excluded.pages_points,
                          excluded.speed_points, excluded.bonus_points,
                          excluded.total_points, excluded.finish_rank,
                          excluded.finished_at)
    returning user_id
  ),
  pl_gone as (
    delete from public.points_ledger l
     where l.group_id = p_group and l.day = p_day and l.source = 'daily'
       and not exists (select 1 from t where t.user_id = l.user_id)
    returning l.user_id
  )
  select coalesce(array_agg(x.user_id), '{}'::uuid[]) into touched
  from (
    select user_id from lb
    union select user_id from lb_gone
    union select user_id from pl
    union select user_id from pl_gone
  ) x;

  insert into public.global_points_days (user_id, day, points, pages)
  select l.user_id, p_day,
         coalesce(sum(l.total_points), 0)::bigint,
         coalesce(sum(l.pages_read), 0)::bigint
  from public.points_ledger l
  where l.user_id = any(touched) and l.day = p_day and l.source = 'daily'
  group by l.user_id
  on conflict (user_id, day) do update
    set points = excluded.points, pages = excluded.pages
    where (public.global_points_days.points, public.global_points_days.pages)
      is distinct from (excluded.points, excluded.pages);

  delete from public.global_points_days g
   where g.day = p_day
     and g.user_id = any(touched)
     and not exists (
       select 1 from public.points_ledger l
       where l.user_id = g.user_id and l.day = p_day and l.source = 'daily'
     );

  perform public.enqueue_freeze_available(u.user_id)
  from (select unnest(touched) as user_id) u
  where u.user_id is not null;
end;
$function$;

revoke all on function public.recompute_day_points(uuid, date) from public;

-- The freeze price, in one place.
create or replace function public.buy_freeze()
returns freezes
language plpgsql
security definer
set search_path to ''
as $function$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  month_start date := date_trunc('month', (now() at time zone 'Asia/Damascus')::date)::date;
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

  select coalesce(sum(total_points), 0) into balance
  from public.points_ledger where user_id = me;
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
$function$;

create or replace function public.enqueue_freeze_available(p_user uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  today date := (now() at time zone 'Asia/Damascus')::date;
  month_start date := date_trunc('month', (now() at time zone 'Asia/Damascus')::date)::date;
  balance integer;
begin
  select coalesce(sum(total_points), 0) into balance
  from public.points_ledger where user_id = p_user;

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
$function$;

create or replace function public.my_freeze()
returns table(
  balance integer,
  price integer,
  active_freezes integer,
  used_this_month boolean,
  can_buy boolean
)
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  me uuid := auth.uid();
  month_start date := date_trunc('month', (now() at time zone 'Asia/Damascus')::date)::date;
  price integer := public.freeze_price();
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  return query
  select
    coalesce((select sum(l.total_points) from public.points_ledger l
              where l.user_id = me), 0)::int,
    price,
    (select count(*) from public.freezes f
      where f.user_id = me and f.status = 'active')::int,
    exists (select 1 from public.freezes f
            where f.user_id = me and f.period = month_start),
    (select coalesce(sum(l.total_points), 0) >= price
       from public.points_ledger l where l.user_id = me)
      and not exists (select 1 from public.freezes f
                      where f.user_id = me and f.period = month_start);
end;
$function$;

-- Ranking: ties must not be decided by a random UUID. Points first, then the
-- pages that earned them, then who finished earlier; `rank()` so two members on
-- the same score share the place instead of being split by id order.
create or replace function public.group_leaderboard(
  p_group uuid,
  p_period text default 'day',
  p_day date default null
)
returns table(
  user_id uuid,
  display_name text,
  avatar_url text,
  place integer,
  pages_read integer,
  pages_points integer,
  speed_points integer,
  bonus_points integer,
  total_points integer,
  finish_rank integer,
  finished_at timestamp with time zone,
  bid_pages integer,
  is_me boolean
)
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  d date := coalesce(p_day, (now() at time zone 'Asia/Damascus')::date);
  start_day date;
begin
  if p_period not in ('day', 'week', 'month') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;
  if not exists (
    select 1 from public.group_members gm
    where gm.group_id = p_group and gm.user_id = auth.uid()
      and not gm.is_banned
  ) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  start_day := case p_period
    when 'week' then date_trunc('week', d)::date
    when 'month' then date_trunc('month', d)::date
    else d
  end;
  return query
  with totals as (
    select
      m.user_id, p.display_name, p.avatar_url,
      coalesce(sum(ld.pages_read), 0)::int as pages_read,
      coalesce(sum(ld.pages_points), 0)::int as pages_points,
      coalesce(sum(ld.speed_points), 0)::int as speed_points,
      coalesce(sum(ld.bonus_points), 0)::int as bonus_points,
      coalesce(sum(ld.total_points), 0)::int as total_points,
      (array_agg(ld.finish_rank)
        filter (where ld.finish_rank is not null))[1] as finish_rank,
      max(ld.finished_at) as finished_at,
      coalesce(sum(ld.bid_pages), 0)::int as bid_pages
    from public.group_members m
    join public.profiles p on p.id = m.user_id
    left join public.leaderboard_days ld
      on ld.group_id = m.group_id and ld.user_id = m.user_id
     and ld.day between start_day and d
    where m.group_id = p_group and not m.is_banned
    group by m.user_id, p.display_name, p.avatar_url
  )
  select
    t.user_id, t.display_name, t.avatar_url,
    rank() over (
      order by t.total_points desc, t.pages_read desc,
        t.finished_at asc nulls last, t.user_id
    )::int,
    t.pages_read, t.pages_points, t.speed_points, t.bonus_points, t.total_points,
    t.finish_rank, t.finished_at, t.bid_pages,
    t.user_id = auth.uid()
  from totals t
  order by t.total_points desc, t.pages_read desc,
    t.finished_at asc nulls last, t.user_id;
end;
$function$;

create or replace function public.get_global_leaderboard(
  p_sort_by text default 'total_points',
  p_period text default null,
  p_limit integer default 20,
  p_offset integer default 0
)
returns table(
  user_id uuid,
  display_name text,
  avatar_url text,
  place integer,
  points bigint,
  pages bigint,
  khatmahs integer,
  is_me boolean
)
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  me uuid := auth.uid();
  d date := (now() at time zone 'Asia/Damascus')::date;
  per text := coalesce(nullif(btrim(coalesce(p_period, '')), ''), 'day');
  start_day date;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_sort_by is null
     or p_sort_by not in ('total_points', 'khatmahs', 'periodic_points') then
    raise exception 'invalid_sort' using errcode = '22023';
  end if;

  if p_sort_by = 'khatmahs' then
    return query
    select t.user_id, pr.display_name, pr.avatar_url,
           rank() over (order by t.khatmahs desc, t.pages desc)::int,
           t.points, t.pages, t.khatmahs, t.user_id = me
    from public.global_totals t
    join public.profiles pr on pr.id = t.user_id
    where t.khatmahs > 0
      and not exists (select 1 from public.blocked_users b where b.user_id = t.user_id)
    order by t.khatmahs desc, t.pages desc, t.user_id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0);
    return;
  end if;

  if p_sort_by = 'total_points' then
    return query
    select t.user_id, pr.display_name, pr.avatar_url,
           rank() over (order by t.points desc, t.pages desc)::int,
           t.points, t.pages, t.khatmahs, t.user_id = me
    from public.global_totals t
    join public.profiles pr on pr.id = t.user_id
    where t.points > 0
      and not exists (select 1 from public.blocked_users b where b.user_id = t.user_id)
    order by t.points desc, t.pages desc, t.user_id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0);
    return;
  end if;

  if per not in ('day', 'week', 'month') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;
  start_day := case per
    when 'week' then date_trunc('week', d)::date
    when 'month' then date_trunc('month', d)::date
    else d
  end;

  return query
  with totals as (
    select g.user_id, sum(g.points)::bigint as points, sum(g.pages)::bigint as pages
    from public.global_points_days g
    where g.day between start_day and d
    group by g.user_id
    having sum(g.points) > 0
  )
  select tt.user_id, pr.display_name, pr.avatar_url,
         rank() over (order by tt.points desc, tt.pages desc)::int,
         tt.points, tt.pages, coalesce(gt.khatmahs, 0)::int, tt.user_id = me
  from totals tt
  join public.profiles pr on pr.id = tt.user_id
  left join public.global_totals gt on gt.user_id = tt.user_id
  where not exists (select 1 from public.blocked_users b where b.user_id = tt.user_id)
  order by tt.points desc, tt.pages desc, tt.user_id
  limit least(greatest(coalesce(p_limit, 20), 1), 50)
  offset greatest(coalesce(p_offset, 0), 0);
end;
$function$;

-- Rewrite the history in the new scale. Every (group, day) that has assignments
-- is recomputed once; the function is idempotent, so running this twice is
-- harmless, and days that never happened are untouched.
do $backfill$
declare
  r record;
begin
  for r in
    select distinct a.group_id, a.assignment_date
    from public.daily_assignments a
    order by a.assignment_date
  loop
    perform public.recompute_day_points(r.group_id, r.assignment_date);
  end loop;
end;
$backfill$;