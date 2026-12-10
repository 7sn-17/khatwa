-- Stage D hardening — the app-admin flag, the guards, and the audit trail.
--
-- The app admin's whole surface is the member-limit panel, so this migration is
-- the one place the privileged path is locked down:
--
--   * `profiles.is_app_admin` can never be set or flipped from a client. The
--     clients hold column-level UPDATE on `display_name` / `avatar_url` only
--     (phase 1.7), and a trigger now refuses a change to the flag unless the
--     statement runs as a privileged role — belt and braces, so a future grant
--     mistake cannot quietly hand the panel away.
--   * every app-admin RPC refuses a non-admin on its first line, with
--     `forbidden` (SQLSTATE 42501). `my_app_admin` is the one exception: it is
--     the "am I the admin?" read, so it answers `false` instead of raising.
--   * `group_reports` loses its app-admin bypass. A report never leaves its
--     group (AGENTS.md), and the app admin's panel shows limit requests only —
--     an app admin who does not administer the group has no business reading
--     its reports.
--   * every decision is appended to `app_admin_actions` (insert-only), so an
--     approval or a rejection leaves a trail that says who, what and when.
--   * the app admin can read **one group's** request history with the same
--     small RPC (one indexed read, loaded only when a card is opened).
--
-- The admin account itself is promoted from the platform console, never from a
-- client and never from this file — a fresh install must not silently make
-- anybody an admin. The exact statement, run with the service role, is:
--
--   update public.profiles p
--      set is_app_admin = true
--     from auth.users u
--    where u.id = p.id
--      and lower(u.email) = '<the owner's Google address>';
--
-- `auth.users.email` is unique, so that touches exactly one row; see
-- docs/SETUP.md (the app admin) for the documented path.

-- ---------------------------------------------------------------------------
-- 1. The flag is protected by a trigger, not only by the grants.
-- ---------------------------------------------------------------------------
-- SECURITY INVOKER on purpose: inside a SECURITY DEFINER function
-- `current_user` is the definer (postgres) and the guard would always pass, so
-- the trigger has to see the caller's effective role. It fires only when
-- `is_app_admin` is named in the UPDATE's column list, so an ordinary profile
-- save (display name, avatar) never pays for it.
create or replace function public.protect_app_admin_flag()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $fn$
begin
  if new.is_app_admin is distinct from old.is_app_admin
     and current_user not in ('postgres', 'supabase_admin', 'service_role') then
    raise exception 'is_app_admin_protected' using errcode = '42501';
  end if;
  return new;
end;
$fn$;

revoke all on function public.protect_app_admin_flag()
  from public, anon, authenticated;

drop trigger if exists profiles_protect_app_admin on public.profiles;
create trigger profiles_protect_app_admin
  before update of is_app_admin on public.profiles
  for each row execute function public.protect_app_admin_flag();

-- ---------------------------------------------------------------------------
-- 2. Every app-admin RPC refuses a non-admin with `forbidden`.
-- ---------------------------------------------------------------------------
-- The guard is the first statement of each body, so no later check or write can
-- run for a caller who is not the app admin.

-- `create or replace` cannot change an argument list: it would leave the old
-- forms behind as overloads, and a call that passes only `p_status` would then
-- be ambiguous for PostgREST. So the older forms are dropped explicitly (their
-- grants go with them).
drop function if exists public.admin_member_limit_requests(text);
drop function if exists public.admin_member_limit_requests(text, uuid);

create or replace function public.admin_member_limit_requests(
  p_status text default 'pending',
  p_group uuid default null,
  p_exclude uuid default null
)
returns table (
  id uuid,
  group_id uuid,
  group_name text,
  admin_name text,
  current_limit integer,
  requested_limit integer,
  reason text,
  created_at timestamptz,
  status text,
  approved_limit integer,
  message text,
  minutes_ago integer,
  day_offset integer
)
language plpgsql
stable security definer
set search_path = ''
as $fn$
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  -- One read for the queue (`p_group` null, oldest waiting first) and one for a
  -- single group's history (`p_group` set) — both served by the same indexes.
  return query
  select r.id, r.group_id, g.name, p.display_name,
         r.current_limit, r.requested_limit, r.reason, r.created_at,
         r.status, r.approved_limit, r.message,
         greatest(0, (extract(epoch from (
           (now() at time zone 'Asia/Damascus')
             - (r.created_at at time zone 'Asia/Damascus')
         )) / 60)::int),
         ((now() at time zone 'Asia/Damascus')::date
           - (r.created_at at time zone 'Asia/Damascus')::date)
  from public.member_limit_requests r
  join public.groups g on g.id = r.group_id
  join public.profiles p on p.id = r.requested_by
  where (p_status is null or r.status = p_status)
    and (p_group is null or r.group_id = p_group)
    -- The history read passes the card's own request id, so the panel never
    -- filters the list on the client.
    and (p_exclude is null or r.id <> p_exclude)
  order by r.created_at asc
  limit 100;
end;
$fn$;

revoke all on function public.admin_member_limit_requests(text, uuid, uuid)
  from public, anon;
