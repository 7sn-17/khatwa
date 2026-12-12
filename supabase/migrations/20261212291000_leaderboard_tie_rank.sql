-- Fix: a tie-break key inside a `rank()` window destroys the tie.
--
-- `20261212290000_points_economy` ordered the window by
-- `points desc, pages desc, finished_at, user_id`. `user_id` is unique, so every
-- row became strictly before the next one and `rank()` behaved exactly like the
-- `row_number()` it was meant to replace: two identical days still got different
-- places. (Caught by `supabase/tests/points_economy.sql`, check 5.1.)
--
-- The identity stays in the outer `order by` — that is what makes the output
-- deterministic — and never inside the window.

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