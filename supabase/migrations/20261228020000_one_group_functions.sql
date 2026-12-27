-- One-group system — server logic and the one-time migration.
--
-- Every membership path (public join, code join, approval, create) passes
-- through the same gate: one active group, personal progress preserved, the
-- ahead-of-group refusal (with the bidder exception), and an atomic leave of
-- the previous group. Leaving transfers the group to the oldest member and
-- notifies them, or deletes the group when the leaver was the last member.

-- New notification kinds used by the one-group system.
alter table public.notifications_log
  drop constraint if exists notifications_log_type_check;
alter table public.notifications_log
  add constraint notifications_log_type_check
  check (type = any (array[
    'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
    'friend_bid', 'winner', 'group_frozen', 'freeze_available', 'nudge',
    'member_joined', 'member_left', 'member_kicked', 'member_banned',
    'report_received', 'join_requested', 'join_approved', 'join_rejected',
    'khatmah_approaching', 'khatmah_finished', 'member_limit_approved',
    'member_limit_request_rejected', 'member_warning', 'group_announcement',
    'app_warning', 'weekly_summary', 'achievement', 'app_announcement',
    'app_broadcast_push', 'group_deleted', 'referral_joined',
    'admin_new_suggestion', 'suggestion_like', 'suggestion_admin_reply',
    'penalty', 'streak_broken', 'group_broken', 'verification_badge',
    'admin_transferred', 'group_migrated'
  ]));

-- ===========================================================================
-- 1. Helpers
-- ===========================================================================
create or replace function public.join_block_pages(p_group uuid, p_user uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  my_page integer := 0;
  member_max integer := 0;
  bid_max integer := 0;
  group_max integer := 0;
begin
  select coalesce(up.page_pointer, 0) into my_page
  from public.user_progress up where up.user_id = p_user;
  if my_page is null then my_page := 0; end if;

  select coalesce(max(m.personal_page_pointer), 0) into member_max
  from public.group_members m
  where m.group_id = p_group and not m.is_banned;

  select coalesce(max(b.bid_end_page), 0) into bid_max
  from public.bids b
  join public.group_members m
    on m.group_id = b.group_id and m.user_id = b.user_id and not m.is_banned
  where b.group_id = p_group
    and b.status in ('active', 'completed');

  group_max := greatest(member_max, bid_max);
  return jsonb_build_object(
    'blocked', my_page > group_max,
    'user_page', my_page,
    'group_page', group_max
  );
end;
$fn$;

revoke all on function public.join_block_pages(uuid, uuid)
  from public, anon, authenticated;

create or replace function public.leave_group_internal(
  p_user uuid,
  p_group uuid,
  p_successor uuid default null,
  p_announce boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := p_user;
  grp public.groups;
  successor uuid;
  remaining integer;
  grp_name text;
  my_name text;
  today date := (now() at time zone 'Asia/Damascus')::date;
  stamp text := to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS');
  was_admin boolean := false;
  transferred boolean := false;
  deleted boolean := false;
begin
  if me is null or p_group is null then
    return jsonb_build_object(
      'deleted', false, 'transferred', false, 'left', false
    );
  end if;

  select * into grp from public.groups where id = p_group for update;
  if grp.id is null then
    return jsonb_build_object(
      'deleted', false, 'transferred', false, 'left', false
    );
  end if;

  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = me
  ) then
    return jsonb_build_object(
      'deleted', false, 'transferred', false, 'left', false
    );
  end if;

  select g.name into grp_name from public.groups g where g.id = p_group;
  select p.display_name into my_name from public.profiles p where p.id = me;

  was_admin := grp.admin_id = me or exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = me
      and m.role in ('owner', 'admin')
  );

  -- A pending wird for today must not become a "miss" for the group.
  delete from public.daily_assignments
    where group_id = p_group and user_id = me
      and assignment_date = today and status = 'pending';

  delete from public.group_members
    where group_id = p_group and user_id = me;
  delete from public.streaks
    where group_id = p_group and user_id = me;

  select count(*) into remaining
  from public.group_members m
  where m.group_id = p_group and not m.is_banned;

  if remaining = 0 then
    delete from public.groups where id = p_group;
    return jsonb_build_object(
      'deleted', true, 'transferred', false, 'left', true,
      'group_id', p_group, 'group_name', grp_name
    );
  end if;

  if p_announce then
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    select
      m.user_id, p_group, 'member_left',
      'member_left:' || p_group || ':' || me || ':' || stamp || ':' || m.user_id,
      today,
      jsonb_build_object('name', my_name, 'group', grp_name)
    from public.group_members m
    where m.group_id = p_group and m.user_id <> me and not m.is_banned
    on conflict (dedupe_key) do nothing;
  end if;

  if was_admin then
    if p_successor is not null and exists (
      select 1 from public.group_members m
      where m.group_id = p_group and m.user_id = p_successor
        and m.user_id <> me and not m.is_banned
    ) then
      successor := p_successor;
    else
      select m.user_id into successor
      from public.group_members m
      where m.group_id = p_group and m.user_id <> me and not m.is_banned
      order by m.joined_at asc, m.user_id asc
      limit 1;
    end if;

    if successor is not null then
      update public.group_members set role = 'admin'
        where group_id = p_group and user_id = successor;
      update public.groups set admin_id = successor where id = p_group;
      transferred := true;

      insert into public.notifications_log (
        user_id, group_id, type, dedupe_key, day, data
      )
      values (
        successor, p_group, 'admin_transferred',
        'admin_transferred:' || p_group || ':' || me || ':' || stamp
          || ':' || successor,
        today,
        jsonb_build_object('group', grp_name)
      )
      on conflict (dedupe_key) do nothing;
    end if;
  end if;

  return jsonb_build_object(
    'deleted', deleted, 'transferred', transferred, 'left', true,
    'group_id', p_group, 'group_name', grp_name, 'successor', successor
  );
end;
$fn$;

revoke all on function public.leave_group_internal(uuid, uuid, uuid, boolean)
  from public, anon, authenticated;

-- ===========================================================================
-- 2. Create / join / leave / approve
-- ===========================================================================
drop function if exists public.create_group(text, integer, text, integer);