grant execute on function public.admin_member_limit_requests(text, uuid, uuid)
  to authenticated;

create or replace function public.admin_ban_user(p_user uuid, p_reason text default null)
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
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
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

create or replace function public.admin_unban_user(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  delete from public.blocked_users where user_id = p_user;
  -- Group bans are the group admin's decision; a lifted app ban does not
  -- silently undo them.
end;
$fn$;

create or replace function public.admin_ban_ip(p_ip text, p_reason text default null)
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
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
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
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  delete from public.blocked_ips where ip = btrim(p_ip);
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 3. A report stays inside its group — no app-admin bypass on the read.
-- ---------------------------------------------------------------------------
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
  created_at timestamptz,
  minutes_ago integer,
  day_offset integer
)
language plpgsql
stable security definer
set search_path = ''
as $fn$
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return query
  select r.id, r.reporter_id, rp.display_name, r.reported_id, pd.display_name,
         r.reason, r.details, r.status, r.created_at,
         greatest(0, (extract(epoch from ((now() at time zone 'Asia/Damascus')
           - (r.created_at at time zone 'Asia/Damascus'))) / 60)::int),
         ((now() at time zone 'Asia/Damascus')::date
           - (r.created_at at time zone 'Asia/Damascus')::date)
  from public.reports r
  join public.profiles rp on rp.id = r.reporter_id
  join public.profiles pd on pd.id = r.reported_id
  where r.group_id = p_group and (p_status is null or r.status = p_status)
  order by r.created_at desc limit 100;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 4. The audit trail: one row per app-admin decision, insert-only.
