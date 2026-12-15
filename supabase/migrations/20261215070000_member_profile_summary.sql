-- The one member profile a sheet needs (owner, 2026-12-15).
--
-- One read, one shape, so the sheet does not fan out into a dozen calls:
-- the member's public-safe numbers, the group-scoped ones when a group is named,
-- what the caller may do about them, and the groups the two share.
--
-- It is deliberately **public-safe**: a name and a photo are already visible in
-- every list, and nothing else leaves. There is no email, no phone, no Firebase
-- installation id, no IP and no token in the shape — and the tables behind it
-- are read only here (SECURITY DEFINER), with no client grant at all.
--
-- Two reaches, mirroring the rest of the batch:
--   * `p_group_id` given — the caller must be a member of that group, and the
--     answer carries the group's own facts (role, streak, joined date, week);
--   * `p_group_id` null — app-wide, public-safe, for any signed-in member.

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
  in_group boolean := false;
  is_self boolean;
  shared jsonb := '[]'::jsonb;
  week jsonb := '[]'::jsonb;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  is_self := target = me;

  -- A named group is a group the caller is actually in. Without that check the
  -- group scope would be a way to read facts about groups one never joined.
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

    -- The member's own week inside this group: the last seven Damascus days,
    -- oldest first, as the sheet's seven circles.
    select coalesce(jsonb_agg(jsonb_build_object(
             'day', d.day,
             'status', coalesce(a.status, 'none')
           ) order by d.day), '[]'::jsonb)
      into week
    from (
      select ((now() at time zone 'Asia/Damascus')::date - off)::date as day
      from generate_series(6, 0, -1) as off
    ) d
    left join public.daily_assignments a
      on a.group_id = p_group_id
     and a.user_id = target
     and a.assignment_date = d.day;
  end if;

  select * into totals from public.global_totals t where t.user_id = target;

  -- The groups the two share — never for oneself (one's own groups are not
  -- "shared with" anyone), capped at five, oldest membership first so the list
  -- is stable between reads.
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
      order by g.id
      limit 5
    ) s;
  end if;

  return jsonb_build_object(
    'user_id', target,
    'display_name', (select p.display_name from public.profiles p
                      where p.id = target),
    'avatar_url', (select p.avatar_url from public.profiles p
                    where p.id = target),
    'is_self', is_self,
    'group_id', p_group_id,
    'in_group', in_group,
    'role', case when in_group then theirs.role else null end,
    'joined_at', case when in_group then theirs.joined_at else null end,
    'personal_streak', case when in_group then theirs.personal_streak else null end,
    'group_streak', case when in_group
                          then (select g.group_streak from public.groups g
                                 where g.id = p_group_id)
                          else null end,
    'points_total', coalesce(totals.points, 0),
    'pages_total', coalesce(totals.pages, 0),
    'khatmahs_done', coalesce(totals.khatmahs, 0),
    'week', week,
    'capabilities', jsonb_build_object(
      'is_self', is_self,
      -- Only inside a group both are in, and only while both may act: a banned
      -- member is not encouraged, and a banned member does not encourage.
      'can_nudge', (not is_self) and in_group
                   and not mine.is_banned and not theirs.is_banned,
      'can_report', (not is_self) and in_group and not mine.is_banned
    ),
    'shared_groups', shared
  );
end;
$fn$;

revoke all on function public.member_profile_summary(uuid, uuid)
  from public, anon;
grant execute on function public.member_profile_summary(uuid, uuid)
  to authenticated;

comment on function public.member_profile_summary(uuid, uuid) is
  $c$
One member's public-safe profile, for the one sheet every screen draws (ranking,
group roster, admin lists). A named group must be one the caller is in — that is
what makes the group-scoped facts (role, streak, joined date, the seven-day week)
safe to include — and the app-wide form carries only what a list already shows:
a name, a photo, and the all-time totals. No email, phone, installation id or
token is ever part of the shape.
  $c$;
