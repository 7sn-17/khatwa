-- Device-test round follow-up (2026-12-28):
--   * Report notifications are explicitly push-enabled for every app admin,
--     and only app admins; the existing statement-level trigger pokes the
--     sender so the phone notification arrives with the inbox row.
--   * member_profile_summary exposes member_group only to app admins (not to
--     the member themselves), so the profile Group row is app-admin only.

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
  grp_name text;
  reported_name text;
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
      and r.group_id = p_group
      and (r.created_at at time zone 'Asia/Damascus')::date = today
  ) then
    raise exception 'already_reported_today' using errcode = 'P0001';
  end if;
  select count(*) into recent
  from public.reports r
  where r.reporter_id = me and r.created_at > now() - interval '1 day';
  if recent >= 10 then
    raise exception 'report_limit' using errcode = 'P0001';
  end if;

  select name into grp_name from public.groups where id = p_group;
  select display_name into reported_name from public.profiles where id = p_reported;

  insert into public.reports (
    reporter_id, reported_id, group_id, reason, details, category
  )
  values (
    me, p_reported, p_group, btrim(p_reason), nullif(btrim(p_details), ''), cat
  )
  returning * into created;

  -- Reports belong to the application administration only. Every app admin
  -- gets one inbox+push notice for this report (never the group admins).
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, push_enabled
  )
  select
    p.id, p_group, 'report_received',
    'report_received:' || created.id::text || ':' || p.id::text,
    today,
    jsonb_build_object(
      'report_id', created.id,
      'reported', reported_name,
      'reason', btrim(p_reason),
      'group', grp_name,
      'scope', 'group'
    ),
    true
  from public.profiles p
  where p.is_app_admin
  on conflict (dedupe_key) do nothing;

  return created;
end;
$fn$;

revoke all on function public.report_member(uuid, uuid, text, text, text)
  from public, anon;
grant execute on function public.report_member(uuid, uuid, text, text, text)
  to authenticated;

create or replace function public.report_user_global(
  p_user uuid,
  p_reason text,
  p_details text default null,
  p_category text default 'other'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  cat text := coalesce(nullif(btrim(p_category), ''), 'other');
  row_out public.global_reports;
  recent int;
  created_now boolean := false;
  reported_name text;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_user is null then
    raise exception 'invalid_target' using errcode = '22023';
  end if;
  if p_user = me then
    raise exception 'cannot_report_self' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    raise exception 'target_not_found' using errcode = 'P0002';
  end if;
  if cat not in ('inappropriate', 'harassment', 'spam', 'cheating', 'other')
  then
    raise exception 'invalid_category' using errcode = '22023';
  end if;
  if p_reason is null or char_length(btrim(p_reason)) not between 2 and 60 then
    raise exception 'invalid_reason' using errcode = '22023';
  end if;
  if p_details is not null and char_length(p_details) > 500 then
    raise exception 'details_too_long' using errcode = '22023';
  end if;

  -- Five a day is enough for a real problem and too few to be a channel.
  select count(*) into recent
  from public.global_reports r
  where r.reporter_id = me and r.created_at > now() - interval '1 day';
  if recent >= 5 then
    raise exception 'report_limit' using errcode = 'P0001';
  end if;

  -- The unique index refuses the second of two concurrent taps; answering the
  -- row that is already there makes a retry idempotent instead of an error the
  -- member cannot act on.
  begin
    insert into public.global_reports (
      reporter_id, reported_id, category, reason, details
    )
    values (
      me, p_user, cat, btrim(p_reason), nullif(btrim(p_details), '')
    )
    returning * into row_out;
    created_now := true;
  exception when unique_violation then
    select * into row_out
    from public.global_reports r
    where r.reporter_id = me and r.reported_id = p_user and r.status = 'open';
  end;

  -- A newly filed public report notifies every app admin (inbox + push);
  -- an idempotent retry of the same open report does not notify twice.
  if created_now then
    select display_name into reported_name from public.profiles where id = p_user;
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data, push_enabled
    )
    select
      p.id, null, 'report_received',
      'report_received:' || row_out.id::text || ':' || p.id::text,
      (now() at time zone 'Asia/Damascus')::date,
      jsonb_build_object(
        'report_id', row_out.id,
        'reported', reported_name,
        'reason', btrim(p_reason),
        'scope', 'global'
      ),
      true
    from public.profiles p
    where p.is_app_admin
    on conflict (dedupe_key) do nothing;
  end if;

  return jsonb_build_object(
    'id', row_out.id,
    'status', row_out.status,
    'category', row_out.category,
    'created_at', row_out.created_at
  );
end;
$fn$;

revoke all on function public.report_user_global(uuid, text, text, text)
  from public, anon;
grant execute on function public.report_user_global(uuid, text, text, text)
  to authenticated;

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

  -- The app-admin profile shows the member's active group. This is an
  -- application-administration fact only; the member's own profile does not
  -- receive it, so the Group row never appears for ordinary members.
  if public.is_app_admin(me) then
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
