-- The sanction ladder (owner's decisions, 2026-12-15).
--
-- Four things the decisions ask for, and one thing they forbid:
--
--   1. **Fixed preset windows, computed by the server.** A sanction that holds
--      a member back names a preset (`mute` 24h/7d, `group_ban` 7d/30d,
--      `app_ban` and `suspend` 7d/30d — see below), and the server turns it
--      into an `ends_at` itself. A client-supplied `p_ends_at` is refused
--      outright, so no caller can widen or narrow a window by hand.
--      A call that names **no** preset keeps the old indefinite behaviour on
--      purpose: the parameter has a default, so a shipped client is never
--      broken by the signature, and an indefinite row is still liftable.
--   2. **No automatic escalation.** Nothing here looks at history; every
--      decision is the admin's own, taken one at a time.
--   3. **A suspension stops every member-facing write, server-side.** `suspend`
--      gains teeth: one shared BEFORE-trigger refuses the member's own inserts
--      on the tables the actions land in (finishing, bidding, encourging,
--      reports, suggestions, redeeming, creating/joining a group), and a
--      profiles UPDATE guard refuses a profile edit. Reading — the wird, the
--      mushaf, group and ranking views — touches none of them and stays open.
--      The refusal is one stable code, `account_suspended`, so the app can say
--      something kind instead of a dead button.
--   4. **A countdown the member can trust.** Every read that shows a sanction
--      carries the server's own clock (`server_now`), so the remaining time is
--      computed from server time and never from a device clock that may be
--      wrong.
--
-- And the thing it forbids: an expired sanction is never erased. `active` and
-- the server's own `expired` verdict stay exactly as they are; there is no job,
-- no cron and no cleanup that touches the record.

-- ===========================================================================
-- 1. The presets
-- ===========================================================================

-- One table, in one place, so the client's chips and the server's arithmetic
-- can never disagree: a pair that is not on it has no window.
create or replace function public.sanction_preset_interval(
  p_type text,
  p_preset text
)
returns interval
language sql
immutable
set search_path = ''
as $fn$
  select case
    when p_preset is null then null
    when p_type = 'mute' and p_preset = '24h' then interval '24 hours'
    when p_type = 'mute' and p_preset = '7d' then interval '7 days'
    when p_type = 'group_ban' and p_preset = '7d' then interval '7 days'
    when p_type = 'group_ban' and p_preset = '30d' then interval '30 days'
    when p_type = 'app_ban' and p_preset = '7d' then interval '7 days'
    when p_type = 'app_ban' and p_preset = '30d' then interval '30 days'
    when p_type = 'suspend' and p_preset = '7d' then interval '7 days'
    when p_type = 'suspend' and p_preset = '30d' then interval '30 days'
    else null
  end;
$fn$;

revoke all on function public.sanction_preset_interval(text, text)
  from public, anon, authenticated;

-- The four kinds whose length the admin names. The others (`warning`, the
-- resets) are immediate facts, not windows.
create or replace function public.sanction_needs_preset(p_type text)
returns boolean
language sql
immutable
set search_path = ''
as $fn$
  select p_type in ('mute', 'group_ban', 'app_ban', 'suspend');
$fn$;

revoke all on function public.sanction_needs_preset(text)
  from public, anon, authenticated;

-- ===========================================================================
-- 2. Is the caller held back, and the guard that says so
-- ===========================================================================

-- App-scoped by construction (`suspend` may only be recorded app-wide), and
-- live only while the window is open: an expired suspension is history, not a
-- restriction.
create or replace function public.is_suspended(p_user uuid default auth.uid())
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select p_user is not null and exists (
    select 1
    from public.penalties p
    where p.target_id = p_user
      and p.type = 'suspend'
      and p.active
      and (p.ends_at is null or p.ends_at > now())
  );
$fn$;

revoke all on function public.is_suspended(uuid)
  from public, anon, authenticated;

-- The one refusal the acting paths raise. A stable name, so the app maps it to
-- one kind Arabic sentence.
create or replace function public.assert_not_suspended(p_user uuid default auth.uid())
returns void
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if public.is_suspended(p_user) then
    raise exception 'account_suspended' using errcode = 'P0001';
  end if;
end;
$fn$;

revoke all on function public.assert_not_suspended(uuid)
  from public, anon, authenticated;

-- ===========================================================================
-- 3. The one trigger that stops a suspended member acting
-- ===========================================================================

-- A trigger rather than a line in each RPC on purpose: it is the pattern this
-- schema already uses for its other write guards (`bids_feature_guard`,
-- `freezes_feature_guard`, `notifications_feature_guard`), and it holds for a
-- direct table write exactly as it does inside a SECURITY DEFINER function —
-- so there is no path around it. It reads `auth.uid()`, the *caller*: a system
-- insert (a job, `auth.uid()` null) and an admin acting on a member are both
-- allowed; only the suspended member's own write is refused.
create or replace function public.refuse_suspended()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if public.is_suspended(auth.uid()) then
    raise exception 'account_suspended' using errcode = 'P0001';
  end if;
  return coalesce(new, old);
end;
$fn$;

revoke all on function public.refuse_suspended()
  from public, anon, authenticated;

-- Finishing the wird. (`completions` carries the day's reading; only an insert
-- is refused, so nothing an admin or a job does is caught.)
drop trigger if exists completions_refuse_suspended on public.completions;
create trigger completions_refuse_suspended
  before insert on public.completions
  for each row execute function public.refuse_suspended();

-- Bidding, mazayada sessions, and an undo — all of them are the `bids` row.
drop trigger if exists bids_refuse_suspended on public.bids;
create trigger bids_refuse_suspended
  before insert or update on public.bids
  for each row execute function public.refuse_suspended();

-- Reporting a member.
drop trigger if exists reports_refuse_suspended on public.reports;
create trigger reports_refuse_suspended
  before insert on public.reports
  for each row execute function public.refuse_suspended();

-- The suggestions board and its like.
drop trigger if exists suggestions_refuse_suspended on public.suggestions;
create trigger suggestions_refuse_suspended
  before insert on public.suggestions
  for each row execute function public.refuse_suspended();

drop trigger if exists suggestion_likes_refuse_suspended
  on public.suggestion_likes;
create trigger suggestion_likes_refuse_suspended
  before insert on public.suggestion_likes
  for each row execute function public.refuse_suspended();

-- Redeeming an invitation.
drop trigger if exists referrals_refuse_suspended on public.referrals;
create trigger referrals_refuse_suspended
  before insert on public.referrals
  for each row execute function public.refuse_suspended();

-- Creating a group, and joining one — by code, by the public list, or by
-- requesting to join.
drop trigger if exists groups_refuse_suspended on public.groups;
create trigger groups_refuse_suspended
  before insert on public.groups
  for each row execute function public.refuse_suspended();

drop trigger if exists group_members_refuse_suspended on public.group_members;
create trigger group_members_refuse_suspended
  before insert on public.group_members
  for each row execute function public.refuse_suspended();

drop trigger if exists join_requests_refuse_suspended on public.join_requests;
create trigger join_requests_refuse_suspended
  before insert on public.join_requests
  for each row execute function public.refuse_suspended();

-- Profile edits: the app writes `display_name` / `avatar_url` straight to the
-- table (column grant + `profiles_update_self`), so the RPC guard would miss
-- them. Only an UPDATE is refused — a profile is created once, and the safety
-- net that fills a missing one is an insert.
drop trigger if exists profiles_refuse_suspended on public.profiles;
create trigger profiles_refuse_suspended
  before update on public.profiles
  for each row execute function public.refuse_suspended();

-- Encouragement has no table of its own — a nudge is a `notifications_log`
-- row — so the existing feature guard grows the same rule. Only the nudge
-- branch: a suspended member still *receives* every notice.
create or replace function public.assert_encourage_on()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if new.type = 'nudge' and public.is_suspended(auth.uid()) then
    raise exception 'account_suspended' using errcode = 'P0001';
  end if;
  if new.type = 'nudge'
     and new.group_id is not null
     and not public.group_feature_is_on(new.group_id, 'encourage') then
    raise exception 'encourage_off' using errcode = 'P0001';
  end if;
  return new;
end;
$fn$;

revoke all on function public.assert_encourage_on()
  from public, anon, authenticated;

-- ===========================================================================
-- 4. A preset, not an arbitrary window
-- ===========================================================================
--
-- The four-argument shape is unchanged; a ninth parameter is appended with a
-- default, so an old call still resolves and still behaves as it did.
drop function if exists public.admin_penalty_apply(
  text, uuid, uuid, text, text, jsonb, timestamptz, uuid
);

create or replace function public.admin_penalty_apply(
  p_scope text,
  p_group uuid,
  p_user uuid,
  p_type text,
  p_reason text,
  p_params jsonb default '{}'::jsonb,
  p_ends_at timestamptz default null,
  p_report_id uuid default null,
  p_preset text default null
)
returns public.penalties
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  row public.penalties;
  trimmed text := btrim(coalesce(p_reason, ''));
  span interval;
  ends timestamptz;
begin
  if trimmed is null or char_length(trimmed) < 5 then
    raise exception 'reason_required' using errcode = '22023';
  end if;
  if p_type is null or p_type not in (
    'warning', 'mute', 'points_deduction', 'pages_reset', 'streak_reset',
    'group_ban', 'app_ban', 'suspend'
  ) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_scope not in ('group', 'app') then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  -- App-wide kinds need the app scope; the group's own ban needs a group.
  if p_type in ('app_ban', 'suspend') and p_scope <> 'app' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_type in ('group_ban') and p_scope <> 'group' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  -- The window belongs to the server. A caller that hands one in is refused by
  -- name rather than quietly ignored, so the refusal is visible and testable.
  if p_ends_at is not null then
    raise exception 'preset_required' using errcode = '22023';
  end if;

  -- A named preset becomes an interval; a pair that is not on the table is a
  -- refusal, not a silent indefinite sanction.
  if p_preset is not null then
    span := public.sanction_preset_interval(p_type, p_preset);
    if span is null then
      raise exception 'invalid_preset' using errcode = '22023';
    end if;
    ends := now() + span;
  end if;

  -- The one matrix: app admin any; group admin their own members only.
  perform public.assert_may_reset(p_group, p_user, p_scope);

  insert into public.penalties (
    scope, group_id, target_id, issued_by, type, params, reason,
    starts_at, ends_at, active, report_id
  )
  values (
    p_scope,
    case when p_scope = 'group' then p_group else null end,
    p_user, me, p_type, coalesce(p_params, '{}'::jsonb), trimmed,
    now(), ends, true, p_report_id
  )
  returning * into row;

  if p_type in ('points_deduction', 'pages_reset') then
    perform public.admin_reset_user_points(
      case when p_scope = 'group' then p_group else null end,
      p_user,
      p_scope,
      trimmed
    );
  elsif p_type = 'streak_reset' then
    update public.group_members m
    set personal_streak = 0
    where m.user_id = p_user
      and (p_scope = 'app' or m.group_id = p_group);
  elsif p_type = 'group_ban' then
    perform public.ban_member(p_group, p_user, trimmed);
  elsif p_type = 'app_ban' then
    perform public.admin_ban_user(p_user, trimmed);
  end if;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'penalty_applied', p_user, jsonb_build_object(
    'penalty_id', row.id,
    'group_id', row.group_id,
    'scope', p_scope,
    'type', p_type,
    'report_id', p_report_id,
    'ends_at', ends,
    'preset', p_preset
  ));

  -- The member is told, in one sentence, and the notice is never silenceable:
  -- it is not theirs to switch off.
  perform public.enqueue_notification(
    p_user,
    case when p_scope = 'group' then p_group else null end,
    'penalty',
    'penalty:' || row.id::text,
    jsonb_build_object(
      'penalty_id', row.id,
      'type', p_type,
      'reason', trimmed,
      'ends_at', ends
    ),
    (now() at time zone 'Asia/Damascus')::date
  );

  return row;
