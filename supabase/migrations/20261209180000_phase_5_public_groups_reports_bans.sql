-- Phase 5 — public groups, reporting, banning, advanced admin, and the
-- code-attempt limit (PRD §6.2–§6.5, §13, §15.5, §16.7, §16.12, §16.13).
--
-- Everything here is a SECURITY DEFINER RPC: the client still has no write path
-- to `groups`, `group_members` or the new tables. `reports`, `code_attempts`,
-- `app_admins`, `blocked_users` and `blocked_ips` are RLS-on, policy-free and
-- revoked from `anon`/`authenticated` (the Phase 1.8 default privileges already
-- make new tables private; the explicit revoke keeps that true if the default
-- ever changes).

-- ===========================================================================
-- 1. Notification kinds for memberships and reports (§12.2, §13)
-- ===========================================================================
alter table public.notifications_log
  drop constraint notifications_log_type_check;

alter table public.notifications_log
  add constraint notifications_log_type_check check (
    type in (
      'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
      'friend_bid', 'winner', 'group_frozen', 'freeze_available', 'nudge',
      'member_joined', 'member_left', 'member_kicked', 'member_banned',
      'report_received'
    )
  );

-- ===========================================================================
-- 2. New tables
-- ===========================================================================

-- A report is a member flagging another member; it never acts by itself
-- (§13.1). `escalated` moves it from the group admin to the app admin.
create table public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles (id) on delete cascade,
  reported_id uuid not null references public.profiles (id) on delete cascade,
  group_id uuid references public.groups (id) on delete cascade,
  reason text not null check (char_length(btrim(reason)) between 2 and 60),
  details text check (details is null or char_length(details) <= 500),
  status text not null default 'open'
    check (status in ('open', 'reviewed', 'actioned', 'escalated', 'dismissed')),
  created_at timestamptz not null default now(),
  reviewed_by uuid references public.profiles (id) on delete set null,
  reviewed_at timestamptz,
  constraint reports_not_self check (reporter_id <> reported_id)
);

create index reports_group_open_idx
  on public.reports (group_id, status, created_at desc);
create index reports_escalated_idx
  on public.reports (created_at desc) where status = 'escalated';
create index reports_reporter_idx
  on public.reports (reporter_id, created_at desc);

-- Wrong invite codes, for the "more than 10 in an hour" pause (§15.5).
create table public.code_attempts (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  attempted_at timestamptz not null default now()
);

create index code_attempts_user_idx
  on public.code_attempts (user_id, attempted_at desc);

-- Who may act as the app admin (§2.3) is `profiles.is_app_admin`, which Phase
-- 1.5 already added and uses for the usage alerts. Phase 5 reuses that column
-- instead of inventing a second source of truth; only the owner sets it.

-- A full app-wide ban (§13.3). The account keeps its history but can no longer
-- create or join a group.
create table public.blocked_users (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  reason text,
  blocked_by uuid references public.profiles (id) on delete set null,
  blocked_at timestamptz not null default now()
);

-- IP bans are enforced by the Edge Functions (they see the request IP); the
-- table is here so the decision and its reason live with the rest of the data.
create table public.blocked_ips (
  ip text primary key check (char_length(ip) between 3 and 45),
  reason text,
  blocked_by uuid references public.profiles (id) on delete set null,
  blocked_at timestamptz not null default now()
);

alter table public.reports enable row level security;
alter table public.code_attempts enable row level security;
alter table public.blocked_users enable row level security;
alter table public.blocked_ips enable row level security;

revoke all on public.reports, public.code_attempts, public.blocked_users,
  public.blocked_ips from anon, authenticated;

-- ===========================================================================
-- 3. Helpers
-- ===========================================================================

-- A banned member is a tombstone row: it records that they may not come back,
-- but it is not a membership. Excluding banned rows here is what makes the
-- whole read surface (RLS, the leaderboard, the daily job) ignore them.
create or replace function public.is_group_member(gid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select exists (
    select 1 from public.group_members m
    where m.group_id = gid and m.user_id = (select auth.uid())
      and not m.is_banned
  );
$fn$;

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
      and m.role = 'admin' and not m.is_banned
  );
$fn$;

create or replace function public.is_app_admin(p_user uuid default auth.uid())
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select coalesce(
    (select p.is_app_admin from public.profiles p where p.id = p_user),
    false
  );
$fn$;

