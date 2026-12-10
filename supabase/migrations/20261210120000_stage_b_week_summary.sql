-- Stage B — `my_week_summary`: the Today screen's week strip and today's points.
--
-- The Today screen shows the member's last seven Damascus days (finished,
-- frozen, missed or nothing at all) and the points they have earned today.
-- Neither was readable from the client:
--
--   * `daily_assignments` has one row per day, but nothing joined them into a
--     week, so the strip had no source;
--   * `points_ledger` is private on purpose (no grants to `authenticated`), so
--     the only way to read a member's own points is a `SECURITY DEFINER`
--     function that filters by `auth.uid()` — like this one.
--
-- Read-only and cheap: seven rows, one group, the caller's own data only. The
-- day is the server's `Asia/Damascus` day, never the device clock (PRD §7.1).
--
-- The status values are the `daily_assignments` ones:
--   completed | pending | missed | frozen, plus 'none' for a day with no row
--   (before the 06:00 distribution, or before the member joined).
-- `pages_read` and `points` come from the points ledger, so both stay 0 until
-- the day is scored; the screen reads the assignment's page range separately.

create or replace function public.my_week_summary(p_group uuid)
returns table (
  day date,
  status text,
  pages_read integer,
  points integer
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
    -- Today and the six days before it.
    select ((now() at time zone 'Asia/Damascus')::date - offset_days)::date
             as d
    from generate_series(0, 6) as offset_days
  )
  select
    s.d as day,
    coalesce(a.status, 'none') as status,
    coalesce(l.pages_read, 0) as pages_read,
    coalesce(l.total_points, 0) as points
  from span s
  cross join me
  left join public.daily_assignments a
    on a.group_id = p_group
   and a.user_id = me.uid
   and a.assignment_date = s.d
  left join public.points_ledger l
    on l.group_id = p_group
   and l.user_id = me.uid
   and l.day = s.d
   and l.source = 'daily'
  where me.uid is not null
  order by s.d;
$fn$;

comment on function public.my_week_summary(uuid) is
  'The caller''s last seven Damascus days in one group: completion status, '
  'pages read and points earned. Powers the Today week strip; needed because '
  'points_ledger is private and daily_assignments has no week view.';

grant execute on function public.my_week_summary(uuid) to authenticated;
