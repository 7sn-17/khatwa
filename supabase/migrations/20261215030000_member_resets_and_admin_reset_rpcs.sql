-- ---------------------------------------------------------------------------
-- «تصفير النقاط والصفحات» — the reset half of reports & penalties.
--
-- A reset must SURVIVE A RECOMPUTE. `recompute_day_points` rebuilds a day's
-- rows from the completions that still exist, and `credit_referral_points`
-- rebuilds the invitation row from the `referrals` row, so simply deleting
-- ledger rows is undone on the next run. The reset is therefore two things:
--
--   1. a persisted marker (`public.member_resets`), and
--   2. a guard that makes the ledger REFUSE to hold a row dated at or before
--      that marker.
--
-- The guard is a BEFORE INSERT trigger, so it holds for every writer — the
-- recompute paths we know about and any that is added later. That is why the
-- long bodies of `recompute_day_points` / `credit_referral_points` are not
-- touched: the table itself is the rule.
--
-- Who may reset (owner, 2026-12-15):
--   * an app admin  — any member, any group, or globally;
--   * a group admin — a plain member of their own group only: never global,
--                     never another group, never another admin, never the owner;
--   * a regular member — never.
--
-- Points and pages are separate actions with separate markers:
--   * `admin_reset_user_points` zeroes the member's points for the scope;
--   * `admin_reset_user_pages`  moves their reading position back to their
--     group's current page (so the backlog they had built up is gone and their
--     next wird starts from the group's own page). The pages marker is the
--     record of that reset; the pointer is the effect. Neither rewrites the
--     member's past days, so history stays honest.
-- ---------------------------------------------------------------------------

-- 1. The marker table --------------------------------------------------------

create table if not exists public.member_resets (
  user_id   uuid not null references public.profiles(id) on delete cascade,
  group_id  uuid references public.groups(id) on delete cascade,
  kind      text not null check (kind in ('points', 'pages')),
  reset_at  timestamptz not null default now(),
  reset_day date not null,
  reset_by  uuid references public.profiles(id) on delete set null,
  reason    text not null
);

-- One marker per member per kind per scope. `group_id is null` is the global
-- scope; NULLs are distinct in a plain unique constraint, so the two partial
-- indexes below are the rule.
create unique index if not exists member_resets_global_uidx
  on public.member_resets (user_id, kind) where group_id is null;
create unique index if not exists member_resets_group_uidx
  on public.member_resets (user_id, kind, group_id) where group_id is not null;
create index if not exists member_resets_lookup_idx
  on public.member_resets (user_id, kind);

-- Server-only: no client role ever reads or writes this table directly.
alter table public.member_resets enable row level security;
revoke all on public.member_resets from public, anon, authenticated;

-- 2. The cutoff the ledger asks about ----------------------------------------

-- The instant before which the member's points no longer exist: the greatest
-- of their global marker and the one for this group. A group-scoped reset must
-- NOT erase a global row (an invitation bonus has no group), and `p_group is
-- null` asks the global question only — `r.group_id = null` is never true.
create or replace function public.points_reset_at(p_group uuid, p_user uuid)
returns timestamptz
language sql
stable
security definer
set search_path to ''
as $fn$
  select coalesce(max(r.reset_at), '-infinity'::timestamptz)
  from public.member_resets r
  where r.user_id = p_user
    and r.kind = 'points'
    and (r.group_id is null or r.group_id = p_group);
$fn$;

revoke all on function public.points_reset_at(uuid, uuid)
  from public, anon, authenticated;

-- The event time of a ledger row: a finished wird carries its own completion
-- instant; anything else (an invitation bonus) happened on its day. Interpreting
-- a bare date as Damascus midnight is what keeps this midnight-safe — the
-- server's own time zone decides the day, never a device.
create or replace function public.ledger_event_at(
  p_day date,
  p_finished_at timestamptz
)
returns timestamptz
language sql
immutable
set search_path to ''
as $fn$
  select coalesce(p_finished_at, p_day::timestamp at time zone 'Asia/Damascus');
$fn$;

revoke all on function public.ledger_event_at(date, timestamptz)
  from public, anon, authenticated;

-- 3. The guard ---------------------------------------------------------------

