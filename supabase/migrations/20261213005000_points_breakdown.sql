-- The points breakdown: what a day was made of (owner, 2026-12-13).
--
-- `pages_points` has always held a day's whole page part — the wird's own pages
-- **and** the mazayada's (since 2026-12-13 it is `least(billable, 20) +
-- bid_pages`) — so the app could not say how much of a day came from the wird and
-- how much from extra reading. The ledger now records the mazayada's own part
-- (`bid_points`), and `my_stats` answers the four components of every day, so the
-- statistics screen can show «تفصيل نقاط اليوم» from the read it already makes:
-- no second request, no guessing, and a past day still says what it paid.
--
-- **Why a column and not a computed read:** a breakdown is about what was
-- *paid*. Rows written before 2026-12-13 were scored with the mazayada capped at
-- ten, so the backfill is exactly `least(bid_pages, 10)` — what those rows really
-- paid — and the wird's own part is `pages_points - bid_points`, which is the
-- rule of that day. From now on `recompute_day_points` writes the real part.
--
-- The ledger's two identities are unchanged and both stay true:
--   `total_points = pages_points + speed_points + bonus_points`  (the row's sum)
--   `pages_points = the wird's own part + bid_points`             (the split)

alter table public.points_ledger
  add column if not exists bid_points integer not null default 0;

update public.points_ledger l
   set bid_points = least(coalesce(ld.bid_pages, 0), 10)
  from public.leaderboard_days ld
 where ld.user_id = l.user_id
   and ld.group_id = l.group_id
   and ld.day = l.day
   and l.source = 'daily'
   and l.bid_points = 0;

comment on column public.points_ledger.bid_points is
  'The mazayada''s own points that day: 1 a page since 2026-12-13, capped at ten before that. `pages_points` still holds the whole page part (the wird''s own + this).';

-- ===========================================================================
-- The day's scoring, now recording the mazayada's own points
-- ===========================================================================

create or replace function public.recompute_day_points(p_group uuid, p_day date)
returns void
language plpgsql
security definer
set search_path = ''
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
      select assignment_id, sum(extra_pages) as bid_pages
      from public.bids
      where status = 'completed' and day = p_day
      group by assignment_id
    ) b on b.assignment_id = a.id
    where a.group_id = p_group
      and a.assignment_date = p_day
      and a.status = 'completed'
      and a.completed_at is not null
  ),
  scored as (
    select
      base.user_id, base.pages, base.bid_pages, base.finished_at, base.rank,
      -- The wird's own pages, capped at 20; every mazayada page on top of it.
      least(base.billable, 20) + base.bid_pages as pages_points,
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
      user_id, group_id, day, pages_read, pages_points, bid_points,
      speed_points, bonus_points, total_points, finish_rank, finished_at, source
    )
    select t.user_id, p_group, p_day, t.pages, t.pages_points, t.bid_pages,
           t.speed_points, t.bonus_points, t.total_points, t.rank, t.finished_at,
           'daily'
    from t
    on conflict (user_id, group_id, day) where source = 'daily' do update
      set pages_read = excluded.pages_read, pages_points = excluded.pages_points,
          bid_points = excluded.bid_points,
          speed_points = excluded.speed_points, bonus_points = excluded.bonus_points,
          total_points = excluded.total_points, finish_rank = excluded.finish_rank,
          finished_at = excluded.finished_at
      where (public.points_ledger.pages_read, public.points_ledger.pages_points,
             public.points_ledger.bid_points,
             public.points_ledger.speed_points, public.points_ledger.bonus_points,
             public.points_ledger.total_points, public.points_ledger.finish_rank,
             public.points_ledger.finished_at)
        is distinct from (excluded.pages_read, excluded.pages_points,
                          excluded.bid_points,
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

revoke all on function public.recompute_day_points(uuid, date) from public, anon;

-- ===========================================================================
-- The member's own days, with what each was made of
-- ===========================================================================

-- The shape grows: the four components of the day, so «تفصيل نقاط اليوم» is a
-- read of what the screen already asks for. `wird_points` is the wird's own part
-- (`pages_points - bid_points`), because the ledger keeps the whole page part
-- together.
drop function if exists public.my_stats(integer);

create function public.my_stats(p_days integer default 180)
returns table (
  day date,
  status text,
  pages_read integer,
  points integer,
  froze boolean,
  wird_points integer,
  speed_points integer,
  bid_points integer,
  bonus_points integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with me as (
    select auth.uid() as uid
  ),
  span as (
    -- Today and the requested number of days before it, clamped to 1..366.
    select ((now() at time zone 'Asia/Damascus')::date - offset_days)::date
             as d
    from generate_series(
      0,
      least(greatest(coalesce(p_days, 180), 1), 366) - 1
    ) as offset_days
  ),
  marks as (
    -- One row per day: did the caller complete, freeze, still owe, or miss?
    select
      s.d,
      bool_or(a.status = 'completed') as did_complete,
      bool_or(a.status = 'frozen') as did_freeze,
      bool_or(a.status = 'pending') as is_pending,
      bool_or(a.status = 'missed') as did_miss
    from span s
    cross join me
    left join public.daily_assignments a
      on a.user_id = me.uid
     and a.assignment_date = s.d
    group by s.d
  ),
  scored as (
    -- The caller's scorable ledger rows in the span, per day, with the parts the
    -- breakdown needs. A freeze purchase is not reading and is left out.
    select
      l.day as d,
      sum(l.pages_read)::int as pages_read,
      sum(l.total_points)::int as points,
      sum(l.pages_points - l.bid_points)::int as wird_points,
      sum(l.speed_points)::int as speed_points,
      sum(l.bid_points)::int as bid_points,
      sum(l.bonus_points)::int as bonus_points
    from public.points_ledger l
    join span s on s.d = l.day
    where l.user_id = (select uid from me)
      and l.source = 'daily'
    group by l.day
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
    coalesce(sc.pages_read, 0) as pages_read,
    coalesce(sc.points, 0) as points,
    coalesce(m.did_freeze, false) as froze,
    coalesce(sc.wird_points, 0) as wird_points,
    coalesce(sc.speed_points, 0) as speed_points,
    coalesce(sc.bid_points, 0) as bid_points,
    coalesce(sc.bonus_points, 0) as bonus_points
  from marks m
  cross join me
  left join scored sc on sc.d = m.d
  where me.uid is not null
  order by m.d;
$fn$;

comment on function public.my_stats(integer) is
  'The caller''s own last N Damascus days (1..366, default 180) across every '
  'group: completion status, pages read, points earned, whether a freeze '
  'protected the day, and the day''s breakdown (the wird''s own points, the '
  'speed bonus, the mazayada''s points and the flat attendance). Powers the '
  'statistics screen and its «تفصيل نقاط اليوم» card; needed because '
  'points_ledger is private and daily_assignments has no run-of-days view.';

revoke all on function public.my_stats(integer) from public, anon;
grant execute on function public.my_stats(integer) to authenticated;
