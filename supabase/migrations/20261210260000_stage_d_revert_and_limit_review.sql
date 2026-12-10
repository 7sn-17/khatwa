-- Stage D — cleanup: the Support feature is gone, a report stays inside its
-- group, and the app admin answers a member-limit request with an exact cap and
-- an optional note for the members.
--
-- Applying this to a database that still carries the removed pieces drops them
-- (the tombstones below); applying it to a fresh database is a no-op for those
-- statements, because the migration files that used to create them no longer
-- do. Everything else is `create or replace` or guarded, so this file is
-- re-runnable.
--
-- What it removes, and why:
--   * the whole Support feature — two tables, eight functions and a prune. It
--     was a second in-app inbox, and the free plan does not need one: a support
--     conversation continues on WhatsApp/Telegram, off the app;
--   * report escalation. A report is between a member and their own group
--     admin; nothing about it reaches the app admin. `escalated` is reverted
--     out of the status check, its index is dropped, `review_report` no longer
--     accepts it, and the app-admin queue `admin_reports` is dropped.
--
-- What it adds: the app admin grants an **exact** member cap (which may differ
-- from the number requested) plus one optional plain message for the members,
-- and approving queues a real in-app notification per member.

-- ---------------------------------------------------------------------------
-- 1. Drop the Support feature.
-- ---------------------------------------------------------------------------
-- Functions first: one that references a table cannot be left behind while the
-- table goes. The table drops cascade their indexes, policies and grants.
drop function if exists public.admin_reply_support_ticket(uuid, text);
drop function if exists public.admin_support_tickets(text);
drop function if exists public.my_unread_support_count();
drop function if exists public.mark_support_read(uuid);
drop function if exists public.support_ticket(uuid);
drop function if exists public.my_support_tickets(integer);
drop function if exists public.create_support_ticket(uuid, text, text);
drop function if exists public.prune_support(integer);
drop table if exists public.support_replies cascade;
drop table if exists public.support_tickets cascade;

-- The wrapper that ran the support prune is no longer needed: the nightly job
-- goes back to the single bounded group-event prune it has always been. (The
-- notification prune keeps its own midnight slot and is not duplicated here.)
drop function if exists public.prune_nightly();

select cron.schedule(
  'khatwa_prune_group_events',
  '20 21 * * *',
  'select public.prune_group_events(180, 5000)'
);

-- ---------------------------------------------------------------------------
-- 2. Revert report escalation.
-- ---------------------------------------------------------------------------
-- Settle any row that was escalated before the check is tightened, so the
-- constraint can never fail on old data.
update public.reports set status = 'reviewed' where status = 'escalated';

drop index if exists public.reports_escalated_idx;

alter table public.reports drop constraint if exists reports_status_check;
alter table public.reports
  add constraint reports_status_check
  check (status in ('open', 'reviewed', 'actioned', 'dismissed'));

-- The group admin settles a report: `dismissed`, `reviewed` or `actioned`. A
-- report never leaves its group — there is no escalation path.
create or replace function public.review_report(p_report uuid, p_status text)
returns public.reports
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  updated public.reports;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_status is null
     or p_status not in ('open', 'reviewed', 'actioned', 'dismissed') then
    raise exception 'invalid_status' using errcode = '22023';
  end if;

  select r.* into updated from public.reports r where r.id = p_report for update;
  if updated.id is null then
    raise exception 'report_not_found' using errcode = 'P0001';
  end if;
  if updated.group_id is null
     or not public.is_group_admin(updated.group_id) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  update public.reports
    set status = p_status, reviewed_by = me, reviewed_at = now()
    where id = p_report
    returning * into updated;

  return updated;
end;
$fn$;

-- The app admin's escalated-reports queue is gone with escalation.
drop function if exists public.admin_reports(text);

-- ---------------------------------------------------------------------------
-- 3. Member-limit requests carry the app admin's own decision.
-- ---------------------------------------------------------------------------
alter table public.member_limit_requests
  add column if not exists approved_limit integer,
  add column if not exists message text;

alter table public.member_limit_requests
  drop constraint if exists member_limit_requests_approved_limit_check;
alter table public.member_limit_requests
  add constraint member_limit_requests_approved_limit_check
  check (approved_limit between 2 and 50);

alter table public.member_limit_requests
  drop constraint if exists member_limit_requests_message_check;
alter table public.member_limit_requests
  add constraint member_limit_requests_message_check
  check (message is null or char_length(message) <= 280);

-- What the group admin sees, now including the number that was actually
-- granted. The OUT list changed, so it is dropped before it is recreated.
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
language sql
stable
security definer
set search_path = ''
as $fn$
  select r.id, r.requested_limit, r.approved_limit, r.reason, r.status,
         r.message, r.created_at, r.reviewed_at
  from public.member_limit_requests r
  where r.group_id = p_group
    and r.requested_by = (select auth.uid())
  order by r.created_at desc
  limit 1;
$fn$;

