-- Phase 5b — join by moderator approval.
--
-- The owner's rule: a public group is joined straight from the list, and a
-- private group is joined with its invite code *and the moderator's approval*.
-- The moderator switches between the modes the same way they already switch
-- between private and public.
--
-- A group therefore has one setting, `join_policy`:
--
--   open      — public: it shows in the list and anyone joins immediately
--   approval  — private: the code opens a request, the moderator decides
--   code      — private: the code joins immediately (the previous behaviour,
--               kept so an admin who wants it is not forced into approval)
--
-- `type` (private/public) stays as the PRD's field and is kept in step by a
-- constraint, so nothing that reads `type = 'public'` has to change.

-- ===========================================================================
-- 1. The setting
-- ===========================================================================
alter table public.groups
  add column join_policy text not null default 'approval'
    check (join_policy in ('open', 'code', 'approval'));

update public.groups
  set join_policy = case when type = 'public' then 'open' else 'approval' end;

alter table public.groups
  add constraint groups_join_policy_type_check
    check ((join_policy = 'open') = (type = 'public'));

-- ===========================================================================
-- 2. Join requests
-- ===========================================================================
create table public.join_requests (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected', 'cancelled')),
  requested_at timestamptz not null default now(),
  decided_by uuid references public.profiles (id) on delete set null,
  decided_at timestamptz
);

-- One live request per person per group; decided rows stay as history.
create unique index join_requests_pending_idx
  on public.join_requests (group_id, user_id) where status = 'pending';

create index join_requests_group_idx
  on public.join_requests (group_id, status, requested_at desc);
create index join_requests_user_idx
  on public.join_requests (user_id, status, requested_at desc);

alter table public.join_requests enable row level security;
revoke all on public.join_requests from anon, authenticated;

-- ===========================================================================
-- 3. Notification kinds
-- ===========================================================================
alter table public.notifications_log
  drop constraint notifications_log_type_check;

alter table public.notifications_log
  add constraint notifications_log_type_check check (
    type in (
      'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
      'friend_bid', 'winner', 'group_frozen', 'freeze_available', 'nudge',
      'member_joined', 'member_left', 'member_kicked', 'member_banned',
      'report_received', 'join_requested', 'join_approved', 'join_rejected'
    )
  );

-- ===========================================================================
-- 4. The membership core now takes the person being added.
--
-- Approval is decided by the moderator, so the member being added is not
-- `auth.uid()`; every path (code, public list, approval) goes through this one
-- function with the right user.
-- ===========================================================================
drop function if exists public.join_group_core(uuid);

create or replace function public.join_group_core(p_group uuid, p_user uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  grp public.groups;
  member_count int;
  member_of int;
  start_pg int;
  end_pg int;
  syria_today date := (now() at time zone 'Asia/Damascus')::date;
  joiner_name text;
begin
  if p_user is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if public.is_blocked(p_user) then
    raise exception 'account_blocked' using errcode = 'P0001';
  end if;

  select * into grp
  from public.groups g
  where g.id = p_group and g.status = 'active'
  for update;
  if grp.id is null then
    raise exception 'invalid_group' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = p_user and m.is_banned
  ) then
    raise exception 'banned' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = p_user
  ) then
    return grp;  -- already a member: idempotent
  end if;

  perform public.ensure_profile(p_user);

  select count(*) into member_count
  from public.group_members m
  where m.group_id = grp.id and not m.is_banned;
  if member_count >= 10 then
    raise exception 'group_full' using errcode = 'P0001';
  end if;

  select count(*) into member_of
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = p_user and m.role = 'member' and g.status = 'active'
    and not m.is_banned;
  if member_of >= 5 then
    raise exception 'too_many_groups' using errcode = 'P0001';
  end if;

  start_pg := grp.current_group_page + 1;
  end_pg := least(start_pg + grp.pages_per_day - 1, 604);

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (grp.id, p_user, 'member', grp.current_group_page, 0);

  insert into public.streaks (user_id, group_id)
  values (p_user, grp.id)
  on conflict do nothing;

  if start_pg <= 604 then
    insert into public.daily_assignments (
      group_id, user_id, assignment_date, start_page, end_page
    )
    values (grp.id, p_user, syria_today, start_pg, end_pg)
    on conflict (group_id, user_id, assignment_date) do nothing;
  end if;

  -- Any request this person had for this group is settled by them joining.
  update public.join_requests
    set status = 'approved', decided_at = now()
    where group_id = grp.id and user_id = p_user and status = 'pending';

  select display_name into joiner_name from public.profiles where id = p_user;
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    m.user_id, grp.id, 'member_joined',
    'member_joined:' || grp.id || ':' || p_user || ':' || m.user_id,
    syria_today,
    jsonb_build_object('name', joiner_name, 'group', grp.name)
  from public.group_members m
  where m.group_id = grp.id and m.user_id <> p_user and not m.is_banned
  on conflict (dedupe_key) do nothing;

  return grp;
