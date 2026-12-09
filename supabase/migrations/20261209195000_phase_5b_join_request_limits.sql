-- Phase 5b follow-up — the request-limit scenarios.
--
-- A person can be waiting on several groups at once, and approvals can land in
-- any order. These are the rules that keep every combination sane:
--
--   * A request that could never be accepted is refused up front: at five
--     member groups (`too_many_groups`) or when there is no room left for more
--     open requests (`too_many_requests` — at most `5 - member_of`).
--   * Approval still re-checks everything under a row lock, because the person
--     can join or leave groups while the request waits. A failed approval adds
--     nobody, changes nothing, and leaves the request pending so the moderator
--     sees what happened.
--   * The moderator can see, before clicking, how many groups the requester is
--     already in and whether they are at the limit.
--   * Re-asking the same group on the same day is refused (`request_cooldown`),
--     so a refused person cannot ping the moderator in a loop.
--   * Ending a group or banning an account cancels the pending requests it
--     makes pointless.

-- ===========================================================================
-- 1. The pending queue carries the requester's room
-- ===========================================================================
drop function if exists public.group_join_requests(uuid);

create or replace function public.group_join_requests(p_group uuid)
returns table (
  id uuid,
  user_id uuid,
  display_name text,
  avatar_url text,
  requested_at timestamptz,
  member_of int,
  at_group_limit boolean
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
  select
    r.id, r.user_id, p.display_name, p.avatar_url, r.requested_at,
    coalesce((
      select count(*)
      from public.group_members m
      join public.groups g on g.id = m.group_id
      where m.user_id = r.user_id and m.role = 'member'
        and g.status = 'active' and not m.is_banned
    ), 0)::int,
    coalesce((
      select count(*)
      from public.group_members m
      join public.groups g on g.id = m.group_id
      where m.user_id = r.user_id and m.role = 'member'
        and g.status = 'active' and not m.is_banned
    ), 0) >= 5
  from public.join_requests r
  join public.profiles p on p.id = r.user_id
  where r.group_id = p_group and r.status = 'pending'
  order by r.requested_at asc;
end;
$fn$;

-- ===========================================================================
-- 2. Code entry: refuse the impossible before it reaches the moderator
-- ===========================================================================
create or replace function public.join_group_by_code(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  grp public.groups;
  today date := (now() at time zone 'Asia/Damascus')::date;
  recent int;
  my_name text;
  new_request uuid;
  member_of int;
  pending_reqs int;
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
    if public.is_blocked(me) then
      return jsonb_build_object('ok', false, 'error', 'account_blocked');
    end if;
    if exists (
      select 1 from public.group_members m
      where m.group_id = grp.id and m.user_id = me and m.is_banned
    ) then
      return jsonb_build_object('ok', false, 'error', 'banned');
    end if;

    -- Already waiting: this is the same request again, not a new one.
    if exists (
      select 1 from public.join_requests r
      where r.group_id = grp.id and r.user_id = me and r.status = 'pending'
    ) then
      return jsonb_build_object(
        'ok', true, 'pending', true,
        'group_id', grp.id, 'name', grp.name, 'type', grp.type
      );
    end if;

    -- The five-group cap is checked here too: a request that could never be
    -- accepted is not worth a moderator's time.
    select count(*) into member_of
    from public.group_members m
    join public.groups g on g.id = m.group_id
    where m.user_id = me and m.role = 'member' and g.status = 'active'
      and not m.is_banned;
    if member_of >= 5 then
      return jsonb_build_object('ok', false, 'error', 'too_many_groups');
    end if;

    -- At most as many open requests as there is room left for: with four
    -- groups, only one approval can ever succeed.
    select count(*) into pending_reqs
    from public.join_requests r
    where r.user_id = me and r.status = 'pending';
    if pending_reqs >= 5 - member_of then
      return jsonb_build_object('ok', false, 'error', 'too_many_requests');
    end if;

    -- One ask per group per day, whatever the answer was.
    if exists (
      select 1 from public.join_requests r
      where r.group_id = grp.id and r.user_id = me
        and (r.requested_at at time zone 'Asia/Damascus')::date = today
    ) then
      return jsonb_build_object('ok', false, 'error', 'request_cooldown');
    end if;

    insert into public.join_requests (group_id, user_id)
    values (grp.id, me)
    on conflict (group_id, user_id) where status = 'pending' do nothing
    returning id into new_request;

    if new_request is not null then
      select display_name into my_name from public.profiles where id = me;
      insert into public.notifications_log (
        user_id, group_id, type, dedupe_key, day, data
      )
      select
        grp.admin_id, grp.id, 'join_requested',
        'join_requested:' || grp.id || ':' || me || ':' ||
          to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS'),
        today,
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

-- ===========================================================================
-- 3. Ending a group cancels the requests it makes pointless (§6.5)
-- ===========================================================================
create or replace function public.end_group(p_group uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  update public.groups set status = 'finished'
    where id = p_group and status = 'active';

  update public.join_requests
    set status = 'cancelled', decided_by = me, decided_at = now()
    where group_id = p_group and status = 'pending';
end;
$fn$;

-- ===========================================================================
-- 4. An app-wide ban cancels the pending requests too (§13.3)
-- ===========================================================================
create or replace function public.admin_ban_user(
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
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if not public.is_app_admin(me) then
    raise exception 'not_app_admin' using errcode = '42501';
  end if;
  if p_user = me then
    raise exception 'cannot_ban_self' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;

  insert into public.blocked_users (user_id, reason, blocked_by)
  values (p_user, p_reason, me)
  on conflict (user_id) do update
    set reason = excluded.reason,
        blocked_by = excluded.blocked_by,
        blocked_at = now();

  update public.group_members
    set is_banned = true
    where user_id = p_user and not is_banned;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where user_id = p_user and status = 'active';

  delete from public.daily_assignments
    where user_id = p_user and assignment_date = today and status = 'pending';

  -- A waiting request by a blocked account can never be approved.
  update public.join_requests
    set status = 'cancelled', decided_by = me, decided_at = now()
    where user_id = p_user and status = 'pending';
end;
$fn$;

-- ===========================================================================
-- 5. Privileges (the queue was dropped and re-created)
-- ===========================================================================
revoke all on function public.group_join_requests(uuid) from public;
grant execute on function public.group_join_requests(uuid) to authenticated;