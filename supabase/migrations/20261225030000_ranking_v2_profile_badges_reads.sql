-- Ranking V2 — profile facts, earned badges, all-badge progress, and the
-- server-backed celebration queue.

-- ===========================================================================
-- 1. Earned badges for a profile (earned only; leader must be current)
-- ===========================================================================

create or replace function public.member_earned_badges(p_user uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $fn$
  select coalesce(jsonb_agg(jsonb_build_object(
    'badge_id', ba.badge_id,
    'count', ba.count,
    'current', ba.badge_id = 'khatwa_leader'
  ) order by ba.first_earned_at, ba.badge_id), '[]'::jsonb)
  from public.badge_awards ba
  where ba.user_id = p_user
    and (
      ba.badge_id <> 'khatwa_leader'
      or exists (
        select 1 from public.badge_leaders bl
        where bl.badge_id = 'khatwa_leader' and bl.user_id = p_user
      )
    );
$fn$;

revoke all on function public.member_earned_badges(uuid)
  from public, anon, authenticated;

-- Weekly strip (Saturday → Friday) of the current Damascus week. A day with
-- no assignment has status 'none'; future days also read 'none' until reached.
create or replace function public.member_week_strip(
  p_user uuid,
  p_group uuid default null
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $fn$
  with bounds as (
    select public.week_start_of((now() at time zone 'Asia/Damascus')::date)
      as start_day
  ),
  days as (
    select (bounds.start_day + off)::date as day
    from bounds, generate_series(0, 6) as off
  ),
  marks as (
    select
      d.day,
      bool_or(a.status = 'completed') as did_complete,
      bool_or(a.status = 'frozen') as did_freeze,
      bool_or(a.status = 'pending') as is_pending,
      bool_or(a.status = 'missed') as did_miss
    from days d
    left join public.daily_assignments a
      on a.user_id = p_user
     and a.assignment_date = d.day
     and (p_group is null or a.group_id = p_group)
    group by d.day
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'day', m.day,
    'status', case
      when m.day > (now() at time zone 'Asia/Damascus')::date then 'none'
      when m.did_complete then 'completed'
      when m.did_freeze then 'frozen'
      when m.is_pending then 'pending'
      when m.did_miss then 'missed'
      else 'none'
    end
  ) order by m.day), '[]'::jsonb)
  from marks m;
$fn$;

revoke all on function public.member_week_strip(uuid, uuid)
  from public, anon, authenticated;

-- ===========================================================================
-- 2. The member profile, V2
-- ===========================================================================