create or replace function public.points_ledger_reset_guard()
returns trigger
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  cutoff timestamptz;
begin
  cutoff := public.points_reset_at(new.group_id, new.user_id);
  if cutoff <> '-infinity'::timestamptz
     and public.ledger_event_at(new.day, new.finished_at) <= cutoff then
    -- Before the reset: this row must not exist, whichever writer asked for it.
    return null;
  end if;
  return new;
end;
$fn$;

drop trigger if exists points_ledger_reset_guard on public.points_ledger;
create trigger points_ledger_reset_guard
  before insert on public.points_ledger
  for each row execute function public.points_ledger_reset_guard();

drop trigger if exists leaderboard_days_reset_guard on public.leaderboard_days;
create trigger leaderboard_days_reset_guard
  before insert on public.leaderboard_days
  for each row execute function public.points_ledger_reset_guard();

-- 4. The permission gate -----------------------------------------------------

create or replace function public.assert_may_reset(
  p_group uuid,
  p_user uuid,
  p_scope text
)
returns void
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if public.is_app_admin(me) then
    return;
  end if;

  -- A group admin's reach ends inside their own group.
  if p_scope <> 'group' or p_group is null or not public.is_group_admin(p_group) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = p_user
  ) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  -- Never another admin and never the owner, unless the caller IS the owner.
  if exists (
    select 1 from public.group_members t
    where t.group_id = p_group and t.user_id = p_user
      and t.role in ('owner', 'admin')
  ) and not exists (
    select 1 from public.group_members c
    where c.group_id = p_group and c.user_id = me and c.role = 'owner'
  ) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
end;
$fn$;

revoke all on function public.assert_may_reset(uuid, uuid, text)
  from public, anon, authenticated;

-- 5. Points: clear the rows and rebuild what derived from them ---------------

create or replace function public.reset_member_points_for(
  p_user uuid,
  p_group uuid,
  p_scope text,
  p_cutoff timestamptz
)
returns void
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  days date[];
begin
  -- The days that actually lost a row are the days whose global rollup must be
  -- rebuilt, so capture them from the delete itself.
  with gone as (
    delete from public.points_ledger l
     where l.user_id = p_user
       and (p_scope = 'global' or l.group_id = p_group)
       and public.ledger_event_at(l.day, l.finished_at) <= p_cutoff
    returning l.day
  )
  select coalesce(array_agg(distinct day), '{}'::date[]) into days from gone;

  delete from public.leaderboard_days b
   where b.user_id = p_user
     and (p_scope = 'global' or b.group_id = p_group)
     and public.ledger_event_at(b.day, b.finished_at) <= p_cutoff;

  -- A group-scoped reset only removes that group's rows, so the day's global
  -- row keeps whatever the member earned elsewhere in the same day.
  insert into public.global_points_days (user_id, day, points, pages)
  select p_user, x.day,
         coalesce(sum(l.total_points), 0)::bigint,
         coalesce(sum(l.pages_read), 0)::bigint
  from unnest(days) as x(day)
  left join public.points_ledger l
    on l.user_id = p_user and l.day = x.day
  group by x.day
  on conflict (user_id, day) do update
    set points = excluded.points, pages = excluded.pages
    where (public.global_points_days.points, public.global_points_days.pages)
      is distinct from (excluded.points, excluded.pages);

  delete from public.global_points_days g
   where g.user_id = p_user
     and g.day = any(days)
     and not exists (
       select 1 from public.points_ledger l
       where l.user_id = p_user and l.day = g.day
     );

  perform public.refresh_global_total_for(p_user);

  update public.profiles p
     set total_points_lifetime = coalesce(
       (select t.points from public.global_totals t where t.user_id = p_user),
       0
     )
   where p.id = p_user;
end;
$fn$;

revoke all on function public.reset_member_points_for(uuid, uuid, text, timestamptz)
  from public, anon, authenticated;

-- 6. The two RPCs ------------------------------------------------------------

