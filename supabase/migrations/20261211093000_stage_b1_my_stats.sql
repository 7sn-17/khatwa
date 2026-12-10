-- Stage B.1 — `my_stats`: the caller's own last N Damascus days, in one read.
--
-- The statistics screen draws a heatmap of the member's recent days and the
-- pages behind its bar chart. Neither was readable from the client: nothing
-- joined `daily_assignments` into a run of days, and `points_ledger` is private
-- on purpose (no grants to `authenticated`). The shape mirrors
-- `my_week_summary(uuid)`, widened to every group and to a caller-chosen span,
-- so a member sees their own history without ever naming a group.
--
-- Read-only and cheap: one row per day of the requested span, the caller's own
-- data only. The day is the server's `Asia/Damascus` day, never the device
-- clock (PRD §7.1), and the span is clamped to a year at most (this is a
-- personal view, bounded on purpose like every other list).
--
-- `status` uses the same words `daily_assignments` does — completed | frozen |
-- pending | missed, plus 'none' for a day with no row (before the 06:00
-- distribution, or before the member joined any group). A day may hold one
-- assignment per group, so 'completed' wins over 'frozen' over 'pending' over
-- 'missed'. `pages_read` and `points` sum the ledger's daily rows (freeze
-- purchases excluded); both stay 0 until the day is scored. `froze` is true
-- when a freeze protected the caller that day — it earns nothing and breaks
-- nothing.

create or replace function public.my_stats(p_days integer default 180)
returns table (
  day date,
  status text,
  pages_read integer,
  points integer,
  froze boolean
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
    -- The caller's scorable ledger rows in the span, per day. A freeze
    -- purchase is not reading and is left out.
    select
      l.day as d,
      sum(l.pages_read)::int as pages_read,
      sum(l.total_points)::int as points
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
    coalesce(m.did_freeze, false) as froze
  from marks m
  cross join me
  left join scored sc on sc.d = m.d
  where me.uid is not null
  order by m.d;
$fn$;

comment on function public.my_stats(integer) is
  'The caller''s own last N Damascus days (1..366, default 180) across every '
  'group: completion status, pages read, points earned and whether a freeze '
  'protected the day. Powers the statistics screen; needed because '
  'points_ledger is private and daily_assignments has no run-of-days view.';

revoke all on function public.my_stats(integer) from public, anon;
grant execute on function public.my_stats(integer) to authenticated;
