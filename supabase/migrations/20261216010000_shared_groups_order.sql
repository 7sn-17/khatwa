-- The five shared groups a member card shows, in a stable order.
--
-- The cap of five was ordered by `g.id` alone. Group ids are random UUIDs,
-- so *which* five a member saw was arbitrary and could change between two
-- reads of the same data — the same class of defect as «a tie decided by a
-- UUID», which this project forbids everywhere else. It showed up as a
-- flaking suite (batch_8's «a group both are in is shared»): with six shared
-- groups, whether the asserted one was inside the five depended on its uuid.
--
-- The order is now the group's own creation, newest first, with the id as the
-- tiebreaker (groups made in one transaction share a `created_at`), so the
-- same data always answers the same five.
--
-- Copied from the **latest** definition of this function (20261215100000,
-- which carried the sanctions history on top of 20261215090000) so nothing
-- later is reverted by this file — only the `order by` line changes.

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
  may_see boolean;
  shared jsonb := '[]'::jsonb;
  week jsonb := '[]'::jsonb;
  history jsonb := '[]'::jsonb;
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

  -- The groups the two share — never for oneself, capped at five.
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

  -- The sanctions history, only for the reach that may see it. `may_see` is
  -- what the sheet also reads to choose an honest empty state over a hidden
  -- section; the array itself stays empty when it is false.
  may_see := is_self
             or public.is_app_admin(me)
             or (p_group_id is not null
                 and in_group
                 and public.is_group_admin(p_group_id));

  if may_see then
    -- `jsonb_agg` keeps the input order, and the inner query orders by the
    -- real timestamptz — never by the text form of it.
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
        -- Self sees their whole record; an admin sees the group they named
        -- (null = every group) exactly as `admin_penalty_list` does.
        and (is_self or p_group_id is null or p.group_id = p_group_id)
      order by p.created_at desc
      limit 50
    ) h;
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
      'can_nudge', (not is_self) and in_group
                   and not mine.is_banned and not theirs.is_banned,
      'can_report', (not is_self) and in_group and not mine.is_banned,
      'can_view_penalties', may_see
    ),
    'penalties', history,
    'shared_groups', shared,
    -- The clock every countdown on the sheet is measured against.
    'server_now', now()
  );
end;
$fn$;
