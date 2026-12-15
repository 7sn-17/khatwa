-- Reports & penalties — the UI's server half (owner's report, 2026-12-15).
--
-- Three things the screens need and the schema did not yet carry:
--
--   1. `report_member` learns the reporter's **category**. It has always
--      defaulted to 'other' because the RPC had no such parameter, so every
--      queue row read «أخرى» whatever the member picked. The five categories
--      are the ones `reports_category_check` already allows.
--   2. `member_profile_summary` carries the member's **sanctions history** —
--      in the same one read the sheet already makes, gated by the same reach
--      that lets `admin_penalty_list` answer: self, an app admin, or the admin
--      of the named group the target is in. A regular member never receives
--      another member's penalties, in the shape or in the UI.
--   3. Nothing here weakens a guard. `admin_penalty_apply` is unchanged; the
--      only client-facing signature that moves is `report_member`, forward-only.

-- 1. `report_member` carries the category ------------------------------------

-- Replace the four-argument body with the five-argument one. The fifth has a
-- default so an older client (and the existing suites' three- and four-argument
-- calls) keeps working and still files a category of 'other'; only the app
-- that sends `p_category` can record anything else.
drop function if exists public.report_member(uuid, uuid, text, text);

create or replace function public.report_member(
  p_group uuid,
  p_reported uuid,
  p_reason text,
  p_details text default null,
  p_category text default 'other'
)
returns public.reports
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  created public.reports;
  today date := (now() at time zone 'Asia/Damascus')::date;
  recent int;
  cat text := coalesce(nullif(btrim(p_category), ''), 'other');
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if cat not in ('inappropriate', 'harassment', 'spam', 'cheating', 'other') then
    raise exception 'invalid_category' using errcode = '22023';
  end if;
  if not public.is_group_member(p_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  if p_reported = me then
    raise exception 'cannot_report_self' using errcode = 'P0001';
  end if;
  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = p_reported and not m.is_banned
  ) then
    raise exception 'target_not_member' using errcode = 'P0001';
  end if;
  if p_reason is null or char_length(btrim(p_reason)) not between 2 and 60 then
    raise exception 'invalid_reason' using errcode = '22023';
  end if;
  if p_details is not null and char_length(p_details) > 500 then
    raise exception 'details_too_long' using errcode = '22023';
  end if;

  -- One report per person per group per day, and a hard daily cap: the button
  -- must not become a spam channel (free tier, §3.2).
  if exists (
    select 1 from public.reports r
    where r.reporter_id = me and r.reported_id = p_reported
      and r.group_id = p_group and r.created_at::date = today
  ) then
    raise exception 'already_reported_today' using errcode = 'P0001';
  end if;
  select count(*) into recent
  from public.reports r
  where r.reporter_id = me and r.created_at > now() - interval '1 day';
  if recent >= 10 then
    raise exception 'report_limit' using errcode = 'P0001';
  end if;

  insert into public.reports (
    reporter_id, reported_id, group_id, reason, details, category
  )
  values (
    me, p_reported, p_group, btrim(p_reason), nullif(btrim(p_details), ''), cat
  )
  returning * into created;

  return created;
end;
$fn$;

revoke all on function public.report_member(uuid, uuid, text, text, text)
  from public;
grant execute on function public.report_member(uuid, uuid, text, text, text)
  to authenticated;

-- 2. `member_profile_summary` carries the sanctions history -------------------
--
-- The one read the sheet makes keeps being the one read: the history is a
-- field of the same jsonb, never a second RPC on open. It is gated by the same
-- matrix `admin_penalty_list` uses, so the shape can never hand a regular member
-- another member's decisions:
--
--   * target = caller          → their own history, every group and app-wide;
--   * caller is an app admin   → the target's, across the groups named or all;
--   * caller administers the named group and the target is in it
--                              → that group's decisions only.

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
      order by g.id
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
token is ever part of the shape. The `penalties` array is empty unless the
caller reaches them: the member themselves, an app admin, or the admin of the
named group the target belongs to.
  $c$;