create or replace function public.admin_reset_user_points(
  p_group uuid,
  p_user uuid,
  p_scope text,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  me uuid := auth.uid();
  scope text := lower(btrim(coalesce(p_scope, 'group')));
  reason text := nullif(btrim(coalesce(p_reason, '')), '');
  marker_group uuid;
  cutoff timestamptz;
  points_before bigint;
  points_after bigint;
begin
  if p_user is null then
    raise exception 'target_required' using errcode = '22023';
  end if;
  if scope not in ('group', 'global') then
    raise exception 'invalid_scope' using errcode = '22023';
  end if;
  if reason is null or length(reason) < 5 then
    raise exception 'reason_required' using errcode = '22023';
  end if;
  if scope = 'group' and p_group is null then
    raise exception 'group_required' using errcode = '22023';
  end if;

  perform public.assert_may_reset(p_group, p_user, scope);

  marker_group := case when scope = 'global' then null else p_group end;

  select coalesce(sum(l.total_points), 0) into points_before
  from public.points_ledger l
  where l.user_id = p_user
    and (scope = 'global' or l.group_id = p_group);

  -- The marker is written first and shares its instant with the delete, so
  -- "before the reset" means exactly the same thing to both.
  cutoff := now();

  delete from public.member_resets r
   where r.user_id = p_user and r.kind = 'points'
     and r.group_id is not distinct from marker_group;
  insert into public.member_resets
    (user_id, group_id, kind, reset_at, reset_day, reset_by, reason)
  values
    (p_user, marker_group, 'points', cutoff,
     (cutoff at time zone 'Asia/Damascus')::date, me, reason);

  perform public.reset_member_points_for(p_user, p_group, scope, cutoff);

  select coalesce(sum(l.total_points), 0) into points_after
  from public.points_ledger l
  where l.user_id = p_user
    and (scope = 'global' or l.group_id = p_group);

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'user_points_reset', p_user, jsonb_build_object(
    'scope', scope,
    'group_id', marker_group,
    'reason', reason,
    'points_before', points_before,
    'points_after', points_after
  ));
end;
$fn$;

create or replace function public.admin_reset_user_pages(
  p_group uuid,
  p_user uuid,
  p_scope text,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  me uuid := auth.uid();
  scope text := lower(btrim(coalesce(p_scope, 'group')));
  reason text := nullif(btrim(coalesce(p_reason, '')), '');
  marker_group uuid;
  groups_reset integer;
  pointers jsonb;
begin
  if p_user is null then
    raise exception 'target_required' using errcode = '22023';
  end if;
  if scope not in ('group', 'global') then
    raise exception 'invalid_scope' using errcode = '22023';
  end if;
  if reason is null or length(reason) < 5 then
    raise exception 'reason_required' using errcode = '22023';
  end if;
  if scope = 'group' and p_group is null then
    raise exception 'group_required' using errcode = '22023';
  end if;

  perform public.assert_may_reset(p_group, p_user, scope);

  marker_group := case when scope = 'global' then null else p_group end;

  -- What the pointers were, for the audit trail: a reset is a decision, and a
  -- decision that changed nothing should be visible as such.
  select coalesce(jsonb_agg(jsonb_build_object(
           'group_id', m.group_id, 'from', m.personal_page_pointer,
           'to', g.current_group_page)), '[]'::jsonb)
    into pointers
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = p_user
    and (scope = 'global' or m.group_id = p_group);

  delete from public.member_resets r
   where r.user_id = p_user and r.kind = 'pages'
     and r.group_id is not distinct from marker_group;
  insert into public.member_resets
    (user_id, group_id, kind, reset_at, reset_day, reset_by, reason)
  values
    (p_user, marker_group, 'pages', now(),
     (now() at time zone 'Asia/Damascus')::date, me, reason);

  -- The documented rule: a member's wird ends where that day's portion ends,
  -- `least(greatest(pointer, group_page) + pages_per_day, 604)`. Pointing them
  -- at the group's current page is what makes the next wird start there, with
  -- no backlog owed and no pages skipped ahead.
  with moved as (
    update public.group_members m
       set personal_page_pointer = g.current_group_page
      from public.groups g
     where g.id = m.group_id
       and m.user_id = p_user
       and (scope = 'global' or m.group_id = p_group)
    returning 1
  )
  select count(*) into groups_reset from moved;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'user_pages_reset', p_user, jsonb_build_object(
    'scope', scope,
    'group_id', marker_group,
    'reason', reason,
    'groups_reset', groups_reset,
    'pointers', pointers
  ));
end;
$fn$;

-- 7. Who may call them -------------------------------------------------------

revoke all on function public.admin_reset_user_points(uuid, uuid, text, text)
  from public, anon;
grant execute on function public.admin_reset_user_points(uuid, uuid, text, text)
  to authenticated;

revoke all on function public.admin_reset_user_pages(uuid, uuid, text, text)
  from public, anon;
grant execute on function public.admin_reset_user_pages(uuid, uuid, text, text)
  to authenticated;
