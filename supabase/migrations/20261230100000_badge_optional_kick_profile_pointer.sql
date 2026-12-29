-- Badge description optional (empty clears it), reading_page in the profile
-- summary for the admin adjust screen, and kick wording uses المشرف.

create or replace function public.admin_update_verification_badge_config(
  p_badge text default null,
  p_name text default null,
  p_description text default null,
  p_auto_blue_enabled boolean default null
)
returns table (
  auto_blue_enabled boolean,
  gold_name text,
  gold_description text,
  gray_name text,
  gray_description text,
  blue_name text,
  blue_description text,
  updated_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  badge text := nullif(lower(btrim(coalesce(p_badge, ''))), '');
  clean_name text := nullif(btrim(coalesce(p_name, '')), '');
  clean_desc text := case when p_description is null then null else btrim(p_description) end;
  before_row public.verification_badge_config;
  after_row public.verification_badge_config;
begin
  if me is null or not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if badge is not null and badge not in ('gold', 'gray', 'blue') then
    raise exception 'invalid_badge' using errcode = '22023';
  end if;
  if badge is null and (p_name is not null or p_description is not null) then
    raise exception 'invalid_badge' using errcode = '22023';
  end if;
  if p_name is not null and clean_name is null then
    raise exception 'title_required' using errcode = '22023';
  end if;
  if clean_name is not null and char_length(clean_name) > 60 then
    raise exception 'title_too_long' using errcode = '22023';
  end if;
  if p_description is not null and char_length(coalesce(clean_desc, '')) > 240 then
    raise exception 'body_too_long' using errcode = '22023';
  end if;

  select * into before_row
  from public.verification_badge_config
  where id
  for update;
  if not found then
    insert into public.verification_badge_config (id) values (true);
    select * into before_row
    from public.verification_badge_config
    where id
    for update;
  end if;

  update public.verification_badge_config c
  set
    auto_blue_enabled = coalesce(p_auto_blue_enabled, c.auto_blue_enabled),
    gold_name = case
      when badge = 'gold' and clean_name is not null then clean_name
      else c.gold_name
    end,
    gold_description = case
      when badge = 'gold' and clean_desc is not null then clean_desc
      else c.gold_description
    end,
    gray_name = case
      when badge = 'gray' and clean_name is not null then clean_name
      else c.gray_name
    end,
    gray_description = case
      when badge = 'gray' and clean_desc is not null then clean_desc
      else c.gray_description
    end,
    blue_name = case
      when badge = 'blue' and clean_name is not null then clean_name
      else c.blue_name
    end,
    blue_description = case
      when badge = 'blue' and clean_desc is not null then clean_desc
      else c.blue_description
    end,
    updated_at = now(),
    updated_by = me
  where c.id;

  select * into after_row from public.verification_badge_config where id;
  perform public.sync_leader_verification_badge();

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (
    me,
    'verification_badge_config_updated',
    null,
    jsonb_build_object(
      'badge', badge,
      'name', clean_name,
      'description', clean_desc,
      'auto_blue_enabled', p_auto_blue_enabled,
      'before', jsonb_build_object(
        'auto_blue_enabled', before_row.auto_blue_enabled,
        'gold_name', before_row.gold_name,
        'gold_description', before_row.gold_description,
        'gray_name', before_row.gray_name,
        'gray_description', before_row.gray_description,
        'blue_name', before_row.blue_name,
        'blue_description', before_row.blue_description
      ),
      'after', jsonb_build_object(
        'auto_blue_enabled', after_row.auto_blue_enabled,
        'gold_name', after_row.gold_name,
        'gold_description', after_row.gold_description,
        'gray_name', after_row.gray_name,
        'gray_description', after_row.gray_description,
        'blue_name', after_row.blue_name,
        'blue_description', after_row.blue_description
      )
    )
  );

  return query
  select
    after_row.auto_blue_enabled,
    after_row.gold_name,
    after_row.gold_description,
    after_row.gray_name,
    after_row.gray_description,
    after_row.blue_name,
    after_row.blue_description,
    after_row.updated_at;
end;
$fn$;

revoke all on function public.admin_update_verification_badge_config(
  text, text, text, boolean
) from public, anon;
grant execute on function public.admin_update_verification_badge_config(
  text, text, text, boolean
) to authenticated;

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
  streak_frozen_value boolean := false;
  rank_value integer := 1;
  member_group jsonb := null;
  i_am_app_admin boolean := public.is_app_admin(me);
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  is_self := target = me;

  if p_group_id is not null then
    select * into mine
    from public.group_members m
    where m.group_id = p_group_id and m.user_id = me;
    if mine.user_id is null and not i_am_app_admin then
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
  select coalesce(up.streak_frozen, false) into streak_frozen_value
  from public.user_progress up where up.user_id = target;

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

  may_see := is_self
             or i_am_app_admin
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

  if i_am_app_admin then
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
    'streak_frozen', coalesce(streak_frozen_value, false),
    'group_streak', group_streak_value,
    'points_total', coalesce(totals.points, 0),
    'pages_total', coalesce(totals.pages, 0),
    'reading_page', coalesce((
      select up.page_pointer from public.user_progress up
      where up.user_id = target
    ), 0),
    'khatmahs_done', coalesce(totals.khatmahs, 0),
    'rank', rank_value,
    'week', public.member_week_strip(target, p_group_id),
    'badges', public.member_earned_badges(target),
    'capabilities', jsonb_build_object(
      'is_self', is_self,
      'can_nudge', (not is_self) and in_group
                   and mine.user_id is not null
                   and not coalesce(mine.is_banned, false)
                   and not coalesce(theirs.is_banned, false),
      'can_report', (not is_self) and in_group
                    and mine.user_id is not null
                    and not coalesce(mine.is_banned, false),
      'can_view_penalties', may_see
    ),
    'penalties', history,
    'shared_groups', shared,
    'member_group', member_group,
    'server_now', now()
  );
end;
$fn$;
revoke all on function public.member_profile_summary(uuid, uuid) from public, anon;
grant execute on function public.member_profile_summary(uuid, uuid) to authenticated;