end;
$fn$;

revoke all on function public.admin_penalty_apply(
  text, uuid, uuid, text, text, jsonb, timestamptz, uuid, text
) from public, anon;
grant execute on function public.admin_penalty_apply(
  text, uuid, uuid, text, text, jsonb, timestamptz, uuid, text
) to authenticated;

-- ===========================================================================
-- 5. The caller's own state, for the app's kind sentence
-- ===========================================================================

-- One tiny read, for the blocked-action notice only. Everything it needs is
-- already there — the app never polls it.
create or replace function public.my_sanction_state()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $fn$
  select jsonb_build_object(
    'suspended', exists (
      select 1 from public.penalties p
      where p.target_id = auth.uid()
        and p.type = 'suspend'
        and p.active
        and (p.ends_at is null or p.ends_at > now())
    ),
    'ends_at', (
      select min(p.ends_at) from public.penalties p
      where p.target_id = auth.uid()
        and p.type = 'suspend'
        and p.active
        and p.ends_at is not null
        and p.ends_at > now()
    ),
    'reason', (
      select p.reason from public.penalties p
      where p.target_id = auth.uid()
        and p.type = 'suspend'
        and p.active
        and (p.ends_at is null or p.ends_at > now())
      order by p.created_at desc
      limit 1
    ),
    'server_now', now()
  );