create or replace function public.is_blocked(p_user uuid default auth.uid())
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select exists (
    select 1 from public.blocked_users b where b.user_id = p_user
  );
$fn$;

create or replace function public.is_ip_blocked(p_ip text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select exists (
    select 1 from public.blocked_ips b where b.ip = p_ip
  );
$fn$;

-- ===========================================================================
-- 4. Joining: one shared core, three entry points (§6.2, §6.3)
-- ===========================================================================
create or replace function public.record_code_attempt(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.code_attempts (user_id) values (p_user);
  -- Keep the table small on the free tier: an hour is all the rule needs.
  delete from public.code_attempts
    where user_id = p_user and attempted_at < now() - interval '1 day';
end;
$fn$;

create or replace function public.join_group_core(p_group uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  grp public.groups;
  member_count int;
  member_of int;
  start_pg int;
  end_pg int;
  syria_today date := (now() at time zone 'Asia/Damascus')::date;
  my_name text;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if public.is_blocked(me) then
    raise exception 'account_blocked' using errcode = 'P0001';
  end if;

  select * into grp
  from public.groups g
  where g.id = p_group and g.status = 'active'
  for update;
  if grp.id is null then
    raise exception 'invalid_group' using errcode = 'P0001';
  end if;

  -- A ban survives a code change and the public list (§13.2).
  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = me and m.is_banned
  ) then
    raise exception 'banned' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = me
  ) then
    return grp;  -- already a member: idempotent
  end if;

  perform public.ensure_profile(me);

  select count(*) into member_count
  from public.group_members m
  where m.group_id = grp.id and not m.is_banned;
  if member_count >= 10 then
    raise exception 'group_full' using errcode = 'P0001';
  end if;

  select count(*) into member_of
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = me and m.role = 'member' and g.status = 'active'
    and not m.is_banned;
  if member_of >= 5 then
    raise exception 'too_many_groups' using errcode = 'P0001';
  end if;

  start_pg := grp.current_group_page + 1;
  end_pg := least(start_pg + grp.pages_per_day - 1, 604);

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (grp.id, me, 'member', grp.current_group_page, 0);

  insert into public.streaks (user_id, group_id)
  values (me, grp.id)
  on conflict do nothing;

  if start_pg <= 604 then
    insert into public.daily_assignments (
      group_id, user_id, assignment_date, start_page, end_page
    )
    values (grp.id, me, syria_today, start_pg, end_pg)
    on conflict (group_id, user_id, assignment_date) do nothing;
  end if;

  select display_name into my_name from public.profiles where id = me;
  insert into public.notifications_log (user_id, group_id, type, dedupe_key, day, data)
  select
    m.user_id, grp.id, 'member_joined',
    'member_joined:' || grp.id || ':' || me || ':' || m.user_id,
    syria_today,
    jsonb_build_object('name', my_name, 'group', grp.name)
  from public.group_members m
  where m.group_id = grp.id and m.user_id <> me and not m.is_banned
  on conflict (dedupe_key) do nothing;

  return grp;
end;
$fn$;

-- Code entry, with the hourly pause (§15.5): a wrong code is counted, and the
-- eleventh attempt inside an hour is refused until the hour passes.
--
-- This function returns a status instead of raising, and that is deliberate.
-- A PL/pgSQL exception rolls back everything the call wrote, so an attempt row
-- inserted just before a `raise` would vanish with the failed transaction and
-- the counter would never reach ten — the limit would be silently useless.
-- Recording the attempt and *returning* the error keeps the row committed.
--
-- The return type therefore had to change, which means drop-then-create.
drop function if exists public.join_group_by_code(text);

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
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  -- Paused after ten wrong codes in an hour; nothing is recorded while paused.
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

  begin
    grp := public.join_group_core(grp.id);
  exception when others then
    -- The join rolled back on its own (group full, banned, blocked account,
    -- too many groups); the attempt row above is already committed.
    return jsonb_build_object('ok', false, 'error', sqlerrm);
  end;

  return jsonb_build_object(
    'ok', true, 'group_id', grp.id, 'name', grp.name, 'type', grp.type
  );
end;
$fn$;

-- A public group is joined without a code, straight from the list (§6.2).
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
  where g.id = p_group and g.status = 'active' and g.type = 'public';
  if grp.id is null then
    raise exception 'not_public' using errcode = 'P0001';
  end if;
  return public.join_group_core(grp.id);
end;
$fn$;

-- The discovery list. SECURITY DEFINER because RLS hides groups you are not in
-- yet; it exposes only what the list screen needs — never the invite code.
create or replace function public.public_groups_list(
  p_limit int default 30,
  p_offset int default 0
)
returns table (
  id uuid,
  name text,
  pages_per_day int,
  member_count int,
  admin_name text,
  admin_avatar_url text,
  created_at timestamptz,
  is_member boolean,
  is_full boolean
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select
    g.id,
    g.name,
    g.pages_per_day,
    (select count(*) from public.group_members m
      where m.group_id = g.id and not m.is_banned)::int,
    p.display_name,
    p.avatar_url,
    g.created_at,
    exists (
      select 1 from public.group_members m
      where m.group_id = g.id and m.user_id = (select auth.uid())
        and not m.is_banned
    ),
    (select count(*) from public.group_members m
      where m.group_id = g.id and not m.is_banned) >= 10
  from public.groups g
  left join public.profiles p on p.id = g.admin_id
  where g.status = 'active'
    and g.type = 'public'
    and not exists (
      select 1 from public.group_members m
      where m.group_id = g.id and m.user_id = (select auth.uid())
        and m.is_banned
    )
  order by g.created_at desc, g.id
  limit least(greatest(coalesce(p_limit, 30), 1), 50)
  offset greatest(coalesce(p_offset, 0), 0);
$fn$;

-- ===========================================================================
-- 5. Creating a group with a type, and converting it (§6.1, §6.3)
-- ===========================================================================
drop function if exists public.create_group(text, int);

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
    name, type, invite_code, pages_per_day, current_group_page, admin_id, status
  )
  values (btrim(p_name), p_type, new_code, p_pages_per_day, 0, me, 'active')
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

-- Public <-> private keeps the current members (§6.3, §16.13).
create or replace function public.set_group_type(p_group uuid, p_type text)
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
  if p_type is null or p_type not in ('private', 'public') then
    raise exception 'invalid_type' using errcode = '22023';
  end if;

  update public.groups
    set type = p_type
    where id = p_group and status = 'active'
    returning * into updated;

  if updated.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;
  return updated;
end;
$fn$;

-- ===========================================================================
-- 6. Reporting (§13.1)
-- ===========================================================================
create or replace function public.report_member(
  p_group uuid,
  p_reported uuid,
  p_reason text,
  p_details text default null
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
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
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

  insert into public.reports (reporter_id, reported_id, group_id, reason, details)
  values (me, p_reported, p_group, btrim(p_reason), nullif(btrim(p_details), ''))
  returning * into created;

  return created;
end;
$fn$;

-- A group admin sees their group's reports; the app admin sees any group.
create or replace function public.group_reports(
  p_group uuid,
  p_status text default 'open'
)
returns table (
  id uuid,
  reporter_id uuid,
  reporter_name text,
  reported_id uuid,
  reported_name text,
  reason text,
  details text,
  status text,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not public.is_group_admin(p_group) and not public.is_app_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  return query
  select
    r.id, r.reporter_id, rp.display_name, r.reported_id, pd.display_name,
    r.reason, r.details, r.status, r.created_at
  from public.reports r
  join public.profiles rp on rp.id = r.reporter_id
  join public.profiles pd on pd.id = r.reported_id
  where r.group_id = p_group
    and (p_status is null or r.status = p_status)
  order by r.created_at desc
  limit 100;
end;
$fn$;

-- `escalated` hands a report to the app admin (§2.3, §13.3).
create or replace function public.review_report(p_report uuid, p_status text)
returns public.reports
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  updated public.reports;
  grp_name text;
  escalated boolean := false;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_status is null
     or p_status not in ('open', 'reviewed', 'actioned', 'escalated', 'dismissed') then
    raise exception 'invalid_status' using errcode = '22023';
  end if;

  select r.* into updated from public.reports r where r.id = p_report for update;
  if updated.id is null then
    raise exception 'report_not_found' using errcode = 'P0001';
  end if;
  if not public.is_app_admin(me)
     and not (updated.group_id is not null
              and public.is_group_admin(updated.group_id)) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  escalated := p_status = 'escalated';

  update public.reports
    set status = p_status, reviewed_by = me, reviewed_at = now()
    where id = p_report
    returning * into updated;

  if escalated then
    select name into grp_name from public.groups where id = updated.group_id;
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    select
      pa.id, updated.group_id, 'report_received',
      'report_escalated:' || updated.id || ':' || pa.id,
      (now() at time zone 'Asia/Damascus')::date,
      jsonb_build_object(
        'group', grp_name,
        'reason', updated.reason,
        'escalated', true
      )
    from public.profiles pa
    where pa.is_app_admin
    on conflict (dedupe_key) do nothing;
  end if;

  return updated;
end;
$fn$;

-- ===========================================================================
-- 7. Advanced admin inside a group (§6.5, §16.7)
-- ===========================================================================

-- Remove a member. They may rejoin with a live code, so this is not a ban.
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

-- Ban a member: the row stays as a tombstone and blocks any return (§13.2).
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

create or replace function public.unban_member(p_group uuid, p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  member_count int;
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = p_user and m.is_banned
  ) then
    raise exception 'target_not_banned' using errcode = 'P0001';
  end if;

  select count(*) into member_count
  from public.group_members m
  where m.group_id = p_group and not m.is_banned;
  if member_count >= 10 then
    raise exception 'group_full' using errcode = 'P0001';
  end if;

  update public.group_members
    set is_banned = false
    where group_id = p_group and user_id = p_user;
end;
$fn$;

-- Leaving tells the rest of the group (§12.2). Same rules as before: the last
-- member dissolves the group, and an admin without a successor hands the group
-- to the oldest member (§6.5, §16.8).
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
  successor uuid;
  remaining integer;
  grp_name text;
  my_name text;
  today date := (now() at time zone 'Asia/Damascus')::date;
  stamp text := to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS');
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = me
  ) then
    raise exception 'not_member' using errcode = 'P0001';
  end if;

  select name into grp_name from public.groups where id = p_group;
  select display_name into my_name from public.profiles where id = me;

  -- A pending wird for today must not become a "miss" for the group (§6.6).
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

  -- Nobody is left: delete the group and everything it owns.
  if remaining = 0 then
    delete from public.groups where id = p_group;
    return;
  end if;

  insert into public.notifications_log (user_id, group_id, type, dedupe_key, day, data)
  select
    m.user_id, p_group, 'member_left',
    'member_left:' || p_group || ':' || me || ':' || stamp || ':' || m.user_id,
    today,
    jsonb_build_object('name', my_name, 'group', grp_name)
  from public.group_members m
  where m.group_id = p_group and m.user_id <> me and not m.is_banned
  on conflict (dedupe_key) do nothing;

  if exists (
    select 1 from public.groups g where g.id = p_group and g.admin_id = me
  ) then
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
    end if;
  end if;
end;
$fn$;

-- ===========================================================================
-- 8. App admin: account bans, IP bans, escalated reports (§13.3, §2.3)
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

  -- Leave no live membership behind: every group treats them as banned.
  update public.group_members
    set is_banned = true
    where user_id = p_user and not is_banned;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where user_id = p_user and status = 'active';

  delete from public.daily_assignments
    where user_id = p_user and assignment_date = today and status = 'pending';
end;
$fn$;

create or replace function public.admin_unban_user(p_user uuid)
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
  if not public.is_app_admin(me) then
    raise exception 'not_app_admin' using errcode = '42501';
  end if;

  delete from public.blocked_users where user_id = p_user;
  -- Group bans are the group admin's decision; a lifted app ban does not
  -- silently undo them.
end;
$fn$;

create or replace function public.admin_ban_ip(
  p_ip text,
  p_reason text default null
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
  if not public.is_app_admin(me) then
    raise exception 'not_app_admin' using errcode = '42501';
  end if;
  if p_ip is null or char_length(btrim(p_ip)) not between 3 and 45 then
    raise exception 'invalid_ip' using errcode = '22023';
  end if;

  insert into public.blocked_ips (ip, reason, blocked_by)
  values (btrim(p_ip), p_reason, me)
  on conflict (ip) do update
    set reason = excluded.reason,
        blocked_by = excluded.blocked_by,
        blocked_at = now();
end;
$fn$;

create or replace function public.admin_unban_ip(p_ip text)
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
  if not public.is_app_admin(me) then
    raise exception 'not_app_admin' using errcode = '42501';
  end if;
  delete from public.blocked_ips where ip = btrim(p_ip);
end;
$fn$;

-- The app admin's queue: escalated reports across every group.
create or replace function public.admin_reports(p_status text default 'escalated')
returns table (
  id uuid,
  reporter_id uuid,
  reporter_name text,
  reported_id uuid,
  reported_name text,
  group_id uuid,
  group_name text,
  reason text,
  details text,
  status text,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not public.is_app_admin() then
    raise exception 'not_app_admin' using errcode = '42501';
  end if;

  return query
  select
    r.id, r.reporter_id, rp.display_name, r.reported_id, pd.display_name,
    r.group_id, g.name, r.reason, r.details, r.status, r.created_at
  from public.reports r
  join public.profiles rp on rp.id = r.reporter_id
  join public.profiles pd on pd.id = r.reported_id
  left join public.groups g on g.id = r.group_id
  where p_status is null or r.status = p_status
  order by r.created_at desc
  limit 200;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Who is the app admin? `profiles.is_app_admin`, set by the owner (Phase 1.5).
-- This read RPC just lets the client show the panel without reading the column
-- of a profile it may not be allowed to see.
-- ---------------------------------------------------------------------------
create or replace function public.my_app_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select public.is_app_admin((select auth.uid()));
$fn$;

-- ===========================================================================
-- 9. Function privileges
-- ===========================================================================
-- Identity sequences created after Phase 1.8 slipped past that migration's
-- default-privilege revoke (it was set for a different owner role), so `anon`
-- and `authenticated` still held USAGE on them. USAGE on a sequence is not a
-- data leak — RLS and the table grants still deny the read — but the trust
-- surface is meant to be exact, so heal it here for every sequence in `public`
-- and for the ones a later migration creates.
revoke all on all sequences in schema public from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon;
alter default privileges in schema public revoke all on sequences
  from authenticated;

revoke all on function public.record_code_attempt(uuid) from public;
revoke all on function public.join_group_core(uuid) from public;
revoke all on function public.is_app_admin(uuid) from public;
revoke all on function public.is_blocked(uuid) from public;
revoke all on function public.is_ip_blocked(text) from public;

revoke all on function public.join_group_by_code(text) from public;
revoke all on function public.join_public_group(uuid) from public;
revoke all on function public.public_groups_list(int, int) from public;
revoke all on function public.create_group(text, int, text) from public;
revoke all on function public.set_group_type(uuid, text) from public;
revoke all on function public.report_member(uuid, uuid, text, text) from public;
revoke all on function public.group_reports(uuid, text) from public;
revoke all on function public.review_report(uuid, text) from public;
revoke all on function public.kick_member(uuid, uuid) from public;
revoke all on function public.ban_member(uuid, uuid, text) from public;
revoke all on function public.unban_member(uuid, uuid) from public;
revoke all on function public.admin_ban_user(uuid, text) from public;
revoke all on function public.admin_unban_user(uuid) from public;
revoke all on function public.admin_ban_ip(text, text) from public;
revoke all on function public.admin_unban_ip(text) from public;
revoke all on function public.admin_reports(text) from public;
revoke all on function public.my_app_admin() from public;
revoke all on function public.leave_group(uuid, uuid) from public;

grant execute on function public.is_app_admin(uuid) to authenticated;
grant execute on function public.join_group_by_code(text) to authenticated;
grant execute on function public.join_public_group(uuid) to authenticated;
grant execute on function public.public_groups_list(int, int) to authenticated;
grant execute on function public.create_group(text, int, text) to authenticated;
grant execute on function public.set_group_type(uuid, text) to authenticated;
grant execute on function public.report_member(uuid, uuid, text, text) to authenticated;
grant execute on function public.group_reports(uuid, text) to authenticated;
grant execute on function public.review_report(uuid, text) to authenticated;
grant execute on function public.kick_member(uuid, uuid) to authenticated;
grant execute on function public.ban_member(uuid, uuid, text) to authenticated;
grant execute on function public.unban_member(uuid, uuid) to authenticated;
grant execute on function public.admin_ban_user(uuid, text) to authenticated;
grant execute on function public.admin_unban_user(uuid) to authenticated;
grant execute on function public.admin_ban_ip(text, text) to authenticated;
grant execute on function public.admin_unban_ip(text) to authenticated;
grant execute on function public.admin_reports(text) to authenticated;
grant execute on function public.my_app_admin() to authenticated;
grant execute on function public.leave_group(uuid, uuid) to authenticated;