-- Stage B — `my_groups_today`: the Today screen's groups card.
--
-- Each group card shows "5/8 أنهوا" — how many members finished today against
-- how many there are — for every group the member belongs to. Reading that
-- with `group_day_view` once per group would be one request per group, which
-- the free-plan rules forbid ("never prefetch all groups' day views",
-- `docs/free-plan-exit-plan.md`). So the server answers the whole card in one
-- call.
--
-- Read-only and small: one row per group the caller is in (the limit is 5), two
-- counts each, all computed in the database. `SECURITY DEFINER` so it can count
-- rows the caller's RLS would filter, but it only ever touches groups the
-- caller is a member of, and returns nothing at all for a signed-out caller.

create or replace function public.my_groups_today()
returns table (
  group_id uuid,
  member_count integer,
  done_count integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with me as (
    select auth.uid() as uid
  ),
  mine as (
    select m.group_id
    from public.group_members m
    cross join me
    where m.user_id = me.uid
      and not m.is_banned
  )
  select
    mi.group_id,
    (
      select count(*)::int
      from public.group_members g
      where g.group_id = mi.group_id
        and not g.is_banned
    ) as member_count,
    (
      select count(*)::int
      from public.daily_assignments a
      where a.group_id = mi.group_id
        and a.assignment_date = (now() at time zone 'Asia/Damascus')::date
        and a.status = 'completed'
    ) as done_count
  from mine mi
  order by mi.group_id;
$fn$;

comment on function public.my_groups_today() is
  'One row per group the caller belongs to: how many members it has and how '
  'many finished today (Damascus day). Powers the Today groups card without '
  'one day-view request per group.';

grant execute on function public.my_groups_today() to authenticated;