-- ---------------------------------------------------------------------------
create table if not exists public.app_admin_actions (
  id uuid primary key default gen_random_uuid(),
  -- Kept, not cascaded: the trail survives the account it names.
  admin_id uuid references public.profiles(id) on delete set null,
  action text not null
    check (action in ('limit_approved', 'limit_rejected')),
  -- The member_limit_requests row the action settled (no foreign key: the trail
  -- is self-contained and must outlive whatever it points at).
  target uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

alter table public.app_admin_actions enable row level security;
revoke all on table public.app_admin_actions from public, anon, authenticated;

-- Append-only by construction: the trail can be written, never rewritten.
create or replace function public.app_admin_actions_are_append_only()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $fn$
begin
  if current_user not in ('postgres', 'supabase_admin', 'service_role') then
    raise exception 'audit_is_append_only' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$fn$;

revoke all on function public.app_admin_actions_are_append_only()
  from public, anon, authenticated;

drop trigger if exists app_admin_actions_append_only
  on public.app_admin_actions;
create trigger app_admin_actions_append_only
  before update or delete on public.app_admin_actions
  for each row execute function public.app_admin_actions_are_append_only();

-- ---------------------------------------------------------------------------
-- 5. The decision: guard, cap write, notification, and the audit row.
-- ---------------------------------------------------------------------------
create or replace function public.review_member_limit_request(
  p_request uuid,
  p_status text,
  p_final_limit integer default null,
  p_message text default null
)
returns public.member_limit_requests
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  req public.member_limit_requests;
  final integer;
  grp_name text;
  clean_message text := nullif(btrim(coalesce(p_message, '')), '');
  note text;
  kind text;
  payload jsonb;
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_status not in ('approved', 'rejected') then
    raise exception 'invalid_status' using errcode = '22023';
  end if;

  select * into req
  from public.member_limit_requests
  where id = p_request
  for update;
  if req.id is null then
    raise exception 'request_not_found' using errcode = 'P0001';
  end if;
  if req.status <> 'pending' then
    raise exception 'request_not_pending' using errcode = 'P0001';
  end if;

  -- One note, collapsed and trimmed, or none.
  if clean_message is not null then
    note := nullif(btrim(regexp_replace(
      regexp_replace(clean_message, '[[:cntrl:]]+', ' ', 'g'),
      '[[:space:]]+', ' ', 'g'
    )), '');
  end if;
  if note is not null and char_length(note) > 280 then
    raise exception 'message_too_long' using errcode = '22023';
  end if;

  select name into grp_name from public.groups where id = req.group_id;

  if p_status = 'approved' then
    final := coalesce(p_final_limit, req.requested_limit);
    if final not between 2 and 50 then
      raise exception 'invalid_limit' using errcode = '22023';
    end if;

    update public.groups
      set max_members = final
      where id = req.group_id;

    kind := 'member_limit_approved';
    payload := jsonb_build_object(
      'group', coalesce(grp_name, ''),
      'limit', final,
      'message', coalesce(note, '')
    );
  else
    -- A rejection must say why.
    if note is null then
      raise exception 'reason_required' using errcode = '22023';
    end if;

    kind := 'member_limit_request_rejected';
    payload := jsonb_build_object(
      'group', coalesce(grp_name, ''),
      'message', note
    );
  end if;

  -- The group's admins only. One row per admin, deduped by the request and the
  -- admin so re-reading a decision can never queue it twice.
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    a.user_id,
    req.group_id,
    kind,
    kind || ':' || req.id || ':' || a.user_id,
    (now() at time zone 'Asia/Damascus')::date,
    payload
  from public.group_admin_ids(req.group_id) a
  on conflict (dedupe_key) do nothing;

  update public.member_limit_requests
    set status = p_status,
        reviewed_at = now(),
        reviewed_by = me,
        approved_limit = case when p_status = 'approved' then final end,
        message = note
    where id = req.id
    returning * into req;

  -- The trail. One row per decision, written last so it can only exist for a
  -- decision that really happened.
  insert into public.app_admin_actions (admin_id, action, target, details)
  values (
    me,
    case
      when p_status = 'approved' then 'limit_approved'
      else 'limit_rejected'
    end,
    req.id,
    jsonb_build_object(
      'group_id', req.group_id,
      'group', coalesce(grp_name, ''),
      'current_limit', req.current_limit,
      'requested_limit', req.requested_limit,
      'granted_limit', case when p_status = 'approved' then final end,
      'message', coalesce(note, '')
    )
  );

  return req;
end;
$fn$;

revoke all on function public.review_member_limit_request(uuid, text, integer, text)
  from public, anon;
grant execute on function public.review_member_limit_request(
  uuid, text, integer, text
) to authenticated;

-- ---------------------------------------------------------------------------
-- 6. The history read needs its own index; the queue keeps the one it had.
-- ---------------------------------------------------------------------------
-- `member_limit_requests_queue_idx (status, created_at)` serves the pending list.
-- Opening a card asks for one group's requests, which that index cannot serve —
-- so one index on (group_id, created_at desc) turns it into a small indexed
-- read instead of a scan of a table that only ever grows.
create index if not exists member_limit_requests_group_idx
  on public.member_limit_requests (group_id, created_at desc);

-- ---------------------------------------------------------------------------
-- 7. A group admin reads the group's latest request, not only their own row.
-- ---------------------------------------------------------------------------
-- Only a group admin may ask for more members, and only one request may be
-- pending per group (`member_limit_requests_one_pending`). Reading the
-- *caller's* row was therefore wrong for a group with two admins: the second
-- admin saw no request at all while the server refused their own as
-- `request_pending`. Both reads now answer with the group's latest request, and
-- both are gated on the group admin — a plain member, or another group's admin,
-- still gets nothing.

drop function if exists public.my_member_limit_request(uuid);

create function public.my_member_limit_request(p_group uuid)
returns table (
  id uuid,
  requested_limit integer,
  approved_limit integer,
  reason text,
  status text,
  message text,
  created_at timestamptz,
  reviewed_at timestamptz
)
language plpgsql
stable security definer
set search_path = ''
as $fn$
begin
  if not public.is_group_admin(p_group) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return query
  select r.id, r.requested_limit, r.approved_limit, r.reason, r.status,
         r.message, r.created_at, r.reviewed_at
  from public.member_limit_requests r
  where r.group_id = p_group
  order by r.created_at desc
  limit 1;
end;
$fn$;

revoke all on function public.my_member_limit_request(uuid) from public, anon;
grant execute on function public.my_member_limit_request(uuid) to authenticated;

-- The same answer inside the screen's one read. The lateral join loses the
-- `requested_by` filter and gains `admin`, so a member's overview carries no
-- request at all (the field stays null instead of leaking the admin's words).
create or replace function public.group_admin_overview(p_group uuid)
returns table (
  id uuid,
  name text,
  pages_per_day integer,
  current_group_page integer,
  join_policy text,
  type text,
  invite_code text,
  max_members integer,
  remind_afternoon boolean,
  remind_evening boolean,
  encourage_on boolean,
  bidding_on boolean,
  freeze_on boolean,
  ranking_on boolean,
  member_count integer,
  is_admin boolean,
  join_requests integer,
  open_reports integer,
  limit_request_status text,
  limit_requested integer,
  limit_approved integer,
  limit_message text
)
language plpgsql
stable security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  admin boolean;
begin
  if not public.is_group_member(p_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  admin := public.is_group_admin(p_group);

  return query
  select
    g.id, g.name, g.pages_per_day, g.current_group_page, g.join_policy, g.type,
    g.invite_code, g.max_members, g.remind_afternoon, g.remind_evening,
    g.encourage_on, g.bidding_on, g.freeze_on, g.ranking_on,
    (select count(*)::int from public.group_members m
      where m.group_id = g.id and not m.is_banned),
    admin,
    case when admin then (
      select count(*)::int from public.join_requests jr
      where jr.group_id = g.id and jr.status = 'pending'
    ) else 0 end,
    case when admin then (
      select count(*)::int from public.reports r
      where r.group_id = g.id and r.status = 'open'
    ) else 0 end,
    lr.status, lr.requested_limit, lr.approved_limit, lr.message
  from public.groups g
  left join lateral (
    select r.status, r.requested_limit, r.approved_limit, r.message
    from public.member_limit_requests r
    where r.group_id = g.id and admin
    order by r.created_at desc
    limit 1
  ) lr on true
  where g.id = p_group;
end;
$fn$;

revoke all on function public.group_admin_overview(uuid) from public, anon;
grant execute on function public.group_admin_overview(uuid) to authenticated;