end;
$fn$;

-- ===========================================================================
-- 5. The three ways in
-- ===========================================================================

-- Code entry. Still returns a status (a `raise` would roll back the attempt
-- row the hourly pause depends on) and now says whether the person is in or
-- waiting for approval.
create or replace function public.join_group_by_code(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  grp public.groups;
  recent int;
  my_name text;
  new_request uuid;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select count(*) into recent
  from public.code_attempts c
  where c.user_id = me and c.attempted_at > now() - interval '1 hour';
  if recent >= 10 then
    return jsonb_build_object('ok', false, 'error', 'too_many_attempts');
  end if;

  if p_code is null or p_code !~ '^[0-9]{6}$' then
    perform public.record_code_attempt(me);
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;

  select * into grp
  from public.groups g
  where g.invite_code = p_code and g.status = 'active';
  if grp.id is null then
    perform public.record_code_attempt(me);
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;

  if grp.join_policy = 'approval'
     and not exists (
       select 1 from public.group_members m
       where m.group_id = grp.id and m.user_id = me and not m.is_banned
     ) then
    -- Two refusals are checked now so nobody waits for a request that can
    -- never be accepted; the caps (group full, five groups) are checked again
    -- when the moderator approves, because they can change in the meantime.
    if public.is_blocked(me) then
      return jsonb_build_object('ok', false, 'error', 'account_blocked');
    end if;
    if exists (
      select 1 from public.group_members m
      where m.group_id = grp.id and m.user_id = me and m.is_banned
    ) then
      return jsonb_build_object('ok', false, 'error', 'banned');
    end if;

    insert into public.join_requests (group_id, user_id)
    values (grp.id, me)
    on conflict (group_id, user_id) where status = 'pending' do nothing
    returning id into new_request;

    -- Only a new request pings the moderator; asking again is a no-op.
    if new_request is not null then
      select display_name into my_name from public.profiles where id = me;
      insert into public.notifications_log (
        user_id, group_id, type, dedupe_key, day, data
      )
      select
        grp.admin_id, grp.id, 'join_requested',
        'join_requested:' || grp.id || ':' || me || ':' ||
          to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS'),
        (now() at time zone 'Asia/Damascus')::date,
        jsonb_build_object('name', my_name, 'group', grp.name)
      where grp.admin_id is not null
      on conflict (dedupe_key) do nothing;
    end if;

    return jsonb_build_object(
      'ok', true, 'pending', true,
      'group_id', grp.id, 'name', grp.name, 'type', grp.type
    );
  end if;

  begin
    grp := public.join_group_core(grp.id, me);
  exception when others then
    return jsonb_build_object('ok', false, 'error', sqlerrm);
  end;

  return jsonb_build_object(
    'ok', true, 'pending', false,
    'group_id', grp.id, 'name', grp.name, 'type', grp.type
  );
end;
$fn$;

create or replace function public.join_public_group(p_group uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  grp public.groups;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  select * into grp
  from public.groups g
  where g.id = p_group and g.status = 'active' and g.join_policy = 'open';
  if grp.id is null then
    raise exception 'not_public' using errcode = 'P0001';
  end if;
  return public.join_group_core(grp.id, me);
end;
$fn$;

-- ===========================================================================
-- 6. The moderator's side
-- ===========================================================================
create or replace function public.group_join_requests(p_group uuid)
returns table (
  id uuid,
  user_id uuid,
  display_name text,
  avatar_url text,
  requested_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return query
  select r.id, r.user_id, p.display_name, p.avatar_url, r.requested_at
  from public.join_requests r
  join public.profiles p on p.id = r.user_id
  where r.group_id = p_group and r.status = 'pending'
  order by r.requested_at asc;
end;
$fn$;

create or replace function public.approve_join_request(p_request uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  r public.join_requests;
  grp public.groups;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into r from public.join_requests where id = p_request for update;
  if r.id is null then
    raise exception 'request_not_found' using errcode = 'P0001';
  end if;
  if not public.is_group_admin(r.group_id) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if r.status <> 'pending' then
    raise exception 'request_not_pending' using errcode = 'P0001';
  end if;

  -- Decided first: adding the member can still refuse (group full, blocked
  -- account, too many groups), and then the whole call rolls back and the
  -- request stays pending for the moderator to see.
  update public.join_requests
    set status = 'approved', decided_by = me, decided_at = now()
    where id = r.id;

  grp := public.join_group_core(r.group_id, r.user_id);

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  values (
    r.user_id, r.group_id, 'join_approved',
    'join_approved:' || r.id,
    (now() at time zone 'Asia/Damascus')::date,
    jsonb_build_object('group', grp.name)
  )
  on conflict (dedupe_key) do nothing;

  return grp;
end;
$fn$;

create or replace function public.reject_join_request(p_request uuid)
returns public.join_requests
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  r public.join_requests;
  grp_name text;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into r from public.join_requests where id = p_request for update;
  if r.id is null then
    raise exception 'request_not_found' using errcode = 'P0001';
  end if;
  if not public.is_group_admin(r.group_id) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if r.status <> 'pending' then
    raise exception 'request_not_pending' using errcode = 'P0001';
  end if;

  update public.join_requests
    set status = 'rejected', decided_by = me, decided_at = now()
    where id = r.id
    returning * into r;

  select name into grp_name from public.groups where id = r.group_id;

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  values (
    r.user_id, r.group_id, 'join_rejected',
    'join_rejected:' || r.id,
    (now() at time zone 'Asia/Damascus')::date,
    jsonb_build_object('group', grp_name)
  )
  on conflict (dedupe_key) do nothing;

  return r;
end;
$fn$;

-- The requester can withdraw, and the moderator can clear one out too.
create or replace function public.cancel_join_request(p_request uuid)
returns public.join_requests
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  r public.join_requests;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into r from public.join_requests where id = p_request for update;
  if r.id is null then
    raise exception 'request_not_found' using errcode = 'P0001';
  end if;
  if r.user_id <> me and not public.is_group_admin(r.group_id) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  if r.status <> 'pending' then
    raise exception 'request_not_pending' using errcode = 'P0001';
  end if;

  update public.join_requests
    set status = 'cancelled', decided_by = me, decided_at = now()
    where id = r.id
    returning * into r;
  return r;
end;
$fn$;

-- What the waiting person sees: their own open requests.
create or replace function public.my_join_requests()
returns table (
  id uuid,
  group_id uuid,
  group_name text,
  pages_per_day int,
  admin_name text,
  requested_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select r.id, r.group_id, g.name, g.pages_per_day, p.display_name, r.requested_at
  from public.join_requests r
  join public.groups g on g.id = r.group_id
  left join public.profiles p on p.id = g.admin_id
  where r.user_id = (select auth.uid())
    and r.status = 'pending'
    and g.status = 'active'
  order by r.requested_at desc;
$fn$;

-- ===========================================================================
-- 7. Creating a group carries the setting; changing it is one RPC
-- ===========================================================================
create or replace function public.create_group(
  p_name text,
  p_pages_per_day int,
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
  where m.user_id = me and m.role = 'admin' and g.status = 'active'
    and not m.is_banned;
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
  values (created.id, me, 'admin', 0, 0);

  insert into public.streaks (user_id, group_id)
  values (me, created.id)
  on conflict do nothing;

  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page
  )
  values (
    created.id, me, (now() at time zone 'Asia/Damascus')::date,
    1, least(created.pages_per_day, 604)
  )
  on conflict (group_id, user_id, assignment_date) do nothing;

  return created;
end;
$fn$;

-- Replaces set_group_type: one switch for the three modes. Current members are
-- never touched (§6.3, §16.13).
drop function if exists public.set_group_type(uuid, text);

create or replace function public.set_join_policy(p_group uuid, p_policy text)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  updated public.groups;
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if p_policy is null or p_policy not in ('open', 'code', 'approval') then
    raise exception 'invalid_policy' using errcode = '22023';
  end if;

  update public.groups
    set join_policy = p_policy,
        type = case when p_policy = 'open' then 'public' else 'private' end
    where id = p_group and status = 'active'
    returning * into updated;

  if updated.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;
  return updated;
end;
$fn$;

-- ===========================================================================
-- 8. Function privileges
-- ===========================================================================
revoke all on function public.join_group_core(uuid, uuid) from public;
revoke all on function public.join_group_by_code(text) from public;
revoke all on function public.join_public_group(uuid) from public;
revoke all on function public.create_group(text, int, text) from public;
revoke all on function public.set_join_policy(uuid, text) from public;
revoke all on function public.group_join_requests(uuid) from public;
revoke all on function public.approve_join_request(uuid) from public;
revoke all on function public.reject_join_request(uuid) from public;
revoke all on function public.cancel_join_request(uuid) from public;
revoke all on function public.my_join_requests() from public;

grant execute on function public.join_group_by_code(text) to authenticated;
grant execute on function public.join_public_group(uuid) to authenticated;
grant execute on function public.create_group(text, int, text) to authenticated;
grant execute on function public.set_join_policy(uuid, text) to authenticated;
grant execute on function public.group_join_requests(uuid) to authenticated;
grant execute on function public.approve_join_request(uuid) to authenticated;
grant execute on function public.reject_join_request(uuid) to authenticated;
grant execute on function public.cancel_join_request(uuid) to authenticated;
grant execute on function public.my_join_requests() to authenticated;