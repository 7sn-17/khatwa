-- Stage D — group roles: an owner, admins, and members (PRD §6.5, §16.7).
--
-- Until now a group had exactly one privileged row: `groups.admin_id` named it
-- and `group_members.role = 'admin'` mirrored it. That is why «تعيين مشرف» was
-- really a *transfer*, and why a group could never have a second supervisor.
--
-- This migration makes the role the truth — `'owner' | 'admin' | 'member'` —
-- and puts the rules where no client can argue with them:
--
--   * exactly one owner per group, always: a partial unique index, plus a
--     trigger that hands the group to someone when it is left without one;
--   * an admin may remove a plain member; nobody removes an admin except the
--     owner, and the owner can never be removed at all (the owner leaves
--     through `leave_group`, which passes the group on first);
--   * only the owner promotes, demotes, or transfers ownership.
--
-- `groups.admin_id` stays. Several reads already treat it as "the group's
-- person" — the public group card, the join-request notification, the group
-- screen's own admin test — so it is kept equal to the owner *row* by two
-- triggers: whichever of the two a code path writes, the other follows.
--
-- Roles at a glance (PRD §6.5):
--   owner  — one per group. The only member who may promote, demote, transfer
--            ownership, or delete the group.
--   admin  — a supervisor the owner appointed: the same day-to-day powers as
--            the owner (settings, joins, reports, warnings, announcements, and
--            removing plain members), and no say over the leadership itself.
--   member — everyone else.
--
-- Clients cannot write `groups` or `group_members` at all (RLS is SELECT-only
-- for both — `*_phase_1_8_trust_surface.sql`), so every write below is a server
-- path, and the guards here are the only guards there are.

-- ===========================================================================
-- 1. The role domain
-- ===========================================================================
alter table public.group_members drop constraint if exists group_members_role_check;
alter table public.group_members
  add constraint group_members_role_check
  check (role in ('owner', 'admin', 'member'));

-- ===========================================================================
-- 2. Backfill: every group gets its owner
-- ===========================================================================
-- The group's current admin becomes its owner...
update public.group_members m
   set role = 'owner'
  from public.groups g
 where g.id = m.group_id and g.admin_id = m.user_id and m.role = 'admin';

-- ...and a group whose admin_id is missing or belongs to nobody (a legacy row,
-- a deleted account) hands itself to its oldest member — the rule `leave_group`
-- has always used for a departure.
with pick as (
  select distinct on (m.group_id) m.group_id, m.user_id
  from public.group_members m
  where not m.is_banned
    and not exists (
      select 1 from public.group_members o
      where o.group_id = m.group_id and o.role = 'owner'
    )
  order by m.group_id, m.joined_at, m.user_id
)
update public.group_members m
   set role = 'owner'
  from pick
 where m.group_id = pick.group_id and m.user_id = pick.user_id;

-- And the pointer follows the owner row, so the two start out in step.
update public.groups g
   set admin_id = o.user_id
  from public.group_members o
 where o.group_id = g.id and o.role = 'owner'
   and g.admin_id is distinct from o.user_id;

-- ===========================================================================
-- 3. Exactly one owner per group
-- ===========================================================================
create unique index if not exists group_members_one_owner_idx
  on public.group_members (group_id)
  where role = 'owner';

-- ===========================================================================
-- 4. The owner row and the owner pointer are one fact
-- ===========================================================================
-- (a) Reading up from a membership: the group's admin_id IS the owner. A row
--     that claims 'owner' while the pointer names someone else is refused
--     rather than quietly reordered, so a mistaken server path is loud instead
--     of silently changing who runs the group.
create or replace function public.sync_owner_from_member()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  owner_id uuid;
begin
  select g.admin_id into owner_id
  from public.groups g
  where g.id = new.group_id;

  if owner_id is not distinct from new.user_id then
    new.role := 'owner';
  elsif new.role = 'owner' then
    raise exception 'cannot_set_owner' using errcode = '42501';
  end if;

  return new;
end;
$fn$;

