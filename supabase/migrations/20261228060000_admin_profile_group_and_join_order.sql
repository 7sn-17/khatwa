-- App-admin device-test round (2026-12-28): admin users list ordered by
-- application join date (auth account creation, not last sign-in), and the
-- app-admin member profile includes the member's active group.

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
  member_group jsonb := null;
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

  -- The app admin's user-card profile (no group named) shows the group the
  -- member actually belongs to; the member's own app-wide profile may too.
  if is_self or public.is_app_admin(me) then
    select jsonb_build_object(
             'id', g.id, 'name', g.name, 'cover', g.cover,
             'icon_name', g.icon_name, 'picture_url', g.picture_url,
             'member_count', g.member_count, 'role', m.role,
             'joined_at', m.joined_at)
      into member_group
    from public.group_members m
    join public.groups g on g.id = m.group_id
    where m.user_id = target and not m.is_banned and g.status = 'active'
    order by m.joined_at asc, g.id
    limit 1;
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
    'member_group', member_group,
    'server_now', now()
  );
end;
$fn$;



revoke all on function public.member_profile_summary(uuid, uuid)
  from public, anon;
grant execute on function public.member_profile_summary(uuid, uuid)
  to authenticated;

drop function if exists public.admin_users_list(text, integer, integer);
create function public.admin_users_list(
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
  created_at timestamptz,
  is_verified_owner boolean,
  verification_badge text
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
           pr.is_app_admin,
           coalesce(u.created_at, pr.created_at) as joined_at,
           pr.is_verified_owner, pr.verification_badge
    from public.profiles pr
    left join auth.users u on u.id = pr.id
    where (
      q is null
      or pr.display_name ilike '%' || q || '%'
      or coalesce(u.email, '') ilike '%' || q || '%'
    )
    -- Newest application join (auth account creation) first — never last
    -- sign-in: an older member logging in today must not jump ahead of a new
    -- account, and the admin can always see newly joined users at the top.
    order by coalesce(u.created_at, pr.created_at) desc, pr.id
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
  ),
  page_adjustments as (
    select a.user_id, coalesce(sum(a.pages_delta), 0)::bigint as n
    from public.member_adjustments a
    where a.user_id in (select pg3.id from page pg3)
    group by a.user_id
  )
  select pg.id, pg.display_name, pg.email, pg.avatar_url, pg.is_app_admin,
         exists (select 1 from public.blocked_users b where b.user_id = pg.id),
         coalesce(gc.n, 0),
         greatest(
           coalesce(pp.n, 0) + coalesce(pa.n, 0),
           0::bigint
         ),
         pg.joined_at,
         pg.is_verified_owner,
         pg.verification_badge
  from page pg
  left join group_counts gc on gc.user_id = pg.id
  left join page_pages pp on pp.user_id = pg.id
  left join page_adjustments pa on pa.user_id = pg.id
  order by pg.joined_at desc, pg.id;
end;
$fn$;


revoke all on function public.admin_users_list(text, integer, integer)
  from public, anon;
grant execute on function public.admin_users_list(text, integer, integer)
  to authenticated;