create or replace function public.create_group(
  p_name text,
  p_pages_per_day integer,
  p_type text default 'private',
  p_start_page integer default 1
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
  cur_group uuid;
  up public.user_progress;
  seed integer;
  start_pg integer;
  end_pg integer;
  today date := (now() at time zone 'Asia/Damascus')::date;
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
  if p_start_page is null or p_start_page not between 1 and 604 then
    raise exception 'invalid_start_page' using errcode = '22023';
  end if;

  perform public.ensure_profile(me);
  perform pg_advisory_xact_lock(
    hashtextextended('khatwa:user:' || me::text, 0)
  );

  -- Exactly one group: creating a new one leaves the current one atomically.
  select m.group_id into cur_group
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = me and not m.is_banned and g.status = 'active'
  limit 1;
  if cur_group is not null then
    perform public.leave_group_internal(me, cur_group, null, true);
  end if;

  up := public.ensure_user_progress(me);

  loop
    new_code := public.generate_invite_code();
    exit when not exists (
      select 1 from public.groups g where g.invite_code = new_code
    );
  end loop;

  insert into public.groups (
    name, type, join_policy, invite_code, pages_per_day,
    current_group_page, khatmah_start_page, admin_id, status
  )
  values (
    btrim(p_name),
    p_type,
    case when p_type = 'public' then 'open' else 'approval' end,
    new_code, p_pages_per_day,
    p_start_page - 1,
    p_start_page,
    me, 'active'
  )
  returning * into created;

  -- Personal progress is the user's: the creator keeps their furthest page
  -- (or is parked one page before a group that starts later, as before).
  seed := greatest(up.page_pointer, created.khatmah_start_page - 1);

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (created.id, me, 'owner', seed, up.personal_streak);

  insert into public.streaks (
    user_id, group_id, personal_streak, last_personal_completed_date
  )
  values (me, created.id, up.personal_streak, up.last_completed_day)
  on conflict (user_id, group_id) do update
    set personal_streak = excluded.personal_streak,
        last_personal_completed_date = excluded.last_personal_completed_date;

  start_pg := greatest(seed + 1, created.khatmah_start_page);
  end_pg := least(
    greatest(seed, created.current_group_page) + created.pages_per_day,
    604
  );
  if start_pg <= 604 then
    insert into public.daily_assignments (
      group_id, user_id, assignment_date, start_page, end_page,
      due_start_page, due_end_page
    )
    values (
      created.id, me, today, start_pg, end_pg,
      created.khatmah_start_page,
      least(created.khatmah_start_page + created.pages_per_day - 1, 604)
    )
    on conflict (group_id, user_id, assignment_date) do nothing;
  end if;

  return created;
end;
$fn$;

revoke all on function public.create_group(text, integer, text, integer)
  from public, anon;
grant execute on function public.create_group(text, integer, text, integer)
  to authenticated;

create or replace function public.join_group_core(p_group uuid, p_user uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  grp public.groups;
  member_count int;
  cur_group uuid;
  up public.user_progress;
  block jsonb;
  syria_today date := (now() at time zone 'Asia/Damascus')::date;
  joiner_name text;
  start_pg int;
  end_pg int;
begin
  if p_user is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if public.is_blocked(p_user) then
    raise exception 'account_blocked' using errcode = 'P0001';
  end if;

  perform public.ensure_profile(p_user);
  perform pg_advisory_xact_lock(
    hashtextextended('khatwa:user:' || p_user::text, 0)
  );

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
    where m.group_id = grp.id and m.user_id = p_user and not m.is_banned
  ) then
    return grp;  -- already a member: idempotent
  end if;

  select count(*) into member_count
  from public.group_members m
  where m.group_id = grp.id and not m.is_banned;
  if member_count >= grp.max_members then
    raise exception 'group_full' using errcode = 'P0001';
  end if;

  -- Ahead-of-group refusal, with the bidder exception. Checked against the
  -- live target members and bids before leaving the current group, so a
  -- refusal changes nothing.
  block := public.join_block_pages(grp.id, p_user);
  if (block ->> 'blocked')::boolean then
    raise exception 'ahead_of_group:%:%',
      block ->> 'user_page', block ->> 'group_page'
      using errcode = 'P0001';
  end if;

  up := public.ensure_user_progress(p_user);

  -- Leaving the current group is part of the same transaction. If the user is
  -- its admin, the oldest remaining member takes over; if they are the last
  -- member, the group is deleted. Personal progress is untouched.
  select m.group_id into cur_group
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = p_user and not m.is_banned and g.status = 'active'
  limit 1;
  if cur_group is not null and cur_group <> grp.id then
    perform public.leave_group_internal(p_user, cur_group, null, true);
  end if;

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (grp.id, p_user, 'member', up.page_pointer, up.personal_streak);

  insert into public.streaks (
    user_id, group_id, personal_streak, last_personal_completed_date
  )
  values (p_user, grp.id, up.personal_streak, up.last_completed_day)
  on conflict (user_id, group_id) do update
    set personal_streak = excluded.personal_streak,
        last_personal_completed_date = excluded.last_personal_completed_date;

  -- The backlog is the full range from the personal pointer to the end of the
  -- group's current wird; no cap and no splitting.
  start_pg := greatest(up.page_pointer + 1, grp.khatmah_start_page);
  end_pg := least(
    greatest(up.page_pointer, grp.current_group_page) + grp.pages_per_day,
    604
  );
  if grp.current_group_page < 604 and up.page_pointer < 604
     and start_pg <= 604 then
    insert into public.daily_assignments (
      group_id, user_id, assignment_date, start_page, end_page,
      due_start_page, due_end_page
    )
    values (
      grp.id, p_user, syria_today, start_pg, end_pg,
      grp.current_group_page + 1,
      least(grp.current_group_page + grp.pages_per_day, 604)
    )
    on conflict (group_id, user_id, assignment_date) do nothing;
  end if;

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

revoke all on function public.join_group_core(uuid, uuid)
  from public, anon, authenticated;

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
  code text := upper(btrim(coalesce(p_code, '')));
  recent int;
  my_name text;
  new_request uuid;
  member_of int;
  pending_reqs int;
  block jsonb;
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

  if code !~ '^[A-Z0-9]{4}$' then
    perform public.record_code_attempt(me);
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;

  select * into grp
  from public.groups g
  where g.invite_code = code and g.status = 'active';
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

    block := public.join_block_pages(grp.id, me);
    if (block ->> 'blocked')::boolean then
      return jsonb_build_object(
        'ok', false, 'error', 'ahead_of_group',
        'user_page', (block ->> 'user_page')::int,
        'group_page', (block ->> 'group_page')::int
      );
    end if;

    if exists (
      select 1 from public.join_requests r
      where r.group_id = grp.id and r.user_id = me and r.status = 'pending'
    ) then
      return jsonb_build_object(
        'ok', true, 'pending', true,
        'group_id', grp.id, 'name', grp.name, 'type', grp.type
      );
    end if;

    select count(*) into member_of
    from public.group_members m
    join public.groups g on g.id = m.group_id
    where m.user_id = me and not m.is_banned and g.status = 'active';
    select count(*) into pending_reqs
    from public.join_requests r
    where r.user_id = me and r.status = 'pending';
    if pending_reqs >= 5 then
      return jsonb_build_object('ok', false, 'error', 'too_many_requests');
    end if;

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

create or replace function public.leave_group(
  p_group uuid,
  p_successor uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = me and not m.is_banned
  ) then
    raise exception 'not_member' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(
    hashtextextended('khatwa:user:' || me::text, 0)
  );
  perform public.leave_group_internal(me, p_group, p_successor, true);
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

create or replace function public.delete_group(p_group uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if not public.is_group_owner(p_group)
     and not exists (
       select 1 from public.groups g
       where g.id = p_group and g.admin_id = auth.uid()
     ) then
    raise exception 'not_owner' using errcode = '42501';
  end if;
  delete from public.groups where id = p_group;
end;
$fn$;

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

  -- A finished group is history; its members are free to join another group.
  delete from public.streaks where group_id = p_group;
  delete from public.group_members where group_id = p_group and not is_banned;
end;
$fn$;

-- ===========================================================================
-- 3. Reading cycle credits, live progress and points
-- ===========================================================================
create or replace function public.credit_assignment_pages(p_assignment uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  inserted integer := 0;
begin
  with cycle as (
    select up.cycle_id
    from public.daily_assignments a
    join public.user_progress up on up.user_id = a.user_id
    where a.id = p_assignment
  ),
  claimed as (
    insert into public.page_credits (
      user_id, cycle_id, page, day, group_id, credited_at
    )
    select
      a.user_id, c.cycle_id, p.page, a.assignment_date, a.group_id,
      coalesce(a.completed_at, now())
    from public.daily_assignments a
    cross join cycle c
    cross join lateral generate_series(
      least(a.start_page, coalesce(a.start_pointer + 1, a.start_page)),
      a.end_page
    ) as p(page)
    where a.id = p_assignment
      and a.status = 'completed'
      and p.page between 1 and 604
    on conflict (user_id, cycle_id, page) do nothing
    returning user_id, cycle_id, page, day, group_id, credited_at
  )
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at, cycle_id
  )
  select
    c.user_id, c.day, c.page, c.group_id, c.credited_at, c.credited_at,
    c.cycle_id
  from claimed c
  on conflict (user_id, day, page, cycle_id) do nothing;
  get diagnostics inserted = row_count;
  return inserted;
end;
$fn$;

create or replace function public.credit_bid_pages(p_bid uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  inserted integer := 0;
begin
  with cycle as (
    select up.cycle_id
    from public.bids b
    join public.user_progress up on up.user_id = b.user_id
    where b.id = p_bid
  ),
  claimed as (
    insert into public.page_credits (
      user_id, cycle_id, page, day, group_id, credited_at
    )
    select
      b.user_id, c.cycle_id, p.page, b.day, b.group_id,
      coalesce(b.completed_at, now())
    from public.bids b
    cross join cycle c
    cross join lateral generate_series(
      b.bid_start_page,
      least(b.bid_end_page, b.bid_start_page + greatest(b.extra_pages, 1) - 1)
    ) as p(page)
    where b.id = p_bid
      and b.status = 'completed'
      and p.page between 1 and 604
    on conflict (user_id, cycle_id, page) do nothing
    returning user_id, cycle_id, page, day, group_id, credited_at
  )
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at, cycle_id
  )
  select
    c.user_id, c.day, c.page, c.group_id, c.credited_at, c.credited_at,
    c.cycle_id
  from claimed c
  on conflict (user_id, day, page, cycle_id) do nothing;
  get diagnostics inserted = row_count;
  return inserted;
end;
$fn$;

create or replace function public.recompute_user_day(p_user uuid, p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  today date := (now() at time zone 'Asia/Damascus')::date;
  wird_done boolean := false;
  frozen_only boolean := false;
  finish_at timestamptz;
  canonical_group uuid;
  finish_rank integer;
  cycle uuid;
  wird_pages_distinct integer := 0;
  billable_wird_pages integer := 0;
  extra_pages_distinct integer := 0;
  counted_pages integer := 0;
  wird_points_value integer := 0;
  extra_points_value integer := 0;
  adhkar_points_value integer := 0;
  streak_points_value integer := 0;
  reward_points_value integer := 0;
  referral_points_value integer := 0;
  daily_total integer := 0;
  total_value integer := 0;
  streak_value integer := 0;
  fajr_hour double precision;
  asr_hour double precision;
  rec record;
  cat_done integer;
  cat_total integer;
  half_at timestamptz;
  complete_at timestamptz;
  half_local time;
  complete_local time;
  morning_points integer := 0;
  evening_points integer := 0;
  extra_group_points integer := 0;
begin
  if p_user is null or p_day is null then
    return;
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    return;
  end if;

  select up.cycle_id into cycle
  from public.ensure_user_progress(p_user) up;

  select
    bool_or(a.status = 'completed'),
    bool_or(a.status = 'frozen'),
    min(a.completed_at) filter (where a.status = 'completed')
  into wird_done, frozen_only, finish_at
  from public.daily_assignments a
  left join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id
  where a.user_id = p_user and a.assignment_date = p_day
    and (a.group_id is null or (m.user_id is not null and not m.is_banned));

  wird_done := coalesce(wird_done, false);
  frozen_only := coalesce(frozen_only, false) and not wird_done;

  select a.group_id into canonical_group
  from public.daily_assignments a
  left join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id
  where a.user_id = p_user and a.assignment_date = p_day
    and (a.group_id is null or (m.user_id is not null and not m.is_banned))
  order by (a.status = 'completed') desc, a.completed_at nulls last,
           a.group_id nulls last
  limit 1;

  if not frozen_only then
    select count(distinct pr.page)
    into wird_pages_distinct
    from public.page_reads pr
    join public.daily_assignments a
      on a.user_id = pr.user_id
     and a.assignment_date = pr.day
     and pr.cycle_id = cycle
     and pr.page between
       least(a.start_page, coalesce(a.start_pointer + 1, a.start_page))
       and a.end_page
     and (
       a.status = 'completed'
       or (a.status = 'pending' and pr.is_live)
     )
    left join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id
    where pr.user_id = p_user
      and pr.day = p_day
      and (a.group_id is null or (m.user_id is not null and not m.is_banned));

    -- Backlog pages now earn points normally: every page in today's assignment
    -- is billable, still under the existing 20-page / 40-point daily cap.
    select count(distinct pr.page)
    into billable_wird_pages
    from public.page_reads pr
    join public.daily_assignments a
      on a.user_id = pr.user_id
     and a.assignment_date = pr.day
     and pr.cycle_id = cycle
     and pr.page between
       least(a.start_page, coalesce(a.start_pointer + 1, a.start_page))
       and a.end_page
     and (
       a.status = 'completed'
       or (a.status = 'pending' and pr.is_live)
     )
    left join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id
    where pr.user_id = p_user
      and pr.day = p_day
      and (a.group_id is null or (m.user_id is not null and not m.is_banned));

    select count(*)::int
    into extra_pages_distinct
    from (
      select pr.page
      from public.page_reads pr
      join public.bids b
        on b.user_id = pr.user_id
       and b.day = pr.day
       and b.status = 'completed'
      join public.daily_assignments a
        on a.id = b.assignment_id and a.status = 'completed'
      where pr.user_id = p_user
        and pr.day = p_day
        and pr.cycle_id = cycle
        and pr.page between b.bid_start_page and b.bid_end_page
        and not exists (
          select 1
          from public.page_reads pr2
          join public.daily_assignments a2
            on a2.user_id = pr2.user_id
           and a2.assignment_date = pr2.day
           and a2.status = 'completed'
          where pr2.user_id = p_user
            and pr2.day = p_day
            and pr2.cycle_id = cycle
            and pr2.page = pr.page
            and pr2.page between
              least(a2.start_page, coalesce(a2.start_pointer + 1, a2.start_page))
              and a2.end_page
        )
      union
      select pr.page
      from public.page_reads pr
      join public.daily_assignments a
        on a.user_id = pr.user_id
       and a.assignment_date = pr.day
       and pr.cycle_id = cycle
      where pr.user_id = p_user
        and pr.day = p_day
        and pr.is_live
        and not exists (
          select 1
          from public.daily_assignments a2
          where a2.user_id = pr.user_id
            and a2.assignment_date = pr.day
            and a2.status in ('pending', 'completed')
            and pr.page between
              least(a2.start_page, coalesce(a2.start_pointer + 1, a2.start_page))
              and a2.end_page
        )
    ) x;

    if wird_done then
      extra_points_value := least(extra_pages_distinct, 30);
    end if;

    counted_pages := least(wird_pages_distinct + extra_pages_distinct, 60);
    wird_points_value := least(2 * least(billable_wird_pages, 20), 40);

    if wird_done then
      select coalesce(up.personal_streak, 0)::int into streak_value
      from public.ensure_user_progress(p_user) up;
      streak_points_value := ceil(
        sqrt(greatest(streak_value, 1)::double precision)
      )::int;
    end if;

    fajr_hour := public.damascus_fajr_hour(p_day);
    asr_hour := public.damascus_asr_hour(p_day);

    for rec in
      select
        c.category,
        count(*)::int as done,
        max(c.total_items)::int as total,
        max(c.completed_at) as last_done,
        (array_agg(c.completed_at order by c.completed_at, c.item_id))[
          ((max(c.total_items) + 1) / 2)::int
        ] as half_at
      from public.adhkar_item_completions c
      where c.user_id = p_user and c.day = p_day
      group by c.category
    loop
      cat_done := rec.done;
      cat_total := rec.total;
      half_at := rec.half_at;
      complete_at := case when cat_done >= cat_total then rec.last_done end;

      if rec.category in ('morning', 'evening') then
        half_local := (half_at at time zone 'Asia/Damascus')::time;
        complete_local := case when complete_at is null then null
          else (complete_at at time zone 'Asia/Damascus')::time end;

        if rec.category = 'morning' then
          if complete_local is not null
             and extract(epoch from complete_local) >= fajr_hour * 3600
             and complete_local < time '12:00' then
            morning_points := 10;
          elsif half_local is not null
             and extract(epoch from half_local) >= fajr_hour * 3600
             and half_local < time '12:00' then
            morning_points := greatest(morning_points, 5);
          end if;
        else
          if complete_local is not null
             and extract(epoch from complete_local) >= asr_hour * 3600 then
            evening_points := 10;
          elsif half_local is not null
             and extract(epoch from half_local) >= asr_hour * 3600 then
            evening_points := greatest(evening_points, 5);
          end if;
        end if;
      elsif rec.category in ('sleep', 'after_prayer')
            and cat_done >= cat_total then
        extra_group_points := 5;
      end if;
    end loop;

    adhkar_points_value := least(
      morning_points + evening_points + extra_group_points, 25
    );
  end if;

  select coalesce(sum(w.points), 0)::int into reward_points_value
  from public.weekly_bonuses w
  where w.user_id = p_user and w.week_start + 6 = p_day;
  reward_points_value := reward_points_value + coalesce((
    select sum(k.points)::int from public.khatmah_bonuses k
    where k.user_id = p_user and k.day = p_day
  ), 0);

  select coalesce(sum(l.total_points), 0)::int into referral_points_value
  from public.points_ledger l
  where l.user_id = p_user and l.day = p_day and l.source = 'referral';

  daily_total := wird_points_value + extra_points_value
    + adhkar_points_value + streak_points_value + reward_points_value;
  total_value := daily_total + referral_points_value;

  delete from public.leaderboard_days d
  where d.user_id = p_user and d.day = p_day;

  if wird_done and canonical_group is not null then
    select count(*)::int + 1 into finish_rank
    from public.daily_assignments a
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    where a.group_id = canonical_group
      and a.assignment_date = p_day
      and a.status = 'completed'
      and a.completed_at < coalesce(finish_at, now());

    insert into public.leaderboard_days (
      group_id, day, user_id, pages_read, pages_points, speed_points,
      bonus_points, total_points, finish_rank, finished_at, bid_pages
    )
    select
      a.group_id, p_day, p_user, counted_pages,
      wird_points_value + extra_points_value, 0, reward_points_value,
      daily_total,
      (
        select count(*)::int + 1
        from public.daily_assignments a2
        join public.group_members m2
          on m2.group_id = a2.group_id and m2.user_id = a2.user_id
         and not m2.is_banned
        where a2.group_id = a.group_id
          and a2.assignment_date = p_day
          and a2.status = 'completed'
          and a2.completed_at < coalesce(a.completed_at, now())
      ),
      a.completed_at,
      coalesce((
        select sum(b.extra_pages)::int from public.bids b
        where b.assignment_id = a.id and b.status = 'completed'
      ), 0)
    from public.daily_assignments a
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    where a.user_id = p_user and a.assignment_date = p_day
      and a.status = 'completed'
      and a.group_id = canonical_group
    limit 1
    on conflict (group_id, day, user_id) do update
      set pages_read = excluded.pages_read,
          pages_points = excluded.pages_points,
          speed_points = excluded.speed_points,
          bonus_points = excluded.bonus_points,
          total_points = excluded.total_points,
          finish_rank = excluded.finish_rank,
          finished_at = excluded.finished_at,
          bid_pages = excluded.bid_pages;
  end if;

  delete from public.points_ledger l
  where l.user_id = p_user and l.day = p_day and l.source = 'daily';

  if daily_total > 0 or counted_pages > 0 or adhkar_points_value > 0 then
    insert into public.points_ledger (
      user_id, group_id, day, pages_read, pages_points, wird_points,
      bid_points, extra_pages, adhkar_points, streak_points, reward_points,
      speed_points, bonus_points, total_points, finish_rank, finished_at,
      source
    )
    values (
      p_user, canonical_group, p_day, counted_pages,
      wird_points_value + extra_points_value, wird_points_value,
      extra_points_value, extra_pages_distinct, adhkar_points_value,
      streak_points_value, reward_points_value,
      0, reward_points_value, daily_total, finish_rank, finish_at, 'daily'
    );
  end if;

  if total_value = 0 and counted_pages = 0 then
    delete from public.global_points_days g
    where g.user_id = p_user and g.day = p_day;
  else
    insert into public.global_points_days (
      user_id, day, points, pages, wird_pages, wird_points, extra_pages,
      extra_points, adhkar_points, streak_points, reward_points,
      referral_points
    )
    values (
      p_user, p_day, total_value, counted_pages, wird_pages_distinct,
      wird_points_value, extra_pages_distinct, extra_points_value,
      adhkar_points_value, streak_points_value, reward_points_value,
      referral_points_value
    )
    on conflict (user_id, day) do update
      set points = excluded.points,
          pages = excluded.pages,
          wird_pages = excluded.wird_pages,
          wird_points = excluded.wird_points,
          extra_pages = excluded.extra_pages,
          extra_points = excluded.extra_points,
          adhkar_points = excluded.adhkar_points,
          streak_points = excluded.streak_points,
          reward_points = excluded.reward_points,
          referral_points = excluded.referral_points;
  end if;

  perform public.sync_global_totals_counters(p_user);
  perform public.enqueue_freeze_available(p_user);
  perform public.evaluate_user_badges(p_user);
  perform public.evaluate_leader_badge();
end;
$fn$;

create or replace function public.record_reading_page(p_assignment uuid, p_page integer)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  up public.user_progress;
  inserted integer := 0;
  new_pointer integer;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_page is null or p_page not between 1 and 604 then
    raise exception 'invalid_page' using errcode = '22023';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;
  if a.status not in ('pending', 'completed') then
    return false;
  end if;
  if a.assignment_date <> today then
    return false;
  end if;

  up := public.ensure_user_progress(me);

  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at, is_live,
    cycle_id
  )
  values (
    me, a.assignment_date, p_page, a.group_id, now(), now(), true,
    up.cycle_id
  )
  on conflict (user_id, day, page, cycle_id) do update
    set is_live = true
    where public.page_reads.is_live = false;
  get diagnostics inserted = row_count;

  -- Live backlog start: a page genuinely reached inside today's assignment
  -- moves the personal pointer forward and the pending range's start with it,
  -- with no button press. Billing/crediting still honours the original floor
  -- (`start_pointer + 1`) so pages read before the live move are never lost.
  if a.status = 'pending'
     and p_page between
       least(a.start_page, coalesce(a.start_pointer + 1, a.start_page))
       and a.end_page
     and p_page > up.page_pointer then
    update public.group_members
      set personal_page_pointer = greatest(personal_page_pointer, p_page)
      where group_id = a.group_id and user_id = me;
    select up2.page_pointer into new_pointer
    from public.ensure_user_progress(me) up2;
    update public.daily_assignments
      set start_page = least(greatest(new_pointer + 1, 1), end_page)
      where id = a.id and status = 'pending'
        and new_pointer < end_page;
  end if;

  if inserted > 0 then
    perform public.recompute_day_points(a.group_id, a.assignment_date);
  end if;
  return inserted > 0;
end;
$fn$;

revoke all on function public.record_reading_page(uuid, integer)
  from public, anon;
grant execute on function public.record_reading_page(uuid, integer)
  to authenticated;

create or replace function public.recompute_user_streak(p_user uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  last_missed date;
  streak_value integer := 0;
  last_done date;
begin
  if p_user is null then
    return 0;
  end if;
  select max(a.assignment_date) into last_missed
  from public.daily_assignments a
  where a.user_id = p_user and a.status = 'missed';
  select max(a.assignment_date) into last_done
  from public.daily_assignments a
  where a.user_id = p_user and a.status = 'completed';
  select count(distinct a.assignment_date)::int into streak_value
  from public.daily_assignments a
  where a.user_id = p_user
    and a.status = 'completed'
    and a.assignment_date > coalesce(last_missed, '0001-01-01'::date);

  insert into public.user_progress (
    user_id, personal_streak, last_completed_day, updated_at
  )
  values (p_user, streak_value, last_done, now())
  on conflict (user_id) do update
    set personal_streak = excluded.personal_streak,
        last_completed_day = excluded.last_completed_day,
        updated_at = now();

  update public.group_members
    set personal_streak = streak_value
    where user_id = p_user;
  update public.streaks
    set personal_streak = streak_value,
        last_personal_completed_date = last_done,
        updated_at = now()
    where user_id = p_user;
  return streak_value;
end;
$fn$;

revoke all on function public.recompute_user_streak(uuid)
  from public, anon, authenticated;

create or replace function public.recompute_streaks(p_group uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  u uuid;
begin
  update public.groups g
    set group_streak = coalesce((
          select count(*)
          from public.group_day_results r
          where r.group_id = g.id
            and r.succeeded
            and r.day > coalesce((
              select max(r2.day)
              from public.group_day_results r2
              where r2.group_id = g.id and r2.broken
            ), '0001-01-01'::date)
        ), 0),
        last_group_success_date = (
          select max(r.day)
          from public.group_day_results r
          where r.group_id = g.id and r.succeeded
        )
    where g.id = p_group;

  for u in
    select distinct m.user_id
    from public.group_members m
    where m.group_id = p_group
  loop
    perform public.recompute_user_streak(u);
    perform public.sync_global_totals_counters(u);
  end loop;
end;
$fn$;

-- ===========================================================================
-- 4. Khatmah restart starts a genuine new reading cycle
-- ===========================================================================
create or replace function public.restart_khatmah(p_group uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  g public.groups;
  today date := (now() at time zone 'Asia/Damascus')::date;
  mem record;
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into g
  from public.groups
  where id = p_group and status = 'active'
  for update;
  if g.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;
  if g.current_group_page < 604 then
    raise exception 'khatmah_not_finished' using errcode = 'P0001';
  end if;

  update public.group_members
    set personal_page_pointer = 0
    where group_id = p_group and not is_banned;

  -- A new cycle: the same page read now counts as genuinely new reading, while
  -- the personal streak stays with the member.
  update public.user_progress up
     set page_pointer = 0,
         cycle_id = gen_random_uuid(),
         updated_at = now()
    from public.group_members m
   where m.group_id = p_group
     and m.user_id = up.user_id
     and not m.is_banned;

  update public.groups
    set current_group_page = 0,
        khatmah_start_page = 1,
        khatmah_number = khatmah_number + 1,
        khatmah_started_at = now()
    where id = p_group
    returning * into g;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where group_id = p_group and status = 'active';

  delete from public.daily_assignments
    where group_id = p_group and assignment_date = today
      and status = 'pending';

  -- Treat the new round exactly like the first: if today has no assignment
  -- (the round finished before today), hand out page 1 today.
  for mem in
    select m2.user_id
    from public.group_members m2
    where m2.group_id = p_group and not m2.is_banned
  loop
    if not exists (
      select 1 from public.daily_assignments a
      where a.group_id = p_group and a.user_id = mem.user_id
        and a.assignment_date = today
    ) then
      insert into public.daily_assignments (
        group_id, user_id, assignment_date, start_page, end_page,
        due_start_page, due_end_page
      )
      values (
        p_group, mem.user_id, today, 1, least(g.pages_per_day, 604),
        1, least(g.pages_per_day, 604)
      )
      on conflict (group_id, user_id, assignment_date) do nothing;
    end if;
  end loop;

  return g;
end;
$fn$;

create or replace function public.record_mazayada_session(
  p_assignment uuid,
  p_pages integer[],
  p_started_at timestamp with time zone,
  p_idempotency_key text
)
returns public.bids
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  day_start timestamptz := ((now() at time zone 'Asia/Damascus')::date
    at time zone 'Asia/Damascus');
  a public.daily_assignments;
  m public.group_members;
  up public.user_progress;
  existing public.bids;
  floor_page integer;
  counted integer[];
  n integer;
  started timestamptz;
  b public.bids;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;
  if a.assignment_date <> today then
    raise exception 'not_today' using errcode = 'P0001';
  end if;
  if a.status <> 'completed' then
    raise exception 'finish_wird_first' using errcode = 'P0001';
  end if;

  if p_idempotency_key is not null then
    select * into existing
    from public.bids
    where assignment_id = a.id
      and user_id = me
      and idempotency_key = p_idempotency_key;
    if existing.id is not null then
      return existing;
    end if;
  end if;

  select * into m
  from public.group_members
  where group_id = a.group_id and user_id = me;
  up := public.ensure_user_progress(me);
  floor_page := greatest(a.end_page, coalesce(m.personal_page_pointer, a.end_page));

  select array_agg(p order by p) into counted
  from (
    select distinct p
    from unnest(coalesce(p_pages, '{}'::integer[])) as p
    where p > floor_page and p between 1 and 604
      and not exists (
        select 1 from public.page_credits pc
        where pc.user_id = me and pc.cycle_id = up.cycle_id
          and pc.page = p
      )
  ) new_pages;
  n := coalesce(array_length(counted, 1), 0);
  if n < 1 then
    raise exception 'nothing_new' using errcode = 'P0001';
  end if;

  update public.bids
    set extra_pages = greatest(1, bid_end_page - counted[n]),
        bid_start_page = least(counted[n] + 1, 604),
        bid_end_page = least(greatest(counted[n] + 1, bid_end_page), 604),
        status = case
          when bid_end_page <= counted[n] then 'cancelled'
          else 'active'
        end,
        updated_at = now()
    where assignment_id = a.id
      and status = 'active'
      and bid_start_page <= counted[n];

  started := coalesce(p_started_at, now());
  if started < day_start then
    started := day_start;
  end if;
  if started > now() then
    started := now();
  end if;

  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status, started_at, completed_at,
    idempotency_key, updated_at
  )
  values (
    a.id, me, a.group_id, a.assignment_date, n,
    counted[1], counted[n], 'completed', started, now(),
    p_idempotency_key, now()
  )
  returning * into b;

  update public.group_members
    set personal_page_pointer = greatest(personal_page_pointer, counted[n])
    where group_id = a.group_id and user_id = me;

  insert into public.page_credits (
    user_id, cycle_id, page, day, group_id, credited_at
  )
  select me, up.cycle_id, p, a.assignment_date, a.group_id, b.completed_at
  from unnest(counted) as p
  where p between 1 and 604
  on conflict (user_id, cycle_id, page) do nothing;

  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at, cycle_id
  )
  select
    me, a.assignment_date, p, a.group_id, started, b.completed_at,
    up.cycle_id
  from unnest(counted) as p
  where p between 1 and 604
  on conflict (user_id, day, page, cycle_id) do nothing;

  perform public.recompute_day_points(a.group_id, a.assignment_date);
  perform public.enqueue_friend_bid(a.id, n);
  return b;
end;
$fn$;

create or replace function public.backfill_completion_pages(
  p_launch date default '2026-12-25'::date
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_launch date := coalesce(p_launch, date '2026-12-25');
  v_users integer := 0;
  v_days integer := 0;
  v_assign_missing integer := 0;
  v_bid_missing integer := 0;
  v_closed integer := 0;
  v_changed integer;
  v_today date := (now() at time zone 'Asia/Damascus')::date;
  r record;
  u uuid;
  v_summary jsonb;
begin
  drop table if exists pg_temp._ranking_backfill_affected;
  create temp table _ranking_backfill_affected (
    user_id uuid not null,
    day date not null,
    primary key (user_id, day)
  ) on commit drop;

  insert into _ranking_backfill_affected (user_id, day)
  select x.user_id, x.day
  from (
    select a.user_id, a.assignment_date as day
    from public.daily_assignments a
    where a.assignment_date >= v_launch and a.status = 'completed'
    union
    select b.user_id, b.day
    from public.bids b
    join public.daily_assignments a on a.id = b.assignment_id
    where b.day >= v_launch and b.status = 'completed'
      and a.status = 'completed'
    union
    select g.user_id, g.day
    from public.global_points_days g
    where g.day >= v_launch
  ) x
  on conflict do nothing;

  drop table if exists pg_temp._ranking_backfill_before;
  create temp table _ranking_backfill_before on commit drop as
  select
    a.user_id,
    a.day,
    coalesce(g.points, 0)::int as points,
    coalesce(g.pages, 0)::int as pages
  from _ranking_backfill_affected a
  left join public.global_points_days g
    on g.user_id = a.user_id and g.day = a.day;

  select count(*)::int into v_assign_missing
  from (
    select
      a.id,
      greatest(a.end_page - a.start_page + 1, 0) as expected,
      (
        select count(*)
        from public.page_reads pr
        where pr.user_id = a.user_id
          and pr.day = a.assignment_date
          and pr.page between a.start_page and a.end_page
      ) as have
    from public.daily_assignments a
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    where a.status = 'completed' and a.assignment_date >= v_launch
  ) x
  where x.have < x.expected;

  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at, cycle_id
  )
  select
    a.user_id,
    a.assignment_date,
    p.page,
    a.group_id,
    coalesce(a.completed_at, now()),
    coalesce(a.completed_at, now()),
    up.cycle_id
  from public.daily_assignments a
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
  join public.user_progress up on up.user_id = a.user_id
  cross join lateral generate_series(
    a.start_page, a.end_page
  ) as p(page)
  where a.status = 'completed'
    and a.assignment_date >= v_launch
    and a.end_page >= a.start_page
    and p.page between 1 and 604
  on conflict (user_id, day, page, cycle_id) do nothing;

  with completed_bids as (
    select
      b.id,
      b.user_id,
      b.day,
      b.group_id,
      b.bid_start_page,
      b.bid_end_page,
      b.extra_pages,
      (
        select count(*)
        from public.page_reads pr
        where pr.user_id = b.user_id
          and pr.day = b.day
          and pr.page between b.bid_start_page and b.bid_end_page
      ) as have
    from public.bids b
    join public.daily_assignments a
      on a.id = b.assignment_id and a.status = 'completed'
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    where b.status = 'completed' and b.day >= v_launch
  )
  select count(*)::int into v_bid_missing
  from completed_bids
  where have < extra_pages;

  with completed_bids as (
    select
      b.id,
      b.user_id,
      b.day,
      b.group_id,
      b.bid_start_page,
      b.bid_end_page,
      b.extra_pages,
      (
        select count(*)
        from public.page_reads pr
        where pr.user_id = b.user_id
          and pr.day = b.day
          and pr.page between b.bid_start_page and b.bid_end_page
      ) as have
    from public.bids b
    join public.daily_assignments a
      on a.id = b.assignment_id and a.status = 'completed'
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    where b.status = 'completed' and b.day >= v_launch
  ),
  need as (
    select id, user_id, day, group_id, bid_start_page, bid_end_page,
           greatest(extra_pages - have, 0) as need
    from completed_bids
    where have < extra_pages
  ),
  missing as (
    select
      n.id,
      n.user_id,
      n.day,
      n.group_id,
      p.page,
      row_number() over (partition by n.id order by p.page) as rn
    from need n
    cross join lateral generate_series(
      n.bid_start_page, n.bid_end_page
    ) as p(page)
    where not exists (
      select 1 from public.page_reads pr
      where pr.user_id = n.user_id
        and pr.day = n.day
        and pr.page = p.page
    )
  )
  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at, cycle_id
  )
  select m.user_id, m.day, m.page, m.group_id, now(), now(), up.cycle_id
  from missing m
  join need n on n.id = m.id and m.rn <= n.need
  join public.user_progress up on up.user_id = m.user_id
  on conflict (user_id, day, page, cycle_id) do nothing;

  for r in
    select user_id, day from _ranking_backfill_affected
    order by day, user_id
  loop
    perform public.recompute_user_day(r.user_id, r.day);
  end loop;

  select count(*)::int, count(distinct a.user_id)::int
    into v_days, v_users
  from _ranking_backfill_affected a
  join _ranking_backfill_before b
    on b.user_id = a.user_id and b.day = a.day
  left join public.global_points_days g
    on g.user_id = a.user_id and g.day = a.day
  where coalesce(g.points, 0) <> b.points
     or coalesce(g.pages, 0) <> b.pages;

  for u in
    select distinct user_id from _ranking_backfill_affected
  loop
    perform public.refresh_global_total_for(u);
    perform public.sync_global_totals_counters(u);
    perform public.evaluate_user_badges(u);
  end loop;
  perform public.evaluate_leader_badge();

  for r in
    select distinct day from _ranking_backfill_affected
    where day < v_today
    order by day
  loop
    perform public.snapshot_ranking_places(r.day);
  end loop;

  for r in
    select sc.kind, sc.season_key, sc.start_day, sc.end_day
    from public.season_closures sc
    where sc.start_day is not null
      and sc.end_day >= v_launch
      and exists (
        select 1 from _ranking_backfill_affected a
        where a.day between sc.start_day and sc.end_day
      )
    order by sc.end_day, sc.kind
  loop
    v_changed := public.reconcile_season_badges(
      r.kind, r.season_key, r.start_day, r.end_day
    );
    if v_changed > 0 then
      v_closed := v_closed + 1;
    end if;
  end loop;

  v_summary := jsonb_build_object(
    'launch_day', v_launch,
    'users_fixed', v_users,
    'days_fixed', v_days,
    'assignments_backfilled', v_assign_missing,
    'bids_backfilled', v_bid_missing,
    'closed_seasons_reconciled', v_closed
  );

  insert into public.ranking_backfill_log (
    launch_day, users_fixed, days_fixed, assignments_backfilled,
    bids_backfilled, closed_seasons_reconciled, details
  )
  values (
    v_launch, v_users, v_days, v_assign_missing, v_bid_missing, v_closed,
    v_summary
  );

  return v_summary;
end;
$fn$;

create or replace function public.group_preview_by_code(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  code text := upper(btrim(coalesce(p_code, '')));
  grp public.groups;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if code !~ '^[A-Z0-9]{4}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  select * into grp
  from public.groups g
  where g.invite_code = code and g.status = 'active';
  if grp.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  return jsonb_build_object(
    'ok', true,
    'group_id', grp.id,
    'name', grp.name,
    'type', grp.type,
    'join_policy', grp.join_policy,
    'is_member', exists (
      select 1 from public.group_members m
      where m.group_id = grp.id and m.user_id = me and not m.is_banned
    )
  );
end;
$fn$;

revoke all on function public.group_preview_by_code(text)
  from public, anon;
grant execute on function public.group_preview_by_code(text)
  to authenticated;

-- ===========================================================================
-- 5. One-time migration of existing multi-group users
-- ===========================================================================
create or replace function public.migrate_to_one_group()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  rec record;
  r record;
  kept uuid;
  kept_name text;
  progress_row public.user_progress;
  result jsonb;
  migrated integer := 0;
  memberships_removed integer := 0;
  groups_deleted integer := 0;
  admin_transfers integer := 0;
  groups_involved integer := 0;
  today date := (now() at time zone 'Asia/Damascus')::date;
  multi_users uuid[];
begin
  select coalesce(array_agg(x.user_id), '{}'::uuid[])
    into multi_users
  from (
    select m.user_id
    from public.group_members m
    join public.groups g on g.id = m.group_id
    where not m.is_banned
    group by m.user_id
    having count(*) > 1
  ) x;

  select count(distinct m.group_id) into groups_involved
  from public.group_members m
  where m.user_id = any(multi_users) and not m.is_banned;

  for rec in
    select distinct m.user_id
    from public.group_members m
    where m.user_id = any(multi_users) and not m.is_banned
  loop
    -- Last group in which he finished his wird (latest completion), else the
    -- oldest active group he joined.
    select m.group_id into kept
    from public.group_members m
    join public.groups g on g.id = m.group_id
    where m.user_id = rec.user_id and not m.is_banned
      and g.status = 'active'
      and exists (
        select 1 from public.daily_assignments a
        where a.group_id = m.group_id and a.user_id = rec.user_id
          and a.status = 'completed'
      )
    order by (
      select max(coalesce(a.completed_at, a.assignment_date::timestamptz))
      from public.daily_assignments a
      where a.group_id = m.group_id and a.user_id = rec.user_id
        and a.status = 'completed'
    ) desc, m.joined_at desc, m.group_id
    limit 1;

    if kept is null then
      select m.group_id into kept
      from public.group_members m
      join public.groups g on g.id = m.group_id
      where m.user_id = rec.user_id and not m.is_banned
        and g.status = 'active'
      order by m.joined_at asc, m.group_id
      limit 1;
    end if;

    -- If there is no active group at all, keep the oldest membership row
    -- (finished history) so no progress is attached to nothing.
    if kept is null then
      select m.group_id into kept
      from public.group_members m
      where m.user_id = rec.user_id and not m.is_banned
      order by m.joined_at asc, m.group_id
      limit 1;
    end if;

    for r in
      select m.group_id
      from public.group_members m
      where m.user_id = rec.user_id and not m.is_banned
        and m.group_id <> kept
    loop
      result := public.leave_group_internal(rec.user_id, r.group_id, null, false);
      if coalesce((result ->> 'left')::boolean, false) then
        memberships_removed := memberships_removed + 1;
      end if;
      if coalesce((result ->> 'deleted')::boolean, false) then
        groups_deleted := groups_deleted + 1;
      end if;
      if coalesce((result ->> 'transferred')::boolean, false) then
        admin_transfers := admin_transfers + 1;
      end if;
    end loop;

    select * into progress_row from public.ensure_user_progress(rec.user_id);
    update public.group_members
      set personal_page_pointer = progress_row.page_pointer,
          personal_streak = progress_row.personal_streak
      where group_id = kept and user_id = rec.user_id;
    update public.streaks
      set personal_streak = progress_row.personal_streak
      where group_id = kept and user_id = rec.user_id;

    select name into kept_name from public.groups where id = kept;
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    values (
      rec.user_id, kept, 'group_migrated',
      'group_migrated:' || rec.user_id,
      today,
      jsonb_build_object('group', kept_name)
    )
    on conflict (dedupe_key) do nothing;

    migrated := migrated + 1;
  end loop;

  -- Existing users with only one membership may still have an old finished
  -- group row; keep their progress row in step.
  update public.user_progress upr
     set page_pointer = greatest(upr.page_pointer, m.personal_page_pointer),
         personal_streak = greatest(upr.personal_streak, m.personal_streak),
         updated_at = now()
    from public.group_members m
   where m.user_id = upr.user_id and not m.is_banned;

  return jsonb_build_object(
    'users_migrated', migrated,
    'groups_involved', groups_involved,
    'memberships_removed', memberships_removed,
    'groups_deleted', groups_deleted,
    'admin_transfers', admin_transfers,
    'manual_review', '[]'::jsonb
  );
end;
$fn$;

revoke all on function public.migrate_to_one_group()
  from public, anon, authenticated;

-- Run the migration once now, then enforce the one-active-group rule at the
-- database level so no API path can create a second membership.
select public.migrate_to_one_group();

create unique index if not exists group_members_one_active_per_user_idx
  on public.group_members (user_id)
  where not is_banned;