drop trigger if exists group_members_owner_sync on public.group_members;
create trigger group_members_owner_sync
  before insert or update of role on public.group_members
  for each row execute function public.sync_owner_from_member();

-- (b) Reading down from the group: whatever names the group's person, the rows
--     follow. The previous owner steps down to admin, the new one takes the
--     group (demote first — the one-owner index must never see two at once),
--     and a group whose admin_id names nobody live hands itself to its oldest
--     member, so a group can never be left without an owner.
--
--     AFTER, not BEFORE: the trigger writes the membership rows, and trigger
--     (a) reads `groups.admin_id` while it does. In a BEFORE trigger that read
--     still sees the pre-update row and the two would undo each other; after the
--     statement, the transaction can see the new pointer, so both agree.
create or replace function public.sync_owner_from_group()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  target uuid := new.admin_id;
  oldest uuid;
begin
  if new.status = 'deleted' then
    return null;   -- a group being torn down has nobody to hand anything to
  end if;

  if target is null or not exists (
    select 1 from public.group_members m
    where m.group_id = new.id and m.user_id = target and not m.is_banned
  ) then
    -- The named person is not a live member of this group: the oldest one takes
    -- it. Correcting the pointer re-enters this trigger once, already settled,
    -- and that pass does the role writes.
    select m.user_id into oldest
    from public.group_members m
    where m.group_id = new.id and not m.is_banned
    order by m.joined_at asc, m.user_id asc
    limit 1;

    if oldest is not null then
      update public.groups set admin_id = oldest where id = new.id;
    end if;
    return null;
  end if;

  -- Demote first: the one-owner index must never see two owners at once.
  update public.group_members m
     set role = 'admin'
   where m.group_id = new.id and m.role = 'owner'
     and m.user_id is distinct from target;

  update public.group_members m
     set role = 'owner'
   where m.group_id = new.id and m.user_id = target;

  return null;
end;
$fn$;

drop trigger if exists groups_owner_sync on public.groups;
create trigger groups_owner_sync
  after update of admin_id on public.groups
  for each row execute function public.sync_owner_from_group();

revoke all on function public.sync_owner_from_member() from public, anon, authenticated;
revoke all on function public.sync_owner_from_group() from public, anon, authenticated;

