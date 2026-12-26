-- Ranking movement is measured inside the current season.
--
-- Weekly compares the live place with the snapshot at the start of the current
-- week (Saturday); monthly compares with the snapshot at the start of the
-- current month (day 1). It never compares against the previous week/month.
-- All-time keeps comparing with yesterday's snapshot, as all-time has no
-- season reset.

create or replace function public.get_ranking_board(
  p_classification text,
  p_period text default 'weekly',
  p_limit integer default 100,
  p_offset integer default 0,
  p_day date default null
)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  place integer,
  value bigint,
  movement integer,
  active_days integer,
  pages bigint,
  is_me boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  d date := coalesce(p_day, (now() at time zone 'Asia/Damascus')::date);
  per text := case when p_classification = 'streak'
    then 'all_time' else coalesce(p_period, 'all_time') end;
  bounds record;
  baseline_day date;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_classification is null or p_classification not in (
    'pages', 'points', 'khatmahs', 'streak', 'invitations'
  ) then
    raise exception 'invalid_classification' using errcode = '22023';
  end if;
  if per not in ('weekly', 'monthly', 'all_time') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;

  select * into bounds from public.season_bounds(per, d);
  baseline_day := case
    when per = 'all_time' then d - 1
    else bounds.start_day
  end;

  return query
  with vals as (
    select * from public.ranking_values(d, p_classification, per)
  ),
  ranked as (
    select
      v.user_id, v.value, v.active_days, v.pages,
      rank() over (
        order by v.value desc, v.active_days desc, v.pages desc
      )::int as place
    from vals v
    where v.value > 0
  )
  select
    r.user_id,
    p.display_name,
    p.avatar_url,
    r.place,
    r.value,
    coalesce((
      select rp.place from public.ranking_places rp
      where rp.day = baseline_day
        and rp.classification = p_classification
        and rp.period = per
        and rp.user_id = r.user_id
    ), r.place) - r.place as movement,
    r.active_days,
    r.pages,
    r.user_id = me as is_me
  from ranked r
  join public.profiles p on p.id = r.user_id
  order by r.place, r.value desc, r.active_days desc, r.pages desc, r.user_id
  limit least(greatest(coalesce(p_limit, 100), 1), 200)
  offset greatest(coalesce(p_offset, 0), 0);
end;
$fn$;

comment on function public.get_ranking_board(text, text, integer, integer, date)
  is 'The app-wide ranking board for a classification (pages, points, khatmahs, streak, invitations) and fixed season (weekly Sat-Fri, monthly, all_time). Weekly and monthly movement compares the live place with the start-day snapshot of the current season (never the previous week/month); all-time compares with yesterday.';

revoke all on function public.get_ranking_board(text, text, integer, integer, date)
  from public, anon;
grant execute on function public.get_ranking_board(text, text, integer, integer, date)
  to authenticated;
