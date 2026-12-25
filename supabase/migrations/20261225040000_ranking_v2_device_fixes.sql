-- Ranking V2 device-test round 2: today's points-source breakdown and the
-- app-admin users ordering.
--
-- `my_points_sources_today()` reads the caller's one authoritative
-- `global_points_days` row for the current Asia/Damascus day, so the five
-- rows shown under «يومي» are the server's own numbers and add up exactly to
-- the day's total. A day with no row returns five zeroes (never an error).
--
-- `admin_users_list` now orders by the latest sign-in when there is one, and
-- by registration otherwise, newest first. Its signature, search and returned
-- columns are unchanged, so existing clients keep working.
create or replace function public.my_points_sources_today()
returns table (
  wird integer,
  extra integer,
  adhkar integer,
  streak integer,
  rewards integer,
  total integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with me as (select auth.uid() as uid),
  today as (
    select (now() at time zone 'Asia/Damascus')::date as day
  ),
  parts as (
    select
      coalesce(sum(g.wird_points), 0)::int as wird,
      coalesce(sum(g.extra_points), 0)::int as extra,
      coalesce(sum(g.adhkar_points), 0)::int as adhkar,
      coalesce(sum(g.streak_points), 0)::int as streak,
      (coalesce(sum(g.reward_points), 0)
        + coalesce(sum(g.referral_points), 0))::int as rewards
    from public.global_points_days g
    cross join me
    cross join today
    where me.uid is not null
      and g.user_id = me.uid
      and g.day = today.day
  )
  select
    p.wird,
    p.extra,
    p.adhkar,
    p.streak,
    p.rewards,
    (p.wird + p.extra + p.adhkar + p.streak + p.rewards)::int as total
  from parts p;
$fn$;

comment on function public.my_points_sources_today() is
  'The caller''s five source totals for the current Asia/Damascus day, read from global_points_days; total is the exact sum of the five rows.';

revoke all on function public.my_points_sources_today() from public, anon;
grant execute on function public.my_points_sources_today() to authenticated;

create or replace function public.admin_users_list(
  p_search text default null,
  p_limit integer default 20,
  p_offset integer default 0
)
returns table (
  id uuid,
  display_name text,
  email text,
  avatar_url text,
  is_app_admin boolean,
  is_banned boolean,
  groups_count integer,
  pages_read bigint,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  q text := nullif(btrim(coalesce(p_search, '')), '');
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return query
  with page as (
    select pr.id, pr.display_name, u.email::text as email, pr.avatar_url,
           pr.is_app_admin, pr.created_at
    from public.profiles pr
    left join auth.users u on u.id = pr.id
    where (
      q is null
      or pr.display_name ilike '%' || q || '%'
      or coalesce(u.email, '') ilike '%' || q || '%'
    )
    -- Most recent activity first: a sign-in when auth has one, otherwise the
    -- registration timestamp. This puts the newest member at the top while
    -- keeping search working on the same sorted list.
    order by coalesce(u.last_sign_in_at, pr.created_at) desc,
             pr.created_at desc, pr.id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0)
  ),
  group_counts as (
    select m.user_id, count(*)::int as n
    from public.group_members m
    where m.user_id in (select pg1.id from page pg1) and not m.is_banned
    group by m.user_id
  ),
  page_pages as (
    select l.user_id, coalesce(sum(l.pages_read), 0)::bigint as n
    from public.points_ledger l
    where l.user_id in (select pg2.id from page pg2) and l.source = 'daily'
    group by l.user_id
  )
  select pg.id, pg.display_name, pg.email, pg.avatar_url, pg.is_app_admin,
         exists (select 1 from public.blocked_users b where b.user_id = pg.id),
         coalesce(gc.n, 0), coalesce(pp.n, 0), pg.created_at
  from page pg
  left join group_counts gc on gc.user_id = pg.id
  left join page_pages pp on pp.user_id = pg.id;
end;
$fn$;