-- The group's admins, resolved in exactly one place. Both outcomes of a
-- member-limit request (approved, rejected) are answered to these people and
-- to nobody else: members never learn that a request was made.
create or replace function public.group_admin_ids(p_group uuid)
returns table (user_id uuid)
language sql
stable
security definer
set search_path = ''
as $fn$
  select m.user_id
  from public.group_members m
  where m.group_id = p_group
    and m.role in ('admin', 'owner')
    and not m.is_banned;
$fn$;

revoke all on function public.group_admin_ids(uuid)
  from public, anon, authenticated;

-- The app admin's queue, with the server's «how long ago» like every other
-- list in the app.
drop function if exists public.admin_member_limit_requests(text);

create function public.admin_member_limit_requests(
  p_status text default 'pending'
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
  minutes_ago integer,
  day_offset integer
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
  select r.id, r.group_id, g.name, p.display_name,
         r.current_limit, r.requested_limit, r.reason, r.created_at,
         greatest(0, (extract(epoch from (
           (now() at time zone 'Asia/Damascus')
             - (r.created_at at time zone 'Asia/Damascus')
         )) / 60)::int),
         ((now() at time zone 'Asia/Damascus')::date
           - (r.created_at at time zone 'Asia/Damascus')::date)
  from public.member_limit_requests r
  join public.groups g on g.id = r.group_id
  join public.profiles p on p.id = r.requested_by
  where p_status is null or r.status = p_status
  order by r.created_at asc
  limit 100;
end;
$fn$;

-- Answering a request. The app admin picks the exact number (`p_final_limit`,
-- defaulting to what was asked) and may add one short plain message; approving
-- writes `groups.max_members` immediately — the very next join compares against
-- the new value, with no cache in between.
--
-- A rejection is an answer too, so it needs a reason: the server refuses an
-- empty one (`reason_required`), and the reason is what the group's admins read.
--
-- Both outcomes queue exactly one in-app notification per **group admin**, and
-- none to members, through the existing dispatcher — no new job.
--
-- The message is sanitised here (control characters and runs of whitespace
-- collapsed, trimmed) and frozen with the decision: it is what the admins
-- receive, and it never changes afterwards.
--
-- The two-argument form is dropped first: an older `(uuid, text)` overload
-- would otherwise linger as a dead RPC next to this one.
drop function if exists public.review_member_limit_request(uuid, text);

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
  if not public.is_app_admin() then
    raise exception 'not_app_admin' using errcode = '42501';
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

  return req;
end;
$fn$;

revoke all on function public.my_member_limit_request(uuid) from public, anon;
revoke all on function public.admin_member_limit_requests(text) from public, anon;
revoke all on function public.review_member_limit_request(uuid, text, integer, text)
  from public, anon;
grant execute on function public.my_member_limit_request(uuid) to authenticated;
grant execute on function public.admin_member_limit_requests(text)
  to authenticated;
grant execute on function public.review_member_limit_request(uuid, text, integer, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 4. The new notification kind: a member-limit approval.
-- ---------------------------------------------------------------------------
alter table public.notifications_log
  drop constraint notifications_log_type_check;

alter table public.notifications_log
  add constraint notifications_log_type_check check (
    type in (
      'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
      'friend_bid', 'winner', 'group_frozen', 'freeze_available', 'nudge',
      'member_joined', 'member_left', 'member_kicked', 'member_banned',
      'report_received', 'join_requested', 'join_approved', 'join_rejected',
      'khatmah_approaching', 'khatmah_finished', 'member_limit_approved',
      'member_limit_request_rejected'
    )
  );

-- ---------------------------------------------------------------------------
-- 5. The admin screen's one read now carries the decision too.
-- ---------------------------------------------------------------------------
-- The OUT list gains the granted number and the refusal reason, so it is
-- dropped before it is recreated. The latest request is read once through a
-- lateral join instead of once per column.
drop function if exists public.group_admin_overview(uuid);

create function public.group_admin_overview(p_group uuid)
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
stable
security definer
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
    where r.group_id = g.id and r.requested_by = me
    order by r.created_at desc
    limit 1
  ) lr on true
  where g.id = p_group;
end;
$fn$;

revoke all on function public.group_admin_overview(uuid) from public, anon;
grant execute on function public.group_admin_overview(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 6. The member cap is the group's, in the two places that still assumed 10.
-- ---------------------------------------------------------------------------
-- A group the app admin raised to 15 must not read as «ممتلئة» at 10 members,
-- and must be able to take a previously banned member back. Both reads now use
-- `groups.max_members`; nothing else assumed the literal.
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
      where m.group_id = g.id and not m.is_banned) >= g.max_members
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

revoke all on function public.public_groups_list(int, int) from public, anon;
grant execute on function public.public_groups_list(int, int) to authenticated;

create or replace function public.unban_member(p_group uuid, p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  member_count int;
  cap int;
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

  select max_members into cap from public.groups where id = p_group;
  select count(*) into member_count
  from public.group_members m
  where m.group_id = p_group and not m.is_banned;
  if member_count >= cap then
    raise exception 'group_full' using errcode = 'P0001';
  end if;

  update public.group_members
    set is_banned = false
    where group_id = p_group and user_id = p_user;
end;
$fn$;

revoke all on function public.unban_member(uuid, uuid) from public, anon;
grant execute on function public.unban_member(uuid, uuid) to authenticated;