-- ===========================================================================
-- 5. Who is what: the two questions, each asked in one place
-- ===========================================================================
create or replace function public.is_group_admin(gid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select exists (
    select 1 from public.group_members m
    where m.group_id = gid and m.user_id = (select auth.uid())
      and m.role in ('owner', 'admin') and not m.is_banned
  );
$fn$;

create or replace function public.is_group_owner(gid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select exists (
    select 1 from public.group_members m
    where m.group_id = gid and m.user_id = (select auth.uid())
      and m.role = 'owner' and not m.is_banned
  );
$fn$;

-- A freshly created function starts executable by PUBLIC; only the client grant
-- is wanted (a `create or replace` keeps the grants of a function it replaces,
-- which is why `is_group_admin` needs none).
revoke all on function public.is_group_owner(uuid) from public, anon;
grant execute on function public.is_group_owner(uuid) to authenticated;

-- ===========================================================================
-- 6. Removing a member: the one rule, read by both paths
-- ===========================================================================
-- Kick and ban share it, so an admin cannot remove another admin (or the
-- owner) through either door, and a report-driven removal is refused by exactly
-- the same sentence.
create or replace function public.assert_member_removable(p_group uuid, p_user uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  target_role text;
begin
  select m.role into target_role
  from public.group_members m
  where m.group_id = p_group and m.user_id = p_user;

  if target_role is null then
    raise exception 'target_not_member' using errcode = 'P0001';
  end if;
  if target_role = 'owner' then
    raise exception 'cannot_remove_owner' using errcode = 'P0001';
  end if;
  if target_role = 'admin' and not public.is_group_owner(p_group) then
    raise exception 'cannot_remove_admin' using errcode = 'P0001';
  end if;
end;
$fn$;

revoke all on function public.assert_member_removable(uuid, uuid)
  from public, anon, authenticated;

-- ===========================================================================
-- 7. The leadership: promote, demote, hand over (the owner's alone)
-- ===========================================================================
-- The owner appoints an admin from the group's plain members.
create or replace function public.promote_admin(p_group uuid, p_member uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  target_role text;
begin
  if not public.is_group_owner(p_group) then
    raise exception 'not_owner' using errcode = '42501';
  end if;
  if p_member = me then
    raise exception 'cannot_promote_self' using errcode = 'P0001';
  end if;

  select m.role into target_role
  from public.group_members m
  where m.group_id = p_group and m.user_id = p_member and not m.is_banned;
  if target_role is null then
    raise exception 'target_not_member' using errcode = 'P0001';
  end if;
  if target_role <> 'member' then
    raise exception 'target_already_admin' using errcode = 'P0001';
  end if;

  update public.group_members
    set role = 'admin'
    where group_id = p_group and user_id = p_member;
end;
$fn$;

-- And takes the role back: the member returns to being a plain member.
create or replace function public.demote_admin(p_group uuid, p_admin uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  target_role text;
begin
  if not public.is_group_owner(p_group) then
    raise exception 'not_owner' using errcode = '42501';
  end if;

  select m.role into target_role
  from public.group_members m
  where m.group_id = p_group and m.user_id = p_admin and not m.is_banned;
  if target_role is null then
    raise exception 'target_not_member' using errcode = 'P0001';
  end if;
  if target_role = 'owner' then
    raise exception 'cannot_demote_owner' using errcode = 'P0001';
  end if;
  if target_role <> 'admin' then
    raise exception 'target_not_admin' using errcode = 'P0001';
  end if;

  update public.group_members
    set role = 'member'
    where group_id = p_group and user_id = p_admin;
end;
$fn$;

-- Handing the group over: moving the pointer is the whole operation — the
-- trigger settles both roles (the caller steps down to admin, the member takes
-- the group), so the one-owner index never sees two owners at once.
create or replace function public.transfer_ownership(p_group uuid, p_member uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if not public.is_group_owner(p_group) then
    raise exception 'not_owner' using errcode = '42501';
  end if;
  if p_member = me then
    raise exception 'cannot_transfer_to_self' using errcode = 'P0001';
  end if;
  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = p_member and not m.is_banned
  ) then
    raise exception 'target_not_member' using errcode = 'P0001';
  end if;

  update public.groups
    set admin_id = p_member
    where id = p_group;
end;
$fn$;

-- The old name, kept as an alias so a build that predates the owner role keeps
-- working. It means the same thing now — and requires the owner, not merely an
-- admin, which is what it always claimed to do when there was one admin.
create or replace function public.transfer_admin(p_group uuid, p_new_admin uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  perform public.transfer_ownership(p_group, p_new_admin);
end;
$fn$;

-- Destroying the group is the owner's alone too: an admin moderates members,
-- it does not get to erase what the owner built. `end_group` (closing the
-- khatmah round) stays an admin power, because it is the normal end of a round.
create or replace function public.delete_group(p_group uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if not public.is_group_owner(p_group) then
    raise exception 'not_owner' using errcode = '42501';
  end if;
  delete from public.groups where id = p_group;
end;
$fn$;
revoke all on function public.promote_admin(uuid, uuid) from public, anon;
revoke all on function public.demote_admin(uuid, uuid) from public, anon;
revoke all on function public.transfer_ownership(uuid, uuid) from public, anon;

grant execute on function public.promote_admin(uuid, uuid) to authenticated;
grant execute on function public.demote_admin(uuid, uuid) to authenticated;
grant execute on function public.transfer_ownership(uuid, uuid) to authenticated;

-- ===========================================================================
-- 8. The existing paths, now role-aware
-- ===========================================================================
-- Creating a group: the creator is its owner (the membership trigger writes the
-- owner role from the pointer), and the three-group ceiling counts owned groups
-- as well as administered ones — an owner administers the group they founded.
create or replace function public.create_group(
  p_name text,
  p_pages_per_day integer,
  p_type text default 'private'
)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  new_code text;
  created public.groups;
  admin_groups int;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if public.is_blocked(me) then
    raise exception 'account_blocked' using errcode = 'P0001';
  end if;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 60 then
    raise exception 'invalid_name' using errcode = '22023';
  end if;
  if p_pages_per_day is null or p_pages_per_day not between 1 and 604 then
    raise exception 'invalid_pages_per_day' using errcode = '22023';
  end if;
  if p_type is null or p_type not in ('private', 'public') then
    raise exception 'invalid_type' using errcode = '22023';
  end if;

  perform public.ensure_profile(me);

  select count(*) into admin_groups
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = me and m.role in ('owner', 'admin')
    and g.status = 'active' and not m.is_banned;
  if admin_groups >= 3 then
    raise exception 'too_many_admin_groups' using errcode = 'P0001';
  end if;

  loop
    new_code := public.generate_invite_code();
    exit when not exists (
      select 1 from public.groups g where g.invite_code = new_code
    );
  end loop;

  insert into public.groups (
    name, type, join_policy, invite_code, pages_per_day,
    current_group_page, admin_id, status
  )
  values (
    btrim(p_name),
    p_type,
    case when p_type = 'public' then 'open' else 'approval' end,
    new_code, p_pages_per_day, 0, me, 'active'
  )
  returning * into created;

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (created.id, me, 'owner', 0, 0);

  insert into public.streaks (user_id, group_id)
  values (me, created.id)
  on conflict do nothing;

  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page
  )
  values (
    created.id, me, (now() at time zone 'Asia/Damascus')::date,
    1, least(created.pages_per_day, 604),
    1, least(created.pages_per_day, 604)
  )
  on conflict (group_id, user_id, assignment_date) do nothing;

  return created;
end;
$fn$;

-- Kicking: the same body as before, with the shared removal rule in front of
-- the write (an admin may kick a plain member; the owner may kick an admin;
-- nobody may kick the owner).
create or replace function public.kick_member(p_group uuid, p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  grp_name text;
  my_name text;
  stamp text := to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS');
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if p_user = me then
    raise exception 'cannot_remove_self' using errcode = 'P0001';
  end if;
  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = p_user and not m.is_banned
  ) then
    raise exception 'target_not_member' using errcode = 'P0001';
  end if;
  perform public.assert_member_removable(p_group, p_user);

  select name into grp_name from public.groups where id = p_group;
  select display_name into my_name from public.profiles where id = p_user;

  -- A pending wird for today must not become a "miss" for the group (§16.7).
  delete from public.daily_assignments
    where group_id = p_group and user_id = p_user
      and assignment_date = today and status = 'pending';

  delete from public.group_members
    where group_id = p_group and user_id = p_user;
  delete from public.streaks
    where group_id = p_group and user_id = p_user;

  perform public.enqueue_notification(
    p_user, p_group, 'member_kicked',
    'member_kicked_you:' || p_group || ':' || p_user || ':' || stamp,
    jsonb_build_object('group', grp_name, 'target', true), today
  );

  insert into public.notifications_log (user_id, group_id, type, dedupe_key, day, data)
  select
    m.user_id, p_group, 'member_kicked',
    'member_kicked:' || p_group || ':' || p_user || ':' || stamp || ':' || m.user_id,
    today,
    jsonb_build_object('name', my_name, 'group', grp_name, 'target', false)
  from public.group_members m
  where m.group_id = p_group and m.user_id <> p_user and not m.is_banned
  on conflict (dedupe_key) do nothing;
end;
$fn$;

-- Banning: the same rule, and it is asked *after* the idempotent return, so a
-- retry of an already-banned member stays a no-op.
create or replace function public.ban_member(
  p_group uuid,
  p_user uuid,
  p_reason text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  grp_name text;
  my_name text;
  already_banned boolean;
  stamp text := to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS');
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if p_user = me then
    raise exception 'cannot_remove_self' using errcode = 'P0001';
  end if;

  select m.is_banned into already_banned
  from public.group_members m
  where m.group_id = p_group and m.user_id = p_user;
  if already_banned is null then
    raise exception 'target_not_member' using errcode = 'P0001';
  end if;
  if already_banned then
    return;  -- idempotent
  end if;
  if p_reason is not null and char_length(p_reason) > 200 then
    raise exception 'reason_too_long' using errcode = '22023';
  end if;
  perform public.assert_member_removable(p_group, p_user);

  select name into grp_name from public.groups where id = p_group;
  select display_name into my_name from public.profiles where id = p_user;

  update public.group_members
    set is_banned = true
    where group_id = p_group and user_id = p_user;

  -- No day off either: drop today's pending wird, cancel an open bid.
  delete from public.daily_assignments
    where group_id = p_group and user_id = p_user
      and assignment_date = today and status = 'pending';
  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where group_id = p_group and user_id = p_user and status = 'active';

  perform public.enqueue_notification(
    p_user, p_group, 'member_banned',
    'member_banned_you:' || p_group || ':' || p_user || ':' || stamp,
    jsonb_build_object('group', grp_name, 'reason', p_reason, 'target', true),
    today
  );

  insert into public.notifications_log (user_id, group_id, type, dedupe_key, day, data)
  select
    m.user_id, p_group, 'member_banned',
    'member_banned:' || p_group || ':' || p_user || ':' || stamp || ':' || m.user_id,
    today,
    jsonb_build_object('name', my_name, 'group', grp_name, 'target', false)
  from public.group_members m
  where m.group_id = p_group and m.user_id <> p_user and not m.is_banned
  on conflict (dedupe_key) do nothing;
end;
$fn$;

-- Warning: "the owner or an admin is never warned" now means either role.
create or replace function public.warn_member(
  p_group uuid,
  p_member uuid,
  p_body text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  grp_name text;
  body text;
  warning_id uuid;
begin
  -- The group's owner or an admin of exactly this group. Anyone else — another
  -- group's admin, a plain member, an app admin who does not administer it —
  -- is refused here, before any read of the target.
  if not public.is_group_admin(p_group) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_member = me then
    raise exception 'cannot_warn_self' using errcode = 'P0001';
  end if;

  -- The target must be a current member of this group.
  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = p_member and not m.is_banned
  ) then
    raise exception 'warning_target_missing' using errcode = 'P0001';
  end if;

  -- The group's owner and its admins are never warned.
  if exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = p_member
      and m.role in ('owner', 'admin')
  ) then
    raise exception 'cannot_warn_owner' using errcode = 'P0001';
  end if;

  -- The warning is required, and it is cleaned exactly like every other note in
  -- the app: control characters and runs of whitespace collapse, then trim.
  body := nullif(btrim(regexp_replace(
    regexp_replace(coalesce(p_body, ''), '[[:cntrl:]]+', ' ', 'g'),
    '[[:space:]]+', ' ', 'g'
  )), '');
  if body is null then
    raise exception 'body_required' using errcode = '22023';
  end if;
  if char_length(body) > 300 then
    raise exception 'body_too_long' using errcode = '22023';
  end if;

  select g.name into grp_name from public.groups g where g.id = p_group;

  insert into public.warnings (group_id, member_id, warned_by, body)
  values (p_group, p_member, me, body)
  returning id into warning_id;

  -- Exactly one recipient, deduped on the warning, so a retry cannot double it.
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  values (
    p_member,
    p_group,
    'member_warning',
    'warning:' || warning_id || ':' || p_member,
    (now() at time zone 'Asia/Damascus')::date,
    jsonb_build_object('group', coalesce(grp_name, ''), 'message', body)
  )
  on conflict (dedupe_key) do nothing;

  return warning_id;
end;
$fn$;

-- ===========================================================================
-- 9. The reads that order or resolve a role
-- ===========================================================================
-- Both rosters already return `role`; they now lead with the owner.
create or replace function public.group_members_list(p_group uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  role text,
  is_banned boolean,
  joined_at timestamp with time zone,
  personal_streak integer,
  is_me boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare admin boolean;
begin
  if not public.is_group_member(p_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  admin := public.is_group_admin(p_group);
  return query
  select m.user_id, p.display_name, p.avatar_url, m.role, m.is_banned,
         m.joined_at, m.personal_streak, m.user_id = auth.uid()
  from public.group_members m join public.profiles p on p.id = m.user_id
  where m.group_id = p_group and (admin or not m.is_banned)
  order by
    (case m.role when 'owner' then 0 when 'admin' then 1 else 2 end),
    m.is_banned, m.joined_at asc;
end;
$fn$;

drop function if exists public.group_day_view(uuid);

create or replace function public.group_day_view(p_group uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  role text,
  personal_streak integer,
  group_streak integer,
  has_assignment boolean,
  status text,
  start_page integer,
  end_page integer,
  group_froze_on date,
  finished_at text,
  nudges_today integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select
    m.user_id,
    p.display_name,
    p.avatar_url,
    m.role,
    m.personal_streak,
    g.group_streak,
    a.id is not null as has_assignment,
    a.status,
    a.start_page,
    a.end_page,
    (
      select max(r.day) from public.group_day_results r
      where r.group_id = p_group and r.froze
    ) as group_froze_on,
    to_char(a.completed_at at time zone 'Asia/Damascus', 'HH24:MI')
      as finished_at,
    (
      select count(*) from public.notifications_log n
      where n.type = 'nudge'
        and n.group_id = p_group
        and n.user_id = m.user_id
        and n.day = (now() at time zone 'Asia/Damascus')::date
        and n.data ->> 'from_user' = auth.uid()::text
    )::int as nudges_today
  from public.group_members m
  join public.profiles p on p.id = m.user_id
  join public.groups g on g.id = m.group_id
  left join public.daily_assignments a
    on a.group_id = m.group_id and a.user_id = m.user_id
   and a.assignment_date = (now() at time zone 'Asia/Damascus')::date
  where m.group_id = p_group
    and not m.is_banned
    and public.is_group_member(p_group)
  order by
    (case m.role when 'owner' then 0 when 'admin' then 1 else 2 end),
    m.joined_at;
$fn$;

revoke all on function public.group_day_view(uuid) from public, anon;
grant execute on function public.group_day_view(uuid) to authenticated;

comment on function public.group_day_view(uuid) is $c$
What a member's tab shows for one group today (PRD §8.3), plus nudges_today:
how many times the CALLER nudged that member today (Damascus day). SECURITY
DEFINER, because the nudge rows belong to the recipient and a member cannot
read them under RLS; the WHERE clause then requires
public.is_group_member(p_group), so a non-member reads ZERO rows rather than
another group's roster. The roster leads with the owner, then the admins, then
the members — the roles `promote_admin`/`demote_admin`/`transfer_ownership`
write. search_path is pinned to '' so the definer context cannot be hijacked.
$c$;

-- The log says who took the leadership, and now says it about the member whose
-- role changed (the data carries the subject, which is how the app resolves the
-- name), for a promotion to admin and for taking the group.
create or replace function public.log_member_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare me uuid := auth.uid();
begin
  if tg_op = 'INSERT' then
    perform public.log_group_event(new.group_id, 'member_joined',
      jsonb_build_object('user_id', new.user_id, 'role', new.role), new.user_id);
  elsif tg_op = 'DELETE' then
    if not exists (select 1 from public.groups g where g.id = old.group_id) then
      return null;
    end if;
    perform public.log_group_event(old.group_id,
      case when me is null or me = old.user_id then 'member_left' else 'member_kicked' end,
      jsonb_build_object('user_id', old.user_id, 'role', old.role));
  elsif old.is_banned is distinct from new.is_banned then
    perform public.log_group_event(new.group_id,
      case when new.is_banned then 'member_banned' else 'member_unbanned' end,
      jsonb_build_object('user_id', new.user_id));
  end if;
  if tg_op = 'UPDATE' and old.role is distinct from new.role
     and new.role in ('owner', 'admin') then
    perform public.log_group_event(new.group_id, 'admin_transfer',
      jsonb_build_object('user_id', new.user_id, 'role', new.role, 'from', old.role),
      new.user_id);
  end if;
  return null;
end;
$fn$;
