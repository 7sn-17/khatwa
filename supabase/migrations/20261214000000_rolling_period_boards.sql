-- The periodic boards are **rolling** windows, not calendar ones (owner's report,
-- 2026-12-14: the weekly board showed nothing).
--
-- `date_trunc('week')` restarts on Monday and `date_trunc('month')` on the 1st, so
-- on those mornings the board was empty until somebody finished a wird — which
-- reads as broken, not as "a new week". The week is now the **last seven days**
-- (today included) and the month the **last thirty**, so a board is never blank
-- just because a calendar turned over. "Today" stays today: a day is a day.
--
-- Three functions compute it: the group board, the app-wide board and the
-- caller's own rank — the last two must agree, or "your rank" contradicts the
-- list it sits under. Each body is taken verbatim from its current definition
-- with only that window replaced.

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
  -- Rolling, not calendar (owner's report, 2026-12-14): `date_trunc('week')`
  -- restarts every Monday, so the weekly board read as empty every Monday
  -- morning; "the last seven days" never blanks a board on a calendar turn.
  start_day := case p_period
    when 'week' then d - 6
    when 'month' then d - 29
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
        t.finished_at asc nulls last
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
  streak integer,
  invitations integer,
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
  if p_sort_by is null or p_sort_by not in (
    'total_points', 'khatmahs', 'periodic_points', 'streak', 'invitations'
  ) then
    raise exception 'invalid_sort' using errcode = '22023';
  end if;

  -- The two counted boards: an index scan on the counter, nothing else.
  if p_sort_by = 'khatmahs' then
    return query
    select t.user_id, pr.display_name, pr.avatar_url,
           rank() over (order by t.khatmahs desc, t.pages desc)::int,
           t.points, t.pages, t.khatmahs, t.streak, t.invitations, t.user_id = me
    from public.global_totals t
    join public.profiles pr on pr.id = t.user_id
    where t.khatmahs > 0
      and not exists (select 1 from public.blocked_users b where b.user_id = t.user_id)
    order by t.khatmahs desc, t.pages desc, t.user_id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0);
    return;
  end if;

  if p_sort_by = 'streak' then
    return query
    select t.user_id, pr.display_name, pr.avatar_url,
           rank() over (order by t.streak desc, t.points desc)::int,
           t.points, t.pages, t.khatmahs, t.streak, t.invitations, t.user_id = me
    from public.global_totals t
    join public.profiles pr on pr.id = t.user_id
    where t.streak > 0
      and not exists (select 1 from public.blocked_users b where b.user_id = t.user_id)
    order by t.streak desc, t.points desc, t.user_id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0);
    return;
  end if;

  if p_sort_by = 'invitations' then
    return query
    select t.user_id, pr.display_name, pr.avatar_url,
           rank() over (order by t.invitations desc, t.points desc)::int,
           t.points, t.pages, t.khatmahs, t.streak, t.invitations, t.user_id = me
    from public.global_totals t
    join public.profiles pr on pr.id = t.user_id
    where t.invitations > 0
      and not exists (select 1 from public.blocked_users b where b.user_id = t.user_id)
    order by t.invitations desc, t.points desc, t.user_id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0);
    return;
  end if;

  if p_sort_by = 'total_points' then
    return query
    select t.user_id, pr.display_name, pr.avatar_url,
           rank() over (order by t.points desc, t.pages desc)::int,
           t.points, t.pages, t.khatmahs, t.streak, t.invitations, t.user_id = me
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
  -- Rolling, not calendar (owner's report, 2026-12-14): `date_trunc('week')`
  -- restarts every Monday, so the weekly board read as empty every Monday
  -- morning; "the last seven days" never blanks a board on a calendar turn.
  start_day := case per
    when 'week' then d - 6
    when 'month' then d - 29
    else d
  end;

  return query
  with totals as (
    select g.user_id, sum(g.points)::bigint as points,
           sum(g.pages)::bigint as pages
    from public.global_points_days g
    where g.day between start_day and d
    group by g.user_id
    having sum(g.points) > 0
  )
  select tt.user_id, pr.display_name, pr.avatar_url,
         rank() over (order by tt.points desc, tt.pages desc)::int,
         tt.points, tt.pages, coalesce(gt.khatmahs, 0)::int,
         coalesce(gt.streak, 0)::int, coalesce(gt.invitations, 0)::int,
         tt.user_id = me
  from totals tt
  join public.profiles pr on pr.id = tt.user_id
  left join public.global_totals gt on gt.user_id = tt.user_id
  where not exists (select 1 from public.blocked_users b where b.user_id = tt.user_id)
  order by tt.points desc, tt.pages desc, tt.user_id
  limit least(greatest(coalesce(p_limit, 20), 1), 50)
  offset greatest(coalesce(p_offset, 0), 0);
end;
$function$;

create or replace function public.my_global_rank(
  p_sort_by text default 'total_points',
  p_period text default null
)
returns table (
  place integer,
  points bigint,
  pages bigint,
  khatmahs integer,
  streak integer,
  invitations integer,
  participants integer
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  d date := (now() at time zone 'Asia/Damascus')::date;
  per text := coalesce(nullif(btrim(coalesce(p_period, '')), ''), 'day');
  start_day date;
  mine public.global_totals;
  my_place integer;
  participants integer;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_sort_by is null or p_sort_by not in (
    'total_points', 'khatmahs', 'periodic_points', 'streak', 'invitations'
  ) then
    raise exception 'invalid_sort' using errcode = '22023';
  end if;

  -- One counted board at a time, each written out: the tie-break is the same
  -- rule everywhere — the metric, then points, then a stable id — and the
  -- participants count is the members who are actually on that board.
  if p_sort_by <> 'periodic_points' then
    select * into mine from public.global_totals t where t.user_id = me;

    if p_sort_by = 'khatmahs' then
      select count(*)::int + 1 into my_place
      from public.global_totals t
      where not exists (
          select 1 from public.blocked_users b where b.user_id = t.user_id
        )
        and (t.khatmahs > coalesce(mine.khatmahs, 0)
             or (t.khatmahs = coalesce(mine.khatmahs, 0) and t.user_id < me));
      select count(*)::int into participants
      from public.global_totals t
      where t.khatmahs > 0
        and not exists (
          select 1 from public.blocked_users b where b.user_id = t.user_id
        );
    elsif p_sort_by = 'streak' then
      select count(*)::int + 1 into my_place
      from public.global_totals t
      where not exists (
          select 1 from public.blocked_users b where b.user_id = t.user_id
        )
        and (t.streak > coalesce(mine.streak, 0)
             or (t.streak = coalesce(mine.streak, 0) and t.user_id < me));
      select count(*)::int into participants
      from public.global_totals t
      where t.streak > 0
        and not exists (
          select 1 from public.blocked_users b where b.user_id = t.user_id
        );
    elsif p_sort_by = 'invitations' then
      select count(*)::int + 1 into my_place
      from public.global_totals t
      where not exists (
          select 1 from public.blocked_users b where b.user_id = t.user_id
        )
        and (t.invitations > coalesce(mine.invitations, 0)
             or (t.invitations = coalesce(mine.invitations, 0)
                 and t.user_id < me));
      select count(*)::int into participants
      from public.global_totals t
      where t.invitations > 0
        and not exists (
          select 1 from public.blocked_users b where b.user_id = t.user_id
        );
    else
      select count(*)::int + 1 into my_place
      from public.global_totals t
      where not exists (
          select 1 from public.blocked_users b where b.user_id = t.user_id
        )
        and (t.points > coalesce(mine.points, 0)
             or (t.points = coalesce(mine.points, 0) and t.user_id < me));
      select count(*)::int into participants
      from public.global_totals t
      where t.points > 0
        and not exists (
          select 1 from public.blocked_users b where b.user_id = t.user_id
        );
    end if;

    return query
    select my_place,
           coalesce(mine.points, 0),
           coalesce(mine.pages, 0),
           coalesce(mine.khatmahs, 0),
           coalesce(mine.streak, 0),
           coalesce(mine.invitations, 0),
           participants;
    return;
  end if;

  if per not in ('day', 'week', 'month') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;
  -- Rolling, not calendar (owner's report, 2026-12-14): `date_trunc('week')`
  -- restarts every Monday, so the weekly board read as empty every Monday
  -- morning; "the last seven days" never blanks a board on a calendar turn.
  start_day := case per
    when 'week' then d - 6
    when 'month' then d - 29
    else d
  end;

  return query
  with totals as (
    select g.user_id,
           sum(g.points)::bigint as points,
           sum(g.pages)::bigint as pages
    from public.global_points_days g
    where g.day between start_day and d
    group by g.user_id
  ),
  mine_row as (
    select coalesce(t.points, 0) as points, coalesce(t.pages, 0) as pages
    from (select 1) one
    left join totals t on t.user_id = me
  )
  select (
           select count(*)::int + 1
           from totals o, mine_row m
           where o.points > m.points
              or (o.points = m.points and o.user_id < me)
         ),
         m.points,
         m.pages,
         coalesce((
           select gt.khatmahs from public.global_totals gt where gt.user_id = me
         ), 0),
         coalesce((
           select gt.streak from public.global_totals gt where gt.user_id = me
         ), 0),
         coalesce((
           select gt.invitations from public.global_totals gt
           where gt.user_id = me
         ), 0),
         (select count(*)::int from totals z where z.points > 0)
  from mine_row m;
end;
$fn$;