create or replace function public.member_profile_summary(
  p_group_id uuid default null,
  p_user_id uuid default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  target uuid := coalesce(p_user_id, me);
  mine public.group_members;
  theirs public.group_members;
  totals public.global_totals;
  profile public.profiles;
  in_group boolean := false;
  is_self boolean;
  may_see boolean;
  shared jsonb := '[]'::jsonb;
  history jsonb := '[]'::jsonb;
  joined_at timestamptz;
  streak_value integer := 0;
  group_streak_value integer;
  rank_value integer := 1;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  is_self := target = me;

  if p_group_id is not null then
    select * into mine
    from public.group_members m
    where m.group_id = p_group_id and m.user_id = me;
    if mine.user_id is null then
      raise exception 'forbidden' using errcode = '42501';
    end if;

    select * into theirs
    from public.group_members m
    where m.group_id = p_group_id and m.user_id = target;
    in_group := theirs.user_id is not null;
    group_streak_value := (
      select g.group_streak from public.groups g where g.id = p_group_id
    );
  end if;

  select * into profile from public.profiles p where p.id = target;
  if profile.id is null then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;

  select * into totals from public.global_totals t where t.user_id = target;

  joined_at := case
    when in_group then theirs.joined_at
    else profile.created_at
  end;
  streak_value := case
    when in_group then coalesce(theirs.personal_streak, 0)
    else coalesce(totals.streak, 0)
  end;

  select count(*)::int + 1 into rank_value
  from public.global_totals o
  where not exists (
      select 1 from public.blocked_users b where b.user_id = o.user_id
    )
    and (
      o.points > coalesce(totals.points, 0)
      or (
        o.points = coalesce(totals.points, 0)
        and (
          o.active_days > coalesce(totals.active_days, 0)
          or (
            o.active_days = coalesce(totals.active_days, 0)
            and o.pages > coalesce(totals.pages, 0)
          )
        )
      )
    );

  if not is_self then
    select coalesce(jsonb_agg(row order by row ->> 'name'), '[]'::jsonb)
      into shared
    from (
      select jsonb_build_object(
               'id', g.id,
               'name', g.name,
               'cover', g.cover,
               'icon_name', g.icon_name,
               'picture_url', g.picture_url,
               'member_count', g.member_count
             ) as row
      from public.groups g
      join public.group_members a on a.group_id = g.id and a.user_id = me
      join public.group_members b on b.group_id = g.id and b.user_id = target
      order by g.created_at desc, g.id
      limit 5
    ) s;
  end if;

  -- Kept in the server shape for existing admin/security contracts; the V2
  -- profile screen simply does not draw a sanctions section.
  may_see := is_self
             or public.is_app_admin(me)
             or (p_group_id is not null
                 and in_group
                 and public.is_group_admin(p_group_id));
  if may_see then
    select coalesce(jsonb_agg(row), '[]'::jsonb)
      into history
    from (
      select jsonb_build_object(
               'id', p.id,
               'scope', p.scope,
               'group_id', p.group_id,
               'group_name', g.name,
               'type', p.type,
               'reason', p.reason,
               'params', p.params,
               'starts_at', p.starts_at,
               'ends_at', p.ends_at,
               'active', p.active,
               'expired', (p.ends_at is not null and p.ends_at <= now()),
               'lifted_at', p.lifted_at,
               'lift_reason', p.lift_reason,
               'created_at', p.created_at
             ) as row
      from public.penalties p
      left join public.groups g on g.id = p.group_id
      where p.target_id = target
        and (is_self or p_group_id is null or p.group_id = p_group_id)
      order by p.created_at desc
      limit 50
    ) h;
  end if;

  return jsonb_build_object(
    'user_id', target,
    'display_name', profile.display_name,
    'avatar_url', profile.avatar_url,
    'is_self', is_self,
    'group_id', p_group_id,
    'in_group', in_group,
    'role', case when in_group then theirs.role else null end,
    'joined_at', joined_at,
    'personal_streak', streak_value,
    'group_streak', group_streak_value,
    'points_total', coalesce(totals.points, 0),
    'pages_total', coalesce(totals.pages, 0),
    'khatmahs_done', coalesce(totals.khatmahs, 0),
    'rank', rank_value,
    'week', public.member_week_strip(target, p_group_id),
    'badges', public.member_earned_badges(target),
    'capabilities', jsonb_build_object(
      'is_self', is_self,
      'can_nudge', (not is_self) and in_group
                   and not mine.is_banned and not theirs.is_banned,
      'can_report', (not is_self) and in_group and not mine.is_banned,
      'can_view_penalties', may_see
    ),
    'penalties', history,
    'shared_groups', shared,
    'server_now', now()
  );
end;
$fn$;

revoke all on function public.member_profile_summary(uuid, uuid)
  from public, anon;
grant execute on function public.member_profile_summary(uuid, uuid)
  to authenticated;

comment on function public.member_profile_summary(uuid, uuid) is
  'One member profile for the ranking/roster sheet: real streak and join date on both the app-wide and group reaches, the current Saturday-Friday week strip, earned badges only, and no nudge/sanctions controls.';

-- ===========================================================================
-- 3. All 16 badges with locked state and progress (Statistics)
-- ===========================================================================

create or replace function public.my_badge_stats()
returns table (
  badge_id text,
  earned boolean,
  count integer,
  current boolean,
  progress integer,
  target integer
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  totals public.global_totals;
  completed_khatmahs integer := 0;
  extra_pages bigint := 0;
  adhkar_days integer := 0;
  best_streak integer := 0;
  pages bigint := 0;
  invitations integer := 0;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into totals from public.global_totals t where t.user_id = me;
  pages := coalesce(totals.pages, 0);
  invitations := coalesce(totals.invitations, 0);
  best_streak := coalesce(totals.best_streak, 0);

  select count(*)::int into completed_khatmahs
  from public.khatmah_members km
  where km.user_id = me and km.completed;

  select coalesce(sum(g.extra_pages), 0)::bigint into extra_pages
  from public.global_points_days g where g.user_id = me;

  select count(*)::int into adhkar_days
  from public.global_points_days g
  where g.user_id = me and g.adhkar_points > 0;

  return query
  with catalog(badge_id, ord) as (
    values
      ('champion_week', 1),
      ('champion_month', 2),
      ('top_three', 3),
      ('top_ten', 4),
      ('perfect_week', 5),
      ('khatwa_leader', 6),
      ('first_khatmah', 7),
      ('five_khatmahs', 8),
      ('thousand_pages', 9),
      ('bidder', 10),
      ('dhakir', 11),
      ('inviter', 12),
      ('streak_30', 13),
      ('streak_60', 14),
      ('streak_90', 15),
      ('streak_100', 16)
  ),
  base as (
    select
      c.badge_id,
      c.ord,
      coalesce(ba.count, 0)::int as award_count,
      case c.badge_id
        when 'champion_week' then null
        when 'champion_month' then null
        when 'top_three' then null
        when 'top_ten' then null
        when 'perfect_week' then null
        when 'khatwa_leader' then null
        when 'first_khatmah' then 1
        when 'five_khatmahs' then 5
        when 'thousand_pages' then 1000
        when 'bidder' then 100
        when 'dhakir' then 30
        when 'inviter' then 10
        when 'streak_30' then 30
        when 'streak_60' then 60
        when 'streak_90' then 90
        else 100
      end as target,
      case c.badge_id
        when 'first_khatmah' then least(completed_khatmahs, 1)
        when 'five_khatmahs' then least(completed_khatmahs, 5)
        when 'thousand_pages' then least(pages, 1000)::int
        when 'bidder' then least(extra_pages, 100)::int
        when 'dhakir' then least(adhkar_days, 30)
        when 'inviter' then least(invitations, 10)
        when 'streak_30' then least(best_streak, 30)
        when 'streak_60' then least(best_streak, 60)
        when 'streak_90' then least(best_streak, 90)
        when 'streak_100' then least(best_streak, 100)
        else 0
      end as progress,
      ba.user_id is not null as has_award,
      exists (
        select 1 from public.badge_leaders bl
        where bl.badge_id = 'khatwa_leader' and bl.user_id = me
      ) as is_leader
    from catalog c
    left join public.badge_awards ba
      on ba.user_id = me and ba.badge_id = c.badge_id
  )
  select
    b.badge_id,
    case when b.badge_id = 'khatwa_leader' then b.is_leader
         else b.has_award end,
    b.award_count,
    b.badge_id = 'khatwa_leader' and b.is_leader,
    b.progress,
    b.target
  from base b
  order by b.ord;
end;
$fn$;

revoke all on function public.my_badge_stats() from public, anon;
grant execute on function public.my_badge_stats() to authenticated;

-- ===========================================================================
-- 4. The celebration queue (shown once, marked server-side)
-- ===========================================================================

create or replace function public.my_badge_celebrations()
returns table (
  id bigint,
  badge_id text,
  reason text,
  earned_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  return query
  select bc.id, bc.badge_id, bc.reason, bc.earned_at
  from public.badge_celebrations bc
  where bc.user_id = me and bc.shown_at is null
  order by bc.id
  limit 50;
end;
$fn$;

revoke all on function public.my_badge_celebrations() from public, anon;
grant execute on function public.my_badge_celebrations() to authenticated;

create or replace function public.mark_badge_celebration_shown(p_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  update public.badge_celebrations bc
     set shown_at = now()
   where bc.id = p_id and bc.user_id = me and bc.shown_at is null;
end;
$fn$;

revoke all on function public.mark_badge_celebration_shown(bigint)
  from public, anon;
grant execute on function public.mark_badge_celebration_shown(bigint)
  to authenticated;

-- ===========================================================================
-- 5. The app's ranking/profile reads expose the new sources
-- ===========================================================================

-- Keep the legacy `get_global_leaderboard` / `my_global_rank` functions for old
-- clients, but let their tie-break use the new active-days rule too.
create or replace function public.get_global_leaderboard(
  p_sort_by text default 'total_points',
  p_period text default null,
  p_limit integer default 20,
  p_offset integer default 0
)
returns table (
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
set search_path = ''
as $fn$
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

  if p_sort_by = 'khatmahs' then
    return query
    select t.user_id, pr.display_name, pr.avatar_url,
           rank() over (order by t.khatmahs desc, t.active_days desc, t.pages desc)::int,
           t.points, t.pages, t.khatmahs, t.streak, t.invitations, t.user_id = me
    from public.global_totals t
    join public.profiles pr on pr.id = t.user_id
    where t.khatmahs > 0
      and not exists (select 1 from public.blocked_users b where b.user_id = t.user_id)
    order by t.khatmahs desc, t.active_days desc, t.pages desc, t.user_id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0);
    return;
  end if;

  if p_sort_by = 'streak' then
    return query
    select t.user_id, pr.display_name, pr.avatar_url,
           rank() over (order by t.streak desc, t.active_days desc, t.pages desc)::int,
           t.points, t.pages, t.khatmahs, t.streak, t.invitations, t.user_id = me
    from public.global_totals t
    join public.profiles pr on pr.id = t.user_id
    where t.streak > 0
      and not exists (select 1 from public.blocked_users b where b.user_id = t.user_id)
    order by t.streak desc, t.active_days desc, t.pages desc, t.user_id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0);
    return;
  end if;

  if p_sort_by = 'invitations' then
    return query
    select t.user_id, pr.display_name, pr.avatar_url,
           rank() over (order by t.invitations desc, t.active_days desc, t.pages desc)::int,
           t.points, t.pages, t.khatmahs, t.streak, t.invitations, t.user_id = me
    from public.global_totals t
    join public.profiles pr on pr.id = t.user_id
    where t.invitations > 0
      and not exists (select 1 from public.blocked_users b where b.user_id = t.user_id)
    order by t.invitations desc, t.active_days desc, t.pages desc, t.user_id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0);
    return;
  end if;

  if p_sort_by = 'total_points' then
    return query
    select t.user_id, pr.display_name, pr.avatar_url,
           rank() over (order by t.points desc, t.active_days desc, t.pages desc)::int,
           t.points, t.pages, t.khatmahs, t.streak, t.invitations, t.user_id = me
    from public.global_totals t
    join public.profiles pr on pr.id = t.user_id
    where t.points > 0
      and not exists (select 1 from public.blocked_users b where b.user_id = t.user_id)
    order by t.points desc, t.active_days desc, t.pages desc, t.user_id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0);
    return;
  end if;

  if per not in ('day', 'week', 'month') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;
  start_day := case per
    when 'week' then d - 6
    when 'month' then d - 29
    else d
  end;

  return query
  with totals as (
    select g.user_id, sum(g.points)::bigint as points,
           sum(g.pages)::bigint as pages,
           count(*) filter (where g.points > 0 or g.pages > 0)::int
             as active_days
    from public.global_points_days g
    where g.day between start_day and d
    group by g.user_id
    having sum(g.points) > 0
  )
  select tt.user_id, pr.display_name, pr.avatar_url,
         rank() over (order by tt.points desc, tt.active_days desc, tt.pages desc)::int,
         tt.points, tt.pages, coalesce(gt.khatmahs, 0)::int,
         coalesce(gt.streak, 0)::int, coalesce(gt.invitations, 0)::int,
         tt.user_id = me
  from totals tt
  join public.profiles pr on pr.id = tt.user_id
  left join public.global_totals gt on gt.user_id = tt.user_id
  where not exists (select 1 from public.blocked_users b where b.user_id = tt.user_id)
  order by tt.points desc, tt.active_days desc, tt.pages desc, tt.user_id
  limit least(greatest(coalesce(p_limit, 20), 1), 50)
  offset greatest(coalesce(p_offset, 0), 0);
end;
$fn$;

revoke all on function public.get_global_leaderboard(text, text, integer, integer)
  from public, anon;
grant execute on function public.get_global_leaderboard(text, text, integer, integer)
  to authenticated;