$fn$;

revoke all on function public.my_sanction_state() from public, anon;
grant execute on function public.my_sanction_state() to authenticated;

-- ===========================================================================
-- 6. The two reads that show a sanction carry the server's clock
-- ===========================================================================
--
-- So the countdown is `ends_at - server_now`, never `ends_at - device now`.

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
    'shared_groups', shared,
    -- The clock every countdown on the sheet is measured against.
    'server_now', now()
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
named group the target belongs to. `server_now` is the server's own clock, so a
remaining-time countdown never trusts the device.
  $c$;

-- The penalties table gains the same clock. A `returns table` shape cannot be
-- replaced in place, so the function is recreated with one more column; the
-- app ignores a column it does not need.
drop function if exists public.admin_penalty_list(uuid, uuid, boolean);

create or replace function public.admin_penalty_list(
  p_group uuid default null,
  p_user uuid default null,
  p_active boolean default null
)
returns table (
  id uuid,
  scope text,
  group_id uuid,
  group_name text,
  target_id uuid,
  target_name text,
  target_avatar text,
  issued_by uuid,
  type text,
  params jsonb,
  reason text,
  starts_at timestamptz,
  ends_at timestamptz,
  active boolean,
  report_id uuid,
  lifted_at timestamptz,
  lift_reason text,
  created_at timestamptz,
  server_now timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if not public.is_app_admin(me) then
    if p_group is null or not public.is_group_admin(p_group) then
      raise exception 'forbidden' using errcode = '42501';
    end if;
  end if;

  return query
  select p.id,
         p.scope,
         p.group_id,
         g.name,
         p.target_id,
         tp.display_name,
         tp.avatar_url,
         p.issued_by,
         p.type,
         p.params,
         p.reason,
         p.starts_at,
         p.ends_at,
         p.active,
         p.report_id,
         p.lifted_at,
         p.lift_reason,
         p.created_at,
         now()
  from public.penalties p
  left join public.groups g on g.id = p.group_id
  left join public.profiles tp on tp.id = p.target_id
  where (p_group is null or p.group_id = p_group)
    -- An app admin's table-wide read still defaults to the group they named;
    -- with no group they see every group's, which is their reach by design.
    and (p_user is null or p.target_id = p_user)
    and (p_active is null or p.active = p_active)
  order by p.created_at desc
  limit 200;
end;
$fn$;

revoke all on function public.admin_penalty_list(uuid, uuid, boolean)
  from public, anon;
grant execute on function public.admin_penalty_list(uuid, uuid, boolean)
  to authenticated;
